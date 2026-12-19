# Architecture

[Home](../README.md) · [Signals and frames](communication.md) · [Scan sequence](scan-sequence.md)

The camera moves with the carriage. A single view can show one edge, two edges meeting at a corner, or no boundary. The system builds a list of measured points in machine coordinates. It does not stitch images into a large picture.

## Control boundary

```mermaid
flowchart TB
    HMI[Operator interface or CODESYS] -->|Configuration and start| DB[DB]
    subgraph Pi[Raspberry Pi 5]
        subgraph VisionApp[Python process]
            Cam[Camera reader] --> Fit[Detection and tracking]
            Fit --> Plan[Planner]
            Fit --> View[Flask dashboard]
            Plan --> View
        end
        subgraph PLC[CODESYS application]
            DB --> Logic[FB100 logic call]
            Logic --> Scan[FB400 vision sequence]
            Scan -->|Move request| Logic
            Logic --> Cmd[FB300 command builder]
            Cmd <--> Net[FB200 TCP client]
            Net -->|Validated feedback| Logic
            Scan -->|Results| GVL[Vision]
            GVL --> Scan
        end
        Plan <-->|OPC UA| GVL
    end
    USB[USB camera] --> Cam
    Net <-->|Ethernet| MCU[ESP32 TCP server]
    MCU --> Drives[Step and direction drivers]
    Switches[Home and limit switches] --> MCU
    GVL -->|Measurements| HMI
```

The arrows show data dependencies. The PLC controls **when** to observe and **whether** to move. Python computes **where** the next observation should be made. The ESP32 generates the motion and reports what its counters and switches indicate.

## One PLC task

The exported `Main_OB1` task has a 4 ms interval and priority 1. It calls [FB100_Logic_Call](../plc/st/FB100_Logic_Call.impl.st), declared as a `PROGRAM`. A PLC task cycle and a round trip over TCP have different durations. The PLC counts only fresh replies where the sequence requires independent reports.

| Object | Role in one cycle |
|---|---|
| [DB](../plc/st/DB.st) | Operator commands, scan settings, commissioning flags and run status. |
| [Vision](../plc/st/Vision.st) | PLC requests, camera results, accepted target, corner storage and final geometry. |
| [FB100_Logic_Call](../plc/st/FB100_Logic_Call.impl.st) | Reads the previous validated reply, updates position and freshness, arbitrates manual versus scan ownership and calls the other blocks. |
| [FB400_Vision](../plc/st/FB400_Vision.impl.st) | Checks start conditions, selects a phase, requests each measurement, latches valid targets, checks completion and records corners. |
| [FB300_ESP_Cmd](../plc/st/FB300_ESP_Cmd.impl.st) | Assembles one command and its CRC, requests transmission, waits for a response and decodes status. It also handles the separate drawing protocol. |
| [FB200_TCP_ESP](../plc/st/FB200_TCP_ESP.impl.st) | Uses Net Base Services to connect, write, collect partial reads, validate frames and reconnect. |

FB100 manages motion control between drawing and machine vision scanning. During scanning, drawing, manual movement and pen control commands are inhibited to prevent conflicting commands. The scanning algorithm uses individual absolute XY movements with the pen raised. Automatic drawing must remain disabled throughout the scanning process.

## Python process

| Module | Responsibility |
|---|---|
| [vision_plc_v6.py](../python/vision_plc_v6.py) | Runs the V4L2 reader, the asynchronous PLC session, frame freshness checks, reset handshake, logging and the dashboard thread. |
| [geometry.py](../python/geometry.py) | Converts pixels to machine coordinates, fits boundaries, confirms corners and validates a rectangle. |
| [planner.py](../python/planner.py) | Selects a candidate according to the requested phase and returns a decision, a possible XY target and supporting geometry. |
| [contract.py](../python/contract.py) and [opc.py](../python/opc.py) | Define the typed OPC UA interface, resolve node IDs, check each result and limit writes to the Python-owned Vision fields. |
| [dashboard.py](../python/dashboard.py) | Builds the four-panel image and read-only web endpoints. It has no scan-start or motor command handler. |

## Motion controller

[ESP32 firmware](../esp32/src/main.cpp) accepts one TCP client. Its main loop samples inputs, handles frames, updates the pen and starts moves. A 1 MHz timer invokes `motionTick()` every 10 µs. A Bresenham accumulator distributes minor-axis pulses across the major-axis steps. The firmware updates its position counters as pulses finish.

## Three different coordinate values

| Quantity | Example | Lifetime |
|---|---|---|
| Python proposal | `Vision.TargetX` | Meaningful for the current committed observation. The number can remain visible after its validity clears. |
| PLC move | `Vision.ActiveX` | Frozen for state 6. It also serves as the last target for subsequent checks. |
| Sheet result | `Vision.C1X`, `Vision.PaperWidth` | Stored in the pen coordinate system. Read the current run's completion and validity flags first. |

The ESP32 has no camera input. Python has no TCP motor connection. If an image loses the edge during an accepted move, the target stays fixed. Loss of a required health signal, a stop, a motion fault or a timeout can still abort the run.
