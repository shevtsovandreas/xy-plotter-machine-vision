# Machine vision

[Home](../README.md) · [Calibration](calibration.md) · [Scan sequence](scan-sequence.md)

The easiest way to diagnose detection is to follow **one stationary view** from the raw camera image to a confirmed measurement. The four panels show different representations of that view. The tracker also uses earlier processed frames from the same observation.

## Reading the dashboard

| Top left | Top right |
|---|---|
| **Raw** · Original color frame | **Enhanced** · Local contrast enhancement of the grayscale image. The page labels it “Binary”. |
| **Bottom left** · Canny edge map after masking | **Bottom right** · Original color frame with geometry and motion annotations |

Each panel is resized to 640 × 400 for display. Calculations use the original 1280 × 800 pixel coordinates. A white cross marks the camera center. Green lines are confirmed edges, cyan is the selected line, yellow shows the travel direction and pink circles mark junctions. An orange diamond marks the proposed target or the latched target in state 6. The arrow length represents 15 mm, independently of the programmed step size. Red shading shows excluded regions. Saved corners are labeled C1–C4 when visible.

At idle the application can show a stationary preview. During motion the camera keeps reading frames but the measurement path is disabled. Empty processing panels are possible. The display may retain a snapshot for up to 3 seconds. A visible overlay alone does not authorize a move.

## From pixels to candidate lines

```mermaid
flowchart LR
    A[Color frame] --> B[Crop and grayscale]
    B --> C[CLAHE]
    C --> D[Gaussian blur]
    D --> E[Canny and mask]
    E --> F[Hough segments and contours]
    F --> G[Fit lines in mm]
    C --> H[Local intensity samples]
    G --> I[Check both sides]
    H --> I
    I --> J[Find corners]
    J --> K[Confirm over five frames]
```

[Camera and session](../python/vision_plc_v6.py) → [geometry](../python/geometry.py) → [planner](../python/planner.py)

### 1. Capture, region of interest and workspace mask

**Input** is a BGR image and the current carriage XY position in millimetres. **Output** is a 1280 × 760 grayscale region and a Boolean mask of the same size.

The reader requests MJPG at 30 frames/s, contrast 30 and a one-frame driver buffer. These are requested camera settings. The code rejects a frame of the wrong shape. The top 40 rows are excluded. `workspace_mask()` removes additional strips from the bottom, left or right according to carriage position. A missing position produces an empty mask. The [calibration guide](calibration.md) gives the exact limits and explains why the cropped Y coordinate needs 40 pixels added back.

### 2. Contrast enhancement and binary thresholding

**Input** is the grayscale region. **Output** is an enhanced grayscale image with local brightness differences preserved.

A binary intensity threshold would replace every pixel with black or white based on a cutoff. **This revision has no separate binary threshold stage.** There is no fixed intensity cutoff for paper and no `cv2.threshold()` or adaptive threshold call. The upper-right panel is the output of CLAHE. The two-level outline image appears later, after Canny.

CLAHE adjusts brightness locally across an 8 × 8 **grid of tiles**. Its clip limit of 2.5 controls how strongly local contrast can be amplified. The grid dimensions are tile counts, and the clip limit has no distance units. This helps reveal a boundary under uneven lighting.

### 3. Gaussian blur and Canny edge detection

**Input** is the enhanced image. **Output** is a map of candidate edge pixels.

```python
enhanced = CLAHE.apply(gray)
edges = cv2.Canny(cv2.GaussianBlur(enhanced, (7, 7), 0), 25, 75)
```

A 7 × 7 pixel Gaussian filter smooths small variations. Sigma 0 asks OpenCV to derive the spread from the kernel size. Canny looks for sharp changes in brightness. The thresholds 25 and 75 apply to the image gradient. Strong responses seed an edge and weaker connected responses can extend it.

The code clears a 5-pixel border on all four sides and removes edge pixels outside the workspace mask. If candidate segments exist and more than 32,000 edge pixels remain, detection returns `excessive clutter`.

### 4. Probabilistic Hough transform and contour candidates

**Input** is the masked edge map. **Output** is a list of tentative line segments with two pixel endpoints each. A segment still has to pass the physical checks below.

| `HoughLinesP` setting | Value | Meaning |
|---|---:|---|
| Distance resolution | 1 px | Spacing between distance bins |
| Angle resolution | π/360 rad, or 0.5° | Spacing between angle bins |
| Vote threshold | 55 votes | Evidence needed to propose a line |
| Minimum length | 100 px | Rejects small segments before fitting |
| Maximum gap | 28 px | Allows a break within a proposed segment |

One boundary may produce several Hough segments. The code also sorts contours by arc length, keeps up to 16, approximates each with a 2 px tolerance and adds sides at least 100 px long. At most 32 candidates are fitted, longest first. At this camera scale 100 px is roughly 14 mm.

### 5. Line fitting and support

**Input** is a candidate segment and all candidate edge pixels converted to XY millimetres. **Output** is a supported straight segment or a rejection reason.

1. Collect points within a strip less than 0.65 mm from the candidate, extending 1 mm beyond each end. Require at least 90 points.
2. Fit a least-squares line with `cv2.fitLine` and `DIST_L2`. Its radial and angular accuracy arguments are 0.01 mm and 0.001 rad.
3. Project nearby points onto the fitted line. Split the support wherever an along-line gap exceeds 4 mm.
4. Keep a run containing the candidate midpoint, with at least 85 points, at least 14 mm of span and at least 4.5 points/mm.

