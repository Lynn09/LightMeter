# latent · English beta listing

[简体中文测试说明](TestFlight.md) · [English privacy policy](privacy-en.html) · [简体中文隐私政策](privacy.html) · [1.0 (2) SpektraFilm Beta prep & test notes](TestFlight-SpektraFilm-Beta.md)

## Beta App Description (Copy-Pasteable)

latent helps film photographers choose an exposure, preview framing and compare a saved viewfinder image with a film scan. Choose a film and exposure index (EI), then lock the aperture or shutter speed. Meter a single spot, combine up to five readings, or check 9, 16 or 25 zones at once.

No account is required. Allow camera access on an iPhone. Distance measurement is optional and requires LiDAR. The eight film presets guide exposure. This beta (candidate version 1.0 (1)) does not include the experimental film simulation tables.

## What to Test (Copy-Pasteable)

1. Match the EI on latent and your reference meter. Aim both at the same evenly lit gray card. Compare aperture and shutter speed and note the light source.
2. Try different film formats and focal lengths from the same position. Check the edges of a saved image against the preview.
3. In a backlit scene, compare spot and multi-spot readings. Take five readings, recompose and capture once. Check that only one photo was saved.
4. Switch between 9, 16 and 25 zones. Lock the frame, move the phone and check that the image and readings stay together. Check highlight zebras and shadow markers, then unlock.
5. In Film & Gear, enable Also Save HD Photo. Compare the two images and the time difference in Readings. Some cameras only save the viewfinder frame. Note the phone model and lens if this happens.
6. Import three scans, align two, relaunch and check that each kept its alignment. Use test data to check deletion. Your originals in Photos should be unchanged.
7. On a LiDAR device, compare distance with a tape measure. On other devices, check that metering still works.
8. Switch between English and Simplified Chinese in iPhone Settings. Check that EI, film selection, roll labels and saved readings stay the same. Report clipped text, especially with larger text sizes.
9. (Optional, if enabled in this build) In Film & Gear -> About latent -> Buy Me a Coffee, check the one-time voluntary tip sheet and sandbox price display. All features work without payment, and TestFlight sandbox purchases do not charge your account.

Send feedback through TestFlight with the app build, iPhone model, iOS version, language, region and steps to reproduce. Crop private information out of screenshots. Original photos are not needed.

## Beta App Review Notes (Copy-Pasteable)

No account or sign-in is required. Allow camera access on a physical iPhone. Tap the grid icon at the lower right, wait for exposure to settle, and tap the lock to freeze the measured frame. Tap again to resume. LiDAR is optional and used for distance measurement only. Exposure readings are estimates. When Also Save HD Photo is enabled in Film & Gear, supported cameras save an additional local HD still alongside the viewfinder frame. In a saved record with a viewfinder photo, use the system photo picker to import scans. Each selected image is stored as a local JPEG copy with its own alignment settings. Swipe to remove a copy or delete the record and its attachments. Neither action changes the originals. The app does not upload photos or records. Device backups may include local data. Optional one-time developer tips are located under Film & Gear > About latent > Buy Me a Coffee (tip products are not yet verified and availability is not guaranteed; no functionality requires payment).

## First-Round Release Scope & Pre-Submission Notes

- Developer account is active. Verify the production team, unique Bundle ID, signing, and candidate version 1.0 (1) before submission. Contact details and App Store Connect backend configuration are not yet verified; enter real details directly in App Store Connect without fabricating placeholders.
- Rollout order: run internal testing on physical devices first, then invite 5 to 10 external testers covering both LiDAR and non-LiDAR iPhones after Beta App Review approval.
- HD photo attachment test: verify Also Save HD Photo in Film & Gear and compare the viewfinder frame, HD still dimensions, and capture delta.
- Optional coffee tip: uses a single consumable in-app purchase (`lightmeter.tip.coffee`, see [coffee.md](coffee.md)). Verify product configuration and sandbox status before external distribution, or hide the entry if unconfigured.
