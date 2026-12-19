# XY Plotter Machine Vision

A carriage-mounted camera finds the edges of a rectangular sheet, follows its perimeter and measures four corners in the plotter's pen coordinate system. The sheet can be rotated. Each corner must be visible and reachable within the calibrated travel.

**Start here** · [Install the components](docs/setup.md) · [Check the calibration](docs/calibration.md) · [Start and monitor a scan](docs/scan-start.md)

> **Before enabling motion**  
> The PLC project initializes all three commissioning flags to `TRUE`. They are writable settings. They do not prove that a watchdog, an interlock or a physical stop works. Keep the machine disarmed until the checks in the [start procedure](docs/scan-start.md) have been completed on the installation.

## How a sheet is measured

1. The PLC starts at home and requests observations at stationary positions. If the first view contains no usable boundary, the carriage follows a fixed search pattern.
2. Python enhances local contrast, finds edges and fits straight lines. Five processed frames must agree before a boundary or a junction is confirmed.
3. The PLC accepts one absolute target at a time. The ESP32 generates steps. After each move the PLC checks completion, waits for a stable position and requests fresh measurements.
4. At each corner the system refines the intersection and applies the camera-to-pen offset once. After the fourth corner, Python checks the rectangle and the PLC stores its width, height, center and orientation.

The [dashboard](docs/machine-vision.md) shows one camera view at four processing stages. It also shows the current PLC state, selected edge, travel direction, target and saved corners.

## Components

| Component | Implementation | Responsibility |
|---|---|---|
| Vision | Raspberry Pi 5, V4L2 USB camera, Python, OpenCV, NumPy, asyncua and Flask | Capture, geometry, target proposals and dashboard |
| Machine control | CODESYS Control for Raspberry Pi 64 SL on the Pi | Sequence, permissions, target ownership, timeouts and final results |
| Motion | ESP32, W5500 Ethernet, stepper drivers, pen actuator and home/limit inputs | TCP server, step generation, local checks and feedback |

```mermaid
flowchart LR
    Camera[USB camera] --> Python[Python and OpenCV]
    Python <-->|OPC UA| PLC[CODESYS PLC]
    PLC <-->|TCP 2001| ESP[ESP32 and W5500]
    ESP --> Axes[XY axes and pen]
    Inputs[Home and limit inputs] --> ESP
    Python --> Web[Vision dashboard]
```

## Repository

| Directory | Contents |
|---|---|
| [plc/](plc/) | CODESYS native [import file](plc/xy_plotter.export) and [Structured Text](plc/st/) from PLC revision 4 |
| [esp32/](esp32/) | REV14 [PlatformIO environment](esp32/platformio.ini) and [firmware](esp32/src/main.cpp) |
| [python/](python/) | Vision V6 [application](python/vision_plc_v6.py), algorithms, OPC UA client, web server and dependency lists |
| [docs/](docs/) | Engineering and operator guides |

## Operating limits

- Automatic carriage targets cover X 0–262.65 mm and Y 0–274.35 mm. The camera offset and image mask further restrict usable sheet placement.
- The detector needs sustained contrast on both sides of an edge. Glare, shadows, short visible segments and clutter can prevent confirmation.
- The position comes from counted step pulses. There is no independent axis encoder check in these sources.
- The dashboard can retain an earlier frame. Use the current PLC run status and `Vision.PaperCornersValid` to decide whether to use the result.

## Engineering guides

| Task | Guide |
|---|---|
| Trace responsibility and signal ownership | [Architecture](docs/architecture.md) |
| Understand the four camera panels and detection settings | [Machine vision](docs/machine-vision.md) |
| Follow the seven modes and PLC state transitions | [Scan sequence](docs/scan-sequence.md) |
| Convert a pixel position to a pen coordinate | [Calibration](docs/calibration.md) |
| Decode OPC UA results, TCP frames and completion signals | [Communication](docs/communication.md) |
| Diagnose a failed scan or lost connection | [Error handling](docs/error-handling.md) |
| Install the Pi, PLC and ESP32 software | [Setup](docs/setup.md) |
| Check permissions, start mode 7 and monitor results | [Scan start](docs/scan-start.md) |

## Video Demonstrations

Video demonstrations of the XY Plotter system, including automatic drawing execution, Ignition Perspective HMI operation, manual control, I/O monitoring, alarms, and execution history.

**YouTube Playlist:** [XY Plotter | Ignition SCADA & CODESYS SoftPLC](https://youtube.com/playlist?list=PLIazfT3GoNm0&si=kH6dBI53U73QOxEo)

