import { BUILT_IN_EPISODES, resolveStationSlug } from "./catalog.js";
import { currentSegment, nextSegment, segmentAtIndex, mixCue, liveOffset, isLibraryEmpty } from "./timeline.js";

// 2.4kHz Band-Pass Analog FM Static & Mechanical Detent Click (ported 1:1 from StaticNoiseGenerator.swift)
class StaticNoiseEngine {
  constructor(ctx, masterDest) {
    this.ctx = ctx;
    this.masterDest = masterDest;
    this.contSource = null;
    this.contGain = null;
    this.noiseBuffer = this._createBandpassBuffer(3.0);
  }

  _createBandpassBuffer(seconds) {
    const sr = this.ctx.sampleRate || 44100;
    const frames = Math.floor(sr * seconds);
    const buf = this.ctx.createBuffer(1, frames, sr);
    const ch = buf.getChannelData(0);
    let lfsr = 0xACE11337 >>> 0;
    let hpState = 0, hpPrevIn = 0, lpState = 0;

    for (let i = 0; i < frames; i++) {
      lfsr ^= (lfsr << 13) >>> 0;
      lfsr ^= (lfsr >>> 17);
      lfsr ^= (lfsr << 5) >>> 0;
      const signed = (lfsr | 0) / 2147483647;
      const crackle = (lfsr % 650 === 0) ? signed * 2.4 : 0;
      const raw = signed * 0.55 + crackle;
      hpState = 0.78 * (hpState + raw - hpPrevIn);
      hpPrevIn = raw;
      lpState += 0.35 * (hpState - lpState);
      ch[i] = lpState;
    }
    return buf;
  }

  triggerDetentClick() {
    const now = this.ctx.currentTime;
    const osc = this.ctx.createOscillator();
    const g = this.ctx.createGain();
    osc.type = "triangle";
    osc.frequency.setValueAtTime(1450, now);
    osc.frequency.exponentialRampToValueAtTime(340, now + 0.014);
    g.gain.setValueAtTime(0.16, now);
    g.gain.exponentialRampToValueAtTime(0.0001, now + 0.015);
    osc.connect(g);
    g.connect(this.masterDest);
    osc.start(now);
    osc.stop(now + 0.018);
  }

  triggerTuningBurst(duration = 0.24, includeClick = true) {
    if (includeClick) this.triggerDetentClick();
    const now = this.ctx.currentTime;
    const src = this.ctx.createBufferSource();
    src.buffer = this.noiseBuffer;
    src.loop = true;
    const g = this.ctx.createGain();
    g.gain.setValueAtTime(0.001, now);
    g.gain.linearRampToValueAtTime(0.22, now + Math.max(0.015, duration * 0.08));
    g.gain.exponentialRampToValueAtTime(0.0001, now + duration);
    src.connect(g);
    g.connect(this.masterDest);
    src.start(now, Math.random() * 1.5);
    src.stop(now + duration + 0.02);
  }

  startContinuousStatic(includeClick = true) {
    this.stopContinuousStatic(0.05);
    if (includeClick) this.triggerDetentClick();
    const now = this.ctx.currentTime;
    const src = this.ctx.createBufferSource();
    src.buffer = this.noiseBuffer;
    src.loop = true;
    const g = this.ctx.createGain();
    g.gain.setValueAtTime(0.001, now);
    g.gain.linearRampToValueAtTime(0.14, now + 0.08);
    src.connect(g);
    g.connect(this.masterDest);
    src.start(now, Math.random() * 1.5);
    this.contSource = src;
    this.contGain = g;
  }

  stopContinuousStatic(fadeSec = 0.28) {
    if (!this.contSource || !this.contGain) return;
    const src = this.contSource;
    const g = this.contGain;
    this.contSource = null;
    this.contGain = null;
    try {
      const now = this.ctx.currentTime;
      g.gain.cancelScheduledValues(now);
      g.gain.setValueAtTime(Math.max(0.0001, g.gain.value), now);
      g.gain.exponentialRampToValueAtTime(0.0001, now + Math.max(0.03, fadeSec));
      src.stop(now + Math.max(0.04, fadeSec) + 0.02);
    } catch { }
  }
}

// Procedural Multi-Genre Demo Synth (ported 1:1 from ProceduralDemoSynth.swift)
class ProceduralDemoSynthEngine {
  constructor(ctx, masterDest) {
    this.ctx = ctx;
    this.masterDest = masterDest;
    this.timer = null;
    this.step = 0;
    this.genre = "synthPop";
    this.active = false;
  }

  static bpm(genre) {
    const map = { houseTechno: 126, synthPop: 118, latin: 102, hipHop: 92, rockMetal: 134, jazzBlues: 86, country: 96, classical: 72, talkAmbient: 68 };
    return map[genre] || 110;
  }

  static scale(genre) {
    switch (genre) {
      case "synthPop": case "houseTechno": return [220.0, 261.63, 293.66, 329.63, 392.0];
      case "latin": case "hipHop": return [196.0, 233.08, 261.63, 293.66, 349.23];
      case "rockMetal": return [164.81, 196.0, 220.0, 246.94, 293.66];
      case "jazzBlues": return [174.61, 207.65, 233.08, 261.63, 311.13];
      case "country": return [196.0, 220.0, 246.94, 293.66, 329.63];
      case "classical": return [261.63, 293.66, 329.63, 392.0, 440.0];
      default: return [146.83, 174.61, 220.0, 261.63];
    }
  }

  start(genre) {
    this.genre = genre || "synthPop";
    if (this.active) return;
    this.active = true;
    const stepMs = (60000 / ProceduralDemoSynthEngine.bpm(this.genre)) / 2;
    this._tick();
    this.timer = setInterval(() => this._tick(), stepMs);
  }

  stop() {
    this.active = false;
    if (this.timer) {
      clearInterval(this.timer);
      this.timer = null;
    }
  }

  _tick() {
    if (!this.active) return;
    const now = this.ctx.currentTime;
    const g = this.genre;
    const stepSec = (60 / ProceduralDemoSynthEngine.bpm(g)) / 2;
    const notes = ProceduralDemoSynthEngine.scale(g);
    const s = this.step++;
    const chordRoot = notes[Math.floor(s / 4) % notes.length];
    const leadFreq = notes[(s * 3 + 1) % notes.length] * (g === "classical" ? 1.0 : 2.0);
    const bassFreq = chordRoot * 0.5;

    // Bass voice
    const bass = this.ctx.createOscillator();
    const bassGain = this.ctx.createGain();
    bass.type = g === "rockMetal" ? "sawtooth" : "triangle";
    bass.frequency.setValueAtTime(bassFreq, now);
    bassGain.gain.setValueAtTime(g === "talkAmbient" ? 0.03 : 0.11, now);
    bassGain.gain.exponentialRampToValueAtTime(0.0001, now + stepSec * 0.95);
    bass.connect(bassGain);
    bassGain.connect(this.masterDest);
    bass.start(now);
    bass.stop(now + stepSec);

    // Lead / Pad voice
    const lead = this.ctx.createOscillator();
    const leadGain = this.ctx.createGain();
    lead.type = (g === "synthPop" || g === "houseTechno") ? "sawtooth" : (g === "rockMetal" ? "square" : "sine");
    const filt = this.ctx.createBiquadFilter();
    filt.type = "lowpass";
    filt.frequency.setValueAtTime(g === "talkAmbient" ? 600 : 1800, now);
    lead.frequency.setValueAtTime(leadFreq, now);
    leadGain.gain.setValueAtTime(g === "talkAmbient" ? 0.025 : 0.07, now);
    leadGain.gain.exponentialRampToValueAtTime(0.0001, now + stepSec * 0.92);
    lead.connect(filt);
    filt.connect(leadGain);
    leadGain.connect(this.masterDest);
    lead.start(now);
    lead.stop(now + stepSec);

    // Kick on even beats for upbeat genres
    if ((g === "synthPop" || g === "houseTechno" || g === "latin" || g === "hipHop") && (s % 2 === 0)) {
      const kick = this.ctx.createOscillator();
      const kGain = this.ctx.createGain();
      kick.frequency.setValueAtTime(120, now);
      kick.frequency.exponentialRampToValueAtTime(42, now + 0.11);
      kGain.gain.setValueAtTime(0.16, now);
      kGain.gain.exponentialRampToValueAtTime(0.0001, now + 0.14);
      kick.connect(kGain);
      kGain.connect(this.masterDest);
      kick.start(now);
      kick.stop(now + 0.15);
    }
  }
}

