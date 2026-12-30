# WAiNK 望尻相机使用指南

iOS 使用系统 Vision 提取轮廓。Android 轻量版在拍摄后根据图像边缘估算轮廓，背景杂乱时请尽量把车放在取景框中间。两端都无需下载分割模型。轮廓画完后，遮罩和扫描音效会持续到识别完成、取消或报错。

[下载 v1.0.19 安装包](https://github.com/PorkLegoGuy/GTA6Radio/releases/tag/v1.0.19) · [校验值](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/SHA256SUMS) · [模型来源与许可](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/MODEL-NOTICES.txt) · [返回首页](../README.md)

## 在 Android 增强版导入车身分割模型

1. 安装 [Android 增强版](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-Android-Enhanced-test.apk)。[轻量版](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-Android-Lite-test.apk) 不带 ONNX 运行库，设置中提供增强版下载入口。两个版本使用同一包名，选择一个安装即可。车机版没有相机功能。
2. 下载下表中的一个或两个文件，保留原文件名。在「望尻相机 → 设置 → 车身分割」点击「从文件导入 .onnx」，可在系统文件选择器中多选。
3. 导入时会检查文件大小、SHA-256 和模型能否加载。看到「已安装」后即可使用。也可以在同一页单独移除某个模型。若校验失败，请重新下载对应附件。

| 下载 | 大小 | 用途 |
| --- | ---: | --- |
| [yolo11n_seg_384.onnx](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/yolo11n_seg_384.onnx) | 3.3 MB | 取景时实时检测车辆，拍摄后也可用于提取轮廓 |
| [yolo11n_seg_640.onnx](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/yolo11n_seg_640.onnx) | 3.4 MB | 拍照和相册图片优先使用，细化车身边缘 |

两款模型都只负责本机检测与车身轮廓。Android 识别品牌、车型和年份仍须[配置云端服务](#云端识车)。没有配置服务时，导入模型不会开启离线车型识别。

<img src="screenshots/android-models-19.jpg" width="440" alt="Android 增强版已安装 384 和 640 分割模型" />

## 在 iPhone 或 iPad 上离线识车

1. 从下表或 [v1.0.19 发布页](https://github.com/PorkLegoGuy/GTA6Radio/releases/tag/v1.0.19) 把一个或两个 `.vrcar` 附件保存到「文件」。
2. 在「望尻相机 → 设置 → 离线识车」点「从文件导入 .vrcar」。可同时选择两份文件。等设置页显示「已就绪」再开始扫描。
3. 可以在同一处移除任一模型。导入成功后，若需要节约空间，可以删除「文件」里原先下载的副本。

| 可选附件 | 下载量 | 用途 |
| --- | ---: | --- |
| [ViceRadio-SigLIP-v1.vrcar](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-SigLIP-v1.vrcar) | 96.9 MB | 图片与 2,542 个车型和年份候选匹配，含部分中国品牌，另有车辆与背景判断 |
| [ViceRadio-VehicleClassifier-v1.vrcar](https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-VehicleClassifier-v1.vrcar) | 67.6 MB | EfficientNet-B4，覆盖 8,949 个品牌、车型和年份组合，依赖系统 Vision 先检出车辆 |

可单独安装，也可合并排序。车辆和年份均为推测，未收录的车辆可能匹配到外形相似的车型。离线扫描不上传照片，不切换到云端，也不请求车标。结果页会列出备选车型，无法推算车灯、安防状态和价格。两个包需要 iOS 17 或以上和支持导入的 Vice Radio，Android 不能使用 Core ML 包。

![iOS 模型设置、离线结果与联网车辆卡示例](screenshots/ios-scanner-19.jpg)

## 车标与游戏金额

联网识车并选择原厂车标时，两端从 [car-logos-dataset](https://github.com/filippofilip95/car-logos-dataset) 按品牌加载单张图片。请求路径只包含已收录的品牌代号。图片暂存在内存中，加载失败或品牌未收录时显示本地图形。恶搞标志继续在设备上绘制。

联网结果卡可左右滑动或点 R3 查看原始估价。出售价值和登记费用为游戏模拟金额。每 7 元人民币、30 元新台币或 1 美元对应 1 个游戏币。估价的前 5 万、接下来 15 万和超过 20 万的部分分别按 6%、3%、1% 计算出售价值，按 20%、15%、6% 计算登记费用。出售价值按 50 取整，上限 25,000。登记费用按 250 取整，上限 100,000。缺少有效估价时显示「—」。

## 云端识车

两端可选择以下服务。云端识车会将压缩图像发给你选择的服务商。

1. **自定义视觉大模型 API（OpenAI 兼容接口，最简单，无需部署服务器）**
2. **自建 Cloudflare Workers 识车后端（服务端保存模型密钥，可限制请求频率）**

---

## 方式一：直接接入自定义视觉大模型 API（推荐个人使用）

只要是兼容 **OpenAI Chat Completions 视觉格式**（`/v1/chat/completions`）的多模态大模型服务，均可直接在 App 内填入使用，客户端已内置完整的前置系统提示词（System Prompt）与 JSON 解析器：

### 常用兼容服务示例

| 服务商 | 接口地址（API Endpoint） | 推荐视觉模型名称（Model） |
| --- | --- | --- |
| **OpenAI** | `https://api.openai.com/v1/chat/completions` | `gpt-4o-mini` / `gpt-4o` |
| **Google Gemini (OpenAI 兼容)** | `https://generativelanguage.googleapis.com/v1beta/openai/chat/completions` | `gemini-2.5-flash` / `gemini-2.0-flash` |
| **阿里云百炼 (通义千问 VL)** | `https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions` | `qwen-vl-max` / `qwen-vl-plus` |
| **硅基流动 (SiliconFlow)** | `https://api.siliconflow.cn/v1/chat/completions` | `Qwen/Qwen2.5-VL-72B-Instruct` |
| **OpenRouter** | `https://openrouter.ai/api/v1/chat/completions` | `google/gemini-2.5-flash` |
| **智谱清言 (BigModel)** | `https://open.bigmodel.cn/api/paas/v4/chat/completions` | `glm-4v-flash` / `glm-4v-plus` |
| **本地 Ollama / LM Studio** | `http://<局域网IP>:11434/v1/chat/completions` | `qwen2.5vl:7b` / `llama3.2-vision` |

### 配置步骤
1. 打开手机端首页右上角的 **望尻相机图标**（或进入「设置 → 望尻相机设置」）。
2. 将「识别模式」切换为 **自定义视觉模型 API**。
3. 填入：
   - **API 接口地址**：填入上方完整 URL（若只填基础地址如 `https://api.openai.com/v1`，客户端会自动补全 `/chat/completions`）。
   - **API Key**：填入对应平台申请的密钥（保存在本机，请求时会发给你设置的 API 服务商）。
   - **模型名称**：例如 `gpt-4o-mini`、`gemini-2.5-flash` 或 `qwen-vl-plus`。
   - **前置提示词（可选微调）**：客户端已预置好标准望尻相机 JSON 前置提示词，保持默认即可识别车型、年份、底盘代号、估价与车灯联动锁车状态；也可按需自行微调并随时一键恢复默认提示词。

### 内置前置提示词输出协议（供参考）
客户端自动将裁剪压缩后的车辆特写图（`image_url` Base64 JPEG）连同前置提示词发送给视觉模型，模型只需返回单行 JSON：
```json
{"v":1,"l":0,"mk":"MERCEDES-BENZ","md":"S-CLASS","ch":"W220","yr":"1998-2005","sc":1,"tr":1,"pr":"¥560,000","ft":"双横幅镀铬水箱护罩","cl":"豪华大型轿车"}
```
- 若画面中没有真车或车模，返回 `{"v":0,"reason":"未检测到车辆"}`。
- `l`：`1` 表示大灯/日行灯/尾灯点亮（自动判定为「已解锁」），`0` 表示车灯全灭（判定为「已上锁」）。

---

## 方式二：自建 Cloudflare Workers 识车后端（零客户端 Key）

如果你希望搭建专属的无服务器代理后端（调用 Cloudflare Workers AI 的 `@cf/mistralai/mistral-small-3.1-24b-instruct` / `@cf/meta/llama-4-scout-17b-16e-instruct`），仓库已提供完整源码 [`workers/vehicle-scanner/`](../workers/vehicle-scanner/)：

### 部署步骤
1. 克隆本仓库并进入 Worker 目录：
   ```bash
   cd workers/vehicle-scanner
   npx wrangler login
   ```
2. （可选）创建用于多节点限流计数的 KV 命名空间并写入 `wrangler.jsonc`（不配置也会自动回退为单实例内存计数）：
   ```bash
   npx wrangler kv namespace create SCAN_LIMITER
   ```
3. （可选）如果你希望为自建 Worker 加上访问口令保护：
   ```bash
   npx wrangler secret put SCANNER_TOKEN
   ```
4. 一键部署上线：
   ```bash
   npx wrangler deploy
   ```
5. 在 Cloudflare Dashboard → **Workers & Pages** → `vice-radio-vehicle-scanner` → **Settings → Domains & Routes** 中绑定一个你自己的子域名（例如 `scan.example.com`，国内网络直连更稳定）。
6. 打开手机端「望尻相机设置」，选择 **自建 Cloudflare Worker** 模式，填入 `https://scan.example.com`（若设置了 `SCANNER_TOKEN`，在可选口令栏一并填入）并保存即可使用。

---

## 开发者选项

- iOS 模型来源、转换与发版校验见 [转换说明](../scripts/vehicle_models/README.md)。
- Android 默认不打包 ONNX 模型和运行库。需要额外分割引擎时，可在 android 目录执行 `./gradlew assembleRelease -PwithVehicleModel=true`。模型由 [YOLO11n-seg 导出脚本](../scripts/export_yolo11_seg_onnx.py) 转换。重新导出可能改变摘要，请同步核验客户端的文件长度、SHA-256 和推理结果。
