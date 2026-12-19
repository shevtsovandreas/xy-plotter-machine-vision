# Communication and motion completion

[Home](../README.md) · [Start and monitoring tags](scan-start.md) · [Timeouts and faults](error-handling.md)

There are two independent exchanges. OPC UA transfers measurements between Python and CODESYS on the Pi. TCP transfers commands and feedback between CODESYS and the ESP32. A measurement request, a motion target and a TCP packet each have their own identifier.

## OPC UA contract

[contract.py](../python/contract.py) defines 31 PLC inputs to Python and 32 Python outputs. [opc.py](../python/opc.py) resolves the namespace index for each session and appends the field name to the string NodeId prefix.

| Setting | Value |
|---|---|
| Server | `opc.tcp://127.0.0.1:4840` |
| Namespace URI | `CODESYSSPV3/3S/IecVarAccess` |
| NodeId string prefix | `\|var\|CODESYS Control for Raspberry Pi 64 SL.Application.Vision.` |
| Type mapping | BOOL → Boolean, INT → Int16, UINT → UInt16, UDINT → UInt32, REAL → Float |

All names below are relative to `Vision.`. Python reads PLC fields and can write only names in `OUTPUTS`. Its startup check reads both groups. The operator can read additional PLC symbols, including the committed paper dimensions.

| Owner | Type | Fields |
|---|---|---|
| PLC | BOOL | Enable, DetectEdge, DetectCorner, CornerSaved, ResetTracking, Clockwise, Stationary, PaperCornersValid |
| PLC | INT | State, Mode, Phase, SearchIndex, PaperCornerCount, LastError |
| PLC | UDINT | RequestID |
| PLC | REAL | ActualX, ActualY, DirX, DirY, StepMM, Tolerance, ActiveX, ActiveY, C1X, C1Y, C2X, C2Y, C3X, C3Y, C4X, C4Y |
| Python | BOOL | Ready, Error, ResetTrackingAck, PaperDetected, EdgeDetected, EdgeCentered, CornerDetected, CornerCentered, TargetValid, AllowTargets |
| Python | UINT | Heartbeat |
| Python | INT | Kind |
| Python | UDINT | AckID, ResultID, FrameID, SessionID |
| Python | REAL | PoseX, PoseY, EdgeAngle, OffsetX, OffsetY, TargetX, TargetY, TangentX, TangentY, OutX, OutY, Width, Height, CenterX, CenterY, Orientation |

Coordinates, dimensions and offsets use mm. Direction vectors are unitless. Angles use degrees. The client checks each read status and variant type, rejects missing values and non-finite REALs, and checks the status of every write. It does not silently substitute zeros for a failed read.

## One observation and one move

```mermaid
sequenceDiagram
    participant V as Python
    participant P as PLC
    participant E as ESP32
    E-->>P: Three fresh released stationary reports
    Note over P: Settle 300 ms
    P->>V: ResetTracking true and RequestID N
    V-->>P: ResultID 0, AckID N, ResetTrackingAck true
    P->>V: ResetTracking false
    V-->>P: ResetTrackingAck false, AckID N
    P->>V: State 64 with requested phase
    Note over V: Process fresh frames at this position
    V-->>P: ResultID 0, then FrameID and payload
    V->>P: Re-read PLC inputs
    V-->>P: Commit ResultID N if still current
    opt PLC accepts a movement
        P->>E: Fixed XY, speed, TargetID M, sequence S
        E-->>P: Sequence S, accepted M, motion status
        loop While move is requested
            P->>E: Same target M, next sequence
            E-->>P: Matching sequence, ID, status and position
        end
        Note over P: Require two fresh complete and idle reports
        P->>E: Clear target request
        E-->>P: Released and stationary
    end
```

### What makes a result current?

1. Python sets a random nonzero `SessionID` on connection. The PLC latches it at start. A changed session aborts an active run. `Heartbeat` is a wrapping 16-bit liveness counter.
2. The PLC increments `RequestID` for each independent observation, skipping zero. Python clears its tracker, `ResultID` and proposal flags, writes `AckID` and raises `ResetTrackingAck`. After the PLC lowers the reset request, Python lowers the acknowledgement. FB400 captures the baseline `FrameID`.
3. At state 64 Python requires an enabled, stationary, acknowledged request with reset released and the appropriate detection gates. Phase 5 can validate saved points with the detection gates off.
4. Python invalidates the result, writes the frame ID and payload, then reads the PLC inputs again. A changed input snapshot or age above 0.30 s prevents the final commit. The application also invalidates an unconsumed result after 0.30 s from capture.
5. FB400 checks `ResultID = AckID = RequestID ≠ 0`, a frame ID different from the baseline, reset acknowledgement low and `PoseX/Y` within 0.01 mm per axis of the current position. `TargetValid` is an additional requirement for movement. Detection-only, centered and rectangle results can be valid observations without authorizing a move.

A multi-field OPC UA write should not be treated as one atomic transaction. `ResultID` is the commit marker. A proposal coordinate can remain populated after its marker clears.

| `Kind` | Meaning | Expected action |
|---:|---|---|
| 0 | Wait or cleared | Continue sampling. No decision is committed for WAIT. |
| 1 | Search waypoint | Move to the next raster position |
| 2 | Edge projection | Confirm alignment or center on the edge |
| 3 | Step | Advance on the selected edge |
| 4 | Corner | Confirm, approach or save the junction |
| 5 | Rectangle | Check and store final measurements |
| 6 | Rejected geometry | Fault 130 |
| 7 | Search exhausted | Fault 131 |
| 8 | Boundary found | Measure again here in alignment phase |

## TCP transport

