# Vice Radio

**12 games · 159 stations · 7 podcasts**　 [简体中文](README.md) · [Release notes](https://github.com/PorkLegoGuy/GTA6Radio/releases/tag/v1.0.19) · [Report an issue](https://github.com/PorkLegoGuy/GTA6Radio/issues)

Tune in with the station strip or the classic wheel. Each station follows a continuous broadcast schedule, so you can leave and come back to whatever is playing now. Turn a local music folder into your own station with Self Radio.

## Download v1.0.19

| Platform | Installer | What to know |
| --- | --- | --- |
| Android 8+ | [Lite APK · 24.5 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-Android-Lite-test.apk) | Draws vehicle outlines after capture. No model download needed. |
| Android 8+ | [Enhanced APK · 37.2 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-Android-Enhanced-test.apk) | Supports optional models for live focus and finer outlines. |
| iOS or iPadOS 17+ | [Unsigned IPA · 24.5 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-iOS-unsigned.ipa) | Sign before installing. Supports offline vehicle identification. |
| macOS 14+ on Apple silicon | [DMG · 9.6 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-macOS-arm64-adhoc.dmg) | Drag to Applications. Ad hoc signed and unnotarized. |
| Windows 10 or 11, x64 or ARM64 | [Setup EXE · 12.0 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-Setup.exe) | Run the installer to update in place. |

Both Android builds support 32-bit and 64-bit ARM and use the same debug signature and package ID. Choose one. [SHA-256 checksums](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/SHA256SUMS) · [All versions](https://github.com/PorkLegoGuy/GTA6Radio/releases)

**Android head units**　[Standalone v1.0.19 APK](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadioCar-v1.0.19-optimized.apk) for landscape displays. It has no camera and can coexist with the phone app. Its signature differs from the older 39.8 MiB car beta. Removing that beta erases its local data.

## WAiNK vehicle scanner

The scanner traces the vehicle, then keeps the full mask and a looping sound active while it waits for a result. Swipe the lower-right panel for the original estimate. Registration fees, sale values and security details are game simulations.

- **iOS** uses Vision for outlines. Download [EfficientNet-B4](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-VehicleClassifier-v1.vrcar), [SigLIP](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-SigLIP-v1.vrcar) or both. Under Scanner Settings, choose offline recognition and import the `.vrcar` files. Photos stay on the device in offline mode.
- **Android Enhanced** accepts [384 for live focus](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/yolo11n_seg_384.onnx) and [640 for photos](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/yolo11n_seg_640.onnx). Under Scanner Settings → Vehicle outlines, choose **Import .onnx files**. These models detect and outline vehicles. Make and model identification still requires a network service.

Cloud recognition sends a compressed photo to a service you configure. [Setup guide in Chinese](docs/WAINK_SCANNER_GUIDE.md) · [Model sources and licenses](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/MODEL-NOTICES.txt)

<details>
<summary>View scanner settings and sample results</summary>

![iOS model settings, offline result and example online vehicle card](docs/screenshots/ios-scanner-19.jpg)

</details>

## Mac and Windows

Enable the mini player, favorites wheel and Game Mode independently under **Desktop & Games**. Open favorites with `Option + Shift + R` on Mac or `Alt + Shift + R` on Windows. Use the arrow keys or scroll to select, then press Return to tune in.

![Mac favorites wheel with cover and compact mini player layouts](docs/screenshots/mac-desktop-19.jpg)

[Desktop controls](docs/USER_GUIDE.md#桌面快捷键) · [Self Radio](docs/USER_GUIDE.md#自建电台) · [Custom sources](docs/CUSTOM_SOURCE_GUIDE.md) · [Phone screenshots](docs/USER_GUIDE.md#手机与平板)

<details>
<summary>Build locally</summary>

### iOS (Xcode + XcodeGen)

```bash
brew install xcodegen
xcodegen generate
open GTA6Radio.xcodeproj
```

Select your personal or developer Team under **Signing & Capabilities** and run on a device or simulator.

### Android (Gradle / JDK 17)

```bash
cd android
./gradlew testReleaseUnitTest assembleRelease
```

For the enhanced build, run `./gradlew testReleaseUnitTest assembleRelease -PwithVehicleModel=true` inside `android/`. Download the weights separately.

### macOS (Xcode + XcodeGen, builds `.dmg`)

```bash
brew install xcodegen
./macos/build_dmg.sh
# Output: build/Vice Radio.app & build/ViceRadio-macOS.dmg
```

### Windows (PowerShell, no extra SDK required)

Uses the built-in Windows `.NET Framework 4.8` compiler, fetches WebView2 automatically on first build, and reuses shared assets from `GTA6Radio/Resources/`.

```powershell
cd windows
powershell -ExecutionPolicy Bypass -File .\build.ps1
# Output: windows\dist\ViceRadio-Setup.exe
```

</details>

## Credits and disclaimer

Developed by [PorkLegoGuy](https://github.com/PorkLegoGuy). Thanks to ShrikarT for [gta-radio-player](https://github.com/ShrikarT/gta-radio-player) and [gtamusic.fun](https://gtamusic.fun), which provided inspiration, metadata, some artwork and a backup test stream. [Credits](CREDITS.md) · [Community](https://linux.do/)

Vice Radio is an unofficial, noncommercial fan project with no affiliation with or endorsement from Rockstar Games or Take-Two Interactive. The [MIT License](LICENSE) covers project code. Trademarks, artwork and third-party models remain subject to their respective rights and licenses. This repository contains no copyrighted game audio. Use only sources you have permission to play.
