# Setup and first run

[Home](../README.md) · [Calibration](calibration.md) · [Start checks](scan-start.md) · [Troubleshooting](error-handling.md)

Work from the repository root unless a command changes directory. This guide covers the supplied application, firmware and PLC source. The hardware design, operating system image, CODESYS installer and machine-specific safety circuit are separate.

> **Commissioning boundary**  
> Keep automatic motion inhibited while installing software and checking signals. Have qualified personnel use the site's isolation, guarding and controlled test procedures. Verify isolation before wiring or servicing, and follow the applicable procedure when power is needed for a test. See the [hazardous energy control guidance](https://www.osha.gov/laws-regs/regulations/standardnumber/1910/1910.147) for the distinction between servicing and temporary energization. The network watchdog and software Stop commands do not verify a physical emergency-stop circuit.

## 1. Check the hardware and network

| Item | Configuration in the sources |
|---|---|
| Host | Raspberry Pi 5, 64-bit Linux, CODESYS runtime and Python process on the same Pi |
| Camera | V4L2 USB camera, 1280 × 800, MJPG requested at 30 fps |
| PLC client | CODESYS Control for Raspberry Pi 64 SL with Net Base Services |
| ESP32 | PlatformIO `esp32dev` profile, W5500 SPI Ethernet, TCP server `192.168.0.154:2001` |
| Python to PLC | Local OPC UA endpoint `opc.tcp://127.0.0.1:4840` |
| Browser | HTTP port 5000 on the Pi |

Give the Pi a unique address with a route to the ESP32. The PLC code specifies the destination only. Confirm the actual Pi address locally with `ip -brief address` and the route with `ip route get 192.168.0.154`. The firmware uses a static locally administered MAC `02:00:00:00:00:10`. Avoid duplicates when commissioning more than one controller.

The dashboard binds to all interfaces. The supplied code has no dashboard authentication, accepts one TCP peer without application-level identity checking and does not configure OPC UA credentials or certificates in Python. Keep the control network isolated and restrict access to writable symbols. Do not expose these services directly to the public Internet.

### Firmware pin assignments

| Signal | ESP32 GPIO |
|---|---|
| W5500 SCK / MISO / MOSI / CS | 18 / 19 / 23 / 5 |
| X STEP / DIR | 21 / 22 |
| Y STEP / DIR | 25 / 26 |
| Shared enable | 27, LOW enables the drivers |
| X / Y home | 33 / 32 |
| X / Y forward limit | 14 / 13 |
| Pen PWM | 4 |

Home and limit pins use `INPUT_PULLUP` and HIGH is interpreted as active. Verify the wiring and actual switch behavior with drive energy isolated. The firmware assumes 80 steps/mm, a 50 Hz pen signal, 1600 µs up and 1100 µs down, with a 300 ms pen transition. Verify the specific hardware before operating it.

## 2. Build the ESP32 firmware

Install PlatformIO Core on the engineering workstation. [platformio.ini](../esp32/platformio.ini) selects the Arduino framework, pioarduino platform release 55.03.37, `esp32dev` and Arduino Ethernet 2.0.2. Run the following from the repository root.

```sh
pio run -d esp32 -e esp32dev
pio device list
```

Verify that the board, serial port, network and pin assignments match the intended controller. Use the correct port for your system in place of the example below. Upload only under the installation's controlled commissioning procedure.

```sh
pio run -d esp32 -e esp32dev -t upload --upload-port /dev/ttyUSB0
pio device monitor --port /dev/ttyUSB0 --baud 115200
```

Look for the configured local IP, the TCP recovery firmware marker and `TCP LISTEN 2001`. The ESP32 logs client connections, link changes and disconnections. Keep other test clients disconnected when the PLC needs to connect.

## 3. Import CODESYS