export class RadioAudioController {
  constructor(catalog, config, onStateChange) {
    this.games = catalog.games || [];
    this.allStations = catalog.allStations || [];
    this.config = config;
    this.onStateChange = onStateChange;

    this.currentGame = this.games.find((g) => g.id === config.lastGameID) || catalog.defaultGame || this.games[0];
    const gameStations = this.currentGame ? this.currentGame.stations : this.allStations;
    const savedForGame = (config.lastStationByGame && this.currentGame && config.lastStationByGame[this.currentGame.id]) || config.lastStationID;
    this.currentStation = gameStations.find((s) => s.id === savedForGame)
      || gameStations.find((s) => s.id === "flash-fm")
      || gameStations[0];
    this.activeTier = "liveRadio"; // liveRadio | onDemand
    this.isPlaying = false;
    this.isBuffering = false;
    this.currentTrackTitle = config.language === "zh" ? "点击播放开始调频" : "Press Play to Tune";
    this.currentArtist = "";
    this.currentAlbum = "";
    this.currentYear = "";
    this.currentCoverUrl = null;
    this.customTrackElapsed = 0;
    this.customTrackDuration = 0;
    this.customTrackIndex = 0;
    this.customTrackCount = 0;
    this.isCustomPaused = false;
    this.episodePaused = false;
    this.miniArtKey = null;
    this.currentSegmentKind = "off";
    this.currentSourceStatus = "demo";
    this.staticFlashCounter = 0;

    // On-Demand & Sleep Timer
    this.currentEpisode = null;
    this.episodeElapsed = 0;
    this.episodeDuration = 0;
    this.sleepTimerRemainingSeconds = null;
    this.sleepFadeTriggered = false;

    // Libraries & Remote Manifest
    this.scanResult = null;
    this.remoteManifest = null;
    this.remoteSyncSequence = 0;
    this.librariesByStation = new Map();
    this.customEpisodes = [];
    this.downloadingStations = new Set();
    this.lastSyncMessage = "";

    // Dual-deck playback internals
    this.deckA = this._createAudioEl();
    this.deckB = this._createAudioEl();
    this.primaryDeck = this.deckA;
    this.overlayDeck = this.deckB;

    this.audioCtx = null;
    this.masterGain = null;
    this.compressor = null;
    this.staticEngine = null;
    this.demoSynth = null;
    this.deckAudioNodes = new WeakMap();
    this._timer1s = null;
    this._timerMix250ms = null;
    this._suspendCtxTimer = null;

    this.activeSegment = null;
    this.activeScheduleIndex = null;
    this.activePlayingUrl = null;
    this.activeOverlaySegment = null;
    this.isPrimaryPlayingMusicBed = false;
    this.overlapTriggered = false;
    this.tuningTimeoutHandle = null;
    this.autoCacheHandle = null;
    this.consecutiveFailures = 0;
    this.volumeRamps = new WeakMap();

    this._bindDeckEvents(this.deckA);
    this._bindDeckEvents(this.deckB);
    this._setupMediaSession();
  }

  get stations() {
    return this.currentGame ? this.currentGame.stations : this.allStations;
  }

  applyCatalog(catalog) {
    this.games = catalog.games || [];
    this.allStations = catalog.allStations || [];

    const matchedGame = this.games.find((g) => g.id === (this.currentGame ? this.currentGame.id : this.config.lastGameID))
      || catalog.defaultGame
      || this.games[0];
    this.currentGame = matchedGame;

    const gameStations = matchedGame ? matchedGame.stations : this.allStations;
    const matchedStation = gameStations.find((s) => s.id === (this.currentStation && this.currentStation.id))
      || gameStations.find((s) => s.id === (this.config.lastStationByGame && matchedGame && this.config.lastStationByGame[matchedGame.id]))
      || gameStations.find((s) => s.id === this.config.lastStationID)
      || gameStations[0];

    const stationRemoved = this.currentStation && matchedStation && this.currentStation.id !== matchedStation.id;
    this.currentStation = matchedStation;
    this.rebuildLibraries();
    if (stationRemoved && this.isPlaying && this.activeTier === "liveRadio") {
      this.tuneToStation(this.currentStation, true);
    }
  }

  stepGame(delta) {
    if (!this.games || this.games.length <= 1) return null;
    const curIdx = Math.max(0, this.games.findIndex((g) => this.currentGame && g.id === this.currentGame.id));
    const nextIdx = (((curIdx + delta) % this.games.length) + this.games.length) % this.games.length;
    const nextGame = this.games[nextIdx];
    this.selectGame(nextGame, true);
    return nextGame;
  }

  selectGame(game, autoPlay = true) {
    if (!game) return;
    if (this.currentGame && this.currentGame.id === game.id) {
      if (autoPlay && !this.isPlaying) {
        this.tuneToStation(this.currentStation, true);
      }
      return;
    }
    this.currentGame = game;
    this.config.lastGameID = game.id;
    if (!this.config.lastStationByGame) this.config.lastStationByGame = {};

    if (this.activeTier === "onDemand" && !game.hasOnDemand) {
      this.activeTier = "liveRadio";
      this.currentEpisode = null;
    }

    const savedId = this.config.lastStationByGame[game.id];
    const nextStation = game.stations.find((s) => s.id === savedId)
      || game.stations[0]
      || this.currentStation;

    if (autoPlay || this.isPlaying) {
      this.tuneToStation(nextStation, true);
    } else {
      this.currentStation = nextStation;
      this.config.lastStationID = nextStation.id;
      this.config.lastStationByGame[game.id] = nextStation.id;
      this._refreshPreviewMetadata();
      this._updateMediaSession();
      this._emit();
    }
  }

  _syncTimers() {
    const need1s = this.isPlaying || this.sleepTimerRemainingSeconds != null;
    if (need1s && !this._timer1s) {
      this._timer1s = setInterval(() => this._tick1s(), 1000);
    } else if (!need1s && this._timer1s) {
      clearInterval(this._timer1s);
      this._timer1s = null;
    }

    const needMix = this.isPlaying
      && this.activeTier === "liveRadio"
      && Boolean(this.config.djVoiceOverMixEnabled)
      && Boolean(this.activeSegment)
      && !this.activeSegment.isContinuousRecording;
    if (needMix && !this._timerMix250ms) {
      this._timerMix250ms = setInterval(() => this._tickMix250ms(), 250);
    } else if (!needMix && this._timerMix250ms) {
      clearInterval(this._timerMix250ms);
      this._timerMix250ms = null;
    }
  }

  _scheduleAudioCtxSuspend() {
    clearTimeout(this._suspendCtxTimer);
    this._suspendCtxTimer = setTimeout(() => {
      if (!this.isPlaying && this.audioCtx && this.audioCtx.state === "running") {
        this.audioCtx.suspend().catch(() => { });
      }
    }, 300);
  }

  _createAudioEl() {
    const el = new Audio();
    el.preload = "auto";
    el.crossOrigin = "anonymous";
    return el;
  }

  _ensureAudioGraph() {
    clearTimeout(this._suspendCtxTimer);
    if (!this.audioCtx) {
      const Ctx = window.AudioContext || window.webkitAudioContext;
      this.audioCtx = new Ctx();
      this.masterGain = this.audioCtx.createGain();
      this.masterGain.gain.value = this.config.volume ?? 0.85;

      this.compressor = this.audioCtx.createDynamicsCompressor();
      this.compressor.threshold.value = -16;
      this.compressor.knee.value = 18;
      this.compressor.ratio.value = 3.5;
      this.compressor.attack.value = 0.008;
      this.compressor.release.value = 0.18;

      this.masterGain.connect(this.compressor);
      this.compressor.connect(this.audioCtx.destination);

      this.staticEngine = new StaticNoiseEngine(this.audioCtx, this.masterGain);
      this.demoSynth = new ProceduralDemoSynthEngine(this.audioCtx, this.masterGain);
      this._connectDeckToGraph(this.deckA);
      this._connectDeckToGraph(this.deckB);
      this._applyAgcSetting();
    }
    if (this.audioCtx.state === "suspended") {
      this.audioCtx.resume().catch(() => { });
    }
  }

