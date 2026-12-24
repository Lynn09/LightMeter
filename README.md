# latent · Film Light Meter

**See the light before it develops.**

latent (潜像) is an iPhone light meter for film photographers. Preview a composition, measure the contrast, and save the exposure you chose alongside a viewfinder photo. When your scans come back, slide between the two images to see which details made it onto film.

<p align="center">
  <img src="ui-design/campaign/latent/ui/en/latent-ui-01.png" width="48%" alt="Spot meter with Provia 100F selected, showing f/8 at 1/60 second">
  <img src="ui-design/campaign/latent/ui/en/latent-ui-04.png" width="48%" alt="Nine-zone reading of the same lake with a bright sky and shaded trees">
</p>

[English gallery](ui-design/campaign/latent/ui/en/README.md) · [中文界面](ui-design/campaign/latent/ui/README.md)

The screenshots show native SwiftUI controls in the iOS simulator with a sample scene and readings. The project is in development. The Xcode scheme and source directory still use the name `LightMeter`.

## From the first reading to the scan

In the lake scene above, the sky reads **+2.4 EV** and the trees read **−2.2 EV**. That puts them 4.6 stops apart. Lock the frame and adjust exposure to see where each falls relative to your film’s latitude.

1. **Frame the shot.** Choose 135, 645, 6×6, 6×7, or 4×5 and set your lens focal length. The iPhone’s available lenses limit the field of view. On supported devices, LiDAR also provides a distance reading.
2. **Choose your film.** Set the exposure index (EI) for one of eight stocks. Adjust the highlight and shadow limits to reflect your own bracket tests and scans.
3. **Measure the light.** Take a single spot reading, sample up to five spots in sequence, or meter 9, 16, or 25 regions of one frame. Lock the aperture or shutter speed to calculate the other setting.
4. **Save a reference.** Turn on **Meter & Capture** to keep a viewfinder photo with the reading. For multiple spots, finish composing before saving. Roll and frame labels are optional.
5. **Compare the results.** Open **Readings**, import one or more scans, and align each one independently. Drag the divider to compare the scan with your reference.

For long exposures, enter the ND filter strength and any reciprocity correction recommended for your film. The Bulb timer tracks the exposure. You open and close the camera shutter yourself.

[Film selection](ui-design/campaign/latent/ui/en/latent-ui-02.png) · [Format and focal length](ui-design/campaign/latent/ui/en/latent-ui-03.png) · [ND and Bulb timer](ui-design/campaign/latent/ui/en/latent-ui-05.png)

## Run the app

The app targets **iOS 16 or later** and supports English and Simplified Chinese. Use Xcode on macOS. The separate [Swift package](Package.swift) targets iOS 17 and builds a library.

```bash
git clone https://github.com/Lynn09/LightMeter.git
cd LightMeter
open LightMeter.xcodeproj
```

Select the **LightMeter** scheme and your iPhone. In **Signing & Capabilities**, choose your development team and a unique bundle identifier. Run the app and allow camera access. LiDAR is optional.

Use a physical device for live metering. The stock simulator build does not include the sample camera feed shown above. Check each lens against a trusted meter before relying on the readings for important shots.

### Verify a change

Run these checks from the repository root on macOS.

| Command | Coverage |
| --- | --- |
| `bash scripts/test-exposure.sh` | Exposure calculations, frame geometry, and metering behavior |
| `bash scripts/test-rangefinder.sh` | Distance readings and camera startup recovery |
| `bash scripts/test-localization.sh` | English and Chinese keys and format placeholders |
| `bash scripts/test-reading-stress.sh` | Photo storage, retries, restarts, and deletion |
| `bash scripts/check-ios27-compatibility.sh` | Unsigned simulator Debug and device Release builds with the iOS 27 SDK or newer |

## Inside the repository

| Source | Responsibility |
| --- | --- |
| [CameraManager](LightMeter/Managers/CameraManager.swift) | Camera session, frame sampling, and depth data |
| [MeteringViewModel](LightMeter/ViewModels/MeteringViewModel.swift) | Metering modes, selected readings, and exposure settings |
| [ExposureCalculator](LightMeter/Models/ExposureCalculator.swift) | Exposure math and compensation |
| [ReadingStore](LightMeter/Models/ReadingStore.swift) | Saved readings, photos, and scan attachments |
| [Views](LightMeter/Views/) | SwiftUI viewfinder, controls, history, and scan comparison |

## Privacy and assets

Camera frames and depth data are processed on the device. Saved photos and imported scan copies stay in the app and may be included in device backups. Deleting a scan copy leaves the original in Photos untouched. See the [privacy notice](doc/release/privacy.html) for details.

Film presets provide metering guidance. Experimental color simulation uses separately installed lookup tables in Debug builds. The repository does not include the third-party tables. See the [resource manifest](doc/roadmap/spektrafilm/manifest.json) (checked by [audit.py](doc/roadmap/spektrafilm/audit.py)) before distributing any derived assets.

The project code uses the MIT License. The Lago di Braies photograph by [Finge Holden](https://unsplash.com/photos/a-lake-surrounded-by-mountains-and-trees-NwJ-bJk4VRE) is used under the [Unsplash License](https://unsplash.com/license).
