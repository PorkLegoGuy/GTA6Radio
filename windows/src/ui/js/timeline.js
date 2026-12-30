// Exact 1:1 port of GTA6Radio/Audio/BroadcastTimelineEngine.swift

const MASK_64 = (1n << 64n) - 1n;
const FNV_OFFSET = 14695981039346656037n;
const FNV_PRIME = 1099511628211n;
const LCG_MULT = 6364136223846793005n;
const LCG_INC = 1442695040888963407n;

class SeededGenerator {
  constructor(seedBig) {
    this.state = seedBig === 0n ? 0x9E3779B97F4A7C15n : (seedBig & MASK_64);
  }
  next() {
    this.state = (this.state * LCG_MULT + LCG_INC) & MASK_64;
    return this.state;
  }
}

function stableSeed(text) {
  const bytes = new TextEncoder().encode(String(text || ""));
  let hash = FNV_OFFSET;
  for (const b of bytes) {
    hash ^= BigInt(b);
    hash = (hash * FNV_PRIME) & MASK_64;
  }
  return hash;
}

function deterministicShuffle(items, rng) {
  if (!items || items.length <= 1) return items ? items.slice() : [];
  const copy = items.slice();
  for (let i = copy.length - 1; i >= 1; i--) {
    const j = Number(rng.next() % BigInt(i + 1));
    if (i !== j) {
      const tmp = copy[i];
      copy[i] = copy[j];
      copy[j] = tmp;
    }
  }
  return copy;
}

export function liveOffset(duration, nowMs = Date.now()) {
  if (!Number.isFinite(duration) || duration <= 0) return 0;
  const t = (nowMs / 1000) % duration;
  return t >= 0 ? t : t + duration;
}

export function parseArtistAndTrack(rawTitle) {
  const title = String(rawTitle || "");
  for (const sep of [" — ", " - ", " – "]) {
    const idx = title.indexOf(sep);
    if (idx >= 0) {
      return {
        artist: title.slice(0, idx).trim(),
        track: title.slice(idx + sep.length).trim()
      };
    }
  }
  return { artist: "", track: title };
}

export function isCommercialOrBreak(title) {
  const lower = String(title || "").toLowerCase();
  return lower.includes("commercial") || lower.includes("advert") || lower.includes("break");
}

