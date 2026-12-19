# Calibration and coordinate systems

[Home](../README.md) · [Geometry constants and transforms](../python/geometry.py) · [PLC corner storage](../plc/st/FB400_Vision.impl.st)

## Three related positions

| Position | Units and origin | Where it appears |
|---|---|---|
| Image point `(u, v)` | Pixels from the upper-left corner of the full image. Right increases u, down increases v. | Camera and OpenCV |
| Carriage position `(X, Y)` | Millimetres from machine home. This is the axis reading when the camera observes the scene. | `Vision.ActualX/Y`, `TargetX/Y` and `ActiveX/Y` |
| Physical paper point | Machine coordinates for placing the pen on the measured feature, in mm | `Vision.PaperCorners`, `C1X`–`C4Y` and `PaperCenterX/Y` |

`TargetX/Y` in the second row means **Vision** fields. The corresponding DB fields belong to the motion command interface. A camera-centering move uses the carriage position. The pen offset is applied when saving a paper point.

## Image to carriage

The full frame is 1280 × 800 px. The optical reference used in the code is `CX = 640` and `CY = 400`. Pixel scale differs slightly between the two axes.

```text
OffsetX = −(v − 400) × 0.14119 mm/px
OffsetY = −(u − 640) × 0.14200 mm/px
TargetX = ActualX + OffsetX
TargetY = ActualY + OffsetY
```

| Feature relative to the center | Carriage correction |
|---|---|
| Above | Increase X |
| Below | Decrease X |
| Left | Increase Y |
| Right | Decrease Y |

The first 40 image rows are excluded. A detector point at `v_roi = 260` therefore has full-frame `v = 300`. The reference in the cropped image would be `(640, 360)`. `world()` expects the **full-frame** coordinate. The inverse function `pixel()` is used for display and sampling.

### Worked example

At carriage `(100.000, 150.000)` mm a corner appears at full-frame pixel `(540, 300)`. It is 100 px above and 100 px left of center.

| Calculation | X, mm | Y, mm |
|---|---:|---:|
| Correction | +14.119 | +14.200 |
| Camera-centering target | 114.119 | 164.200 |
| Estimated paper point for the pen | 59.139 | 172.880 |

This is a conversion example. The PLC saves a corner only after it passes the centering checks on the current observation.

## Camera to pen

The offset is `PEN = (−54.98, +8.68)` mm. For a centered observation the PLC uses the **measured intersection**, including any small residual from the image center.

```text
PaperCorner.X = Vision.TargetX − 54.98
PaperCorner.Y = Vision.TargetY +  8.68
```

At exact image center, the two target coordinates equal the actual axis coordinates. Do not add the offset again to stored corners or to the calculated sheet center. To draw a saved point on the live overlay the dashboard subtracts `PEN` first.

## Workspace and mask

Automatic carriage travel is inclusive, from 0 to 262.65 mm in X and 0 to 274.35 mm in Y. Both the saved pen point and the carriage position required to observe it must fit this travel. From those two tests alone, a physical corner must lie in X 0–207.67 mm and Y 8.68–274.35 mm. This is an outer bound. Visibility, support, search coverage and the mask can restrict it further.

The mask works on the 1280 × 760 ROI. At each position it excludes these strips, rounding fractional pixels up.

| Side | Excluded pixels |
|---|---|
| Bottom | `ceil(max(0, 81.5 − ActualX) / 0.14119)` |
| Right | `ceil(max(0, 18.5 − ActualY) / 0.14200)` |
| Left | `ceil(max(0, ActualY − 241.5) / 0.14200)` |

There is no upper X mask strip. These constants move the mask with the carriage. They are not software end stops. Canny also clears a 5 px border. The nominal field spans about 181.76 mm by 112.95 mm before cropping and 181.76 mm by 107.30 mm after the top crop.

## Tolerances serve different purposes

| Check | Value | Meaning |
|---|---:|---|
| Motor scale | 80 steps/mm | One counted step is 0.0125 mm |
| TCP coordinate | 0.01 mm/count | Numeric resolution on the wire |
| Stationary drift and observation pose | 0.01 mm per axis | Reject movement during measurement or a result for the wrong pose |
| Home and move completion | 0.02 mm per axis | PLC position comparison |
| Edge centering | 1.5 mm | Fixed projection threshold in Python and PLC |
| Corner centering | 0.1–1.0 mm | `DB.ScanTolerance`, default 0.5 mm |
| Tracking stability | 0.55 mm line, 0.5 mm corner | Agreement across processed observations |
| Duplicate corner | 2 mm | PLC checks both component differences. Python checks Euclidean separation at validation. |

These are numerical gates. They do not establish the mechanical accuracy of the plotter.

## Check a particular installation

1. With motion inhibited, confirm resolution, mount orientation and that a known feature falls where expected relative to the crosshair.
2. Use a flat reference at the working height. Compare known distances along both image axes against the two scale factors.
3. Under the site's commissioned motion procedure, compare a known camera-centered reference with the pen location. Check both signs as well as magnitudes.
4. Measure a known rectangle in several positions and orientations. Compare each corner, both dimensions and the center with independent measurements. Check repeatability after homing.

The supplied transform uses fixed scale and translation. There is no lens-distortion map, perspective correction or automatic recalibration. Changing the camera height, lens, mounting angle, image size or step configuration requires rechecking the calibration.