  _connectDeckToGraph(deck) {
    if (!this.audioCtx || this.deckAudioNodes.has(deck)) return;
    try {
      const src = this.audioCtx.createMediaElementSource(deck);
      const gain = this.audioCtx.createGain();
      gain.gain.value = 1.0;
      src.connect(gain);
      gain.connect(this.masterGain);
      this.deckAudioNodes.set(deck, { src, gain });
    } catch { }
  }

  _applyAgcSetting() {
    if (!this.compressor) return;
    this.compressor.ratio.value = this.config.autoVolumeLevelingEnabled ? 3.5 : 1.0;
    this.compressor.threshold.value = this.config.autoVolumeLevelingEnabled ? -16 : 0;
  }

  setVolume(v) {
    const clamped = Math.max(0, Math.min(1, Number(v)));
    this.config.volume = clamped;
    if (this.masterGain && this.audioCtx) {
      this.masterGain.gain.setTargetAtTime(clamped, this.audioCtx.currentTime, 0.03);
    }
    if (!this.deckAudioNodes.has(this.primaryDeck)) {
      this.primaryDeck.volume = clamped;
    }
    this._emit();
  }

  getWaveformBars(barCount) {
    const out = new Array(barCount).fill(0.08);
    if (!this.isPlaying) return out;
    if (this.analyser && this.freqData) {
      this.analyser.getByteFrequencyData(this.freqData);
      let energy = 0;
      for (let i = 0; i < this.freqData.length; i++) energy += this.freqData[i];
      if (energy > 12) {
        const usable = Math.min(this.freqData.length, 24);
        for (let i = 0; i < barCount; i++) {
          const idx = Math.floor((i / barCount) * usable);
          out[i] = Math.max(0.10, Math.min(1.0, this.freqData[idx] / 225));
        }
        return out;
      }
    }
    // Smooth organic fallback animation if remote stream runs without CORS analyser access
    const t = performance.now() / 240;
    for (let i = 0; i < barCount; i++) {
      const v = 0.25 + 0.55 * Math.abs(Math.sin(t + i * 0.65) * Math.cos(t * 0.7 - i * 0.28));
      out[i] = Math.max(0.12, Math.min(0.95, v));
    }
    return out;
  }

  applyScanResult(scanResult) {
    this.scanResult = scanResult;
    this.rebuildLibraries();
  }

  async syncCustomRemoteSource() {
    const sequence = ++this.remoteSyncSequence;
    const url = (this.config.remoteManifestOrBaseURL || "").trim();
    const stale = () => sequence !== this.remoteSyncSequence || !this.config.useCustomRemoteSource ||
      (this.config.remoteManifestOrBaseURL || "").trim() !== url;
    if (!url) {
      this.remoteManifest = null;
      this.lastSyncMessage = this.config.language === "zh" ? "请先输入自定义远端源地址" : "Enter a custom remote URL first";
      this.rebuildLibraries();
      return;
    }
    if (url.toLowerCase().endsWith(".json")) {
      try {
        const resp = await fetch(`/api/proxy-manifest?url=${encodeURIComponent(url)}`);
        if (!resp.ok) throw new Error(`HTTP ${resp.status}`);
        const manifest = await resp.json();
        if (stale()) return;
        this.remoteManifest = manifest;
        this.rebuildLibraries();
        const stCount = (manifest.stations || []).length;
        const podCount = this.customEpisodes.length;
        this.lastSyncMessage = this.config.language === "zh"
          ? `已同步 ${stCount} 个电台、${podCount} 期播客并立即生效`
          : `Synced ${stCount} station(s) & ${podCount} podcast(s)`;
      } catch (err) {
        if (stale()) return;
        this.lastSyncMessage = this.config.language === "zh" ? `同步失败：${err.message}` : `Sync error: ${err.message}`;
      }
    } else {
      this.remoteManifest = null;
      this.rebuildLibraries();
      this.lastSyncMessage = this.config.language === "zh" ? "已连接自定义音频目录并生效" : "Connected base audio URL";
    }
    if (window.chrome && window.chrome.webview) {
      window.chrome.webview.postMessage(JSON.stringify({
        type: "remote-sync-status",
        message: this.lastSyncMessage
      }));
    }
    this._emit();
  }

  rebuildLibraries() {
    const map = new Map();
    const episodes = [];
    const scan = this.scanResult || { localStations: {}, cachedStations: {}, localPodcasts: [] };

    // 1. Local OGG/M4A Pack files (highest priority!)
    for (const [sid, lib] of Object.entries(scan.localStations || {})) {
      map.set(sid, { ...lib, sourceStatus: "local" });
    }
    if (Array.isArray(scan.localPodcasts)) {
      episodes.push(...scan.localPodcasts);
    }

    const cachedStations = scan.cachedStations || {};

    // 2. Custom Remote Manifest / Base URL (if enabled)
    if (this.config.useCustomRemoteSource) {
      const rawUrl = (this.config.remoteManifestOrBaseURL || "").trim();
      if (this.remoteManifest && Array.isArray(this.remoteManifest.stations)) {
        const baseStr = this.remoteManifest.baseURL || rawUrl;
        const baseDir = baseStr.toLowerCase().endsWith(".json") ? baseStr.slice(0, baseStr.lastIndexOf("/") + 1) : (baseStr.endsWith("/") ? baseStr : `${baseStr}/`);

        for (const ep of (this.remoteManifest.podcasts || [])) {
          const remoteUrl = /^https?:\/\//i.test(ep.path) ? ep.path : `${baseDir}${ep.path.replace(/^\//, "")}`;
          episodes.push({
            id: ep.id || ep.path,
            showName: ep.showName || "Leonida On Demand",
            title: ep.title,
            host: ep.host || "Leonida Network",
            duration: Number(ep.duration) || 600,
            description: ep.description || "",
            accentHex: "#8B3DFF",
            artworkName: "gta-vi-badge",
            localUrl: null,
            remoteUrl,
            synthGenre: "talkAmbient"
          });
        }

        for (const entry of this.remoteManifest.stations) {
          const sid = resolveStationSlug(entry.id);
          if (map.has(sid)) continue;
          const cachedLib = cachedStations[sid];
          const toClip = (c, kind) => {
            const remoteUrl = /^https?:\/\//i.test(c.path) ? c.path : `${baseDir}${c.path.replace(/^\//, "")}`;
            const localMatch = this._findCachedLocalUrl(cachedLib, c.path);
            return {
              id: c.id || c.path,
              title: c.title,
              artist: c.artist || "",
              kind,
              duration: Number(c.duration) || 180,
              localUrl: localMatch,
              remoteUrl,
              relativePath: c.path,
              byteSize: c.byteSize || 0
            };
          };
          const lib = {
            stationId: sid,
            continuous: entry.continuous ? toClip(entry.continuous, "music") : null,
            tracks: (entry.tracks || []).map((c) => toClip(c, "music")),
            djClips: (entry.dj || []).map((c) => toClip(c, "dj")),
            ads: (entry.ads || []).map((c) => toClip(c, "ad")),
            idents: (entry.idents || []).map((c) => toClip(c, "ident")),
            news: (entry.news || []).map((c) => toClip(c, "news")),
            sourceStatus: "remote"
          };
          const all = this._allClips(lib);
          if (all.length > 0) {
            const cachedCount = all.filter((x) => x.localUrl).length;
            lib.sourceStatus = cachedCount === all.length ? "cached" : "remote";
            map.set(sid, lib);
          }
        }
      } else if (rawUrl && !rawUrl.toLowerCase().endsWith(".json")) {
        const base = rawUrl.endsWith("/") ? rawUrl : `${rawUrl}/`;
        for (const st of this.allStations) {
          if (map.has(st.id)) continue;
          const fileSlug = st.slug || st.id;
          const remoteUrl = `${base}${fileSlug}.m4a`;
          const localMatch = this._findCachedLocalUrl(cachedStations[st.id], `${fileSlug}.m4a`);
          map.set(st.id, {
            stationId: st.id,
            continuous: {
              id: `remote-${st.id}`,
              title: st.name,
              artist: st.hosts,
              kind: st.isTalk ? "talk" : "music",
              duration: st.duration,
              localUrl: localMatch,
              remoteUrl,
              relativePath: `${fileSlug}.m4a`,
              byteSize: 0
            },
            tracks: [], djClips: [], ads: [], idents: [], news: [],
            sourceStatus: localMatch ? "cached" : "remote"
          });
        }
      }
    }

    // 3. Built-in online source across all 12 GTA games (159 stations)
    if (this.config.useGTAMusicFunSource) {
      for (const st of this.allStations) {
        const streamUrl = st.defaultStreamURL || st.fallbackStreamURL;
        if (map.has(st.id) || !streamUrl) continue;
        const fileName = streamUrl.split("/").pop() || `${st.slug || st.id}.m4a`;
        const localMatch = this._findCachedLocalUrl(cachedStations[st.id], fileName);
        map.set(st.id, {
          stationId: st.id,
          continuous: {
            id: `online-${st.id}`,
            title: st.name,
            artist: st.hosts,
            kind: st.isTalk ? "talk" : "music",
            duration: st.duration,
            localUrl: localMatch,
            remoteUrl: streamUrl,
            fallbackRemoteUrl: st.fallbackStreamURL,
            relativePath: fileName,
            byteSize: 0
          },
          tracks: [], djClips: [], ads: [], idents: [], news: [],
          sourceStatus: localMatch ? "cached" : "remote"
        });
      }
    }

    // 4. Offline cache fallback
    for (const [sid, lib] of Object.entries(cachedStations)) {
      if (!map.has(sid) && !isLibraryEmpty(lib)) {
        map.set(sid, { ...lib, sourceStatus: "cached" });
      }
    }

    this.librariesByStation = map;
    this.customEpisodes = episodes;

    // Refresh preview metadata if not playing
    if (!this.isPlaying && this.activeTier === "liveRadio") {
      this._refreshPreviewMetadata();
    } else if (this.isPlaying && this.activeTier === "liveRadio") {
      const lib = this.librariesByStation.get(this.currentStation.id);
      this.currentSourceStatus = lib ? lib.sourceStatus : "demo";
    }
    this._emit();
  }

