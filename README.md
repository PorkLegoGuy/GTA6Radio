# Vice Radio — 原生 iOS、Android & Windows GTA 6 电台播放器

![iOS 17+](https://img.shields.io/badge/iOS-17.0%2B-000000?logo=apple)
![Android 8.0+](https://img.shields.io/badge/Android-8.0%2B%20Phone%20%26%20Tablet-3DDC84?logo=android&logoColor=white)
![Windows 10/11](https://img.shields.io/badge/Windows-10%2F11%20x64-0078D6?logo=windows&logoColor=white)
![SwiftUI & Compose](https://img.shields.io/badge/UI-SwiftUI%20%7C%20Jetpack%20Compose-F05138?logo=swift&logoColor=white)
![Built with Antigravity](https://img.shields.io/badge/Built%20with-Google%20Antigravity-4285F4?logo=google&logoColor=white)
![Powered by Gemini](https://img.shields.io/badge/Model-Gemini-8E75B2?logo=googlegemini&logoColor=white)
![License: MIT](https://img.shields.io/badge/License-MIT-green)

**语言 / Language:** **简体中文** | [English](README.en.md)

> **by PorkLegoGuy** · 使用 **Google Antigravity（Gemini）** 协同开发 · 灵感与备用测试音源来自原作者 **ShrikarT** 的开源项目：[gta-radio-player](https://github.com/ShrikarT/gta-radio-player)（[gtamusic.fun](https://gtamusic.fun)）

1:1 还原 **Grand Theft Auto VI** 电台交互体验的跨平台原生播放器（**iOS SwiftUI/UIKit + Android Kotlin/Jetpack Compose & Media3 + Windows Win32/WebView2**），收录全部 **23 个官方直播电台** 与 **7 档 On Demand 播客点播**，支持自定义 Cloudflare R2 / NAS 远端清单、Windows 本地 `.ogg` 数据包零转码直读、本地离线缓存、iOS 灵动岛与 Android 锁屏/蓝牙媒体控制。

---

## 界面预览

<p align="center">
  <img src="docs/screenshots/portrait-carousel.jpg" alt="GTA VI 横向轮播条（V-ROCK）" width="270" />
  <img src="docs/screenshots/portrait-wheel.jpg" alt="经典 360° 圆形轮盘（FLASH FM）" width="270" />
  <img src="docs/screenshots/portrait-station2.jpg" alt="高清人物背景与离线缓存（KALEIDOSCOPE FM）" width="270" />
</p>

---

## 核心特性

1. **双模式 GTA 电台交互与官方播客点播（v1.0.15）**
   - **7 档 GTA VI 官方 On Demand 播客全量收录**：内置 `Drunk Kings`、`Final Act`、`Fuck Marry Murder`、`The Safe Trap`、`Vice City True Stories`、`The Sniper of La Perle` 与 `Thrillbilly Mud Club Radio` 全 7 档官方点播节目与高清封面台标，主链高速拉取共享 R2 离线镜像并支持 `gtamusic.fun` 自动故障转移及实时进度拖拽；同时完整收录全部 23 个直播电台并取消独立关机卡。
   - **原生定时关闭 + 设置移至右下角电源键旁**：右下角电源键旁新增原生**定时关闭**（`15 / 30 / 45 / 60 / 90` 分钟，倒计时最后 3 秒平滑渐弱关闭）与**设置**按钮，顶部右上角配备原生紧凑型 **WAiNK 望尻相机**入口。
   - **GTA VI 横向轮播条 & 经典 360° 圆形轮盘**：1:1 居中对齐的方形台标、手机/平板横屏放大仪表盘布局、底栏 `[L1] ━━▮━━━━ [R1]` 滑轨、**28 张 GTA VI 官图主角/人物/加载画面背景**（横/竖屏），真实 2.4kHz 带通模拟 FM 调频电流声与档位咔哒声，30 秒超时自动回落演示音频。
   - **1:1 真实电台双轨 DJ 叠播混音 & 24/7 时间轴**：支持歌曲尾奏渐弱时切入 `DJ Outro` / 台呼旁白、以及歌曲前奏在 `DJ Intro` 尾声垫底渐入的高保真电台混音体验。

2. **WAiNK 望尻相机车辆识别（iOS + Android）**
   - 1:1 还原三段式瞄准框与旋转六瓣菊花动效、原厂/游戏恶搞车标切换、车灯状态联动锁定/解锁判定、青紫半透明全车遮罩扫光填充，以及实况抓取扫描音效循环、历史回看与系统级照片分享卡片。

3. **原生灵动岛 + 锁屏全屏专辑封面**
   - 直接接入系统级 **`MPNowPlayingInfoCenter` + `MPRemoteCommandCenter`**（与 Apple 自带音乐一致，无多余实时活动卡片）：
     - 后台播放时，灵动岛左侧显示电台方形封面、右侧显示系统动态音频图标；
     - 锁屏卡片轻点封面即可**全屏放大**，按 `⏮ / ⏭` 直接上下切换电台。

4. **全台与播客 R2 离线镜像源 + 备用源 + 手动按台缓存**
   - **共享 R2 离线镜像源**：23 个电台主混音与 7 档 On Demand 官方播客主源直接高速拉取共享 Cloudflare R2 镜像，并保留 `gtamusic.fun` 自动故障转移备用链；默认关闭自动本地缓存，可按需手动点击单台「缓存」。
   - **自定义远端源**：默认留空不内置私人链接，可在「电台与音源设置」填入自己的 `manifest.json` 或音频目录链接并点击 **保存**（与内置源二选一互斥，关闭后自动保留链接）。
   - **CarPlay 模块预留**：`GTA6Radio/CarPlay/CarPlaySceneDelegate.swift` 已实现完整 CarPlay 界面逻辑；当前工程默认关闭 CarPlay Entitlement 以便用免费个人 Apple ID 直接签名安装，拥有付费开发者证书后只需在 `project.yml` / `Info.plist` / `Entitlements` 中重新开启即可。

5. **Windows 桌面轻量化客户端（`windows/`，一键安装包约 7 MB）**
   - **全屏实时虚化 HUD + 双风格切换**：1:1 还原 GTA VI 顶部横向电台条（含左侧收藏/电台/随选收听竖轨、固定纯白选中框与 `[←] ━━━▮━━ [→]` 滑轨）与 GTA V 原版 30 槽位悬浮圆形轮盘（23 直播台 + 7 档播客），支持长按全局快捷键呼出松手即切、横排顶部悬停呼出及智能自动隐藏。
   - **本地 `.ogg` 数据包直接导入**：无需转码、无需复制，直接挂载本地电台文件夹（支持 `.ogg` / `.m4a` / `.mp3` / `.flac` / `.wav` 与 `DJ & Idents` 子目录分类），独立系统托盘设置窗口自动适配 Windows 深浅色与 Per-Monitor HiDPI。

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

## 本地编译

### iOS（Xcode + XcodeGen）

```bash
brew install xcodegen
xcodegen generate
open GTA6Radio.xcodeproj
```

- 在 **Signing & Capabilities** 选择你自己的个人或开发者 Team，直接运行到真机或模拟器即可。

### Android（Kotlin + Jetpack Compose + Media3）

位于 [`android/`](android/) 目录，已开启 R8 代码与资源混淆压缩（Release APK 约 15 MB），原生兼容手机与平板设备横竖屏（`minSdk 26` / `targetSdk 35`）：

```bash
cd android
./gradlew testReleaseUnitTest assembleRelease
```

### Windows（Win32 C# + Edge WebView2）

位于 [`windows/`](windows/) 目录，无需安装额外 SDK，使用 Windows 内置 `.NET Framework 4.8` 编译器即可一键打包约 **7 MB** 的 `ViceRadio-Setup.exe`：

```powershell
cd windows
powershell -ExecutionPolicy Bypass -File .\build.ps1
# 输出位于 windows\dist\ViceRadio-Setup.exe
```

---

## 开发工具与致谢

- **作者 & 协同开发**：由 **PorkLegoGuy** 使用 **Google Antigravity（Gemini）** + **Xcode / XcodeGen / SwiftUI** 协同构建，采用 **MIT License** 开源（见 [`LICENSE`](LICENSE)）。
- **原作者致谢**：感谢 **ShrikarT** 开源的 [`ShrikarT/gta-radio-player`](https://github.com/ShrikarT/gta-radio-player)（[`https://gtamusic.fun`](https://gtamusic.fun)）提供本项目灵感、电台元数据、台标及默认备用测试源（见 [`CREDITS.md`](CREDITS.md)）。
- **版权声明**：所有 Grand Theft Auto VI 相关商标与电台素材版权归 Rockstar Games 及其权利人所有；本仓库不包含任何受版权保护的游戏音频文件。
