import { loadMultiGameCatalog, mergeCatalogWithCustomStations, compactGameTitle, formatBytes, formatKeycapLabel, formatTime } from "./catalog.js";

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
    this.baseCatalog = null;
    this.games = [];
    this.screens = [];
    this.selectedSourceGameId = "vi";
    this.sleepRemainingSeconds = null;
    this.feedback = "";
    this.csFeedback = "";
    this.csDraft = { id: "", name: "", frequency: "108.0 FM", folderPath: "", logoPath: "", shuffle: true };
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
    postHost({ type: "request-hud-state" });
  }

  async reloadAll() {
    const [baseCatalog, config, library, screens] = await Promise.all([
      loadMultiGameCatalog(),
      fetch("/api/config").then((r) => r.json()),
      fetch("/api/library").then((r) => r.json()),
      fetch("/api/screens").then((r) => (r.ok ? r.json() : [])).catch(() => [])
    ]);
    this.baseCatalog = baseCatalog;
    this.config = config;
    this.library = library;
    this.screens = Array.isArray(screens) ? screens : [];
    const merged = mergeCatalogWithCustomStations(baseCatalog, config);
    this.games = merged.games || [];
    if (config && config.lastGameID && this.games.some((g) => g.id === config.lastGameID)) {
      this.selectedSourceGameId = config.lastGameID;
    }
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
        } else if (msg.type === "sleep-timer-state") {
          this.sleepRemainingSeconds = msg.remainingSeconds != null ? Number(msg.remainingSeconds) : null;
          this._syncSleepCountdownBadge();
        } else if (msg.type === "now-playing") {
          if ("sleepTimerRemainingSeconds" in msg) {
            this.sleepRemainingSeconds = msg.sleepTimerRemainingSeconds != null ? Number(msg.sleepTimerRemainingSeconds) : null;
            this._syncSleepCountdownBadge();
          }
        } else if (msg.type === "refresh-settings") {
          await this.reloadAll();
          this.render();
          postHost({ type: "request-hud-state" });
        } else if (msg.type === "config-sync" && msg.config) {
          this.config = msg.config;
          if (this.baseCatalog) {
            this.games = mergeCatalogWithCustomStations(this.baseCatalog, this.config).games || [];
          }
          if (msg.config.lastGameID && this.games.some((g) => g.id === msg.config.lastGameID)) {
            this.selectedSourceGameId = msg.config.lastGameID;
          }
          this.render();
        } else if (msg.type === "screens-changed" && Array.isArray(msg.screens)) {
          this.screens = msg.screens;
          if (this.tab === "general") this.render();
        } else if (msg.type === "picked-custom-folder") {
          this._captureCustomDraftInputs();
          this.csDraft.folderPath = msg.path || "";
          if (!this.csDraft.name && msg.suggestedName) {
            this.csDraft.name = msg.suggestedName;
          }
          this.csFeedback = this.t(
            `已选择文件夹（检测到 ${msg.audioCount || 0} 个音频文件）`,
            `Folder selected (${msg.audioCount || 0} audio files detected)`
          );
          this.render();
        } else if (msg.type === "picked-custom-logo") {
          this._captureCustomDraftInputs();
          this.csDraft.logoPath = msg.path || "";
          this.render();
        } else if (msg.type === "custom-station-feedback") {
          this.csFeedback = msg.message || "";
          this.render();
        } else if (msg.type === "custom-stations-updated") {
          if (msg.config) this.config = msg.config;
          if (msg.library) this.library = msg.library;
          if (this.baseCatalog) {
            this.games = mergeCatalogWithCustomStations(this.baseCatalog, this.config).games || [];
          }
          this.csDraft = { id: "", name: "", frequency: "108.0 FM", folderPath: "", logoPath: "", shuffle: true };
          this.csFeedback = msg.savedId
            ? this.t("已保存自定义电台并开始调频播放", "Custom station saved and tuned")
            : this.t("已更新自定义电台列表", "Custom station list updated");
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
    $("navCustom").textContent = this.t("自建电台", "Self Radio");
    $("navPack").textContent = this.t("音频数据包", "Audio Pack");
    $("navKeys").textContent = this.t("快捷键", "Shortcuts");
    $("navSources").textContent = this.t("音源与缓存", "Sources & Cache");
    $("navAbout").textContent = this.t("关于", "About");
    $("btnQuit").textContent = this.t("退出程序", "Quit");

    $("sbNav").querySelectorAll(".nav-item").forEach((b) => {
      b.classList.toggle("active", b.dataset.tab === this.tab);
    });

    const pane = $("contentPane");
    if (this.tab === "general") this._renderGeneral(pane);
    else if (this.tab === "custom") this._renderCustomStations(pane);
    else if (this.tab === "pack") this._renderPack(pane);
    else if (this.tab === "keys") this._renderKeys(pane);
    else if (this.tab === "sources") this._renderSources(pane);
    else this._renderAbout(pane);
  }

  _syncSleepCountdownBadge() {
    const badge = $("lblSleepActive");
    const btnCancel = $("btnCancelSleep");
    if (!badge) return;
    if (this.sleepRemainingSeconds != null && this.sleepRemainingSeconds > 0) {
      badge.textContent = formatTime(this.sleepRemainingSeconds);
      badge.style.display = "inline-block";
      if (btnCancel) btnCancel.style.display = "inline-block";
    } else {
      badge.textContent = "";
      badge.style.display = "none";
      if (btnCancel) btnCancel.style.display = "none";
    }
  }

  _renderGeneral(pane) {
    const c = this.config;
    const sleepActive = this.sleepRemainingSeconds != null && this.sleepRemainingSeconds > 0;
    const targetScr = (c.targetScreen || "primary");

    const screenSpecificOptions = (this.screens.length > 1)
      ? this.screens.map((s) => {
          const tag = s.isPrimary ? this.t(" · 主屏", " · Primary") : "";
          const label = this.t(
            `固定：屏幕 ${s.number}${tag} (${s.width}×${s.height})`,
            `Pin: Screen ${s.number}${tag} (${s.width}×${s.height})`
          );
          return `<option value="${s.id}" ${targetScr === s.id ? "selected" : ""}>${label}</option>`;
        }).join("")
      : "";

    const primaryRes = this.screens[0] ? ` (${this.screens[0].width}×${this.screens[0].height})` : "";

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
          <div class="row-label">${this.t("界面风格", "HUD Style")}</div>
          <select id="selMode" class="select">
            <option value="gta6" ${c.displayMode === "gta6" ? "selected" : ""}>${this.t("GTA VI 顶部横排", "GTA VI Top Bar")}</option>
            <option value="gta5" ${c.displayMode === "gta5" ? "selected" : ""}>${this.t("GTA V 全屏轮盘", "GTA V Fullscreen Wheel")}</option>
          </select>
        </div>
        <div class="row">
          <div>
            <div class="row-label">${this.t("呼出显示屏幕", "HUD Display Monitor")}</div>
            <div class="row-sub">${this.t("多显示器环境下指定电台界面在哪个屏幕呼出，默认主屏幕 1", "Choose which monitor displays the radio HUD; defaults to Primary Screen 1")}</div>
          </div>
          <div style="display:flex;align-items:center;gap:6px;">
            <select id="selScreen" class="select">
              <option value="primary" ${targetScr === "primary" ? "selected" : ""}>${this.t(`屏幕 1（主屏 · 默认）${primaryRes}`, `Screen 1 (Primary · Default)${primaryRes}`)}</option>
              <option value="cursor" ${targetScr === "cursor" ? "selected" : ""}>${this.t("跟随鼠标所在屏幕", "Follow Mouse Monitor")}</option>
              ${screenSpecificOptions}
            </select>
            ${this.screens.length > 1 ? `<button id="btnPreviewScreen" class="btn" title="${this.t("在目标屏幕上预览呼出", "Preview HUD on target monitor")}">${this.t("预览", "Test")}</button>` : ""}
          </div>
        </div>
        <div class="row">
          <div class="row-label">${this.t("快捷键呼出", "Hotkey Behavior")}</div>
          <select id="selHoldMode" class="select">
            <option value="hold" ${c.holdToShowHotkey !== false ? "selected" : ""}>${this.t("按住显示，松开隐藏", "Hold to Show")}</option>
            <option value="toggle" ${c.holdToShowHotkey === false ? "selected" : ""}>${this.t("按一下切换显示", "Toggle")}</option>
          </select>
        </div>
        <div class="row">
          <div class="row-label">${this.t("顶部边缘触发（横排）", "Top-Edge Trigger (Top Bar)")}</div>
          <label class="switch"><input type="checkbox" id="chkTopEdge" ${c.topEdgeTriggerEnabled ? "checked" : ""} /><span></span></label>
        </div>
        <div class="row">
          <div>
            <div class="row-label">${this.t("全屏独占应用防误触", "Suppress Hover in Fullscreen Apps")}</div>
            <div class="row-sub">${this.t("全屏游戏或全屏看视频时暂停鼠标顶部呼出，仅保留快捷键", "Disables top-edge hover during fullscreen games/videos; hotkeys remain active")}</div>
          </div>
          <label class="switch"><input type="checkbox" id="chkFsGuard" ${c.pauseInFullscreenExclusive !== false ? "checked" : ""} /><span></span></label>
        </div>
        <div class="row">
          <div class="row-label">${this.t("鼠标离开自动隐藏", "Auto-Hide HUD")}</div>
          <label class="switch"><input type="checkbox" id="chkAutoHide" ${c.autoHideEnabled ? "checked" : ""} /><span></span></label>
        </div>
        <div class="row">
          <div class="row-label">${this.t("自动隐藏延迟", "Auto-Hide Delay")} (<span id="lblDelay">${(c.autoHideDelayMs / 1000).toFixed(1)}s</span>)</div>
          <input type="range" id="rngDelay" class="range" min="2000" max="15000" step="500" value="${c.autoHideDelayMs}" />
        </div>
        <div class="row">
          <div class="row-label">${this.t("背景暗度", "Backdrop Dim")} (<span id="lblDim">${Math.round((c.backdropDim ?? 0.36) * 100)}%</span>)</div>
          <input type="range" id="rngDim" class="range" min="15" max="70" step="1" value="${Math.round((c.backdropDim ?? 0.36) * 100)}" />
        </div>
      </div>

      <div class="group-title">${this.t("播放与系统", "Playback & System")}</div>
      <div class="group">
        <div class="row">
          <div class="row-label">${this.t("音量", "Volume")} (<span id="lblVol">${Math.round((c.volume ?? 0.85) * 100)}%</span>)</div>
          <input type="range" id="rngVol" class="range" min="0" max="100" step="1" value="${Math.round((c.volume ?? 0.85) * 100)}" />
        </div>
        <div class="row">
          <div style="display:flex;align-items:center;gap:8px;">
            <span class="row-label">${this.t("定时关闭", "Sleep Timer")}</span>
            <span id="lblSleepActive" class="tag" style="display:${sleepActive ? "inline-block" : "none"};font-family:Consolas,monospace;">${sleepActive ? formatTime(this.sleepRemainingSeconds) : ""}</span>
          </div>
          <div style="display:flex;align-items:center;gap:6px;">
            <input id="inpCustomSleep" type="number" min="1" max="480" class="input" style="width:74px;padding:4px 8px;" placeholder="${this.t("分钟", "Min")}" />
            <button id="btnSetCustomSleep" class="btn">${this.t("设定", "Set")}</button>
            <select id="selSleep" class="select">
              <option value="">${this.t("预设", "Preset")}</option>
              <option value="15">${this.t("15 分钟", "15 min")}</option>
              <option value="30">${this.t("30 分钟", "30 min")}</option>
              <option value="45">${this.t("45 分钟", "45 min")}</option>
              <option value="60">${this.t("60 分钟", "60 min")}</option>
              <option value="90">${this.t("90 分钟", "90 min")}</option>
            </select>
            <button id="btnCancelSleep" class="btn danger" style="display:${sleepActive ? "inline-block" : "none"};">${this.t("取消", "Off")}</button>
          </div>
        </div>
        <div class="row">
          <div class="row-label">${this.t("开机自启动", "Launch at Startup")}</div>
          <label class="switch"><input type="checkbox" id="chkStartup" ${c.launchAtStartup ? "checked" : ""} /><span></span></label>
        </div>
        <div class="row">
          <div class="row-label">${this.t("启动时自动播放", "Auto-Play on Launch")}</div>
          <label class="switch"><input type="checkbox" id="chkAutoPlay" ${c.autoPlayOnLaunch ? "checked" : ""} /><span></span></label>
        </div>
      </div>
    `;

    $("selLang").onchange = (e) => this.savePatch({ language: e.target.value });
    $("selMode").onchange = (e) => this.savePatch({ displayMode: e.target.value });
    $("selScreen").onchange = (e) => this.savePatch({ targetScreen: e.target.value });
    if ($("btnPreviewScreen")) {
      $("btnPreviewScreen").onclick = () => postHost({ type: "preview-screen", targetScreen: $("selScreen").value });
    }
    $("selHoldMode").onchange = (e) => this.savePatch({ holdToShowHotkey: e.target.value === "hold" });
    $("chkTopEdge").onchange = (e) => this.savePatch({ topEdgeTriggerEnabled: e.target.checked });
    $("chkFsGuard").onchange = (e) => this.savePatch({ pauseInFullscreenExclusive: e.target.checked });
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
    $("selSleep").onchange = (e) => {
      const val = Number(e.target.value);
      if (val > 0) {
        postHost({ type: "set-sleep-timer", minutes: val });
        e.target.value = "";
      }
    };
    const applyCustom = () => {
      const mins = parseInt($("inpCustomSleep").value, 10);
      if (Number.isFinite(mins) && mins >= 1 && mins <= 480) {
        postHost({ type: "set-sleep-timer", minutes: mins });
        $("inpCustomSleep").value = "";
      }
    };
    $("btnSetCustomSleep").onclick = applyCustom;
    $("inpCustomSleep").onkeydown = (e) => { if (e.key === "Enter") applyCustom(); };
    $("btnCancelSleep").onclick = () => postHost({ type: "set-sleep-timer", minutes: 0 });
    $("chkStartup").onchange = (e) => this.savePatch({ launchAtStartup: e.target.checked });
    $("chkAutoPlay").onchange = (e) => this.savePatch({ autoPlayOnLaunch: e.target.checked });
  }

  _captureCustomDraftInputs() {
    if ($("inpCsName")) this.csDraft.name = $("inpCsName").value;
    if ($("inpCsFreq")) this.csDraft.frequency = $("inpCsFreq").value;
    if ($("inpCsFolder")) this.csDraft.folderPath = $("inpCsFolder").value;
    if ($("chkCsShuffle")) this.csDraft.shuffle = $("chkCsShuffle").checked;
  }

  _renderCustomStations(pane) {
    const list = Array.isArray(this.config.customStations) ? this.config.customStations : [];
    const scanMap = (this.library && this.library.localStations) ? this.library.localStations : {};
    const d = this.csDraft;
    const isEditing = Boolean(d.id);

    const logoPreviewSrc = d.logoPath
      ? `/api/custom-logo?path=${encodeURIComponent(d.logoPath)}`
      : "/assets/brand-mark-cutout.png";

    const rowsHtml = list.map((cs) => {
      const lib = scanMap[cs.id];
      const trackCount = lib
        ? ((lib.tracks?.length || 0) + (lib.djClips?.length || 0) + (lib.ads?.length || 0) + (lib.idents?.length || 0) + (lib.news?.length || 0) + (lib.continuous ? 1 : 0))
        : 0;
      const logoUrl = cs.logoPath
        ? `/api/custom-logo?id=${encodeURIComponent(cs.id)}&v=${encodeURIComponent(cs.logoPath)}`
        : "/assets/brand-mark-cutout.png";
      const escId = String(cs.id).replace(/"/g, "&quot;");
      const escDir = String(cs.folderPath || "").replace(/"/g, "&quot;");
      return `
        <div class="cs-list-row">
          <img class="cs-list-logo" src="${logoUrl}" alt="" />
          <div class="cs-list-info">
            <div class="cs-list-title">
              <span>${cs.name}</span>
              <span class="tag">${cs.frequency || "108.0 FM"}</span>
              <span class="tag">${cs.shuffle !== false ? this.t("随机轮播", "Shuffle") : this.t("顺序播放", "Sequential")}</span>
            </div>
            <div class="cs-list-meta">${this.t(`${trackCount} 首音频`, `${trackCount} track(s)`)} · ${cs.folderPath}</div>
          </div>
          <div style="display:flex;gap:6px;flex-shrink:0;">
            <button class="btn cs-btn-edit" data-id="${escId}">${this.t("编辑", "Edit")}</button>
            <button class="btn cs-btn-open" data-dir="${escDir}">${this.t("目录", "Folder")}</button>
            <button class="btn danger cs-btn-del" data-id="${escId}">${this.t("删除", "Delete")}</button>
          </div>
        </div>
      `;
    }).join("");

    pane.innerHTML = `
      <h2>${this.t("自建本地电台 (Self Radio)", "Custom Local Stations (Self Radio)")}</h2>
      <div class="group">
        <div class="cs-editor">
          <div id="btnPickCsLogo" class="cs-logo-picker" title="${this.t("点击选择自定义台标图片", "Click to pick custom station logo")}">
            <img src="${logoPreviewSrc}" alt="Logo" />
            <div class="cs-logo-hint">${d.logoPath ? this.t("已选台标", "Logo Set") : this.t("选择台标", "Pick Logo")}</div>
          </div>

          <div class="cs-fields">
            <div class="cs-field-row">
              <input id="inpCsName" class="input" value="${(d.name || "").replace(/"/g, "&quot;")}" placeholder="${this.t("电台名称，例如：个人精选 FM", "Station Name, e.g. Self Radio")}" />
              <input id="inpCsFreq" class="input" style="max-width:118px;flex:0 0 118px;" value="${(d.frequency || "108.0 FM").replace(/"/g, "&quot;")}" placeholder="108.0 FM" />
            </div>
            <div class="cs-field-row">
              <input id="inpCsFolder" class="input" value="${(d.folderPath || "").replace(/"/g, "&quot;")}" placeholder="${this.t("音频文件夹路径（支持 MP3 / FLAC / OGG / M4A / WAV）", "Audio folder path (MP3 / FLAC / OGG / M4A / WAV)")}" />
              <button id="btnPickCsFolder" class="btn">${this.t("选择文件夹", "Browse…")}</button>
            </div>
            <div class="cs-field-row" style="justify-content:space-between;padding-top:2px;">
              <label style="display:inline-flex;align-items:center;gap:8px;cursor:pointer;font-size:12.5px;color:var(--text-muted);">
                <input type="checkbox" id="chkCsShuffle" ${d.shuffle !== false ? "checked" : ""} style="accent-color:var(--accent);" />
                <span>${this.t("24/7 电台随机编排（取消勾选则按文件名顺序播放）", "24/7 Radio Shuffle (uncheck for filename order)")}</span>
              </label>
              <div style="display:flex;gap:8px;">
                ${isEditing ? `<button id="btnCancelCsEdit" class="btn">${this.t("取消编辑", "Cancel")}</button>` : ""}
                <button id="btnSaveCs" class="btn primary">${isEditing ? this.t("保存修改", "Update Station") : this.t("添加电台", "Add Station")}</button>
              </div>
            </div>
          </div>
        </div>
        ${d.logoPath ? `<div class="row-sub" style="padding-bottom:8px;">${this.t("当前台标文件：", "Selected logo: ")}${d.logoPath}</div>` : ""}
        ${this.csFeedback ? `<div class="notice" style="margin-bottom:10px;">${this.csFeedback}</div>` : ""}
      </div>

      <div class="group-title">${this.t(`已创建的自建电台 (${list.length}) — 自动出现在 GTA VI 列表末尾与底部「自建台」分类`, `Custom Stations (${list.length}) — Shown in GTA VI & bottom Self FM dock`)}</div>
      <div class="group">
        ${rowsHtml || `<div class="row"><div class="row-sub">${this.t("暂未添加自建电台。选一张台标图片并指定任意音乐文件夹即可一键建台。", "No custom stations yet. Pick a logo image and any local music folder above to create one.")}</div></div>`}
      </div>
    `;

    $("btnPickCsLogo").onclick = () => {
      this._captureCustomDraftInputs();
      postHost({ type: "pick-custom-station-logo" });
    };
    $("btnPickCsFolder").onclick = () => {
      this._captureCustomDraftInputs();
      postHost({ type: "pick-custom-station-folder" });
    };
    if ($("btnCancelCsEdit")) {
      $("btnCancelCsEdit").onclick = () => {
        this.csDraft = { id: "", name: "", frequency: "108.0 FM", folderPath: "", logoPath: "", shuffle: true };
        this.csFeedback = "";
        this.render();
      };
    }
    $("btnSaveCs").onclick = () => {
      this._captureCustomDraftInputs();
      const folder = (this.csDraft.folderPath || "").trim();
      if (!folder) {
        this.csFeedback = this.t("请先选择或填写音频文件夹路径。", "Please select an audio folder first.");
        this.render();
        return;
      }
      postHost({
        type: "save-custom-station",
        id: this.csDraft.id || "",
        name: (this.csDraft.name || "").trim(),
        frequency: (this.csDraft.frequency || "108.0 FM").trim(),
        folderPath: folder,
        logoPath: this.csDraft.logoPath || "",
        shuffle: this.csDraft.shuffle !== false
      });
    };

    pane.querySelectorAll(".cs-btn-edit").forEach((b) => {
      b.onclick = () => {
        const found = list.find((x) => x.id === b.dataset.id);
        if (!found) return;
        this.csDraft = {
          id: found.id,
          name: found.name || "",
          frequency: found.frequency || "108.0 FM",
          folderPath: found.folderPath || "",
          logoPath: found.logoPath || "",
          shuffle: found.shuffle !== false
        };
        this.csFeedback = this.t(`正在编辑：${found.name}`, `Editing: ${found.name}`);
        this.render();
      };
    });
    pane.querySelectorAll(".cs-btn-open").forEach((b) => {
      b.onclick = () => postHost({ type: "open-folder", path: b.dataset.dir });
    });
    pane.querySelectorAll(".cs-btn-del").forEach((b) => {
      b.onclick = () => postHost({ type: "delete-custom-station", id: b.dataset.id });
    });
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
        ${row("hotkeyPrevGame", this.t("切换上一代作品", "Previous GTA Era"), "", false)}
        ${row("hotkeyNextGame", this.t("切换下一代作品", "Next GTA Era"), "", false)}
        ${row("hotkeyPlayPause", this.t("开启 / 关闭广播", "Toggle Play / Mute"), this.t("也可直接鼠标中键点击系统托盘图标", "Or middle-click the system tray icon"), false)}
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
    const activeGame = this.games.find((g) => g.id === this.selectedSourceGameId) || this.games[this.games.length - 1] || { id: "vi", shortTitle: "GTA VI", stations: [] };
    const gameStations = activeGame.stations || [];

    const gameOptions = this.games.map((g) => `<option value="${g.id}" ${g.id === activeGame.id ? "selected" : ""}>${compactGameTitle(g, this.zh)} (${g.stations.length})</option>`).join("");

    const stRows = gameStations.map((st) => {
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
          <img src="${st.logoUrl}" alt="" decoding="async" />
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
          <div class="row-label">${this.t("DJ 与广告频率", "DJ & Ad Cadence")}</div>
          <select id="selCadence" class="select">
            <option value="authentic" ${c.djCadence === "authentic" ? "selected" : ""}>${this.t("标准", "Authentic")}</option>
            <option value="frequent" ${c.djCadence === "frequent" ? "selected" : ""}>${this.t("高频", "Frequent")}</option>
            <option value="musicOnly" ${c.djCadence === "musicOnly" ? "selected" : ""}>${this.t("纯音乐", "Music Only")}</option>
          </select>
        </div>
        <div class="row">
          <div class="row-label">${this.t("自动音量均衡", "Auto Volume Leveling")}</div>
          <label class="switch"><input type="checkbox" id="chkAgc" ${c.autoVolumeLevelingEnabled ? "checked" : ""} /><span></span></label>
        </div>
        <div class="row">
          <div class="row-label">${this.t("调频电流声", "FM Static SFX")}</div>
          <label class="switch"><input type="checkbox" id="chkStatic" ${c.staticSFXEnabled ? "checked" : ""} /><span></span></label>
        </div>
        <div class="row">
          <div class="row-label">${this.t("DJ 叠播混音", "DJ Voice-Over Mix")}</div>
          <label class="switch"><input type="checkbox" id="chkDjMix" ${c.djVoiceOverMixEnabled ? "checked" : ""} /><span></span></label>
        </div>
      </div>

      <div class="group-title">${this.t("在线音源", "Online Sources")}</div>
      <div class="group">
        <div class="row">
          <div>
            <div class="row-label">${this.t("启用 gtamusic.fun 在线试用播放源", "Enable gtamusic.fun Trial Stream Source")}</div>
            <div class="row-sub">${this.t(
              "第三方公共试用源，受网络环境或站点状态影响可能随时失效；如需稳定播放，请参照 <a class=\"inline-link\" data-url=\"https://github.com/PorkLegoGuy/GTA6Radio/blob/main/docs/CUSTOM_SOURCE_GUIDE.md\">配置文档</a> 接入自建源。",
              "Public third-party trial source; availability depends on network and upstream status. For reliable playback, follow the <a class=\"inline-link\" data-url=\"https://github.com/PorkLegoGuy/GTA6Radio/blob/main/docs/CUSTOM_SOURCE_GUIDE.md\">setup guide</a> to configure your own source."
            )}</div>
          </div>
          <label class="switch"><input type="checkbox" id="chkR2" ${c.useGTAMusicFunSource ? "checked" : ""} /><span></span></label>
        </div>
        <div class="row">
          <div class="row-label">${this.t("自定义远端源", "Custom Remote Source")}</div>
          <label class="switch"><input type="checkbox" id="chkCustom" ${c.useCustomRemoteSource ? "checked" : ""} /><span></span></label>
        </div>
        <div style="display:flex;gap:8px;padding:8px 0;">
          <input id="inpRemote" class="input" value="${(c.remoteManifestOrBaseURL || "").replace(/"/g, "&quot;")}" placeholder="https://.../manifest.json" />
          <button id="btnSaveRemote" class="btn primary">${this.t("保存并同步", "Save & Sync")}</button>
        </div>
        <div class="row">
          <div>
            <div class="row-label">${this.t("自动离线缓存", "Auto-Cache")}</div>
            <div class="row-sub">${this.t("离线缓存：", "Offline Cache: ")}${formatBytes(scan.totalCacheBytes || 0)}</div>
          </div>
          <div style="display:flex;align-items:center;gap:8px;">
            ${(scan.totalCacheBytes || 0) > 0 ? `<button id="btnClearAll" class="btn danger">${this.t("清空缓存", "Clear All")}</button>` : ""}
            <label class="switch"><input type="checkbox" id="chkAutoCache" ${c.autoCacheEnabled ? "checked" : ""} /><span></span></label>
          </div>
        </div>
      </div>

      <div class="group-title" style="display:flex;align-items:center;justify-content:space-between;">
        <span>${this.t(`${compactGameTitle(activeGame, this.zh)} 电台状态 (${gameStations.length} 台)`, `${compactGameTitle(activeGame, false)} Stations (${gameStations.length})`)}</span>
        <select id="selSourceGame" class="select">${gameOptions}</select>
      </div>
      <div class="group">
        <div class="station-grid">${stRows}</div>
      </div>
    `;

    $("selSourceGame").onchange = (e) => {
      this.selectedSourceGameId = e.target.value;
      this.render();
    };
    pane.querySelectorAll(".inline-link").forEach((a) => {
      a.onclick = (e) => {
        e.preventDefault();
        postHost({ type: "open-external", url: a.dataset.url });
      };
    });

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
            <div class="row-sub">v1.0.18 (Build 23) · by PorkLegoGuy${archLabel}</div>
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
        <div class="row">
          <div class="row-sub">${this.t(
            "声明：本项目为非官方粉丝复刻作品，所有 Grand Theft Auto 商标与电台素材版权归 Rockstar Games 所有，本软件不含受版权保护的游戏音频。",
            "Disclaimer: Unofficial fan project, not affiliated with Rockstar Games. Contains no copyrighted game audio files."
          )}</div>
        </div>
      </div>
    `;
    pane.querySelectorAll(".btn-link").forEach((b) => {
      b.onclick = () => postHost({ type: "open-external", url: b.dataset.url });
    });
  }
}

new SettingsWindow().init();
