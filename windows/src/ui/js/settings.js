import { loadStationCatalog, formatBytes, formatKeycapLabel } from "./catalog.js";

const $ = (id) => document.getElementById(id);

function postHost(msg) {
  if (window.chrome && window.chrome.webview) {
    window.chrome.webview.postMessage(JSON.stringify(msg));
  }
}

class SettingsWindow {
  constructor() {
    this.tab = "general";
    this.config = null;
    this.library = null;
    this.stations = [];
    this.feedback = "";
    this.recordingField = null;
    this.recordingSingleKey = false;
    this.runtimeArch = "";
  }

  get zh() { return (this.config?.language || "zh") === "zh"; }
  t(zhText, enText) { return this.zh ? zhText : enText; }

  async init() {
    this._bindHostMessages();
    await this.reloadAll();
    this._bindEvents();
    this.render();
  }

  async reloadAll() {
    const [stations, config, library] = await Promise.all([
      loadStationCatalog(),
      fetch("/api/config").then((r) => r.json()),
      fetch("/api/library").then((r) => r.json())
    ]);
    this.stations = stations;
    this.config = config;
    this.library = library;
  }

  async savePatch(patch) {
    Object.assign(this.config, patch);
    await fetch("/api/config", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(this.config)
    });
    this.render();
  }

  _bindHostMessages() {
    if (!window.chrome || !window.chrome.webview) return;
    window.chrome.webview.addEventListener("message", async (ev) => {
      try {
        const msg = typeof ev.data === "string" ? JSON.parse(ev.data) : ev.data;
        if (msg.type === "system-theme") {
          document.documentElement.setAttribute("data-theme", msg.dark ? "dark" : "light");
        } else if (msg.type === "runtime-info") {
          this.runtimeArch = msg.arch || "";
          if (this.tab === "about") this.render();
        } else if (msg.type === "refresh-settings") {
          await this.reloadAll();
          this.render();
        } else if (msg.type === "config-sync" && msg.config) {
          this.config = msg.config;
          this.render();
        } else if (msg.type === "pack-rescanned") {
          if (msg.config) this.config = msg.config;
          if (msg.library) {
            this.library = msg.library;
            const stCount = Object.keys(msg.library.localStations || {}).length;
            this.feedback = this.t(
              `已扫描 ${stCount} 个电台，共 ${msg.library.totalLocalFiles} 个文件`,
              `Scanned ${stCount} station(s), ${msg.library.totalLocalFiles} file(s)`
            );
          }
          this.render();
        } else if (msg.type === "import-feedback") {
          this.feedback = msg.message || "";
          this.render();
        } else if (msg.type === "cache-updated") {
          this.library = await fetch("/api/library").then((r) => r.json());
          this.render();
        }
      } catch { }
    });
  }

  _bindEvents() {
    $("sbNav").addEventListener("click", (e) => {
      const btn = e.target.closest(".nav-item");
      if (!btn) return;
      this.tab = btn.dataset.tab;
      this.recordingField = null;
      this.render();
    });
    $("btnQuit").onclick = () => postHost({ type: "quit-app" });

    document.addEventListener("keydown", (e) => {
      if (!this.recordingField) return;
      e.preventDefault();
      e.stopPropagation();
      if (e.key === "Escape") {
        this.recordingField = null;
        this.render();
        return;
      }
      if (["Control", "Alt", "Shift", "Meta"].includes(e.key)) return;

      const field = this.recordingField;
      if (this.recordingSingleKey) {
        const keyVal = e.key.length === 1 ? e.key.toUpperCase() : e.key;
        this.recordingField = null;
        this.savePatch({ [field]: keyVal });
        return;
      }

      const parts = [];
      if (e.ctrlKey) parts.push("Ctrl");
      if (e.altKey) parts.push("Alt");
      if (e.shiftKey) parts.push("Shift");
      let keyName = e.key.length === 1 ? e.key.toUpperCase() : e.key.replace(/^Arrow/, "");
      if (keyName === " ") keyName = "Space";
      parts.push(keyName);
      this.recordingField = null;
      this.savePatch({ [field]: parts.join("+") });
    });
  }

  render() {
    if (!this.config) return;
    $("navGeneral").textContent = this.t("常规与外观", "General");
    $("navPack").textContent = this.t("自定义音频包", "Audio Pack");
    $("navKeys").textContent = this.t("快捷键", "Shortcuts");
    $("navSources").textContent = this.t("音源与缓存", "Sources & Cache");
    $("navAbout").textContent = this.t("关于", "About");
    $("btnQuit").textContent = this.t("退出程序", "Quit");

    $("sbNav").querySelectorAll(".nav-item").forEach((b) => {
      b.classList.toggle("active", b.dataset.tab === this.tab);
    });

    const pane = $("contentPane");
    if (this.tab === "general") this._renderGeneral(pane);
    else if (this.tab === "pack") this._renderPack(pane);
    else if (this.tab === "keys") this._renderKeys(pane);
    else if (this.tab === "sources") this._renderSources(pane);
    else this._renderAbout(pane);
  }

  _renderGeneral(pane) {
    const c = this.config;
    pane.innerHTML = `
      <h2>${this.t("常规与外观", "General & Appearance")}</h2>
      <div class="group">
        <div class="row">
          <div class="row-label">${this.t("语言 / Language", "Language")}</div>
          <select id="selLang" class="select">
            <option value="zh" ${c.language === "zh" ? "selected" : ""}>简体中文</option>
            <option value="en" ${c.language === "en" ? "selected" : ""}>English</option>
          </select>
        </div>
        <div class="row">
          <div>
            <div class="row-label">${this.t("界面风格", "HUD Style")}</div>
            <div class="row-sub">${this.t("GTA VI 顶部横排支持鼠标靠近顶部或快捷键呼出；GTA V 全屏轮盘仅通过快捷键呼出", "GTA VI top bar supports top-edge hover & hotkey; GTA V wheel uses hotkey only")}</div>
          </div>
          <select id="selMode" class="select">
            <option value="gta6" ${c.displayMode === "gta6" ? "selected" : ""}>${this.t("GTA VI 顶部横排", "GTA VI Top Bar")}</option>
            <option value="gta5" ${c.displayMode === "gta5" ? "selected" : ""}>${this.t("GTA V 全屏轮盘", "GTA V Fullscreen Wheel")}</option>
          </select>
        </div>
        <div class="row">
          <div>
            <div class="row-label">${this.t("快捷键呼出方式", "Hotkey Trigger Mode")}</div>
            <div class="row-sub">${this.t("长按呼出并在松开按键时隐藏（轮盘模式下松手自动切台）", "Hold hotkey to show and release to hide (wheel tunes on release)")}</div>
          </div>
          <select id="selHoldMode" class="select">
            <option value="hold" ${c.holdToShowHotkey !== false ? "selected" : ""}>${this.t("长按呼出，松开隐藏", "Hold to Show / Release to Hide")}</option>
            <option value="toggle" ${c.holdToShowHotkey === false ? "selected" : ""}>${this.t("短按切换显示/隐藏", "Tap to Toggle")}</option>
          </select>
        </div>
        <div class="row">
          <div>
            <div class="row-label">${this.t("鼠标靠近屏幕顶部呼出（仅横排风格）", "Top-Edge Hover Trigger (Top Bar only)")}</div>
          </div>
          <label class="switch"><input type="checkbox" id="chkTopEdge" ${c.topEdgeTriggerEnabled ? "checked" : ""} /><span></span></label>
        </div>
        <div class="row">
          <div>
            <div class="row-label">${this.t("离开旋钮/电台条后自动隐藏", "Auto-Hide After Pointer Leaves Controls")}</div>
          </div>
          <label class="switch"><input type="checkbox" id="chkAutoHide" ${c.autoHideEnabled ? "checked" : ""} /><span></span></label>
        </div>
        <div class="row">
          <div class="row-label">${this.t("自动隐藏延迟", "Auto-Hide Delay")} (<span id="lblDelay">${(c.autoHideDelayMs / 1000).toFixed(1)}s</span>)</div>
          <input type="range" id="rngDelay" class="range" min="2000" max="15000" step="500" value="${c.autoHideDelayMs}" />
        </div>
        <div class="row">
          <div class="row-label">${this.t("呼出背景虚化暗度", "Backdrop Dimming")} (<span id="lblDim">${Math.round((c.backdropDim ?? 0.36) * 100)}%</span>)</div>
          <input type="range" id="rngDim" class="range" min="15" max="70" step="1" value="${Math.round((c.backdropDim ?? 0.36) * 100)}" />
        </div>
      </div>

      <div class="group-title">${this.t("播放与系统", "Playback & System")}</div>
      <div class="group">
        <div class="row">
          <div class="row-label">${this.t("主音量", "Volume")} (<span id="lblVol">${Math.round((c.volume ?? 0.85) * 100)}%</span>)</div>
          <input type="range" id="rngVol" class="range" min="0" max="100" step="1" value="${Math.round((c.volume ?? 0.85) * 100)}" />
        </div>
        <div class="row">
          <div class="row-label">${this.t("定时关闭", "Sleep Timer")}</div>
          <select id="selSleep" class="select">
            <option value="0">${this.t("关闭", "Off")}</option>
            <option value="15">${this.t("15 分钟", "15 min")}</option>
            <option value="30">${this.t("30 分钟", "30 min")}</option>
            <option value="45">${this.t("45 分钟", "45 min")}</option>
            <option value="60">${this.t("60 分钟", "60 min")}</option>
            <option value="90">${this.t("90 分钟", "90 min")}</option>
          </select>
        </div>
        <div class="row">
          <div class="row-label">${this.t("开机自启动", "Launch at Startup")}</div>
          <label class="switch"><input type="checkbox" id="chkStartup" ${c.launchAtStartup ? "checked" : ""} /><span></span></label>
        </div>
        <div class="row">
          <div class="row-label">${this.t("启动时自动播放上次电台", "Auto-Play Last Station on Launch")}</div>
          <label class="switch"><input type="checkbox" id="chkAutoPlay" ${c.autoPlayOnLaunch ? "checked" : ""} /><span></span></label>
        </div>
      </div>
    `;

    $("selLang").onchange = (e) => this.savePatch({ language: e.target.value });
    $("selMode").onchange = (e) => this.savePatch({ displayMode: e.target.value });
    $("selHoldMode").onchange = (e) => this.savePatch({ holdToShowHotkey: e.target.value === "hold" });
    $("chkTopEdge").onchange = (e) => this.savePatch({ topEdgeTriggerEnabled: e.target.checked });
    $("chkAutoHide").onchange = (e) => this.savePatch({ autoHideEnabled: e.target.checked });
    $("rngDelay").oninput = (e) => { $("lblDelay").textContent = `${(Number(e.target.value) / 1000).toFixed(1)}s`; };
    $("rngDelay").onchange = (e) => this.savePatch({ autoHideDelayMs: Number(e.target.value) });
    $("rngDim").oninput = (e) => { $("lblDim").textContent = `${e.target.value}%`; };
    $("rngDim").onchange = (e) => this.savePatch({ backdropDim: Number(e.target.value) / 100 });
    $("rngVol").oninput = (e) => {
      const v = Number(e.target.value) / 100;
      $("lblVol").textContent = `${e.target.value}%`;
      postHost({ type: "set-volume", volume: v });
    };
    $("rngVol").onchange = (e) => this.savePatch({ volume: Number(e.target.value) / 100 });
    $("selSleep").onchange = (e) => postHost({ type: "set-sleep-timer", minutes: Number(e.target.value) });
    $("chkStartup").onchange = (e) => this.savePatch({ launchAtStartup: e.target.checked });
    $("chkAutoPlay").onchange = (e) => this.savePatch({ autoPlayOnLaunch: e.target.checked });
  }

  _renderPack(pane) {
    const scan = this.library || { folderSummaries: [], totalLocalFiles: 0, totalOggFiles: 0, localStations: {} };
    const foldersHtml = (scan.folderSummaries || []).map((f) => `
      <div class="folder-row">
        <div>
          <div class="folder-path">${f.path}</div>
          <div class="folder-meta">${f.exists
            ? this.t(`${f.stationCount} 个电台 · ${f.fileCount} 个文件`, `${f.stationCount} station(s) · ${f.fileCount} file(s)`)
            : this.t("目录不存在", "Folder not found")}</div>
        </div>
        <div style="display:flex;gap:6px;flex-shrink:0;">
          <button class="btn btn-open" data-path="${f.path.replace(/"/g, "&quot;")}">${this.t("打开", "Open")}</button>
          <button class="btn danger btn-rm" data-path="${f.path.replace(/"/g, "&quot;")}">${this.t("移除", "Remove")}</button>
        </div>
      </div>
    `).join("");

    pane.innerHTML = `
      <h2>${this.t("自定义音频包", "Custom Audio Pack")}</h2>
      <div class="group">
        <div class="actions-bar">
          <button id="btnPickDir" class="btn primary">${this.t("选择文件夹", "Select Folder")}</button>
          <button id="btnPickFiles" class="btn">${this.t("添加音频文件", "Add Audio Files")}</button>
          <button id="btnRescan" class="btn">${this.t("重新扫描", "Rescan")}</button>
          <button id="btnOpenDefault" class="btn">${this.t("默认目录", "Default Folder")}</button>
        </div>
        <div style="display:flex;gap:8px;padding-bottom:10px;">
          <input id="inpPath" class="input" placeholder="${this.t("粘贴目录路径，例如 D:\\Downloads\\radio", "Paste folder path, e.g. D:\\Downloads\\radio")}" />
          <button id="btnAddPath" class="btn">${this.t("添加", "Add")}</button>
        </div>
        <div class="rule-box">
          <div>${this.t("支持格式：", "Formats: ")}<code>.ogg</code> <code>.m4a</code> <code>.mp3</code> <code>.flac</code> <code>.wav</code></div>
          <div>${this.t("路径规则：", "Path layout: ")}<code>&lt;根目录&gt;/&lt;电台名称&gt;/&lt;音频文件&gt;</code></div>
          <div>${this.t("子目录识别：", "Subfolders: ")}<code>DJ &amp; Idents</code> ${this.t("自动分类为 DJ 旁白、台呼与广告；播客目录自动归入随选收听。", "maps to DJ banter, idents & ads; podcast folders map to On Demand.")}</div>
        </div>
        ${this.feedback ? `<div class="notice">${this.feedback}</div>` : ""}
      </div>

      <div class="group-title">${this.t(`已导入目录（共 ${scan.totalLocalFiles} 个本地音频文件）`, `Imported Folders (${scan.totalLocalFiles} local files)`)}</div>
      <div class="group">
        ${foldersHtml || `<div class="row"><div class="row-sub">${this.t("暂无导入目录", "No folders added")}</div></div>`}
      </div>
    `;

    $("btnPickDir").onclick = () => postHost({ type: "pick-pack-folder" });
    $("btnPickFiles").onclick = () => postHost({ type: "pick-audio-files" });
    $("btnOpenDefault").onclick = () => postHost({ type: "open-folder", path: "" });
    $("btnRescan").onclick = async () => {
      this.library = await fetch("/api/rescan", { method: "POST" }).then((r) => r.json());
      this.feedback = this.t(`扫描完成，共 ${this.library.totalLocalFiles} 个文件`, `Scanned ${this.library.totalLocalFiles} file(s)`);
      this.render();
    };
    $("btnAddPath").onclick = () => {
      const p = $("inpPath").value.trim();
      if (p) postHost({ type: "add-pack-folder-path", path: p });
    };
    pane.querySelectorAll(".btn-open").forEach((b) => {
      b.onclick = () => postHost({ type: "open-folder", path: b.dataset.path });
    });
    pane.querySelectorAll(".btn-rm").forEach((b) => {
      b.onclick = () => postHost({ type: "remove-pack-folder", path: b.dataset.path });
    });
  }

  _renderKeys(pane) {
    const c = this.config;
    const row = (field, label, sub, single) => {
      const rec = this.recordingField === field;
      const val = single ? formatKeycapLabel(c[field]) : c[field];
      return `
        <div class="row">
          <div>
            <div class="row-label">${label}</div>
            ${sub ? `<div class="row-sub">${sub}</div>` : ""}
          </div>
          <button class="hk-btn${rec ? " recording" : ""}" data-field="${field}" data-single="${single ? "1" : "0"}">${rec ? this.t("请按键…", "Press key…") : val}</button>
        </div>
      `;
    };

    pane.innerHTML = `
      <h2>${this.t("快捷键", "Keyboard Shortcuts")}</h2>
      <div class="group-title">${this.t("全局快捷键（任意窗口生效）", "Global Hotkeys")}</div>
      <div class="group">
        ${row("hotkeyToggleHud", this.t("呼出 / 隐藏电台", "Show / Hide Radio HUD"), "", false)}
        ${row("hotkeyPrevStation", this.t("切换上一个电台", "Previous Station"), "", false)}
        ${row("hotkeyNextStation", this.t("切换下一个电台", "Next Station"), "", false)}
        ${row("hotkeyPlayPause", this.t("开启 / 关闭广播", "Toggle Play / Mute"), "", false)}
        ${row("hotkeySwitchStyle", this.t("切换 GTA VI / GTA V 风格", "Switch GTA VI / GTA V Style"), "", false)}
      </div>

      <div class="group-title">${this.t("HUD 内切换键（呼出界面时使用）", "In-HUD Switch Keys")}</div>
      <div class="group">
        ${row("hudPrevKey", this.t("向左切换电台", "Step Previous"), this.t("默认方向键 ←，也可改为 Q / A 等单键", "Default ←, or bind Q / A etc."), true)}
        ${row("hudNextKey", this.t("向右切换电台", "Step Next"), this.t("默认方向键 →，也可改为 E / D 等单键", "Default →, or bind E / D etc."), true)}
      </div>
    `;

    pane.querySelectorAll(".hk-btn").forEach((b) => {
      b.onclick = () => {
        this.recordingField = b.dataset.field;
        this.recordingSingleKey = b.dataset.single === "1";
        this.render();
      };
    });
  }

  _renderSources(pane) {
    const c = this.config;
    const scan = this.library || { localStations: {}, cachedStations: {}, totalCacheBytes: 0 };

    const stRows = this.stations.map((st) => {
      const hasLocal = Boolean(scan.localStations && scan.localStations[st.id]);
      const hasCache = Boolean(scan.cachedStations && scan.cachedStations[st.id]);
      const statusText = hasLocal
        ? this.t("本地", "Local")
        : (hasCache ? this.t("缓存", "Cached") : (c.useGTAMusicFunSource || c.useCustomRemoteSource ? this.t("在线", "Stream") : this.t("演示", "Demo")));

      let action = `<span class="tag">${statusText}</span>`;
      if (!hasLocal && !hasCache && (c.useGTAMusicFunSource || c.useCustomRemoteSource)) {
        action = `<button class="btn btn-cache" data-sid="${st.id}" style="padding:3px 8px;font-size:11px;">${this.t("缓存", "Cache")}</button>`;
      } else if (hasCache && !hasLocal) {
        action = `<button class="btn danger btn-clear" data-sid="${st.id}" style="padding:3px 8px;font-size:11px;">${this.t("清除", "Clear")}</button>`;
      }
      return `
        <div class="st-item">
          <img src="${st.logoUrl}" alt="" />
          <div class="st-info">
            <div class="st-name">${this.zh ? (st.zhName || st.name) : st.name}</div>
            <div class="st-sub">${st.frequency} · ${statusText}</div>
          </div>
          ${action}
        </div>
      `;
    }).join("");

    pane.innerHTML = `
      <h2>${this.t("音源与缓存", "Sources & Cache")}</h2>
      <div class="group">
        <div class="row">
          <div class="row-label">${this.t("DJ 串词与广告频率", "DJ & Ad Cadence")}</div>
          <select id="selCadence" class="select">
            <option value="authentic" ${c.djCadence === "authentic" ? "selected" : ""}>${this.t("标准（歌曲 + DJ + 广告）", "Authentic")}</option>
            <option value="frequent" ${c.djCadence === "frequent" ? "selected" : ""}>${this.t("高频 DJ 与广告", "Frequent")}</option>
            <option value="musicOnly" ${c.djCadence === "musicOnly" ? "selected" : ""}>${this.t("仅音乐", "Music Only")}</option>
          </select>
        </div>
        <div class="row">
          <div class="row-label">${this.t("自动音量均衡 (AGC)", "Auto Volume Leveling")}</div>
          <label class="switch"><input type="checkbox" id="chkAgc" ${c.autoVolumeLevelingEnabled ? "checked" : ""} /><span></span></label>
        </div>
        <div class="row">
          <div class="row-label">${this.t("FM 调频电流声与按键音", "FM Static & Click SFX")}</div>
          <label class="switch"><input type="checkbox" id="chkStatic" ${c.staticSFXEnabled ? "checked" : ""} /><span></span></label>
        </div>
        <div class="row">
          <div class="row-label">${this.t("双轨 DJ 叠播混音", "Dual-Deck DJ Voice-Over Mix")}</div>
          <label class="switch"><input type="checkbox" id="chkDjMix" ${c.djVoiceOverMixEnabled ? "checked" : ""} /><span></span></label>
        </div>
      </div>

      <div class="group-title">${this.t("在线音源（本地音频包优先）", "Online Sources (Local Pack Takes Priority)")}</div>
      <div class="group">
        <div class="row">
          <div class="row-label">${this.t("内置 R2 镜像源（含 gtamusic.fun 备用）", "Built-in R2 Mirror (gtamusic.fun Fallback)")}</div>
          <label class="switch"><input type="checkbox" id="chkR2" ${c.useGTAMusicFunSource ? "checked" : ""} /><span></span></label>
        </div>
        <div class="row">
          <div class="row-label">${this.t("自定义远端源 (manifest.json / URL)", "Custom Remote Source")}</div>
          <label class="switch"><input type="checkbox" id="chkCustom" ${c.useCustomRemoteSource ? "checked" : ""} /><span></span></label>
        </div>
        <div style="display:flex;gap:8px;padding:8px 0;">
          <input id="inpRemote" class="input" value="${(c.remoteManifestOrBaseURL || "").replace(/"/g, "&quot;")}" placeholder="https://.../manifest.json" />
          <button id="btnSaveRemote" class="btn primary">${this.t("保存并同步", "Save & Sync")}</button>
        </div>
        <div class="row">
          <div>
            <div class="row-label">${this.t("自动离线缓存", "Auto-Cache")}</div>
            <div class="row-sub">${this.t("当前缓存：", "Cached: ")}${formatBytes(scan.totalCacheBytes || 0)}</div>
          </div>
          <div style="display:flex;align-items:center;gap:8px;">
            ${(scan.totalCacheBytes || 0) > 0 ? `<button id="btnClearAll" class="btn danger">${this.t("清空缓存", "Clear All")}</button>` : ""}
            <label class="switch"><input type="checkbox" id="chkAutoCache" ${c.autoCacheEnabled ? "checked" : ""} /><span></span></label>
          </div>
        </div>
      </div>

      <div class="group-title">${this.t(`电台状态 (${this.stations.length})`, `Stations (${this.stations.length})`)}</div>
      <div class="group">
        <div class="station-grid">${stRows}</div>
      </div>
    `;

    $("selCadence").onchange = (e) => this.savePatch({ djCadence: e.target.value });
    $("chkAgc").onchange = (e) => this.savePatch({ autoVolumeLevelingEnabled: e.target.checked });
    $("chkStatic").onchange = (e) => this.savePatch({ staticSFXEnabled: e.target.checked });
    $("chkDjMix").onchange = (e) => this.savePatch({ djVoiceOverMixEnabled: e.target.checked });
    $("chkR2").onchange = (e) => {
      const on = e.target.checked;
      this.savePatch({ useGTAMusicFunSource: on, useCustomRemoteSource: on ? false : c.useCustomRemoteSource });
    };
    $("chkCustom").onchange = (e) => {
      const on = e.target.checked;
      if (on && !(c.remoteManifestOrBaseURL || "").trim()) {
        e.target.checked = false;
        return;
      }
      this.savePatch({ useCustomRemoteSource: on, useGTAMusicFunSource: on ? false : c.useGTAMusicFunSource });
    };
    $("btnSaveRemote").onclick = async () => {
      const url = $("inpRemote").value.trim();
      await this.savePatch({ remoteManifestOrBaseURL: url, useCustomRemoteSource: Boolean(url), useGTAMusicFunSource: url ? false : c.useGTAMusicFunSource });
      if (url) postHost({ type: "sync-remote" });
    };
    $("chkAutoCache").onchange = (e) => this.savePatch({ autoCacheEnabled: e.target.checked });
    if ($("btnClearAll")) {
      $("btnClearAll").onclick = async () => {
        this.library = await fetch("/api/cache/clear", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ stationId: "" }) }).then((r) => r.json());
        this.render();
      };
    }
    pane.querySelectorAll(".btn-cache").forEach((b) => {
      b.onclick = () => {
        b.disabled = true;
        b.textContent = "…";
        postHost({ type: "cache-station", stationId: b.dataset.sid });
      };
    });
    pane.querySelectorAll(".btn-clear").forEach((b) => {
      b.onclick = async () => {
        this.library = await fetch("/api/cache/clear", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ stationId: b.dataset.sid }) }).then((r) => r.json());
        this.render();
      };
    });
  }

  _renderAbout(pane) {
    const archLabel = this.runtimeArch
      ? (this.zh ? ` · 当前原生运行：${this.runtimeArch.toUpperCase()}` : ` · Active Native: ${this.runtimeArch.toUpperCase()}`)
      : "";
    pane.innerHTML = `
      <h2>${this.t("关于 Vice Radio", "About Vice Radio")}</h2>
      <div class="group">
        <div class="row">
          <div>
            <div class="row-label">Vice Radio Windows (Universal x64 / ARM64)</div>
            <div class="row-sub">v1.0.16 · by PorkLegoGuy${archLabel}</div>
          </div>
        </div>
        <div class="row">
          <div class="row-label">GitHub</div>
          <button class="btn btn-link" data-url="https://github.com/PorkLegoGuy/GTA6Radio">PorkLegoGuy/GTA6Radio</button>
        </div>
        <div class="row">
          <div class="row-label">${this.t("致谢", "Credits")}</div>
          <div style="display:flex;gap:8px;">
            <button class="btn btn-link" data-url="https://github.com/ShrikarT/gta-radio-player">ShrikarT/gta-radio-player</button>
            <button class="btn btn-link" data-url="https://gtamusic.fun">gtamusic.fun</button>
          </div>
        </div>
      </div>
    `;
    pane.querySelectorAll(".btn-link").forEach((b) => {
      b.onclick = () => postHost({ type: "open-external", url: b.dataset.url });
    });
  }
}

new SettingsWindow().init();
