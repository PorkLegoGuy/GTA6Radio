## Vice Radio v1.0.16 (Build 21)

### 新增与同步（Windows + macOS + iOS + Android 四端同仓发版）
- **新增轻量化原生 macOS 桌面客户端（`ViceRadio-macOS.dmg`，约 6.9 MB）**：
  - **原生液态玻璃全屏 HUD & 双模式切换**：基于 AppKit + SwiftUI 原生开发（复用共用 Swift 音频引擎，常驻内存仅约 60 MB），采用 macOS 原生全屏 `NSGlassEffectView` 液态玻璃模糊（macOS 14–15 自动回退 `.fullScreenUI` 毛玻璃），无多余嵌套边框；完整支持 **GTA VI 顶部横向电台条**（收藏 / 电台 / 随选收听）与 **GTA V 原版 30 槽位悬浮轮盘**（23 直播电台 + 7 档播客）。
  - **零权限全局热键 & 菜单栏常驻**：通过 Carbon 注册全局快捷键（无需辅助功能权限，默认 `Option+R` 长按呼出 / 松开隐藏，支持自定义键位与 `Option+←/→`、`Option+Space`、`Option+Shift+G`），支持横排模式屏幕顶部悬停呼出、系统控制中心 `Now Playing` 与 Mac 媒体键控制。
  - **本地音频包直扫 & 首次免责声明**：支持导入 `.m4a` / `.mp3` / `.flac` / `.wav` / `.aac`（含 `ffmpeg` 时支持 `.ogg` 自动转码）、按 `DJ & Idents` 自动分类、独立设置窗口与首次打开非官方粉丝项目免责声明弹窗。
- **新增轻量化 Windows 桌面客户端（`ViceRadio-Setup.exe`，约 7.1 MB，原生双架构 x64 + ARM64 通用单包）**：
  - **全屏实时虚化 HUD & 双模式切换**：1:1 还原 **GTA VI 顶部横向电台条**（含左侧收藏/电台/随选收听竖轨、固定纯白选中框、`[←] ━━━▮━━ [→]` 滑轨与纯白三行排版）及 **GTA V 原版 30 槽位悬浮圆形轮盘**（23 直播电台 + 7 档播客，冰蓝双层选中光环，点击相同频道原地开关）。
  - **游戏原生交互体验**：支持长按全局快捷键呼出、松手自动切台并隐藏（默认 `Alt+R`，支持自定义快捷键与左右切台键），横排模式支持鼠标靠近屏幕顶部呼出，鼠标停留在旋钮/电台条区域时不触发自动隐藏。
  - **本地 `.ogg` 音频包直读 & 独立系统托盘设置**：无需转码、无需复制，直接挂载本地电台目录（支持 `.ogg` / `.m4a` / `.mp3` / `.flac` / `.wav` 与 `DJ & Idents` 自动分类）；点击常驻系统托盘图标打开独立设置窗口，全局适配 Per-Monitor HiDPI 与 Windows 深/浅色模式，自动识别已安装路径一键覆盖升级。
  - **极低占用优化 & 首次免责声明**：自适应事件驱动轮询（空闲 0 Hz / 隐藏零 DOM 渲染 / 静音挂起 `AudioContext` / 设置窗关闭即销毁释放内存），首次打开弹出非官方粉丝项目免责声明。
- **三端同步收录 23 个官方直播电台 + 7 档 On Demand 官方播客**：完整包含 `Drunk Kings`、`Final Act`、`Fuck, Marry, Murder`、`The Safe Trap`、`Vice City True Stories`、`The Sniper of La Perle`、`Thrillbilly Mud Club Radio`，支持 R2 镜像主链 + `gtamusic.fun` 备用链自动故障转移、双轨 DJ 叠播混音、2.4kHz 模拟 FM 电流声、AGC 自动音量均衡与定时关闭。
- **自动化发版**：推送 `v*` 标签自动构建并更新 Windows 通用安装包，iOS `.ipa` 与 Android 签名 `.apk` 保持由 macOS 端独立签名上传。

### 构建产物
- `ViceRadio-Setup.exe`：Windows 10/11 原生双架构通用一键安装包（`x64 + ARM64`，`1.0.16`，自动识别旧版路径覆盖更新）
- `ViceRadio-macOS.dmg`：macOS 14.0+ 原生液态玻璃桌面版安装包（`1.0.16` Build `21`，内含 `Vice Radio.app`）
- `ViceRadio-v1.0.16.apk`：Android `1.0.16` (`versionCode 21`，R8 Release 签名包)
- `ViceRadio.ipa`：iOS `1.0.16` (Build `21`)
