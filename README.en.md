# Vice Radio — Native iOS & Android GTA VI Radio Player

![iOS 17+](https://img.shields.io/badge/iOS-17.0%2B-000000?logo=apple)
![Android 8.0+](https://img.shields.io/badge/Android-8.0%2B%20Phone%20%26%20Tablet-3DDC84?logo=android&logoColor=white)
![SwiftUI & Compose](https://img.shields.io/badge/UI-SwiftUI%20%7C%20Jetpack%20Compose-F05138?logo=swift&logoColor=white)
![Built with Antigravity](https://img.shields.io/badge/Built%20with-Google%20Antigravity-4285F4?logo=google&logoColor=white)
![Powered by Gemini](https://img.shields.io/badge/Model-Gemini-8E75B2?logo=googlegemini&logoColor=white)
![License: MIT](https://img.shields.io/badge/License-MIT-green)

**Language:** [简体中文](README.md) | **English**

> **by PorkLegoGuy** · Built with **Google Antigravity (Gemini)** · Original inspiration and backup test audio source by **ShrikarT**: [gta-radio-player](https://github.com/ShrikarT/gta-radio-player) ([gtamusic.fun](https://gtamusic.fun))

A cross-platform native radio player (**iOS SwiftUI/UIKit + Android Kotlin/Jetpack Compose & Media3**) faithfully recreating the **Grand Theft Auto VI** radio experience across Phones and Tablets. Includes all **23 official live radio stations** plus **On Demand podcasts**, custom Cloudflare R2 / NAS remote manifests, offline caching, iOS Dynamic Island, and Android Media3 lock-screen & Bluetooth controls.

---

## Screenshots

<p align="center">
  <img src="docs/screenshots/portrait-carousel.jpg" alt="GTA VI Horizontal Carousel (V-ROCK)" width="270" />
  <img src="docs/screenshots/portrait-wheel.jpg" alt="Classic 360° Radio Wheel (FLASH FM)" width="270" />
  <img src="docs/screenshots/portrait-station2.jpg" alt="HD Character Backdrop & Cache (KALEIDOSCOPE FM)" width="270" />
</p>

---

## Key Features

1. **Dual-Mode GTA Radio & Official On Demand Podcasts (v1.0.15)**
   - **All 7 Official GTA VI On Demand Podcasts**: Built-in catalog & high-res station logos for `Drunk Kings`, `Final Act`, `Fuck Marry Murder`, `The Safe Trap`, `Vice City True Stories`, `The Sniper of La Perle`, and `Thrillbilly Mud Club Radio`, streaming from the shared Cloudflare R2 mirror with automatic `gtamusic.fun` failover and interactive seek scrubbing, alongside all 23 live stations.
   - **In-Place Power Without Separate `RADIO OFF` Tile**: Both Carousel and Classic 360° Wheel display only the 23 playable stations; toggle power directly on the active station, wheel center, or bottom-right Power button. Turning OFF keeps your station selected while blurring both the backdrop and all station icons at half color saturation until switched back ON.
   - **Native Sleep Timer + Clean HUD Symmetry**: Native Sleep Timer (`15 / 30 / 45 / 60 / 90` min with 3-second smooth fade-out) right next to Settings beside the Power pill, plus a compact native glass **WAiNK Scanner** entry button at top-right.
   - **Centered Carousel & Enlarged Landscape HUD**: Mathematically centered 1:1 square station logos with snap scrolling across Portrait, Landscape, and Tablet layouts, bottom `[L1] ━━▮━━━━ [R1]` scrubber, **28 official GTA VI character & key-art backdrops**, authentic 2.4 kHz analog FM tuning static + detent clicks on both iOS and Android (**30s timeout fallback** to built-in demo synth).
   - **1:1 Dual-Deck DJ Voice-Over Mixing & 24/7 Director**: Real dual-player crossfade engine that ducks music and layers `DJ Outro` / `Ident` over a song's ending, and sneaks the next song in underneath `DJ Intro` ("hitting the post").

2. **WAiNK Vehicle Scanner (iOS + Android)**
   - Faithful 3-stage reticle brackets and spinning 6-petal rosette, real vs. GTA parody brand badges, headlight-aware locked/unlocked status (`lightsOn`), translucent cyan-to-violet radial silhouette fill, extracted scanning loop SFX, scan history replay, and native system photo share cards.

3. **Native Dynamic Island + Lock Screen Full-Screen Cover Art**
   - Built directly on **`MPNowPlayingInfoCenter` + `MPRemoteCommandCenter`** (matching Apple Music natively without extra Live Activity cards):
     - Compact Dynamic Island displays square station/episode artwork on the left and live system audio indicators on the right;
     - Tap the artwork on the Lock Screen to expand **full-screen cover art**, and press `⏮ / ⏭` to switch radio stations up or down.

4. **Shared R2 Offline Mirror + Automatic Fallback + Manual Per-Station Cache**
   - **Shared R2 Offline Mirror**: All 23 continuous station mixes and 7 On Demand podcasts stream directly from the shared Cloudflare R2 mirror with automatic failover to `gtamusic.fun`. Auto-caching is disabled by default while manual per-station offline caching remains available.
   - **Custom Remote Source**: Left blank by default with no prefilled private URLs; enter your own `manifest.json` or audio base URL in **Stations & Sources** and tap **Save** (mutually exclusive with the built-in source while preserving your saved URL).
   - **CarPlay Module Ready**: Full CarPlay templates exist in [`GTA6Radio/CarPlay/CarPlaySceneDelegate.swift`](GTA6Radio/CarPlay/CarPlaySceneDelegate.swift); CarPlay entitlements are disabled by default so you can sideload and sign with a free personal Apple ID, and can be re-enabled anytime with a paid Apple Developer account.

---

## Self-Hosting Audio on Cloudflare R2 / NAS

Use [`scripts/prepare_radio_pack.py`](scripts/prepare_radio_pack.py) and [`scripts/upload_to_r2.py`](scripts/upload_to_r2.py) to transcode `.ogg` / `.m4a` station packs into lightweight `.m4a` files, generate `manifest.json`, and upload concurrently to Cloudflare R2 (credentials are read solely from environment variables and never stored in the repository):

```bash
export R2_ACCOUNT_ID="your-account-id"
export R2_ACCESS_KEY_ID="your-access-key-id"
export R2_SECRET_ACCESS_KEY="your-secret-access-key"
python3 scripts/upload_to_r2.py --pack-dir /path/to/pack --bucket your-bucket
```

Once uploaded, enter your manifest URL (for example `https://your-r2-domain.example.com/manifest.json`) in the app settings and tap **Save → Sync & Apply Now**.

---

## Building Locally

### iOS (Xcode + XcodeGen)

```bash
brew install xcodegen
xcodegen generate
open GTA6Radio.xcodeproj
```

- Select your personal or developer Team under **Signing & Capabilities** and run directly on your iPhone or Simulator.

### Android (Kotlin + Jetpack Compose + Media3)

Located under [`android/`](android/) with R8 minification & resource shrinking (~15 MB release APK), supporting Phones and Tablets across Portrait and Landscape orientations (`minSdk 26` / `targetSdk 35`):

```bash
cd android
./gradlew testReleaseUnitTest assembleRelease
```

---

## Credits, Tools & License

- **Author & Toolchain**: Created by **PorkLegoGuy** in collaboration with **Google Antigravity (Gemini)** using **Xcode / XcodeGen / SwiftUI**, released under the **MIT License** ([`LICENSE`](LICENSE)).
- **Original Inspiration**: Special thanks to **ShrikarT** for open-sourcing [`ShrikarT/gta-radio-player`](https://github.com/ShrikarT/gta-radio-player) ([`https://gtamusic.fun`](https://gtamusic.fun)), which inspired this project and provides station metadata, logos, and the optional backup test stream (see [`CREDITS.md`](CREDITS.md)).
- **Trademarks**: All Grand Theft Auto VI station names, logos, and broadcast imagery remain trademarks/copyrights of Rockstar Games and their respective rights holders. This repository contains **no** copyrighted game audio files.