  _findCachedLocalUrl(cachedLib, relPath) {
    if (!cachedLib) return null;
    const normalize = path => String(path || "").replace(/\\/g, "/").replace(/^\/+/, "").toLowerCase();
    let target = normalize(relPath);
    const prefix = normalize(cachedLib.stationId) + "/";
    if (target.startsWith(prefix)) target = target.slice(prefix.length);
    if (!target) return null;
    const match = this._allClips(cachedLib).find(clip => clip.localUrl && normalize(clip.relativePath) === target);
    return match?.localUrl || null;
  }

  _allClips(lib) {
    if (!lib) return [];
    return [
      ...(lib.continuous ? [lib.continuous] : []),
      ...(lib.tracks || []),
      ...(lib.djClips || []),
      ...(lib.ads || []),
      ...(lib.idents || []),
      ...(lib.news || [])
    ];
  }

  getStationStats(stationId) {
    const lib = this.librariesByStation.get(stationId);
    if (!lib) return { status: "demo", total: 0, cached: 0, lib: null };
    const all = this._allClips(lib);
    return {
      status: lib.sourceStatus,
      total: all.length,
      cached: all.filter((c) => Boolean(c.localUrl)).length,
      lib
    };
  }

  allEpisodes() {
    if (!this.customEpisodes.length) return BUILT_IN_EPISODES;
    const seen = new Set(this.customEpisodes.map((e) => e.id));
    const merged = [...this.customEpisodes];
    for (const ep of BUILT_IN_EPISODES) {
      if (!seen.has(ep.id)) {
        seen.add(ep.id);
        merged.push(ep);
      }
    }
    return merged;
  }

  livePreviewSubtitle(station) {
    const lib = this.librariesByStation.get(station.id);
    const seg = currentSegment(station, lib, this.config.djCadence);
    if (!seg) return station.genre;
    if (seg.artist && seg.artist !== station.name) return `${seg.artist} — ${seg.title}`;
    return seg.title;
  }

  triggerDetentClick() {
    if (!this.config.staticSFXEnabled) return;
    this._ensureAudioGraph();
    this.staticEngine?.triggerDetentClick();
    if (!this.isPlaying) this._scheduleAudioCtxSuspend();
  }

  get isCustomStationControllable() {
    if (this.activeTier !== "liveRadio" || !this.currentStation || !this.currentStation.isCustomStation) return false;
    const lib = this.librariesByStation.get(this.currentStation.id);
    return Boolean(lib && !lib.continuous && Array.isArray(lib.tracks) && lib.tracks.length > 0);
  }

  togglePlayPause() {
    if (!this.isPlaying) {
      if (this.activeTier === "onDemand" && this.currentEpisode) {
        if (this.episodePaused && this.primaryDeck.src) {
          this._ensureAudioGraph();
          this.episodePaused = false;
          this.isPlaying = true;
          this.primaryDeck.play().catch(() => { });
          this._syncTimers();
          this._updateMediaSession();
          this._emit();
        } else this.playEpisode(this.currentEpisode);
      } else if (this.isCustomStationControllable && this.isCustomPaused && this.primaryDeck && this.primaryDeck.src) {
        this._ensureAudioGraph();
        this.isCustomPaused = false;
        this.isPlaying = true;
        if (this.activeOverlaySegment && this.overlayDeck.src) this.overlayDeck.play().catch(() => { });
        this.primaryDeck.play().catch(() => { });
        this._syncTimers();
        this._updateMediaSession();
        this._emit();
      } else {
        this.tuneToStation(this.currentStation, true);
      }
    } else if ((this.activeTier === "onDemand" || this.isCustomStationControllable) && this.primaryDeck?.src) {
      // 已播放或手动定位后，迟到的元数据不能再把进度重置到首次调台的位置。
      if (this.primaryDeck.currentTime > 0) this.primaryDeck._vicePendingSeek = 0;
      this.primaryDeck.pause();
      this.episodePaused = this.activeTier === "onDemand";
      this.isCustomPaused = !this.episodePaused;
      if (this.activeOverlaySegment) this.overlayDeck.pause();
      this.isPlaying = false;
      this.isBuffering = false;
      this._syncTimers();
      this._scheduleAudioCtxSuspend();
      this._updateMediaSession();
      this._emit();
    } else {
      this.turnRadioOff();
    }
  }

  stepCustomTrack(delta) {
    if (!this.isCustomStationControllable) return false;
    this._ensureAudioGraph();
    this._stopOverlayAndTimers();
    this.isCustomPaused = false;
    const lib = this.librariesByStation.get(this.currentStation.id);
    const curIdx = this.activeScheduleIndex != null
      ? this.activeScheduleIndex
      : ((currentSegment(this.currentStation, lib, this.config.djCadence)?.scheduleIndex) || 0);
    const nextSeg = segmentAtIndex(this.currentStation, lib, this.config.djCadence, curIdx + delta);
    if (!nextSeg) return false;
    nextSeg.offsetInSegment = 0;
    if (this.config.staticSFXEnabled) this.staticEngine?.triggerDetentClick();
    this._startLiveSegment(nextSeg, lib, false, 1.0);
    return true;
  }

  seekCustomTrack(sec) {
    if (!this.isCustomStationControllable) return;
    const maxD = Math.max(1, this.customTrackDuration || (this.activeSegment ? this.activeSegment.segmentDuration : 180));
    const clamped = Math.max(0, Math.min(maxD, Number(sec)));
    this.customTrackElapsed = clamped;
    if (this.primaryDeck && this.primaryDeck.src) {
      try { this.primaryDeck.currentTime = clamped; } catch { }
    }
    this._emit();
  }

  skipCustomTrackSeconds(deltaSec) {
    this.seekCustomTrack(this.customTrackElapsed + deltaSec);
  }

