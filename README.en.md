# Vice Radio

![iOS 17+](https://img.shields.io/badge/iOS-17.0%2B-000000?logo=apple)
![Android 8.0+](https://img.shields.io/badge/Android-8.0%2B-3DDC84?logo=android&logoColor=white)
![Windows 10/11](https://img.shields.io/badge/Windows-10%2F11%20x64-0078D6?logo=windows&logoColor=white)
![License: MIT](https://img.shields.io/badge/License-MIT-green)

[简体中文](README.md) | **English**

A cross-platform GTA VI-style radio player for **iOS (SwiftUI / UIKit)**, **Android (Kotlin / Jetpack Compose)**, and **Windows (Win32 / WebView2)**. Includes 23 live stations and 7 On Demand podcasts, with 24/7 timeline sync, local audio pack support, custom Cloudflare R2 / NAS manifests, and offline caching.

Prebuilt packages are available on the [Releases](https://github.com/PorkLegoGuy/GTA6Radio/releases) page:
- **Windows**: `ViceRadio-Setup.exe` (one-click installer & updater)
- **Android**: `ViceRadio-v*.apk`
- **iOS**: `ViceRadio.ipa` (install via AltStore / SideStore / Sideloadly / TrollStore, or build with Xcode)

---

## Screenshots

<p align="center">
  <img src="docs/screenshots/portrait-carousel.jpg" alt="GTA VI Horizontal Strip" width="270" />
  <img src="docs/screenshots/portrait-wheel.jpg" alt="Classic Radio Wheel" width="270" />
  <img src="docs/screenshots/portrait-station2.jpg" alt="Backdrop & Cache" width="270" />
</p>

---

## Features

### Radio & Playback
- **23 Live Stations + 7 On Demand Podcasts**: Includes `Drunk Kings`, `Final Act`, `Fuck, Marry, Murder`, `The Safe Trap`, `Vice City True Stories`, `The Sniper of La Perle`, and `Thrillbilly Mud Club Radio`, with seek scrubbing and in-place mute/resume on the active station.
- **Two Interface Styles**: Switch between the GTA VI horizontal top strip and the classic GTA V circular wheel.
- **Broadcast Details**: 24/7 Unix-anchored live clock, dual-deck DJ voice-over ducking and crossfades, 2.4 kHz analog FM tuning static and detent clicks, automatic volume leveling (AGC), and sleep timer (`15 / 30 / 45 / 60 / 90` min with a 3-second fade-out).
- **Flexible Audio Sources**: Supports the built-in mirror (with `gtamusic.fun` fallback), custom `manifest.json` or base URLs, and manual/automatic per-station offline caching.

### Windows Desktop (`windows/`)
- **Fullscreen Blur Overlay**: Uses Windows DWM acrylic blur behind the HUD. Supports the GTA VI top horizontal strip (top-edge mouse hover or hotkey) and a 30-slot GTA V floating circular wheel (23 stations + 7 podcasts).
- **Game-Style Controls**: Hold the global hotkey to show and release to hide (wheel mode tunes on release; default `Alt+R`, customizable in settings). Auto-hide pauses whenever the cursor rests over the radio strip or wheel.
- **Direct Local Pack Import**: Plays `.ogg`, `.m4a`, `.mp3`, `.flac`, and `.wav` files directly in-place without transcoding or copying. Recognizes `<root>/<Station Name>/<audio>` and `DJ & Idents` subfolders automatically.
- **Standalone Tray Settings**: Click the system tray icon to open settings in a standard window with Per-Monitor HiDPI scaling and automatic Windows Dark/Light theme support. The installer detects existing install locations for in-place updates.

### iOS & Android (`GTA6Radio/`, `android/`)
- **System Media Controls**: Native `MPNowPlayingInfoCenter` integration on iOS (Dynamic Island + full-screen Lock Screen artwork) and Media3 lock-screen / Bluetooth controls on Android.
- **WAiNK Vehicle Scanner**: Mobile-only camera vehicle scanner with reticle animation, parody/real badges, sound effects, scan history, and share cards.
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

### Windows (PowerShell, no extra SDK required)

Uses the built-in Windows `.NET Framework 4.8` compiler, fetches WebView2 automatically on first build, and reuses shared assets from `GTA6Radio/Resources/`:

```powershell
cd windows
powershell -ExecutionPolicy Bypass -File .\build.ps1
# Output: windows\dist\ViceRadio-Setup.exe
```

---

## Credits

- Inspiration, station metadata, logos, and optional backup test stream from **ShrikarT**'s open-source project [ShrikarT/gta-radio-player](https://github.com/ShrikarT/gta-radio-player) ([gtamusic.fun](https://gtamusic.fun)). See [`CREDITS.md`](CREDITS.md).

---

## Disclaimer

1. This is an independent, fan-made open-source project for educational and personal use. It is **not** affiliated with, endorsed by, or sponsored by **Rockstar Games**, **Take-Two Interactive**, or any of their subsidiaries.
2. All game titles, radio station names, logos, and related artwork remain trademarks and copyrights of **Rockstar Games** and their respective rights holders.
3. This repository contains and distributes **no copyrighted game audio files**. The application only acts as a media player for local files or user-configured streams; users are solely responsible for the legality and licensing of any local audio packs (`.ogg` / `.m4a`, etc.) or third-party URLs they import.
4. Provided "as is" under the [MIT License](LICENSE) for non-commercial, personal study and demonstration only. If any rights holder believes content in this repository infringes their rights, please open an Issue and it will be promptly removed or replaced.
