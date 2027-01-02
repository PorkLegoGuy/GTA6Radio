## Vice Radio v1.0.19

### 手机端构建 27

iOS 和 Android 版本名均为 1.0.19，构建号均为 27。本次仅更新手机端。

- iOS 与 Android 的相机设置新增模型下载按钮，直接从仓库下载，校验后自动安装，保留文件导入。
- 下载显示进度，支持取消、失败后重试和关闭设置页后继续。文件大小或 SHA-256 校验失败时保留已有模型。下载期间请保持应用运行，进程终止后需从头下载。iOS 首次编译请保持前台。
- Android 提供两款识车模型和两款分割模型。iOS 提供两款识车模型，轮廓继续使用系统 Vision。模型仍独立下载，未加入安装包。

### 望尻相机与桌面更新

**望尻相机重大更新**。手机端会沿车身描出完整轮廓，等结果时保留遮罩和扫描声。iOS 和 Android 均可在本机识车，Android 也可导入车身分割模型。Mac 和 Windows 都加入了迷你播放器、跨作品收藏轮盘和游戏免打扰。安卓车机版调整了超宽屏上的界面大小和按钮位置。

| 平台 | 下载安装包 | 安装提示 |
| --- | --- | --- |
| iPhone、iPad · 系统 17+ | [未签名 IPA · 24.5 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-iOS-unsigned.ipa) | 需自行签名。系统提取车身轮廓，可选离线识车 |
| Android 8+ 手机、平板 | [APK · 37.2 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-Android-test.apk) | 联网与离线识车、多模型导入、实时对焦和照片分割 |
| Android 8+ 车机 | [独立车机版 APK · 23.7 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadioCar-v1.0.19-optimized.apk) | 适配横屏和超宽屏，可直接覆盖 v1.0.18 车机精简版 |
| Mac · macOS 14+，Apple 芯片 | [DMG · 9.6 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-macOS-arm64-adhoc.dmg) | 拖入「应用程序」。ad hoc 签名，未公证 |
| Windows 10 / 11 · x64、ARM64 | [安装程序 · 12.0 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-Setup.exe) | 运行 EXE 覆盖更新 |

iOS 与 Android 手机版均已更新为构建 27。Android 支持 ARM 32 / 64 位，沿用原包名和调试签名，可覆盖之前的手机版并保留已导入模型。iOS 需自行签名。Mac 仍为构建 24，Windows 和车机版保持不变。

## Android 手机版

- **统一安装包** 所有手机版均包含 Worker、视觉 API、离线识车和模型导入。模型继续单独下载，安装包约 37.2 MB。
- **联网扫描闪退** 修复原厂车标解码时采样值为零引发的异常。车标下载或解码失败时显示本地图形，车辆资料、游戏估价和登记费用照常显示。

## 安卓车机版

