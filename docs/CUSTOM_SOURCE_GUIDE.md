# Vice Radio — 自定义音源与自建镜像指南 / Custom Audio Source Guide

Vice Radio 默认内置可编辑的 **`https://gtamusic.fun/`** 在线试用源（`https://audio.gtamusic.fun/stations`），涵盖 **GTA 1 到 GTA VI 全部 12 代电台与 7 档官方播客**，开箱即听。  
你也可以随时在各端 **「设置 / Settings」** 中：
1. **直接编辑内置试用源地址**（例如替换为你自己的 CDN / 反代镜像站，格式 `<baseURL>/<ytId>.m4a`，随时可一键恢复为 `https://audio.gtamusic.fun/stations`）。
2. **启用「自定义远端源」**（默认留空）：填入自建的 `manifest.json`（支持分曲目 + DJ + 广告随机叠播）或整轨 `.m4a` 根目录 URL（如你的私人 Cloudflare R2、NAS 或 Nginx 静态服务器），用于个人测试或高可用托管。
3. **直接导入本地音频包**（iOS「文件」App `Documents/Stations`、Android 目录或文件导入、macOS/Windows 挂载本地文件夹）。

---

## 方式一：自建纯静态整轨源（最简单，推荐 Cloudflare R2 / Nginx / NAS）

只需要把 `.m4a` 整轨音频上传到任意支持 HTTPS Range（断点续传/拖拽）的对象存储或静态服务器，然后在「自定义远端源」填入根目录 URL：

- **GTA VI 电台文件命名**：`<baseURL>/stations/<station-id>.m4a` 或直接 `<baseURL>/<station-id>.m4a`  
  例：`https://your-r2.example.com/stations/flash-fm.m4a`、`https://your-r2.example.com/stations/vice-city-fm.m4a`
- **GTA VI 播客文件命名**：`<baseURL>/podcasts/<episode-id>.m4a`  
  例：`drunk-kings.m4a`、`final-act.m4a`、`fuck-marry-murder.m4a`、`the-safe-trap.m4a`、`vice-city-true-stories.m4a`、`the-sniper-of-la-perle.m4a`、`thrillbilly-mud-club-radio.m4a`
- **历代 GTA（1 ~ V）电台文件命名**：`<baseURL>/games/<gameId>/<station-slug>.m4a`  
  例：`games/v/los-santos-rock-radio.m4a`、`games/vc/flash-fm.m4a`、`games/sa/radio-los-santos.m4a`

> 仓库内置一键无损镜像脚本（直接下载源 `.m4a` 字节流，不重新转码）：
> ```bash
> python3 scripts/sync_gtamusic_to_r2.py --sync-r2 --group modern \
>   --account-id <CF_ACCOUNT_ID> --bucket <BUCKET> \
>   --access-key <R2_ACCESS_KEY> --secret-key <R2_SECRET_KEY> \
>   --public-base-url https://your-r2.example.com
> ```
> 若想控制单个 Cloudflare R2 账号在免费 10 GB 额度内，可拆分为 `--group modern`（GTA V + VI）和 `--group classic`（其余 10 代）分别上传到两个账号。

---

## 方式二：自建 `manifest.json`（支持真电台分轨 + DJ Voice-Over 叠播混音）

如果你拥有分轨音频（音乐、DJ 串词、广告、台呼、新闻），可使用 `scripts/prepare_radio_pack.py` 自动转码并生成 `manifest.json`：

```bash
python3 scripts/prepare_radio_pack.py \
  --input-dir "/path/to/raw_stations" \
  --out-dir "/tmp/vice_pack" \
  --base-url "https://your-r2.example.com"
```

然后在应用 **「设置 → 自定义远端源」** 中填入 `https://your-r2.example.com/manifest.json`，点击保存并同步即可生效：

```json
{
  "version": 2,
  "baseURL": "https://your-r2.example.com/",
  "stations": [
    {
      "id": "flash-fm",
      "name": "Flash FM",
      "continuous": {
        "id": "flash-fm-cont",
        "title": "Flash FM",
        "artist": "Robyn and Alex Consani",
        "path": "stations/flash-fm.m4a",
        "duration": 19645,
        "byteSize": 317712432
      }
    }
  ],
  "episodes": [
    {
      "id": "drunk-kings",
      "showName": "Drunk Kings",
      "title": "Drunk Kings: Full GTA VI Roundtable",
      "path": "podcasts/drunk-kings.m4a",
      "duration": 2414
    }
  ]
}
```

---

## 注意事项
1. Cloudflare R2 / Nginx 需开启 **HTTP Range (`Accept-Ranges: bytes`)** 与允许 HTTPS 访问，否则播放进度跳转（时间轴同步 / 播客拖拽）会变慢。
2. 客户端 **「自定义远端源」** 与 **「内置试用源」** 为互斥二选一：填入你自己的 R2 地址测试时会自动优先使用自定义源；关闭或清空后即切回内置 `gtamusic.fun` 试用源。
3. 本项目开源代码不包含任何受版权保护的游戏音频，私人测试域名请勿提交到公开 Git 仓库。
