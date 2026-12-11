## Vice Radio v1.0.16 (Build 21)

### 新增与同步（Windows + iOS + Android 三端同仓发版）
- **新增轻量化 Windows 桌面客户端（`ViceRadio-Setup.exe`，约 7.1 MB，原生双架构 x64 + ARM64 通用单包）**：
  - **全屏实时虚化 HUD & 双模式切换**：1:1 还原 **GTA VI 顶部横向电台条**（含左侧收藏/电台/随选收听竖轨、固定纯白选中框、`[←] ━━━▮━━ [→]` 滑轨与纯白三行排版）及 **GTA V 原版 30 槽位悬浮圆形轮盘**（23 直播电台 + 7 档播客，冰蓝双层选中光环，点击相同频道原地开关）。
  - **游戏原生交互体验**：支持长按全局快捷键呼出、松手自动切台并隐藏（默认 `Alt+R`，支持自定义快捷键与左右切台键），横排模式支持鼠标靠近屏幕顶部呼出，鼠标停留在旋钮/电台条区域时不触发自动隐藏。
  - **本地 `.ogg` 音频包直读 & 独立系统托盘设置**：无需转码、无需复制，直接挂载本地电台目录（支持 `.ogg` / `.m4a` / `.mp3` / `.flac` / `.wav` 与 `DJ & Idents` 自动分类）；点击常驻系统托盘图标打开独立设置窗口，全局适配 Per-Monitor HiDPI 与 Windows 深/浅色模式，自动识别已安装路径一键覆盖升级。
  - **极低占用优化 & 首次免责声明**：自适应事件驱动轮询（空闲 0 Hz / 隐藏零 DOM 渲染 / 静音挂起 `AudioContext` / 设置窗关闭即销毁释放内存），首次打开弹出非官方粉丝项目免责声明。
- **三端同步收录 23 个官方直播电台 + 7 档 On Demand 官方播客**：完整包含 `Drunk Kings`、`Final Act`、`Fuck, Marry, Murder`、`The Safe Trap`、`Vice City True Stories`、`The Sniper of La Perle`、`Thrillbilly Mud Club Radio`，支持 R2 镜像主链 + `gtamusic.fun` 备用链自动故障转移、双轨 DJ 叠播混音、2.4kHz 模拟 FM 电流声、AGC 自动音量均衡与定时关闭。
- **自动化发版**：推送 `v*` 标签自动构建并更新 Windows 通用安装包，iOS `.ipa` 与 Android 签名 `.apk` 保持由 macOS 端独立签名上传。

### 构建产物
- `ViceRadio-Setup.exe`：Windows 10/11 原生双架构通用一键安装包（`x64 + ARM64`，`1.0.16`，自动识别旧版路径覆盖更新）
- `ViceRadio-v1.0.16.apk`：Android `1.0.16` (`versionCode 21`，R8 Release 签名包)
- `ViceRadio.ipa`：iOS `1.0.16` (Build `21`)
