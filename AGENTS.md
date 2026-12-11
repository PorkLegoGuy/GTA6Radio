# Vice Radio (`PorkLegoGuy/GTA6Radio`) — 跨端并行开发项目记忆

本文件供 macOS 与 Windows 上的 Antigravity 自动加载，用作三端（iOS + Android + Windows）共享项目上下文与协作规范。**本文件严禁写入任何私钥、API Key、Token 或私人后端域名。**

---

## 1. 项目定位与多平台仓库结构

- **项目名称**：`Vice Radio`（1:1 还原 **Grand Theft Auto VI** 电台交互体验的跨平台开源粉丝项目）
- **仓库目录划分**：
  - `GTA6Radio/`、`GTA6RadioTests/`、`project.yml`：iOS 客户端（SwiftUI / UIKit + AVPlayer + XcodeGen），**由 macOS 端主导维护与构建 IPA**
  - `android/`：Android 客户端（Kotlin + Jetpack Compose + Media3，`minSdk 26` / `targetSdk 35`，开启 R8 压缩），双端与 CI 均可构建
  - `windows/`：Windows 10/11 客户端（.NET Framework 4.8 + WebView2 + `windows/build.ps1` + `windows/src/`），**由 Windows 端主导维护与打包 `ViceRadio-Setup.exe`**
  - `workers/vehicle-scanner/`：Cloudflare Worker（WAiNK 望尻相机云端视觉识别代理与限流）
  - `scripts/`：音源转码（`prepare_radio_pack.py`）与 R2 上传脚本（`upload_to_r2.py`）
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

- **iOS（仅限 macOS）**
  - 生成工程：`xcodegen generate`
  - 运行单测：`xcodebuild test -project GTA6Radio.xcodeproj -scheme GTA6Radio -destination 'platform=iOS Simulator,id=<SIMULATOR_UDID>' CODE_SIGNING_ALLOWED=NO`
  - Release 归档：通过构建参数注入 `VICE_SCANNER_HOST=<private-host>`（禁止硬编码进源码或 `Info.plist` 明文）
- **Android（macOS / Windows / CI）**
  - 在 `android/` 目录执行（需 JDK 17）：
    `./gradlew test assembleRelease -PVICE_SCANNER_HOST=<private-host>`
  - 多机或 CI 构建 Release APK 需使用同一把 `android/keystore/viceradio-release.jks` 与对应口令，避免签名不一致导致无法覆盖安装。
- **Windows（仅限 Windows 10/11 x64）**
  - 运行 `./windows/build.ps1`（依赖 `.NET Framework 4.8 csc.exe` 与 WebView2），输出安装包 `windows/dist/ViceRadio-Setup.exe`。

---

## 5. 安全红线（严禁提交到 Git）

提交前**必须**检查 `git status` 与 `git diff --cached`，严禁以下内容进入任何跟踪文件、默认值或提交历史：
1. 私人 WAiNK 扫描器域名（仅允许通过 `VICE_SCANNER_HOST` 构建参数或 Secrets 注入）
2. Cloudflare API Token（`cfut_...`）、R2 S3 Access/Secret Key、视觉/大模型 API Key（`sk-...`）、GitHub Token（`ghp_...` / `github_pat_...`）
3. 签名证书与构建产物：`android/keystore/`、`*.jks`、`*.keystore`、`*.p12`、`build/`、`windows/app/`、`windows/dist/`、`windows/vendor/`、`*.ipa`、`*.apk`、`*.exe`

---

## 6. 双机并行协作与发版规范

1. **先拉再改**：每次开始新任务先执行 `git pull --rebase origin main`，尽量按平台分目录改代码（macOS 改 `GTA6Radio/`，Windows 改 `windows/`）；改动 `README*.md`、`android/` 或共享 `Resources` 前先对齐最新提交。
2. **版本号对齐**：发版需同步更新：
   - iOS `GTA6Radio/App/Info.plist`（`CFBundleShortVersionString` 与 `CFBundleVersion`）
   - Android `android/app/build.gradle.kts`（`versionName` 与 `versionCode`）及 `SettingsSheet.kt` 显示版本号
   - Windows 版本信息
   - `RELEASE_NOTES.md` 与 Git Tag `vX.Y.Z`
3. **验证原则**：仅在对应平台测试与构建实际运行通过后汇报结果，使用简洁中文回复并附点击链接。