This rejects isolated marks and long apparent lines with little continuous evidence.

### 6. Contrast validation and line direction

**Input** is the fitted segment, mask and a 5 × 5 pixel box-filtered copy of the enhanced grayscale image. **Output** is a directed `Line(a, b, d, n, contrast)`. The endpoints are in mm, `d` is the unit travel direction and `n` points toward the paper.

The code selects 19 evenly spaced locations and drops two at each end. At each of the remaining 15 locations it samples both sides at 0.95 mm and 3 mm. At least seven complete sample sets must lie inside the image and mask.

The absolute median brightness difference must reach 12 grayscale levels. At least 85% of the paired differences must agree in sign and reach 8 levels. A narrow printed stripe often fails because its outer samples look alike. `--dark-paper` reverses the assumed brightness polarity. Clockwise traversal reverses the tangent while keeping the inward normal.

Near-duplicates are suppressed when directed tangents have a dot product above 0.999, the projected positions differ by less than 0.75 mm and the midpoint lies on the other segment within 1 mm.

## From candidate lines to a confirmed observation

### 7. Line intersection

**Input** is a pair of directed boundaries. **Output** is an incoming-line index, outgoing-line index and XY intersection.

The lines must be perpendicular within 8°. The outgoing direction must point along the incoming line's inward normal with a dot product of at least 0.98. The program solves the two line equations and requires the intersection to be inside the mask, within 3 mm of the end of the incoming segment and within 3 mm of the start of the outgoing segment. This helps reject crossings and T-junctions.

### 8. Temporal tracking

**Input** is one set of detected lines and intersections per processed frame. **Output** is a confirmed `View` containing only matching geometry from the last five processed frames.

- The program discards old tracking history when the PLC command key changes. It skips the next three capture numbers and requires a capture timestamp later than the state change.
- For each line, all five views must agree in directed tangent (dot product at least 0.9994, about 2°), supported midpoint (2 mm allowance) and perpendicular position (within 0.55 mm).
- The tracker averages direction, uses a median perpendicular position and keeps the common supported span. The same line pair must form a corner in all five views. Each intersection must lie within 0.5 mm of the median point.

These are consecutive **processed** observations. The reader keeps a short queue, but the current processing loop takes the latest packet and does not enforce consecutive camera capture numbers. Five processed observations can span more than five camera periods.

## From confirmed geometry to a target

### 9. Perpendicular projection

**Input** is the camera position `p`, one point `a` on the line and its inward unit normal `n`. **Output** is the closest point on the line in carriage coordinates.

```text
foot = p + n × dot(n, a − p)
```

The distance to `foot` is the lateral error. The planner checks that the foot lies on a supported segment, normally allowing 0.4 mm beyond an endpoint. With multiple candidates it prefers the nearest valid projection, then the longer line. The fixed edge-centering tolerance is **1.5 mm**. `DB.ScanTolerance` applies to corners.

### 10. Edge following and corner approach

**Input** is the confirmed view, previous direction, phase, configured step and corner tolerance. **Output** is a decision to wait, center, advance, approach a corner or reject the observation.

The expected direction filters out reversed edges. With a known direction outside initial alignment, lateral error above 3 mm causes a wait. An error above 1.5 mm within the allowed range calls for a new projection. A forward corner on the selected incoming line can be targeted directly within `step + tolerance`.

To estimate how far it can advance, Python joins forward segments within 3° of the selected direction, with endpoint offsets up to 1.5 mm and gaps up to 4 mm. It caps this distance at compatible forward corners. Let `available` be this supported distance in mm.

| Condition | Planned distance |
|---|---|
| `available <= 1.5` | Wait for a confirmed endpoint |
| `available >= step + 8` | Full configured step |
| Otherwise | `min(step, max(1, available / 2), available − 0.5)` |

For a 30 mm step with 16 mm of support and no directly targetable corner, the next advance is 8 mm. The new XY target is the projection plus that distance along the unit tangent. A target outside travel is rejected. During corner refinement, a known approach direction must match and the junction must remain within 2 mm of the previous target.

### 11. Rectangle validation

**Input** is four saved pen-coordinate points in traversal order. **Output** is width, height, center and orientation, or a rejection. This phase uses the stored coordinates, so all four corners need not be visible together.

| Test | Acceptance rule |
|---|---|
| Shape and reach | Four XY pairs, each within pen travel and within carriage travel after subtracting the pen offset |
| Uniqueness | Every pair separated by at least 2 mm |
| Length | Each side at least 18 mm and no longer than the travel diagonal, about 379.8 mm |
| Ordering | All four turns have the required sign. For these four distinct points this rejects crossed or concave ordering. |
| Adjacent edges | Within 3° of perpendicular |
| Opposite edges | Within 3° of opposite directions |
| Opposite lengths | Difference at most the larger of 1.5 mm and 1.5% of the compared side length |

Width averages sides C1–C2 and C3–C4. Height averages C2–C3 and C4–C1. The center is the mean of the four points. Orientation is the angle of C1→C2 from positive machine X, in degrees. Width can be the shorter side. The PLC performs its own range checks before setting `Vision.PaperCornersValid`.
