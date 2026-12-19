# Error handling and recovery

[Home](../README.md) · [Scan start](scan-start.md) · [Protocol](communication.md) · [FB400 checks](../plc/st/FB400_Vision.impl.st)

## Read the right diagnostic

| Value | Meaning |
|---|---|
| `DB.VisionScanError` and `Vision.LastError` | Outcome and numeric fault of the PLC scan |
| `Vision.Ready` and `Vision.Error` | Health reported by the Python process. Check the heartbeat as well. A broken connection can prevent the last health update. |
| `FB100_Logic_Call.EspCommLost` | PLC lacks recent, validated motion feedback |
| `RCV_ESP_Buffer.TCP_ESP_RCV.ResponseErrorCode` | Last reported controller error. Check feedback freshness before interpreting it. |
| `FB100_Logic_Call.FB400_Vision.LastErrorState` | Internal state where the fault occurred. Inspect in CODESYS. |

An error records the state and code, drops the move request, disarms the scan and enters state 11. FB400 requests Stop for a motion mode or command conflict. An active scan fault invalidates the rectangle. A rejected start can preserve an older rectangle. The next **accepted** start clears the PLC results and previous error. A successful test mode does not necessarily produce a rectangle.

## PLC fault reference

Only assigned codes are listed. The PLC evaluates several checks each cycle. The first failing condition can mask others.

| Code | Trigger | First check |
|---:|---|---|
| 101 | E-stop command during a run | Physical emergency circuit and PLC command |
| 102 | Scan request removed before completion | UI command lifetime or deliberate cancellation |
| 103 | Competing command, active target at start or E-stop at start | Jog, drawing, manual target, home, clean, transfer and pen requests |
| 104 | Motion permission missing | Arming, verification flags, `MoveCmd`, Stop, E-stop and Python `AllowTargets` |
| 105 | Missing heartbeat, unhealthy vision or session mismatch | Camera, OPC UA and Python restart history |
| 106 | No valid ESP feedback in a measurement mode | TCP connection and fresh replies |
| 107 | X or Y limit active in a motion mode | Physical position and switch state |
| 108 | ESP error, trip, block, missing reference, pen down, E-stop feedback or drawing active | `ResponseErrorCode`, motion bits, status bytes and drawing state |
| 109 | Actual position outside travel | Reference, scaling and last valid feedback |
| 110 | Overall timeout or move limit | 20 minute run timer or 180 accepted moves |
| 111 | Search timed out | 6 minute search timer, camera contrast and raster coverage |
| 112 | Target not acknowledged in time | Command ID and motion acceptance bit |
| 113 | Movement timed out | 60 second timer, busy status and reported position |
| 114 | Drive release or preparation for reset timed out | Three fresh identical reports, driver release, old result and acknowledgement |
| 115 | Reset or measurement timed out | Determine whether state 62, 63 or 64 stalled |
| 116 | Drive no longer released or position drifted during observation | Stationary feedback and changes above 0.01 mm per axis |
| 117 | Changed frame and matching result ID persisted until the commit timer expired | Check pose, baseline, acknowledgement and commit consistency |
| 118 | Drive not released at start or ESP Stop active | Idle, enabled, accepted, complete and Stop bits |
| 120 | Mode, step, tolerance or speed outside accepted range | [Configuration table](scan-start.md) |
| 121 | Full scan started without a valid home condition | Link, both home inputs and actual XY within 0.02 mm of zero |
| 122 | Previously received target acknowledgement disappeared | Target ID, acceptance and unexpected reset |
| 123 | Completed or released position differs from target | Compare both axes to `ActiveX/Y` within 0.02 mm |
| 130 | Python returned rejection kind 6 | Python rejection text, travel or rectangle geometry |
| 131 | Search exhausted | No usable boundary after all raster points |
| 132 | Corner target, turn or outgoing direction invalid | Travel and directed line geometry |
| 133 | Duplicate, excess or unreachable corner | Saved point count, separation and pen offset |
| 134 | Unexpected result for the phase or invalid final payload | Kind, phase, direction, dimensions and counts |
| 135 | Proposed move failed PLC acceptance | Permission, release, validity, travel, ID and length above 0.02 mm through 125 mm |
| 136 | More than six centering corrections | Calibration, slipping paper, target stability and tolerance |
| 140 | Unrecognized PLC state | Inspect the transition history and loaded project |

