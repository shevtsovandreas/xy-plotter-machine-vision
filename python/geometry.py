"""All line calculations use carriage coordinates (mm) in the calibrated XY frame."""
from dataclasses import dataclass
import math
import cv2
import numpy as np

WIDTH, HEIGHT, IGNORE_TOP = 1280, 800, 40
CX, CY = 640, 400
MM_PER_PX_U, MM_PER_PX_V = 0.14200, 0.14119
LIMIT = np.array([262.65, 274.35])
PEN = np.array([-54.98, 8.68])
PAPER_AREA_X_MIN, PAPER_AREA_X_MAX = 81.5, None
PAPER_AREA_Y_MIN, PAPER_AREA_Y_MAX = 18.5, 241.5
HITS = 5
MIN_LINE_LENGTH = 100
CLAHE = cv2.createCLAHE(clipLimit=2.5, tileGridSize=(8, 8))


def workspace_mask(pos):
    mask = np.zeros((HEIGHT - IGNORE_TOP, WIDTH), dtype=bool)
    if pos is None:
        return mask
    x, y = pos[:2]
    bottom = math.ceil(max(0.0, PAPER_AREA_X_MIN - x) / MM_PER_PX_V)
    right = math.ceil(max(0.0, PAPER_AREA_Y_MIN - y) / MM_PER_PX_U)
    left = math.ceil(max(0.0, y - PAPER_AREA_Y_MAX) / MM_PER_PX_U)
    row_end = max(0, mask.shape[0] - bottom)
    col_end = max(0, WIDTH - right)
    mask[:row_end, min(left, WIDTH):col_end] = True
    return mask


def world(uv, pos):
    return pos + (np.asarray(uv) - [CX, CY])[..., ::-1] * [-MM_PER_PX_V, -MM_PER_PX_U]


def pixel(xy, pos):
    return np.array([CX, CY]) - ((np.asarray(xy) - pos) / [MM_PER_PX_V, MM_PER_PX_U])[..., ::-1]


def inside(mask, xy, pos):
    u, v = np.rint(pixel(xy, pos)).astype(int)
    return 0 <= u < WIDTH and IGNORE_TOP <= v < HEIGHT and mask[v-IGNORE_TOP, u]


def in_bounds(point):
    return bool(np.all((0 <= point) & (point <= LIMIT)))


def norm(v):
    return math.hypot(*v)


def left(v):
    return np.array([-v[1], v[0]])


@dataclass
class Line:
    a: np.ndarray           # start and end in traversal order
    b: np.ndarray
    d: np.ndarray           # oriented unit tangent
    n: np.ndarray           # normal towards paper
    contrast: float = 0.

    def foot(self, pos):
        return pos + self.n * (self.n @ (self.a - pos))

    def supported(self, p, slack=0.4):
        return (p-self.a) @ self.d >= -slack and (self.b-p) @ self.d >= -slack


@dataclass
class View:
    lines: list
    corners: list           # (incoming index, outgoing index, XY)
    reason: str = ""


def intersections(lines, mask, pos):
    corners = []
    for i, a in enumerate(lines):
        for j, b in enumerate(lines):
            if abs(a.d @ b.d) > math.sin(math.radians(8)) or b.d @ a.n < .98:
                continue
            xy = np.linalg.solve([a.n, b.n], [a.n @ a.a, b.n @ b.a])
            # A convex L ends on one segment and starts on the next. Reject T and +.
            if norm(xy-a.b) > 3 or norm(xy-b.a) > 3 or not inside(mask, xy, pos):
                continue
            corners.append((i, j, xy))
    return corners


