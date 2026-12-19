<div align="center">

<img src="Targets/TruongScalerApp/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="96" alt="TruongScaler app icon">

# TruongScaler

2× photo enlargement for iPhone with local Core ML models, HDR-aware exports and a before/after library in Files.

[![Download IPA](https://img.shields.io/badge/Download_IPA-0A84FF?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/iant4093/TruongScaler/releases/latest/download/TruongScaler.ipa)

[![CI](https://github.com/iant4093/TruongScaler/actions/workflows/ci.yml/badge.svg)](https://github.com/iant4093/TruongScaler/actions/workflows/ci.yml)
![Platforms](https://img.shields.io/badge/iOS_27%2B-555555)

</div>

TruongScaler doubles a photo's size on the phone with **QuickSRNet (Fast)**, **EDSR (Balanced)** or **HAT-S (Best)**. Process a folder, then compare before and after; each result keeps its model and history. **Open in TruongNoiser** hands a photo to the companion app.

## Screenshots

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/screenshots/input-library.png" width="100%" alt="TruongScaler Input library showing the sample photos available for enlargement">
      <p align="center"><sub><b>Input library</b></sub></p>
    </td>
    <td width="50%" valign="top">
      <img src="docs/screenshots/processed-viewer.png" width="100%" alt="TruongScaler processed photo viewer with a before/after comparison of a saved HAT-S enlargement">
      <p align="center"><sub><b>Before and after</b></sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/screenshots/output-library.png" width="100%" alt="TruongScaler Output library showing automatically saved enlarged photos">
      <p align="center"><sub><b>Output library</b></sub></p>
    </td>
    <td width="50%" valign="top">
      <img src="docs/screenshots/model-settings.png" width="100%" alt="TruongScaler processing settings with HAT-S selected, its processing hint and export controls">
      <p align="center"><sub><b>Processing settings</b></sub></p>
    </td>
  </tr>
  <tr>
    <td colspan="2" align="center" valign="top">
      <img src="docs/screenshots/detail-comparison.png" width="50%" alt="Zoomed TruongScaler comparison showing the same flower detail: original on the left and the native 2× HAT-S result on the right">
      <p align="center"><sub><b>Upscale detail</b></sub></p>
    </td>
  </tr>
</table>

## Features

- **Models:** QuickSRNet, EDSR and HAT-S in Core ML, 192 and 256 input sizes, with pinned and SHA-256-checked weights.
- **Big photos:** tiled processing that keeps memory low on 3–4 GB phones, with a GPU fallback and cleanup after each job.
- **Color and HDR:** HDR-aware processing and exports.
- **Export:** DNG, TIFF, PNG, HEIC and JPEG, keeping EXIF and GPS.
- **Library:** Input and Output views, zoomable before/after, share, Save to Photos and Recently Deleted.

## Install

Download the IPA and sign it with your own Apple account in your sideloading tool (release IPAs are unsigned). Choose an input folder and a separate output folder in Files; keep the output's `originals/`, `metadata/` and `comparison-originals/` folders together so before/after keeps working.

## Tech

| Area | Stack |
|---|---|
| Inference | Core ML (QuickSRNet, EDSR, HAT-S) |
| Imaging | Metal, Core Image, Image I/O |
| App | Swift 6, SwiftUI, UIKit, security-scoped Files access |
| Quality | SwiftLint, strict concurrency, warnings as errors, XCTest, static analysis |
| Delivery | GitHub Actions, unsigned arm64 IPA, `SHA256SUMS`, build attestations |

## Build and test

Needs a Mac with Xcode 27 and an iOS 27 simulator.

```bash
bash scripts/build.sh             # unsigned Debug and Release builds
bash scripts/package-ipa.sh       # package the IPA
```

Every push to `main` that passes CI publishes a release with `TruongScaler.ipa`.

TruongScaler is licensed under the [MIT License](LICENSE). Model licenses ship in the app under [Models/Notices](Targets/TruongScalerApp/Models/Notices/).