  turnRadioOff() {
    this.sleepTimerRemainingSeconds = null;
    this.sleepFadeTriggered = false;
    this.isCustomPaused = this.episodePaused = false;
    this._stopAllAudio();
    this.isPlaying = false;
    this.isBuffering = false;
    this.currentSegmentKind = "off";
    this.currentTrackTitle = this.config.language === "zh" ? "电台已关闭" : "Radio Off";
    this.currentArtist = this.config.language === "zh" ? "桌面广播已静音" : "Desktop Audio Muted";
    this.currentAlbum = "";
    this.currentYear = "";
    this.currentCoverUrl = null;
    this._syncTimers();
    this._scheduleAudioCtxSuspend();
    this._updateMediaSession();
    this._emit();
  }

  tuneToStation(station, playStatic = true) {
    if (!station) return;
    this._ensureAudioGraph();
    this.activeTier = "liveRadio";
    this.currentEpisode = null;
    this.episodePaused = this.isCustomPaused = false;
    this._stopOverlayAndTimers();

    this.currentStation = station;
    this.config.lastStationID = station.id;
    if (!this.config.lastStationByGame) this.config.lastStationByGame = {};
    if (station.gameID) this.config.lastStationByGame[station.gameID] = station.id;
    else if (this.currentGame) this.config.lastStationByGame[this.currentGame.id] = station.id;

    if (playStatic) {
      this.staticFlashCounter++;
    }

    const lib = this.librariesByStation.get(station.id);
    let seg = currentSegment(station, lib, this.config.djCadence);
    if (seg && !seg.isContinuousRecording && (seg.segmentDuration - seg.offsetInSegment) < 3.5) {
      const next = nextSegment(station, lib, this.config.djCadence);
      if (next) seg = next;
    }

    this._startLiveSegment(seg, lib, playStatic, 1.0);
  }

  _startLiveSegment(segment, lib, playStatic, initialVolume) {
    this.activeSegment = segment;
    this.activeScheduleIndex = segment ? segment.scheduleIndex : null;
    this.overlapTriggered = false;
    this.currentTrackTitle = segment ? segment.title : this.currentStation.name;
    this.currentArtist = segment ? segment.artist : this.currentStation.hosts;
    this.currentAlbum = (segment && segment.album) || "";
    this.currentYear = (segment && segment.year) || "";
    this.currentCoverUrl = (segment && segment.coverUrl) || null;
    this.customTrackElapsed = segment ? (segment.offsetInSegment || 0) : 0;
    this.customTrackDuration = segment ? (segment.segmentDuration || 180) : 0;
    this.customTrackIndex = (segment && segment.scheduleIndex != null) ? segment.scheduleIndex : 0;
    this.customTrackCount = (segment && segment.totalTracks) || (lib && lib.tracks ? lib.tracks.length : 0);
    this.currentSegmentKind = segment ? segment.kind : "demo";
    this.currentSourceStatus = lib ? lib.sourceStatus : "demo";
    this.isPlaying = true;

    const clip = segment && segment.clip;
    const url = clip ? (clip.localUrl || clip.remoteUrl) : null;

    if (url) {
      this.demoSynth?.stop();
      const isLocal = url.startsWith("/api/media");
      if (isLocal && playStatic && this.config.staticSFXEnabled) {
        this.staticEngine?.triggerTuningBurst(0.20, true);
      }
      this._playUrlOnPrimary(url, segment.offsetInSegment, segment.segmentDuration, segment.isContinuousRecording, initialVolume, !isLocal && playStatic && this.config.staticSFXEnabled, playStatic, segment);
    } else {
      this.activePlayingUrl = null;
      this.isBuffering = false;
      this.staticEngine?.stopContinuousStatic(0.2);
      if (playStatic && this.config.staticSFXEnabled) {
        this.staticEngine?.triggerTuningBurst(0.24, true);
      }
      this.primaryDeck.pause();
      this.primaryDeck.removeAttribute("src");
      this.primaryDeck.load();
      this.demoSynth?.start(this.currentStation.synthGenre);
    }

    this._syncTimers();
    this._updateMediaSession();
    this._emit();
  }

  _resolvePlayableUrl(rawUrl) {
    if (!rawUrl) return rawUrl;
    if (/^https?:\/\//i.test(rawUrl) && !rawUrl.startsWith(location.origin)) {
      return `/api/proxy-audio?url=${encodeURIComponent(rawUrl)}`;
    }
    return rawUrl;
  }

  _playUrlOnPrimary(url, startOffset, duration, isLooping, initialVolume, startContinuousStatic, includeClick, segment) {
    clearTimeout(this.tuningTimeoutHandle);
    clearTimeout(this.autoCacheHandle);
    this._cancelVolumeRamp(this.primaryDeck);

    this.activePlayingUrl = url;
    this.isBuffering = true;
    const deck = this.primaryDeck;

    const playableUrl = this._resolvePlayableUrl(url);
    deck.crossOrigin = "anonymous";
    deck.loop = Boolean(isLooping);
    this._setDeckVolume(deck, initialVolume);

    if (startContinuousStatic) {
      this.staticEngine?.startContinuousStatic(includeClick);
    }

    deck._vicePendingSeek = startOffset > 1.2 ? startOffset : 0;
    deck._viceSegment = segment;
    deck._viceUrl = url;
    deck._viceCorsRetried = true;

    deck.src = playableUrl;
    deck.load();
    deck.play().catch(() => { });

    this.tuningTimeoutHandle = setTimeout(() => {
      if (this.isPlaying && this.isBuffering && this.activePlayingUrl === url) {
        this._fallbackToDemo();
      }
    }, 30000);
  }

  _bindDeckEvents(deck) {
    deck.addEventListener("loadedmetadata", () => {
      if (deck._vicePendingSeek > 0 && Number.isFinite(deck.duration) && deck.duration > 2) {
        const target = deck.loop ? (deck._vicePendingSeek % deck.duration) : Math.min(deck._vicePendingSeek, deck.duration - 1);
        try { deck.currentTime = Math.max(0, target); } catch { }
        deck._vicePendingSeek = 0;
      }
      if (deck === this.primaryDeck && this.activeTier === "onDemand" && Number.isFinite(deck.duration) && deck.duration > 1) {
        this.episodeDuration = deck.duration;
        this._emit();
      } else if (deck === this.primaryDeck && this.isCustomStationControllable && Number.isFinite(deck.duration) && deck.duration > 1) {
        this.customTrackDuration = deck.duration;
        this._emit();
      }
    });

    deck.addEventListener("playing", () => {
      if (deck === this.primaryDeck) {
        clearTimeout(this.tuningTimeoutHandle);
        this.consecutiveFailures = 0;
        this.isBuffering = false;
        this.staticEngine?.stopContinuousStatic(0.28);
        this._scheduleAutoCacheIfEnabled();
        this._emit();
      }
    });

    deck.addEventListener("ended", () => {
      if (!this.isPlaying) return;
      if (deck === this.primaryDeck) {
        if (this.activeTier === "onDemand") {
          this.stepEpisode(1);
          return;
        }
        if (this.isPrimaryPlayingMusicBed && this.activeOverlaySegment) {
          this._promoteOverlayToPrimary();
          return;
        }
        if (this.activeOverlaySegment) {
          this.primaryDeck.pause();
          return;
        }
        this._advancePrimary();
      } else if (deck === this.overlayDeck && this.activeOverlaySegment) {
        const wasMusicBed = this.isPrimaryPlayingMusicBed;
        const finishedOverlaySeg = this.activeOverlaySegment;
        this.activeOverlaySegment = null;
        this.overlayDeck.pause();
        this.overlayDeck.removeAttribute("src");

        if (wasMusicBed) {
          this.isPrimaryPlayingMusicBed = false;
          this.overlapTriggered = false;
          this._rampDeckVolume(this.primaryDeck, 1.0, 0.7);
        } else {
          this.isPrimaryPlayingMusicBed = false;
          const lib = this.librariesByStation.get(this.currentStation.id);
          const next = finishedOverlaySeg.scheduleIndex != null
            ? segmentAtIndex(this.currentStation, lib, this.config.djCadence, finishedOverlaySeg.scheduleIndex + 1)
            : null;
          if (next) this._startLiveSegment(next, lib, false, 1.0);
          else this.tuneToStation(this.currentStation, false);
        }
      }
    });

    deck.addEventListener("error", () => {
      if (!this.isPlaying || !deck.src) return;
      // Retry remote streams without CORS if server omits Access-Control-Allow-Origin
      if (!deck._viceCorsRetried && deck._viceUrl && /^https?:\/\//i.test(deck._viceUrl)) {
        deck._viceCorsRetried = true;
        deck.removeAttribute("crossOrigin");
        deck.src = deck._viceUrl;
        deck.load();
        deck.play().catch(() => { });
        return;
      }

      if (deck === this.overlayDeck) {
        this.activeOverlaySegment = null;
        this.isPrimaryPlayingMusicBed = false;
        this.overlapTriggered = false;
        this._rampDeckVolume(this.primaryDeck, 1.0, 0.4);
        return;
      }

      clearTimeout(this.tuningTimeoutHandle);
      this.isBuffering = false;
      this.staticEngine?.stopContinuousStatic(0.25);
      this.consecutiveFailures++;

      const seg = deck._viceSegment;
      if (this.activeTier === "liveRadio" && seg && !seg.isContinuousRecording && this.consecutiveFailures < 3) {
        this._advancePrimary();
        return;
      }

      // Automatic R2 -> gtamusic.fun failover for On Demand episodes
      if (this.activeTier === "onDemand" && this.currentEpisode) {
        const fb = this.currentEpisode.fallbackRemoteUrl;
        if (fb && deck._viceUrl !== fb) {
          this._playUrlOnPrimary(fb, this.episodeElapsed, this.currentEpisode.duration, false, 1.0, this.config.staticSFXEnabled, false, null);
          return;
        }
        this._fallbackToDemo();
        return;
      }

      // Automatic R2 -> gtamusic.fun failover for Live Radio
      if (this.activeTier === "liveRadio" && this.config.useGTAMusicFunSource && this.currentStation.fallbackStreamURL && deck._viceUrl !== this.currentStation.fallbackStreamURL) {
        const offset = liveOffset(this.currentStation.duration || 3600);
        this._playUrlOnPrimary(this.currentStation.fallbackStreamURL, offset, this.currentStation.duration, true, 1.0, this.config.staticSFXEnabled, false, seg);
        return;
      }

      this._fallbackToDemo();
    });
  }

