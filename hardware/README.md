## Camera Mount and Lighting

The camera mount was designed in SolidWorks and manufactured using PETG 3D printing. The printed components are assembled using Loctite adhesive.

The assembly is mounted directly on top of the original pen holder, without requiring modifications to the original mounting system.

### Hardware

The camera mount was designed for the following components:

| Component | Specification | Product link |
|---|---|---|
| Camera | OV9281 USB, Global Shutter, 75° FOV | [AliExpress](https://es.aliexpress.com/item/1005004130442047.html) |
| LED ring | 5 V DC, 12 W (advertised rating) | [AliExpress](https://es.aliexpress.com/item/1005009281564252.html) |
| DC-DC converter | LM2596S, 24 V to 5 V, USB output | [AliExpress](https://es.aliexpress.com/item/1005012428530958.html) |
| 3D printing material | PETG | — |
| CAD software | SolidWorks | — |
| Assembly adhesive | Loctite | — |

The product links are provided as a reference for the components used during prototype development. Product variants, dimensions, and electrical specifications may differ.

### Mechanical Design Notes

The camera mounting holes on the purchased OV9281 camera module did not match the expected dimensions used during the CAD design.

The current CAD model requires a minor revision to correct the mounting hole positions.

Before manufacturing the mount, verify the actual dimensions and mounting hole positions of your camera module.

### Power Supply

The LED ring has an advertised power rating of 12 W. At 5 V, this corresponds to a theoretical current consumption of 2.4 A.

It is not recommended to power the LED ring directly from the Raspberry Pi 5 USB ports or GPIO power pins.

A separate 5 V power supply with sufficient current capacity should be used. A 24 V to 5 V DC-DC converter with a USB output can also be used, provided that its continuous output current rating and thermal performance are sufficient.

An external power supply was used in the final experimental setup.

### Lighting Considerations

During testing, the LED ring produced significant glare on the paper surface, negatively affecting the stability of image processing and edge detection.

If you intend to reproduce or further develop this system, consider the following improvements:

- Adjustable LED brightness.
- Light diffusion to reduce reflections and glare.
- Reduction of ambient and natural light interference.
- Uniform illumination across the camera's field of view.
- Sufficient contrast between the paper and the background.
- Manual camera exposure and gain adjustment.

Lighting conditions play a critical role in the reliability and accuracy of machine vision systems.

### Current Design Status

The camera mount and lighting assembly should be considered an experimental prototype.

The main recommended improvements are:

- Correction of the camera mounting hole positions in the CAD model.
- Implementation of adjustable LED brightness.
- Optimization of illumination to minimize glare and reflections.
- Verification of the power supply capacity for continuous operation.

The CAD files are provided as a starting point for further development and can be modified according to the selected camera and lighting components.
