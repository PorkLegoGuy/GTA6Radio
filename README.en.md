# Vice Radio

![iOS 17+](https://img.shields.io/badge/iOS-17.0%2B-000000?logo=apple)
![macOS 14+](https://img.shields.io/badge/macOS-14.0%2B-000000?logo=apple)
![Android 8.0+](https://img.shields.io/badge/Android-8.0%2B-3DDC84?logo=android&logoColor=white)
![Windows 10/11](https://img.shields.io/badge/Windows-10%2F11%20x64%2FARM64-0078D6?logo=windows&logoColor=white)
![Built with Antigravity](https://img.shields.io/badge/Built%20with-Google%20Antigravity-4285F4?logo=google&logoColor=white)
![Powered by Gemini](https://img.shields.io/badge/Model-Gemini-8E75B2?logo=googlegemini&logoColor=white)
![License: MIT](https://img.shields.io/badge/License-MIT-green)

[简体中文](README.md) | **English**

> [!NOTE]
> **Unofficial fan project**
>
> This project is free and non-commercial, and is not affiliated with or endorsed by Rockstar Games or Take-Two Interactive. Grand Theft Auto and all related names, logos, and artwork are trademarks of their respective owners. All music, station recordings, and artwork belong to their respective rights holders and are used here for non-commercial fan purposes; some station logos are fan-made, and this repository bundles no copyrighted game audio files. Rights holders can request removal via [GitHub Issues](https://github.com/PorkLegoGuy/GTA6Radio/issues) and it will be taken down promptly.

A cross-platform GTA VI-style radio player for **iOS (SwiftUI / UIKit)**, **macOS (AppKit / SwiftUI Liquid Glass)**, **Android (Kotlin / Jetpack Compose)**, and **Windows (Win32 / WebView2)**. Includes 23 live stations and 7 On Demand podcasts, with 24/7 timeline sync, local audio pack support, custom Cloudflare R2 / NAS manifests, and offline caching.

Prebuilt packages are available on the [Releases](https://github.com/PorkLegoGuy/GTA6Radio/releases) page:
- **macOS**: `ViceRadio-macOS-arm64-adhoc.dmg` (Apple silicon; ad hoc signed, not notarized; drag the app into Applications)
- **Windows**: [ViceRadio-Setup.exe · v1.0.19](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-Setup.exe) (one-click installer & updater)
- **Android**: `ViceRadio-Android-universal-test.apk` (Release build, debug signed; per-ABI packages also available)
- **iOS**: `ViceRadio-iOS-unsigned.ipa` (sign before installation, or build with Xcode)

---

## Lightweight test builds · v1.0.18

Five lightweight test packages keep version 1.0.18. Superseded mobile, Mac and car beta packages have been removed. Sizes use decimal MB (1 MB = 1,000,000 bytes).

| Platform | Download | Size (MB) | Installation |
| :--- | :--- | ---: | :--- |
| iOS | [ViceRadio-iOS-unsigned.ipa](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.18/ViceRadio-iOS-unsigned.ipa) | 24.43 | Unsigned; sign before installation |
| macOS · Apple silicon | [ViceRadio-macOS-arm64-adhoc.dmg](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.18/ViceRadio-macOS-arm64-adhoc.dmg) | 9.72 | Apple silicon; ad hoc signed, not notarized |
| Android · universal | [ViceRadio-Android-universal-test.apk](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.18/ViceRadio-Android-universal-test.apk) | 39.32 | Release build, debug signed |
| Android · arm64-v8a | [ViceRadio-Android-arm64-v8a-test.apk](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.18/ViceRadio-Android-arm64-v8a-test.apk) | 33.18 | Release build, debug signed |
| Android · armeabi-v7a | [ViceRadio-Android-armeabi-v7a-test.apk](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.18/ViceRadio-Android-armeabi-v7a-test.apk) | 32.71 | Release build, debug signed |

The Android test packages cannot replace an installed app signed with a different certificate. Uninstalling clears local data. Public mobile builds do not include a private scanner service address.

[Build notes, validation scope and rebuilding](docs/LIGHTWEIGHT_BUILDS.md) · [SHA-256 checksums](docs/LIGHTWEIGHT_SHA256SUMS.txt)

## Screenshots

### Windows Desktop (GTA VI Top Strip / GTA V 30-Slot Floating Wheel)
<p align="center">
  <img src="docs/screenshots/windows-gta6-bar.jpg" alt="Windows GTA VI Top Bar" width="48%" />
  <img src="docs/screenshots/windows-gta5-wheel.jpg" alt="Windows GTA V Floating Wheel" width="48%" />
</p>

### iOS & WAiNK Vehicle Scanner

Release build tested on the iPhone 17 simulator running iOS 27.2, using local silent audio for playback checks.

![Tested iOS home, carousel, classic wheel and now-playing bar](docs/screenshots/ios-radio-tested.jpg)

[Landscape](docs/screenshots/ios-landscape-tested.jpg) · [Podcast pause, resume and seeking](docs/screenshots/ios-playback-tested.jpg) · [Page preview](docs/screenshots/ios-preview-tested.jpg) · [Favorites](docs/screenshots/ios-favorites-tested.jpg)

<p align="center">
  <img src="docs/screenshots/ios-carousel.jpg" alt="iOS GTA VI Carousel" width="28%" />
  <img src="docs/screenshots/ios-wheel.jpg" alt="iOS Classic Wheel" width="28%" />
  <img src="docs/screenshots/waink-scanner.jpg" alt="WAiNK Vehicle Scanner" width="28%" />
</p>

### Android Client
<p align="center">
  <img src="docs/screenshots/android-carousel.jpg" alt="Android GTA VI Carousel" width="28%" />
  <img src="docs/screenshots/android-wheel.jpg" alt="Android Classic Wheel" width="28%" />
</p>

### CarPlay Demo
<p align="center">
  <img src="docs/screenshots/carplay-demo.jpg" alt="CarPlay Now Playing Demo" width="68%" />
</p>

---

## Features

### Radio & Playback
- **23 Live Stations + 7 On Demand Podcasts**: Includes `Drunk Kings`, `Final Act`, `Fuck, Marry, Murder`, `The Safe Trap`, `Vice City True Stories`, `The Sniper of La Perle`, and `Thrillbilly Mud Club Radio`, with seek scrubbing and in-place mute/resume on the active station.
- **Two Interface Styles**: Switch between the GTA VI horizontal top strip and the classic GTA V circular wheel.
- **Broadcast Details**: 24/7 Unix-anchored live clock, dual-deck DJ voice-over ducking and crossfades, 2.4 kHz analog FM tuning static and detent clicks, automatic volume leveling (AGC), and sleep timer (`15 / 30 / 45 / 60 / 90` min with a 3-second fade-out).
- **Flexible Audio Sources & Self Radio**: Supports **Self Radio custom local stations** (custom logo, local music folder/files, embedded cover art & metadata tags, manual track skip & seek), built-in trial stream source, custom `manifest.json` or base URLs (see [`docs/CUSTOM_SOURCE_GUIDE.md`](docs/CUSTOM_SOURCE_GUIDE.md)), and per-station offline caching.

### Windows Desktop (`windows/`)
- **Fullscreen Blur Overlay**: Uses Windows DWM acrylic blur behind the HUD. Supports the GTA VI top horizontal strip (top-edge mouse hover or hotkey) and a 30-slot GTA V floating circular wheel (23 stations + 7 podcasts).
- **Game-Style Controls**: Hold the global hotkey to show and release to hide (wheel mode tunes on release; default `Alt+R`, customizable in settings). Auto-hide pauses whenever the cursor rests over the radio strip or wheel.
- **Direct Local Pack Import**: Plays `.ogg`, `.m4a`, `.mp3`, `.flac`, and `.wav` files directly in-place without transcoding or copying. Recognizes `<root>/<Station Name>/<audio>` and `DJ & Idents` subfolders automatically.
- **Standalone Tray Settings**: Click the system tray icon to open settings in a standard window with Per-Monitor HiDPI scaling and automatic Windows Dark/Light theme support. The installer detects existing install locations for in-place updates.

#### Windows Default Shortcuts (Customizable in Settings)

| Shortcut / Action | Description |
| :--- | :--- |
| `Alt + R` (Hold) | Summon fullscreen blurred HUD, release to hide (wheel tunes on release; tap-toggle option in Settings) |
| `Alt + ←` / `Alt + →` | Global previous / next station |
| `Alt + P` | Global play / mute toggle |
| `Alt + M` | Switch between GTA VI Top Strip and GTA V Floating Wheel |
| `←` / `→` or Mouse Wheel | Step stations / podcasts while HUD is open (customizable) |
| `↑` / `↓` | Switch between `Favorites` / `Radio` / `On Demand` (top strip mode) |
| `Space` / `X` or Click Active Tile | Toggle play / mute in-place |
| `Ctrl + Wheel` or `+` / `-` | Adjust volume |
| Top Screen Edge Hover | Summon top strip automatically (GTA VI bar mode) |
| `Esc` / Click Blurred Area | Hide HUD (left-click tray icon to open Settings) |

### macOS Desktop (`macos/`)
- **Native Fullscreen Liquid Glass HUD**: Renders a unified fullscreen `NSGlassEffectView` refractive surface (with `.fullScreenUI` blur fallback on macOS 14–15), matching the **GTA VI top horizontal strip** (`Favorites` / `Radio` / `On Demand`) and **30-slot GTA V circular wheel** (23 live stations + 7 podcasts) at ~60 MB RAM and ~6.9 MB `.dmg`.
- **Zero-Permission Global Hotkeys & Menu Bar App**: Registers global hotkeys via Carbon without requiring Accessibility permissions (default `Option+R` hold-to-show / release-to-hide, `Option+←/→`, `Option+Space`, `Option+Shift+G`), plus top-edge hover summon, Control Center `Now Playing`, and Mac keyboard Media Keys.
- **Local Packs & Settings Window**: Mounts `.m4a`, `.mp3`, `.flac`, `.wav`, and `.aac` directories directly (plus automatic `.ogg` conversion when `ffmpeg` is installed) and provides a native 5-tab settings window from the menu bar icon.

### iOS & Android (`GTA6Radio/`, `android/`)
- **System Media Controls**: Native `MPNowPlayingInfoCenter` integration on iOS (Dynamic Island + full-screen Lock Screen artwork) and Media3 lock-screen / Bluetooth controls on Android.
- **WAiNK Vehicle Scanner (Home Screen)**: Mobile camera vehicle scanner with reticle animation, parody/real badges, sound effects, scan history, and share cards; supports both Self-Hosted Cloudflare Workers and custom OpenAI-compatible Vision APIs with a built-in JSON prompt (see [`docs/WAINK_SCANNER_GUIDE.md`](docs/WAINK_SCANNER_GUIDE.md)).
- **CarPlay Support**: CarPlay templates are included in `GTA6Radio/CarPlay/CarPlaySceneDelegate.swift` (entitlement disabled by default so free Apple IDs can sign and build; re-enable in project settings if you have a paid Apple Developer account).

---

## Self-Hosting Audio on Cloudflare R2 / NAS

Use [`scripts/prepare_radio_pack.py`](scripts/prepare_radio_pack.py) and [`scripts/upload_to_r2.py`](scripts/upload_to_r2.py) to convert local `.ogg` / `.m4a` packs, generate `manifest.json`, and upload to Cloudflare R2 (credentials are read from environment variables only):

```bash
export R2_ACCOUNT_ID="your-account-id"
export R2_ACCESS_KEY_ID="your-access-key-id"
export R2_SECRET_ACCESS_KEY="your-secret-access-key"
python3 scripts/upload_to_r2.py --pack-dir /path/to/pack --bucket your-bucket
```

Then enter your `https://your-domain/manifest.json` URL in app settings and save to sync.

---

## Building Locally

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

### macOS (Xcode + XcodeGen, builds `.dmg`)

```bash
brew install xcodegen
./macos/build_dmg.sh
# Output: build/Vice Radio.app & build/ViceRadio-macOS.dmg
```

### Windows (PowerShell, no extra SDK required)

Uses the built-in Windows `.NET Framework 4.8` compiler, fetches WebView2 automatically on first build, and reuses shared assets from `GTA6Radio/Resources/`:

```powershell
cd windows
powershell -ExecutionPolicy Bypass -File .\build.ps1
# Output: windows\dist\ViceRadio-Setup.exe
```

---

## Credits & Community

- Inspiration, station metadata, logos, and optional backup test stream from **ShrikarT**'s open-source project [ShrikarT/gta-radio-player](https://github.com/ShrikarT/gta-radio-player) ([gtamusic.fun](https://gtamusic.fun)). See [`CREDITS.md`](CREDITS.md).
- Community: [LINUX DO](https://linux.do/) ([https://linux.do](https://linux.do))

---

## Disclaimer

1. This is an independent, fan-made open-source project for educational and personal use. It is **not** affiliated with, endorsed by, or sponsored by **Rockstar Games**, **Take-Two Interactive**, or any of their subsidiaries.
2. All game titles, radio station names, logos, and related artwork remain trademarks and copyrights of **Rockstar Games** and their respective rights holders.
3. This repository contains and distributes **no copyrighted game audio files**. The application only acts as a media player for local files or user-configured streams; users are solely responsible for the legality and licensing of any local audio packs (`.ogg` / `.m4a`, etc.) or third-party URLs they import.
4. Provided "as is" under the [MIT License](LICENSE) for non-commercial, personal study and demonstration only. If any rights holder believes content in this repository infringes their rights, please open an Issue and it will be promptly removed or replaced.