### Example · error 115

A good camera image does not prove that the handshake finished. Read `LastErrorState` before restarting.

- **62** — Python must see `ResetTracking` and return `ResetTrackingAck = TRUE` with matching `AckID` and zero `ResultID`. Check node access and the live Python session.
- **63** — The PLC has lowered the request. Check that Python lowered its acknowledgement while retaining the correct ID.
- **64** — Compare the actual and observed pose, request and result IDs and frame baseline. Look for unstable lines, weak contrast, a masked intersection or a missing expected corner.

The 8 s measurement timer covers states 62–64 **together**. A separate Python message after 6 s of waiting in measurement is a diagnostic. FB400 owns the abort. The 150 ms commit check starts when the frame differs from the baseline in state 64. It requires a matching result ID to trigger fault 117.

## Communication and motion time limits

| Layer | Time | Behavior |
|---|---:|---|
| Python | 0.30 s | Camera freshness and result age limit |
| Dashboard | 3 s | Maximum retained snapshot age before the waiting display. The motion protocol uses its own shorter limits. |
| Python | 2 s | Configured OPC client timeout and delay before retrying a failed camera |
| Python | 0.5–8 s | OPC reconnect delay doubles after failures and resets after successful cycles |
| FB400 | 1 s | No heartbeat change clears heartbeat validity |
| FB100 | 250 ms | No valid new ESP reply clears feedback validity. A disconnected client also clears it. |
| FB200 | 300 ms | No receive indication in the connected state starts closure |
| ESP32 | 400 ms | First complete command deadline and maximum interval since the last valid frame |
| FB200 | 5.1 s / 5 s | Connect attempt timeout and separate close/retry delay |
| FB400 | 4 s | Combined states 60 and 61, including settling and waiting for previous reset/result clearance |
| FB400 | 2 s / 60 s | Target acceptance timeout and total time in state 6 |

## ESP32 diagnostics

| `ResponseErrorCode` | Meaning |
|---:|---|
| 0 | No currently reported error |
| 1000 | Buffer cleaned, transient |
| 2000 / 2001 | X / Y limit input active |
| 3000 | E-stop active |
| 3001 | Motion interrupted, transient |
| 4000 | Trip latched. Possible causes include initial connection, watchdog expiry or invalid target. |
| 4001 | Coordinated motion blocked |

Transient indications use a 500 ms window. The firmware prioritizes some faults over others. Inspect the input and motion bits as well.

The timer interrupt checks command age independently of the main loop. On expiry it lowers both STEP outputs, disables the drivers and cancels the move permit. The main loop also handles closed sockets, link loss, invalid frames, send failure and a silent first client. `linkFault()` stops motion, invalidates the sequence and closes the socket. A partial command does not refresh the watchdog.

## Recover deliberately

1. Follow the machine's stop procedure. Identify the cause before enabling motion. Record the fault, state, last position, target and IDs.
2. Check the physical inputs and network. At 115200 baud look for `TCP LISTEN 2001`, `TCP connected socket` or a disconnect reason. A responding IP address alone does not confirm TCP data exchange.
3. Wait for valid command/reply traffic. A new session begins tripped. With the machine secured, use the normal neutral Stop condition with E-stop released and no motion requests. Confirm that the trip and blocked bits clear.
4. Verify reference and home, recheck permissions and issue a new start. A reconnect does not resume the previous scan.

The Python log is `python/logs/vision.log` with timestamps, severity, 5,000,000 bytes per file and five backups. The 64-entry FB400 ring stores cycle, source and destination states, reason, fault, request, actual and active XY, acknowledgement and completion. Inspect `EventHead` and the `Event...` arrays on the FB400 instance in CODESYS. The dashboard's `lastPLCError` is a PLC code. For camera and OPC exceptions use the Python log.
