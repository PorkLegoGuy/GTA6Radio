# Vice Radio

GTA radio on your phone and desktop, with a station carousel, the classic wheel, and room for your own music.

[简体中文](README.md) · [Downloads](#downloads) · [WAiNK scanner](#waink-scanner) · [User guide](docs/USER_GUIDE.md) · [Release notes](RELEASE_NOTES.md) · [Report an issue](https://github.com/PorkLegoGuy/GTA6Radio/issues)

![iOS home, station carousel, classic wheel and home playback bar](docs/screenshots/ios-radio-tested.jpg)

## Downloads

**v1.0.19** now includes mobile build 27 for iOS and Android. Download optional models from scanner settings and install them automatically after verification. Mac and Windows retain mini players, a favorites wheel across games, and game mode.

| Platform | Download | Installation |
| --- | --- | --- |
| **iPhone / iPad** · iOS 17+ | [IPA · 24.5 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-iOS-unsigned.ipa) | Unsigned, requires your own signing method |
| Android phone / tablet · Android 8+ | [APK · 37.2 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-Android-test.apk) | Online recognition, offline model downloads and import, live focus and photo segmentation |
| Mac · macOS 14+, Apple silicon | [DMG · 9.6 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-macOS-arm64-adhoc.dmg) | Drag to Applications, ad hoc signed and unnotarized |
| Windows 10 / 11 · x64, ARM64 | [Installer · 12.0 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-Setup.exe) | Run the EXE to install or update |
| Android car head unit · Android 8+ | [Separate car app · 23.7 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadioCar-v1.0.19-optimized.apk) | Landscape and ultrawide layouts, installs alongside the phone app |

Both mobile clients are build 27. Android retains the previous application ID and test signing certificate, allowing an update that preserves settings, history and imported models. The iOS IPA is unsigned and requires your own signing method. Models stay outside the app bundle. Download them from scanner settings when needed, or import existing files.

[All assets and previous releases](https://github.com/PorkLegoGuy/GTA6Radio/releases) · [SHA-256 checksums](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/SHA256SUMS) · [Installation guide](docs/USER_GUIDE.md)

## Stations and playback

Browse **159 stations across 12 games**, from the original GTA to GTA VI. Swipe between games and choose either the horizontal station carousel or the classic wheel. Tap the selected station to switch the radio on or off, and filter the list to your favorites.

Stations follow a continuous timeline. Switching back brings you to the current program. GTA VI also has seven on-demand podcasts with seeking and pause/resume.

- Adjust tuning effects, DJ voice-over mixing and automatic volume leveling in Settings.
- Set a sleep timer for 15, 30, 45, 60 or 90 minutes, or choose a custom duration from 1 to 480 minutes. Playback fades out at the end.
- Cache stations manually, import audio packs or configure your own source. [Audio source guide](docs/CUSTOM_SOURCE_GUIDE.md)

## iPhone and iPad

The home playback bar keeps the current station within reach while browsing other games. Lock-screen artwork, Dynamic Island and headset controls are supported. Landscape mode rearranges the wheel and program information.

<p align="center">
  <img src="docs/screenshots/ios-carousel.jpg" alt="iOS station carousel" width="30%" />
  <img src="docs/screenshots/ios-wheel.jpg" alt="iOS classic station wheel" width="30%" />
</p>

![iOS landscape wheel and program information](docs/screenshots/ios-landscape-tested.jpg)

Podcasts and custom stations support pausing, resuming, seeking and skipping forward or backward.

![iOS podcast and custom station playback controls](docs/screenshots/ios-playback-tested.jpg)

<details>
<summary>Page previews and favorites</summary>

<p align="center">
  <img src="docs/screenshots/ios-preview-tested.jpg" alt="iOS page preview and current playback" width="35%" />
  <img src="docs/screenshots/ios-favorites-tested.jpg" alt="iOS favorites and radio toggle" width="35%" />
</p>

These playback screenshots were captured with local silent samples in the v1.0.18 simulator build. Scanner screenshots appear below.

</details>

## WAiNK scanner

Open the scanner from the top right of the game home screen. Aim at a vehicle and hold to scan, or choose a photo. The six-petal animation stays in place while the scanner traces the body. On a slow connection, the completed mask and scanning sound remain until a result, cancellation or error.

The vehicle card sits at the bottom right. Online recognition supports original and parody brand marks. Swipe the card or tap R3 to view details and the estimate. Sale value, registration fee and security status are game simulations.

![iOS offline model settings, offline recognition and online vehicle card](docs/screenshots/ios-scanner-19.jpg)

### Offline recognition on iOS

Tap Download next to a model under WAiNK → Settings → Offline Recognition. The app verifies, compiles and installs it. You can also manually download [SigLIP · 96.9 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-SigLIP-v1.vrcar) or [EfficientNet-B4 · 67.6 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-VehicleClassifier-v1.vrcar). Import the `.vrcar` file in the same settings section. Either model can be used on its own, or both can rank candidates together. iOS uses Vision for outlines and requires no segmentation download.

### Offline recognition on Android

Install the Android phone app and tap Download next to a model under WAiNK → Settings. Once installed, select Offline. Existing .onnx files can still be imported.

| Model | Download | Use |
| --- | --- | --- |
| SigLIP | [96.5 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-Android-SigLIP-v1.onnx) | Works on its own, start here |
| EfficientNet-B4 | [34.8 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-Android-VehicleClassifier-v1.onnx) | Vehicle classification, requires SigLIP or either YOLO model |
| YOLO 384 | [3.3 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/yolo11n_seg_384.onnx) | Live vehicle detection, focus and photo outlines |
| YOLO 640 | [3.4 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/yolo11n_seg_640.onnx) | Outlines for captured and imported photos |

Downloads show progress and support cancellation and retry. Closing settings keeps the transfer running. Keep the app running during a download. A terminated app must restart the download from the beginning, with no partial-download resume. Keep iOS in the foreground for the initial model compilation.

You can also import multiple files at once. With both classifiers installed, their candidates are ranked together. YOLO detects vehicles and extracts outlines. B4 needs SigLIP or either YOLO model to reject scenes without a vehicle.

![Android model import and recognition with airplane mode enabled](docs/screenshots/android-models-19.jpg)

Offline results show the make, model, estimated model years and alternatives. Photos stay on the device, with no automatic cloud fallback. Recognition can be wrong, particularly for vehicles missing from the candidate list. Download `.vrcar` files for iOS and `.onnx` files for Android.

Online recognition requires a service you configure and sends compressed photos to that service. Original logos load by brand, with a local fallback. Parody marks are drawn on the device.

[Model import and cloud setup](docs/WAINK_SCANNER_GUIDE.md) · [Model sources and licenses](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/MODEL-NOTICES.txt)

<details>
<summary>Earlier scanner interface</summary>

<img src="docs/screenshots/waink-scanner.jpg" alt="Earlier iOS WAiNK scanner interface" width="32%" />

</details>

## Android phones and tablets

The phone app includes carousel and wheel layouts, the home playback bar, podcasts, custom stations, notification controls and Bluetooth headset controls. The scanner supports Worker, Vision API and offline recognition. Without a segmentation model it traces photo edges. Import models to enable live vehicle detection and photo segmentation.

<p align="center">
  <img src="docs/screenshots/android-carousel.jpg" alt="Android station carousel" width="32%" />
  <img src="docs/screenshots/android-wheel.jpg" alt="Android classic wheel" width="32%" />
</p>

## Make a station from your music

**Self Radio** is available on all four main clients. Open Settings → Custom Local Stations, select a music folder or audio files, and set a name, logo and frequency. Choose shuffle or sequential playback.

The player reads track names, artists, albums and embedded artwork. It can also use `cover.jpg` or `folder.png` from the folder. Supported formats depend on the platform decoder. [Self Radio guide](docs/USER_GUIDE.md#自建电台)

## Mac

Reveal the station carousel from the top of the screen, or hold `Option + R` to open the wheel. Open Desktop & Gaming from the menu bar to enable mini players, the favorites wheel and game mode.

The mini player has bar and artwork layouts, with dragging, pinning, opacity and click-through controls. Press `Option + Shift + R` for the favorites wheel, use the arrows or scroll wheel to select, and Return to play. Game mode suspends hover activation and hides small windows on the same display as a full-screen application.

![Mac favorites wheel and both mini player layouts](docs/screenshots/mac-desktop-19.jpg)

## Windows

Manage playback and settings from the system tray. Hold `Alt + R` to reveal stations and release to select. The horizontal layout can slide down from the screen top. Multiple monitors, global shortcuts and custom stations are supported.

<p align="center">
  <img src="docs/screenshots/windows-gta6-bar.jpg" alt="Windows station carousel at the top of the desktop" width="49%" />
  <img src="docs/screenshots/windows-gta5-wheel.jpg" alt="Windows classic wheel on the desktop" width="49%" />
</p>

v1.0.19 adds mini players, the favorites wheel and game mode under Desktop & Gaming. Press `Alt + Shift + R` to open favorites. [Desktop shortcuts and settings](docs/USER_GUIDE.md#桌面快捷键)

## Android car app

The separate car app supports landscape and ultrawide screens, background playback, podcasts, sleep timers and custom stations. The bottom playback bar stays available when browsing other games. The car app has no scanner.

![Android car app station carousel and radio/podcast tabs](docs/screenshots/car-radio.jpg)

<p align="center">
  <img src="docs/screenshots/car-home.jpg" alt="Car app GTA VI home" width="49%" />
  <img src="docs/screenshots/car-now-playing.jpg" alt="Car app playback bar while browsing another game" width="49%" />
</p>

v1.0.19 enlarges the icon, scales the interface to the window and leaves space for system controls. It can update the v1.0.18 optimized car app directly. The earlier 39.8 MiB test app has a different signature. [Upgrade details](docs/USER_GUIDE.md#安卓车机版)

<details>
<summary>CarPlay development demo</summary>

<img src="docs/screenshots/carplay-demo.jpg" alt="CarPlay development demo in a car" width="70%" />

The repository retains the [CarPlay interface code](GTA6Radio/CarPlay/CarPlaySceneDelegate.swift). CarPlay is disabled in the default iOS project. This image shows a development demo.

</details>

## Source and documentation

[User guide](docs/USER_GUIDE.md) · [Audio sources](docs/CUSTOM_SOURCE_GUIDE.md) · [Scanner and models](docs/WAINK_SCANNER_GUIDE.md) · [Building locally](docs/USER_GUIDE.md#本地编译) · [Client source for this update](https://github.com/PorkLegoGuy/GTA6Radio/tree/692bd07be3da48210f0337f50194b07a0c19a6c4) · [Source ZIP](https://github.com/PorkLegoGuy/GTA6Radio/archive/692bd07be3da48210f0337f50194b07a0c19a6c4.zip)

The v1.0.19 tag retains the original Windows release commit. Use the source links above or `main` for mobile build 27. Windows, Mac and car app packages are unchanged.

## Credits and license

Developed by [PorkLegoGuy](https://github.com/PorkLegoGuy). Thanks to ShrikarT's [gta-radio-player](https://github.com/ShrikarT/gta-radio-player) and [gtamusic.fun](https://gtamusic.fun) for inspiration, metadata, some station artwork and backup test streams. Early development used Google Antigravity and Gemini. [Full credits](CREDITS.md) · [Community](https://linux.do/)

Vice Radio is an unofficial, non-commercial fan project with no affiliation with or endorsement by Rockstar Games or Take-Two Interactive. Code is available under the [MIT License](LICENSE). Trademarks, artwork and third-party models belong to their respective owners and retain their own licenses. The repository contains no copyrighted game audio. Use audio sources you have permission to use.

## Support me with a cola 🥤

If Vice Radio has been useful to you, you're welcome to buy me a cola to support ongoing maintenance and improvements. Donations are optional and do not affect use of the app.

| Alipay | WeChat Pay | USDT (TRC20) |
| :---: | :---: | :---: |
| <img src="docs/support/alipay.png" alt="Alipay donation QR code" width="180"> | <img src="docs/support/wechat.png" alt="WeChat Pay donation QR code" width="180"> | <img src="docs/support/usdt-trc20.png" alt="USDT TRC20 donation QR code" width="180"> |
