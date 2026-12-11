# Vice Radio (`PorkLegoGuy/GTA6Radio`) — 跨端并行开发项目记忆

本文件供 macOS 与 Windows 上的 Antigravity 自动加载，用作三端（iOS + Android + Windows）共享项目上下文与协作规范。**本文件严禁写入任何私钥、API Key、Token 或私人后端域名。**

---

## 1. 项目定位与多平台仓库结构

- **项目名称**：`Vice Radio`（1:1 还原 **Grand Theft Auto VI** 电台交互体验的跨平台开源粉丝项目）
- **仓库目录与专属分工**：
  - `GTA6Radio/`、`GTA6RadioTests/`、`project.yml`（iOS 客户端，SwiftUI / UIKit + AVPlayer + XcodeGen）：**统一由 macOS 端专属负责开发、测试与打包 IPA**
  - `macos/`（macOS 原生桌面端，AppKit + SwiftUI Liquid Glass + `macos/build_dmg.sh`）：**统一由 macOS 端专属负责开发、测试与打包 DMG**
  - `android/`（Android 客户端，Kotlin + Jetpack Compose + Media3，`minSdk 26` / `targetSdk 35`，开启 R8 压缩）：**统一由 macOS 端专属负责开发、测试与签名打包 APK**
  - `workers/vehicle-scanner/`（Cloudflare Worker，WAiNK 望尻相机云端识别代理与限流）与 `scripts/`（音源转码与 R2 镜像脚本）：**统一由 macOS 端专属维护**
  - `windows/`（Windows 10/11 客户端，.NET Framework 4.8 + WebView2 + `windows/build.ps1` + `windows/src/`）：**由 Windows 端专属负责开发与打包 `ViceRadio-Setup.exe`**
  - `.github/workflows/release-all.yml`：推送 `v*` 标签后触发的统一 CI/CD 发版工作流

---

## 2. 三端共享资源契约（重要）

[`windows/build.ps1`](windows/build.ps1) 在构建时直接从 iOS 资源目录同步公共资产到 `windows/app/assets/`：
- `GTA6Radio/Resources/StationLogos/*.png`
- `GTA6Radio/Resources/gtavi_data.json`
- `GTA6Radio/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png`

因此：
1. 新增或替换任何电台台标、播客封面、`gtavi_data.json` 或应用图标时，**务必保证 iOS 与 Windows 共用的上述文件格式与命名完全兼容**。
2. Android 端台标位于 `android/app/src/main/assets/StationLogos/`，新增或调整台标需同步更新该目录。

---

## 3. 音源、播客与核心交互对齐规范

### 3.1 23 个官方直播电台
- 轮播条与经典 360° 轮盘**仅保留 23 个可播电台，不包含独立 `RADIO OFF` 卡片**；点击当前选中频道、轮盘中心或电源键即可**原地开关**，关机后背景与全部台标同步进入模糊与半色彩饱和度状态。
- **主源**：共享 Cloudflare R2 离线镜像 `https://radio.mingg.qzz.io/`（清单地址：`https://radio.mingg.qzz.io/stations/manifest.json`）。
- **备用故障转移源**：`https://gtamusic.fun` / `https://audio.gtamusic.fun/stations/<id>.m4a`；网络超时（30 秒）自动回落至内置演示合成音频。
- **默认策略**：默认关闭自动本地缓存（保留手动按台缓存）；自定义远端源默认留空，绝不预填私人链接。

### 3.2 7 档官方 On Demand 播客
- 三端须保持一致的 7 档官方播客目录、R2 路径（`https://radio.mingg.qzz.io/podcasts/<id>.m4a`）、备用回退链（`https://audio.gtamusic.fun/stations/<ytId>.m4a`）及封面 ID：
  1. `drunk-kings`
  2. `final-act`
  3. `fuck-marry-murder`
  4. `the-safe-trap`
  5. `vice-city-true-stories`
  6. `the-sniper-of-la-perle`
  7. `thrillbilly-mud-club-radio`
- iOS 与 Android 的 `StationLogos/` 均已内置全部 7 档高清 `.png` 封面，支持进度条拖拽（Seek）与主/备链自动切换。

