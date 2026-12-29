package com.leonida.viceradio.audio

import com.leonida.viceradio.model.AudioClip
import com.leonida.viceradio.model.BroadcastSegmentKind
import com.leonida.viceradio.model.DJCadence
import com.leonida.viceradio.model.RadioStation
import com.leonida.viceradio.model.StationAudioLibrary
import com.leonida.viceradio.model.SynthGenre
import com.leonida.viceradio.model.TimedTrack
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class BroadcastTimelineEngineTest {

    private val sampleStation = RadioStation(
        id = "flash-fm",
        name = "Flash FM",
        frequency = "102.5 FM",
        genre = "Pop & Dance Hits",
        hosts = "Robyn and Alex Consani",
        duration = 1000.0,
        accentHex = "#FF4F7A",
        secondaryHex = "#FF9F43",
        isTalk = false,
        isUnlockable = false,
        logoFilename = "flash-fm.png",
        timedTracks = listOf(
            TimedTrack(0.0, "Artist A — Song One"),
            TimedTrack(200.0, "Artist B — Song Two"),
            TimedTrack(500.0, "Commercial Break")
        ),
        songList = emptyList(),
        synthGenre = SynthGenre.SYNTH_POP,
        defaultStreamUrl = null
    )

    @Test
    fun liveOffsetWrapsDeterministically() {
        assertEquals(50.0, BroadcastTimelineEngine.liveOffset(1000.0, 2050.0), 0.0001)
        assertEquals(0.0, BroadcastTimelineEngine.liveOffset(0.0, 1234.0), 0.0001)
    }

    @Test
    fun trackAtUsesBinarySearch() {
        val t1 = BroadcastTimelineEngine.trackAt(sampleStation.timedTracks, 250.0)
        assertNotNull(t1)
        assertEquals("Artist B — Song Two", t1!!.title)
    }

    @Test
    fun stepStationWrapsBothDirections() {
        val ids = listOf("flash-fm", "v-rock", "vcrr")
        assertEquals(2, BroadcastTimelineEngine.stepStation(ids, "flash-fm", -1))
        assertEquals(0, BroadcastTimelineEngine.stepStation(ids, "vcrr", +1))
    }

    @Test
    fun scheduleReflectsCacheChangesAndReplacementTracks() {
        val station = sampleStation.copy(shuffle = false)
        val tracks = List(3) { i ->
            AudioClip("t$i", "Song $i", "Artist", BroadcastSegmentKind.MUSIC, 180.0, null, null, "$i.m4a")
        }
        val library = StationAudioLibrary(station.id, tracks = tracks)
        fun middle(lib: StationAudioLibrary) = BroadcastTimelineEngine.segment(station, lib, DJCadence.MUSIC_ONLY, 1)?.clip
        assertEquals(tracks[1], middle(library))
        val cached = tracks[1].withLocalPath("/cache/1.m4a")
        assertEquals(cached, middle(library.copy(tracks = listOf(tracks[0], cached, tracks[2]))))
        assertEquals(tracks[1], middle(library))
        val replacement = tracks[1].copy(id = "new", duration = 50.0)
        val updated = library.copy(tracks = listOf(tracks[0], replacement, tracks[2]))
        assertEquals(replacement, middle(updated))
        val wrapped = BroadcastTimelineEngine.currentSegment(station, updated, DJCadence.MUSIC_ONLY, nowSeconds = 411.0)
        assertEquals(0, wrapped.scheduleIndex)
        assertEquals(1.0, wrapped.offsetInSegment, 0.001)
    }

    @Test
    fun songSpecificIntrosNeverBecomeGenericBanter() {
        val song = AudioClip("song", "Café Night", "Artist", BroadcastSegmentKind.MUSIC, 180.0, null, null, "song.m4a")
        val dj = AudioClip("dj", "DJ Intro - Another Song", "Host", BroadcastSegmentKind.DJ, 7.0, null, null, "dj.m4a")
        fun schedule(intro: AudioClip) = BroadcastTimelineEngine.buildDynamicSchedule(
            sampleStation, StationAudioLibrary(sampleStation.id, tracks = listOf(song), djClips = listOf(intro)),
            DJCadence.FREQUENT
        )
        assertEquals(listOf(song), schedule(dj))
        assertEquals(listOf(song), schedule(dj.copy(title = "Station", relativePath = "dj-intro-other.m4a")))
        val matched = dj.copy(title = "DJ Intro - Artist - Cafe_Night 01")
        assertEquals(listOf(matched, song), schedule(matched))
    }

    @Test
    fun mixCueTriggersVoiceOverDuckingOnSongToDJAndIntroToSong() {
        val songSeg = ResolvedBroadcastSegment(
            clip = AudioClip("s1", "Track 1", "Artist", BroadcastSegmentKind.MUSIC, 210.0, null, null, "s1.m4a"),
            title = "Track 1",
            artist = "Artist",
            kind = BroadcastSegmentKind.MUSIC,
            offsetInSegment = 0.0,
            segmentDuration = 210.0,
            isContinuousRecording = false,
            scheduleIndex = 0
        )
        val djSeg = ResolvedBroadcastSegment(
            clip = AudioClip("dj1", "DJ Banter", "Host", BroadcastSegmentKind.DJ, 10.0, null, null, "dj1.m4a"),
            title = "DJ Banter",
            artist = "Host",
            kind = BroadcastSegmentKind.DJ,
            offsetInSegment = 0.0,
            segmentDuration = 10.0,
            isContinuousRecording = false,
            scheduleIndex = 1
        )
        val cue1 = BroadcastTimelineEngine.mixCue(songSeg, djSeg)
        assertNotNull(cue1)
        assertEquals(RadioMixCue.Style.SONG_INTO_DJ_VOICE_OVER, cue1!!.style)
        assertEquals(0.34f, cue1.duckVolume, 0.001f)

        val cue2 = BroadcastTimelineEngine.mixCue(djSeg, songSeg)
        assertNotNull(cue2)
        assertEquals(RadioMixCue.Style.DJ_INTRO_INTO_SONG, cue2!!.style)
    }

    @Test
    fun buildDynamicScheduleInterleavesIdentsDJAndAds() {
        val lib = StationAudioLibrary(
            stationId = "flash-fm",
            tracks = List(4) { i ->
                AudioClip("t$i", "Song $i", "Artist", BroadcastSegmentKind.MUSIC, 180.0, null, null, "tracks/t$i.m4a")
            },
            djClips = listOf(AudioClip("d0", "DJ Talk", "Host", BroadcastSegmentKind.DJ, 12.0, null, null, "dj/d0.m4a")),
            ads = listOf(AudioClip("a0", "Ad 1", "Ad", BroadcastSegmentKind.AD, 20.0, null, null, "ads/a0.m4a")),
            idents = listOf(AudioClip("i0", "Flash FM ID", "ID", BroadcastSegmentKind.IDENT, 6.0, null, null, "idents/i0.m4a"))
        )
        val schedule = BroadcastTimelineEngine.buildDynamicSchedule(sampleStation, lib, DJCadence.FREQUENT)
        assertTrue(schedule.any { it.kind == BroadcastSegmentKind.MUSIC })
        assertTrue(schedule.any { it.kind == BroadcastSegmentKind.DJ })
        assertTrue(schedule.any { it.kind == BroadcastSegmentKind.AD })
        assertTrue(schedule.any { it.kind == BroadcastSegmentKind.IDENT })
    }

    @Test
    fun staticNoiseEngineGeneratesFilteredBurstWithoutClipping() {
        val burst = StaticNoiseEngine.renderBurstSamples(durationMs = 240L, includeClick = true)
        assertTrue(burst.size > 8000)
        var peak = 0f
        for (v in burst) peak = maxOf(peak, kotlin.math.abs(v))
        assertTrue("Expected audible static burst peak > 0.02, got $peak", peak > 0.02f)
        assertTrue("Expected non-clipping burst peak <= 0.96, got $peak", peak <= 0.96f)
    }

    @Test
    fun sleepCountdownFormattingAndCompactVehicleDecode() {
        assertEquals("15:00", com.leonida.viceradio.audio.RadioUiState.formatSleepCountdown(900))
        assertEquals("1:01:01", com.leonida.viceradio.audio.RadioUiState.formatSleepCountdown(3661))

        val compact = """{"v":1,"l":1,"mk":"tesla","md":"model y","ch":"JUNIPER","yr":"2025","sc":2,"tr":2,"pr":"¥263,500","ft":"贯穿式尾灯","cl":"SUV"}"""
        val out = com.leonida.viceradio.scanner.VehicleIdentifierService.decodeScanOutcome(compact)
        assertTrue(out is com.leonida.viceradio.scanner.VehicleDecodeOutcome.Vehicle)
        val v = (out as com.leonida.viceradio.scanner.VehicleDecodeOutcome.Vehicle).result
        assertEquals("TESLA", v.make)
        assertEquals("MODEL Y", v.model)
        assertEquals(false, v.isLockedStatus)
        assertEquals("已解锁", v.accessStatus)

        val noCar = com.leonida.viceradio.scanner.VehicleIdentifierService.decodeScanOutcome("""{"v":0}""")
        assertTrue(noCar is com.leonida.viceradio.scanner.VehicleDecodeOutcome.NotAVehicle)
    }

    @Test
    fun builtInPodcastsMapToAll7R2MirrorEpisodes() {
        val episodes = com.leonida.viceradio.model.RadioCatalog.builtInEpisodes
        assertEquals(7, episodes.size)
        val expectedIds = listOf(
            "drunk-kings",
            "final-act",
            "fuck-marry-murder",
            "the-safe-trap",
            "vice-city-true-stories",
            "the-sniper-of-la-perle",
            "thrillbilly-mud-club-radio"
        )
        assertEquals(expectedIds, episodes.map { it.id })
        episodes.forEach { ep ->
            assertTrue(ep.remoteUrl?.startsWith("https://audio.gtamusic.fun/stations/") == true)
            assertTrue(ep.fallbackRemoteUrl?.startsWith("https://audio.gtamusic.fun/stations/") == true)
        }
    }

    @Test
    fun scannerSoundSynthesizesAudiblePcmAndContourHandlesWhiteCar() {
        for (id in com.leonida.viceradio.scanner.ScannerSoundEngine.SoundID.entries) {
            val pcm = com.leonida.viceradio.scanner.ScannerSoundEngine.synthesizeShortArray(id)
            assertTrue("Expected non-empty PCM for $id", pcm.size > 1000)
            var peak = 0
            for (s in pcm) peak = maxOf(peak, kotlin.math.abs(s.toInt()))
            assertTrue("Expected audible peak for $id, got $peak", peak > 3000)
        }

        // Build a synthetic minimal RIFF/WAVE payload and verify chunk parser extracts data cleanly
        val payload = ByteArray(16) { it.toByte() }
        val wav = java.io.ByteArrayOutputStream().apply {
            write("RIFF".toByteArray(Charsets.US_ASCII))
            write(byteArrayOf(36, 0, 0, 0))
            write("WAVE".toByteArray(Charsets.US_ASCII))
            write("fmt ".toByteArray(Charsets.US_ASCII))
            write(byteArrayOf(16, 0, 0, 0, 1, 0, 1, 0, 0x44, 0xAC.toByte(), 0, 0, 0x88.toByte(), 0x58, 1, 0, 2, 0, 16, 0))
            write("data".toByteArray(Charsets.US_ASCII))
            write(byteArrayOf(16, 0, 0, 0))
            write(payload)
        }.toByteArray()
        val parsed = com.leonida.viceradio.scanner.ScannerSoundEngine.parseWavDataChunk(wav)
        assertNotNull(parsed)
        assertEquals(16, parsed!!.size)

        // Low-contrast bright white car over light-gray screen background must still produce solid center alpha
        val w = 72
        val h = 108
        val pixels = IntArray(w * h) { idx ->
            val x = idx % w
            val y = idx / w
            if (x in 16..56 && y in 36..72) 0xFFF5F6FA.toInt() else 0xFFD2D5DC.toInt()
        }
        val (maskPx, _) = com.leonida.viceradio.scanner.VehicleContourExtractor.computeContourAlphaGrid(pixels, w, h)
        var coreOpaque = 0
        var centralTotal = 0
        for (y in (h * 0.28f).toInt()..(h * 0.72f).toInt()) {
            for (x in (w * 0.16f).toInt()..(w * 0.84f).toInt()) {
                centralTotal++
                val alpha = (maskPx[y * w + x] ushr 24) and 0xFF
                if (alpha >= 160) coreOpaque++
            }
        }
        assertTrue("Expected >= 10% core opaque alpha, got $coreOpaque / $centralTotal", coreOpaque * 10 >= centralTotal)
    }

    @Test
    fun selfRadioSequentialOrderAndVisionEndpointNormalization() {
        val tracks = (1..5).map { i ->
            AudioClip(
                id = "self-$i",
                title = "Track $i",
                artist = "Band",
                kind = BroadcastSegmentKind.MUSIC,
                duration = 180.0,
                localPath = null,
                remoteUrl = null,
                relativePath = "0$i.mp3",
                album = "Leonida Sessions",
                year = "2026"
            )
        }
        val lib = StationAudioLibrary(stationId = "custom-1", tracks = tracks)
        val seqStation = sampleStation.copy(id = "custom-1", isCustomStation = true, shuffle = false)
        val seqList = BroadcastTimelineEngine.buildDynamicSchedule(seqStation, lib, DJCadence.MUSIC_ONLY)
        assertEquals(listOf("self-1", "self-2", "self-3", "self-4", "self-5"), seqList.map { it.id })

        val seg = BroadcastTimelineEngine.segment(seqStation, lib, DJCadence.MUSIC_ONLY, 0)
        assertNotNull(seg)
        assertEquals("Leonida Sessions", seg!!.album)
        assertEquals("2026", seg.year)
        assertEquals(5, seg.totalTracks)

        assertEquals(
            "https://api.openai.com/v1/chat/completions",
            com.leonida.viceradio.scanner.ScannerSettingsStore.normalizeVisionChatUrl("https://api.openai.com/v1")
        )
        assertTrue(
            com.leonida.viceradio.scanner.ScannerSettingsStore.defaultVisionPrompt(true, com.leonida.viceradio.scanner.ScannerCurrency.CNY)
                .contains("\"mk\"")
        )
    }

    @Test
    fun continuousCachedRecordingPreserves247TimedTracksevenUnder20Minutes() {
        val shortTimedStation = sampleStation.copy(
            id = "gta1:head-radio",
            duration = 720.0,
            timedTracks = listOf(
                TimedTrack(0.0, "Artist A — Song A"),
                TimedTrack(240.0, "Artist B — Song B")
            )
        )
        val cachedContinuous = AudioClip(
            id = "cached-head",
            title = "Head Radio",
            artist = "",
            kind = BroadcastSegmentKind.MUSIC,
            duration = 720.0,
            localPath = "/data/user/0/com.leonida.viceradio/files/radio_cache/stations/gta1__head-radio/stream.m4a",
            remoteUrl = null,
            relativePath = "stream.m4a"
        )
        val lib = StationAudioLibrary(
            stationId = shortTimedStation.id,
            continuous = cachedContinuous,
            sourceStatus = com.leonida.viceradio.model.StationSourceStatus.CACHED_OFFLINE
        )
        val seg = BroadcastTimelineEngine.currentSegment(shortTimedStation, lib, DJCadence.BALANCED, nowSeconds = 300.0)
        assertTrue(seg.isContinuousRecording)
        assertEquals("Song B", seg.title)
        assertEquals("Artist B", seg.artist)
    }
}
