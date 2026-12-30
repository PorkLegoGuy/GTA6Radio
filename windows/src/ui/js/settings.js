import { loadMultiGameCatalog, mergeCatalogWithCustomStations, compactGameTitle, formatBytes, formatKeycapLabel, formatTime } from "./catalog.js";

import { favoriteCatalog } from "./favorites.js";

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
    this.downloadingStations = new Set();
    this.feedback = "";
    this.remoteFeedback = "";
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
    const prevGameId = this.config?.lastGameID;
    const hadConfig = Boolean(this.config);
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
    if ((!hadConfig || config.lastGameID !== prevGameId || !this.games.some((g) => g.id === this.selectedSourceGameId)) &&
        config && config.lastGameID && this.games.some((g) => g.id === config.lastGameID)) {
      this.selectedSourceGameId = config.lastGameID;
    }
  }

  async savePatch(patch) {
    Object.assign(this.config, patch);
    await fetch("/api/config", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(patch)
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
        } else if (msg.type === "open-desktop") {
          this.tab = "desktop";
          this.recordingField = null;
          this.render();
          $("contentPane").scrollTop = 0;
        } else if (msg.type === "favorites-hotkey") {
          this.favoritesHotkeyOK = msg.ok;
          this._syncFavoriteHotkey();
        } else if (msg.type === "config-sync" && msg.config) {
          this._captureCustomDraftInputs();
          const prevGameId = this.config?.lastGameID;
          this.config = msg.config;
          if (this.baseCatalog) {
            this.games = mergeCatalogWithCustomStations(this.baseCatalog, this.config).games || [];
          }
          if ((msg.config.lastGameID && msg.config.lastGameID !== prevGameId && this.games.some((g) => g.id === msg.config.lastGameID)) ||
              !this.games.some((g) => g.id === this.selectedSourceGameId)) {
            this.selectedSourceGameId = msg.config.lastGameID || "vi";
          }
          this.render();
        } else if (msg.type === "downloading-state" && Array.isArray(msg.stationIds)) {
          this.downloadingStations = new Set(msg.stationIds);
          if (this.tab === "sources") this.render();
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
          if (msg.reordered) this._captureCustomDraftInputs();
          else this.csDraft = { id: "", name: "", frequency: "108.0 FM", folderPath: "", logoPath: "", shuffle: true };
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
        } else if (msg.type === "remote-sync-status") {
          this.remoteFeedback = msg.message || "";
          if (this.tab === "sources") this.render();
        } else if (msg.type === "cache-updated") {
          if (msg.stationId) this.downloadingStations.delete(msg.stationId);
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
      this._captureCustomDraftInputs();
      $("contentPane").scrollTop = 0;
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

    // Native Windows Explorer drag-and-drop support (passes FileSystem handles via WebView2 postMessageWithAdditionalObjects)
    document.addEventListener("dragover", (e) => {
      e.preventDefault();
      const dz = e.target && e.target.closest ? e.target.closest(".drop-zone") : null;
      document.querySelectorAll(".drop-zone.drag-over").forEach((el) => {
        if (el !== dz) el.classList.remove("drag-over");
      });
      if (dz) dz.classList.add("drag-over");
    });
    document.addEventListener("dragleave", (e) => {
      if (!e.relatedTarget) {
        document.querySelectorAll(".drop-zone.drag-over").forEach((el) => el.classList.remove("drag-over"));
      }
    });
    document.addEventListener("drop", (e) => {
      e.preventDefault();
      document.querySelectorAll(".drop-zone.drag-over").forEach((el) => el.classList.remove("drag-over"));
      if (!e.dataTransfer || !e.dataTransfer.files || e.dataTransfer.files.length === 0) return;
      const targetMode = this.tab === "custom" ? "custom" : "pack";
      if (targetMode === "custom") this._captureCustomDraftInputs();
      else if (this.tab !== "sources") this.tab = "sources";

      if (window.chrome && window.chrome.webview && typeof window.chrome.webview.postMessageWithAdditionalObjects === "function") {
        const files = Array.from(e.dataTransfer.files);
        window.chrome.webview.postMessageWithAdditionalObjects(targetMode, files);
      }
    });
  }

  render() {
    if (!this.config) return;
    $("navGeneral").textContent = this.t("常规与外观", "General");
    $("navDesktop").textContent = this.t("桌面与游戏", "Desktop & gaming");
    $("navCustom").textContent = this.t("自建电台", "Self Radio");
    $("navSources").textContent = this.t("音源与缓存", "Sources & Cache");
    $("navKeys").textContent = this.t("快捷键", "Shortcuts");
    $("navAbout").textContent = this.t("关于", "About");
    $("btnQuit").textContent = this.t("退出程序", "Quit");

    $("sbNav").querySelectorAll(".nav-item").forEach((b) => {
      b.classList.toggle("active", b.dataset.tab === this.tab);
    });

    const pane = $("contentPane");
    if (this.tab === "general") this._renderGeneral(pane);
    else if (this.tab === "desktop") this._renderDesktop(pane);
    else if (this.tab === "custom") this._renderCustomStations(pane);
    else if (this.tab === "sources") this._renderSources(pane);
    else if (this.tab === "keys") this._renderKeys(pane);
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

    const rowsHtml = list.map((cs, idx) => {
      const lib = scanMap[cs.id];
      const trackCount = lib
        ? ((lib.tracks?.length || 0) + (lib.djClips?.length || 0) + (lib.ads?.length || 0) + (lib.idents?.length || 0) + (lib.news?.length || 0) + (lib.continuous ? 1 : 0))
        : 0;
      const logoUrl = cs.logoPath
        ? `/api/custom-logo?id=${encodeURIComponent(cs.id)}&v=${encodeURIComponent(cs.logoPath)}`
        : "/assets/brand-mark-cutout.png";
      const escId = String(cs.id).replace(/"/g, "&quot;");
      const escDir = String(cs.folderPath || "").replace(/"/g, "&quot;");
      const canUp = idx > 0;
      const canDown = idx < list.length - 1;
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
          <div style="display:flex;gap:5px;flex-shrink:0;align-items:center;">
            <button class="btn primary cs-btn-play" data-id="${escId}">${this.t("▶ 试听", "▶ Play")}</button>
            ${list.length > 1 ? `
              <button class="btn icon-btn cs-btn-move" data-id="${escId}" data-delta="-1" ${canUp ? "" : "disabled"} title="${this.t("上移", "Move Up")}">↑</button>
              <button class="btn icon-btn cs-btn-move" data-id="${escId}" data-delta="1" ${canDown ? "" : "disabled"} title="${this.t("下移", "Move Down")}">↓</button>
            ` : ""}
            <button class="btn cs-btn-edit" data-id="${escId}">${this.t("编辑", "Edit")}</button>
            <button class="btn cs-btn-open" data-dir="${escDir}">${this.t("目录", "Folder")}</button>
            <button class="btn danger cs-btn-del" data-id="${escId}">${this.t("删除", "Delete")}</button>
          </div>
        </div>
      `;
    }).join("");

    pane.innerHTML = `
      <h2>${this.t("自建本地电台 (Self Radio)", "Custom Local Stations (Self Radio)")}</h2>
      <div class="group drop-zone">
        <div class="cs-editor">
          <div id="btnPickCsLogo" class="cs-logo-picker" title="${this.t("点击选择或直接拖入台标图片", "Click or drop station logo image")}">
            <img src="${logoPreviewSrc}" alt="Logo" />
            <div class="cs-logo-hint">${d.logoPath ? this.t("已选台标", "Logo Set") : this.t("选择台标", "Pick Logo")}</div>
          </div>

          <div class="cs-fields">
            <div class="cs-field-row">
              <input id="inpCsName" class="input" value="${(d.name || "").replace(/"/g, "&quot;")}" placeholder="${this.t("电台名称，例如：个人精选 FM", "Station Name, e.g. Self Radio")}" />
              <input id="inpCsFreq" class="input" style="max-width:118px;flex:0 0 118px;" value="${(d.frequency || "108.0 FM").replace(/"/g, "&quot;")}" placeholder="108.0 FM" />
            </div>
            <div class="cs-field-row">
              <input id="inpCsFolder" class="input" value="${(d.folderPath || "").replace(/"/g, "&quot;")}" placeholder="${this.t("音频文件夹路径（支持直接拖入音乐文件夹或封面图）", "Audio folder path (or drag & drop folder/logo here)")}" />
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

    pane.querySelectorAll(".cs-btn-play").forEach((b) => {
      b.onclick = () => postHost({ type: "tune-station", stationId: b.dataset.id });
    });
    pane.querySelectorAll(".cs-btn-move").forEach((b) => {
      b.onclick = () => postHost({ type: "move-custom-station", id: b.dataset.id, delta: Number(b.dataset.delta) });
    });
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

  _renderDesktop(pane) {
    const c = this.config;
    const t = (zh, en) => this.t(zh, en);
    const toggle = (field, label, details = "") => `
      <div class="row">
        <div><label class="row-label" for="${field}">${label}</label><div class="row-sub">${details}</div></div>
        <label class="switch"><input id="${field}" type="checkbox" ${c[field] ? "checked" : ""}><span></span></label>
      </div>`;
    const { stations, favorites } = favoriteCatalog(this.games, c.favoriteStationIDs);
    const ids = favorites.map(x => x.station.id);
    const size = c.favoritesPerPage || 12;
    const opacity = c.miniOpacity || 96;
    const scroll = pane.scrollTop;
    const searchActive = document.activeElement?.id === "favSearch";
    pane.innerHTML = `
      <h2>${t("桌面与游戏", "Desktop & gaming")}</h2>
      <div class="group desktop-options">
        ${toggle("miniPlayerEnabled", t("迷你播放器", "Mini player"), t("主界面收起后显示。拖动可定位，双击打开主界面，右键打开设置。", "Drag to move, double-click to open the radio, or right-click for settings."))}
        ${toggle("favoritesWheelEnabled", t("跨作品收藏轮盘", "Favorites wheel"), t("汇集各代作品和自建电台的星标收藏。关闭轮盘会保留收藏。", "Use starred stations from every game and Self Radio. Turning this off keeps your favorites."))}
        ${toggle("gameModeEnabled", t("游戏免打扰模式", "Game mode"), t("快捷键在后台切台、切作品或换样式，暂停顶部悬停呼出。同屏全屏时隐藏小窗，仍可手动呼出主界面和收藏轮盘。", "Switch stations, games or styles quietly. Top-edge hover is paused and the mini player hides on a fullscreen display. You can still open either view manually."))}
      </div>
      ${c.miniPlayerEnabled ? `
        <div class="group-title">${t("迷你播放器", "Mini player")}</div>
        <div class="group desktop-options">
          <div class="row"><label class="row-label" for="miniLayout">${t("布局", "Layout")}</label>
            <select class="select" id="miniLayout"><option value="bar">${t("横条", "Bar")}</option><option value="album" ${c.miniAlbumLayout ? "selected" : ""}>${t("封面", "Cover")}</option></select></div>
          <div class="row"><label class="row-label" for="miniOpacity">${t("不透明度", "Opacity")}</label>
            <input type="range" class="range" min="35" max="100" id="miniOpacity" value="${opacity}"><output class="row-label" id="miniPct">${opacity}%</output></div>
          ${toggle("miniAlwaysOnTop", t("始终置顶", "Always on top"))}
          ${toggle("miniLocked", t("锁定位置", "Lock position"))}
          ${toggle("miniClickThrough", t("鼠标穿透", "Click through"), t("所有点击都会传给下方窗口。可从系统托盘打开设置并关闭穿透。", "Clicks pass to the window underneath. Open settings from the tray to turn this off."))}
          <div class="row"><button id="miniReset" class="btn">${t("重置小窗位置", "Reset position")}</button></div>
        </div>` : ""}
      ${c.favoritesWheelEnabled ? `
        <div class="group-title">${t("收藏轮盘", "Favorites wheel")} · ${ids.length}</div>
        <div class="group">
          <div class="row"><div><div id="favKey" class="row-label"></div>
            <div class="row-sub" id="favWarning" role="status"></div></div>
            <button class="btn" id="favOpen">${t("打开轮盘", "Open wheel")}</button></div>
          <div class="row"><label class="row-label" for="favoritesPerPage">${t("每页台数", "Stations per page")}</label>
            <select class="select" id="favoritesPerPage">${[8,12,16].map(n => `<option ${n === size ? "selected" : ""}>${n}</option>`).join("")}</select></div>
          <div class="row fav-picker">
            <input class="input" type="search" id="favSearch" placeholder="${t("搜索作品或电台", "Search games or stations")}">
            <select class="select" id="favChoices" aria-label="${t("可添加的电台", "Available stations")}"></select>
            <button id="favAdd" class="btn primary">${t("添加", "Add")}</button>
          </div>
          <div id="favRows"></div>
        </div>` : ""}`;
    pane.querySelectorAll(".desktop-options input[type=checkbox]").forEach(input => {
      input.onchange = () => this.savePatch({ [input.id]: input.checked });
    });
    if (c.miniPlayerEnabled) {
      $("miniLayout").onchange = e => this.savePatch({ miniAlbumLayout: e.target.value === "album" });
      $("miniOpacity").oninput = e => { $("miniPct").value = e.target.value + "%"; };
      $("miniOpacity").onchange = e => this.savePatch({ miniOpacity: Number(e.target.value) });
      $("miniReset").onclick = () => postHost({ type: "mini-reset" });
    }
    if (!c.favoritesWheelEnabled) return;
    $("favKey").textContent = c.hotkeyFavorites || "Alt+Shift+R";
    this._syncFavoriteHotkey();
    $("favOpen").onclick = () => postHost({ type: "open-favorites" });
    $("favoritesPerPage").onchange = e => this.savePatch({ favoritesPerPage: Number(e.target.value) });
    const name = s => (this.zh && s.zhName) || s.name;
    const search = $("favSearch"), choices = $("favChoices");
    search.value = this.favoriteSearch || "";
    search.oninput = () => {
      this.favoriteSearch = search.value;
      const query = search.value.toLowerCase().trim();
      choices.replaceChildren();
      for (const [id, {station, game}] of stations) {
        if (ids.includes(id)) continue;
        const label = compactGameTitle(game, this.zh) + " · " + name(station);
        const terms = [label, station.name, station.zhName, game.title, game.chineseTitle, station.frequency];
        if (!terms.join(" ").toLowerCase().includes(query)) continue;
        choices.add(new Option(label, id));
      }
      $("favAdd").disabled = !choices.length;
      if (!choices.length) choices.add(new Option(t("无可添加的电台", "No matches"), ""));
      if (this.favoriteChoice && [...choices.options].some(o => o.value === this.favoriteChoice)) choices.value = this.favoriteChoice;
    };
    choices.onchange = () => { this.favoriteChoice = choices.value; };
    search.oninput();
    const save = next => this.savePatch({ favoriteStationIDs: next });
    $("favAdd").onclick = () => { if (choices.value) save([...ids, choices.value]); };
    favorites.forEach(({station, game}, index) => {
      const row = document.createElement("div");
      row.className = "row fav-row";
      row.innerHTML = `<span class="row-sub">${index + 1}</span><img alt=""><div class="fav-label"><div class="row-label"></div><div class="row-sub"></div></div>`;
      row.querySelector("img").src = station.logoUrl;
      row.querySelector(".row-label").textContent = name(station);
      row.querySelector(".fav-label .row-sub").textContent = compactGameTitle(game, this.zh) + " · " + station.frequency;
      for (const [delta, label, tip] of [[-1, "↑", t("上移", "Move up")], [1, "↓", t("下移", "Move down")], [0, "×", t("移除收藏", "Remove")]]) {
        const button = document.createElement("button");
        button.className = "btn";
        button.title = tip;
        button.setAttribute("aria-label", tip + " · " + name(station));
        button.textContent = label;
        button.disabled = index + delta < 0 || index + delta >= ids.length;
        button.onclick = () => {
          const next = ids.slice();
          next.splice(index, 1);
          if (delta) next.splice(index + delta, 0, station.id);
          save(next);
        };
        row.appendChild(button);
      }
      $("favRows").appendChild(row);
    });
    if (searchActive) { search.focus({preventScroll:true}); search.setSelectionRange(search.value.length, search.value.length); }
    pane.scrollTop = scroll;
  }

  _syncFavoriteHotkey() {
    const hint = $("favWarning");
    if (!hint) return;
    hint.classList.toggle("key-error", this.favoritesHotkeyOK === false);
    hint.textContent = this.favoritesHotkeyOK === false
      ? this.t("快捷键被占用或无效，请在「快捷键」中修改。", "Shortcut unavailable. Change it in Shortcuts.")
      : this.t("可在「快捷键」中修改。", "Change this in Shortcuts.");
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
      <div style="display:flex;align-items:center;justify-content:space-between;margin-bottom:14px;">
        <h2 style="margin:0;">${this.t("快捷键", "Keyboard Shortcuts")}</h2>
        <button id="btnResetKeys" class="btn">${this.t("恢复默认快捷键", "Reset Defaults")}</button>
      </div>
      <div class="group-title">${this.t("全局快捷键（任意窗口生效）", "Global Hotkeys")}</div>
      <div class="group">
        ${row("hotkeyToggleHud", this.t("呼出 / 隐藏电台", "Show / Hide Radio HUD"), "", false)}
        ${row("hotkeyFavorites", this.t("跨作品收藏轮盘", "Favorites wheel"), this.t("在「桌面与游戏」中开启后生效", "Enable in Desktop & gaming"), false)}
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

    $("btnResetKeys").onclick = () => {
      this.recordingField = null;
      this.savePatch({
        hotkeyToggleHud: "Alt+R",
        hotkeyFavorites: "Alt+Shift+R",
        hotkeyPrevStation: "Alt+Left",
        hotkeyNextStation: "Alt+Right",
        hotkeyPrevGame: "Alt+Up",
        hotkeyNextGame: "Alt+Down",
        hotkeyPlayPause: "Alt+P",
        hotkeySwitchStyle: "Alt+M",
        hudPrevKey: "ArrowLeft",
        hudNextKey: "ArrowRight"
      });
    };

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
    const scan = this.library || { folderSummaries: [], totalLocalFiles: 0, localStations: {}, cachedStations: {}, totalCacheBytes: 0 };
    const activeGame = this.games.find((g) => g.id === this.selectedSourceGameId) || this.games[this.games.length - 1] || { id: "vi", shortTitle: "GTA VI", stations: [] };
    const gameStations = activeGame.stations || [];
    const importedCount = Array.isArray(c.importedFiles) ? c.importedFiles.length : 0;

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

    const importedRowHtml = importedCount > 0 ? `
      <div class="folder-row">
        <div>
          <div class="folder-path">${this.t(`单独导入的音频文件 (${importedCount} 个)`, `Individually Imported Files (${importedCount})`)}</div>
        </div>
        <button id="btnClearImportedFiles" class="btn danger">${this.t("清空", "Clear")}</button>
      </div>
    ` : "";

    const gameOptions = this.games.map((g) => `<option value="${g.id}" ${g.id === activeGame.id ? "selected" : ""}>${compactGameTitle(g, this.zh)} (${g.stations.length})</option>`).join("");

    const stRows = gameStations.map((st) => {
      const hasLocal = Boolean(scan.localStations && scan.localStations[st.id]);
      const hasCache = Boolean(scan.cachedStations && scan.cachedStations[st.id]);
      const isDownloading = this.downloadingStations.has(st.id);
      const isCurrent = c.lastStationID === st.id;
      const statusText = isDownloading
        ? this.t("下载中…", "Caching…")
        : (hasLocal
            ? this.t("本地", "Local")
            : (hasCache ? this.t("缓存", "Cached") : (c.useGTAMusicFunSource || c.useCustomRemoteSource ? this.t("在线", "Stream") : this.t("演示", "Demo"))));

      let action = `<span class="tag">${statusText}</span>`;
      if (isDownloading) {
        action = `<button class="btn" disabled style="padding:3px 8px;font-size:11px;">…</button>`;
      } else if (!hasLocal && !hasCache && !st.isCustomStation && (c.useGTAMusicFunSource || c.useCustomRemoteSource)) {
        action = `<button class="btn btn-cache" data-sid="${st.id}" style="padding:3px 8px;font-size:11px;">${this.t("缓存", "Cache")}</button>`;
      } else if (hasCache && !hasLocal) {
        action = `<button class="btn danger btn-clear" data-sid="${st.id}" style="padding:3px 8px;font-size:11px;">${this.t("清除", "Clear")}</button>`;
      }
      return `
        <div class="st-item playable${isCurrent ? " playing" : ""}" data-sid="${st.id}" title="${this.t("点击调频收听该电台", "Click to tune into this station")}">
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

      <div class="group-title">${this.t(`本地数据包（最高优先级 · 已就绪 ${scan.totalLocalFiles || 0} 个音频文件）`, `Local Audio Pack (Highest Priority · ${scan.totalLocalFiles || 0} local files)`)}</div>
      <div class="group drop-zone">
        <div class="actions-bar">
          <button id="btnPickDir" class="btn primary">${this.t("选择文件夹", "Select Folder")}</button>
          <button id="btnPickFiles" class="btn">${this.t("添加音频文件", "Add Audio Files")}</button>
          <button id="btnRescan" class="btn">${this.t("重新扫描", "Rescan")}</button>
          <button id="btnOpenDefault" class="btn">${this.t("默认目录", "Default Folder")}</button>
        </div>
        <div style="display:flex;gap:8px;padding-bottom:8px;">
          <input id="inpPath" class="input" placeholder="${this.t("粘贴或直接拖入电台数据包目录，例如 D:\\Downloads\\radio", "Paste or drag & drop radio pack folder, e.g. D:\\Downloads\\radio")}" />
          <button id="btnAddPath" class="btn">${this.t("添加", "Add")}</button>
        </div>
        <div class="rule-box">
          <div>${this.t("格式与规则：", "Layout: ")}<code>&lt;根目录&gt;/&lt;电台名称&gt;/&lt;.ogg / .m4a / .mp3 / .flac / .wav&gt;</code> · <code>DJ &amp; Idents</code> ${this.t("自动分类为 DJ/台呼/广告，播客目录自动归入随选收听。", "maps to DJ/idents/ads; podcast folders map to On Demand.")}</div>
        </div>
        ${this.feedback ? `<div class="notice" style="margin-bottom:8px;">${this.feedback}</div>` : ""}
        ${foldersHtml || importedRowHtml ? `${foldersHtml}${importedRowHtml}` : `<div class="row" style="padding-top:4px;"><div class="row-sub">${this.t("未挂载本地数据包（可点击上方按钮或直接把文件夹拖入此处）", "No local pack mounted (select above or drag & drop folders here)")}</div></div>`}
      </div>

      <div class="group-title">${this.t("在线音源与离线缓存", "Online Sources & Offline Cache")}</div>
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
        ${this.remoteFeedback ? `<div class="notice" style="margin-bottom:6px;">${this.remoteFeedback}</div>` : ""}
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
        <span>${this.t(`${compactGameTitle(activeGame, this.zh)} 电台状态 (${gameStations.length} 台 · 点击卡片可直接试听)`, `${compactGameTitle(activeGame, false)} Stations (${gameStations.length} · Click card to tune)`)}</span>
        <select id="selSourceGame" class="select">${gameOptions}</select>
      </div>
      <div class="group">
        <div class="station-grid">${stRows}</div>
      </div>
    `;

    // Local Pack handlers
    $("btnPickDir").onclick = () => postHost({ type: "pick-pack-folder" });
    $("btnPickFiles").onclick = () => postHost({ type: "pick-audio-files" });
    $("btnOpenDefault").onclick = () => postHost({ type: "open-folder", path: "" });
    $("btnRescan").onclick = async () => {
      this.library = await fetch("/api/rescan", { method: "POST" }).then((r) => r.json());
      this.feedback = this.t(`扫描完成，共 ${this.library.totalLocalFiles} 个文件`, `Scanned ${this.library.totalLocalFiles} file(s)`);
      this.render();
    };
    const addTypedPath = () => {
      const p = $("inpPath").value.trim();
      if (p) postHost({ type: "add-pack-folder-path", path: p });
    };
    $("btnAddPath").onclick = addTypedPath;
    $("inpPath").onkeydown = (e) => { if (e.key === "Enter") addTypedPath(); };
    if ($("btnClearImportedFiles")) {
      $("btnClearImportedFiles").onclick = () => postHost({ type: "remove-imported-files" });
    }
    pane.querySelectorAll(".btn-open").forEach((b) => {
      b.onclick = () => postHost({ type: "open-folder", path: b.dataset.path });
    });
    pane.querySelectorAll(".btn-rm").forEach((b) => {
      b.onclick = () => postHost({ type: "remove-pack-folder", path: b.dataset.path });
    });

    // Online Sources & Station Grid handlers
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
    const saveRemoteUrl = async () => {
      const url = $("inpRemote").value.trim();
      this.remoteFeedback = url ? this.t("正在同步远端音源…", "Syncing remote source…") : "";
      const needsSync = url === c.remoteManifestOrBaseURL && c.useCustomRemoteSource;
      await this.savePatch({ remoteManifestOrBaseURL: url, useCustomRemoteSource: Boolean(url), useGTAMusicFunSource: url ? false : c.useGTAMusicFunSource });
      if (url && (needsSync || !url.toLowerCase().endsWith(".json"))) postHost({ type: "sync-remote" });
    };
    $("btnSaveRemote").onclick = saveRemoteUrl;
    $("inpRemote").onkeydown = (e) => { if (e.key === "Enter") saveRemoteUrl(); };
    $("chkAutoCache").onchange = (e) => this.savePatch({ autoCacheEnabled: e.target.checked });
    if ($("btnClearAll")) {
      $("btnClearAll").onclick = async () => {
        this.library = await fetch("/api/cache/clear", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ stationId: "" }) }).then((r) => r.json());
        this.render();
      };
    }
    pane.querySelectorAll(".btn-cache").forEach((b) => {
      b.onclick = (e) => {
        e.stopPropagation();
        this.downloadingStations.add(b.dataset.sid);
        this.render();
        postHost({ type: "cache-station", stationId: b.dataset.sid });
      };
    });
    pane.querySelectorAll(".btn-clear").forEach((b) => {
      b.onclick = async (e) => {
        e.stopPropagation();
        this.library = await fetch("/api/cache/clear", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ stationId: b.dataset.sid }) }).then((r) => r.json());
        this.render();
      };
    });
    pane.querySelectorAll(".st-item.playable").forEach((card) => {
      card.onclick = (e) => {
        if (e.target.closest("button")) return;
        postHost({ type: "tune-station", stationId: card.dataset.sid });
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
            <div class="row-sub">v1.0.19 (Build 24) · by PorkLegoGuy${archLabel}</div>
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
