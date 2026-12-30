import {
  BUILT_IN_EPISODES,
  loadMultiGameCatalog,
  mergeCatalogWithCustomStations,
  compactGameTitle,
  formatKeycapLabel,
  formatTime
} from "./catalog.js";
import { stepStationIndex } from "./timeline.js";
import { FavoriteWheel } from "./favorites.js";
import { RadioAudioController } from "./audioEngine.js";

const $ = (id) => document.getElementById(id);

function postHost(msg) {
  if (window.chrome && window.chrome.webview) {
    window.chrome.webview.postMessage(JSON.stringify(msg));
  }
}

class ViceRadioHud {
  constructor() {
    this.favWheel = new FavoriteWheel(this, postHost);
    this.baseCatalog = null;
    this.games = [];
    this.config = null;
    this.controller = null;

    this.hudTier = "liveRadio"; // favorites | liveRadio | onDemand
    this.hudVisible = false;
    this.disclaimerVisible = false;
    this.sleepMenuOpen = false;
    this._seekingEpisode = false;
    this._seekingCustom = false;
    this._dirtyWhileHidden = false;
    this._lastActivityPing = 0;
    this._dialRect = null;
    this._wheelRafPending = false;
    this._lastWheelEvt = null;
    this._dockRect = null;
    this._dockRafPending = false;
    this._lastDockX = null;
    this._dockHoverIdx = null;
    this.hoveredWheelIdx = null;
    this.lastFlashCount = 0;
    this.volToastTimer = null;
  }

  get stations() {
    return this.controller ? this.controller.stations : [];
  }

  get currentGame() {
    return this.controller ? this.controller.currentGame : this.games[0];
  }

  get zh() {
    return (this.config?.language || "zh") === "zh";
  }

  t(zhText, enText) {
    return this.zh ? zhText : enText;
  }

  stationDisplayName(st) {
    if (!st) return "";
    return this.zh ? (st.zhName || st.name) : st.name;
  }

  get currentStripItems() {
    const game = this.currentGame;
    if (this.hudTier === "onDemand" && game && game.hasOnDemand) {
      return this.controller.allEpisodes().map((ep) => ({
        isEpisode: true,
        id: ep.id,
        name: ep.showName,
        title: ep.title,
        artist: ep.host,
        logoUrl: `/assets/StationLogos/${ep.artworkName || "gta-vi-badge"}.png`,
        raw: ep
      }));
    }
    if (this.hudTier === "favorites") {
      const favs = new Set(this.config.favoriteStationIDs || []);
      const filtered = this.stations.filter((s) => favs.has(s.id));
      const list = filtered.length > 0 ? filtered : this.stations;
      return list.map((s) => ({ isEpisode: false, id: s.id, name: this.stationDisplayName(s), logoUrl: s.logoUrl, raw: s }));
    }
    return this.stations.map((s) => ({ isEpisode: false, id: s.id, name: this.stationDisplayName(s), logoUrl: s.logoUrl, raw: s }));
  }

  get wheelSlots() {
    // GTA VI: 23 live stations + 7 podcasts = 30 slots; other 11 GTA eras: all live stations for that era.
    const liveSlots = this.stations.map((s) => ({
      isEpisode: false,
      id: s.id,
      station: s,
      episode: null,
      logoUrl: s.logoUrl,
      displayName: this.stationDisplayName(s)
    }));
    const game = this.currentGame;
    if (!game || !game.hasOnDemand) {
      return liveSlots;
    }
    const allEps = this.controller ? this.controller.allEpisodes() : BUILT_IN_EPISODES;
    const podcastSlots = BUILT_IN_EPISODES.map((builtIn) => {
      const matched = allEps.find((e) => e.id === builtIn.id || e.artworkName === builtIn.artworkName) || builtIn;
      return {
        isEpisode: true,
        id: `pod:${matched.id}`,
        station: null,
        episode: matched,
        logoUrl: `/assets/StationLogos/${matched.artworkName || builtIn.artworkName || "gta-vi-badge"}.png`,
        displayName: matched.showName
      };
    });
    return [...liveSlots, ...podcastSlots];
  }

  async init() {
    this._bindHostMessages();
    const [baseCatalog, config, library] = await Promise.all([
      loadMultiGameCatalog(),
      fetch("/api/config").then((r) => r.json()),
      fetch("/api/library").then((r) => r.json())
    ]);

    this.baseCatalog = baseCatalog;
    this.config = config;
    const merged = mergeCatalogWithCustomStations(baseCatalog, config);
    this.games = merged.games;
    this.controller = new RadioAudioController(merged, config, () => this.render());
    this.controller.applyScanResult(library);

    if (config.useCustomRemoteSource && config.remoteManifestOrBaseURL && config.remoteManifestOrBaseURL.toLowerCase().endsWith(".json")) {
      this.controller.syncCustomRemoteSource();
    }

    this._bindInteractions();
    if (!this.config.disclaimerAccepted) {
      this._showDisclaimerModal();
    }
    this.render(true);
    postHost({ type: "ui-ready" });

    if (this.config.disclaimerAccepted) {
      this._triggerAutoPlayIfEnabled();
    }
  }

  _triggerAutoPlayIfEnabled() {
    if (this.config && this.config.autoPlayOnLaunch) {
      setTimeout(() => {
        if (!this.controller.isPlaying) {
          this.controller.tuneToStation(this.controller.currentStation, false);
        }
      }, 360);
    }
  }

  _showDisclaimerModal() {
    this.disclaimerVisible = true;
    const zh = this.zh;
    $("disclaimerTitle").textContent = zh ? "非官方粉丝项目" : "Unofficial fan project";
    $("disclaimerBody").textContent = zh
      ? "本客户端为免费、非商业开源粉丝项目，与 Rockstar Games 或 Take-Two Interactive 无任何官方关联或背书。Grand Theft Auto 及所有相关名称、徽标与美术作品均归其各自权利人所有。所有音乐、电台录音与美术素材均归其版权方所有，仅用于非商业粉丝交流目的，部分电台台标为粉丝自制。如有版权方提出下架要求，我们将第一时间配合移除。"
      : "This client is a free, non-commercial open-source fan project and is not affiliated with or endorsed by Rockstar Games or Take-Two Interactive. Grand Theft Auto and all related names, logos and artwork are trademarks of their owners. All music, station recordings and artwork belong to their respective rights holders and are used here for non-commercial fan purposes. Some station logos are fan-made. Any takedown request from rights holders will be complied with promptly.";
    $("btnAcceptDisclaimer").textContent = zh ? "我知道了" : "Got it";

    $("app").classList.add("is-disclaimer");
    $("disclaimerOverlay").classList.remove("hidden");
    setTimeout(() => {
      try { $("btnAcceptDisclaimer").focus(); } catch { }
    }, 30);
  }

