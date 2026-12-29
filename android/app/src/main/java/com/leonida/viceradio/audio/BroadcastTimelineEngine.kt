package com.leonida.viceradio.audio

import com.leonida.viceradio.model.AudioClip
import com.leonida.viceradio.model.BroadcastSegmentKind
import com.leonida.viceradio.model.DJCadence
import com.leonida.viceradio.model.RadioStation
import com.leonida.viceradio.model.StationAudioLibrary
import com.leonida.viceradio.model.TimedTrack
import java.text.Normalizer
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.max
import kotlin.math.min

data class ResolvedBroadcastSegment(
    val clip: AudioClip?,
    val title: String,
    val artist: String,
    val kind: BroadcastSegmentKind,
    val offsetInSegment: Double,
    val segmentDuration: Double,
    val isContinuousRecording: Boolean,
    val scheduleIndex: Int? = null,
    val album: String = "",
    val year: String = "",
    val totalTracks: Int = 0
)

data class RadioMixCue(
    val style: Style,
    val triggerBeforeEndSeconds: Double,
    val duckVolume: Float,
    val fadeDuration: Double
) {
    enum class Style {
        SONG_INTO_DJ_VOICE_OVER,
        DJ_INTRO_INTO_SONG,
        MUSIC_CROSSFADE
    }
}

object BroadcastTimelineEngine {

    private data class CachedSchedule(
        val library: StationAudioLibrary,
        val clips: List<AudioClip>,
        val cumulativeEndTimes: DoubleArray,
        val totalDuration: Double
    )

    private val scheduleCache = ConcurrentHashMap<String, CachedSchedule>()

    fun liveOffset(duration: Double, nowSeconds: Double = System.currentTimeMillis() / 1000.0): Double {
        if (!duration.isFinite() || duration <= 0.0) return 0.0
        val t = nowSeconds % duration
        return if (t >= 0.0) t else t + duration
    }

    fun catchUp(start: Double, elapsedMs: Double, duration: Double, loop: Boolean): Double {
        val t = max(0.0, start + max(0.0, elapsedMs) / 1000.0)
        if (!duration.isFinite() || duration <= 0.0) return t
        return if (loop) t % duration else min(t, duration)
    }

