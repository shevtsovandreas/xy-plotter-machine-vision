"""Read-only Flask dashboard. One immutable snapshot serves all browsers."""
import threading
import time
import cv2
import numpy as np
from flask import Flask, Response, jsonify
from geometry import CX, CY, IGNORE_TOP, PEN, pixel, workspace_mask
from planner import saved

app = Flask(__name__)
_lock = threading.Lock()
_snapshot = None
_last_error = ""
camera = None


def invalidate():
    # Keep the last image for display only.
    pass


def error(message):
    global _last_error
    with _lock:
        _last_error = str(message)


def jpeg(image):
    ok, buf = cv2.imencode(".jpg", image, [cv2.IMWRITE_JPEG_QUALITY, 85])
    if not ok:
        raise RuntimeError("JPEG encode error")
    return buf.tobytes()


def render(frame, capture_time, c, view, plan, enhanced, edges, status):
    global _snapshot
    xy = np.array([c["ActualX"], c["ActualY"]])
    def uv(q):
        return tuple(np.rint(pixel(q, xy)).astype(int))
    image = frame.copy()
    image[:IGNORE_TOP] = (0, 0, 100)
    region = image[IGNORE_TOP:]
    mask = workspace_mask(xy)
    region[~mask] = region[~mask]//2 + [0, 0, 100]
    cv2.drawMarker(image, (CX, CY), (255, 255, 255), cv2.MARKER_CROSS, 42, 3)
    for line in view.lines:
        cv2.line(image, uv(line.a), uv(line.b), (50, 215, 70), 4)
    for _, _, point in view.corners:
        cv2.circle(image, uv(point), 14, (255, 50, 255), 4)
    if plan and plan.line is not None:
        line = plan.line
        cv2.line(image, uv(line.a), uv(line.b), (255, 205, 0), 4)
        foot = line.foot(xy)
        cv2.arrowedLine(image, uv(foot), uv(foot+line.d*15.), (0, 220, 255), 5)
    target = [c["ActiveX"], c["ActiveY"]] if c["State"] == 6 else plan.target if plan else None
    if target is not None:
        cv2.drawMarker(image, uv(target), (0, 140, 255), cv2.MARKER_DIAMOND, 32, 4)
    for i, point in enumerate(saved(c)):
        u, v = uv(point-PEN)
        if 0 <= u < 1280 and 0 <= v < 800:
            cv2.putText(image, f"C{i+1}", (u, v), 0, 1, (255, 180, 215), 3)
    def panel(arr):
        if arr is None:
            return np.zeros((400, 640, 3), np.uint8)
        if arr.ndim == 2:
            arr = cv2.cvtColor(np.pad(arr, ((IGNORE_TOP, 0), (0, 0))), cv2.COLOR_GRAY2BGR)
        return cv2.resize(arr, (640, 400), interpolation=cv2.INTER_AREA)
    grid = np.vstack((np.hstack((panel(frame), panel(enhanced))), np.hstack((panel(edges), panel(image)))))
    data = dict(status, state=c["State"], mode=c["Mode"], phase=c["Phase"], generation=c["RequestID"],
                actual=xy.tolist(), target=np.asarray(target).tolist() if target is not None else None,
                lastPLCError=c["LastError"], corners=saved(c).tolist(), rectangleValid=c["PaperCornersValid"])
    packet = capture_time, jpeg(grid), data
    with _lock:
        _snapshot = packet


def current():
    with _lock:
        if _snapshot:
            age = time.monotonic() - _snapshot[0]
            data = dict(_snapshot[2])

            if age < 3.0:
                return _snapshot[1], data

            data.update(
                ready=False,
                targetValid=False,
                reason="Waiting for measurement"
            )
            return None, data

        return None, dict(
            ready=False,
            targetValid=False,
            reason="Waiting for measurement"
        )


@app.get("/status")
def status():
    return jsonify(current()[1])


@app.get("/video")
@app.get("/raw")
def video():
    from flask import request
    raw_only = request.path == "/raw"
    def stream():
        empty = np.zeros((800, 1280, 3), np.uint8)
        cv2.putText(empty, "No fresh camera / PLC data", (280, 390), 0, 1.5, (120, 195, 255), 2)
        fallback = jpeg(empty)
        while True:
            packet = None if raw_only else current()[0]
            if packet is None:
                capture = camera.packet if camera is not None else None
                if capture is not None and time.monotonic()-capture[1] < .30:
                    frame = capture[2].copy()
                    if not raw_only:
                        cv2.putText(frame, "RAW ONLY / no fresh measurements", (20, 45), 0, 1, (30, 160, 255), 3)
                    packet = jpeg(frame)
                else:
                    packet = fallback

                if not raw_only:
                    raw = cv2.imdecode(
                        np.frombuffer(packet, dtype=np.uint8),
                        cv2.IMREAD_COLOR
                    )
                    raw = cv2.resize(raw, (640, 400))
                    blank = np.zeros((400, 640, 3), np.uint8)

                    cv2.putText(
                        blank, "Waiting for measurement",
                        (100, 200), 0, 0.8,
                        (150, 150, 150), 2
                    )

                    grid = np.vstack((
                        np.hstack((raw, blank)),
                        np.hstack((blank, blank))
                    ))
                    packet = jpeg(grid)

            yield b"--frame\r\nContent-Type: image/jpeg\r\n\r\n"+packet+b"\r\n"
            time.sleep(.08)
    return Response(stream(), mimetype="multipart/x-mixed-replace; boundary=frame")


@app.get("/")
def index():
    return """<!DOCTYPE html><meta charset=utf-8><title>XY Plotter | Vision</title>
    <style>body{zoom:0.67;background:#10151c;color:#e2edf6;font:16px system-ui;margin:2% auto;width:min(95%,1280px)}
    h1{font-size:22px}img{width:100%}#data{min-height:48px;font:15px/1.6 monospace;display:flex;flex-wrap:wrap;gap:4px 24px}
    b{color:#82d9ca}p{color:#a1bacf}</style>
    <h1>XY Plotter &nbsp; / &nbsp; Vision</h1><div id=data></div>
    <p><a style="color:#82d9ca" href="/raw">Full-size raw</a> &nbsp; · &nbsp; Binary &nbsp; / &nbsp; Canny &nbsp; · &nbsp; Measured geometry</p>
    <img src="/video"><p>Green boundaries · Cyan active edge · Yellow travel · Pink junctions · Orange target</p>
    <script>const el=document.getElementById('data');async function refresh(){try{
    const data=await (await fetch('/status',{cache:'no-store',signal:AbortSignal.timeout(3000)})).json();
    el.replaceChildren();for(const [k,v] of Object.entries(data)){const x=document.createElement('span');
    const b=document.createElement('b');b.textContent=k+' ';x.append(b,JSON.stringify(v,(_,v)=>
    typeof v==='number'?+v.toFixed(3):v));el.append(x)}}catch{
    document.querySelector('img').style.visibility='visible'}setTimeout(refresh,500);
    document.querySelector('img').style.visibility='visible'}refresh()</script>"""