  _tickMix250ms() {
    if (!this.isPlaying || this.activeTier !== "liveRadio" || !this.config.djVoiceOverMixEnabled) return;
    if (!this.activeSegment || this.activeSegment.isContinuousRecording) return;

    const deck = this.primaryDeck;
    if (deck.paused || !Number.isFinite(deck.duration) || deck.duration <= 2) return;

    // 1. Primary -> Overlay mix cue (Song -> DJ VoiceOver OR DJ Intro -> Song OR Song -> Song)
    if (!this.overlapTriggered && this.activeScheduleIndex != null) {
      const remaining = deck.duration - deck.currentTime;
      const lib = this.librariesByStation.get(this.currentStation.id);
      const nextSeg = segmentAtIndex(this.currentStation, lib, this.config.djCadence, this.activeScheduleIndex + 1);
      const nextUrl = nextSeg && nextSeg.clip ? (nextSeg.clip.localUrl || nextSeg.clip.remoteUrl) : null;
      const cue = mixCue(this.activeSegment, nextSeg);

      if (cue && nextUrl && remaining <= cue.triggerBeforeEndSeconds && remaining > 0.35) {
        this.overlapTriggered = true;
        if (cue.style === "songIntoDJVoiceOver") {
          this._rampDeckVolume(this.primaryDeck, cue.duckVolume, cue.fadeDuration);
          this._startOverlay(nextSeg, nextUrl, 1.0, false);
          setTimeout(() => {
            if (this.primaryDeck === deck && !deck.paused) {
              this._rampDeckVolume(deck, 0.0, Math.min(2.0, Math.max(0.6, remaining - 0.3)));
            }
          }, Math.max(400, (remaining - 2.0) * 1000));
        } else if (cue.style === "djIntroIntoSong") {
          this._startOverlay(nextSeg, nextUrl, 0.0, true);
          this._rampDeckVolume(this.overlayDeck, cue.duckVolume, 0.7);
        } else if (cue.style === "musicCrossfade") {
          this._rampDeckVolume(this.primaryDeck, 0.0, Math.min(cue.fadeDuration, Math.max(0.8, remaining - 0.15)));
        }
      }
    }

    // 2. If DJ is talking on overlayDeck, sneak incoming song underneath on primaryDeck!
    if (this.activeOverlaySegment && !this.isPrimaryPlayingMusicBed && !this.overlayDeck.paused && Number.isFinite(this.overlayDeck.duration) && this.overlayDeck.duration > 2) {
      const ovRem = this.overlayDeck.duration - this.overlayDeck.currentTime;
      const lib = this.librariesByStation.get(this.currentStation.id);
      const afterDj = this.activeOverlaySegment.scheduleIndex != null
        ? segmentAtIndex(this.currentStation, lib, this.config.djCadence, this.activeOverlaySegment.scheduleIndex + 1)
        : null;
      const cue = mixCue(this.activeOverlaySegment, afterDj);
      const songUrl = afterDj && afterDj.clip ? (afterDj.clip.localUrl || afterDj.clip.remoteUrl) : null;
      if (cue && cue.style === "djIntroIntoSong" && songUrl && ovRem <= cue.triggerBeforeEndSeconds && ovRem > 0.35) {
        this.isPrimaryPlayingMusicBed = true;
        this.activeSegment = afterDj;
        this.activeScheduleIndex = afterDj.scheduleIndex;
        this.overlapTriggered = false;
        this.currentTrackTitle = afterDj.title;
        this.currentArtist = afterDj.artist;
        this.currentAlbum = afterDj.album || "";
        this.currentYear = afterDj.year || "";
        this.currentCoverUrl = afterDj.coverUrl || null;
        this.customTrackIndex = afterDj.scheduleIndex != null ? afterDj.scheduleIndex : 0;
        this.customTrackCount = afterDj.totalTracks || 0;
        this.currentSegmentKind = afterDj.kind;
        this._playUrlOnPrimary(songUrl, 0, afterDj.segmentDuration, false, 0.0, false, false, afterDj);
        this._rampDeckVolume(this.primaryDeck, cue.duckVolume, 0.65);
        this._updateMediaSession();
        this._emit();
      }
    }
  }

  _startOverlay(segment, url, initialVolume, isMusicBed) {
    this.activeOverlaySegment = segment;
    this.isPrimaryPlayingMusicBed = isMusicBed;
    const ov = this.overlayDeck;
    this._cancelVolumeRamp(ov);
    ov.loop = false;
    ov._viceUrl = url;
    ov._viceSegment = segment;
    ov._vicePendingSeek = 0;
    ov._viceCorsRetried = true;
    this._setDeckVolume(ov, initialVolume);
    ov.src = this._resolvePlayableUrl(url);
    ov.load();
    ov.play().then(() => {
      if (!isMusicBed) {
        this.activeSegment = segment;
        this.activeScheduleIndex = segment.scheduleIndex;
        this.currentTrackTitle = segment.title;
        this.currentArtist = segment.artist;
        this.currentAlbum = segment.album || "";
        this.currentYear = segment.year || "";
        this.currentCoverUrl = segment.coverUrl || null;
        this.currentSegmentKind = segment.kind;
        this._updateMediaSession();
        this._emit();
      }
    }).catch(() => { });
  }