def fit_boundary(seed, points, gray, mask, pos, clockwise, polarity):
    a, b = world(seed.reshape(2, 2) + [0, IGNORE_TOP], pos)
    d = (b-a)/norm(b-a)
    length = norm(b-a)
    t = (points-a) @ d
    strip = points[(abs((points-a) @ left(d)) < 0.65) & (t >= -1) & (t <= length+1)]
    if len(strip) < 90:
        return None, "sparse support"
    # The narrow support band already rejects outliers. L1 can snap nearly
    # axis-aligned staircase edges to a single pixel row and truncate the end.
    vx, vy, x, y = cv2.fitLine(strip.astype(np.float32), cv2.DIST_L2, 0, .01, .001).flatten()
    d = np.array([vx, vy], float)
    d /= norm(d)
    n = left(d)
    origin = np.array([x, y], float)
    t = np.sort((points[abs((points-origin) @ n) <= .65]-origin) @ d)
    runs = np.split(t, np.flatnonzero(np.diff(t) > 4.0)+1)
    mid = ((a+b)/2-origin) @ d
    run = next((r for r in runs if len(r) >= 85 and r[0] <= mid <= r[-1]), None)
    if run is None or run[-1]-run[0] < 14 or len(run) < 4.5*(run[-1]-run[0]):
        return None, "short or broken line"
    a, b = origin+run[0]*d, origin+run[-1]*d
    # Sample both sides at two distances. A narrow ink stripe has similar outer flanks.
    samples = np.linspace(a, b, 19)[2:-2]
    uv = np.rint(pixel(samples[:, None, :] + np.array([-.95, .95, -3., 3.])[:, None]*n, pos)).astype(int)
    u, v = uv[..., 0], uv[..., 1]-IGNORE_TOP
    ok = ((u >= 0) & (v >= 0) & (u < WIDTH) & (v < len(gray))).all(axis=1)
    u, v = u[ok], v[ok]
    ok = mask[v, u].all(axis=1)
    if ok.sum() < 7:
        return None, "masked contrast"
    values = gray[v[ok], u[ok]].astype(float)
    diffs = polarity * (values[:, 1::2] - values[:, 0::2])
    contrast = float(np.median(diffs))
    if abs(contrast) < 12 or np.mean(diffs*np.sign(contrast) >= 8) < .85:
        return None, "weak or inconsistent contrast"
    if contrast < 0:
        n, d, a, b = -n, -d, b, a
    if clockwise:
        a, b, d = b, a, -d
    return Line(a, b, d, n, abs(contrast)), ""


def detect(frame, pos, clockwise=False, polarity=1):
    if frame.shape != (HEIGHT, WIDTH, 3):
        raise ValueError("unexpected camera resolution")
    mask = workspace_mask(pos)
    gray = cv2.cvtColor(frame[IGNORE_TOP:], cv2.COLOR_BGR2GRAY)
    enhanced = CLAHE.apply(gray)
    edges = cv2.Canny(cv2.GaussianBlur(enhanced, (7, 7), 0), 25, 75)
    edges[:5] = edges[-5:] = edges[:, :5] = edges[:, -5:] = 0
    edges[~mask] = 0
    hough = cv2.HoughLinesP(edges, 1, np.pi/360, 55, minLineLength=MIN_LINE_LENGTH, maxLineGap=28)
    seeds = [] if hough is None else list(np.asarray(hough).reshape(-1, 4))
    # A long boundary can be split across Hough bins. Give continuous contours
    # the same support and contrast checks, including the same minimum length.
    contours, _ = cv2.findContours(edges, cv2.RETR_LIST, cv2.CHAIN_APPROX_SIMPLE)
    for contour in sorted(contours, key=lambda z: -cv2.arcLength(z, True))[:16]:
        poly = cv2.approxPolyDP(contour, 2., True).reshape(-1, 2)
        for a, b in zip(poly, np.roll(poly, -1, axis=0)):
            if norm(b-a) >= MIN_LINE_LENGTH:
                seeds.append(np.concatenate((a, b)))
    lines, rejects = [], set()
    if seeds:
        v, u = np.nonzero(edges)
        if len(v) > 32000:
            return View([], [], "excessive clutter"), enhanced, edges
        points = world(np.column_stack((u, v+IGNORE_TOP)), pos)
        smooth = cv2.blur(enhanced, (5, 5))
        for seed in sorted(seeds, key=lambda s: -norm(s[2:]-s[:2]))[:32]:
            line, reason = fit_boundary(seed, points, smooth, mask, pos, clockwise, polarity)
            if line is None:
                rejects.add(reason)
            elif not any(z.d @ line.d > .999 and norm(z.foot(pos)-line.foot(pos)) < .75
                         and z.supported((line.a+line.b)/2, 1.) for z in lines):
                lines.append(line)
    corners = intersections(lines, mask, pos)
    if len(lines) > 1 and not corners:
        rejects.add("no supported perpendicular junction")
    return View(lines, corners, ", ".join(sorted(rejects)) or ("" if lines else "no long segment")), enhanced, edges


