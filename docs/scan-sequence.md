# Scan sequence

[Home](../README.md) · [Start procedure](scan-start.md) · [Decision logic](../python/planner.py) · [FB400 implementation](../plc/st/FB400_Vision.impl.st)

Three numbers describe a scan. **Mode** selects the job, **state** describes the current PLC action and **phase** tells Python what to look for. For example, mode 7, state 64, phase 3 means that the plotter is stationary and waiting for a decision about following the current edge.

## Modes

| `DB.VisionMode` | Job | Can move? | Successful endpoint |
|---:|---|---|---|
| 1 | Check camera, PLC session and reset handshake | No | Reset acknowledged and released. No geometric measurement required. |
| 2 | Detect one edge | No | Supported edge confirmed in the current view |
| 3 | Center on one edge | Yes | Projection error within 1.5 mm |
| 4 | Detect one corner | No | Supported intersection confirmed |
| 5 | Center on one corner | Yes | One physical corner saved |
| 6 | Follow an edge to a corner | Yes | The first corner saved |
| 7 | Search and measure a complete sheet | Yes | Four corners saved and the rectangle validated |

`DB.TestSingleCorner` or the local `FB400_Vision.TestSingleCorner` overrides the selected mode with 5. Modes 2–6 need an appropriate starting view. Only mode 7 performs the raster search. Modes 2 and 4 still need valid stationary ESP feedback.

## PLC states

```mermaid
flowchart TD
    A[0 Idle and check start] -->|Accepted| B[60 Confirm release and rest]
    B --> C[61 Settle and request]
    C --> D[62 Wait for reset high]
    D --> E[63 Wait for reset low]
    E -->|Mode 1| H[11 Finish and disarm]
    E -->|Measurement modes| F[64 Check new result]
    F -->|Measure again here| B
    F -->|Accept one fixed target| G[6 Move and verify]
    G -->|Two matching completions| B
    F -->|Job complete| H
    I[Rejected start or run fault] --> H
    H --> A
```

| State | What the PLC requires or changes |
|---:|---|
| 0 | Latch the requested settings and Python session. Check start conditions. On acceptance clear the previous run's PLC results, counters, error, directions and active target once. Keep protocol IDs and event history. |
| 60 | Require three fresh released, stationary reports with identical XY positions. After a move, recheck the target position. Mode 1 skips motion feedback. |
| 61 | Wait 300 ms for optics to settle, except in mode 1. Require low `ResetTrackingAck` and zero `ResultID`. Increment `RequestID`, skipping zero. |
| 62 | Assert `ResetTracking`. Wait for high acknowledgement with matching `AckID` and zero `ResultID`. Restore the initial working phase on the first reset. |
| 63 | Drop the request bit. Wait for low acknowledgement, matching ID and zero result. Save the frame baseline. Mode 1 finishes here. |
| 64 | Evaluate only a freshly committed result from the requested generation and pose. Decide whether to move, observe again, finish or abort. |
| 6 | Keep `ActiveX/Y` and speed fixed. Check acceptance, target ID, completion, stationary feedback and position. Release the request after two matching fresh completion reports. |
| 11 | Set `VisionScanDone` according to the outcome, clear `VisionScanCmd` and `ScanArmed`, and return to 0. State 11 can last only one PLC cycle. |

A fault can interrupt any active state. The [error guide](error-handling.md) lists the checks and time limits.

## Mode 7 in detail

### Phase 0 · Initialize

The first accepted start sets phase 0 until the reset handshake advances from state 62. The first working phase is 1 for mode 7, 4 for modes 4 and 5, and 2 for the other measurement modes. `Vision.Enable` is true during the run, excluding states 0 and 11.

### Phase 1 · Search

The first observation is at home. Python waits for a confirmed boundary with a reachable supported projection, or a confirmed corner. When found, the PLC requests another independent measurement at the same position. Otherwise after ten search samples Python proposes the next raster point. Each row below is one fixed X coordinate in mm.

| X | Y positions in visit order, mm |
|---:|---|
| 58 | 40 → 135 → 230 |
| 116 | 230 → 135 → 40 |
| 174 | 40 → 135 → 230 |
| 232 | 230 → 135 → 40 |
| 255 | 40 → 135 → 230 |

`Vision.SearchIndex` starts at 0 and advances on a waypoint proposal accepted by the search branch. After the last stop, another empty search returns kind 7 and fault 131. The raster is fixed. Changing `ScanStepMM` changes edge following only.

### Phase 2 · Align

Python chooses an edge and projects the camera center onto it. FB400 saves the directed tangent. If the error is greater than 1.5 mm, it moves to the projection and measures again. If already aligned, it changes to phase 3 and measures again without moving. At initial acquisition in mode 7, a confirmed corner can be selected directly when neither edge has a supported projection.

### Phases 3 and 6 · Follow and depart

Python advances along observed support, shortening the step near the end of a segment. When a corner is close enough, it proposes the intersection. After saving a corner, the PLC copies the outgoing tangent into `Vision.DirX/Y` and selects phase 6. The next observation must agree with that direction. The first forward step returns to phase 3. See [edge following](machine-vision.md) for the step calculation.

### Phase 4 · Center and save a corner

A corner can be accepted directly from a following phase. Phase 4 is used when a separate centering move is needed, or for a single-corner job. The PLC checks the signed turn, outgoing vector and travel. It corrects until the measured intersection is within `ScanTolerance` of the camera center.

FB400 applies the [camera-to-pen offset](calibration.md) to the measured intersection and checks travel again. A new point is rejected if both coordinate differences from any saved point are less than 2 mm. It stores the accepted point in `Vision.PaperCorners[1..4]` and updates the scalar mirrors `C1X` through `C4Y`. The first corner is the first encountered in the requested traversal direction.

### Phase 5 · Validate

With four corners saved, the PLC requests a separate Python validation of the saved points. Python returns kind 5 only for a valid rectangle. FB400 checks mode 7, count 4, dimensions from 18 to 380 mm, a center inside travel and an angle within ±180°. Only then does it copy the results to `PaperWidth`, `PaperHeight`, `PaperCenterX/Y` and `PaperOrientation` and set `PaperCornersValid`.

The job ends at the fourth corner. There is no commanded return along the closing side. Validation checks that side mathematically.

## Move acceptance limits

- A new target requires a permitted motion mode, `TargetValid`, a committed request, a released drive and a destination within travel.
- The move must exceed 0.02 mm and be at most 125 mm long. A following step must also project more than 0.3 mm along the saved direction and be at most `StepMM + 1` mm long.
- The squared norm of a direction must differ from 1 by less than 0.01. An existing direction requires a dot product above 0.98. The signed turn, adjusted for clockwise travel, must exceed 0.98 when saving or approaching a corner.
- The PLC allows at most six corrections before the correction counter is reset and 180 accepted moves per run.

An accepted start clears the previous PLC measurements. An unsuccessful run may leave partial corners. A rejected start can leave an earlier valid rectangle in memory. Always associate the [result flags](scan-start.md) with the start you observed.
