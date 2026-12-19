# Calibration and Coordinate Systems

[Home](../README.md) · [Geometry configuration](../python/geometry.py) · [PLC vision logic](../plc/st/FB400_Vision.impl.st)

## Camera Calibration

Camera calibration is required to convert image coordinates in pixels into machine coordinates in millimeters.

The following parameters were used in the experimental setup:

| Parameter | Value |
|---|---:|
| Camera resolution | 1280 × 800 px |
| Image center | 640, 400 px |
| X-axis scale | 0.14119 mm/px |
| Y-axis scale | 0.14200 mm/px |

The scale factors depend on the camera, lens and distance between the camera and the working surface.

## Image to Machine Coordinates

When an edge or corner is detected, Python calculates its distance from the center of the image and converts this distance into a movement in machine coordinates.

The following equations are used:

```text
OffsetX = -(v - 400) × 0.14119
OffsetY = -(u - 640) × 0.14200

TargetX = ActualX + OffsetX
TargetY = ActualY + OffsetY
```

Where:

- `u, v` — detected feature coordinates in pixels.
- `ActualX, ActualY` — current machine position in millimeters.
- `OffsetX, OffsetY` — required movement in millimeters.
- `TargetX, TargetY` — calculated target position.

Due to the camera mounting orientation, the image axes do not directly correspond to the machine axes.

| Feature position in the image | Machine movement |
|---|---|
| Above the center | +X |
| Below the center | -X |
| Left of the center | +Y |
| Right of the center | -Y |

The first 40 rows of the image are excluded from processing. The coordinate transformation uses the original full-frame coordinates.

## Camera to Pen Offset

The camera and the pen are mounted at different positions on the carriage. Therefore, an additional offset must be applied when saving the detected paper coordinates.

| Axis | Offset |
|---|---:|
| X | -54.98 mm |
| Y | +8.68 mm |

The physical paper coordinates are calculated as follows:

```text
PaperX = TargetX - 54.98
PaperY = TargetY + 8.68
```

This allows the detected paper corners to be stored in the coordinate system used for drawing.

The offset is applied only once when saving the detected paper coordinates.

## Working Area

The machine has the following automatic travel limits:

| Axis | Minimum | Maximum |
|---|---:|---:|
| X | 0 mm | 262.65 mm |
| Y | 0 mm | 274.35 mm |

Due to the physical offset between the camera and the pen, the available scanning area is smaller than the full mechanical working area.

A dynamic image mask is also used to exclude areas outside the usable working surface. The mask changes according to the current machine position.

The mask parameters are specific to the mechanical design of this plotter and may require adjustment for other installations.

## Resolution and Tolerances

| Parameter | Value |
|---|---:|
| Motor configuration | 80 steps/mm |
| TCP coordinate resolution | 0.01 mm |
| Movement completion tolerance | 0.02 mm per axis |
| Edge centering tolerance | 1.5 mm |
| Corner centering tolerance | 0.5 mm by default |
| Adjustable corner tolerance | 0.1–1.0 mm |

These values are software parameters and numerical resolutions. They do not represent the actual mechanical or measurement accuracy of the system.

## Calibration Procedure

When reproducing this project:

1. Install the camera at the required working height.
2. Verify the camera orientation and image resolution.
3. Use a reference object with known dimensions to calculate the pixel-to-millimeter scale factors for both axes.
4. Measure the offset between the camera center and the pen.
5. Update the geometry and offset parameters in the corresponding Python and PLC code.
6. Verify the results using a rectangular sheet with known dimensions.
7. Repeat the measurements at different positions and orientations to evaluate repeatability.

## Limitations

The current implementation uses fixed scale factors and coordinate offsets.

Lens distortion correction, perspective correction and automatic camera calibration are not implemented.

Changing the camera, lens, mounting height, mounting orientation or image resolution requires recalibration.