class Tracker:
    """Confirm only lines and junctions supported in *every* independent frame."""
    def __init__(self):
        self.history = []

    def update(self, view, pos):
        self.history = (self.history + [view])[-HITS:]
        if len(self.history) < HITS:
            return View([], [], "confirming")
        confirmed, matches = [], []
        for line in view.lines:
            ids, group = [], []
            for past in self.history:
                candidates = [(norm(z.foot(pos)-line.foot(pos)), k, z) for k, z in enumerate(past.lines)
                              if z.d @ line.d >= .9994 and z.supported((line.a+line.b)/2, 2.)]
                if not candidates:
                    break
                distance, index, item = min(candidates)
                if distance > .55:
                    break
                ids.append(index)
                group.append(item)
            if len(group) == HITS:
                d = np.mean([g.d for g in group], axis=0)
                d /= norm(d)
                n = left(d)*np.sign(left(d) @ line.n)
                foot = pos + n*np.median([(g.foot(pos)-pos) @ n for g in group])
                confirmed.append(Line(foot+d*max((g.a-foot) @ d for g in group),
                                      foot+d*min((g.b-foot) @ d for g in group), d, n, line.contrast))
                matches.append(ids)
        corners = []
        for i, aa in enumerate(matches):
            for j, bb in enumerate(matches):
                group = [p for f, a, b in zip(self.history, aa, bb) for u, v, p in f.corners if a == u and b == v]
                if len(group) == HITS:
                    p = np.median(group, axis=0)
                    if max(norm(v-p) for v in group) <= .5:
                        corners.append((i, j, p))
        return View(confirmed, corners, view.reason if confirmed else (view.reason or "unstable lines"))


def validate(points, clockwise):
    p = np.asarray(points, float)
    if p.shape != (4, 2) or not all(in_bounds(x) and in_bounds(x-PEN) for x in p):
        raise ValueError("outside pen or carriage travel")
    if any(norm(x-y) < 2 for i, x in enumerate(p) for y in p[:i]):
        raise ValueError("duplicate corner")
    edges = np.roll(p, -1, 0)-p
    lengths = np.linalg.norm(edges, axis=1)
    if np.min(lengths) < 18 or np.max(lengths) > norm(LIMIT):
        raise ValueError("invalid dimensions")
    dirs = edges / lengths[:, None]
    for i, d in enumerate(dirs):
        nxt, opposite = dirs[(i+1) % 4], dirs[(i+2) % 4]
        # All four strict turns of one sign prove convexity and exclude a bow tie.
        if (left(d) @ nxt) * (-1 if clockwise else 1) <= 0:
            raise ValueError("wrong winding or crossing")
        if abs(d @ nxt) > math.sin(math.radians(3)):
            raise ValueError("non-perpendicular sides")
        if d @ opposite > -math.cos(math.radians(3)):
            raise ValueError("non-parallel sides")
        if abs(lengths[i]-lengths[(i+2) % 4]) > max(1.5, .015*lengths[i]):
            raise ValueError("opposite lengths disagree")
    width, height = (lengths[:2]+lengths[2:])/2
    return dict(Width=width, Height=height, Orientation=math.degrees(math.atan2(*dirs[0, ::-1])),
                CenterX=p[:, 0].mean(), CenterY=p[:, 1].mean())
