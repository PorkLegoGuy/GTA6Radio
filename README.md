# Vice Radio

![iOS 17+](https://img.shields.io/badge/iOS-17.0%2B-000000?logo=apple)
![macOS 14+](https://img.shields.io/badge/macOS-14.0%2B-000000?logo=apple)
![Android 8.0+](https://img.shields.io/badge/Android-8.0%2B-3DDC84?logo=android&logoColor=white)
![Windows 10/11](https://img.shields.io/badge/Windows-10%2F11%20x64%2FARM64-0078D6?logo=windows&logoColor=white)
![Built with Antigravity](https://img.shields.io/badge/Built%20with-Google%20Antigravity-4285F4?logo=google&logoColor=white)
![Powered by Gemini](https://img.shields.io/badge/Model-Gemini-8E75B2?logo=googlegemini&logoColor=white)
![License: MIT](https://img.shields.io/badge/License-MIT-green)

**简体中文** | [English](README.en.md)

> [!NOTE]
> **非官方粉丝项目（Unofficial fan project）**
>
> 本项目完全免费且非商业用途，与 Rockstar Games 或 Take-Two Interactive 无任何隶属、合作或官方背书关系。Grand Theft Auto 及所有相关名称、台标与视觉素材均为其各自权利人的商标或版权所有，仅用于非商业性质的粉丝展示与交流，部分电台台标为粉丝自制。所有音乐、电台录音与图片素材的版权均归原权利人所有；本仓库本身不包含受版权保护的游戏音频文件。如权利人要求下架或移除相关内容，请通过 [GitHub Issues](https://github.com/PorkLegoGuy/GTA6Radio/issues) 联系，我们将在核实后第一时间处理。

一个跨平台的 GTA VI 风格电台播放器，支持 **iOS（SwiftUI / UIKit）**、**macOS（AppKit / SwiftUI Liquid Glass）**、**Android（Kotlin / Jetpack Compose）** 和 **Windows（Win32 / WebView2）**。包含 23 个直播电台、7 档 On Demand 播客，支持 24/7 时间轴同步播放、本地音频包导入、自定义 Cloudflare R2 / NAS 音源以及离线缓存。

安装包可在 [Releases](https://github.com/PorkLegoGuy/GTA6Radio/releases) 页面直接下载：
- **macOS**：`ViceRadio-macOS.dmg`（拖拽 `Vice Radio.app` 至 `Applications` 即可，支持原生液态玻璃）
- **Windows**：`ViceRadio-Setup.exe`（一键安装/覆盖更新）
- **Android**：`ViceRadio-v*.apk`
- **iOS**：`ViceRadio.ipa`（配合 AltStore / SideStore / Sideloadly / TrollStore 安装，或用 Xcode 本地编译）

---

## 界面预览

### Windows 桌面端（GTA VI 横排 HUD / GTA V 30 槽位悬浮轮盘）
<p align="center">
  <img src="docs/screenshots/windows-gta6-bar.jpg" alt="Windows GTA VI 顶部横向电台条" width="48%" />
  <img src="docs/screenshots/windows-gta5-wheel.jpg" alt="Windows GTA V 悬浮圆形轮盘" width="48%" />
</p>

### iOS 与 WAiNK 望尻相机
<p align="center">
  <img src="docs/screenshots/ios-carousel.jpg" alt="iOS GTA VI 横向电台条" width="28%" />
  <img src="docs/screenshots/ios-wheel.jpg" alt="iOS 圆形轮盘" width="28%" />
  <img src="docs/screenshots/waink-scanner.jpg" alt="WAiNK 望尻相机车辆识别" width="28%" />
</p>

### Android 客户端
<p align="center">
  <img src="docs/screenshots/android-carousel.jpg" alt="Android GTA VI 横向电台条" width="28%" />
  <img src="docs/screenshots/android-wheel.jpg" alt="Android 圆形轮盘" width="28%" />
</p>

### CarPlay 实车演示
<p align="center">
  <img src="docs/screenshots/carplay-demo.jpg" alt="CarPlay 实车播放界面" width="68%" />
</p>

---

## 主要功能

### 通用播放与电台体验
- **23 个直播电台 + 7 档官方播客**：包含 `Drunk Kings`、`Final Act`、`Fuck, Marry, Murder`、`The Safe Trap`、`Vice City True Stories`、`The Sniper of La Perle`、`Thrillbilly Mud Club Radio`，支持进度拖拽与原地点击当前电台开关静音。
- **双模式切台界面**：支持 GTA VI 横向电台条与经典 GTA V 圆形轮盘两种样式切换。
- **电台细节还原**：24/7 时间轴同步、双轨 DJ 叠播混音（歌尾切入 DJ 旁白 / 新歌前奏渐入）、2.4kHz 模拟 FM 调频电流声与档位按键音、自动音量均衡（AGC）、定时关闭（`15 / 30 / 45 / 60 / 90` 分钟，最后 3 秒渐弱）。
- **多种音源、自建本地电台与离线缓存**：支持 **Self Radio 自建本地电台**（自定义台标、本地音乐文件夹/多音频导入、内嵌封面与专辑解析、手动切歌与进度拖拽）、内置试用播放源、自定义 `manifest.json` / 音频目录链接（详见 [`docs/CUSTOM_SOURCE_GUIDE.md`](docs/CUSTOM_SOURCE_GUIDE.md)），以及按电台手动离线缓存。

### Windows 桌面端（`windows/`）
- **全屏虚化 HUD**：调用系统 DWM 实时虚化背景；GTA VI 横排样式支持屏幕顶部悬停或快捷键呼出，GTA V 轮盘样式支持 30 槽位（23 电台 + 7 播客）悬浮圆形轮盘。
- **游戏习惯交互**：默认长按全局快捷键呼出、松开按键隐藏（轮盘模式下松手自动切台，默认 `Alt+R`，可在设置中改为短按或自定义键位）；鼠标停留在电台条或轮盘上时不会自动隐藏。
- **直接导入本地音频包**：无需转码或复制文件，直接选择本地目录即可读取 `.ogg` / `.m4a` / `.mp3` / `.flac` / `.wav`，按 `根目录/<电台名>/<音频文件>` 和 `DJ & Idents` 子目录自动分类。
- **独立设置窗口**：点击系统托盘图标单独打开，适配高分屏（Per-Monitor HiDPI）与 Windows 深/浅色模式；安装器自动识别已有安装路径。

#### Windows 默认快捷键（均可在设置中自定义）

| 快捷键 / 操作 | 功能 |
| :--- | :--- |
| `Alt + R`（长按） | 呼出全屏虚化电台 HUD，松开隐藏（轮盘模式松手自动切台；可在设置改为短按切换） |
| `Alt + ←` / `Alt + →` | 全局切换上 / 下一个电台 |
| `Alt + P` | 全局开启 / 静音广播 |
| `Alt + M` | 全局切换 GTA VI 顶部横排 / GTA V 悬浮轮盘 |
| `←` / `→` 或 鼠标滚轮 | HUD 呼出时切换电台 / 播客（左右键可在设置中自定义） |
| `↑` / `↓` | 横排模式下切换 `收藏` / `电台` / `随选收听` |
| `Space` / `X` 或点击当前台标 | 原地开启 / 静音广播 |
| `Ctrl + 滚轮` 或 `+` / `-` | 调节主音量 |
| 鼠标靠近屏幕顶部 | 横排模式下自动滑出电台条 |
| `Esc` / 点击空白虚化区 | 隐藏 HUD（左键点击托盘图标打开设置） |

### macOS 原生桌面端（`macos/`）
- **原生全屏液态玻璃 HUD**：直接调用 macOS `NSGlassEffectView` 全屏折射模糊（macOS 14–15 自动回退系统毛玻璃），复刻 **GTA VI 顶部横向电台条**（收藏 / 电台 / 随选收听）与 **GTA V 30 槽位悬浮圆形轮盘**（23 电台 + 7 播客）；安装包仅约 6.9 MB，常驻内存约 60 MB。
- **零权限全局快捷键 & 菜单栏常驻**：通过 Carbon 注册全局快捷键（无需申请辅助功能权限），默认 `Option+R` 长按呼出 / 松开隐藏、`Option+←/→` 切台、`Option+Space` 开关、`Option+Shift+G` 切换横排/轮盘风格，并支持屏幕顶部悬停呼出、系统控制中心 `Now Playing` 与 Mac 媒体键控制。
- **本地音频包 & 独立设置窗**：支持导入本地电台目录（`.m4a` / `.mp3` / `.flac` / `.wav` / `.aac`；本机装有 `ffmpeg` 时支持 `.ogg` 自动转码），通过顶部菜单栏图标打开设置窗口。

### iOS & Android 移动端（`GTA6Radio/`、`android/`）
- **系统媒体控制**：iOS 接入 `MPNowPlayingInfoCenter`（支持灵动岛与锁屏全屏封面），Android 接入 Media3 锁屏与蓝牙耳机切台控制。
- **WAiNK 望尻相机（首页入口）**：车辆轮廓扫描、原厂/游戏恶搞车标切换、音效循环、历史记录与分享卡片；支持切换自建 Cloudflare Worker 或任意 OpenAI 兼容视觉大模型 API（内置提示词，配置说明见 [`docs/WAINK_SCANNER_GUIDE.md`](docs/WAINK_SCANNER_GUIDE.md)）。
- **CarPlay 代码预留**：`GTA6Radio/CarPlay/CarPlaySceneDelegate.swift` 已包含 CarPlay 界面代码，默认关闭 Entitlement 以便免费 Apple ID 签名，拥有付费开发者账号后可在工程配置中开启。

---

## 自建 Cloudflare R2 / NAS 音源

项目附带 [`scripts/prepare_radio_pack.py`](scripts/prepare_radio_pack.py) 和 [`scripts/upload_to_r2.py`](scripts/upload_to_r2.py)，可将本地 `.ogg` / `.m4a` 音频包批量转码、生成 `manifest.json` 并上传至 Cloudflare R2（密钥仅通过环境变量传入）：

```bash
export R2_ACCOUNT_ID="your-account-id"
export R2_ACCESS_KEY_ID="your-access-key-id"
export R2_SECRET_ACCESS_KEY="your-secret-access-key"
python3 scripts/upload_to_r2.py --pack-dir /path/to/pack --bucket your-bucket
```

上传后在客户端设置中填入 `https://your-domain/manifest.json` 并保存同步即可。

---

## 本地编译

### iOS（Xcode + XcodeGen）

```bash
brew install xcodegen
xcodegen generate
open GTA6Radio.xcodeproj
```

在 **Signing & Capabilities** 选择自己的 Apple ID 或开发者 Team 即可编译运行。

### Android（Gradle / JDK 17）

```bash
cd android
./gradlew testReleaseUnitTest assembleRelease
```

### macOS（Xcode + XcodeGen，生成 `.dmg`）

```bash
brew install xcodegen
./macos/build_dmg.sh
# 生成文件：build/Vice Radio.app 与 build/ViceRadio-macOS.dmg
```

### Windows（PowerShell，无需额外 SDK）

依赖 Windows 自带的 `.NET Framework 4.8` 编译器，首次运行会自动拉取 WebView2 依赖并复用 `GTA6Radio/Resources/` 素材：

```powershell
cd windows
powershell -ExecutionPolicy Bypass -File .\build.ps1
# 生成文件：windows\dist\ViceRadio-Setup.exe
```

---

## 致谢与社区

- 灵感、电台元数据、部分台标与备用测试音源来自 **ShrikarT** 的开源项目 [ShrikarT/gta-radio-player](https://github.com/ShrikarT/gta-radio-player)（[gtamusic.fun](https://gtamusic.fun)），详见 [`CREDITS.md`](CREDITS.md)。
- 社区交流与友链：[LINUX DO](https://linux.do/)（[https://linux.do](https://linux.do)）

---

## 免责声明

1. 本项目为个人开源学习与兴趣项目，与 **Rockstar Games**、**Take-Two Interactive** 及任何相关方无任何官方关联、授权或背书。
2. 项目中提及的游戏名称、电台名称、台标、视觉设计等相关商标及著作权均归 **Rockstar Games** 及其各自合法权利人所有。
3. 本仓库**不包含、也不分发任何受版权保护的游戏音频文件**。程序仅提供播放器界面与通用音频流/本地文件播放能力；用户自行导入的本地音频包（`.ogg` / `.m4a` 等）或自行配置的第三方远端音频源，其合法性与版权责任均由用户自行承担。
4. 本项目基于 [MIT License](LICENSE) 按“现状”提供，仅限个人学习、技术交流与非商业用途，请勿用于任何商业分发或侵犯他人合法权益的用途。如权利人认为仓库中的任何素材涉及侵权，请提交 Issue 联系，确认后将及时删除或替换。
