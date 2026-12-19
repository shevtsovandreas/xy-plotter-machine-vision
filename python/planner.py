"""Pure calculations requested by the PLC. No motion or state machine writes."""
from dataclasses import dataclass, field
import numpy as np
from geometry import PEN, LIMIT, norm, in_bounds, validate

SEARCH, ALIGN, FOLLOW, CENTER, VALIDATE, DEPART = range(1, 7)
WAIT, WAYPOINT, EDGE, STEP, CORNER, RECTANGLE, REJECT, EXHAUSTED, FOUND = range(9)
RASTER = [(x, y) for i, x in enumerate((58., 116., 174., 232., 255.))
          for y in ((40., 135., 230.) if i % 2 == 0 else (230., 135., 40.))]


@dataclass
class Plan:
    kind: int
    reason: str
    target: np.ndarray | None = None
    line: object = None
    outgoing: object = None
    corner: np.ndarray | None = None
    dimensions: dict = field(default_factory=dict)


def decide(c, view, frames):
    phase, mode = c["Phase"], c["Mode"]
    p = np.array([c["ActualX"], c["ActualY"]])
    tol, step = c["Tolerance"], c["StepMM"]
    expected = np.array([c["DirX"], c["DirY"]])
    if not in_bounds(p) or not .1 <= tol <= 1 or not 2 <= step <= 30:
        return Plan(REJECT, "invalid pose or settings")
    if phase == VALIDATE:
        try:
            values = validate(saved(c), c["Clockwise"])
            return Plan(RECTANGLE, "rectangle validated", dimensions=values)
        except ValueError as exc:
            return Plan(REJECT, str(exc))
    lines = view.lines
    if phase == SEARCH:
        if any(z.supported(z.foot(p)) and in_bounds(z.foot(p)) for z in lines) or view.corners:
            return Plan(FOUND, "boundary acquired")
        if frames < 10:
            return Plan(WAIT, "search sampling")
        index = c["SearchIndex"]
        if not 0 <= index < len(RASTER):
            return Plan(EXHAUSTED, "end of search")
        return Plan(WAYPOINT, "next raster stop", np.array(RASTER[index]))

    def corner_plan(item):
        i, j, xy = item
        return Plan(CORNER, "supported junction", xy, lines[i], lines[j], xy)

    if phase == CENTER:
        candidates = view.corners
        if norm(expected) > .9:
            anchor = np.array([c["ActiveX"], c["ActiveY"]])
            candidates = [(i, j, x) for i, j, x in candidates
                          if lines[i].d @ expected > .98 and norm(x-anchor) <= 2.]
        if candidates:
            return corner_plan(min(candidates, key=lambda item: norm(item[2]-p)))
        return Plan(WAIT, view.reason or "expected corner missing")
    if phase not in (ALIGN, FOLLOW, DEPART):
        return Plan(REJECT, "unknown phase")
    options = [(i, z) for i, z in enumerate(lines) if z.supported(z.foot(p)) and in_bounds(z.foot(p))
               and (norm(expected) < .9 or z.d @ expected > .98)]
    if phase == ALIGN and mode == 7 and not options and view.corners and norm(expected) < .9:
        # Both perpendicular feet can fall outside the observed segments at the edge of the FOV.
        return corner_plan(min(view.corners, key=lambda item: norm(item[2]-p)))
    if not options:
        return Plan(WAIT, view.reason or "no supported projection in expected direction")
    i, line = min(options, key=lambda pair: (norm(pair[1].foot(p)-p), -norm(pair[1].b-pair[1].a)))
    foot = line.foot(p)
    if norm(expected) > .9 and phase != ALIGN and norm(foot-p) > 3.:
        return Plan(WAIT, "unexpected lateral displacement")
    if phase == ALIGN or norm(foot-p) > 1.5:
        return Plan(EDGE, "perpendicular projection", foot, line)
    forward = [item for item in view.corners if item[0] == i and (item[2]-p) @ line.d >= -tol]
    if forward:
        nearest = min(forward, key=lambda item: norm(item[2]-p))
        if norm(nearest[2]-p) <= step + tol:
            return corner_plan(nearest)
    # Merge supported collinear segments in the forward direction.
    max_gap = 4.0
    max_lateral = 1.5
    min_alignment = np.cos(np.deg2rad(3.0))

    intervals = []

    for z in lines:
        if z.d @ line.d < min_alignment:
            continue

        lateral_a = abs((z.a-foot) @ line.n)
        lateral_b = abs((z.b-foot) @ line.n)

        if max(lateral_a, lateral_b) > max_lateral:
            continue

        start = float((z.a-foot) @ line.d)
        end = float((z.b-foot) @ line.d)

        intervals.append((min(start, end), max(start, end)))

    available = float((line.b-foot) @ line.d)

    for start, end in sorted(intervals):
        if start <= available + max_gap and end > available:
            available = end

    # Do not advance beyond a detected forward corner.
    for k, j, xy in view.corners:
        z = lines[k]
        if z.d @ line.d >= min_alignment:
            along = float((xy-foot) @ line.d)
            lateral = abs((xy-foot) @ line.n)

            if along >= 0 and lateral <= max_lateral:
                available = min(available, along)

    if available <= 1.5:
        return Plan(WAIT, "unconfirmed endpoint")
    distance = step if available >= step+8 else min(step, max(1., .5*available), available-0.5)
    target = foot + line.d*distance
    if not in_bounds(target):
        return Plan(REJECT, "step outside travel")
    return Plan(STEP, "short approach" if distance < step else "follow", target, line)


def saved(c):
    return np.array([[c[f"C{k}X"], c[f"C{k}Y"]] for k in range(1, c["PaperCornerCount"]+1)])


def result(c, plan, view, allow):
    p = np.array([c["ActualX"], c["ActualY"]])
    target = plan.target
    tol = c["Tolerance"]
    kind = plan.kind
    if target is not None and (not in_bounds(target) or (kind == CORNER and not in_bounds(target+PEN))):
        kind = REJECT
        plan.reason = "target outside calibrated travel"
    live = plan.line
    corner = plan.corner
    aligned = live is not None and norm(live.foot(p)-p) <= 1.5
    centered = corner is not None and norm(corner-p) <= tol
    valid = (allow and c["Mode"] in (3, 5, 6, 7) and kind in (WAYPOINT, EDGE, STEP, CORNER)
             and not (kind == EDGE and aligned or kind == CORNER and centered))
    data = dict(Kind=kind, PaperDetected=bool(view.lines), EdgeDetected=live is not None,
                CornerDetected=corner is not None, EdgeCentered=aligned, CornerCentered=centered,
                TargetValid=bool(valid), PoseX=p[0], PoseY=p[1], **plan.dimensions)
    if live is not None:
        data.update(EdgeAngle=np.degrees(np.arctan2(*live.d[::-1])), TangentX=live.d[0], TangentY=live.d[1])
    if plan.outgoing is not None:
        data.update(OutX=plan.outgoing.d[0], OutY=plan.outgoing.d[1])
    if target is not None and np.isfinite(target).all():
        data.update(TargetX=target[0], TargetY=target[1], OffsetX=target[0]-p[0], OffsetY=target[1]-p[1])
    return data
