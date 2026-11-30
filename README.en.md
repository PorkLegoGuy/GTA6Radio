# Vice Radio — Native iOS GTA VI Radio Player

![iOS 17+](https://img.shields.io/badge/iOS-17.0%2B-000000?logo=apple)
![SwiftUI](https://img.shields.io/badge/SwiftUI-Native-F05138?logo=swift&logoColor=white)
![Built with Antigravity](https://img.shields.io/badge/Built%20with-Google%20Antigravity-4285F4?logo=google&logoColor=white)
![Powered by Gemini](https://img.shields.io/badge/Model-Gemini-8E75B2?logo=googlegemini&logoColor=white)
![License: MIT](https://img.shields.io/badge/License-MIT-green)

**Language:** [简体中文](README.md) | **English**

> **by PorkLegoGuy** · Built with **Google Antigravity (Gemini)** · Original inspiration and backup test audio source by **ShrikarT**: [gta-radio-player](https://github.com/ShrikarT/gta-radio-player) ([gtamusic.fun](https://gtamusic.fun))

A native SwiftUI + UIKit iOS radio player faithfully recreating the **Grand Theft Auto VI** radio experience. Includes all **23 official live radio stations** plus **On Demand podcasts**, with support for custom Cloudflare R2 / NAS remote manifests, offline caching, native iOS Dynamic Island playback, and Lock Screen full-screen cover art controls.

---

## Screenshots

<p align="center">
  <img src="docs/screenshots/portrait-carousel.jpg" alt="GTA VI Horizontal Carousel (V-ROCK)" width="270" />
  <img src="docs/screenshots/portrait-wheel.jpg" alt="Classic 360° Radio Wheel (FLASH FM)" width="270" />
  <img src="docs/screenshots/portrait-station2.jpg" alt="HD Character Backdrop & Cache (KALEIDOSCOPE FM)" width="270" />
</p>

---

## Key Features

1. **Dual-Mode GTA Radio Experience (Liquid Glass UI)**
   - **GTA VI Horizontal Carousel**: 1:1 square station logos, bottom `[L1] ━━▮━━━━ [R1]` scrubber bar, dual-tier **`Live Radio` ↔ `On Demand`** toggle, **28 official GTA VI character, protagonist & key-art backdrops** (Portrait & Landscape), continuous FM tuning static with synchronized blur until playback begins (with automatic **30s timeout fallback** to built-in demo audio).
   - **Classic 360° Radio Wheel**: Hold and drag to zoom-select any station, spring-back animation on release, native haptic detent feedback, and continuous analog FM static tuning bursts.
   - **1:1 Dual-Deck DJ Voice-Over Mixing & 24/7 Director**: Real dual-`AVPlayer` crossfade engine that ducks music and layers `DJ Outro` / `Ident` over a song's ending, and sneaks the next song in underneath `DJ Intro` ("hitting the post") before swelling back to full volume.

2. **Native Dynamic Island + Lock Screen Full-Screen Cover Art**
   - Built directly on **`MPNowPlayingInfoCenter` + `MPRemoteCommandCenter`** (matching Apple Music natively without extra Live Activity cards):
     - Compact Dynamic Island displays square station/episode artwork on the left and live system audio indicators on the right;
     - Tap the artwork on the Lock Screen to expand **full-screen cover art**, and press `⏮ / ⏭` to switch radio stations up or down.

3. **Auto Offline Caching (v1.0.1) + Custom R2/NAS + Backup Source**
   - **Auto-Cache Listened Stations**: Listened stations are automatically cached in the background (`Caches/StationCache/<station-id>/`, active + upcoming clips first, per-clip hybrid merge, LRU storage limit) for instant startup on weak cellular or offline.
   - **Custom Remote Source**: Left blank by default with no prefilled private URLs; enter your own `manifest.json` or audio base URL in **Stations & Sources** and tap **Save** (mutually exclusive with the backup source while preserving your saved URL).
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

## Building Locally (Xcode + XcodeGen)

```bash
brew install xcodegen
xcodegen generate
open GTA6Radio.xcodeproj
```

- Select your personal or developer Team under **Signing & Capabilities** and run directly on your iPhone or Simulator.

---

## Credits, Tools & License

- **Author & Toolchain**: Created by **PorkLegoGuy** in collaboration with **Google Antigravity (Gemini)** using **Xcode / XcodeGen / SwiftUI**, released under the **MIT License** ([`LICENSE`](LICENSE)).
- **Original Inspiration**: Special thanks to **ShrikarT** for open-sourcing [`ShrikarT/gta-radio-player`](https://github.com/ShrikarT/gta-radio-player) ([`https://gtamusic.fun`](https://gtamusic.fun)), which inspired this project and provides station metadata, logos, and the optional backup test stream (see [`CREDITS.md`](CREDITS.md)).
- **Trademarks**: All Grand Theft Auto VI station names, logos, and broadcast imagery remain trademarks/copyrights of Rockstar Games and their respective rights holders. This repository contains **no** copyrighted game audio files.
