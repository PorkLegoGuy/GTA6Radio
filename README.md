# Vice Radio

在手机和电脑上听原生 GTA 电台。、经典轮盘或新版横排布局，电脑版1:1还原，也可以自建电台。

[English](README.en.md) · [下载](#下载安装) · [望尻相机](#望尻相机) · [使用手册](docs/USER_GUIDE.md) · [更新记录](RELEASE_NOTES.md) · [反馈问题](https://github.com/PorkLegoGuy/GTA6Radio/issues)

![iOS 首页、横排选台、经典轮盘与首页播放条](docs/screenshots/ios-radio-tested.jpg)

## 下载安装

当前版本 **v1.0.19**，iOS 与 Android 手机版已更新为构建 27。相机设置里可以直接下载模型，校验后自动安装，用到时再下载。Mac 与 Windows 保留迷你播放器、跨作品收藏轮盘和游戏免打扰。

| 平台 | 下载 | 安装说明 |
| --- | --- | --- |
| **iPhone / iPad** · iOS 17+ | [IPA · 24.5 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-iOS-unsigned.ipa) | 未签名，需自行签名安装 |
| Android 手机 / 平板 · Android 8+ | [APK · 37.2 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-Android-test.apk) | 联网识车、离线模型下载与导入、实时对焦与照片分割 |
| Mac · macOS 14+，Apple 芯片 | [DMG · 9.6 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-macOS-arm64-adhoc.dmg) | 拖入「应用程序」，ad hoc 签名、未公证 |
| Windows 10 / 11 · x64、ARM64 | [安装程序 · 12.0 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-Setup.exe) | 运行 EXE 安装或覆盖更新 |
| Android 车机 · Android 8+ | [独立车机版 · 23.7 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadioCar-v1.0.19-optimized.apk) | 横屏与超宽屏适配，可与手机版共存 |

iOS 和 Android 手机版均为构建 27。Android 沿用原包名和测试签名，可直接覆盖之前的手机版，保留设置、历史与已导入模型。iOS 安装包未签名，需自行签名。模型不打进安装包，两端都能在相机设置里下载，也保留文件导入。

[全部附件与历史版本](https://github.com/PorkLegoGuy/GTA6Radio/releases) · [SHA-256 校验表](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/SHA256SUMS) · [各平台安装说明](docs/USER_GUIDE.md)

## 选台与收听

收录 **12 部作品、159 个电台**，从初代 GTA 到 GTA VI。左右滑动切换作品，在横排电台条和经典轮盘之间选择习惯的操作方式。点当前台标开关广播，收藏后可以只看常听的台。

电台按时间轴播放，切走后节目继续走。回来时听到的是当前节目。GTA VI 另有 7 档播客，可以从头播放、暂停续播和拖动进度。

- 切台调频声、DJ 串场混音、自动音量均衡均可在设置中调整。
- 定时关闭可选 15、30、45、60、90 分钟，也可自定义 1 至 480 分钟，到时渐弱停止。
- 支持手动缓存电台、导入音频包和自定义音源。[音源设置](docs/CUSTOM_SOURCE_GUIDE.md)

## iPhone 与 iPad

首页底部保留当前播放条，浏览其他作品时也能暂停、切台或回到播放页。支持锁屏封面、灵动岛和耳机控制。横屏会重新安排轮盘与节目信息。

<p align="center">
  <img src="docs/screenshots/ios-carousel.jpg" alt="iOS 横排选台" width="30%" />
  <img src="docs/screenshots/ios-wheel.jpg" alt="iOS 经典轮盘" width="30%" />
</p>

![iOS 横屏轮盘与曲目信息](docs/screenshots/ios-landscape-tested.jpg)

播客、自建电台都可以暂停、续播和快进快退。下图展示了播放页操作。

![iOS 播客与自建电台播放操作](docs/screenshots/ios-playback-tested.jpg)

<details>
<summary>查看页面预览与收藏筛选</summary>

<p align="center">
  <img src="docs/screenshots/ios-preview-tested.jpg" alt="iOS 页面预览和当前播放状态" width="35%" />
  <img src="docs/screenshots/ios-favorites-tested.jpg" alt="iOS 收藏筛选与电台开关" width="35%" />
</p>

这些播放截图来自 v1.0.18 的模拟器测试，使用本地静音样本。相机截图见下一节。

</details>

## 望尻相机

从作品首页右上角进入。对准车辆后长按扫描，也能从相册选图。保留六瓣动画，车身轮廓会逐段描出。网络慢时，完整遮罩和扫描声会一直保留到返回结果、取消或出错。

车辆卡放在右下角。联网模式可以切换原厂与恶搞车标，左右滑动或点 R3 查看车辆资料和估价。出售价值、登记费用与安防状态用于游戏模拟。

![iOS 离线模型设置、离线识车与联网车辆卡](docs/screenshots/ios-scanner-19.jpg)

### iOS 离线识车

在「望尻相机 → 设置 → 离线识车」点击模型旁的「下载」，完成校验和编译后即可使用。也可手动下载 [SigLIP · 96.9 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-SigLIP-v1.vrcar) 或 [EfficientNet-B4 · 67.6 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-VehicleClassifier-v1.vrcar)，再从文件导入 `.vrcar`。可单独安装，也可同时使用两款。iOS 用系统 Vision 提取轮廓，无需下载分割模型。

### Android 离线识车

安装上面的 Android 手机版，在「望尻相机 → 设置」点击模型旁的「下载」，安装后切到「离线识车」。已有 `.onnx` 文件也可以直接导入。

| 模型 | 下载 | 怎么选 |
| --- | --- | --- |
| SigLIP | [96.5 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-Android-SigLIP-v1.onnx) | 单独安装就能识车，先试这款 |
| EfficientNet-B4 | [34.8 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-Android-VehicleClassifier-v1.onnx) | 搭配 SigLIP 或任一 YOLO 模型，用于车型匹配 |
| YOLO 384 | [3.3 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/yolo11n_seg_384.onnx) | 实时检测车辆、对焦和拍照轮廓 |
| YOLO 640 | [3.4 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/yolo11n_seg_640.onnx) | 拍照与相册图片的车身轮廓 |

下载时显示进度，可以取消或失败后重试。关闭设置页会继续，下载期间请保持应用运行。应用被系统终止后需从头下载，不支持断点续传。iOS 首次编译模型请保持前台。

也可以一次导入多份文件，两款车型模型同时安装时会合并排序。YOLO 负责找车和提取轮廓。选择 B4 时，需要同时装 SigLIP 或任一 YOLO，避免把没有车辆的画面也猜成车。

![Android 模型导入与飞行模式下的识车结果](docs/screenshots/android-models-19.jpg)

离线结果显示品牌、车型、参考年份和备选车型，照片只在本机处理，也不会自动切到云端。车型和年份可能猜错，未收录的车辆可能匹配到相似车型。iOS 的 `.vrcar` 与 Android 的 `.onnx` 请按平台下载。

联网识车需自行配置服务，压缩照片会发给你选择的服务商。原厂车标按品牌加载，失败时显示本地图形，恶搞车标在设备上绘制。

[模型导入与云端配置](docs/WAINK_SCANNER_GUIDE.md) · [模型来源与许可](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/MODEL-NOTICES.txt)

<details>
<summary>查看早期相机界面</summary>

<img src="docs/screenshots/waink-scanner.jpg" alt="早期 iOS 望尻相机界面" width="32%" />

</details>

## Android 手机与平板

支持横排和轮盘选台、首页播放条、播客、自建电台、通知栏与蓝牙耳机控制。相机可使用 Worker、视觉 API 或离线识车。未导入分割模型时，拍照后按图像边缘描出轮廓，导入后可使用实时车辆检测和照片分割。

<p align="center">
  <img src="docs/screenshots/android-carousel.jpg" alt="Android 横排选台" width="32%" />
  <img src="docs/screenshots/android-wheel.jpg" alt="Android 经典轮盘" width="32%" />
</p>

## 把自己的音乐做成电台

四个主客户端都支持 **Self Radio**。在「设置 → 自建本地电台」新建电台，选择音乐文件夹或多首音频，填上名称、台标和频率。可以随机轮播，也可以按顺序播放。

播放器会读取歌名、歌手、专辑和内嵌封面，也能使用文件夹里的 `cover.jpg` 或 `folder.png`。支持的格式取决于平台解码能力。[自建电台操作说明](docs/USER_GUIDE.md#自建电台)

## Mac

可从屏幕顶部呼出横排电台条，或长按 `Option + R` 打开轮盘。在菜单栏的「桌面与游戏」中，还能开启迷你播放器、跨作品收藏轮盘和游戏免打扰。

迷你播放器有横条与封面两种布局，能拖动、置顶、调透明度和开启鼠标穿透。收藏轮盘沿用已有星标，按 `Option + Shift + R` 打开，用方向键或滚轮选择，回车收听。游戏免打扰会暂停顶部悬停呼出，全屏时自动收起同屏小窗。

![Mac 跨作品收藏轮盘与两种迷你播放器](docs/screenshots/mac-desktop-19.jpg)

## Windows

从系统托盘管理播放和设置。长按 `Alt + R` 呼出电台，松开选台。横排模式也可以从屏幕顶部滑出。支持多显示器、全局快捷键和自建电台。

<p align="center">
  <img src="docs/screenshots/windows-gta6-bar.jpg" alt="Windows 桌面顶部的横排电台条" width="49%" />
  <img src="docs/screenshots/windows-gta5-wheel.jpg" alt="Windows 桌面的经典轮盘" width="49%" />
</p>

v1.0.19 可从「桌面与游戏」开启迷你播放器、跨作品收藏轮盘和游戏免打扰。按 `Alt + Shift + R` 打开收藏轮盘。[桌面快捷键与设置](docs/USER_GUIDE.md#桌面快捷键)

## 安卓车机版

独立车机版适配横屏和超宽屏，支持后台播放、播客、定时关闭与自建电台。浏览其他作品时，底部播放条仍能控制当前电台。车机版不包含相机功能。

![安卓车机横排选台与直播、播客切换](docs/screenshots/car-radio.jpg)

<p align="center">
  <img src="docs/screenshots/car-home.jpg" alt="车机 GTA VI 首页" width="49%" />
  <img src="docs/screenshots/car-now-playing.jpg" alt="车机浏览其他作品时保留当前播放条" width="49%" />
</p>

v1.0.19 放大了图标，按窗口大小调整界面，为通知栏和底部控制栏留出位置。可直接覆盖 v1.0.18 车机精简版。早期 39.8 MiB 测试版签名不同，安装前请查看[升级说明](docs/USER_GUIDE.md#安卓车机版)。

<details>
<summary>CarPlay 开发演示</summary>

<img src="docs/screenshots/carplay-demo.jpg" alt="CarPlay 实车开发演示" width="70%" />

仓库保留了 [CarPlay 界面代码](GTA6Radio/CarPlay/CarPlaySceneDelegate.swift)，默认 iOS 工程未启用 CarPlay。图中为开发演示。

</details>

## 源码与文档

[使用手册](docs/USER_GUIDE.md) · [自定义音源](docs/CUSTOM_SOURCE_GUIDE.md) · [相机与模型](docs/WAINK_SCANNER_GUIDE.md) · [本地编译](docs/USER_GUIDE.md#本地编译) · [本次客户端源码](https://github.com/PorkLegoGuy/GTA6Radio/tree/692bd07be3da48210f0337f50194b07a0c19a6c4) · [源码 ZIP](https://github.com/PorkLegoGuy/GTA6Radio/archive/692bd07be3da48210f0337f50194b07a0c19a6c4.zip)

v1.0.19 标签保持在 Windows 首发提交。手机端构建 27 对应上方源码提交，也可使用 `main` 分支。Windows、Mac 和车机安装包保持不变。

## 致谢与声明

由 [PorkLegoGuy](https://github.com/PorkLegoGuy) 开发。感谢 ShrikarT 的 [gta-radio-player](https://github.com/ShrikarT/gta-radio-player) 与 [gtamusic.fun](https://gtamusic.fun) 提供灵感、元数据、部分台标和备用测试音源。早期开发使用 Google Antigravity 与 Gemini 辅助。[完整致谢](CREDITS.md) · [社区交流](https://linux.do/)

Vice Radio 是非官方、非商业的粉丝项目，与 Rockstar Games、Take-Two Interactive 无隶属或背书关系。代码使用 [MIT 许可证](LICENSE)。商标、图片和第三方模型归各自权利人所有，另受各自许可约束。仓库不含受版权保护的游戏音频，请仅使用有权使用的音源。

## 支持我，请我喝可乐 🥤

如果 Vice Radio 对你有帮助，欢迎请我喝可乐赞助token，支持后续维护与改进。永久开源免费。

| 支付宝 | 微信支付 | USDT（TRC20） |
| :---: | :---: | :---: |
| <img src="docs/support/alipay.png" alt="支付宝收款二维码" width="180"> | <img src="docs/support/wechat.png" alt="微信支付收款二维码" width="180"> | <img src="docs/support/usdt-trc20.png" alt="USDT TRC20 收款二维码" width="180"> |
