# WAiNK 望尻相机使用指南

[下载安装包](https://github.com/PorkLegoGuy/GTA6Radio/releases/tag/v1.0.19) · [校验值](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/SHA256SUMS) · [模型来源与许可](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/MODEL-NOTICES.txt) · [返回首页](../README.md)

从作品首页右上角进入相机，对准车辆后长按扫描，也可以从相册选图。轮廓画完后，遮罩和扫描声会持续到结果返回、取消或报错。

iOS 用系统 Vision 提取轮廓。Android 手机版统一支持 Worker、视觉 API、离线识车和模型导入，未导入分割模型时，拍照后按图像边缘估算轮廓。所有模型均为单独下载，车机版没有相机功能。

## 构建 27 的一键下载

iOS 与 Android 手机版已更新为 v1.0.19 构建 27。在「望尻相机 → 设置」点击模型旁的「下载」，应用会从本仓库的 GitHub Release 获取文件，校验大小和 SHA-256 后自动安装。iOS IPA 未签名，需自行签名。模型不打进安装包，文件导入也继续保留。

- iOS 可下载 SigLIP 和 EfficientNet-B4，车身轮廓继续使用系统 Vision。
- Android 可下载 SigLIP、EfficientNet-B4、YOLO 384 和 YOLO 640。只想先用离线识车，可以先选 SigLIP。
- 下载时显示进度，可以取消或失败后重试。关闭设置页后仍会继续，下载期间请保持应用运行。应用被系统终止后，需重新点击下载，不支持断点续传。iOS 首次安装还需在本机编译模型，请保持应用在前台。
- 安装成功显示已安装或绿色勾选，可以单独移除。模型保存在应用数据目录，不打进 IPA 或 APK，卸载应用会一并移除。
- 保留从文件导入，适合已经下载过模型或网络无法直连 GitHub 的情况。下载模型会使用网络流量，下载后选择「离线识车」才会启用本机识别。

## 在 iPhone 或 iPad 上离线识车

1. 安装上方 iOS 构建 27，在「望尻相机 → 设置 → 离线识车」点击模型旁的「下载」。
2. 等待下载、校验和编译完成，显示「已就绪」。可单独安装一款，也可以两款都装。
3. 保存设置后即可扫描。已有 `.vrcar` 文件可以选择「从文件导入 .vrcar」，也能在设置中单独移除模型。

| 模型 | 下载 | 用途 |
| --- | --- | --- |
| SigLIP | [96.9 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-SigLIP-v1.vrcar) | 匹配 2,542 个车型和年份候选，含部分中国品牌，也用于判断画面中是否有车辆 |
| EfficientNet-B4 | [67.6 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-VehicleClassifier-v1.vrcar) | 8,949 个品牌、车型和年份组合，依赖系统 Vision 先检出车辆 |

可单独安装，也可同时使用两款。需要 iOS 17 或以上。iOS 已移除分割模型下载入口，系统会直接提取车身轮廓。

![iOS 模型设置、离线识车与联网结果卡](screenshots/ios-scanner-19.jpg)

## 在 Android 上离线识车

1. 安装 [Android 手机版](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-Android-test.apk)，在应用设置页确认版本为 `v1.0.19 (27)`。可直接覆盖之前的手机版，保留设置、扫描历史和已导入模型。
2. 在「望尻相机 → 设置」点击 SigLIP 旁的「下载」，等待校验和安装。已有模型文件可继续选择「从文件导入 .onnx」。
3. 看到「已安装」和「已就绪」后选择「离线识车」并保存设置。此时可以断网识车，也可以继续下载或导入其他模型。

| 模型 | 下载 | 用途与搭配 |
| --- | --- | --- |
| SigLIP | [96.5 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-Android-SigLIP-v1.onnx) | 可单独识车，包含车辆与背景判断 |
| EfficientNet-B4 | [34.8 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-Android-VehicleClassifier-v1.onnx) | 车型匹配，需搭配 SigLIP、YOLO 384 或 YOLO 640 中的任一款 |
| YOLO 384 | [3.3 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/yolo11n_seg_384.onnx) | 实时车辆检测与对焦，也能提取照片轮廓 |
| YOLO 640 | [3.4 MB](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/yolo11n_seg_640.onnx) | 优先用于拍照和相册图片的轮廓提取 |

只想先试离线识车，装 SigLIP 即可。想减少下载量，可以选择 B4 加 YOLO 384，合计约 38.1 MB。两款车型模型同时安装时会合并排序。384 和 640 只负责检测、分割，单独安装它们无法识别品牌和车型。

支持一次多选导入，也可以分别移除。应用会校验文件大小、SHA-256 和模型能否在设备上加载，导入失败不会替换原来能用的模型。请下载本次 Release 的 Android `.onnx`，iOS 的 `.vrcar` 无法在 Android 使用。

![Android 模型设置与飞行模式下的识车结果](screenshots/android-models-19.jpg)

### 离线结果和隐私

离线结果包含品牌、车型、参考年份和最多两个备选车型。照片留在本机，不请求云端、车标或估价，也不会在识别失败时自动切到联网模式。车型和年份均为推测，候选库外的车辆可能匹配到相似车型。

较老设备首次加载模型可能需要更长时间。扫描期间保留完整遮罩和声音，可以随时取消。Android 的横拍照片会完整显示，扫描遮罩与照片使用同一比例。

## 联网识车与车标

两端均可选择自定义视觉 API 或自建 Worker。联网扫描会将裁剪压缩后的照片发送给你设置的服务商。未配置服务时，可以先使用离线模式。

选择原厂车标后，应用从 [car-logos-dataset](https://github.com/filippofilip95/car-logos-dataset) 按品牌加载单张图标。请求只包含品牌代号，图片暂存在内存中。品牌未收录或加载失败时显示本地图形。恶搞标志在设备上绘制。

### 自定义视觉 API

服务需要支持 OpenAI 兼容的 Chat Completions 视觉消息格式。在「望尻相机 → 设置」选择「视觉 API」，填写接口地址、API Key 和服务支持的视觉模型名称。地址可填完整的 `/v1/chat/completions`，也可填以 `/v1` 结尾的基础地址。

密钥保存在本机，请求时发送给所填的服务地址。内置提示词已包含车型、年份、估价和车灯状态的输出要求，前置提示词可留空，也能载入模板后自行修改。

模型需返回单行 JSON，例如下面的字段结构。

~~~json
{"v":1,"l":0,"mk":"MERCEDES-BENZ","md":"S-CLASS","ch":"W220","yr":"1998-2005","sc":1,"tr":1,"pr":"¥560,000","ft":"双横幅镀铬水箱护罩","cl":"豪华大型轿车"}
~~~

`v` 为是否检测到车辆，无车时返回 `{"v":0,"reason":"未检测到车辆"}`。`l` 为车灯状态，亮灯时模拟为已解锁，灭灯时模拟为已上锁。

### 自建 Cloudflare Worker

后端代码位于 [workers/vehicle-scanner](../workers/vehicle-scanner/)。从仓库根目录进入该目录并登录。

~~~sh
cd workers/vehicle-scanner
npx wrangler login
~~~

如需跨实例限流，可创建 KV 命名空间并在 `wrangler.jsonc` 中配置，不配置时使用单实例内存计数。

~~~sh
npx wrangler kv namespace create SCAN_LIMITER
~~~

如需访问口令，先设置 `SCANNER_TOKEN`，再部署。

~~~sh
npx wrangler secret put SCANNER_TOKEN
npx wrangler deploy
~~~

在手机相机设置选择 Worker，填写部署后得到的地址。如果设置了访问口令，一并填入后保存。

## 车辆卡与游戏金额

联网结果在右下角显示，左右滑动或点 R3 查看车型资料和原始估价。出售价值、登记费用和安防状态仅供游戏模拟，不代表真实车辆状态。

每 7 元人民币、30 元新台币或 1 美元对应 1 个游戏币。估价的前 5 万、接下来 15 万和超过 20 万的部分，分别按 6%、3%、1% 计算出售价值，按 20%、15%、6% 计算登记费用。出售价值按 50 取整，上限 25,000。登记费用按 250 取整，上限 100,000。缺少有效估价时显示「—」。

## 开发与模型转换

- [车型模型来源与转换脚本](../scripts/vehicle_models/README.md)包含 iOS Core ML 和 Android ONNX 两种导出方式。
- Android 默认构建即包含全部相机功能。在 `android` 目录执行 `./gradlew testReleaseUnitTest assembleRelease`，模型文件仍需单独导入。
- 车身分割模型由 [YOLO11n-seg 导出脚本](../scripts/export_yolo11_seg_onnx.py)转换。重新导出后需核对模型接口、大小、SHA-256 和实际识别结果，再更新客户端校验信息。
