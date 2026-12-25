# WAiNK 望尻相机 — 自建识车后端与自定义视觉模型配置说明

`Vice Radio` 手机端（iOS + Android）内置了游戏风 **WAiNK 望尻相机**。车体实时轮廓分割（iOS `CoreML` / `Vision`、Android `YOLO11n-seg ONNX`）完全在本地设备离线运行；而品牌、型号、底盘代号、车灯与防盗等级识别支持两种云端接入方式，用户可在「**望尻相机设置**」中一键切换：

1. **自定义视觉大模型 API（OpenAI 兼容接口，最简单，无需部署服务器）**
2. **自建 Cloudflare Workers 识车后端（零客户端密钥暴露，自带频率限制）**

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
   - **API Key**：填入对应平台申请的密钥（仅保存在本机沙盒配置中，绝不上传至任何第三方）。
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

如果你希望搭建专属的无服务器代理后端（直接调用 Cloudflare Workers AI 免费额度 `@cf/mistralai/mistral-small-3.1-24b-instruct` / `@cf/meta/llama-4-scout-17b-16e-instruct`），仓库已提供完整源码 [`workers/vehicle-scanner/`](../workers/vehicle-scanner/)：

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

## 可选：自建高清车体分割模型镜像（R2 / 静态直链）

- **iOS** 未配置外部模型时默认使用苹果系统原生 `Vision` 框架完成车辆主体分割；**Android** 已内置离线轻量分割模型 `YOLO11n-seg-384 (ONNX)`，开箱即用。
- 如需更高精度的车体边缘分割包，可使用仓库中的导出脚本生成模型并放到你自己的静态存储桶中：
  - iOS CoreML 导出：`python3 scripts/export_yolo11_seg_r2.py`
  - Android ONNX 导出：`python3 scripts/export_yolo11_seg_onnx.py`
  - 将生成的 `car_model_manifest.json` 链接填入「望尻相机设置 → 高清车体分割模型」即可按需下载。
