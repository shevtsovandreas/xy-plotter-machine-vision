"""XY plotter V6. The sole camera reader drains V4L2 even during travel."""
from collections import deque
import argparse
import asyncio
import logging
from logging.handlers import RotatingFileHandler
from pathlib import Path
import secrets
import threading
import time
import cv2
import numpy as np
import dashboard
from geometry import WIDTH, HEIGHT, Tracker, View, detect
from planner import WAIT, SEARCH, VALIDATE, decide, result
from opc import Bus, Client, URL, SCHEMA

DEVICE = "/dev/v4l/by-id/usb-DECXIN_CAMERA_DECXIN_CAMERA_01.00.00-video-index0"
MAX_AGE = .30
log = logging.getLogger("plotter")
CLEAR = dict(TargetValid=False, PaperDetected=False, EdgeDetected=False, CornerDetected=False,
             EdgeCentered=False, CornerCentered=False, Kind=0)


class Camera:
    def __init__(self):
        self.packet = None
        self.recent = deque(maxlen=8)

    def next_capture(self, previous, newest):
        # If the consumer skips a frame, recover it from this short raw-only queue.
        # Never process a queued frame from a preceding measurement.
        return next((p for p in self.recent.copy() if p[0] == previous+1), newest)


    def run(self):
        number = 0
        while True:
            cap = cv2.VideoCapture(DEVICE, cv2.CAP_V4L2)
            try:
                if not cap.isOpened():
                    raise RuntimeError("V4L2 device unavailable")
                for prop, value in [(cv2.CAP_PROP_FOURCC, cv2.VideoWriter_fourcc(*"MJPG")),
                                    (cv2.CAP_PROP_FRAME_WIDTH, WIDTH), (cv2.CAP_PROP_FRAME_HEIGHT, HEIGHT),
                                    (cv2.CAP_PROP_FPS, 30), (cv2.CAP_PROP_CONTRAST, 30), (cv2.CAP_PROP_BUFFERSIZE, 1)]:
                    if not cap.set(prop, value):
                        log.warning("camera setting %s=%s not accepted", prop, value)
                log.info("camera opened %s", DEVICE)
                while True:
                    start = time.monotonic()
                    ok, frame = cap.read()
                    if not ok or frame.shape != (HEIGHT, WIDTH, 3):
                        raise RuntimeError("camera read failed or wrong resolution")
                    number += 1
                    self.packet = (number, start, frame)
                    self.recent.append(self.packet)
            except Exception as exc:
                self.packet = None
                self.recent.clear()
                dashboard.error(exc)
                log.error("camera %s", exc)
            finally:
                cap.release()
            time.sleep(2)


def active(c, ack):
    return bool(c["Enable"] and c["Stationary"] and c["State"] == 64 and not c["ResetTracking"]
                and c["RequestID"] != 0 and c["RequestID"] == ack
                and (c["Phase"] == VALIDATE or (c["DetectEdge"] and (c["Mode"] < 4 or c["DetectCorner"]))))


async def commit(bus, c, data, stamp, frame_id):
    """ResultID is the only commit word. Payload stays frozen until consumption."""
    if time.monotonic()-stamp > MAX_AGE:
        return False
    await bus.write(ResultID=0, TargetValid=False)
    await bus.write(FrameID=frame_id, **data)
    check = await bus.read()
    if check != c or time.monotonic()-stamp > MAX_AGE:
        await bus.write(**CLEAR)
        return False
    await bus.write(ResultID=c["RequestID"])
    return True