### 3.3 音频体验与附加功能
- **广播音频引擎**：24/7 时间轴同步、双轨 DJ Voice-Over 叠播混音（`DJ Intro` / `DJ Outro` / 台呼与广告自动压低音乐音量）、真实 2.4kHz 带通模拟 FM 调频电流声与切台咔哒声、AGC 自动音量均衡、原生定时关闭（`15 / 30 / 45 / 60 / 90` 分钟，最后 3 秒平滑渐弱）。
- **WAiNK 望尻相机（iOS + Android）**：三段式瞄准框、旋转六瓣菊花、原厂/游戏恶搞车标切换、车灯状态（`lightsOn`）联动锁定/解锁判定、青紫半透明遮罩填充、扫描循环音效、历史回看与系统照片分享卡片。
- **声明与署名**：MIT License；作者 `PorkLegoGuy`；致谢原作者 `ShrikarT`（[`ShrikarT/gta-radio-player`](https://github.com/ShrikarT/gta-radio-player) / `gtamusic.fun`）；`README.md` / `README.en.md` 与应用设置页均需保留非官方粉丝项目免责声明，仓库内不存放任何受版权保护的游戏音频文件。

---

## 4. 各平台构建与测试命令

- **iOS（仅由 macOS 端执行）**
  - 生成工程：`xcodegen generate`
  - 运行单测：`xcodebuild test -project GTA6Radio.xcodeproj -scheme GTA6Radio -destination 'platform=iOS Simulator,id=<SIMULATOR_UDID>' CODE_SIGNING_ALLOWED=NO`
  - Release 归档：通过构建参数注入 `VICE_SCANNER_HOST=<private-host>`（禁止硬编码进源码或 `Info.plist` 明文）
- **macOS（仅由 macOS 端执行）**
  - 生成并测试：`cd macos && xcodegen generate && xcodebuild test -project ViceRadioMac.xcodeproj -scheme ViceRadioMac -destination 'platform=macOS'`
  - 构建安装包：`./macos/build_dmg.sh`（输出 `build/Vice Radio.app` 与 `build/ViceRadio-macOS.dmg`）
- **Android（仅由 macOS 端日常开发与打包；CI 仅作发版归档）**
  - 在 `android/` 目录执行（需 JDK 17）：
    `./gradlew test assembleRelease -PVICE_SCANNER_HOST=<private-host>`
  - 使用 macOS 本地的 `android/keystore/viceradio-release.jks` 签名，确保覆盖安装兼容性；**Windows 端无需配置 Android Keystore、`VICE_SCANNER_HOST` 或 Cloudflare Token**
- **Windows（仅由 Windows 端执行，Windows 10/11 x64）**
  - 运行 `./windows/build.ps1`（依赖 `.NET Framework 4.8 csc.exe` 与 WebView2），输出安装包 `windows/dist/ViceRadio-Setup.exe`。

---

## 5. 安全红线（严禁提交到 Git）

提交前**必须**检查 `git status` 与 `git diff --cached`，严禁以下内容进入任何跟踪文件、默认值或提交历史：
1. 私人 WAiNK 扫描器域名（仅允许通过 `VICE_SCANNER_HOST` 构建参数或 Secrets 注入）
2. Cloudflare API Token（`cfut_...`）、R2 S3 Access/Secret Key、视觉/大模型 API Key（`sk-...`）、GitHub Token（`ghp_...` / `github_pat_...`）
3. 签名证书与构建产物：`android/keystore/`、`*.jks`、`*.keystore`、`*.p12`、`build/`、`windows/app/`、`windows/dist/`、`windows/vendor/`、`*.ipa`、`*.apk`、`*.exe`、`*.dmg`、`macos/ViceRadioMac.xcodeproj/`

---

## 6. 双机并行协作与发版规范

1. **职责边界（避免双机互相踩踏）**：
   - **Windows 端边界**：仅开发与修改 `windows/` 目录（以及 Windows 专属截图/说明），**不要修改** `GTA6Radio/`、`GTA6RadioTests/`、`macos/`、`android/`、`workers/`、`scripts/`，也不要直接删改 `GTA6Radio/Resources/`（如需新增电台、播客或共享台标，交由 macOS 端统一更新）。
   - **macOS 端边界**：负责 `iOS`、`macOS`、`Android`、`Cloudflare Worker`、R2 音源/播客同步以及 IPA / DMG / APK 签名打包；修改 `GTA6Radio/Resources/` 共享资源时需保持与 `windows/build.ps1`、`macos/project.yml` 兼容。
2. **先拉再改**：双机每次开始新任务前先执行 `git pull --rebase origin main`，各自只在自己的平台目录内提交，改动 `README*.md` 或 `RELEASE_NOTES.md` 前先拉取最新提交以免冲突。
3. **版本号对齐**：发版需同步更新：
   - iOS `GTA6Radio/App/Info.plist`（`CFBundleShortVersionString` 与 `CFBundleVersion`）
   - Android `android/app/build.gradle.kts`（`versionName` 与 `versionCode`）及 `SettingsSheet.kt` 显示版本号
   - Windows 版本信息
   - `RELEASE_NOTES.md` 与 Git Tag `vX.Y.Z`
4. **验证原则**：仅在对应平台测试与构建实际运行通过后汇报结果，使用简洁中文回复并附点击链接。