export function trackAt(tracks, timeSec) {
  if (!tracks || tracks.length === 0) return null;
  let lo = 0;
  let hi = tracks.length - 1;
  let found = null;
  while (lo <= hi) {
    const mid = (lo + hi) >> 1;
    if (tracks[mid].t <= timeSec) {
      found = tracks[mid];
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  return found;
}

export function stepStationIndex(ids, currentId, delta) {
  const count = ids.length;
  if (count === 0) return -1;
  const idx = ids.indexOf(currentId);
  if (idx < 0) return delta >= 0 ? 0 : count - 1;
  return (((idx + delta) % count) + count) % count;
}

function isSongIntroClip(clip) {
  const t = String(clip.title || "").toLowerCase();
  const p = String(clip.relativePath || "").toLowerCase();
  return t.startsWith("dj intro -") || t.includes("intro - ") || p.includes("dj-intro-") || p.includes("dj intro");
}

function isSongOutroClip(clip) {
  const t = String(clip.title || "").toLowerCase();
  const p = String(clip.relativePath || "").toLowerCase();
  return t.startsWith("dj outro -") || t.includes("outro - ") || p.includes("dj-outro-") || p.includes("dj outro");
}

function isIntoAdsClip(clip) {
  const t = String(clip.title || "").toLowerCase();
  const p = String(clip.relativePath || "").toLowerCase();
  return t.includes("into ads") || t.includes("into_ads") || p.includes("into-ads") || p.includes("into_ads");
}

function isIntoNewsClip(clip) {
  const t = String(clip.title || "").toLowerCase();
  const p = String(clip.relativePath || "").toLowerCase();
  return t.includes("into news") || t.includes("into_news") || p.includes("into-news") || p.includes("into_news");
}

export function normalizeForMatch(raw) {
  return String(raw || "")
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase()
    .replace(/_/g, " ")
    .replace(/['’]/g, "")
    .replace(/[^a-z0-9]+/g, " ")
    .trim();
}

function matchingDJClip(track, candidates, rng) {
  if (!candidates || candidates.length === 0) return null;
  const normTitle = normalizeForMatch(track.title);
  if (normTitle.length < 3) return null;
  const paddedTitle = ` ${normTitle} `;
  const stopWords = new Set(["feat", "and", "the"]);
  const artistTokens = normalizeForMatch(track.artist)
    .split(" ")
    .filter((tok) => tok.length >= 3 && !stopWords.has(tok));

  const matches = candidates.filter((clip) => {
    const normClip = normalizeForMatch(clip.title);
    const paddedClip = ` ${normClip} `;
    const titleMatched = paddedClip.includes(paddedTitle) || (normTitle.length >= 8 && normClip.includes(normTitle));
    if (!titleMatched) return false;
    if (normTitle.length < 7 && artistTokens.length > 0) {
      return artistTokens.some((tok) => paddedClip.includes(` ${tok} `));
    }
    return true;
  });

  if (matches.length === 0) return null;
  const pick = Number(rng.next() % BigInt(matches.length));
  return matches[pick];
}

export function buildDynamicSchedule(station, library, cadence) {
  const rng = new SeededGenerator(stableSeed(station.id));
  const shouldShuffle = station.shuffle !== false;
  const tracks = shouldShuffle ? deterministicShuffle(library.tracks || [], rng) : (library.tracks || []).slice();
  const allDJs = shouldShuffle ? deterministicShuffle(library.djClips || [], rng) : (library.djClips || []).slice();
  const allAds = shouldShuffle ? deterministicShuffle(library.ads || [], rng) : (library.ads || []).slice();
  const idents = shouldShuffle ? deterministicShuffle(library.idents || [], rng) : (library.idents || []).slice();
  const news = shouldShuffle ? deterministicShuffle(library.news || [], rng) : (library.news || []).slice();

  if (tracks.length === 0) {
    const combined = [...allDJs, ...allAds, ...idents, ...news];
    return combined;
  }
  if (cadence === "musicOnly") return tracks;

  const songSpecificIntros = allDJs.filter(isSongIntroClip);
  const songSpecificOutros = allDJs.filter(isSongOutroClip);
  const generalDJs = allDJs.filter((c) => !isSongIntroClip(c) && !isSongOutroClip(c));

  const intoAdClips = allAds.filter(isIntoAdsClip);
  const commercialClips = allAds.filter((c) => !isIntoAdsClip(c));
  const intoNewsClips = news.filter(isIntoNewsClip);
  const actualNewsClips = news.filter((c) => !isIntoNewsClip(c));

  const schedule = [];
  let djIdx = 0, intoAdIdx = 0, adIdx = 0, identIdx = 0, intoNewsIdx = 0, newsIdx = 0;

  const djEvery = cadence === "frequent" ? 1 : 2;
  const adEvery = cadence === "frequent" ? 2 : 3;
  const identEvery = cadence === "frequent" ? 1 : 2;
  const newsEvery = cadence === "frequent" ? 3 : 5;

  for (let i = 0; i < tracks.length; i++) {
    const track = tracks[i];
    if (idents.length > 0 && i % identEvery === 0) {
      schedule.push(idents[identIdx++ % idents.length]);
    }
    const intro = matchingDJClip(track, songSpecificIntros, rng);
    if (intro) {
      schedule.push(intro);
    } else if (generalDJs.length > 0 && i % djEvery === 0) {
      schedule.push(generalDJs[djIdx++ % generalDJs.length]);
    }

    schedule.push(track);

    const outro = matchingDJClip(track, songSpecificOutros, rng);
    if (outro) {
      schedule.push(outro);
    }

    if ((commercialClips.length > 0 || intoAdClips.length > 0) && (i + 1) % adEvery === 0) {
      if (intoAdClips.length > 0) schedule.push(intoAdClips[intoAdIdx++ % intoAdClips.length]);
      if (commercialClips.length > 0) {
        schedule.push(commercialClips[adIdx++ % commercialClips.length]);
        if (cadence === "frequent" && commercialClips.length > 1) {
          schedule.push(commercialClips[adIdx++ % commercialClips.length]);
        }
      }
      if (idents.length > 0) schedule.push(idents[identIdx++ % idents.length]);
    }

    if ((actualNewsClips.length > 0 || intoNewsClips.length > 0) && (i + 1) % newsEvery === 0) {
      if (intoNewsClips.length > 0) schedule.push(intoNewsClips[intoNewsIdx++ % intoNewsClips.length]);
      if (actualNewsClips.length > 0) schedule.push(actualNewsClips[newsIdx++ % actualNewsClips.length]);
    }
  }
  return schedule;
}

// 扫描或缓存完成后会生成新曲库，旧曲库和对应节目表可一起回收。
const scheduleCache = new WeakMap();

function getCachedSchedule(station, library, cadence) {
  const shufFlag = station.shuffle !== false ? "1" : "0";
  const key = `${station.id}|${cadence}|${shufFlag}`;
  const sig = `${(library.tracks || []).length}:${(library.djClips || []).length}:${(library.ads || []).length}:${(library.idents || []).length}:${(library.news || []).length}:${library.tracks?.[0]?.id || ""}:${library.tracks?.[library.tracks.length - 1]?.id || ""}`;
  const hit = scheduleCache.get(library);
  if (hit && hit.key === key && hit.sig === sig) return hit;

  const clips = buildDynamicSchedule(station, library, cadence);
  const cumulativeEndTimes = [];
  let running = 0;
  for (const clip of clips) {
    running += Math.max(1.0, Number(clip.duration) || 180);
    cumulativeEndTimes.push(running);
  }
  const built = { key, sig, clips, cumulativeEndTimes, totalDuration: running };
  scheduleCache.set(library, built);
  return built;
}

function scheduleIndexForOffset(endTimes, offset) {
  if (!endTimes.length) return 0;
  let lo = 0;
  let hi = endTimes.length - 1;
  while (lo < hi) {
    const mid = (lo + hi) >> 1;
    if (endTimes[mid] <= offset) lo = mid + 1;
    else hi = mid;
  }
  return lo;
}

export function isLibraryEmpty(lib) {
  if (!lib) return true;
  return !lib.continuous
    && !(lib.tracks && lib.tracks.length)
    && !(lib.djClips && lib.djClips.length)
    && !(lib.ads && lib.ads.length)
    && !(lib.idents && lib.idents.length)
    && !(lib.news && lib.news.length);
}

export function currentSegment(station, library, cadence, nowMs = Date.now()) {
  if (!station) return null;

  // 1. Continuous recording
  if (library && library.continuous) {
    const cont = library.continuous;
    const totalDuration = cont.duration > 0 ? cont.duration : Math.max(station.duration || 1800, 1800);
    const offset = liveOffset(totalDuration, nowMs);
    const timed = trackAt(station.timedTracks, offset);
    if (timed) {
      const parsed = parseArtistAndTrack(timed.title);
      const kind = isCommercialOrBreak(timed.title) ? "ad" : (station.isTalk ? "talk" : "music");
      return {
        clip: cont,
        title: parsed.track,
        artist: parsed.artist || station.name,
        kind,
        offsetInSegment: offset,
        segmentDuration: totalDuration,
        isContinuousRecording: true,
        scheduleIndex: null
      };
    }
    return {
      clip: cont,
      title: cont.title || station.name,
      artist: cont.artist || station.name,
      kind: station.isTalk ? "talk" : "music",
      offsetInSegment: offset,
      segmentDuration: totalDuration,
      isContinuousRecording: true,
      scheduleIndex: null
    };
  }

  // 2. Multi-file GTA dynamic director (tracks + DJ + ads + idents + news)
  if (library && !isLibraryEmpty(library)) {
    const cached = getCachedSchedule(station, library, cadence);
    if (cached.totalDuration > 0 && cached.clips.length > 0) {
      const cursor = liveOffset(cached.totalDuration, nowMs);
      const idx = scheduleIndexForOffset(cached.cumulativeEndTimes, cursor);
      const clip = cached.clips[idx];
      const segStart = idx === 0 ? 0 : cached.cumulativeEndTimes[idx - 1];
      return {
        clip,
        title: clip.title,
        artist: clip.artist || station.name,
        album: clip.album || "",
        year: clip.year || "",
        coverUrl: clip.coverUrl || null,
        kind: clip.kind || "music",
        offsetInSegment: Math.max(0, cursor - segStart),
        segmentDuration: Math.max(1.0, Number(clip.duration) || 180),
        isContinuousRecording: false,
        scheduleIndex: idx,
        totalTracks: cached.clips.length
      };
    }
  }

  // 3. Built-in demo synced to real GTA VI tracklist
  const demoDuration = station.duration > 0 ? station.duration : 3600;
  const offset = liveOffset(demoDuration, nowMs);
  const timed = trackAt(station.timedTracks, offset);
  if (timed) {
    const parsed = parseArtistAndTrack(timed.title);
    return {
      clip: null,
      title: parsed.track,
      artist: parsed.artist || station.name,
      kind: "demo",
      offsetInSegment: offset,
      segmentDuration: demoDuration,
      isContinuousRecording: false,
      scheduleIndex: null
    };
  }
  if (station.songList && station.songList.length > 0) {
    const slot = 210;
    const index = Math.floor((nowMs / 1000) / slot) % station.songList.length;
    const parsed = parseArtistAndTrack(station.songList[index]);
    return {
      clip: null,
      title: parsed.track,
      artist: parsed.artist || station.name,
      kind: "demo",
      offsetInSegment: (nowMs / 1000) % slot,
      segmentDuration: slot,
      isContinuousRecording: false,
      scheduleIndex: null
    };
  }
  return {
    clip: null,
    title: station.isTalk ? "Live Broadcast" : station.genre,
    artist: station.hosts || station.name,
    kind: "demo",
    offsetInSegment: 0,
    segmentDuration: 240,
    isContinuousRecording: false,
    scheduleIndex: null
  };
}

export function segmentAtIndex(station, library, cadence, index) {
  if (!station || !library || isLibraryEmpty(library) || library.continuous) return null;
  const cached = getCachedSchedule(station, library, cadence);
  if (!cached.clips.length) return null;
  const count = cached.clips.length;
  const wrapped = ((index % count) + count) % count;
  const clip = cached.clips[wrapped];
  return {
    clip,
    title: clip.title,
    artist: clip.artist || station.name,
    album: clip.album || "",
    year: clip.year || "",
    coverUrl: clip.coverUrl || null,
    kind: clip.kind || "music",
    offsetInSegment: 0,
    segmentDuration: Math.max(1.0, Number(clip.duration) || 180),
    isContinuousRecording: false,
    scheduleIndex: wrapped,
    totalTracks: count
  };
}

export function nextSegment(station, library, cadence, nowMs = Date.now()) {
  if (!station || !library || isLibraryEmpty(library) || library.continuous) return null;
  const cached = getCachedSchedule(station, library, cadence);
  if (cached.clips.length <= 1 || cached.totalDuration <= 0) return null;
  const cursor = liveOffset(cached.totalDuration, nowMs);
  const idx = scheduleIndexForOffset(cached.cumulativeEndTimes, cursor);
  return segmentAtIndex(station, library, cadence, idx + 1);
}

export function mixCue(current, next) {
  if (!current || !next || current.isContinuousRecording || next.isContinuousRecording) return null;

  // Song -> DJ voice-over / Ident: duck music bed while DJ speaks over outro
  if (current.kind === "music" && (next.kind === "dj" || next.kind === "ident") && current.segmentDuration >= 30) {
    const lead = Math.min(Math.max(4.5, next.segmentDuration * 0.65), Math.min(10.0, current.segmentDuration * 0.14));
    return { style: "songIntoDJVoiceOver", triggerBeforeEndSeconds: lead, duckVolume: 0.34, fadeDuration: 0.85 };
  }

  // DJ Intro / Ident -> Song ("hitting the post"): sneak song intro under DJ tail
  if ((current.kind === "dj" || current.kind === "ident") && next.kind === "music" && current.segmentDuration >= 3.0) {
    const rawLead = Math.min(Math.max(2.2, current.segmentDuration * 0.45), 5.5);
    const clampedLead = Math.min(rawLead, Math.max(0.8, current.segmentDuration - 1.2));
    return { style: "djIntroIntoSong", triggerBeforeEndSeconds: clampedLead, duckVolume: 0.34, fadeDuration: 0.80 };
  }

  // Song -> Song: tight 2.5s club-style tail blend
  if (current.kind === "music" && next.kind === "music" && current.segmentDuration >= 30) {
    return { style: "musicCrossfade", triggerBeforeEndSeconds: 2.5, duckVolume: 0.0, fadeDuration: 2.2 };
  }

  return null;
}
