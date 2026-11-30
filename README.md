# Vice Radio — 原生 iOS GTA 6 电台播放器

![iOS 17+](https://img.shields.io/badge/iOS-17.0%2B-000000?logo=apple)
![SwiftUI](https://img.shields.io/badge/SwiftUI-Native-F05138?logo=swift&logoColor=white)
![Built with Antigravity](https://img.shields.io/badge/Built%20with-Google%20Antigravity-4285F4?logo=google&logoColor=white)
![Powered by Gemini](https://img.shields.io/badge/Model-Gemini-8E75B2?logo=googlegemini&logoColor=white)
![License: MIT](https://img.shields.io/badge/License-MIT-green)

**语言 / Language:** **简体中文** | [English](README.en.md)

> **by PorkLegoGuy** · 使用 **Google Antigravity（Gemini）** 协同开发 · 灵感与备用测试音源来自原作者 **ShrikarT** 的开源项目：[gta-radio-player](https://github.com/ShrikarT/gta-radio-player)（[gtamusic.fun](https://gtamusic.fun)）

1:1 还原 **Grand Theft Auto VI** 电台交互体验的原生 SwiftUI + UIKit iOS 应用，收录全部 **23 个官方直播电台** 与 **On Demand 播客点播**，支持自定义 Cloudflare R2 / NAS 远端清单、本地离线缓存、原生灵动岛与锁屏全屏封面播放控制。

---

## 界面预览

<p align="center">
  <img src="docs/screenshots/portrait-carousel.jpg" alt="GTA VI 横向轮播条（V-ROCK）" width="270" />
  <img src="docs/screenshots/portrait-wheel.jpg" alt="经典 360° 圆形轮盘（FLASH FM）" width="270" />
  <img src="docs/screenshots/portrait-station2.jpg" alt="高清人物背景与离线缓存（KALEIDOSCOPE FM）" width="270" />
</p>

---

## 核心特性

1. **双模式 GTA 电台交互（液态玻璃 UI）**
   - **GTA VI 横向轮播条**：1:1 方形电台台标、底栏 `[L1] ━━▮━━━━ [R1]` 调节滑轨、双层 **`直播电台` ↔ `播客点播`** 切换、28 张 GTA VI 官图主角/人物/加载画面动态背景（支持横竖屏），搜台未起播前保持持续电流声与背景模糊、正常出声即变清晰（超时 30 秒自动回落演示音频）。
   - **经典 360° 圆形轮盘**：按住拖动选台即时放大、松手回弹、支持真机触觉棘轮震动反馈与持续调频电流声。
   - **1:1 真实电台双轨 DJ 叠播混音 & 24/7 时间轴**：支持歌曲尾奏渐弱时切入 `DJ Outro` / 台呼旁白、以及歌曲前奏在 `DJ Intro` 尾声垫底渐入的高保真电台混音体验。

2. **原生灵动岛 + 锁屏全屏专辑封面**
   - 直接接入系统级 **`MPNowPlayingInfoCenter` + `MPRemoteCommandCenter`**（与 Apple 自带音乐一致，无多余实时活动卡片）：
     - 后台播放时，灵动岛左侧显示电台方形封面、右侧显示系统动态音频图标；
     - 锁屏卡片轻点封面即可**全屏放大**，按 `⏮ / ⏭` 直接上下切换电台。

3. **自动离线缓存听过的电台 + 自建 R2/NAS 源 + 备用源**
   - **听过即缓存（v1.0.1）**：默认自动在后台缓存听过的电台（优先缓存当前与即将播出的曲目并支持单曲混合合并、LRU 容量上限保护），户外弱网/无网也能秒开。
   - **自定义远端源**：默认留空不内置私人链接，可在「电台与音源设置」填入自己的 `manifest.json` 或音频目录链接并点击 **保存**（与备用源二选一互斥，关闭后自动保留链接）。
   - **CarPlay 模块预留**：`GTA6Radio/CarPlay/CarPlaySceneDelegate.swift` 已实现完整 CarPlay 界面逻辑；当前工程默认关闭 CarPlay Entitlement 以便用免费个人 Apple ID 直接签名安装，拥有付费开发者证书后只需在 `project.yml` / `Info.plist` / `Entitlements` 中重新开启即可。

---

## 自建 Cloudflare R2 / NAS 音源清单工具

使用 [`scripts/prepare_radio_pack.py`](scripts/prepare_radio_pack.py) 与 [`scripts/upload_to_r2.py`](scripts/upload_to_r2.py) 可将本地 `.ogg` / `.m4a` 电台包转码为轻量 `.m4a`、生成 `manifest.json` 并多线程上传至 Cloudflare R2（S3 API 密钥仅通过环境变量传入，绝不写入仓库）：

```bash
export R2_ACCOUNT_ID="your-account-id"
export R2_ACCESS_KEY_ID="your-access-key-id"
export R2_SECRET_ACCESS_KEY="your-secret-access-key"
python3 scripts/upload_to_r2.py --pack-dir /path/to/pack --bucket your-bucket
```

上传完成后在 App 设置页填入你自己的清单地址（例如 `https://your-r2-domain.example.com/manifest.json`）并点击 **保存 → 同步并立即生效** 即可。

---

## 本地编译（Xcode + XcodeGen）

```bash
brew install xcodegen
xcodegen generate
open GTA6Radio.xcodeproj
```

- 在 **Signing & Capabilities** 选择你自己的个人或开发者 Team，直接运行到真机或模拟器即可。

---

## 开发工具与致谢

- **作者 & 协同开发**：由 **PorkLegoGuy** 使用 **Google Antigravity（Gemini）** + **Xcode / XcodeGen / SwiftUI** 协同构建，采用 **MIT License** 开源（见 [`LICENSE`](LICENSE)）。
- **原作者致谢**：感谢 **ShrikarT** 开源的 [`ShrikarT/gta-radio-player`](https://github.com/ShrikarT/gta-radio-player)（[`https://gtamusic.fun`](https://gtamusic.fun)）提供本项目灵感、电台元数据、台标及默认备用测试源（见 [`CREDITS.md`](CREDITS.md)）。
- **版权声明**：所有 Grand Theft Auto VI 相关商标与电台素材版权归 Rockstar Games 及其权利人所有；本仓库不包含任何受版权保护的游戏音频文件。
