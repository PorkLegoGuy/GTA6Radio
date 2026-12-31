# Vice Radio

**12 部作品 · 159 个电台 · 7 档播客**　 [English](README.en.md) · [更新日志](RELEASE_NOTES.md) · [使用手册](docs/USER_GUIDE.md) · [反馈问题](https://github.com/PorkLegoGuy/GTA6Radio/issues)

从初代 GTA 到 GTA VI，用横排台标或经典轮盘选台。切走时电台继续播，切回来就能听到此刻的节目。也可以把自己的音乐文件夹做成一座电台。

## 下载 v1.0.19

| 平台 | 下载安装包 | 安装提示 |
| --- | --- | --- |
| Android 8+ 手机、平板 | [轻量版 APK · 24.5 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-Android-Lite-test.apk) | 日常使用选这个。拍摄后直接描出车身轮廓 |
| Android 8+ 手机、平板 | [增强版 APK · 37.2 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-Android-Enhanced-test.apk) | 可导入 384 / 640 分割模型，支持实时对焦和精细轮廓 |
| Android 8+ 车机 | [独立车机版 APK · 23.7 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadioCar-v1.0.19-optimized.apk) | 适配横屏和超宽屏，可直接覆盖 v1.0.18 车机精简版 |
| iPhone、iPad · 系统 17+ | [未签名 IPA · 24.5 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-iOS-unsigned.ipa) | 需自行签名。系统提取车身轮廓，可选离线识车 |
| Mac · macOS 14+，Apple 芯片 | [DMG · 9.6 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-macOS-arm64-adhoc.dmg) | 拖入「应用程序」。ad hoc 签名，未公证 |
| Windows 10 / 11 · x64、ARM64 | [安装程序 · 12.0 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-Setup.exe) | 运行 EXE 覆盖更新 |

两款手机 APK 均为 ARM 32 / 64 位通用包，使用调试签名，任选其一。四个可选模型均单独下载。[所有附件与历史版本](https://github.com/PorkLegoGuy/GTA6Radio/releases) · [车机版校验值](docs/USER_GUIDE.md#安卓车机版) · [其他附件校验值](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/SHA256SUMS)

## 安卓车机版

v1.0.19 放大了桌面图标，并按车机窗口大小调整首页的标志、文字和按钮。右上角的设置按钮向下移，为通知栏留出空间。超宽屏底部也为车机控制栏预留了位置。

车机版可与手机版共存，不含相机功能。早期 39.8 MiB 测试版签名不同，卸载前请先查看[安装与升级说明](docs/USER_GUIDE.md#安卓车机版)。

<details>
<summary>查看车机界面 · 作品首页、横排选台与播放条</summary>

![车机横排选台界面，顶部可切换直播电台与播客点播](docs/screenshots/car-radio.jpg)

<p align="center">
  <img src="docs/screenshots/car-home.jpg" alt="车机版 GTA VI 首页" width="49%" />
  <img src="docs/screenshots/car-now-playing.jpg" alt="浏览初代 GTA 时，底部播放条仍显示正在播放的 Cocoteo FM" width="49%" />
</p>

</details>

## 望尻相机重大更新

车身轮廓逐段亮起。等网络返回结果时，完整遮罩和扫描声会保留到识别结束。右下角的车辆卡新增登记费用，左右滑动可查看估价。金额和安防状态仅供游戏模拟。

- **iOS 离线识车**　下载 [EfficientNet-B4](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-VehicleClassifier-v1.vrcar) 或 [SigLIP](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-SigLIP-v1.vrcar)，在「望尻相机 → 设置 → 离线识车」导入 `.vrcar`。可同时使用两款，照片留在设备上。
- **Android 车身分割**　在增强版「望尻相机 → 设置 → 车身分割」导入 [384 实时对焦](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/yolo11n_seg_384.onnx) 或 [640 照片轮廓](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/yolo11n_seg_640.onnx)。支持一次导入两款。识别品牌和车型仍需联网。

公共版使用云端识车需自行设置服务，扫描时会发送压缩照片。[如何导入模型和配置云端](docs/WAINK_SCANNER_GUIDE.md) · [模型来源与许可](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/MODEL-NOTICES.txt)

<details>
<summary>查看手机界面 · 离线识车与联网结果卡</summary>

![左为离线模型设置，中为离线识别结果，右为联网车辆卡示例](docs/screenshots/ios-scanner-19.jpg)

</details>

## Mac 与 Windows

在「桌面与游戏」中分别开启迷你播放器、跨作品收藏轮盘和游戏免打扰。Mac 按 `Option + Shift + R`，Windows 按 `Alt + Shift + R` 打开收藏轮盘。用方向键或滚轮选择，回车收听。

![Mac 跨作品收藏轮盘和迷你播放器的封面、横条两种布局](docs/screenshots/mac-desktop-19.jpg)

[桌面快捷键](docs/USER_GUIDE.md#桌面快捷键) · [自建电台](docs/USER_GUIDE.md#自建电台) · [自定义音源](docs/CUSTOM_SOURCE_GUIDE.md) · [手机截图](docs/USER_GUIDE.md#手机与平板) · [本地编译](docs/USER_GUIDE.md#本地编译)

## 致谢与声明

由 [PorkLegoGuy](https://github.com/PorkLegoGuy) 开发。感谢 ShrikarT 的 [gta-radio-player](https://github.com/ShrikarT/gta-radio-player) 与 [gtamusic.fun](https://gtamusic.fun) 提供灵感、元数据、部分台标和备用测试音源。早期开发使用 Google Antigravity 与 Gemini 辅助。[完整致谢](CREDITS.md) · [社区交流](https://linux.do/)

Vice Radio 是非官方、非商业的粉丝项目，与 Rockstar Games、Take-Two Interactive 无隶属或背书关系。项目代码使用 [MIT 许可证](LICENSE)。商标、图片和第三方模型归各自权利人所有，另受各自许可约束。仓库不含受版权保护的游戏音频，请仅使用有权使用的音源。