  _promoteOverlayToPrimary() {
    const promotedSeg = this.activeOverlaySegment;
    this.primaryDeck.pause();
    this.primaryDeck.removeAttribute("src");

    const tmp = this.primaryDeck;
    this.primaryDeck = this.overlayDeck;
    this.overlayDeck = tmp;

    this.activeOverlaySegment = null;
    this.isPrimaryPlayingMusicBed = false;
    this.overlapTriggered = false;
    this.activeSegment = promotedSeg;
    this.activeScheduleIndex = promotedSeg.scheduleIndex;
    this.currentTrackTitle = promotedSeg.title;
    this.currentArtist = promotedSeg.artist;
    this.currentAlbum = promotedSeg.album || "";
    this.currentYear = promotedSeg.year || "";
    this.currentCoverUrl = promotedSeg.coverUrl || null;
    this.currentSegmentKind = promotedSeg.kind;
    this.isBuffering = false;

    this._rampDeckVolume(this.primaryDeck, 1.0, 0.75);
    this._updateMediaSession();
    this._emit();
  }

  _advancePrimary() {
    const lib = this.librariesByStation.get(this.currentStation.id);
    if (this.activeScheduleIndex != null) {
      const next = segmentAtIndex(this.currentStation, lib, this.config.djCadence, this.activeScheduleIndex + 1);
      if (next) {
        this._startLiveSegment(next, lib, false, 1.0);
        return;
      }
    }
    this.tuneToStation(this.currentStation, false);
  }

  _fallbackToDemo() {
    this.isBuffering = false;
    this.staticEngine?.stopContinuousStatic(0.25);
    this.primaryDeck.pause();
    this.primaryDeck.removeAttribute("src");
    this.activePlayingUrl = null;
    this.currentSourceStatus = "demo";
    const genre = (this.activeTier === "onDemand" && this.currentEpisode)
      ? (this.currentEpisode.synthGenre || "talkAmbient")
      : this.currentStation.synthGenre;
    this.demoSynth?.start(genre);
    this._updateMediaSession();
    this._emit();
  }

