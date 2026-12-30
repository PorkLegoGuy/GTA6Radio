# Vice Radio

**从 1997 年的初代 GTA 到 GTA VI，随时调回你熟悉的频道。**

Vice Radio 是一款免费的非官方 GTA 电台播放器。选一部作品，左右滑动台标，或转动经典轮盘。电台沿着全天时间轴播放，切回来时，你听到的是此刻正在播出的节目。想听自己的歌，也可以把本地歌单变成专属电台。

**12 部作品 · 159 个电台 · 7 档播客**　｜　[下载与安装](#下载与安装) · [安卓车机版](#安卓车机版) · [自建电台](#自建电台) · [桌面快捷键](#桌面快捷键) · [英文说明](README.en.md)

## 下载与安装

**[Windows v1.0.19 · 构建 24](https://github.com/PorkLegoGuy/GTA6Radio/releases/tag/v1.0.19)** 新增迷你播放器、跨作品收藏轮盘和游戏免打扰模式。可在「设置 → 桌面与游戏」中分别开启。

**[v1.0.18 · Build 23](https://github.com/PorkLegoGuy/GTA6Radio/releases/tag/v1.0.18)** 新增安卓车机精简版。手机和车机分别提供安装包，可以在同一台设备上共存。

| 设备 | 系统要求 | 下载安装包 | 安装提示 |
| :--- | :--- | :--- | :--- |
| **安卓车机** | Android 8.0+，ARM 32 / 64 位 | **[车机精简版 APK · 22.5 MiB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.18/ViceRadioCar-v1.0.18-optimized.apk)** | 支持直接安装 APK 的车机，默认横屏 |
| Android 手机、平板 | Android 8.0+，ARM 32 / 64 位 | [手机轻量版 APK](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.18/ViceRadio-Android-universal-test.apk) | 含望尻相机，调试签名 |
| iPhone、iPad | iOS / iPadOS 17.0+ | [下载 IPA](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.18/ViceRadio-iOS-unsigned.ipa) | 需自行签名安装，也可用 Xcode 编译 |
| Mac | macOS 14.0+，Apple 芯片 | [下载 DMG](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.18/ViceRadio-macOS-arm64-adhoc.dmg) | 拖入「应用程序」；ad hoc 签名，未公证 |
| Windows 电脑 | Windows 10 / 11，x64 或 ARM64 | [下载 EXE · v1.0.19](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-Setup.exe) | 运行安装程序，支持覆盖更新 |

### iOS、macOS 与 Android 轻量测试版

v1.0.18 提供五个轻量测试安装包，版本号仍为 1.0.18；已移除被替代的旧手机、Mac 与车机 beta 安装包。iOS、macOS、Android 通用包分别为 24.43、9.72、39.32 MB；Android 也可按手机架构选择更小的包。1 MB = 1,000,000 字节。

| 平台 | 下载 | 大小（MB） | 安装说明 |
| :--- | :--- | ---: | :--- |
| iOS | [ViceRadio-iOS-unsigned.ipa](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.18/ViceRadio-iOS-unsigned.ipa) | 24.43 | 未签名，需自行签名 |
| macOS · Apple 芯片 | [ViceRadio-macOS-arm64-adhoc.dmg](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.18/ViceRadio-macOS-arm64-adhoc.dmg) | 9.72 | ad hoc 签名，未公证 |
| Android · 通用 | [ViceRadio-Android-universal-test.apk](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.18/ViceRadio-Android-universal-test.apk) | 39.32 | Release 构建，调试签名 |
| Android · arm64-v8a | [ViceRadio-Android-arm64-v8a-test.apk](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.18/ViceRadio-Android-arm64-v8a-test.apk) | 33.18 | Release 构建，调试签名 |
| Android · armeabi-v7a | [ViceRadio-Android-armeabi-v7a-test.apk](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.18/ViceRadio-Android-armeabi-v7a-test.apk) | 32.71 | Release 构建，调试签名 |

Android 测试包使用调试证书，无法覆盖不同签名的已安装版本；卸载会清除数据，升级前请先确认签名。公共手机构建未预置私人扫描服务地址。

[轻量版说明、验证范围和重新构建](docs/LIGHTWEIGHT_BUILDS.md) · [SHA-256 校验值](docs/LIGHTWEIGHT_SHA256SUMS.txt)

> [!IMPORTANT]
> **已经装过 39.8 MiB 的车机测试版？** 旧版和精简版包名相同、签名不同，无法直接覆盖安装。卸载旧版会清除本地收藏、设置和缓存。想保留数据，可以继续使用旧版。首次安装请直接选车机精简版，无需卸载手机版。

[本版更新日志](RELEASE_NOTES.md) · [所有版本与历史安装包](https://github.com/PorkLegoGuy/GTA6Radio/releases)

## 安卓车机版

**浏览其他作品时，当前电台继续播。** 比如，你可以一边听 GTA VI 的 Cocoteo FM，一边翻到初代 GTA。首页底部的播放条会保留当前电台，点爱心即可收藏，也能暂停、切台，或点封面回到播放页。

![安卓车机上的横排选台界面，当前选中 Cocoteo FM，顶部可切换直播电台和播客点播](docs/screenshots/car-radio.jpg)

<p align="center">
  <img src="docs/screenshots/car-home.jpg" alt="车机版 GTA VI 首页，显示 23 个电台和 7 档播客" width="49%" />
  <img src="docs/screenshots/car-now-playing.jpg" alt="浏览初代 GTA 的 7 个电台时，底部播放条仍显示 GTA VI 的 Cocoteo FM" width="49%" />
</p>

- **横屏与分屏**　矮屏会缩小作品标志，首页也可滚动，避免播放条挡住「进入电台」。车机强制竖屏或进入分屏时，横屏背景会按窗口比例居中裁切。
- **保留原画质**　28 张横屏轮播图、48 张历代主题背景和台标全部保留。移除竖屏图库并压缩代码和资源后，安装包从 39.8 MiB 减至 **22.5 MiB**，缩小约 **43.4%**。
- **车机独立安装**　应用名为 Vice Radio，包名为 `com.leonida.viceradio.car`，使用调试证书签名。支持后台播放、定时关闭和自建电台，不包含相机功能、模型或相机权限。请停车后再安装和设置。

## 选台与收听

从作品首页左右滑动，或用底部作品栏快速切换。GTA VI 收录了 23 个电台和 7 档播客。想从头听一期节目，切到「播客点播」即可，也可以拖动进度条跳到感兴趣的片段。

| 作品 | 电台数 | 作品 | 电台数 |
| :--- | ---: | :--- | ---: |
| GTA（1997） | 7 | 自由城故事 | 10 |
| 伦敦 1969 与 1961 | 12 | 罪恶都市故事 | 9 |
| GTA 2 | 11 | GTA IV | 22 |
| GTA III | 9 | 血战唐人街 | 11 |
| 罪恶都市 | 9 | GTA V | 25 |
| 圣安地列斯 | 11 | GTA VI | 23 |

**选台**　可以在 GTA VI 风格的横排电台条和 GTA V 风格的经典轮盘之间切换。点当前台标即可开关广播，收藏后可以只看常听的台。切台时有模拟调频声，支持 DJ 串场混音和自动音量均衡。

**定时关闭**　可选 15、30、45、60 或 90 分钟，也可自定义 1 至 480 分钟。结束前音量会逐渐降低。

<details>
<summary>查看 GTA VI 的 7 档播客</summary>

- Drunk Kings
- Final Act
- Fuck, Marry, Murder
- The Safe Trap
- Vice City True Stories
- The Sniper of La Perle
- Thrillbilly Mud Club Radio

</details>

## 自建电台

iOS、Android、macOS 和 Windows 均支持 **Self Radio**。以安卓端为例，几步就能把自己的音乐放进选台轮盘。

1. 打开「设置」→「自建本地电台」→「新建电台」。
2. 选择音乐文件夹或多首音频，填写电台名称，设置频率和台标。频率留空时默认为 `108.0 FM`。
3. 选择全天随机轮播或按顺序播放，点击「保存电台」。在「自建本地电台」分类或 GTA VI 电台列表末尾都能找到它。

支持 MP3、FLAC、M4A、OGG、WAV 和 AAC 等格式，具体取决于平台解码能力。播放器会读取内嵌封面、歌名、歌手和专辑信息，也能使用文件夹里的 `cover.jpg` 或 `folder.png`。播放时可以切歌、暂停续播或拖动进度条。

## 手机与平板

以下为轻量版在 iPhone 17 / iOS 27.2 模拟器上的 Release 实测截图；播放验证使用本地静音样本。

![iOS 实测：首页、横条选台、经典轮盘与首页播放条](docs/screenshots/ios-radio-tested.jpg)

<details>
<summary>查看横屏、播客进度、预览与收藏实测截图</summary>

![横屏布局](docs/screenshots/ios-landscape-tested.jpg)
![播客暂停、续播与快进快退](docs/screenshots/ios-playback-tested.jpg)
![页面预览与播放状态](docs/screenshots/ios-preview-tested.jpg)
![收藏筛选与电台开关](docs/screenshots/ios-favorites-tested.jpg)

</details>

<p align="center">
  <img src="docs/screenshots/ios-carousel.jpg" alt="iOS 横排选台" width="28%" />
  <img src="docs/screenshots/ios-wheel.jpg" alt="iOS 经典轮盘" width="28%" />
  <img src="docs/screenshots/waink-scanner.jpg" alt="iOS 望尻相机的车辆识别画面" width="28%" />
</p>

- **首页播放条**　iOS 和 Android 首页底部显示正在播放的电台或播客、封面和曲目信息。点按播放条即可回到播放页，音频无需重新加载。12 部作品的主题背景、轮播插画和台标也已更新。
- **锁屏和耳机控制**　iOS 支持锁屏封面和灵动岛，Android 支持通知栏、锁屏和蓝牙耳机控制。本版修复了 Android 轮盘松手跳回 Flash FM，以及自动切歌后媒体卡片信息不更新的问题。
- **WAiNK 望尻相机**　从手机端作品首页进入，扫描车辆、切换原厂与游戏风格车标，生成分享卡片。公共版本不预设私人识别服务，可按[相机配置指南](docs/WAINK_SCANNER_GUIDE.md)接入自建 Cloudflare Worker 或兼容 OpenAI 接口的视觉模型。

<details>
<summary>查看更多安卓手机截图与 CarPlay 开发演示</summary>

<p align="center">
  <img src="docs/screenshots/android-carousel.jpg" alt="安卓手机版横排选台" width="35%" />
  <img src="docs/screenshots/android-wheel.jpg" alt="安卓手机版经典轮盘" width="35%" />
</p>

**CarPlay 开发演示**　仓库保留了 [CarPlay 界面代码](GTA6Radio/CarPlay/CarPlaySceneDelegate.swift)，默认 iOS 工程未启用该功能。上方的安卓车机版可独立安装运行。

<p align="center">
  <img src="docs/screenshots/carplay-demo.jpg" alt="CarPlay 实车开发演示，默认 iOS 构建未启用" width="68%" />
</p>

</details>

## 桌面快捷键

在 Windows 和 macOS 上，长按快捷键即可在当前窗口上方呼出电台。横排模式可从屏幕顶部滑出，轮盘模式下松开快捷键即可选台。

<p align="center">
  <img src="docs/screenshots/windows-gta6-bar.jpg" alt="Windows 桌面顶部的横排电台条" width="49%" />
  <img src="docs/screenshots/windows-gta5-wheel.jpg" alt="Windows 桌面中央的悬浮轮盘" width="49%" />
</p>

| 默认操作 | Windows | macOS |
| :--- | :--- | :--- |
| 长按呼出，松开隐藏 | `Alt + R` | `Option + R` |
| 上一个 / 下一个电台 | `Alt + ← / →` | `Option + ← / →` |
| 上一部 / 下一部作品 | `Alt + ↑ / ↓` | `Option + ↑ / ↓` |
| 打开或关闭跨作品收藏轮盘（需先开启） | `Alt + Shift + R` | — |
| 开关广播 | `Alt + P` | `Option + 空格` |
| 切换横排与轮盘 | `Alt + M` | `Option + Shift + G` |

**多显示器**　可固定在指定显示器、使用主屏或跟随鼠标。设置里能预览位置，也可从菜单栏或托盘快速切换。断开显示器后会自动回退。开启全屏防误触后，游戏或视频全屏时会停用顶部悬停，快捷键仍然可用。

**macOS**　从菜单栏打开「音源与音频包」，统一管理在线音源、离线缓存和本地目录。支持系统媒体键和控制中心，底部作品栏位于程序坞上方。

**Windows**　从系统托盘打开设置，可修改快捷键和呼出方式。显示电台界面时，用左右键或滚轮切台，上下键切换收藏、电台和点播，`Ctrl + 滚轮` 调节音量，`Esc` 收起界面。

### Windows 桌面与游戏

左键单击系统托盘里的 Vice Radio 图标，进入「桌面与游戏」。以下三项默认关闭，勾选后立即生效，重启后仍会保留。

- **迷你播放器**支持横条与封面布局。拖动可移动，双击打开主界面，右键进入设置。可调整不透明度、置顶和锁定位置。开启鼠标穿透后，可从托盘进入设置恢复点击。
- **跨作品收藏轮盘**与主界面共用星标，可搜索并排列各代电台和自建台，每页显示 8、12 或 16 台。按 `Alt + Shift + R` 呼出，滚轮或方向键选择，回车收听，`Page Up / Page Down` 翻页，`Esc` 退出。关闭轮盘会保留收藏。
- **游戏免打扰模式**让切台、切换作品和切换样式的快捷键在后台生效，暂停顶部悬停呼出。前台窗口全屏时，同屏小窗自动隐藏，退出全屏后恢复。仍可手动呼出电台或收藏轮盘。

## 音源与离线收听

- **在线收听**　可使用内置试用源，或在设置中填写自建音频目录或 `manifest.json` 地址。使用 Cloudflare R2、NAS 或静态服务器时，请参阅[自定义音源指南](docs/CUSTOM_SOURCE_GUIDE.md)。
- **离线缓存**　可以手动缓存常听的电台。新版加强了 iOS、Android 和 macOS 的下载完整性检查，遇到损坏的缓存会清理并尝试回退。手机端还修复了自动缓存误清理手动下载内容的问题。
- **本地音频包**　已有按电台整理的录音，可以直接导入音频包。需要整理或上传自有音源时，可使用[音频包处理脚本](scripts/prepare_radio_pack.py)和 [R2 上传脚本](scripts/upload_to_r2.py)。

## 本地编译

<details>
<summary>展开查看 iOS、Android 手机版、macOS 和 Windows 的构建步骤</summary>

### iOS（Xcode + XcodeGen）

```bash
brew install xcodegen
xcodegen generate
open GTA6Radio.xcodeproj
```

在 Xcode 的「签名与功能」中选择自己的开发团队，再编译运行。

### Android 手机版（Gradle / JDK 17）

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

### Windows（PowerShell）

依赖 Windows 自带的 `.NET Framework 4.8` 编译器，首次运行会自动拉取 WebView2 依赖并复用 `GTA6Radio/Resources/` 素材：

```powershell
cd windows
powershell -ExecutionPolicy Bypass -File .\build.ps1
# 生成文件：windows\dist\ViceRadio-Setup.exe
```

</details>

## 项目与致谢

Vice Radio 由 [PorkLegoGuy](https://github.com/PorkLegoGuy) 开发，早期版本使用 Google Antigravity 与 Gemini 辅助开发。项目灵感、电台元数据、部分台标及备用测试音源来自 ShrikarT 的开源项目 [gta-radio-player](https://github.com/ShrikarT/gta-radio-player)（[gtamusic.fun](https://gtamusic.fun)）。详见[致谢名单](CREDITS.md)。

[提交问题或建议](https://github.com/PorkLegoGuy/GTA6Radio/issues) · [社区交流 · LINUX DO](https://linux.do/) · [MIT 许可证](LICENSE)

## 免责声明

本项目为非商业的粉丝作品，供个人学习和技术交流，与 Rockstar Games、Take-Two Interactive 无隶属、合作或官方背书关系。Grand Theft Auto 及相关名称、台标、图片和音频的权利归各自权利人所有，部分台标由粉丝制作。

仓库不包含受版权保护的游戏音频文件。请仅导入或使用你有权使用的音频及第三方音源。项目代码按 [MIT 许可证](LICENSE) 提供，该许可不涵盖第三方素材。如有权利方面的问题，请通过 [GitHub Issues](https://github.com/PorkLegoGuy/GTA6Radio/issues) 联系，我们会在核实后及时处理。
