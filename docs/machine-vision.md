# Machine Vision

[Home](../README.md) · [Calibration](calibration.md) · [Scan sequence](scan-sequence.md)

## Overview

The machine vision system uses Python and OpenCV to detect paper edges and corners.

The camera is mounted on the moving carriage. Since the entire sheet is not visible in a single image, the system follows the paper edges and measures each corner individually.

The detected features are converted from image coordinates into machine coordinates and used to calculate the next movement.

## Vision Dashboard

The Flask dashboard displays four images representing different stages of image processing.

| Panel | Description |
|---|---|
| Top left | Original camera image. |
| Top right | Grayscale image with enhanced contrast (CLAHE). |
| Bottom left | Edges detected using the Canny algorithm. |
| Bottom right | Detected lines, corners and movement targets displayed on the original image. |

The following colors are used in the detection panel:

| Color | Meaning |
|---|---|
| White cross | Camera center. |
| Green lines | Confirmed edges. |
| Cyan line | Selected edge. |
| Yellow arrow | Direction of movement. |
| Pink circles | Detected corners. |
| Orange diamond | Movement target. |
| Red areas | Regions excluded from image processing. |

Saved paper corners are identified as C1, C2, C3 and C4.

The camera continuously captures images, but measurements are performed only when the machine is stationary.

## Image Processing

```mermaid
flowchart TD
    A[Camera image] --> B[Crop and grayscale]
    B --> C[Contrast enhancement - CLAHE]
    C --> D[Noise reduction - Gaussian blur]
    D --> E[Edge detection - Canny]
    E --> F[Line detection - Hough Transform]
    F --> G[Line validation]
    G --> H[Corner detection]
    H --> I[Stability verification]
    I --> J[XY target calculation]
```

### 1. Image Acquisition and Masking

The camera captures images with a resolution of 1280 × 800 pixels.

The first 40 rows are excluded from processing. Additional areas are masked according to the current machine position to prevent detection of objects outside the working surface.

The remaining image is converted to grayscale.

### 2. Contrast Enhancement (CLAHE)

CLAHE (Contrast Limited Adaptive Histogram Equalization) improves local image contrast.

This makes the paper boundaries easier to detect, particularly when the working surface is not uniformly illuminated.

| Parameter | Value |
|---|---:|
| Clip limit | 2.5 |
| Tile grid size | 8 × 8 |

Unlike a binary threshold, CLAHE preserves different grayscale intensity levels.

### 3. Noise Reduction (Gaussian Blur)

A Gaussian filter is applied to reduce image noise and small brightness variations before edge detection.

| Parameter | Value |
|---|---:|
| Kernel size | 7 × 7 px |

This helps reduce unwanted edges caused by small surface imperfections and image noise.

### 4. Edge Detection (Canny)

The Canny algorithm detects areas where image brightness changes significantly.

The result is a black-and-white image in which white pixels represent possible edges.

| Parameter | Value |
|---|---:|
| Lower threshold | 25 |
| Upper threshold | 75 |

Not every detected edge represents a paper boundary. Additional processing is required to identify valid edges.

### 5. Line Detection (Hough Transform)

The probabilistic Hough transform (`cv2.HoughLinesP`) identifies straight line segments from the detected edge pixels.

| Parameter | Value |
|---|---:|
| Distance resolution | 1 px |
| Angle resolution | 0.5° |
| Vote threshold | 55 |
| Minimum line length | 100 px |
| Maximum line gap | 28 px |

Contour detection is also used to identify additional line candidates.

The detected segments are refined using `cv2.fitLine` to obtain a more representative straight line.

Short, isolated or insufficiently supported lines are rejected.

### 6. Paper Edge Validation

A detected straight line does not necessarily represent a paper boundary. It could be a printed line, scratch, shadow or another object.

To distinguish paper boundaries from other lines, the algorithm compares image brightness on both sides of each detected line.

A valid paper boundary should have a consistent brightness difference between the paper and the surrounding surface.

This comparison also determines which side of the line corresponds to the inside of the paper.

The system supports both light paper on a dark surface and dark paper on a light surface.

### 7. Corner Detection

Paper corners are detected by finding intersections between two confirmed edges.

The algorithm checks that:

- The edges are approximately perpendicular.
- The intersection is close to the ends of both detected lines.
- The intersection is inside the valid image area.
- The outgoing edge follows the expected direction around the paper.

The maximum angular deviation from perpendicular during corner detection is 8°.

### 8. Detection Stability

To reduce incorrect measurements, the system does not accept an edge or corner based on a single image.

The detected geometry must remain consistent across five processed frames.

| Parameter | Value |
|---|---:|
| Required processed frames | 5 |
| Line position tolerance | 0.55 mm |
| Corner position tolerance | 0.5 mm |

If the detected geometry is unstable, the system continues processing images until a consistent result is obtained.

## Movement Calculation

### Edge Centering

After detecting a paper edge, Python calculates the closest point on that edge relative to the camera center.

The machine moves toward this point to align the camera with the detected boundary.

The edge-centering tolerance is 1.5 mm.

### Edge Following

Once the camera is aligned with the paper edge, Python calculates the next movement along the detected line.

The movement distance depends on the configured scanning step and the visible length of the edge.

If sufficient edge length is visible, the machine uses the full configured step. If the visible edge is shorter, the movement distance is reduced.

This prevents the machine from advancing too far beyond the confirmed boundary.

### Corner Approach

When a corner is detected within the permitted movement distance, the machine moves toward it.

Additional position corrections are performed until the camera is aligned with the corner within the configured tolerance.

The corner-centering tolerance is defined by `DB.ScanTolerance`.

After confirming the corner, the PLC stores its coordinates and continues scanning along the next edge.

## Paper Geometry Validation

After all four corners have been measured, Python checks whether they form a valid rectangle.

The validation includes:

- Four different corner coordinates.
- Correct corner order.
- Coordinates within the machine working area.
- Approximately perpendicular adjacent sides.
- Approximately parallel opposite sides.
- Similar lengths of opposite sides.

| Validation parameter | Value |
|---|---:|
| Minimum distance between corners | 2 mm |
| Minimum side length | 18 mm |
| Maximum adjacent edge angle deviation | 3° |
| Maximum opposite edge angle deviation | 3° |
| Opposite side length tolerance | 1.5 mm or 1.5%, whichever is greater |

## Final Measurement Results

After successful rectangle validation, the following parameters are calculated:

| Parameter | Calculation |
|---|---|
| Width | Average length of sides C1–C2 and C3–C4. |
| Height | Average length of sides C2–C3 and C4–C1. |
| Center | Average position of the four corners. |
| Orientation | Angle of the first edge relative to the positive machine X-axis. |

The PLC performs additional checks before accepting the results and setting `Vision.PaperCornersValid`.

## Source Code

| File | Description |
|---|---|
| [vision_plc_v6.py](../python/vision_plc_v6.py) | Camera acquisition and PLC communication. |
| [geometry.py](../python/geometry.py) | Image processing, line detection, corner detection and geometry validation. |
| [planner.py](../python/planner.py) | Calculation of scanning movements and target positions. |
| [dashboard.py](../python/dashboard.py) | Visualization of image processing results. |
