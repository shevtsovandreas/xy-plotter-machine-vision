# Error Handling and Recovery

[Home](../README.md) · [Scan start](scan-start.md) · [Communication](communication.md) · [PLC vision logic](../plc/st/FB400_Vision.impl.st)

## Error Handling Overview

The system continuously monitors communication, machine status, movement completion and image processing results.

If an error occurs during scanning, the PLC cancels the movement request, terminates the scanning sequence and stores the corresponding error code.

An interrupted scan does not resume automatically. After resolving the problem, the operator must start a new scan.

## Diagnostic Variables

The following variables can be used to identify the source of a problem:

| Variable | Description |
|---|---|
| `DB.VisionScanError` | Indicates a scanning error. |
| `Vision.LastError` | PLC scan error code. |
| `Vision.Ready` | Python application ready status. |
| `Vision.Error` | Python application error status. |
| `Vision.Heartbeat` | Python communication monitoring. |
| `FB100_Logic_Call.EspCommLost` | Communication with the ESP32 is lost. |
| `RCV_ESP_Buffer.TCP_ESP_RCV.ResponseErrorCode` | Error code reported by the ESP32. |
| `FB100_Logic_Call.FB400_Vision.LastErrorState` | PLC sequence state in which the error occurred. |

Communication status should be checked before interpreting the last received diagnostic values.

## PLC Error Codes

### Machine and Communication Errors

| Code | Description |
|---:|---|
| 101 | Emergency stop activated during scanning. |
| 102 | Scan command removed before completion. |
| 103 | Conflicting machine command or invalid start condition. |
| 104 | Movement permission is missing. |
| 105 | Python application or OPC UA communication error. |
| 106 | Communication with the ESP32 is lost. |
| 107 | X or Y limit switch activated. |
| 108 | Invalid ESP32 or machine status. |
| 109 | Current position is outside the working area. |
| 118 | Motion controller is not ready for scanning. |
| 120 | Invalid scanning parameters. |
| 121 | Machine is not in the required home position. |

### Movement and Timeout Errors

| Code | Description |
|---:|---|
| 110 | Maximum scanning time or number of movements exceeded. |
| 111 | Paper search timeout. |
| 112 | Movement command not acknowledged. |
| 113 | Movement completion timeout. |
| 114 | Machine preparation or release timeout. |
| 115 | Image processing or measurement timeout. |
| 116 | Machine moved or lost its stationary condition during measurement. |
| 117 | Measurement result validation timeout. |
| 122 | Movement acknowledgement lost. |
| 123 | Reported position does not match the requested target. |

### Machine Vision Errors

| Code | Description |
|---:|---|
| 130 | Geometry or target rejected by Python. |
| 131 | Paper boundary not found within the search area. |
| 132 | Invalid corner position or movement direction. |
| 133 | Duplicate, excess or unreachable paper corner. |
| 134 | Unexpected or invalid measurement result. |
| 135 | Movement target rejected by the PLC. |
| 136 | Maximum number of centering corrections exceeded. |
| 140 | Invalid PLC sequence state. |

## ESP32 Error Codes

The ESP32 reports its own diagnostic codes independently of the PLC scanning errors.

| Code | Description |
|---:|---|
| 0 | No error reported. |
| 1000 | Drawing buffer cleared (temporary status). |
| 2000 | X-axis limit switch activated. |
| 2001 | Y-axis limit switch activated. |
| 3000 | Emergency stop active. |
| 3001 | Movement interrupted (temporary status). |
| 4000 | Motion controller fault (trip). |
| 4001 | Coordinated movement blocked. |

Error 4000 may occur after a new connection, communication loss, watchdog timeout or an invalid movement command.

## Timeouts and System Limits

The following limits are used to prevent the system from waiting indefinitely for communication, measurements or movement completion.

| Parameter | Value |
|---|---:|
| Maximum camera frame and result age | 300 ms |
| Python heartbeat timeout | 1 s |
| PLC-to-ESP32 feedback timeout | 250 ms |
| ESP32 communication watchdog | 400 ms |
| Measurement timeout | 8 s |
| Movement acknowledgement timeout | 2 s |
| Movement completion timeout | 60 s |
| Paper search timeout | 6 min |
| Maximum scanning time | 20 min |
| Maximum accepted movements per scan | 180 |
| Maximum centering corrections | 6 |

If communication with the ESP32 is lost, its internal watchdog stops motor pulse generation, disables the motor drivers and cancels the active movement.

## Troubleshooting

| Problem | Recommended checks |
|---|---|
| Camera does not detect the paper | Lighting, reflections, background contrast, camera connection and image processing parameters. |
| Edge or corner cannot be centered | Camera calibration, paper movement, image stability and centering tolerance. |
| Python communication error | Python application status, OPC UA connection and heartbeat. |
| ESP32 communication error | Ethernet connection, IP address, TCP connection and controller status. |
| Movement does not complete | Motor drivers, mechanical obstruction, limit switches and reported position. |
| Incorrect paper dimensions | Camera calibration, camera-to-pen offset, mechanical repeatability and detected corners. |
| Scan cannot be started | Home position, movement permissions, active errors and conflicting commands. |

## Error Recovery

After an error occurs:

1. Stop the machine using the appropriate stop procedure.
2. Identify the error code and determine its cause.
3. Check the machine, camera and communication status.
4. Resolve the problem and verify that the motion controller is ready.
5. Verify the machine reference and home position.
6. Start a new scanning sequence.

Reconnecting Python or the ESP32 does not automatically resume an interrupted scan.

## Diagnostic Logs

Additional diagnostic information is available through:

- **Python log:** `python/logs/vision.log`
- **ESP32 serial monitor:** 115200 baud.
- **CODESYS:** FB400 sequence history and diagnostic variables.
- **Flask dashboard:** image processing status and PLC error information.

The Python log contains camera, OPC UA and image processing diagnostics.

The PLC also stores the last 64 sequence transition events, which can be inspected in CODESYS for more detailed troubleshooting.

## Measurement Validity

An error during an active scan invalidates the current measurement results.

Previous measurement values may remain stored if a new scan is rejected before starting. Always check the scan completion and measurement validity flags before using the calculated paper dimensions.

A new accepted scan clears the previous results and error status.

The communication watchdogs and software interlocks described here are functional protection mechanisms and should not be considered a replacement for a dedicated machine safety system.