- **图标与界面**　放大桌面图标，按可用窗口大小校正显示比例，改善部分车机上首页标志、文字和按钮过小的问题。
- **通知栏与底部控制栏**　下移首页右上角的设置按钮，将点击区域扩大到 48 dp。超宽屏底部也留出空间，减少车机控制栏对播放操作的遮挡。
- **安装与升级**　支持 ARM 32 / 64 位，可与手机版共存，不含相机功能。沿用 v1.0.18 车机精简版的调试签名。早期 39.8 MiB 测试版签名不同，无法直接覆盖，卸载会清空本地数据。[安装说明与截图](https://github.com/PorkLegoGuy/GTA6Radio/blob/main/docs/USER_GUIDE.md#安卓车机版)

车机 APK 单独校验，SHA-256 为 `203b510ce533a57b6679b760c2304571766a21ca257459ced3345590b959aed4`。

## 望尻相机 · iOS 与 Android

- **扫描反馈**　保留六瓣动画，沿车身逐步描边和填充。网络慢时保持完整轮廓，扫描声循环到成功、取消或出错。公共版采用程序合成提示音。
- **车辆信息**　右下角显示车辆卡。联网结果可查看权限、保全、追踪器、出售价值与新增的登记费用。左右滑动或点 R3 查看估价。金额与安防状态仅供游戏模拟。
- **车标**　选择原厂车标后，联网识车按需加载对应品牌图标。无匹配或下载失败时显示本地图形。恶搞车标继续在设备上绘制。
- **轻量安装**　iOS 直接用系统 Vision 提取车身。Android 未导入分割模型时，拍照后按图像边缘估算轮廓。六份模型附件均单独下载，听电台无需下载。

### 可选模型

| 适用客户端 | 下载 | 用途 |
| --- | --- | --- |
| iOS / iPadOS | [SigLIP · 96.9 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-SigLIP-v1.vrcar) | 离线匹配 2,542 个车型与年份候选，含部分中国品牌 |
| iOS / iPadOS | [EfficientNet-B4 · 67.6 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-VehicleClassifier-v1.vrcar) | 离线识车，覆盖 8,949 个品牌、车型与年份组合 |
| Android 手机版 | [SigLIP · 96.5 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-Android-SigLIP-v1.onnx) | 单独安装即可离线识车，包含车辆与背景判断 |
| Android 手机版 | [EfficientNet-B4 · 34.8 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-Android-VehicleClassifier-v1.onnx) | 搭配 SigLIP 或任一 YOLO 模型进行离线车型匹配 |
| Android 手机版 | [YOLO11n-seg 384 · 3.3 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/yolo11n_seg_384.onnx) | 实时车辆检测、对焦与照片轮廓 |
| Android 手机版 | [YOLO11n-seg 640 · 3.4 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/yolo11n_seg_640.onnx) | 拍照和相册图片的精细轮廓 |

**iOS** 在「望尻相机 → 设置 → 离线识车」点击模型旁的「下载」，校验编译后即可使用，也保留 `.vrcar` 文件导入。车身轮廓由系统提取，无需额外分割模型。

**Android** 在「望尻相机 → 设置」点击模型旁的「下载」，安装后选择「离线识车」。也可导入 Android `.onnx`。先试 SigLIP 即可。两款车型模型同时安装时会合并排序，B4 单独使用时还需要 YOLO 384 或 640。两款 YOLO 只用于检测与分割，无法单独识别车型。四份 Android 文件支持多选导入、校验和分别移除。

离线照片留在本机，结果显示品牌、车型、参考年份和备选车型，不请求车标、估价，也不自动切到云端。Android 另修复横拍照片被竖屏裁掉车头车尾的问题，扫描遮罩与照片使用同一比例。

云端识车需自己配置服务，压缩照片会发送到所选服务商。[导入与配置图解](https://github.com/PorkLegoGuy/GTA6Radio/blob/main/docs/WAINK_SCANNER_GUIDE.md) · [模型来源与许可](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/MODEL-NOTICES.txt)

## macOS

从菜单栏打开「桌面与游戏」。以下三项默认关闭，可分别开启，重启后保留设置。

- **迷你播放器**可选横条和封面布局，支持上一项、暂停或播放、下一项。拖动后记住位置，双击打开主界面，右键打开设置。支持置顶、位置锁定、不透明度和鼠标穿透，穿透后可从菜单栏恢复点击。
- **跨作品收藏轮盘**与原有星标共用。可搜索和排序内置台、自建台，每页 8、12 或 16 台。按 `Option + Shift + R` 呼出，方向键或滚轮选择，翻页键切页，回车收听，`Esc` 退出。可在设置修改快捷键。
- **游戏免打扰**让切台、切换作品和样式的快捷键在后台生效，暂停顶部悬停呼出。前台应用全屏时隐藏同一显示器的小窗，退出后恢复。仍可手动打开主界面和收藏轮盘。
- **自建电台与播放**支持拖入音乐文件夹和台标、调整顺序、直接试听。拖动播客和自建台进度时暂停自动更新，防止旧的目录扫描和音源请求覆盖新结果。

## Windows

### 桌面与游戏

左键单击系统托盘里的 Vice Radio 图标，打开「桌面与游戏」。三个功能默认关闭，可分别开启，重启后保留选择。

- **迷你播放器**提供横条和封面两种布局。拖动小窗调整位置，双击打开主界面，右键打开设置。可以置顶、锁定位置、调整不透明度或开启鼠标穿透。开启穿透后，可从系统托盘进入设置恢复点击。
- **跨作品收藏轮盘**沿用已有星标，支持 12 部作品的 159 个内置电台和自建台。可搜索、排序，每页显示 8、12 或 16 台。按 `Alt + Shift + R` 打开，用滚轮或方向键选择，按回车收听，按 `Esc` 退出。快捷键可以修改，关闭轮盘会保留收藏。
- **游戏免打扰模式**让切台、切换作品和切换样式的快捷键在后台生效，并暂停鼠标顶部悬停呼出。前台窗口全屏时，同一显示器的小窗会自动隐藏。仍可手动打开主界面和收藏轮盘。

### 播放与设置

- 自建电台支持拖入文件夹或台标、调整顺序和直接试听。拖动播客或自建台的进度条时，进度不再被定时刷新打断。
- 修复播客与自建台暂停续播时进度跳回、重扫后节目表未及时更新、不同目录下同名缓存文件混用，以及旧音源响应覆盖新目录的问题。
- 主界面、托盘和设置页只保存本次修改的字段，减少同时操作时覆盖其他设置的情况。

## 校验与源码

[下载安装包与模型的 SHA-256 校验表](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/SHA256SUMS) · [本次客户端完整源码](https://github.com/PorkLegoGuy/GTA6Radio/tree/692bd07be3da48210f0337f50194b07a0c19a6c4) · [完整源码 ZIP](https://github.com/PorkLegoGuy/GTA6Radio/archive/692bd07be3da48210f0337f50194b07a0c19a6c4.zip)

本次沿用 v1.0.19 标签，更新 iOS 和 Android 手机版附件、校验表及说明。Windows、Mac、车机版和六份模型均保留原文件。GitHub 自动生成的 Source code 仍对应标签最初的提交，编译本次客户端请使用上方完整源码。

开发者为 [PorkLegoGuy](https://github.com/PorkLegoGuy)。感谢 [ShrikarT](https://github.com/ShrikarT/gta-radio-player) 的开源项目。本项目为非官方、非商业的粉丝作品，与 Rockstar Games 或 Take-Two Interactive 无隶属或背书关系。安装包不含受版权保护的游戏音频，相关商标与素材归各自权利人所有。