1. Install CODESYS and the Raspberry Pi 64 SL target package. The archive identifies target version 4.21.0.0. Offline verification used CODESYS V3.5 SP22 Patch 2.
2. Create an **empty project**. Import the native [xy_plotter.export](../plc/xy_plotter.export) with the CODESYS import command. Include the device, application, libraries, tasks and symbol configuration. The public file contains the Device tree only. Project-wide options, local users and saved online routing are excluded. Configure access for your installation and save a local `.project` file.
3. Resolve the imported library placeholders, including Net Base Services (`NBS`) and the SoftMotion libraries referenced by the device. Confirm that `Main_OB1` calls `FB100_Logic_Call` once every 4 ms. The [ST directory](../plc/st/) mirrors the text objects for review. Do not add a second copy of those objects.
4. Rebuild and generate code offline. Verify `TCP_ESP_SND` is 30 bytes and `TCP_ESP_RCV` is 28 bytes. Check the symbol configuration against [the interface](communication.md).
5. Select your own gateway and Pi in the device communication settings. The public export omits the workstation's saved online route. Confirm the intended target and an appropriate, authorized OPC UA access policy.
6. Back up the current controller application. With motion isolated, deploy the application to the verified runtime using the site's procedure. Keep `DB.StopCmd = TRUE`, `DB.ScanArmed = FALSE` and `DB.VisionScanCmd = FALSE`. Check the commissioning flags explicitly. They initialize true in this project.
7. Confirm that `FB100_Logic_Call.PlcHeartbeat` advances, `EspCommLost` clears and fresh replies arrive. An active Stop during these checks is intentional.

## 4. Install the Python application

The archived Pi environment reports Debian 13 (arm64) and Python 3.13.5. The application uses Python 3.10+ type syntax. Availability of compatible NumPy and OpenCV wheels depends on the interpreter and platform. The primary [requirements.txt](../python/requirements.txt) lists the runtime dependencies. [requirements_actual.txt](../python/requirements_actual.txt) records the captured environment, including transitive and test packages. It is a reference snapshot.

On the Pi, copy the repository or the complete `python/` directory. For Debian with Python already installed, install virtual environment support if needed.

```sh
sudo apt install python3-venv
cd python
python3 -m venv .venv
. .venv/bin/activate
python -m pip install -r requirements.txt
python -m pip check
ls -l /dev/v4l/by-id/
```

Check the `DEVICE` constant in [vision_plc_v6.py](../python/vision_plc_v6.py). The application opens the following device.

```text
/dev/v4l/by-id/usb-DECXIN_CAMERA_DECXIN_CAMERA_01.00.00-video-index0
```

The path is fixed in the program. A different device needs a matching local configuration or a change in a private deployment copy. Verify camera read access and stop other processes that own the camera. The service account also needs permission to create `logs/` beside the application.

With the PLC running, check OPC UA from the activated environment in `python/`.

```sh
python opc.py
```

This command reads the expected 63 symbols and checks access. It does not start motion. Resolve any missing nodes, bad statuses, type mismatches or access errors before starting the service. Confirm the application name and node prefix in [contract.py](../python/contract.py) if the runtime was renamed.

## 5. Start without target permission

```sh
python vision_plc_v6.py
```

This starts the camera reader, OPC UA client and Flask dashboard in one process. The default leaves `Vision.AllowTargets` false. Use mode 1 for the reset handshake, then modes 2 and 4 for stationary edge and corner tests with valid ESP feedback. This option does not disable independent machine functions outside the vision service.

Open `http://<pi-address>:5000/` from an authorized browser or `http://127.0.0.1:5000/` locally.

| Path | What to expect |
|---|---|
| `/` | Four-panel dashboard and status |
| `/raw` | Full-size camera MJPEG stream |
| `/video` | Annotated grid MJPEG stream, or a waiting grid when measurements are unavailable |
| `/status` | JSON from the latest dashboard snapshot |

Check actual XY, heartbeat, camera freshness and the [image stages](machine-vision.md). The dashboard does not start scans. Log messages go to the console and `python/logs/vision.log`.

## 6. Enable target proposals only after commissioning

Complete the [manual verification checks](scan-start.md) and check calibration. End the diagnostics process while idle. Run only one copy of the service. A restart changes the Python session ID and interrupts any active scan.

```sh
python vision_plc_v6.py --allow-targets
```

Use `--dark-paper` as an additional option for a dark sheet on a lighter background. The default polarity assumes light paper. The command-line option permits Python to propose moves. FB400 still checks the PLC permissions, configuration, current measurements and ESP32 state.

Use the [scan start procedure](scan-start.md) for the exact mode 7 settings, start order and final results. The CODESYS project, firmware and Python application must use the same interface version.