[FB200](../plc/st/FB200_TCP_ESP.impl.st) is the client. The [ESP32](../esp32/src/main.cpp) listens at `192.168.0.154:2001` using a W5500. One client owns the connection. The server continues accepting and closing extra connections so a listening socket can be maintained. There is no PLC source IP check in `serviceTcp()`.

FB300 prepares a command, requests a write, waits for a validated response and then processes status. FB200 accumulates partial reads until the reply reaches 28 bytes. The ESP32 reads only when at least 30 bytes are available. TCP segment boundaries need not coincide with command boundaries.

The two endpoints use their in-memory layouts, little-endian on the specified platforms. Offsets below are **bytes from zero**. Fields are unsigned 16-bit unless indicated. The firmware checks the two total sizes with `static_assert`.

### PLC to ESP32 · 30 bytes

[Command structure](../plc/st/TCP_ESP_SND.st) · [Frame builder](../plc/st/FB300_ESP_Cmd.impl.st)

| Offset | Field | Meaning |
|---:|---|---|
| 0 | `CommandStw` | Control word |
| 2 | `CommandPointFlags` | Drawing flags, bits 0 end of contour, 1 pen down, 2 end of drawing |
| 4, 6 | `CommandContourNum`, `CommandPointNum` | Drawing indexes. Scan ownership sets the point number to 9999. |
| 8 | `CommandSpeed` | Drawing feed in mm/min |
| 10, 12 | `CommandCoord_X`, `CommandCoord_Y` | Drawing point, 0.01 mm/count |
| 14 | `CommandManMoveSpeed` | Manual and homing feed, mm/min |
| 16, 18 | `CommandTargetX`, `CommandTargetY` | Absolute carriage target, 0.01 mm/count |
| 20 | `CommandTargetMoveSpeed` | Target feed, mm/min |
| 22 | `CommandMagic` | `0x5636` |
| 24 | `CommandSequence` | Incremented for each new command frame |
| 26 | `CommandTargetID` | Nonzero ID for the active target |
| 28 | `CommandCRC` | CRC over bytes 0–27 |

Control bits 0 and 1 indicate **released** Stop and E-stop. Bit 2 selects drawing, 3 motion enable, 4 home, 5 clean, 6 manual pen down, 7–10 jog +X/−X/+Y/−Y, 11 target request, 12 target pen down and 13 scan target. During scan ownership FB300 keeps bits 0, 1 and 3 with mask `0x000B`. It adds `0x2800` for a permitted scan move.

### ESP32 to PLC · 28 bytes

[Response structure](../plc/st/TCP_ESP_RCV.st)

| Offset | Field | Meaning |
|---:|---|---|
| 0, 1 | `ResponseZswByte1`, `ResponseZswByte2` | Two BYTEs of machine status |
| 2 | `ResponseNumExpected` | Next drawing point expected |
| 4, 6 | `ResponseLastContRcv`, `ResponseLastContDone` | Last received and completed contour |
| 8 | `ResponseCurrPoint` | Current drawing point |
| 10, 12 | `ResponseCoord_X`, `ResponseCoord_Y` | Counted axis position, 0.01 mm/count |
| 14 | `ResponsePointsInBuffer` | Buffered drawing points |
| 16 | `ResponseErrorCode` | ESP32 diagnostic code |
| 18 | `ResponseDrawingState` | USINT, 0 idle, 1 drawing, 2 interrupted, 3 finished |
| 19 | `ResponseMotion` | BYTE of motion flags |
| 20 | `ResponseTargetID` | Accepted target ID, otherwise 0 |
| 22 | `ResponseSequence` | Echo of the command frame sequence |
| 24 | `ResponseMagic` | `0x3656` |
| 26 | `ResponseCRC` | CRC over bytes 0–25 |

| Bit | `ResponseZswByte1` | `ResponseZswByte2` | `ResponseMotion` |
|---:|---|---|---|
| 0 | Buffer has room | Drawing active | Target accepted |
| 1 | Ready for enable | Home X | Complete and not busy |
| 2 | Drivers enabled | Home Y | Busy |
| 3 | Stop active | X limit | Idle |
| 4 | E-stop active | Y limit | Tripped |
| 5 | Pen down | Automatic drawing mode | Referenced |
| 6 | Can continue drawing | Homing | Blocked |
| 7 | Can start new drawing | Manual mode | Unused |

The CRC starts at `0xFFFF`. For each byte the code XORs it into the low byte and performs eight right shifts with reflected polynomial `0xA001` when the outgoing bit is one. There is no final XOR. The first valid sequence on a fresh session establishes a baseline. Later frames must advance by one modulo 65536. FB200 checks the reply magic, CRC, matching sequence and both contour numbers at most 700 before publishing the reply.

## Completion and release

FB100 increments the nonzero target ID on the rising edge of `DB.MoveToTargetCmd`. During motion the command sequence advances, but the ID, XY, speed and scan/pen selection remain fixed. The ESP32 rejects changes to those fields while a target is accepted. It also checks nonzero speed and ID, conflicting bits and, for scan moves, reference, limits, pen-up request, travel and the 3000 mm/min ceiling.

The requested speed is converted to major-axis steps per second using `speed × 80 / 60`. At 3000 mm/min this is 4000 steps/s, a nominal 250 µs period before timer and pulse handling. The 10 µs interrupt also handles the falling edge. This setting controls the dominant axis. Actual path speed depends on direction and pulse timing.

The firmware marks a zero-distance target done without stepping. Otherwise completion follows the commanded step counts. Busy includes an active move, pending or high pulses, a pending target and pen movement. FB400 requires two fresh reports with matching target ID, acceptance, completion, stationary status and XY within 0.02 mm per axis. It then releases the command and waits for three released stable reports before measuring again. [Error handling](error-handling.md) covers loss of acknowledgement, feedback and watchdog expiry.
