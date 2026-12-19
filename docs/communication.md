# Communication and Motion Completion

[Home](../README.md) · [Start and monitoring tags](scan-start.md) · [Timeouts and faults](error-handling.md)

## Communication Overview

The system uses two communication protocols:

- **OPC UA** — communication between Python and CODESYS on the Raspberry Pi 5.
- **TCP/IP** — communication between CODESYS and the ESP32 through the W5500 Ethernet module.

Python is responsible for image processing and calculating the next target position. The PLC manages the scanning sequence, validates the received data and controls movement through the ESP32.

The ESP32 generates stepper motor pulses and reports the current calculated position and motion status to the PLC.

## OPC UA Communication

Python communicates with the CODESYS OPC UA server running on the same Raspberry Pi.

| Parameter | Value |
|---|---|
| Server address | `opc.tcp://127.0.0.1:4840` |
| Namespace | `CODESYSSPV3/3S/IecVarAccess` |
| PLC variable structure | `Vision` |

The PLC sends the current machine position, scanning state and measurement requests to Python.

Python returns the image processing results, including:

- Paper, edge and corner detection status.
- Edge orientation and position.
- Next target coordinates.
- Calculated paper dimensions.
- Paper center and rotation angle.
- Communication and diagnostic status.

All coordinates and dimensions are expressed in millimeters, and angles are expressed in degrees.

The complete OPC UA variable definitions are available in [contract.py](../python/contract.py). Communication is implemented in [opc.py](../python/opc.py).

## Scanning and Movement Sequence

The scanning process consists of repeated measurement and movement operations.

1. The PLC confirms that the machine is stationary.
2. The system waits 300 ms for mechanical stabilization.
3. The PLC sends a new measurement request to Python.
4. Python processes fresh camera frames and calculates the result.
5. The PLC validates the received result.
6. If movement is required, the PLC sends the new target coordinates to the ESP32.
7. The ESP32 moves the carriage to the requested position.
8. The PLC confirms that movement is complete.
9. The next measurement begins.

This sequence is repeated until all required paper corners have been detected and the paper dimensions have been calculated.

Each measurement request has a unique identifier to prevent the PLC from using outdated image processing results.

Python processes images while the machine is stationary. Results older than 300 ms are rejected.

## TCP Communication

Communication between the PLC and the ESP32 is implemented using TCP/IP.

| Parameter | Value |
|---|---|
| ESP32 IP address | `192.168.0.154` |
| TCP port | `2001` |
| Ethernet module | W5500 |
| PLC command size | 30 bytes |
| ESP32 response size | 28 bytes |
| Byte order | Little-endian |
| Data validation | CRC-16 and sequence number |

The PLC acts as the TCP client, and the ESP32 acts as the TCP server.

Communication is implemented in the following files:

- [FB200 — TCP communication](../plc/st/FB200_TCP_ESP.impl.st)
- [FB300 — ESP32 commands](../plc/st/FB300_ESP_Cmd.impl.st)
- [ESP32 firmware](../esp32/src/main.cpp)

### PLC to ESP32

The PLC sends:

- Machine control commands.
- Drawing coordinates and parameters.
- Manual movement commands.
- Absolute target coordinates.
- Movement speed.
- Target identifier.
- Packet sequence number and CRC.

The complete command structure is available in [TCP_ESP_SND.st](../plc/st/TCP_ESP_SND.st).

### ESP32 to PLC

The ESP32 returns:

- Machine status.
- Current calculated XY position.
- Movement status.
- Accepted target identifier.
- Homing and limit switch status.
- Drawing buffer status.
- Error codes.
- Packet sequence number and CRC.

The complete response structure is available in [TCP_ESP_RCV.st](../plc/st/TCP_ESP_RCV.st).

## Movement Completion

Each absolute movement has a unique target identifier.

During movement, the PLC continues sending the same target coordinates, speed and target identifier until the ESP32 confirms completion.

A movement is considered complete when:

- The ESP32 confirms the requested target identifier.
- The movement is complete.
- The machine is stationary.
- The reported position is within 0.02 mm of the requested position on each axis.

The PLC requires two consecutive fresh reports confirming these conditions.

After completion, the PLC clears the movement command and waits for three stable reports before starting the next measurement.

The maximum permitted movement speed during scanning is 3000 mm/min.

Position feedback is calculated from the generated stepper motor pulses. It does not represent an independent encoder measurement of the actual mechanical position.

## Motion Control During Scanning

During machine vision scanning, automatic drawing, manual movement and pen control commands are blocked to prevent conflicting commands.

The scanning algorithm uses individual absolute XY movements with the pen raised.

Automatic drawing must remain disabled throughout the scanning process.

## Communication Reliability

The system uses several mechanisms to prevent incorrect or outdated commands:

- Measurement request identifiers.
- Movement target identifiers.
- TCP packet sequence numbers.
- CRC validation.
- Python heartbeat monitoring.
- Communication timeouts.
- Position and motion status validation.

For additional information, see [Error Handling](error-handling.md).