    fun trackAt(tracks: List<TimedTrack>, time: Double): TimedTrack? {
        if (tracks.isEmpty()) return null
        var lo = 0
        var hi = tracks.size - 1
        var found: TimedTrack? = null
        while (lo <= hi) {
            val mid = (lo + hi) ushr 1
            if (tracks[mid].t <= time) {
                found = tracks[mid]
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        return found
    }

    fun stepStation(ids: List<String>, currentId: String?, delta: Int): Int {
        val count = ids.size
        if (count <= 0) return -1
        val idx = currentId?.let { ids.indexOf(it) } ?: -1
        if (idx < 0) return if (delta >= 0) 0 else count - 1
        return (((idx + delta) % count) + count) % count
    }

    fun currentSegment(
        station: RadioStation,
        library: StationAudioLibrary?,
        cadence: DJCadence,
        nowSeconds: Double = System.currentTimeMillis() / 1000.0
    ): ResolvedBroadcastSegment {
        val continuous = library?.continuous
        if (continuous != null) {
            val totalDuration = if (continuous.duration > 0.0) continuous.duration else max(station.duration, 1800.0)
            val offset = liveOffset(totalDuration, nowSeconds)
            val track = trackAt(station.timedTracks, offset)
            if (track != null) {
                val (artist, songTitle) = track.parsedArtistAndTrack()
                val kind = when {
                    track.isCommercialOrBreak -> BroadcastSegmentKind.AD
                    station.isTalk -> BroadcastSegmentKind.TALK
                    else -> BroadcastSegmentKind.MUSIC
                }
                return ResolvedBroadcastSegment(
                    clip = continuous,
                    title = songTitle,
                    artist = artist.ifEmpty { station.name },
                    kind = kind,
                    offsetInSegment = offset,
                    segmentDuration = totalDuration,
                    isContinuousRecording = true
                )
            }
            return ResolvedBroadcastSegment(
                clip = continuous,
                title = continuous.title,
                artist = continuous.artist.ifEmpty { station.name },
                kind = if (station.isTalk) BroadcastSegmentKind.TALK else BroadcastSegmentKind.MUSIC,
                offsetInSegment = offset,
                segmentDuration = totalDuration,
                isContinuousRecording = true
            )
        }

        if (library != null && !library.isEmpty) {
            val cached = cachedSchedule(station, library, cadence)
            if (cached.totalDuration > 0.0 && cached.clips.isNotEmpty()) {
                val cursor = liveOffset(cached.totalDuration, nowSeconds)
                val idx = scheduleIndex(cached.cumulativeEndTimes, cursor)
                if (idx < cached.clips.size) {
                    val clip = cached.clips[idx]
                    val segStart = if (idx == 0) 0.0 else cached.cumulativeEndTimes[idx - 1]
                    val dur = max(1.0, clip.duration)
                    return ResolvedBroadcastSegment(
                        clip = clip,
                        title = clip.title,
                        artist = clip.artist.ifEmpty { station.name },
                        kind = clip.kind,
                        offsetInSegment = max(0.0, cursor - segStart),
                        segmentDuration = dur,
                        isContinuousRecording = false,
                        scheduleIndex = idx,
                        album = clip.album,
                        year = clip.year,
                        totalTracks = cached.clips.size
                    )
                }
            }
        }

        val demoDuration = if (station.duration > 0.0) station.duration else 3600.0
        val offset = liveOffset(demoDuration, nowSeconds)
        val track = trackAt(station.timedTracks, offset)
        if (track != null) {
            val (artist, songTitle) = track.parsedArtistAndTrack()
            return ResolvedBroadcastSegment(
                clip = null,
                title = songTitle,
                artist = artist.ifEmpty { station.name },
                kind = BroadcastSegmentKind.DEMO,
                offsetInSegment = offset,
                segmentDuration = demoDuration,
                isContinuousRecording = false
            )
        }

        if (station.songList.isNotEmpty()) {
            val slotLength = 210.0
            val index = ((nowSeconds / slotLength).toInt() % station.songList.size + station.songList.size) % station.songList.size
            val entry = TimedTrack(0.0, station.songList[index])
            val (artist, songTitle) = entry.parsedArtistAndTrack()
            return ResolvedBroadcastSegment(
                clip = null,
                title = songTitle,
                artist = artist.ifEmpty { station.name },
                kind = BroadcastSegmentKind.DEMO,
                offsetInSegment = liveOffset(slotLength, nowSeconds),
                segmentDuration = slotLength,
                isContinuousRecording = false
            )
        }

        return ResolvedBroadcastSegment(
            clip = null,
            title = if (station.isTalk) "Live Broadcast" else station.genre,
            artist = station.hosts.ifEmpty { station.name },
            kind = BroadcastSegmentKind.DEMO,
            offsetInSegment = 0.0,
            segmentDuration = 240.0,
            isContinuousRecording = false
        )
    }

    fun nextSegment(
        station: RadioStation,
        library: StationAudioLibrary?,
        cadence: DJCadence,
        nowSeconds: Double = System.currentTimeMillis() / 1000.0
    ): ResolvedBroadcastSegment? {
        if (library == null || library.isEmpty || library.continuous != null) return null
        val cached = cachedSchedule(station, library, cadence)
        if (cached.clips.size <= 1 || cached.totalDuration <= 0.0) return null
        val cursor = liveOffset(cached.totalDuration, nowSeconds)
        val idx = scheduleIndex(cached.cumulativeEndTimes, cursor)
        val nextIdx = (idx + 1) % cached.clips.size
        val clip = cached.clips[nextIdx]
        return ResolvedBroadcastSegment(
            clip = clip,
            title = clip.title,
            artist = clip.artist.ifEmpty { station.name },
            kind = clip.kind,
            offsetInSegment = 0.0,
            segmentDuration = max(1.0, clip.duration),
            isContinuousRecording = false,
            scheduleIndex = nextIdx,
            album = clip.album,
            year = clip.year,
            totalTracks = cached.clips.size
        )
    }

    fun segment(
        station: RadioStation,
        library: StationAudioLibrary?,
        cadence: DJCadence,
        atIndex: Int
    ): ResolvedBroadcastSegment? {
        if (library == null || library.isEmpty || library.continuous != null) return null
        val cached = cachedSchedule(station, library, cadence)
        if (cached.clips.isEmpty()) return null
        val count = cached.clips.size
        val wrapped = ((atIndex % count) + count) % count
        val clip = cached.clips[wrapped]
        return ResolvedBroadcastSegment(
            clip = clip,
            title = clip.title,
            artist = clip.artist.ifEmpty { station.name },
            kind = clip.kind,
            offsetInSegment = 0.0,
            segmentDuration = max(1.0, clip.duration),
            isContinuousRecording = false,
            scheduleIndex = wrapped,
            album = clip.album,
            year = clip.year,
            totalTracks = cached.clips.size
        )
    }

    fun upcomingSegments(
        station: RadioStation,
        library: StationAudioLibrary?,
        cadence: DJCadence,
        fromIndex: Int?,
        count: Int,
        nowSeconds: Double = System.currentTimeMillis() / 1000.0
    ): List<ResolvedBroadcastSegment> {
        if (count <= 0 || library == null || library.isEmpty) return emptyList()
        if (library.continuous != null) {
            return listOf(currentSegment(station, library, cadence, nowSeconds))
        }
        val cached = cachedSchedule(station, library, cadence)
        if (cached.clips.isEmpty()) return emptyList()
        val baseIdx = fromIndex ?: run {
            val cursor = liveOffset(max(1.0, cached.totalDuration), nowSeconds)
            scheduleIndex(cached.cumulativeEndTimes, cursor)
        }
        val limit = min(count, cached.clips.size)
        return (0 until limit).mapNotNull { offset ->
            segment(station, library, cadence, baseIdx + offset)
        }
    }

    fun mixCue(
        current: ResolvedBroadcastSegment,
        next: ResolvedBroadcastSegment?
    ): RadioMixCue? {
        if (current.isContinuousRecording || next == null || next.isContinuousRecording) return null

        if (current.kind == BroadcastSegmentKind.MUSIC &&
            (next.kind == BroadcastSegmentKind.DJ || next.kind == BroadcastSegmentKind.IDENT) &&
            current.segmentDuration >= 30.0
        ) {
            val lead = min(max(4.5, next.segmentDuration * 0.65), min(10.0, current.segmentDuration * 0.14))
            return RadioMixCue(
                style = RadioMixCue.Style.SONG_INTO_DJ_VOICE_OVER,
                triggerBeforeEndSeconds = lead,
                duckVolume = 0.34f,
                fadeDuration = 0.85
            )
        }

        if ((current.kind == BroadcastSegmentKind.DJ || current.kind == BroadcastSegmentKind.IDENT) &&
            next.kind == BroadcastSegmentKind.MUSIC &&
            current.segmentDuration >= 3.0
        ) {
            val rawLead = min(max(2.2, current.segmentDuration * 0.45), 5.5)
            val clampedLead = min(rawLead, max(0.8, current.segmentDuration - 1.2))
            return RadioMixCue(
                style = RadioMixCue.Style.DJ_INTRO_INTO_SONG,
                triggerBeforeEndSeconds = clampedLead,
                duckVolume = 0.34f,
                fadeDuration = 0.80
            )
        }

        if (current.kind == BroadcastSegmentKind.MUSIC &&
            next.kind == BroadcastSegmentKind.MUSIC &&
            current.segmentDuration >= 30.0
        ) {
            return RadioMixCue(
                style = RadioMixCue.Style.MUSIC_CROSSFADE,
                triggerBeforeEndSeconds = 2.5,
                duckVolume = 0.0f,
                fadeDuration = 2.2
            )
        }

        return null
    }

    fun buildDynamicSchedule(
        station: RadioStation,
        library: StationAudioLibrary,
        cadence: DJCadence
    ): List<AudioClip> {
        val rng = SeededGenerator(stableSeed(station.id))

        val tracks = if (station.shuffle) deterministicShuffle(library.tracks, rng) else library.tracks
        val allDJs = deterministicShuffle(library.djClips, rng)
        val allAds = deterministicShuffle(library.ads, rng)
        val idents = deterministicShuffle(library.idents, rng)
        val news = deterministicShuffle(library.news, rng)

        if (tracks.isEmpty()) {
            val combined = allDJs + allAds + idents + news
            return combined.ifEmpty { library.allClips }
        }
        if (cadence == DJCadence.MUSIC_ONLY) return tracks

        // Never use a song-specific announcement as generic banter for another track.
        val songIntros = allDJs.filter { it.isSongCue("intro") }.map(::DjCandidate)
        val songOutros = allDJs.filter { it.isSongCue("outro") }.map(::DjCandidate)
        val generalDJs = allDJs.filterNot { it.isSongCue("intro") || it.isSongCue("outro") }

        val intoAdClips = allAds.filter { isIntoAdsClip(it) }
        val commercialClips = allAds.filter { !isIntoAdsClip(it) }

        val schedule = ArrayList<AudioClip>()
        var djIdx = 0
        var intoAdIdx = 0
        var adIdx = 0
        var identIdx = 0
        var newsIdx = 0

        val djEvery = if (cadence == DJCadence.FREQUENT) 1 else 2
        val adEvery = if (cadence == DJCadence.FREQUENT) 2 else 3
        val identEvery = if (cadence == DJCadence.FREQUENT) 3 else 4
        val newsEvery = if (cadence == DJCadence.FREQUENT) 4 else 6

        tracks.forEachIndexed { i, track ->
            if (idents.isNotEmpty() && i % identEvery == 0) {
                schedule += idents[identIdx % idents.size]
                identIdx++
            }

            val matchingIntro = matchingDJClip(track, songIntros, rng)
            if (matchingIntro != null) {
                schedule += matchingIntro
            } else if (generalDJs.isNotEmpty() && i % djEvery == 0) {
                schedule += generalDJs[djIdx % generalDJs.size]
                djIdx++
            }

            schedule += track

            val matchingOutro = matchingDJClip(track, songOutros, rng)
            if (matchingOutro != null) {
                schedule += matchingOutro
            }

            if (commercialClips.isNotEmpty() && (i + 1) % adEvery == 0) {
                if (intoAdClips.isNotEmpty()) {
                    schedule += intoAdClips[intoAdIdx % intoAdClips.size]
                    intoAdIdx++
                }
                schedule += commercialClips[adIdx % commercialClips.size]
                adIdx++
                if (cadence == DJCadence.FREQUENT && commercialClips.size > 1) {
                    schedule += commercialClips[adIdx % commercialClips.size]
                    adIdx++
                }
                if (idents.isNotEmpty()) {
                    schedule += idents[identIdx % idents.size]
                    identIdx++
                }
            }

            if (news.isNotEmpty() && (i + 1) % newsEvery == 0) {
                schedule += news[newsIdx % news.size]
                newsIdx++
            }
        }
        return schedule
    }

    private fun isIntoAdsClip(clip: AudioClip): Boolean {
        val lowerTitle = clip.title.lowercase()
        val lowerPath = clip.relativePath.lowercase()
        return lowerTitle.contains("into ads") ||
            lowerTitle.contains("into_ads") ||
            lowerPath.contains("into-ads") ||
            lowerPath.contains("into_ads")
    }

    private fun AudioClip.isSongCue(kind: String): Boolean =
        title.startsWith("dj $kind -", ignoreCase = true) || title.contains("$kind - ", ignoreCase = true) ||
            relativePath.contains("dj-$kind-", ignoreCase = true)

    private val marksAndApostrophes = Regex("""[\p{M}'’]""")
    private val separators = Regex("""[^\p{L}\p{N}]+""")
    private val artistStopWords = setOf("feat", "and", "the")

    private fun normalizeForMatch(raw: String): String = Normalizer.normalize(raw, Normalizer.Form.NFD)
        .lowercase().replace(marksAndApostrophes, "").replace(separators, " ").trim()

    private class DjCandidate(val clip: AudioClip) {
        val paddedTitle = " " + normalizeForMatch(clip.title) + " "
    }

    private fun matchingDJClip(track: AudioClip, candidates: List<DjCandidate>, rng: SeededGenerator): AudioClip? {
        if (candidates.isEmpty()) return null
        val title = normalizeForMatch(track.title)
        if (title.length < 3) return null
        val needle = " $title "
        val artistTokens = if (title.length < 7) {
            normalizeForMatch(track.artist).split(' ').filter { it.length >= 3 && it !in artistStopWords }
        } else emptyList()
        val matches = candidates.filter { candidate ->
            val text = candidate.paddedTitle
            (needle in text || (title.length >= 8 && title in text)) &&
                (artistTokens.isEmpty() || artistTokens.any { " $it " in text })
        }
        if (matches.isEmpty()) return null
        return matches[(rng.next() % matches.size.toULong()).toInt()].clip
    }

    private fun stableSeed(text: String): ULong {
        var hash = 14695981039346656037UL
        for (byte in text.toByteArray(Charsets.UTF_8)) {
            hash = hash xor byte.toUByte().toULong()
            hash *= 1099511628211UL
        }
        return hash
    }

    private fun cachedSchedule(
        station: RadioStation,
        library: StationAudioLibrary,
        cadence: DJCadence
    ): CachedSchedule {
        val key = "${station.id}|${cadence.key}|${if (station.shuffle) 1 else 0}"
        // The manager publishes a new immutable library on every cache update or rescan.
        scheduleCache[key]?.let { if (it.library === library) return it }

        val clips = buildDynamicSchedule(station, library, cadence)
        val endTimes = DoubleArray(clips.size)
        var running = 0.0
        for (i in clips.indices) {
            running += max(1.0, clips[i].duration)
            endTimes[i] = running
        }
        val built = CachedSchedule(library, clips, endTimes, running)
        scheduleCache[key] = built
        return built
    }

    private fun scheduleIndex(cumulativeEndTimes: DoubleArray, offset: Double): Int {
        if (cumulativeEndTimes.isEmpty()) return 0
        var lo = 0
        var hi = cumulativeEndTimes.size - 1
        while (lo < hi) {
            val mid = (lo + hi) ushr 1
            if (cumulativeEndTimes[mid] <= offset) lo = mid + 1 else hi = mid
        }
        return lo
    }

    private fun <T> deterministicShuffle(items: List<T>, rng: SeededGenerator): List<T> {
        if (items.size <= 1) return items
        val copy = items.toMutableList()
        for (i in copy.size - 1 downTo 1) {
            val j = (rng.next() % (i + 1).toULong()).toInt()
            if (i != j) {
                val tmp = copy[i]
                copy[i] = copy[j]
                copy[j] = tmp
            }
        }
        return copy
    }

    private class SeededGenerator(seed: ULong) {
        private var state: ULong = if (seed == 0UL) 0x9E3779B97F4A7C15UL else seed
        fun next(): ULong {
            state = state * 6364136223846793005UL + 1442695040888963407UL
            return state
        }
    }
}
