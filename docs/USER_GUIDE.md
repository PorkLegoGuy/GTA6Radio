# Vice Radio 使用手册

[返回下载页](../README.md) · [选台与收听](#选台与收听) · [自建电台](#自建电台) · [手机与平板](#手机与平板) · [望尻相机](WAINK_SCANNER_GUIDE.md) · [桌面快捷键](#桌面快捷键) · [音源与离线收听](#音源与离线收听) · [本地编译](#本地编译)

## 安卓车机版

[下载独立车机版 v1.0.19](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadioCar-v1.0.19-optimized.apk) · 车机 APK 的 SHA-256 为 `203b510ce533a57b6679b760c2304571766a21ca257459ced3345590b959aed4`

**已安装 v1.0.18 车机精简版的用户可以直接覆盖升级。** 旧车机测试版（39.8 MiB）与精简版签名不同，无法直接覆盖。卸载会清除本地收藏、设置和缓存，想保留数据可以继续使用旧版。车机版与手机版可共存。

**浏览其他作品时，当前电台继续播。** 比如，你可以一边听 GTA VI 的 Cocoteo FM，一边翻到初代 GTA。首页底部的播放条会保留当前电台，点爱心即可收藏，也能暂停、切台，或点封面回到播放页。

![安卓车机上的横排选台界面，当前选中 Cocoteo FM，顶部可切换直播电台和播客点播](screenshots/car-radio.jpg)

<p align="center">
  <img src="screenshots/car-home.jpg" alt="车机版 GTA VI 首页，显示 23 个电台和 7 档播客" width="49%" />
  <img src="screenshots/car-now-playing.jpg" alt="浏览初代 GTA 的 7 个电台时，底部播放条仍显示 GTA VI 的 Cocoteo FM" width="49%" />
</p>

- **图标与界面缩放**　v1.0.19 放大了桌面图标，按可用窗口大小校正显示比例。首页右上角的设置按钮下移，点击区域扩大到 48 dp，超宽屏底部为车机控制栏预留空间。
- **横屏与分屏**　矮屏会缩小作品标志，首页也可滚动，避免播放条挡住「进入电台」。车机强制竖屏或进入分屏时，横屏背景会按窗口比例居中裁切。
- **保留原画质**　28 张横屏轮播图、48 张历代主题背景和台标全部保留。移除竖屏图库并压缩代码和资源后，安装包从 39.8 MiB 减至 **22.6 MiB**，缩小约 **43%**。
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

下图为 v1.0.18 轻量版在 iOS 模拟器上的界面。播放验证使用本地静音样本。

![iOS 实测：首页、横条选台、经典轮盘与首页播放条](screenshots/ios-radio-tested.jpg)

<details>
<summary>查看横屏、播客进度、预览与收藏实测截图</summary>

![横屏布局](screenshots/ios-landscape-tested.jpg)
![播客暂停、续播与快进快退](screenshots/ios-playback-tested.jpg)
![页面预览与播放状态](screenshots/ios-preview-tested.jpg)
![收藏筛选与电台开关](screenshots/ios-favorites-tested.jpg)

</details>

<p align="center">
  <img src="screenshots/ios-carousel.jpg" alt="iOS 横排选台" width="28%" />
  <img src="screenshots/ios-wheel.jpg" alt="iOS 经典轮盘" width="28%" />
  <img src="screenshots/waink-scanner.jpg" alt="iOS 望尻相机的车辆识别画面" width="28%" />
</p>

- **首页播放条**　iOS 和 Android 首页底部显示正在播放的电台或播客、封面和曲目信息。点按播放条即可回到播放页，音频无需重新加载。12 部作品的主题背景、轮播插画和台标也已更新。
- **锁屏和耳机控制**　iOS 支持锁屏封面和灵动岛，Android 支持通知栏、锁屏和蓝牙耳机控制。v1.0.18 修复了 Android 轮盘松手跳回 Flash FM，以及自动切歌后媒体卡片信息不更新的问题。
- **WAiNK 望尻相机**　从作品首页进入。iOS 和 Android 增强版都可导入模型离线识车。Android 也可单独导入车身分割模型。使用云端识车时需自行配置服务。详见[模型下载与相机设置](WAINK_SCANNER_GUIDE.md)。

<details>
<summary>查看更多安卓手机截图与 CarPlay 开发演示</summary>

<p align="center">
  <img src="screenshots/android-carousel.jpg" alt="安卓手机版横排选台" width="35%" />
  <img src="screenshots/android-wheel.jpg" alt="安卓手机版经典轮盘" width="35%" />
</p>

**CarPlay 开发演示**　仓库保留了 [CarPlay 界面代码](../GTA6Radio/CarPlay/CarPlaySceneDelegate.swift)，默认 iOS 工程未启用该功能。上方的安卓车机版可独立安装运行。

<p align="center">
  <img src="screenshots/carplay-demo.jpg" alt="CarPlay 实车开发演示，默认 iOS 构建未启用" width="68%" />
</p>

</details>

## 桌面快捷键

在 Windows 和 macOS 上，长按快捷键即可在当前窗口上方呼出电台。横排模式可从屏幕顶部滑出，轮盘模式下松开快捷键即可选台。

<p align="center">
  <img src="screenshots/windows-gta6-bar.jpg" alt="Windows 桌面顶部的横排电台条" width="49%" />
  <img src="screenshots/windows-gta5-wheel.jpg" alt="Windows 桌面中央的悬浮轮盘" width="49%" />
</p>

| 默认操作 | Windows | macOS |
| :--- | :--- | :--- |
| 长按呼出，松开隐藏 | `Alt + R` | `Option + R` |
| 上一个 / 下一个电台 | `Alt + ← / →` | `Option + ← / →` |
| 上一部 / 下一部作品 | `Alt + ↑ / ↓` | `Option + ↑ / ↓` |
| 打开或关闭跨作品收藏轮盘（需先开启） | `Alt + Shift + R` | `Option + Shift + R` |
| 开关广播 | `Alt + P` | `Option + 空格` |
| 切换横排与轮盘 | `Alt + M` | `Option + Shift + G` |

**多显示器**　可固定在指定显示器、使用主屏或跟随鼠标。设置里能预览位置，也可从菜单栏或托盘快速切换。断开显示器后会自动回退。开启全屏防误触后，游戏或视频全屏时会停用顶部悬停，快捷键仍然可用。

**macOS**　从菜单栏打开「音源与音频包」，统一管理在线音源、离线缓存和本地目录。支持系统媒体键和控制中心，底部作品栏位于程序坞上方。

**Windows**　从系统托盘打开设置，可修改快捷键和呼出方式。显示电台界面时，用左右键或滚轮切台，上下键切换收藏、电台和点播，`Ctrl + 滚轮` 调节音量，`Esc` 收起界面。

### 桌面与游戏

Windows 左键单击系统托盘图标，Mac 点击菜单栏图标，进入「桌面与游戏」。以下三项默认关闭，勾选后立即生效，重启后仍会保留。

- **迷你播放器**支持横条与封面布局。拖动可移动，双击打开主界面，右键进入设置。可调整不透明度、置顶和锁定位置。开启鼠标穿透后，可从托盘或菜单栏进入设置恢复点击。
- **跨作品收藏轮盘**与主界面共用星标，可搜索并排列各代电台和自建台，每页显示 8、12 或 16 台。Windows 按 `Alt + Shift + R`，Mac 按 `Option + Shift + R` 呼出，滚轮或方向键选择，回车收听，`Page Up / Page Down` 翻页，`Esc` 退出。关闭轮盘会保留收藏。
- **游戏免打扰模式**让切台、切换作品和切换样式的快捷键在后台生效，暂停顶部悬停呼出。前台窗口全屏时，同屏小窗自动隐藏，退出全屏后恢复。仍可手动呼出电台或收藏轮盘。

Mac 和 Windows 都能在自建电台设置里拖入音乐文件夹和台标、调整电台顺序、直接试听。Mac 从「快捷键」中修改收藏轮盘的按键组合。

## 音源与离线收听

- **在线收听**　可使用内置试用源，或在设置中填写自建音频目录或 `manifest.json` 地址。使用 Cloudflare R2、NAS 或静态服务器时，请参阅[自定义音源指南](CUSTOM_SOURCE_GUIDE.md)。
- **离线缓存**　可以手动缓存常听的电台。新版加强了 iOS、Android 和 macOS 的下载完整性检查，遇到损坏的缓存会清理并尝试回退。手机端还修复了自动缓存误清理手动下载内容的问题。
- **本地音频包**　已有按电台整理的录音，可以直接导入音频包。需要整理或上传自有音源时，可使用[音频包处理脚本](../scripts/prepare_radio_pack.py)和 [R2 上传脚本](../scripts/upload_to_r2.py)。

## 本地编译

[v1.0.18 手机与 Mac 轻量版构建记录](LIGHTWEIGHT_BUILDS.md) · [历史校验值](LIGHTWEIGHT_SHA256SUMS.txt)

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

需要离线识车和模型导入的增强版时，在 `android` 目录执行 `./gradlew testReleaseUnitTest assembleRelease -PwithVehicleModel=true`。模型文件单独下载。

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
