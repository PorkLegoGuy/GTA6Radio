# Vice Radio 轻量版测试包

源码包含基于 9e803b1 的轻量化与播放修复，并合入 b807e6b 的文档和车机截图更新。版本号沿用 1.0.18，五个本地测试构建作为现有 GitHub Release 的补充附件。

## 选择安装包

- iOS 的 IPA 未签名，实际安装前需要签名。
- macOS 的 DMG 适用于 Apple 芯片，使用本地 ad hoc 签名，未公证。
- Android 的 universal 同时包含 arm64-v8a 和 armeabi-v7a。确定手机支持的架构后，可以选择对应的单架构 APK 节省下载空间。三个包都是 Release 构建，使用调试签名，签名证书与本地已有的 build/ViceRadio-v1.0.18.apk 一致。若手机上安装的版本签名不同，请先保留原应用和数据。
- 手机测试包没有注入私有扫描服务地址，暂未实测云端识别、真机后台播放和蓝牙控制。

## 体积和资源核对

按相同平台的 Release 构建比较，1 MB 按 1,000,000 字节计算。单架构 APK 的基线为原来的通用包。

| 包 | 原包 MB | 轻量包 MB | 减少 |
| --- | ---: | ---: | ---: |
| iOS | 30.70 | 24.43 | 20.4% |
| macOS | 20.07 | 9.72 | 51.6% |
| Android 通用 | 45.06 | 39.32 | 12.7% |
| Android arm64-v8a | 45.06 | 33.18 | 26.3% |
| Android armeabi-v7a | 45.06 | 32.71 | 27.4% |

56 张横竖屏背景均保留尺寸，采用 WebP 质量 80，可能有轻微像素差异。32 张台标、播客封面和品牌图逐张对比 RGBA 像素及 ICC 色彩配置，全部一致。macOS 排除了桌面界面未引用的游戏背景。Android 的识别模型和对应架构的原生库与原包逐字节相同。

iOS 模拟器 38 项单元测试及 1 项界面测试、macOS 9 项、Android JVM 16 项测试通过。已核对 IPA 归档内容、DMG 校验和、Mac 应用签名、APK 签名和对齐情况。

## iOS 模拟器复测

本机 iPhone 17 模拟器运行 iOS 27.2。使用同一份源码构建了独立标识的 Release 模拟器应用，测试样本和测试程序都未打进 IPA。更新后的未签名 IPA 为 24,429,107 字节。模拟器和 IPA 中的 284 个 WebP 文件内容逐一相同，其中包括 56 张横竖屏背景和 32 张台标、封面及品牌图。

- 横条与轮盘从 Flash FM 切到 Cocoteo FM，再切到 V-Rock。横屏切换、收藏筛选、开关电台均通过。
- 修复了查看直播列表后首页误报播放内容的问题。没有封面的本地播客使用耳机图标。切换页面不会更改正在播放的节目，点选电台才切换音源。
- 5 分钟本地静音样本暂停时的两次读数相隔约 6 秒，均为 12.464 秒。续播后读到 16.529 秒，短暂切到后台再返回为 24.529 秒。暂停状态下快进 15 秒从 25.529 到 40.529 秒，回退后恢复 25.529 秒。截图在读取进度之后截取，显示的整数秒可能相差 1 秒。
- 在 iOS 27 上异步激活音频会话，进入后台时停止重复配置。最后一次单测和界面测试均无运行时警告。截图见下方链接；原始测试摘要保留在本地构建目录。
- 本轮未验证在线音源、真机蓝牙和锁屏、相机识别或旧版 iOS。

## 重新构建

在这台 Mac 上，Release 构建会自动调用 cwebp。换机器时可用 brew install webp 安装编码器。未找到编码器时沿用原图。Windows 与车机继续使用原始共享资源。

Android 默认生成通用包。在 android 目录执行下列命令可以同时生成三个 APK。本次使用本机 Gradle 和 JDK 17，未使用正式密钥。

~~~sh
gradle :app:assembleRelease -PsplitByAbi=true
~~~

## 下载与实测截图

| 平台 | 下载 | 大小（MB） | 安装说明 |
| :--- | :--- | ---: | :--- |
| iOS | [ViceRadio-iOS-unsigned.ipa](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.18/ViceRadio-iOS-unsigned.ipa) | 24.43 | 未签名，需自行签名 |
| macOS · Apple 芯片 | [ViceRadio-macOS-arm64-adhoc.dmg](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.18/ViceRadio-macOS-arm64-adhoc.dmg) | 9.72 | ad hoc 签名，未公证 |
| Android · 通用 | [ViceRadio-Android-universal-test.apk](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.18/ViceRadio-Android-universal-test.apk) | 39.32 | Release 构建，调试签名 |
| Android · arm64-v8a | [ViceRadio-Android-arm64-v8a-test.apk](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.18/ViceRadio-Android-arm64-v8a-test.apk) | 33.18 | Release 构建，调试签名 |
| Android · armeabi-v7a | [ViceRadio-Android-armeabi-v7a-test.apk](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.18/ViceRadio-Android-armeabi-v7a-test.apk) | 32.71 | Release 构建，调试签名 |

[SHA-256 校验值](LIGHTWEIGHT_SHA256SUMS.txt)

![电台与播客](screenshots/ios-radio-tested.jpg)

[横屏](screenshots/ios-landscape-tested.jpg) · [暂停续播与进度](screenshots/ios-playback-tested.jpg) · [页面预览](screenshots/ios-preview-tested.jpg) · [收藏](screenshots/ios-favorites-tested.jpg)