class Session:
    def __init__(self, bus, camera, allow=False, dark=False):
        self.bus, self.camera, self.allow = bus, camera, allow
        self.polarity = -1 if dark else 1
        self.key = self.health = self.last_rejection = None
        self.ack = self.handled = self.last_capture = 0
        self.heartbeat = self.frame_id = self.last_log = self.frames = 0
        self.tracker = Tracker()
        self.released = False
        self.search_frames = 0

    async def open(self):
        await self.bus.write(ResultID=0, Ready=False, Error=True, **CLEAR)
        start = await self.bus.read(SCHEMA)
        self.heartbeat, self.frame_id = start["Heartbeat"], start["FrameID"]
        session = secrets.randbelow(0xffffffff)+1
        await self.bus.write(SessionID=session, AckID=0, ResetTrackingAck=False, AllowTargets=self.allow)
        log.info("OPC connected session=%d targets=%s", session, self.allow)

    async def cycle(self):
        bus = self.bus
        c = await bus.read()
        now = time.monotonic()
        packet = self.camera.packet
        healthy = packet is not None and now-packet[1] <= MAX_AGE
        self.heartbeat = (self.heartbeat+1) & 65535
        if healthy != self.health:
            log.log(logging.INFO if healthy else logging.ERROR, "camera healthy=%s", healthy)
            self.health = healthy
        if not healthy:
            dashboard.error("Camera unavailable or stale")
            await bus.write(ResultID=0, ResetTrackingAck=False, Ready=False, Error=True, Heartbeat=self.heartbeat, **CLEAR)
            self.key, self.ack, self.released = None, 0, False
            self.tracker = Tracker()
            return
        await bus.write(Heartbeat=self.heartbeat, Ready=True, Error=False)
        number, stamp, frame = packet
        pos = np.array([c["ActualX"], c["ActualY"]])
        req = c["RequestID"]
        key = tuple(c[n] for n in ("Enable","State","Mode","Phase","RequestID","ResetTracking","DetectEdge",
                                   "DetectCorner","Stationary","CornerSaved","LastError"))
        if key != self.key:
            dashboard.invalidate()
            self.key = key
            self.tracker = Tracker()
            self.frames = 0
            self.search_frames = 0
            self.start = now
            self.timed_out = False
            self.last_rejection = None
            self.flush = number+3
            self.handled = 0
            self.valid = False
            await bus.write(ResultID=0, **CLEAR)
            log.info("command enable/state/mode/phase/id/reset/edge/corner/still/saved/error=%s actual=%s "
                     "active=(%.3f,%.3f) targetValid=False reason=command change",
                     key, pos, c["ActiveX"], c["ActiveY"])
            if c["LastError"] == 115 and c["State"] == 11:
                log.error("PLC measurement timeout generation=%s", req)
            if c["ResetTracking"] and c["Enable"] and c["State"] == 62 and req:
                self.ack, self.released = req, False
                await bus.write(AckID=req)
                await bus.write(ResetTrackingAck=True)
                log.info("reset request cleared, ack high generation=%d", req)
            elif not c["ResetTracking"]:
                if self.ack and not self.released and c["State"] == 63 and req == self.ack:
                    self.released = True
                    log.info("reset ack low generation=%d", req)
                if c["State"] not in (63, 64):
                    self.ack, self.released = 0, False
                await bus.write(ResetTrackingAck=False)
        if self.handled and now-self.committed_at > MAX_AGE:
            await bus.write(ResultID=0, **CLEAR)
            self.valid = False
            self.committed_at = float("inf")
            log.warning("generation=%s targetValid=False reason=unconsumed result expired", req)
        if number == self.last_capture:
            return
        self.frame_id = (self.frame_id+1) & 0xffffffff
        measuring = active(c, self.ack) and self.released and self.handled != req
        preview = c["State"] == 0 and not c["Enable"] and c["Stationary"]
        view, plan, enhanced, edges = View([], []), None, None, None
        if (measuring or preview) and number > self.flush and stamp > self.start:
            raw, enhanced, edges = detect(frame, pos, c["Clockwise"], self.polarity)
            self.frames += 1
            view = self.tracker.update(raw, pos)
            if measuring:
                self.search_frames += 1
                sample_count = (self.search_frames
                                if c['Phase'] == SEARCH
                                else self.frames)
                plan = decide(c, view, sample_count)
                if plan.kind != WAIT:
                    data = result(c, plan, view, self.allow)
                    if data["Kind"] == 6:
                        log.warning("generation=%s rejected geometry: %s", req, plan.reason)
                    if await commit(bus, c, data, stamp, self.frame_id):
                        self.handled, self.committed_at = req, stamp
                        self.valid = data["TargetValid"]
                        log.info("commit generation=%s frame=%s actual=%s lines=%s corners=%s payload=%s reason=%s",
                                 req, self.frame_id, pos, view.lines, view.corners, data, plan.reason)
                    else:
                        log.warning("generation=%d frame=%d rejected changed request or stale frame", req, self.frame_id)
                        self.tracker = Tracker()
                        self.frames = 0
                        return
                elif now-self.start > 6 and not self.timed_out:
                    log.error("measurement timeout generation=%s frame=%s reason=%s", req, self.frame_id, plan.reason)
                    self.timed_out = True
            rejection = raw.reason or (plan.reason if plan and plan.kind == WAIT else view.reason)
            if rejection and rejection != self.last_rejection:
                log.info("generation=%d frame=%d rejected=%s", req, self.frame_id, rejection)
                self.last_rejection = rejection
        self.last_capture = number
        elapsed = round((time.monotonic()-now)*1000, 1)
        if now-self.last_log >= 3:
            log.info("generation=%d frame=%d capture=%d process_ms=%.1f actual=%s lines=%d corners=%d",
                     req, self.frame_id, number, elapsed, pos, len(view.lines), len(view.corners))
            self.last_log = now
        dashboard.render(frame, stamp, c, view, plan, enhanced, edges,
                         dict(frame=self.frame_id, ready=True, processMs=elapsed, targetValid=self.valid,
                              reason=plan.reason if plan else ("preview" if preview else "tracking disabled")))


async def serve(camera, args):
    delay = .5
    while True:
        try:
            async with Client(url=URL, timeout=2) as client:
                bus = await Bus().bind(client)
                session = Session(bus, camera, args.allow_targets, args.dark_paper)
                try:
                    await session.open()
                    while True:
                        await session.cycle()
                        delay = .5
                        await asyncio.sleep(.008 if session.frames else .025)
                finally:
                    try:
                        await asyncio.wait_for(bus.write(ResultID=0, Ready=False, Error=True, ResetTrackingAck=False,
                                                         AllowTargets=False, **CLEAR), .5)
                    except Exception as exc:
                        log.error("OPC invalidation failed %s", exc)
        except Exception as exc:
            dashboard.error(exc)
            log.exception("OPC/processing failure, reconnect in %.1fs", delay)
            await asyncio.sleep(delay)
            delay = min(8., 2*delay)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--allow-targets", action="store_true", help="commissioned installations only")
    parser.add_argument("--dark-paper", action="store_true")
    args = parser.parse_args()
    logs = Path(__file__).resolve().parent/"logs"
    logs.mkdir(exist_ok=True)
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s %(message)s",
                        handlers=[RotatingFileHandler(logs/"vision.log", maxBytes=5_000_000,
                                                     backupCount=5, encoding="utf8"), logging.StreamHandler()])
    logging.getLogger("asyncua").setLevel(logging.WARNING)
    logging.getLogger("werkzeug").setLevel(logging.WARNING)
    camera = Camera()
    dashboard.camera = camera
    threading.Thread(target=camera.run, daemon=True).start()
    threading.Thread(target=dashboard.app.run, kwargs=dict(host="0.0.0.0", port=5000, threaded=True,
                                                          use_reloader=False), daemon=True).start()
    asyncio.run(serve(camera, args))


if __name__ == "__main__":
    main()
