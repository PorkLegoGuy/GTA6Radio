## Vice Radio v1.0.17 (Build 22)

### 新增与优化
- **全 12 代 GTA 电台曲库整合（GTA I – GTA VI）**：收录历代 12 部作品共 159 个官方电台与 7 档 GTA VI 随选播客，默认接入 `gtamusic.fun` 在线音源（隐藏明文地址），并支持自建 `manifest.json` / R2 / NAS 自定义源（详见 [自定义音源指南](docs/CUSTOM_SOURCE_GUIDE.md)）。
- **iOS & Android 全屏首页与圆形 5 代轮盘**：
  - 全屏历代滑页首页，默认停留在 GTA VI，点进即自动播放；顶部左上角换为应用图标徽标，滑动或轻点底部指示条呼出历代快速切换条。
  - iOS 全局原生适配 iOS 26+ Liquid Glass（低系统版本自动回退毛玻璃），并针对 iPhone Duo / 宽屏做轻量化自适应布局；5 代经典轮盘在 iOS 与 Android 均升级为与桌面端一致的圆形台标。
- **macOS 底栏一体化与自定义定时**：
  - 底部 12 代切换条无边框并排平铺于原生 macOS Dock 上方，播放中的版本常驻放大并支持指针平滑跟随放大。
  - iOS、Android 与 macOS 三端均新增 **自定义定时关闭**（预设 15–90 分钟及自定义 1–480 分钟），同步精简三端设置页说明文案。
- **Android WAiNK 望尻相机完整修复**：内置 `YOLO11n-seg-384` ONNX 实机分割模型（支持可选 640 模型增强），修复 CameraX 实时分割与三段扫描填充动画。

### 构建产物
- `ViceRadio-macOS.dmg`：macOS 14.0+ 原生桌面版安装包（`v1.0.17` Build `22`）
- `ViceRadio-v1.0.17.apk`：Android `v1.0.17` (`versionCode 22`，R8 Release)
- `ViceRadio.ipa`：iOS `v1.0.17` (Build `22`)
- `ViceRadio-Setup.exe`：Windows 10/11 通用安装包（CI 自动构建归档）
