# Architecture

[Home](../README.md) · [Communication](communication.md) · [Scan sequence](scan-sequence.md)

## System Overview

The machine vision system is implemented on a Raspberry Pi 5, where Python, CODESYS Soft PLC and Ignition Gateway run simultaneously.

The camera is mounted on the moving carriage of the XY plotter. Instead of capturing the entire sheet in a single image, the system moves along the paper boundaries, detects corners and records their positions in machine coordinates.

The system does not combine individual images into a larger image.

## System Architecture

```mermaid
flowchart TB
    Camera[USB Camera] -->|USB| Python

    subgraph Pi[Raspberry Pi 5]
        Python[Python / OpenCV]
        Dashboard[Flask Dashboard]
        PLC[CODESYS Soft PLC]
        HMI[Ignition Gateway]

        Python --> Dashboard
        Python <-->|OPC UA| PLC
        HMI <--> PLC
    end

    PLC <-->|TCP/IP Ethernet| ESP32
    ESP32 --> Drivers[Stepper Motor Drivers]
    ESP32 --> Pen[Pen Servo]
    Sensors[Home and Limit Switches] --> ESP32
```

The system responsibilities are divided into three main levels:

| Component | Responsibility |
|---|---|
| Python / OpenCV | Image processing, edge and corner detection, coordinate calculations and target generation. |
| CODESYS PLC | Scanning sequence, movement control, data validation and storage of measurement results. |
| ESP32 | Stepper motor control, pen control, position counters and limit switch monitoring. |

Python calculates where the machine should move, the PLC decides when movement is allowed, and the ESP32 executes the movement.

## PLC Program

The PLC program is written in Structured Text (ST) using CODESYS.

The main cyclic task, `Main_OB1`, is configured with a 4 ms interval and priority 1.

| Program or data structure | Description |
|---|---|
| [DB](../plc/st/DB.st) | Operator commands, machine settings and status. |
| [Vision](../plc/st/Vision.st) | Machine vision commands, measurements, target coordinates and paper geometry. |
| [FB100_Logic_Call](../plc/st/FB100_Logic_Call.impl.st) | Main program that coordinates the PLC logic and calls the other blocks. |
| [FB200_TCP_ESP](../plc/st/FB200_TCP_ESP.impl.st) | TCP communication with the ESP32. |
| [FB300_ESP_Cmd](../plc/st/FB300_ESP_Cmd.impl.st) | Preparation of commands and processing of ESP32 responses. |
| [FB400_Vision](../plc/st/FB400_Vision.impl.st) | Machine vision scanning sequence and measurement processing. |

During scanning, automatic drawing, manual movement and pen control commands are blocked to prevent conflicting commands.

All scanning movements are performed using absolute XY coordinates with the pen raised.

## Python Application

The Python application uses OpenCV for image processing and OPC UA for communication with the PLC.

| File | Description |
|---|---|
| [vision_plc_v6.py](../python/vision_plc_v6.py) | Main application, camera acquisition and PLC communication. |
| [geometry.py](../python/geometry.py) | Edge and corner detection, coordinate transformations and paper geometry calculations. |
| [planner.py](../python/planner.py) | Calculation of the next scanning position. |
| [contract.py](../python/contract.py) | Definition of OPC UA variables and data types. |
| [opc.py](../python/opc.py) | OPC UA communication. |
| [dashboard.py](../python/dashboard.py) | Flask-based web interface for visualizing image processing results. |

The Flask dashboard is used for monitoring and debugging. It does not directly control the machine or start the scanning process.

## ESP32 Motion Controller

The [ESP32 firmware](../esp32/src/main.cpp) receives movement commands from the PLC through a TCP connection using the W5500 Ethernet module.

The ESP32 is responsible for:

- Generating STEP and DIR signals for the stepper motor drivers.
- Coordinating movement along the X and Y axes.
- Controlling the pen servo.
- Monitoring home and limit switches.
- Maintaining position counters.
- Reporting movement status and position to the PLC.

Motor pulse generation is handled by a hardware timer with a 10 µs interrupt interval.

Coordinated XY movement is implemented using the Bresenham algorithm.

## System Operation

The scanning process follows a repeated sequence:

1. The PLC requests a measurement from Python.
2. Python processes the camera image.
3. Python calculates the next target position.
4. The PLC validates the target and sends a movement command to the ESP32.
5. The ESP32 executes the movement.
6. The PLC confirms that movement is complete.
7. Python processes a new image at the new position.

This process continues until the paper boundaries and corners have been identified.

The final paper dimensions, center position and rotation angle are stored in the PLC.

Python does not communicate directly with the ESP32. All movement commands are managed by the PLC.