  _scheduleAutoCacheIfEnabled() {
    if (!this.config.autoCacheEnabled || this.activeTier !== "liveRadio") return;
    const lib = this.librariesByStation.get(this.currentStation.id);
    if (!lib || lib.sourceStatus === "local") return;
    const clip = this.activeSegment && this.activeSegment.clip;
    if (!clip || clip.localUrl || !clip.remoteUrl) return;

    const sid = this.currentStation.id;
    this.autoCacheHandle = setTimeout(() => {
      if (!this.isPlaying || this.currentStation.id !== sid) return;
      fetch("/api/cache/clip", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ stationId: sid, url: clip.remoteUrl, relativePath: clip.relativePath })
      }).catch(() => { });
    }, 2200);
  }

  async downloadStationOffline(stationId) {
    const lib = this.librariesByStation.get(stationId);
    if (!lib) return;
    const clips = this._allClips(lib)
      .filter((c) => c.remoteUrl && !c.localUrl)
      .map((c) => ({ url: c.remoteUrl, relativePath: c.relativePath }));
    if (clips.length === 0) return;
    this.downloadingStations.add(stationId);
    this._emit();
    try {
      await fetch("/api/cache/station", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ stationId, clips })
      });
    } catch {
      this.downloadingStations.delete(stationId);
      this._emit();
    }
  }

  async clearCache(stationId = "") {
    const resp = await fetch("/api/cache/clear", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ stationId })
    });
    if (resp.ok) {
      const scan = await resp.json();
      this.applyScanResult(scan);
    }
  }

  playEpisode(ep) {
    if (!ep) return;
    this._ensureAudioGraph();
    this._stopOverlayAndTimers();
    this.activeTier = "onDemand";
    this.episodePaused = this.isCustomPaused = false;
    this.currentEpisode = ep;
    this.episodeElapsed = 0;
    this.episodeDuration = ep.duration || 600;
    this.isPlaying = true;
    this.currentTrackTitle = ep.title;
    this.currentArtist = `${ep.showName} • ${ep.host}`;
    this.currentSegmentKind = "talk";
    this.staticFlashCounter++;

    if (this.config.staticSFXEnabled) this.staticEngine?.triggerDetentClick();

    const url = ep.localUrl || ep.remoteUrl;
    if (url) {
      this.demoSynth?.stop();
      this.currentSourceStatus = ep.localUrl ? "local" : "remote";
      this._playUrlOnPrimary(url, 0, ep.duration, false, 1.0, !ep.localUrl && this.config.staticSFXEnabled, false, null);
    } else {
      this.primaryDeck.pause();
      this.primaryDeck.removeAttribute("src");
      this.isBuffering = false;
      this.currentSourceStatus = "demo";
      this.demoSynth?.start(ep.synthGenre || "talkAmbient");
    }
    this._syncTimers();
    this._updateMediaSession();
    this._emit();
  }

  seekEpisode(sec) {
    if (this.activeTier !== "onDemand" || !this.currentEpisode) return;
    const maxD = Math.max(1, this.episodeDuration || this.currentEpisode.duration);
    const clamped = Math.max(0, Math.min(maxD, Number(sec)));
    this.episodeElapsed = clamped;
    if (this.primaryDeck.src) {
      try { this.primaryDeck.currentTime = clamped; } catch { }
    }
    this._emit();
  }

  skipEpisode(delta) {
    this.seekEpisode(this.episodeElapsed + delta);
  }

  stepEpisode(delta) {
    const list = this.allEpisodes();
    if (!list.length) return;
    const idx = this.currentEpisode ? list.findIndex((e) => e.id === this.currentEpisode.id) : -1;
    const nextIdx = idx < 0 ? 0 : (((idx + delta) % list.length) + list.length) % list.length;
    this.playEpisode(list[nextIdx]);
  }

  setSleepTimer(minutes) {
    const mins = Math.floor(Number(minutes) || 0);
    if (mins <= 0) {
      this.sleepTimerRemainingSeconds = null;
      this.sleepFadeTriggered = false;
      if (this.isPlaying) this._setDeckVolume(this.primaryDeck, 1.0);
    } else {
      const clamped = Math.max(1, Math.min(480, mins));
      this.sleepFadeTriggered = false;
      this.sleepTimerRemainingSeconds = clamped * 60;
    }
    this._syncTimers();
    this._broadcastSleepTimer();
    this._emit();
  }

  _broadcastSleepTimer() {
    if (window.chrome && window.chrome.webview) {
      window.chrome.webview.postMessage(JSON.stringify({
        type: "sleep-timer-state",
        remainingSeconds: this.sleepTimerRemainingSeconds
      }));
    }
  }

  _tick1s() {
    // Sleep timer countdown with smooth 3-second fade-out
    if (this.sleepTimerRemainingSeconds != null) {
      const next = this.sleepTimerRemainingSeconds - 1;
      if (next <= 0) {
        this.sleepTimerRemainingSeconds = null;
        this.sleepFadeTriggered = false;
        this._broadcastSleepTimer();
        if (this.isPlaying) this.turnRadioOff();
        else {
          this._syncTimers();
          this._emit();
        }
        return;
      }
      this.sleepTimerRemainingSeconds = next;
      if (next <= 3 && !this.sleepFadeTriggered && this.isPlaying) {
        this.sleepFadeTriggered = true;
        this._rampDeckVolume(this.primaryDeck, 0.0, next);
      }
      this._broadcastSleepTimer();
      this._emit();
    }

    if (!this.isPlaying) return;

    if (this.activeTier === "onDemand" && this.currentEpisode) {
      if (this.primaryDeck.src && Number.isFinite(this.primaryDeck.currentTime)) {
        this.episodeElapsed = this.primaryDeck.currentTime;
      } else {
        this.episodeElapsed = Math.min(this.episodeDuration, this.episodeElapsed + 1);
      }
      this._emit();
      return;
    }

    if (this.isCustomStationControllable) {
      if (this.primaryDeck.src && Number.isFinite(this.primaryDeck.currentTime)) {
        this.customTrackElapsed = this.primaryDeck.currentTime;
        if (Number.isFinite(this.primaryDeck.duration) && this.primaryDeck.duration > 1) {
          this.customTrackDuration = this.primaryDeck.duration;
        }
      }
      this._emit();
      return;
    }

    // Live track title ticker for continuous streams & demo mode
    if (this.activeSegment && (this.activeSegment.isContinuousRecording || !this.activeSegment.clip)) {
      const lib = this.librariesByStation.get(this.currentStation.id);
      const latest = currentSegment(this.currentStation, lib, this.config.djCadence);
      if (latest && (latest.title !== this.currentTrackTitle || latest.artist !== this.currentArtist || latest.kind !== this.currentSegmentKind)) {
        this.currentTrackTitle = latest.title;
        this.currentArtist = latest.artist;
        this.currentSegmentKind = latest.kind;
        this._updateMediaSession();
        this._emit();
      }
    }
  }

  _refreshPreviewMetadata() {
    const lib = this.librariesByStation.get(this.currentStation.id);
    const seg = currentSegment(this.currentStation, lib, this.config.djCadence);
    if (seg) {
      this.currentTrackTitle = seg.title;
      this.currentArtist = seg.artist;
      this.currentAlbum = seg.album || "";
      this.currentYear = seg.year || "";
      this.currentCoverUrl = seg.coverUrl || null;
      this.customTrackIndex = seg.scheduleIndex != null ? seg.scheduleIndex : 0;
      this.customTrackCount = seg.totalTracks || (lib && lib.tracks ? lib.tracks.length : 0);
      this.customTrackElapsed = seg.offsetInSegment || 0;
      this.customTrackDuration = seg.segmentDuration || 180;
      this.currentSegmentKind = this.isPlaying ? seg.kind : "off";
    }
    this.currentSourceStatus = lib ? lib.sourceStatus : "demo";
  }

  _setDeckVolume(deck, vol) {
    const clamped = Math.max(0, Math.min(1, vol));
    const node = this.deckAudioNodes.get(deck);
    if (node && this.audioCtx) {
      node.gain.gain.cancelScheduledValues(this.audioCtx.currentTime);
      node.gain.gain.setValueAtTime(clamped, this.audioCtx.currentTime);
      deck.volume = 1.0;
    } else {
      deck.volume = clamped * (this.config.volume ?? 0.85);
    }
  }

  _rampDeckVolume(deck, targetVol, durationSec) {
    this._cancelVolumeRamp(deck);
    const clamped = Math.max(0, Math.min(1, targetVol));
    const node = this.deckAudioNodes.get(deck);
    if (node && this.audioCtx) {
      const now = this.audioCtx.currentTime;
      node.gain.gain.cancelScheduledValues(now);
      node.gain.gain.setValueAtTime(node.gain.gain.value, now);
      node.gain.gain.linearRampToValueAtTime(clamped, now + Math.max(0.05, durationSec));
      return;
    }
    const start = deck.volume;
    const end = clamped * (this.config.volume ?? 0.85);
    const steps = Math.max(4, Math.floor(durationSec / 0.04));
    let i = 0;
    const id = setInterval(() => {
      i++;
      deck.volume = Math.max(0, Math.min(1, start + (end - start) * (i / steps)));
      if (i >= steps) {
        clearInterval(id);
        this.volumeRamps.delete(deck);
      }
    }, (durationSec * 1000) / steps);
    this.volumeRamps.set(deck, id);
  }

  _cancelVolumeRamp(deck) {
    const id = this.volumeRamps.get(deck);
    if (id) {
      clearInterval(id);
      this.volumeRamps.delete(deck);
    }
  }

  _stopOverlayAndTimers() {
    clearTimeout(this.tuningTimeoutHandle);
    clearTimeout(this.autoCacheHandle);
    this._cancelVolumeRamp(this.primaryDeck);
    this._cancelVolumeRamp(this.overlayDeck);
    this.overlayDeck.pause();
    this.overlayDeck.removeAttribute("src");
    this.activeOverlaySegment = null;
    this.isPrimaryPlayingMusicBed = false;
    this.overlapTriggered = false;
  }

  _stopAllAudio() {
    this._stopOverlayAndTimers();
    this.primaryDeck.pause();
    this.primaryDeck.removeAttribute("src");
    this.primaryDeck.load();
    this.activePlayingUrl = null;
    this.demoSynth?.stop();
    this.staticEngine?.stopContinuousStatic(0.12);
  }

  _setupMediaSession() {
    if (!("mediaSession" in navigator)) return;
    navigator.mediaSession.setActionHandler("play", () => { if (!this.isPlaying) this.togglePlayPause(); });
    navigator.mediaSession.setActionHandler("pause", () => { if (this.isPlaying) this.togglePlayPause(); });
    navigator.mediaSession.setActionHandler("nexttrack", () => {
      if (this.activeTier === "onDemand") this.stepEpisode(1);
      else if (this.isCustomStationControllable) this.stepCustomTrack(1);
      else window.dispatchEvent(new CustomEvent("vice-step-station", { detail: 1 }));
    });
    navigator.mediaSession.setActionHandler("previoustrack", () => {
      if (this.activeTier === "onDemand") this.stepEpisode(-1);
      else if (this.isCustomStationControllable) this.stepCustomTrack(-1);
      else window.dispatchEvent(new CustomEvent("vice-step-station", { detail: -1 }));
    });
  }

  _sendMiniArt(key) {
    if (!this.config.miniPlayerEnabled || !key || !key.startsWith("/") || key.startsWith("//")) { this.miniArtKey = null; return; }
    if (this.miniArtKey === key) return;
    this.miniArtKey = key;
    const image = new Image();
    image.onload = () => {
      if (this.miniArtKey !== key || !this.config.miniPlayerEnabled) return;
      const canvas = document.createElement("canvas");
      canvas.width = canvas.height = 192;
      const factor = 192 / Math.max(1, image.naturalWidth, image.naturalHeight);
      const w = image.naturalWidth * factor, h = image.naturalHeight * factor;
      canvas.getContext("2d").drawImage(image, (192 - w) / 2, (192 - h) / 2, w, h);
      window.chrome.webview.postMessage(JSON.stringify({ type:"mini-art", key, png:canvas.toDataURL("image/png").split(",")[1] }));
    };
    image.onerror = () => { if (this.miniArtKey === key) this.miniArtKey = null; };
    image.src = key;
  }

  _updateMediaSession() {
    if ("mediaSession" in navigator && typeof MediaMetadata !== "undefined") {
      navigator.mediaSession.playbackState = this.isPlaying ? "playing" : "paused";
      if (this.activeTier === "onDemand" && this.currentEpisode) {
        const art = `${location.origin}/assets/StationLogos/${this.currentEpisode.artworkName || "gta-vi-badge"}.png`;
        navigator.mediaSession.metadata = new MediaMetadata({
          title: this.currentEpisode.title,
          artist: `${this.currentEpisode.showName} • ${this.currentEpisode.host}`,
          album: "Vice Radio On Demand",
          artwork: [{ src: art, sizes: "512x512", type: "image/png" }]
        });
      } else {
        const art = `${location.origin}${this.currentCoverUrl || this.currentStation.logoUrl}`;
        const albumMeta = this.currentAlbum
          ? (this.currentYear ? `${this.currentAlbum} (${this.currentYear})` : this.currentAlbum)
          : this.currentStation.name;
        navigator.mediaSession.metadata = new MediaMetadata({
          title: this.currentTrackTitle,
          artist: this.isPlaying ? (this.currentArtist || `${this.currentStation.name} (${this.currentStation.frequency})`) : "Vice Radio",
          album: albumMeta,
          artwork: [{ src: art, sizes: "512x512" }]
        });
      }
    }
    if (window.chrome && window.chrome.webview) {
      const ep = this.activeTier === "onDemand" && this.currentEpisode;
      const st = this.currentStation;
      const artKey = ep ? "/assets/StationLogos/" + (ep.artworkName || "gta-vi-badge") + ".png" : (this.currentCoverUrl || st?.logoUrl || "");
      window.chrome.webview.postMessage(JSON.stringify({
        type: "now-playing",
        artKey,
        artist: ep ? ep.host : this.currentArtist,
        isPlaying: this.isPlaying,
        gameId: this.currentGame ? this.currentGame.id : "vi",
        station: ep ? ep.showName : ((this.config.language === "zh" && st?.zhName) || st?.name || "Vice Radio"),
        track: ep ? ep.title : this.currentTrackTitle,
        sleepTimerRemainingSeconds: this.sleepTimerRemainingSeconds
      }));
      this._sendMiniArt(artKey);
    }
  }

  _emit() {
    if (this.onStateChange) this.onStateChange();
  }
}