  _acceptDisclaimer() {
    if (!this.disclaimerVisible) return;
    this.disclaimerVisible = false;
    this.config.disclaimerAccepted = true;
    $("disclaimerOverlay").classList.add("hidden");
    $("app").classList.remove("is-disclaimer");
    postHost({ type: "accept-disclaimer" });
    this.render(true);
    setTimeout(() => this._centerCarousel(), 30);
    this._triggerAutoPlayIfEnabled();
  }

  async saveConfigPatch(patch) {
    Object.assign(this.config, patch);
    this.controller._applyAgcSetting();
    try {
      await fetch("/api/config", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(patch)
      });
    } catch { }
    this.render();
  }

  _bindHostMessages() {
    if (window.chrome && window.chrome.webview) {
      window.chrome.webview.addEventListener("message", (ev) => {
        try {
          const msg = typeof ev.data === "string" ? JSON.parse(ev.data) : ev.data;
          this._handleHostMessage(msg);
        } catch { }
      });
    }
    window.addEventListener("vice-step-station", (e) => this.stepActive(e.detail || 1));
  }

  _handleHostMessage(msg) {
    if (!msg || !msg.type) return;
    if (msg.type === "show-disclaimer") {
      this._showDisclaimerModal();
    } else if (msg.type === "hud-visibility") {
      this.hudVisible = Boolean(msg.visible);
      $("app").classList.toggle("is-hidden", !this.hudVisible);
      if (this.hudVisible) {
        this.hoveredWheelIdx = null;
        this._dialRect = null;
        this._dockRect = null;
        this._dockHoverIdx = null;
        this._setSleepMenuOpen(false);
        this._dirtyWhileHidden = false;
        this.render(true);
        setTimeout(() => this._centerCarousel(), 30);
      } else {
        this._dialRect = null;
        this._dockRect = null;
        this._dockHoverIdx = null;
        this._setSleepMenuOpen(false);
        this.favWheel.close();
        this._applyDockCurve(null);
        postHost({ type: "pointer-on-hud", active: false });
      }
    } else if (msg.type === "request-hud-state") {
      this.controller.miniArtKey = null;
      this.controller._updateMediaSession();
      this.controller._broadcastSleepTimer();
      postHost({ type: "downloading-state", stationIds: Array.from(this.controller.downloadingStations || []) });
    } else if (msg.type === "commit-on-release") {
      // In GTA V wheel hold-to-show mode: releasing hotkey tunes to the currently hovered station or podcast (1:1 game feel!)
      if (this.config.displayMode === "gta5" && this.hoveredWheelIdx != null) {
        const slot = this.wheelSlots[this.hoveredWheelIdx];
        if (slot) this._selectWheelSlot(slot, false);
      }
    } else if (msg.type === "host-action") {
      if (msg.action === "favorites-wheel") this.favWheel.open();
      else if (msg.action === "mini-next" || msg.action === "mini-prev") {
        const delta = msg.action === "mini-next" ? 1 : -1;
        if (this.controller.activeTier === "onDemand") this.controller.stepEpisode(delta);
        else if (this.controller.isCustomStationControllable) this.controller.stepCustomTrack(delta);
        else this.stepActive(delta);
      } else if (msg.action === "next-station") this.stepActive(1);
      else if (msg.action === "prev-station") this.stepActive(-1);
      else if (msg.action === "toggle-play") this.controller.togglePlayPause();
      else if (msg.action === "next-game") this._stepGameFromHotkey(1);
      else if (msg.action === "prev-game") this._stepGameFromHotkey(-1);
    } else if (msg.type === "config-sync" && msg.config) {
      const prevCadence = this.config?.djCadence;
      const prevR2 = this.config?.useGTAMusicFunSource;
      const prevCustom = this.config?.useCustomRemoteSource;
      const prevUrl = this.config?.remoteManifestOrBaseURL;
      const prevCustomStations = JSON.stringify(this.config?.customStations || []);
      const nextCustomStations = JSON.stringify(msg.config?.customStations || []);
      const prevLang = this.config?.language;

      this.config = msg.config;
      this.controller.config = msg.config;
      if (prevCustomStations !== nextCustomStations || prevLang !== msg.config.language) {
        const merged = mergeCatalogWithCustomStations(this.baseCatalog, this.config);
        this.games = merged.games;
        this.controller.applyCatalog(merged);
        const bar = $("gameDockBar");
        if (bar) bar.dataset.key = "";
      }
      this.favWheel.refresh();
      this.controller._updateMediaSession();
      this.controller._applyAgcSetting();
      this.controller._syncTimers();
      this.controller.setVolume(msg.config.volume);

      if (prevR2 !== msg.config.useGTAMusicFunSource || prevCustom !== msg.config.useCustomRemoteSource || prevUrl !== msg.config.remoteManifestOrBaseURL) {
        this.controller.remoteSyncSequence++;
        this.controller.remoteManifest = null;
        this.controller.rebuildLibraries();
        if (msg.config.useCustomRemoteSource && msg.config.remoteManifestOrBaseURL && msg.config.remoteManifestOrBaseURL.toLowerCase().endsWith(".json")) {
          this.controller.syncCustomRemoteSource();
        }
      }
      if (prevCadence !== msg.config.djCadence && this.controller.isPlaying && this.controller.activeTier === "liveRadio") {
        this.controller.tuneToStation(this.controller.currentStation, false);
      }
      this.render();
    } else if (msg.type === "set-volume") {
      this.controller.setVolume(msg.volume);
    } else if (msg.type === "set-sleep-timer") {
      this.controller.setSleepTimer(msg.minutes);
    } else if (msg.type === "sync-remote") {
      this.controller.syncCustomRemoteSource();
    } else if (msg.type === "tune-station" && msg.stationId) {
      const target = this.controller.allStations.find((s) => s.id === msg.stationId);
      if (target) this.tuneFromCatalog(target);
    } else if (msg.type === "cache-station" && msg.stationId) {
      this.controller.downloadStationOffline(msg.stationId);
    } else if (msg.type === "pack-rescanned" || msg.type === "custom-stations-updated") {
      if (msg.config) {
        this.config = msg.config;
        this.controller.config = msg.config;
        const merged = mergeCatalogWithCustomStations(this.baseCatalog, this.config);
        this.games = merged.games;
        this.controller.applyCatalog(merged);
        const bar = $("gameDockBar");
        if (bar) bar.dataset.key = "";
      }
      if (msg.library) this.controller.applyScanResult(msg.library);
      this.favWheel.refresh();
      this.controller._updateMediaSession();
      if (msg.savedId) {
        const st = this.controller.allStations.find((s) => s.id === msg.savedId);
        if (st) {
          const customGame = this.games.find((g) => g.id === "custom");
          if (customGame) this.controller.currentGame = customGame;
          this.hudTier = "liveRadio";
          this.controller.tuneToStation(st, true);
        }
      } else if (!msg.reordered && this.controller.isPlaying && this.controller.activeTier === "liveRadio") {
        this.controller.tuneToStation(this.controller.currentStation, false);
      }
      this.render(true);
    } else if (msg.type === "cache-updated") {
      if (msg.stationId) this.controller.downloadingStations.delete(msg.stationId);
      fetch("/api/library").then((r) => r.json()).then((lib) => {
        this.controller.applyScanResult(lib);
        this.render();
      });
    }
  }

  tuneFromCatalog(target) {
    const game = this.games.find(g => g.id === target.gameID);
    if (!game) return;
    const c = this.controller;
    this.hudTier = "liveRadio";
    this.hoveredWheelIdx = null;
    c.currentGame = game;
    if (c.activeTier !== "liveRadio" || c.currentStation?.id !== target.id || !c.isPlaying) {
      c.tuneToStation(target, true);
    }
    this.saveConfigPatch({lastGameID: game.id, lastStationID: target.id,
      lastStationByGame: {...this.config.lastStationByGame, [game.id]:target.id}});
    this.render(true);
    setTimeout(() => this._centerCarousel(), 30);
  }

  _bindInteractions() {
    // Throttled user-activity ping (max ~3/sec instead of 1000Hz raw mousemove IPC!)
    const ping = () => {
      const now = performance.now();
      if (now - this._lastActivityPing < 350) return;
      this._lastActivityPing = now;
      postHost({ type: "user-activity" });
    };
    document.addEventListener("mousemove", ping, { passive: true });
    document.addEventListener("wheel", ping, { passive: true });
    document.addEventListener("mousedown", ping, { passive: true });
    window.addEventListener("resize", () => {
      this._dialRect = null;
      this._dockRect = null;
    }, { passive: true });

    $("btnAcceptDisclaimer").onclick = () => this._acceptDisclaimer();

    // Smart auto-hide: NEVER hide while mouse is over the GTA VI bar, GTA V wheel, or bottom 12-era Dock bar!
    const bindHoverKeepAlive = (el) => {
      if (!el) return;
      el.addEventListener("mouseenter", () => postHost({ type: "pointer-on-hud", active: true }));
      el.addEventListener("mouseleave", () => {
        if (!this.sleepMenuOpen) postHost({ type: "pointer-on-hud", active: false });
      });
    };
    bindHoverKeepAlive($("gta6Hud"));
    bindHoverKeepAlive($("wheelDial"));
    bindHoverKeepAlive($("gameDockBar"));

    // Bottom 12-era Dock continuous Gaussian magnification (rAF-coalesced, 1:1 with MacGameSelectorBar)
    const dockBar = $("gameDockBar");
    const processDockHover = () => {
      this._dockRafPending = false;
      if (!this.hudVisible || this.disclaimerVisible || this._lastDockX == null) return;
      const rect = this._dockRect || (this._dockRect = dockBar.getBoundingClientRect());
      if (!rect || rect.width <= 0 || !this.games.length) return;
      const usableW = Math.max(1, rect.width - 16);
      const slotW = usableW / this.games.length;
      const contIdx = Math.max(0, Math.min(this.games.length - 1, ((this._lastDockX - rect.left - 8) / slotW) - 0.5));
      this._dockHoverIdx = contIdx;
      this._applyDockCurve(contIdx);
    };
    dockBar.addEventListener("mousemove", (e) => {
      if (!this.hudVisible || this.disclaimerVisible) return;
      this._lastDockX = e.clientX;
      if (!this._dockRafPending) {
        this._dockRafPending = true;
        requestAnimationFrame(processDockHover);
      }
    }, { passive: true });
    dockBar.addEventListener("mouseleave", () => {
      this._lastDockX = null;
      this._dockHoverIdx = null;
      this._applyDockCurve(null);
    });

    // HUD Sleep Timer button & custom 1-480 min popover
    $("btnSleepHud").onclick = (e) => {
      e.stopPropagation();
      this._setSleepMenuOpen(!this.sleepMenuOpen);
    };
    $("sleepPopover").addEventListener("click", (e) => {
      e.stopPropagation();
      const opt = e.target.closest(".g6-sleep-opt");
      if (opt) {
        this.controller.setSleepTimer(Number(opt.dataset.mins));
        this._setSleepMenuOpen(false);
      }
    });
    const applyCustomSleep = () => {
      const mins = parseInt($("inpHudSleepMin").value, 10);
      if (Number.isFinite(mins) && mins >= 1 && mins <= 480) {
        this.controller.setSleepTimer(mins);
        $("inpHudSleepMin").value = "";
        this._setSleepMenuOpen(false);
      }
    };
    $("btnHudSleepSet").onclick = (e) => {
      e.stopPropagation();
      applyCustomSleep();
    };
    $("inpHudSleepMin").addEventListener("keydown", (e) => {
      e.stopPropagation();
      if (e.key === "Enter") {
        e.preventDefault();
        applyCustomSleep();
      } else if (e.key === "Escape") {
        e.preventDefault();
        this._setSleepMenuOpen(false);
      }
    });
    $("btnHudSleepCancel").onclick = (e) => {
      e.stopPropagation();
      this.controller.setSleepTimer(0);
      this._setSleepMenuOpen(false);
    };
    document.addEventListener("mousedown", (e) => {
      if (this.sleepMenuOpen && !e.target.closest("#g6SleepWrap")) {
        this._setSleepMenuOpen(false);
      }
    });

    // Click empty blurred backdrop to dismiss HUD smoothly (blocked during first-launch disclaimer)
    $("dismissBackdrop").addEventListener("mousedown", () => {
      if (this.disclaimerVisible) return;
      if (this.sleepMenuOpen) {
        this._setSleepMenuOpen(false);
        return;
      }
      postHost({ type: "hide-hud" });
    });

    // Keyboard controls while HUD is visible (supports Arrow keys + custom user switch keys!)
    document.addEventListener("keydown", (e) => {
      if (this.disclaimerVisible) {
        if (e.key === "Enter" || e.key === " ") {
          e.preventDefault();
          this._acceptDisclaimer();
        }
        return;
      }
      if (!this.hudVisible) return;
      if (document.activeElement && document.activeElement.tagName === "INPUT") return;
      ping();
      if (this.favWheel.opened) { this.favWheel.key(e); return; }
      const prevKey = (this.config.hudPrevKey || "ArrowLeft").toLowerCase();
      const nextKey = (this.config.hudNextKey || "ArrowRight").toLowerCase();
      const pressed = e.key.toLowerCase();

      if (e.key === "Escape") {
        e.preventDefault();
        postHost({ type: "hide-hud" });
        return;
      }
      if (pressed === prevKey || e.key === "ArrowLeft") {
        e.preventDefault();
        this.stepActive(-1);
        return;
      }
      if (pressed === nextKey || e.key === "ArrowRight") {
        e.preventDefault();
        this.stepActive(1);
        return;
      }
      if (this.config.displayMode === "gta6") {
        if (e.key === "ArrowUp") {
          e.preventDefault();
          this._cycleTier(-1);
          return;
        }
        if (e.key === "ArrowDown") {
          e.preventDefault();
          this._cycleTier(1);
          return;
        }
      }
      if (e.key === "[" || e.key === "PageUp") {
        if (this.controller.isCustomStationControllable) {
          e.preventDefault();
          this.controller.stepCustomTrack(-1);
          return;
        }
      }
      if (e.key === "]" || e.key === "PageDown") {
        if (this.controller.isCustomStationControllable) {
          e.preventDefault();
          this.controller.stepCustomTrack(1);
          return;
        }
      }
      if (e.key === " " || e.key === "x" || e.key === "X") {
        e.preventDefault();
        this.controller.togglePlayPause();
        return;
      }
      if (e.key === "=" || e.key === "+") {
        e.preventDefault();
        this._nudgeVolume(0.05);
      } else if (e.key === "-") {
        e.preventDefault();
        this._nudgeVolume(-0.05);
      }
    });

    // GTA VI tier rail buttons
    $("g6TierRail").addEventListener("click", (e) => {
      const btn = e.target.closest(".g6-tier-item");
      if (!btn) return;
      this._setTier(btn.dataset.tier);
    });

    $("btnStepPrev").onclick = () => this.stepActive(-1);
    $("btnStepNext").onclick = () => this.stepActive(1);
    $("btnKeyPrev").onclick = () => this.stepActive(-1);
    $("btnKeyNext").onclick = () => this.stepActive(1);
    $("btnPowerToggle").onclick = () => this.controller.togglePlayPause();
    $("btnFavInline").onclick = () => {
      if (this.hudTier === "onDemand") return;
      const id = this.controller.currentStation.id;
      const set = new Set(this.config.favoriteStationIDs || []);
      if (set.has(id)) set.delete(id);
      else set.add(id);
      this.saveConfigPatch({ favoriteStationIDs: Array.from(set) });
    };

    // Scrubber rail click
    $("scrubberRail").addEventListener("click", (e) => {
      const rect = $("scrubberRail").getBoundingClientRect();
      const ratio = Math.max(0, Math.min(1, (e.clientX - rect.left) / rect.width));
      const items = this.currentStripItems;
      if (!items.length) return;
      const idx = Math.round(ratio * (items.length - 1));
      this._activateStripItem(items[idx]);
    });

    // On Demand seek controls (smooth drag without 1Hz timer jitter)
    const epSlider = $("epSeekSlider");
    epSlider.addEventListener("pointerdown", () => { this._seekingEpisode = true; });
    epSlider.addEventListener("input", (e) => {
      this._seekingEpisode = true;
      $("lblEpCur").textContent = formatTime(Number(e.target.value));
    });
    const commitEpSeek = (e) => {
      if (!this._seekingEpisode) return;
      this._seekingEpisode = false;
      this.controller.seekEpisode(Number(e.target.value));
    };
    epSlider.addEventListener("pointercancel", () => { this._seekingEpisode = false; });
    epSlider.addEventListener("change", commitEpSeek);
    epSlider.addEventListener("pointerup", commitEpSeek);
    $("btnEpBack").onclick = () => this.controller.skipEpisode(-15);
    $("btnEpFwd").onclick = () => this.controller.skipEpisode(15);

    // Custom Station manual track & seek controls (smooth drag without 1Hz timer jitter)
    const csSlider = $("csSeekSlider");
    csSlider.addEventListener("pointerdown", () => { this._seekingCustom = true; });
    csSlider.addEventListener("input", (e) => {
      this._seekingCustom = true;
      $("lblCsCur").textContent = formatTime(Number(e.target.value));
    });
    const commitCsSeek = (e) => {
      if (!this._seekingCustom) return;
      this._seekingCustom = false;
      this.controller.seekCustomTrack(Number(e.target.value));
    };
    csSlider.addEventListener("pointercancel", () => { this._seekingCustom = false; });
    csSlider.addEventListener("change", commitCsSeek);
    csSlider.addEventListener("pointerup", commitCsSeek);
    $("btnCsPrevTrack").onclick = () => this.controller.stepCustomTrack(-1);
    $("btnCsPlayPause").onclick = () => this.controller.togglePlayPause();
    $("btnCsNextTrack").onclick = () => this.controller.stepCustomTrack(1);

    $("btnG5PrevTrack").onclick = (e) => { e.stopPropagation(); this.controller.stepCustomTrack(-1); };
    $("btnG5PlayPause").onclick = (e) => { e.stopPropagation(); this.controller.togglePlayPause(); };
    $("btnG5NextTrack").onclick = (e) => { e.stopPropagation(); this.controller.stepCustomTrack(1); };

    // Mouse wheel anywhere on HUD switches stations (Ctrl+Wheel adjusts volume!)
    let wheelStamp = 0;
    document.addEventListener("wheel", (e) => {
      if (!this.hudVisible || this.disclaimerVisible) return;
      e.preventDefault();
      if (e.ctrlKey) {
        this._nudgeVolume(e.deltaY < 0 ? 0.05 : -0.05);
        return;
      }
      const now = performance.now();
      if (now - wheelStamp < 105) return;
      wheelStamp = now;
      const delta = e.deltaY > 0 || e.deltaX > 0 ? 1 : -1;
      if (this.favWheel.opened) this.favWheel.focus(this.favWheel.index + delta);
      else this.stepActive(delta);
    }, { passive: false });

    // GTA V Wheel: Authentic radial mouse angle selection across the entire wheel (rAF-coalesced, cached rect)
    const dial = $("wheelDial");
    const processWheelPointer = () => {
      this._wheelRafPending = false;
      const ev = this._lastWheelEvt;
      if (!ev || this.config.displayMode !== "gta5" || !this.hudVisible || this.disclaimerVisible) return;
      const rect = this._dialRect || (this._dialRect = dial.getBoundingClientRect());
      if (!rect || rect.width <= 0) return;
      const cx = rect.left + rect.width / 2;
      const cy = rect.top + rect.height / 2;
      const dx = ev.clientX - cx;
      const dy = ev.clientY - cy;
      const dist = Math.hypot(dx, dy);
      const minRadius = rect.width * 0.22;
      if (dist < minRadius) {
        if (this.hoveredWheelIdx !== null) {
          this.hoveredWheelIdx = null;
          this._renderWheelFocusOnly();
        }
        return;
      }
      const slots = this.wheelSlots;
      let degFromTop = (Math.atan2(dy, dx) * 180 / Math.PI) + 90;
      while (degFromTop < 0) degFromTop += 360;
      const idx = Math.round((degFromTop / 360) * slots.length) % slots.length;
      if (idx !== this.hoveredWheelIdx) {
        this.hoveredWheelIdx = idx;
        this.controller.triggerDetentClick();
        this._renderWheelFocusOnly();
      }
    };
    dial.addEventListener("mousemove", (e) => {
      if (this.config.displayMode !== "gta5" || !this.hudVisible || this.disclaimerVisible) return;
      this._lastWheelEvt = { clientX: e.clientX, clientY: e.clientY };
      if (!this._wheelRafPending) {
        this._wheelRafPending = true;
        requestAnimationFrame(processWheelPointer);
      }
    }, { passive: true });

    dial.addEventListener("mouseleave", () => {
      if (this.hoveredWheelIdx !== null) {
        this.hoveredWheelIdx = null;
        this._renderWheelFocusOnly();
      }
    });

    dial.addEventListener("click", (e) => {
      if (this.config.displayMode !== "gta5") return;
      if (e.target.closest("#g5CustomControls")) return;
      if (e.target.closest("#wheelCenter")) {
        this.controller.togglePlayPause();
        return;
      }
      if (this.hoveredWheelIdx != null) {
        const slot = this.wheelSlots[this.hoveredWheelIdx];
        if (slot) this._selectWheelSlot(slot, true);
      }
    });
  }

  _nudgeVolume(delta) {
    const next = Math.max(0, Math.min(1, (this.config.volume ?? 0.85) + delta));
    this.controller.setVolume(next);
    this.saveConfigPatch({ volume: next });
    const toast = $("volToast");
    $("volToastLabel").textContent = `${Math.round(next * 100)}%`;
    toast.classList.remove("hidden");
    clearTimeout(this.volToastTimer);
    this.volToastTimer = setTimeout(() => toast.classList.add("hidden"), 1100);
  }

  _setSleepMenuOpen(open) {
    this.sleepMenuOpen = Boolean(open);
    $("sleepPopover").classList.toggle("hidden", !this.sleepMenuOpen);
    if (this.sleepMenuOpen) {
      postHost({ type: "pointer-on-hud", active: true });
    }
  }

  _stepGameFromHotkey(delta) {
    if (!this.controller) return;
    this.controller.triggerDetentClick();
    const nextGame = this.controller.stepGame(delta);
    if (!nextGame) return;
    if (this.hudTier === "onDemand" && !nextGame.hasOnDemand) {
      this.hudTier = "liveRadio";
    }
    this.hoveredWheelIdx = null;
    this.saveConfigPatch({
      lastGameID: nextGame.id,
      lastStationID: this.controller.currentStation.id,
      lastStationByGame: { ...(this.config.lastStationByGame || {}), [nextGame.id]: this.controller.currentStation.id }
    });
    this.render(true);
    setTimeout(() => this._centerCarousel(), 30);
  }

  _selectGame(game) {
    if (!game || !this.controller) return;
    this.controller.triggerDetentClick();
    this.controller.selectGame(game, true);
    if (this.hudTier === "onDemand" && !game.hasOnDemand) {
      this.hudTier = "liveRadio";
    }
    this.hoveredWheelIdx = null;
    this.saveConfigPatch({
      lastGameID: game.id,
      lastStationID: this.controller.currentStation.id,
      lastStationByGame: { ...(this.config.lastStationByGame || {}), [game.id]: this.controller.currentStation.id }
    });
    this.render(true);
    setTimeout(() => this._centerCarousel(), 30);
  }

  _cycleTier(delta) {
    const order = (this.currentGame && this.currentGame.hasOnDemand)
      ? ["favorites", "liveRadio", "onDemand"]
      : ["favorites", "liveRadio"];
    const idx = order.indexOf(this.hudTier);
    const next = order[Math.max(0, Math.min(order.length - 1, idx + delta))];
    if (next !== this.hudTier) this._setTier(next);
  }

  _setTier(tier) {
    const resolved = (tier === "onDemand" && !(this.currentGame && this.currentGame.hasOnDemand)) ? "liveRadio" : tier;
    this.hudTier = resolved;
    this.controller.triggerDetentClick();
    if (resolved === "onDemand") {
      const eps = this.controller.allEpisodes();
      if (!this.controller.currentEpisode && eps.length > 0) {
        this.controller.playEpisode(eps[0]);
      } else if (this.controller.currentEpisode) {
        this.controller.activeTier = "onDemand";
      }
    } else {
      const leavingEpisode = this.controller.activeTier === "onDemand";
      this.controller.activeTier = "liveRadio";
      const items = this.currentStripItems;
      if (leavingEpisode && items.some(x => x.id === this.controller.currentStation.id)) {
        this.controller.tuneToStation(this.controller.currentStation, true);
      }
      if (items.length > 0 && !items.some((x) => x.id === this.controller.currentStation.id)) {
        this.controller.tuneToStation(items[0].raw, true);
        this.saveConfigPatch({
          lastStationID: items[0].raw.id,
          lastStationByGame: { ...(this.config.lastStationByGame || {}), [this.currentGame.id]: items[0].raw.id }
        });
      }
    }
    this.render(true);
  }

  _activateStripItem(item) {
    if (!item) return;
    if (item.isEpisode) {
      if (this.controller.currentEpisode?.id === item.id && this.controller.activeTier === "onDemand") {
        this.controller.togglePlayPause();
      } else {
        this.controller.playEpisode(item.raw);
      }
    } else {
      if (item.id === this.controller.currentStation.id && this.controller.activeTier === "liveRadio") {
        this.controller.togglePlayPause();
      } else {
        this.controller.tuneToStation(item.raw, true);
        this.saveConfigPatch({
          lastStationID: item.raw.id,
          lastStationByGame: { ...(this.config.lastStationByGame || {}), [this.currentGame.id]: item.raw.id }
        });
      }
    }
  }

  _isWheelSlotActive(slot) {
    if (!slot) return false;
    if (slot.isEpisode) {
      return this.controller.activeTier === "onDemand" && this.controller.currentEpisode && this.controller.currentEpisode.id === slot.episode.id;
    }
    return this.controller.activeTier === "liveRadio" && this.controller.currentStation.id === slot.station.id;
  }

  _selectWheelSlot(slot, allowToggleAndHide) {
    if (!slot) return;
    if (this._isWheelSlotActive(slot)) {
      if (allowToggleAndHide) this.controller.togglePlayPause();
      return;
    }
    if (slot.isEpisode) {
      this.hudTier = "onDemand";
      this.controller.playEpisode(slot.episode);
    } else {
      this.hudTier = "liveRadio";
      this.controller.tuneToStation(slot.station, true);
      this.saveConfigPatch({
        lastStationID: slot.station.id,
        lastStationByGame: { ...(this.config.lastStationByGame || {}), [this.currentGame.id]: slot.station.id }
      });
    }
    if (allowToggleAndHide) {
      setTimeout(() => postHost({ type: "hide-hud" }), 140);
    }
  }

  stepActive(delta) {
    if (this.config.displayMode === "gta5") {
      const slots = this.wheelSlots;
      if (slots.length <= 1) return;
      const curIdx = Math.max(0, slots.findIndex((s) => this._isWheelSlotActive(s)));
      const nextIdx = (((curIdx + delta) % slots.length) + slots.length) % slots.length;
      this._selectWheelSlot(slots[nextIdx], false);
      return;
    }
    const items = this.currentStripItems;
    if (items.length <= 1) return;
    const curId = this.hudTier === "onDemand" ? (this.controller.currentEpisode?.id || items[0].id) : this.controller.currentStation.id;
    const idx = stepStationIndex(items.map((x) => x.id), curId, delta);
    if (idx >= 0 && items[idx]) {
      const target = items[idx];
      if (target.isEpisode) this.controller.playEpisode(target.raw);
      else {
        this.controller.tuneToStation(target.raw, true);
        this.saveConfigPatch({
          lastStationID: target.raw.id,
          lastStationByGame: { ...(this.config.lastStationByGame || {}), [this.currentGame.id]: target.raw.id }
        });
      }
    }
  }

  render(force = false) {
    if (!this.controller || !this.config) return;
    // Ultra-low-power: skip ALL DOM mutations & layout reads when HUD is hidden in tray!
    if (!force && !this.hudVisible && !this.disclaimerVisible) {
      this._dirtyWhileHidden = true;
      return;
    }
    const isMuted = !this.controller.isPlaying;
    const isGta5 = this.config.displayMode === "gta5";

    if (this.controller.staticFlashCounter !== this.lastFlashCount) {
      this.lastFlashCount = this.controller.staticFlashCounter;
      const fl = $("staticFlash");
      fl.classList.add("flash");
      setTimeout(() => fl.classList.remove("flash"), 115);
    }

    const app = $("app");
    app.classList.toggle("is-muted", isMuted);
    app.classList.toggle("mode-gta6", !isGta5);
    app.classList.toggle("mode-gta5", isGta5);

    $("gta6Hud").classList.toggle("hidden", isGta5);
    $("gta5Hud").classList.toggle("hidden", !isGta5);

    if (isGta5) this._renderGta5Wheel();
    else this._renderGta6Hud();
    this._renderGameDock();
  }

  _renderGameDock() {
    const bar = $("gameDockBar");
    if (!bar || !this.games.length) return;
    const key = `${this.zh ? "zh" : "en"}|${this.games.map((g) => g.id).join("|")}`;
    if (bar.dataset.key !== key) {
      bar.dataset.key = key;
      bar.innerHTML = "";
      this.games.forEach((game, idx) => {
        const label = compactGameTitle(game, this.zh);
        const btn = document.createElement("button");
        btn.className = "dock-era-btn";
        btn.type = "button";
        btn.dataset.idx = String(idx);
        btn.dataset.gid = game.id;
        btn.title = this.zh ? game.chineseTitle : game.title;
        btn.style.setProperty("--era-accent", game.accentHex || "#FF4F7A");
        btn.style.setProperty("--era-glow", `${game.accentHex || "#FF4F7A"}A6`);
        btn.innerHTML = `
          <span class="dock-era-logo-box">
            <img class="dock-era-logo" src="${game.logoUrl}" alt="${label}" decoding="async" />
          </span>
          <span class="dock-era-label">${label}</span>
          <span class="dock-era-pill"></span>
        `;
        btn.onclick = () => this._selectGame(game);
        bar.appendChild(btn);
      });
    }

    const activeGameId = this.currentGame ? this.currentGame.id : "vi";
    bar.querySelectorAll(".dock-era-btn").forEach((el) => {
      el.classList.toggle("selected", el.dataset.gid === activeGameId);
    });
    this._applyDockCurve(this._dockHoverIdx);
  }

  _applyDockCurve(cursorIdx) {
    const bar = $("gameDockBar");
    if (!bar) return;
    const activeGameId = this.currentGame ? this.currentGame.id : "vi";
    const snappedHover = cursorIdx != null ? Math.max(0, Math.min(this.games.length - 1, Math.round(cursorIdx))) : null;

    bar.querySelectorAll(".dock-era-btn").forEach((el) => {
      const idx = Number(el.dataset.idx);
      const isSelected = el.dataset.gid === activeGameId;
      const isHovered = snappedHover === idx;
      el.classList.toggle("hovered", isHovered);

      if (cursorIdx == null) {
        el.style.transform = isSelected ? "translateY(-5px) scale(1.32)" : "translateY(0px) scale(1)";
        el.style.opacity = isSelected ? "1" : "0.62";
        el.style.zIndex = isSelected ? "25" : "1";
        return;
      }

      const d = Math.abs(idx - cursorIdx);
      const curve = Math.exp(-(d * d) / 0.95);
      const scale = Math.max(
        isSelected ? 1.32 : 1.0,
        isSelected ? (1.32 + 0.10 * curve) : (1.0 + 0.36 * curve)
      );
      const liftY = Math.min(
        isSelected ? -5.0 : 0.0,
        isSelected ? (-5.0 - 3.0 * curve) : (-7.0 * curve)
      );
      const opacity = (isSelected || isHovered) ? 1.0 : (0.62 + 0.38 * curve);
      const zOrder = isHovered ? 40 : (isSelected ? 25 : (curve > 0.28 ? 15 : 1));

      el.style.transform = `translateY(${liftY.toFixed(2)}px) scale(${scale.toFixed(3)})`;
      el.style.opacity = opacity.toFixed(3);
      el.style.zIndex = String(zOrder);
    });
  }

  _renderGta6Hud() {
    const isMuted = !this.controller.isPlaying;
    const items = this.currentStripItems;
    const activeId = this.hudTier === "onDemand"
      ? (this.controller.currentEpisode?.id || items[0]?.id)
      : this.controller.currentStation.id;
    const activeIdx = Math.max(0, items.findIndex((x) => x.id === activeId));

    // Tier rail labels & active dot (hide On Demand on non-GTA-VI eras)
    const hasOnDemand = Boolean(this.currentGame && this.currentGame.hasOnDemand);
    $("lblTierFav").textContent = this.t("收藏", "FAVORITES");
    $("lblTierRadio").textContent = this.t("电台", "RADIO");
    $("lblTierOnDemand").textContent = this.t("随选收听", "ON DEMAND");
    $("tierOnDemandBtn").classList.toggle("hidden", !hasOnDemand);
    $("g6TierRail").querySelectorAll(".g6-tier-item").forEach((b) => {
      b.classList.toggle("active", b.dataset.tier === this.hudTier);
    });

    // Right ⓧ 关闭 / 开启 + Sleep timer countdown
    $("lblPowerToggle").textContent = isMuted ? this.t("开启", "ON") : this.t("关闭", "OFF");
    $("btnPowerToggle").classList.toggle("is-off", isMuted);

    const rem = this.controller.sleepTimerRemainingSeconds;
    const sleepBtn = $("btnSleepHud");
    const sleepCd = $("lblSleepHud");
    sleepBtn.title = this.t("定时关闭", "Sleep Timer");
    sleepBtn.classList.toggle("active", rem != null);
    if (rem != null) {
      sleepCd.textContent = formatTime(rem);
      sleepCd.classList.remove("hidden");
    } else {
      sleepCd.classList.add("hidden");
    }
    $("btnHudSleepSet").textContent = this.t("设定", "Set");
    $("inpHudSleepMin").placeholder = this.t("分钟", "Min");
    $("btnHudSleepCancel").textContent = this.t("取消定时", "Cancel");
    $("btnHudSleepCancel").classList.toggle("hidden", rem == null);
    $("sleepPopover").querySelectorAll(".g6-sleep-opt").forEach((b) => {
      const m = b.dataset.mins;
      b.textContent = this.zh ? `${m} 分钟` : `${m} min`;
    });

    // Keycaps
    $("btnKeyPrev").textContent = formatKeycapLabel(this.config.hudPrevKey || "ArrowLeft");
    $("btnKeyNext").textContent = formatKeycapLabel(this.config.hudNextKey || "ArrowRight");

    // Carousel tiles
    const track = $("carouselTrack");
    const gameId = this.currentGame ? this.currentGame.id : "vi";
    const listKey = `${gameId}|${this.hudTier}|${items.map((x) => x.id).join(",")}`;
    if (track.dataset.key !== listKey) {
      track.dataset.key = listKey;
      track.innerHTML = "";
      items.forEach((item) => {
        const btn = document.createElement("button");
        btn.className = "g6-tile";
        btn.dataset.id = item.id;
        btn.title = item.name;
        btn.innerHTML = `<img src="${item.logoUrl}" alt="${item.name}" decoding="async" />`;
        btn.onclick = () => this._activateStripItem(item);
        btn.onmouseenter = () => {
          if (item.id !== activeId) this.controller.triggerDetentClick();
        };
        track.appendChild(btn);
      });
    }

    track.querySelectorAll(".g6-tile").forEach((el) => {
      el.classList.toggle("selected", el.dataset.id === activeId);
    });
    this._centerCarousel(activeIdx);

    // Scrubber thumb
    const ratio = items.length <= 1 ? 0.5 : activeIdx / (items.length - 1);
    const railW = $("scrubberRail").clientWidth || 196;
    $("scrubberThumb").style.left = `${Math.round((railW - 14) * ratio)}px`;

    // Pure GTA VI Typography (+ Album Cover, Album Details & Manual Track Controls for Custom Stations)
    const npWrap = $("imgG6TrackCover").parentElement;
    if (this.hudTier === "onDemand" && this.controller.currentEpisode) {
      const ep = this.controller.currentEpisode;
      $("lblStationName").textContent = ep.showName;
      $("lblTrackTitle").textContent = isMuted ? this.t("已暂停", "PAUSED") : ep.title;
      $("lblArtistName").textContent = ep.host || "";
      $("lblAlbumName").classList.add("hidden");
      $("imgG6TrackCover").classList.add("hidden");
      npWrap.classList.remove("has-cover");
      $("btnFavInline").classList.add("hidden");
      $("g6CustomControls").classList.add("hidden");

      const total = Math.max(1, this.controller.episodeDuration || ep.duration);
      $("g6OnDemandSeek").classList.remove("hidden");
      $("epSeekSlider").max = String(Math.floor(total));
      if (!this._seekingEpisode) {
        $("epSeekSlider").value = String(Math.floor(this.controller.episodeElapsed));
        $("lblEpCur").textContent = formatTime(this.controller.episodeElapsed);
      }
      $("lblEpDur").textContent = formatTime(total);
    } else {
      const st = this.controller.currentStation;
      const isCustom = Boolean(st && st.isCustomStation);
      const isPausedCustom = isMuted && this.controller.isCustomPaused;

      $("lblStationName").textContent = this.stationDisplayName(st);
      $("lblTrackTitle").textContent = isMuted
        ? (isPausedCustom ? `${this.t("已暂停", "PAUSED")} · ${this.controller.currentTrackTitle}` : this.t("电台已关闭", "RADIO OFF"))
        : (this.controller.isBuffering ? this.t("调频中…", "TUNING…") : this.controller.currentTrackTitle);
      $("lblArtistName").textContent = (isMuted && !isPausedCustom) ? "" : (this.controller.currentArtist || "");

      const albumLine = (!isMuted || isPausedCustom) && this.controller.currentAlbum
        ? (this.controller.currentYear ? `${this.controller.currentAlbum} · ${this.controller.currentYear}` : this.controller.currentAlbum)
        : "";
      if (albumLine) {
        $("lblAlbumName").textContent = albumLine;
        $("lblAlbumName").classList.remove("hidden");
      } else {
        $("lblAlbumName").textContent = "";
        $("lblAlbumName").classList.add("hidden");
      }

      const coverUrl = (!isMuted || isPausedCustom) ? this.controller.currentCoverUrl : null;
      const coverEl = $("imgG6TrackCover");
      if (coverUrl) {
        if (coverEl.dataset.src !== coverUrl) {
          coverEl.dataset.src = coverUrl;
          coverEl.src = coverUrl;
        }
        coverEl.classList.remove("hidden");
        npWrap.classList.add("has-cover");
      } else {
        coverEl.classList.add("hidden");
        npWrap.classList.remove("has-cover");
      }

      const favSet = new Set(this.config.favoriteStationIDs || []);
      const liked = favSet.has(st.id);
      $("btnFavInline").classList.remove("hidden");
      $("btnFavInline").classList.toggle("liked", liked);
      $("btnFavInline").textContent = liked ? "♥" : "♡";
      $("g6OnDemandSeek").classList.add("hidden");

      if (isCustom && this.controller.isCustomStationControllable) {
        const total = Math.max(1, this.controller.customTrackDuration || 180);
        $("g6CustomControls").classList.remove("hidden");
        $("btnCsPlayPause").textContent = isMuted ? "▶" : "⏸";
        $("csSeekSlider").max = String(Math.floor(total));
        if (!this._seekingCustom) {
          $("csSeekSlider").value = String(Math.floor(this.controller.customTrackElapsed));
          $("lblCsCur").textContent = formatTime(this.controller.customTrackElapsed);
        }
        $("lblCsDur").textContent = formatTime(total);
        const totalTracks = Math.max(1, this.controller.customTrackCount || 1);
        const curNum = Math.min(totalTracks, (this.controller.customTrackIndex || 0) + 1);
        $("lblCsIndex").textContent = `${curNum}/${totalTracks}`;
      } else {
        $("g6CustomControls").classList.add("hidden");
      }
    }
  }

  _centerCarousel(forcedIdx) {
    const items = this.currentStripItems;
    if (!items.length) return;
    const activeId = this.hudTier === "onDemand"
      ? (this.controller.currentEpisode?.id || items[0]?.id)
      : this.controller.currentStation.id;
    const idx = forcedIdx != null ? forcedIdx : Math.max(0, items.findIndex((x) => x.id === activeId));
    const vpWidth = $("carouselViewport").clientWidth || 576;
    const step = 100 + 14;
    const itemCenter = idx * step + 50;
    const tx = Math.round(vpWidth / 2 - itemCenter);
    $("carouselTrack").style.transform = `translate3d(${tx}px, 0, 0)`;
  }

  _renderGta5Wheel() {
    const slots = this.wheelSlots;
    const container = $("wheelEmblems");
    const dial = $("wheelDial");
    const listKey = slots.map((s) => s.id).join("|");
    // Adaptive emblem size across 7..30 stations so every GTA era wheel looks game-authentic
    const itemPct = slots.length > 30 ? Math.min(8.1, 242 / slots.length) : slots.length <= 10 ? 11.2 : (slots.length <= 16 ? 9.8 : (slots.length <= 24 ? 8.8 : 8.2));
    if (dial) dial.style.setProperty("--wheel-item-pct", `${itemPct}%`);
    const ringPct = 43.2;

    if (container.dataset.key !== listKey) {
      container.dataset.key = listKey;
      container.innerHTML = "";
      slots.forEach((slot, idx) => {
        const deg = -90 + (idx / slots.length) * 360;
        const rad = (deg * Math.PI) / 180;
        const xPct = 50 + Math.cos(rad) * ringPct;
        const yPct = 50 + Math.sin(rad) * ringPct;

        const btn = document.createElement("button");
        btn.className = "g5-item";
        btn.dataset.idx = String(idx);
        btn.style.left = `${xPct.toFixed(2)}%`;
        btn.style.top = `${yPct.toFixed(2)}%`;
        btn.innerHTML = `<img src="${slot.logoUrl}" alt="${slot.displayName}" decoding="async" />`;
        btn.title = slot.displayName;
        container.appendChild(btn);
      });
    }

    this._renderWheelFocusOnly();
  }

  _renderWheelFocusOnly() {
    const slots = this.wheelSlots;
    if (!slots.length) return;
    const isMuted = !this.controller.isPlaying;
    const activeIdx = Math.max(0, slots.findIndex((s) => this._isWheelSlotActive(s)));

    const focusIdx = this.hoveredWheelIdx != null ? this.hoveredWheelIdx : activeIdx;
    const slot = slots[focusIdx] || slots[activeIdx];
    const isPreviewing = this.hoveredWheelIdx != null && focusIdx !== activeIdx;

    $("wheelEmblems").querySelectorAll(".g5-item").forEach((el) => {
      const idx = Number(el.dataset.idx);
      el.classList.toggle("active", idx === activeIdx);
      el.classList.toggle("hovered", this.hoveredWheelIdx != null && idx === focusIdx);
    });

    // Clean open GTA V center readout (supports live stations, 7 On Demand podcasts, and Custom Self Radio!)
    const g5Cover = $("imgG5TrackCover");
    const g5Album = $("wcAlbum");
    const g5Ctrls = $("g5CustomControls");

    if (slot.isEpisode) {
      const ep = slot.episode;
      $("wcName").textContent = ep.showName;
      $("wcTrack").textContent = (!isPreviewing && isMuted) ? this.t("已暂停", "PAUSED") : ep.title;
      $("wcArtist").textContent = (!isPreviewing && isMuted) ? "" : (ep.host || "");
      g5Cover.classList.add("hidden");
      g5Album.classList.add("hidden");
      g5Ctrls.classList.add("hidden");
    } else {
      const st = slot.station;
      $("wcName").textContent = this.stationDisplayName(st);
      if (isPreviewing) {
        const preview = this.controller.livePreviewSubtitle(st);
        const parts = preview.split(" — ");
        if (parts.length >= 2) {
          $("wcTrack").textContent = parts.slice(1).join(" — ");
          $("wcArtist").textContent = parts[0];
        } else {
          $("wcTrack").textContent = preview;
          $("wcArtist").textContent = "";
        }
        g5Cover.classList.add("hidden");
        g5Album.classList.add("hidden");
        g5Ctrls.classList.add("hidden");
      } else {
        const isPausedCustom = isMuted && this.controller.isCustomPaused;
        $("wcTrack").textContent = isMuted
          ? (isPausedCustom ? `${this.t("已暂停", "PAUSED")} · ${this.controller.currentTrackTitle}` : this.t("电台已关闭", "RADIO OFF"))
          : this.controller.currentTrackTitle;
        $("wcArtist").textContent = (isMuted && !isPausedCustom) ? "" : this.controller.currentArtist;

        const albumLine = (!isMuted || isPausedCustom) && this.controller.currentAlbum
          ? (this.controller.currentYear ? `${this.controller.currentAlbum} · ${this.controller.currentYear}` : this.controller.currentAlbum)
          : "";
        if (albumLine) {
          g5Album.textContent = albumLine;
          g5Album.classList.remove("hidden");
        } else {
          g5Album.classList.add("hidden");
        }

        const coverUrl = (!isMuted || isPausedCustom) ? this.controller.currentCoverUrl : null;
        if (coverUrl) {
          if (g5Cover.dataset.src !== coverUrl) {
            g5Cover.dataset.src = coverUrl;
            g5Cover.src = coverUrl;
          }
          g5Cover.classList.remove("hidden");
        } else {
          g5Cover.classList.add("hidden");
        }

        if (st && st.isCustomStation && this.controller.isCustomStationControllable) {
          $("btnG5PlayPause").textContent = isMuted ? "▶" : "⏸";
          g5Ctrls.classList.remove("hidden");
        } else {
          g5Ctrls.classList.add("hidden");
        }
      }
    }
  }
}

const app = new ViceRadioHud();
app.init();
