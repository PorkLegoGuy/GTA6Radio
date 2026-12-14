package com.leonida.viceradio.audio

import android.content.ComponentName
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.LruCache
import androidx.core.content.ContextCompat
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import com.google.common.util.concurrent.ListenableFuture
import java.io.ByteArrayOutputStream
import com.leonida.viceradio.model.BroadcastSegmentKind
import com.leonida.viceradio.model.DJCadence
import com.leonida.viceradio.model.GTAGame
import com.leonida.viceradio.model.OnDemandEpisode
import com.leonida.viceradio.model.RadioCatalog
import com.leonida.viceradio.model.RadioDisplayMode
import com.leonida.viceradio.model.RadioStation
import com.leonida.viceradio.model.RadioTier
import com.leonida.viceradio.model.StationSourceStatus
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

data class RadioUiState(
    val games: List<GTAGame> = emptyList(),
    val currentGame: GTAGame? = null,
    val stations: List<RadioStation> = emptyList(),
    val currentStation: RadioStation? = null,
    val isPlaying: Boolean = false,
    val isBuffering: Boolean = false,
    val isScrubbingSelector: Boolean = false,
    val currentTrackTitle: String = "",
    val currentArtist: String = "",
    val currentSegmentKind: BroadcastSegmentKind = BroadcastSegmentKind.OFF,
    val currentSourceStatus: StationSourceStatus = StationSourceStatus.BUILT_IN_DEMO,
    val activeTier: RadioTier = RadioTier.LIVE_RADIO,
    val displayMode: RadioDisplayMode = RadioDisplayMode.GTA6_CAROUSEL,
    val djCadence: DJCadence = DJCadence.BALANCED,
    val staticSfxEnabled: Boolean = true,
    val djVoiceOverMixEnabled: Boolean = true,
    val showBackdropSlideshow: Boolean = true,
    val favoriteStationIds: Set<String> = emptySet(),
    val currentEpisode: OnDemandEpisode? = null,
    val episodeElapsed: Double = 0.0,
    val isChinese: Boolean = true,
    val staticFlashCounter: Int = 0,
    val sleepTimerRemainingSeconds: Int? = null
) {
    val isRadioMuted: Boolean
        get() = !isPlaying

    val isSleepTimerActive: Boolean
        get() = sleepTimerRemainingSeconds != null

    val sleepTimerFormattedRemaining: String
        get() = formatSleepCountdown(sleepTimerRemainingSeconds ?: 0)

    companion object {
        fun formatSleepCountdown(seconds: Int): String {
            val clamped = maxOf(0, seconds)
            val h = clamped / 3600
            val m = (clamped % 3600) / 60
            val s = clamped % 60
            return if (h > 0) "%d:%02d:%02d".format(h, m, s) else "%02d:%02d".format(m, s)
        }
    }
}

class RadioController private constructor(private val appContext: Context) {

    private val prefs = appContext.getSharedPreferences("vice_radio_prefs", Context.MODE_PRIVATE)
    private val mainScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    val libraryManager = RadioLibraryManager(appContext) { _state.value.isChinese }
    private val staticNoise = StaticNoiseEngine()
    private val demoSynth = ProceduralDemoSynth()

    val primaryPlayer: ExoPlayer = ExoPlayer.Builder(appContext)
        .setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(C.USAGE_MEDIA)
                .setContentType(C.AUDIO_CONTENT_TYPE_MUSIC)
                .build(),
            true
        )
        .setHandleAudioBecomingNoisy(true)
        .setWakeMode(C.WAKE_MODE_NETWORK)
        .build()

    private val djOverlayPlayer: ExoPlayer = ExoPlayer.Builder(appContext)
        .setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(C.USAGE_MEDIA)
                .setContentType(C.AUDIO_CONTENT_TYPE_SPEECH)
                .build(),
            false
        )
        .build()

    private val _state = MutableStateFlow(RadioUiState())
    val state: StateFlow<RadioUiState> = _state.asStateFlow()

    private var activeSegment: ResolvedBroadcastSegment? = null
    private var activePlayingUri: String? = null
    private var overlapTriggeredForSegment = false
    private var tuningStartedAtMs = 0L
    private var pendingAutoSeekSeconds: Double? = null
    private var pendingContinuousLoop = false
    private var pendingSegmentDuration = 0.0

    private var tuningTimeoutJob: Job? = null
    private var autoCacheTriggerJob: Job? = null
    private var overlayStopJob: Job? = null
    private var tickerJob: Job? = null
    private var primaryRampJob: Job? = null
    private var overlayRampJob: Job? = null
    private var mediaControllerFuture: ListenableFuture<MediaController>? = null
    private var boundMediaController: MediaController? = null
    private val artworkBytesCache = LruCache<String, ByteArray>(8)
    private var sleepFadeTriggered = false
    private var sleepTickSubCounter = 0
    @Volatile
    private var isOverlayCurrentlyPlaying = false

    init {
        val isZh = prefs.getString("gta6.language", null)?.let { it == "zh" }
            ?: appContext.resources.configuration.locales[0].language.startsWith("zh")
        val games = RadioCatalog.loadGames(appContext)
        val defaultGame = games.firstOrNull { it.id == "vi" } ?: games.last()
        val allStations = games.flatMap { it.stations }
        libraryManager.initialize(allStations)

        val savedFavs = prefs.getStringSet("gta6.favorites", emptySet())?.toSet() ?: emptySet()
        val lastStationId = prefs.getString("gta.lastStation.${defaultGame.id}", null)
            ?: prefs.getString("gta6.lastStationID", null)
        val initialStation = defaultGame.stations.firstOrNull { it.id == lastStationId } ?: defaultGame.stations.firstOrNull()

        _state.value = RadioUiState(
            games = games,
            currentGame = defaultGame,
            stations = defaultGame.stations,
            currentStation = initialStation,
            displayMode = RadioDisplayMode.fromKey(prefs.getString("gta6.displayMode", null)),
            djCadence = DJCadence.fromKey(prefs.getString("gta6.djCadence", null)),
            staticSfxEnabled = prefs.getBoolean("gta6.staticSFXEnabled", true),
            djVoiceOverMixEnabled = prefs.getBoolean("gta6.djVoiceOverMixEnabled", true),
            showBackdropSlideshow = prefs.getBoolean("gta6.showBackdropSlideshow", true),
            favoriteStationIds = savedFavs,
            currentTrackTitle = if (isZh) "点击播放开始调频" else "Press Play to Tune",
            isChinese = isZh
        )

        attachPlayerListeners()
        refreshMetadataPreviewOnly()
        startTicker()
    }

    fun enterGame(game: GTAGame, autoPlay: Boolean = true) {
        val lastId = prefs.getString("gta.lastStation.${game.id}", null)
        val target = game.stations.firstOrNull { it.id == lastId } ?: game.stations.firstOrNull()
        val nextTier = if (!game.hasOnDemand && _state.value.activeTier == RadioTier.ON_DEMAND) {
            RadioTier.LIVE_RADIO
        } else {
            _state.value.activeTier
        }
        _state.value = _state.value.copy(
            currentGame = game,
            stations = game.stations,
            currentStation = target,
            activeTier = nextTier
        )
        if (target != null) {
            if (autoPlay) {
                tuneToStation(target, playStatic = true)
            } else {
                refreshMetadataPreviewOnly()
            }
        }
    }

    private fun attachPlayerListeners() {
        primaryPlayer.addListener(object : Player.Listener {
            override fun onPlaybackStateChanged(playbackState: Int) {
                when (playbackState) {
                    Player.STATE_READY -> {
                        if (primaryPlayer.playWhenReady && _state.value.isPlaying) {
                            confirmPrimaryPlaybackStarted()
                        }
                    }
                    Player.STATE_ENDED -> advanceFromPrimaryEnd()
                }
            }

            override fun onIsPlayingChanged(isPlayingNow: Boolean) {
                if (isPlayingNow && primaryPlayer.playbackState == Player.STATE_READY && _state.value.isPlaying) {
                    confirmPrimaryPlaybackStarted()
                }
            }

            override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
                if (!playWhenReady && _state.value.isPlaying &&
                    (reason == Player.PLAY_WHEN_READY_CHANGE_REASON_AUDIO_FOCUS_LOSS ||
                        reason == Player.PLAY_WHEN_READY_CHANGE_REASON_AUDIO_BECOMING_NOISY)
                ) {
                    stopDualDeckOverlayAndTimers()
                    demoSynth.stop()
                    staticNoise.stop()
                    _state.value = _state.value.copy(isPlaying = false, isBuffering = false)
                } else if (playWhenReady && !_state.value.isPlaying &&
                    reason == Player.PLAY_WHEN_READY_CHANGE_REASON_USER_REQUEST
                ) {
                    _state.value = _state.value.copy(isPlaying = true)
                }
            }

            override fun onPlayerError(error: PlaybackException) {
                fallbackAfterNetworkFailure()
            }
        })

        djOverlayPlayer.addListener(object : Player.Listener {
            override fun onIsPlayingChanged(isPlayingNow: Boolean) {
                isOverlayCurrentlyPlaying = isPlayingNow
                if (!isPlayingNow && !sleepFadeTriggered && _state.value.isPlaying) {
                    rampVolume(primaryPlayer, target = 1.0f, durationMs = 650L, isPrimary = true)
                }
            }

            override fun onPlaybackStateChanged(playbackState: Int) {
                if (playbackState == Player.STATE_ENDED || playbackState == Player.STATE_IDLE) {
                    isOverlayCurrentlyPlaying = false
                    if (!sleepFadeTriggered && _state.value.isPlaying) {
                        rampVolume(primaryPlayer, target = 1.0f, durationMs = 650L, isPrimary = true)
                    }
                }
            }
        })
    }

    private fun ensurePlaybackServiceBound() {
        if (boundMediaController?.isConnected == true) return
        val existingFuture = mediaControllerFuture
        if (existingFuture != null && !existingFuture.isDone) return

        val token = SessionToken(appContext, ComponentName(appContext, RadioPlaybackService::class.java))
        var builtFuture: ListenableFuture<MediaController>? = null
        val future = MediaController.Builder(appContext, token)
            .setListener(object : MediaController.Listener {
                override fun onDisconnected(controller: MediaController) {
                    if (boundMediaController === controller) {
                        boundMediaController = null
                    }
                    if (mediaControllerFuture === builtFuture) {
                        mediaControllerFuture = null
                    }
                }
            })
            .buildAsync()
        builtFuture = future
        mediaControllerFuture = future
        future.addListener(
            {
                runCatching {
                    boundMediaController = future.get()
                }.onFailure {
                    if (mediaControllerFuture === future) {
                        mediaControllerFuture = null
                    }
                }
            },
            ContextCompat.getMainExecutor(appContext)
        )
    }

    fun togglePlayPause() {
        val s = _state.value
        if (s.isRadioMuted) {
            if (s.activeTier == RadioTier.ON_DEMAND && s.currentEpisode != null) {
                playEpisode(s.currentEpisode, startSeconds = s.episodeElapsed)
            } else if (s.currentStation != null) {
                tuneToStation(s.currentStation, playStatic = true)
            }
        } else {
            turnRadioOff()
        }
    }

    fun setSleepTimer(minutes: Int) {
        if (minutes <= 0) {
            cancelSleepTimer()
            return
        }
        sleepFadeTriggered = false
        sleepTickSubCounter = 0
        _state.value = _state.value.copy(sleepTimerRemainingSeconds = minutes * 60)
        if (_state.value.isPlaying) {
            primaryRampJob?.cancel()
            primaryPlayer.volume = 1.0f
        }
    }

    fun cancelSleepTimer() {
        sleepFadeTriggered = false
        sleepTickSubCounter = 0
        _state.value = _state.value.copy(sleepTimerRemainingSeconds = null)
        if (_state.value.isPlaying && !isOverlayCurrentlyPlaying) {
            primaryRampJob?.cancel()
            primaryPlayer.volume = 1.0f
        }
    }

    fun tickSleepTimerOneSecond() {
        val current = _state.value.sleepTimerRemainingSeconds ?: return
        val next = current - 1
        if (next <= 0) {
            sleepFadeTriggered = false
            sleepTickSubCounter = 0
            _state.value = _state.value.copy(sleepTimerRemainingSeconds = null)
            if (_state.value.isPlaying) {
                turnRadioOff()
            }
            return
        }
        _state.value = _state.value.copy(sleepTimerRemainingSeconds = next)
        if (next <= 3 && !sleepFadeTriggered) {
            sleepFadeTriggered = true
            if (_state.value.isPlaying) {
                rampVolume(primaryPlayer, target = 0.0f, durationMs = (next * 1000L).coerceAtLeast(500L), isPrimary = true)
            }
        }
    }

    fun turnRadioOff() {
        sleepFadeTriggered = false
        sleepTickSubCounter = 0
        pausePrimaryKeepingMediaSession()
        val s = _state.value
        _state.value = s.copy(
            isPlaying = false,
            isBuffering = false,
            sleepTimerRemainingSeconds = null,
            currentTrackTitle = t("电台已关闭", "Radio Off"),
            currentArtist = t("车内广播已静音", "Leonida Audio Muted"),
            currentSegmentKind = BroadcastSegmentKind.OFF,
            currentSourceStatus = StationSourceStatus.BUILT_IN_DEMO
        )
    }

    private fun pausePrimaryKeepingMediaSession() {
        stopDualDeckOverlayAndTimers()
        demoSynth.stop()
        staticNoise.stop()
        if (primaryPlayer.playbackState == Player.STATE_BUFFERING) {
            primaryPlayer.playWhenReady = false
            primaryPlayer.stop()
        } else {
            primaryPlayer.pause()
        }
        primaryPlayer.volume = 1.0f
    }

    fun tuneToStation(station: RadioStation, playStatic: Boolean = true) {
        ensurePlaybackServiceBound()
        stopDualDeckOverlayAndTimers()
        prefs.edit()
            .putString("gta6.lastStationID", station.id)
            .putString("gta.lastStation.${station.gameId}", station.id)
            .apply()

        val lib = libraryManager.libraryFor(station.id)
        var seg = BroadcastTimelineEngine.currentSegment(station, lib, _state.value.djCadence)
        if (!seg.isContinuousRecording && (seg.segmentDuration - seg.offsetInSegment) < 3.5) {
            BroadcastTimelineEngine.nextSegment(station, lib, _state.value.djCadence)?.let { seg = it }
        }

        _state.value = _state.value.copy(
            activeTier = RadioTier.LIVE_RADIO,
            currentEpisode = null,
            currentStation = station,
            staticFlashCounter = if (playStatic) _state.value.staticFlashCounter + 1 else _state.value.staticFlashCounter
        )

        startLiveSegment(seg, lib, playStatic = playStatic, initialVolume = 1.0f)
    }

    private fun startLiveSegment(
        segment: ResolvedBroadcastSegment,
        library: com.leonida.viceradio.model.StationAudioLibrary?,
        playStatic: Boolean,
        initialVolume: Float
    ) {
        activeSegment = segment
        overlapTriggeredForSegment = false
        val uri = segment.clip?.playbackUri
        val station = _state.value.currentStation ?: return

        _state.value = _state.value.copy(
            isPlaying = true,
            currentTrackTitle = segment.title,
            currentArtist = segment.artist,
            currentSegmentKind = segment.kind,
            currentSourceStatus = library?.sourceStatus ?: StationSourceStatus.BUILT_IN_DEMO
        )

        if (uri != null) {
            playUri(
                uri = uri,
                startSeconds = segment.offsetInSegment,
                segmentDuration = segment.segmentDuration,
                loopContinuous = segment.isContinuousRecording,
                playStatic = playStatic,
                initialVolume = initialVolume,
                metadataTitle = segment.title,
                metadataArtist = "${station.name} (${station.frequency}) \u2022 ${segment.artist}",
                metadataAlbum = "${station.name} (${station.frequency})",
                artworkBytes = loadArtworkBytes(station = station, episode = null)
            )
            if (libraryManager.state.value.autoCacheEnabled) {
                val upcoming = BroadcastTimelineEngine.upcomingSegments(
                    station = station,
                    library = library,
                    cadence = _state.value.djCadence,
                    fromIndex = segment.scheduleIndex,
                    count = 6
                ).mapNotNull { it.clip }
                autoCacheTriggerJob?.cancel()
                autoCacheTriggerJob = mainScope.launch {
                    delay(1200L)
                    libraryManager.scheduleAutoCache(station.id, upcoming)
                }
            }
        } else {
            primaryPlayer.stop()
            primaryPlayer.clearMediaItems()
            if (playStatic && _state.value.staticSfxEnabled) {
                staticNoise.playTuningBurst(240L)
            }
            demoSynth.start(station.synthGenre)
            _state.value = _state.value.copy(isBuffering = false)
        }
    }

    private fun playUri(
        uri: String,
        startSeconds: Double,
        segmentDuration: Double,
        loopContinuous: Boolean,
        playStatic: Boolean,
        initialVolume: Float,
        metadataTitle: String,
        metadataArtist: String,
        metadataAlbum: String? = null,
        artworkBytes: ByteArray? = null
    ) {
        ensurePlaybackServiceBound()
        demoSynth.stop()
        tuningTimeoutJob?.cancel()
        primaryRampJob?.cancel()

        activePlayingUri = uri
        tuningStartedAtMs = System.currentTimeMillis()
        pendingAutoSeekSeconds = if (startSeconds > 1.0) startSeconds else null
        pendingContinuousLoop = loopContinuous
        pendingSegmentDuration = segmentDuration

        val isRemote = uri.startsWith("http://") || uri.startsWith("https://")
        _state.value = _state.value.copy(isBuffering = isRemote)

        if (isRemote && _state.value.staticSfxEnabled) {
            staticNoise.startContinuousStatic()
        } else if (playStatic && _state.value.staticSfxEnabled) {
            staticNoise.playTuningBurst(220L)
        } else {
            staticNoise.stop()
        }

        val item = MediaItem.Builder()
            .setUri(uri)
            .setMediaMetadata(
                buildMediaMetadata(
                    title = metadataTitle,
                    artist = metadataArtist,
                    albumTitle = metadataAlbum,
                    artworkBytes = artworkBytes
                )
            )
            .build()

        primaryPlayer.volume = initialVolume
        primaryPlayer.repeatMode = if (loopContinuous) Player.REPEAT_MODE_ONE else Player.REPEAT_MODE_OFF
        primaryPlayer.setMediaItem(item)
        primaryPlayer.prepare()
        primaryPlayer.playWhenReady = true

        if (isRemote) {
            tuningTimeoutJob = mainScope.launch {
                delay(30_000L)
                handleTuningTimeout()
            }
        }
    }

    private fun confirmPrimaryPlaybackStarted() {
        tuningTimeoutJob?.cancel()
        tuningTimeoutJob = null
        val seekTarget = pendingAutoSeekSeconds
        if (seekTarget != null) {
            pendingAutoSeekSeconds = null
            val elapsedMs = (System.currentTimeMillis() - tuningStartedAtMs).toDouble()
            val adjusted = BroadcastTimelineEngine.catchUp(
                start = seekTarget,
                elapsedMs = elapsedMs,
                duration = pendingSegmentDuration,
                loop = pendingContinuousLoop
            )
            if (adjusted > 1.0) {
                primaryPlayer.seekTo((adjusted * 1000.0).toLong())
            }
        }
        staticNoise.stopWithFade(280L)
        _state.value = _state.value.copy(isBuffering = false)
    }

    private fun handleTuningTimeout() {
        val s = _state.value
        val station = s.currentStation ?: return
        if (!s.isPlaying || s.activeTier != RadioTier.LIVE_RADIO || !s.isBuffering) return
        staticNoise.stop()
        primaryPlayer.stop()
        primaryPlayer.clearMediaItems()
        activePlayingUri = null
        _state.value = s.copy(
            isBuffering = false,
            currentSourceStatus = StationSourceStatus.BUILT_IN_DEMO,
            currentSegmentKind = BroadcastSegmentKind.DEMO
        )
        demoSynth.start(station.synthGenre)
    }

    private fun fallbackAfterNetworkFailure() {
        val s = _state.value
        if (!s.isPlaying) return
        val failed = activePlayingUri
        if (s.activeTier == RadioTier.ON_DEMAND) {
            val ep = s.currentEpisode ?: return
            val fallback = ep.fallbackRemoteUrl
            if (!fallback.isNullOrBlank() && failed != fallback && failed?.startsWith("file://") != true) {
                playUri(
                    uri = fallback,
                    startSeconds = s.episodeElapsed,
                    segmentDuration = ep.duration,
                    loopContinuous = false,
                    playStatic = false,
                    initialVolume = if (sleepFadeTriggered) primaryPlayer.volume else 1.0f,
                    metadataTitle = ep.title,
                    metadataArtist = "${ep.showName} \u2022 ${ep.host}",
                    metadataAlbum = ep.showName,
                    artworkBytes = loadArtworkBytes(station = null, episode = ep)
                )
                return
            }
            staticNoise.stop()
            _state.value = s.copy(
                isBuffering = false,
                currentSourceStatus = StationSourceStatus.BUILT_IN_DEMO,
                currentSegmentKind = BroadcastSegmentKind.DEMO
            )
            demoSynth.start(ep.synthGenre)
            return
        }

        val station = s.currentStation ?: return
        if (s.activeTier == RadioTier.LIVE_RADIO &&
            libraryManager.state.value.useGTAMusicFunSource &&
            failed != null &&
            !failed.startsWith("file://")
        ) {
            val nextUrl = when {
                !station.defaultStreamUrl.isNullOrBlank() && failed != station.defaultStreamUrl -> station.defaultStreamUrl
                !station.fallbackStreamUrl.isNullOrBlank() && failed != station.fallbackStreamUrl -> station.fallbackStreamUrl
                else -> null
            }
            if (nextUrl != null) {
                val offset = BroadcastTimelineEngine.liveOffset(maxOf(station.duration, 1.0))
                playUri(
                    uri = nextUrl,
                    startSeconds = offset,
                    segmentDuration = station.duration,
                    loopContinuous = true,
                    playStatic = s.staticSfxEnabled,
                    initialVolume = if (sleepFadeTriggered) primaryPlayer.volume else 1.0f,
                    metadataTitle = s.currentTrackTitle,
                    metadataArtist = "${station.name} (${station.frequency}) • ${s.currentArtist}",
                    metadataAlbum = "${station.name} (${station.frequency})",
                    artworkBytes = loadArtworkBytes(station = station, episode = null)
                )
                return
            }
        }
        staticNoise.stop()
        _state.value = s.copy(
            isBuffering = false,
            currentSourceStatus = StationSourceStatus.BUILT_IN_DEMO,
            currentSegmentKind = BroadcastSegmentKind.DEMO
        )
        demoSynth.start(station.synthGenre)
    }

    private fun advanceFromPrimaryEnd() {
        val s = _state.value
        if (!s.isPlaying) return
        if (s.activeTier == RadioTier.ON_DEMAND) {
            val eps = allEpisodes()
            val curIdx = eps.indexOfFirst { it.id == s.currentEpisode?.id }
            if (curIdx >= 0 && curIdx + 1 < eps.size) playEpisode(eps[curIdx + 1]) else turnRadioOff()
            return
        }
        val station = s.currentStation ?: return
        val lib = libraryManager.libraryFor(station.id)
        val curSeg = activeSegment
        val next = if (curSeg?.scheduleIndex != null) {
            BroadcastTimelineEngine.segment(station, lib, s.djCadence, curSeg.scheduleIndex + 1)
        } else {
            BroadcastTimelineEngine.currentSegment(station, lib, s.djCadence)
        }
        if (next != null) {
            startLiveSegment(next, lib, playStatic = false, initialVolume = 1.0f)
        }
    }

    private fun checkDualDeckOverlap() {
        val s = _state.value
        if (!s.isPlaying || s.activeTier != RadioTier.LIVE_RADIO || !s.djVoiceOverMixEnabled) return
        val station = s.currentStation ?: return
        val seg = activeSegment ?: return
        if (seg.isContinuousRecording || overlapTriggeredForSegment) return
        val idx = seg.scheduleIndex ?: return
        val lib = libraryManager.libraryFor(station.id) ?: return
        val nextSeg = BroadcastTimelineEngine.segment(station, lib, s.djCadence, idx + 1) ?: return
        val cue = BroadcastTimelineEngine.mixCue(seg, nextSeg) ?: return
        val durMs = primaryPlayer.duration
        if (durMs <= 0L) return
        val remainingSec = (durMs - primaryPlayer.currentPosition) / 1000.0
        if (remainingSec in 0.2..cue.triggerBeforeEndSeconds) {
            val nextUri = nextSeg.clip?.playbackUri ?: return
            overlapTriggeredForSegment = true
            startOverlayDeck(nextUri, cue)
        }
    }

    private fun startOverlayDeck(nextUri: String, cue: RadioMixCue) {
        val item = MediaItem.fromUri(nextUri)
        when (cue.style) {
            RadioMixCue.Style.SONG_INTO_DJ_VOICE_OVER -> {
                rampVolume(primaryPlayer, target = cue.duckVolume, durationMs = (cue.fadeDuration * 1000).toLong(), isPrimary = true)
                djOverlayPlayer.volume = 1.0f
                djOverlayPlayer.setMediaItem(item)
                djOverlayPlayer.prepare()
                djOverlayPlayer.playWhenReady = true
            }
            RadioMixCue.Style.DJ_INTRO_INTO_SONG -> {
                djOverlayPlayer.volume = cue.duckVolume
                djOverlayPlayer.setMediaItem(item)
                djOverlayPlayer.prepare()
                djOverlayPlayer.playWhenReady = true
            }
            RadioMixCue.Style.MUSIC_CROSSFADE -> {
                rampVolume(primaryPlayer, target = 0.05f, durationMs = (cue.fadeDuration * 1000).toLong(), isPrimary = true)
                djOverlayPlayer.volume = 0.05f
                djOverlayPlayer.setMediaItem(item)
                djOverlayPlayer.prepare()
                djOverlayPlayer.playWhenReady = true
                rampVolume(djOverlayPlayer, target = 1.0f, durationMs = (cue.fadeDuration * 1000).toLong(), isPrimary = false)
            }
        }
    }

    private fun rampVolume(player: ExoPlayer, target: Float, durationMs: Long, isPrimary: Boolean) {
        val jobRef = if (isPrimary) primaryRampJob else overlayRampJob
        jobRef?.cancel()
        val start = player.volume
        val job = mainScope.launch {
            val steps = 12
            val stepDelay = (durationMs / steps).coerceAtLeast(16L)
            for (i in 1..steps) {
                val frac = i.toFloat() / steps
                player.volume = start + (target - start) * frac
                delay(stepDelay)
            }
        }
        if (isPrimary) primaryRampJob = job else overlayRampJob = job
    }

    fun stepStation(delta: Int, onlyFavorites: Boolean = false) {
        val s = _state.value
        val pool = if (onlyFavorites) s.stations.filter { it.id in s.favoriteStationIds } else s.stations
        if (pool.isEmpty()) return
        val nextIdx = BroadcastTimelineEngine.stepStation(pool.map { it.id }, s.currentStation?.id, delta)
        if (nextIdx in pool.indices) tuneToStation(pool[nextIdx], playStatic = true)
    }

    fun stepMediaFromSystem(delta: Int) {
        val s = _state.value
        if (s.activeTier == RadioTier.ON_DEMAND) {
            val eps = allEpisodes()
            if (eps.isEmpty()) return
            val curIdx = eps.indexOfFirst { it.id == s.currentEpisode?.id }
            val nextIdx = if (curIdx < 0) 0 else ((curIdx + delta) % eps.size + eps.size) % eps.size
            playEpisode(eps[nextIdx])
        } else {
            stepStation(delta)
        }
    }

    fun toggleFavorite(stationId: String) {
        val cur = _state.value.favoriteStationIds.toMutableSet()
        if (!cur.add(stationId)) cur.remove(stationId)
        prefs.edit().putStringSet("gta6.favorites", cur).apply()
        _state.value = _state.value.copy(favoriteStationIds = cur)
    }

    fun allEpisodes(): List<OnDemandEpisode> {
        val custom = libraryManager.state.value.customEpisodes
        if (custom.isEmpty()) return RadioCatalog.builtInEpisodes
        val seen = custom.map { it.id }.toMutableSet()
        val merged = custom.toMutableList()
        for (ep in RadioCatalog.builtInEpisodes) {
            if (seen.add(ep.id)) merged += ep
        }
        return merged
    }

    fun playEpisode(episode: OnDemandEpisode, startSeconds: Double = 0.0) {
        ensurePlaybackServiceBound()
        stopDualDeckOverlayAndTimers()
        val resumeOffset = startSeconds.coerceIn(0.0, maxOf(0.0, episode.duration - 1.0))
        _state.value = _state.value.copy(
            activeTier = RadioTier.ON_DEMAND,
            currentEpisode = episode,
            episodeElapsed = resumeOffset,
            isPlaying = true,
            currentTrackTitle = episode.title,
            currentArtist = "${episode.showName} \u2022 ${episode.host}",
            currentSegmentKind = BroadcastSegmentKind.TALK
        )
        val uri = episode.localPath?.let { "file://$it" } ?: libraryManager.resolvedTrialPodcastUrl(episode)
        if (uri != null) {
            _state.value = _state.value.copy(
                currentSourceStatus = if (episode.localPath != null) StationSourceStatus.CACHED_OFFLINE else StationSourceStatus.REMOTE_STREAM
            )
            playUri(
                uri = uri,
                startSeconds = resumeOffset,
                segmentDuration = episode.duration,
                loopContinuous = false,
                playStatic = false,
                initialVolume = if (sleepFadeTriggered) primaryPlayer.volume else 1.0f,
                metadataTitle = episode.title,
                metadataArtist = "${episode.showName} \u2022 ${episode.host}",
                metadataAlbum = episode.showName,
                artworkBytes = loadArtworkBytes(station = null, episode = episode)
            )
        } else {
            primaryPlayer.stop()
            primaryPlayer.clearMediaItems()
            _state.value = _state.value.copy(
                isBuffering = false,
                currentSourceStatus = StationSourceStatus.BUILT_IN_DEMO
            )
            demoSynth.start(episode.synthGenre)
        }
    }

    fun seekEpisode(seconds: Double) {
        val ep = _state.value.currentEpisode ?: return
        val target = seconds.coerceIn(0.0, maxOf(1.0, ep.duration))
        if (primaryPlayer.mediaItemCount > 0) {
            primaryPlayer.seekTo((target * 1000.0).toLong())
        }
        _state.value = _state.value.copy(episodeElapsed = target)
    }

    fun skipEpisode(seconds: Double) {
        seekEpisode(_state.value.episodeElapsed + seconds)
    }

    fun livePreviewSubtitle(station: RadioStation): String {
        val lib = libraryManager.libraryFor(station.id)
        val seg = BroadcastTimelineEngine.currentSegment(station, lib, _state.value.djCadence)
        return if (seg.artist.isEmpty()) seg.title else "${seg.title} \u2014 ${seg.artist}"
    }

    fun setDisplayMode(mode: RadioDisplayMode) {
        prefs.edit().putString("gta6.displayMode", mode.key).apply()
        _state.value = _state.value.copy(displayMode = mode)
    }

    fun setActiveTier(tier: RadioTier) {
        _state.value = _state.value.copy(activeTier = tier)
    }

    fun setScrubbingSelector(scrubbing: Boolean) {
        if (_state.value.isScrubbingSelector != scrubbing) {
            _state.value = _state.value.copy(isScrubbingSelector = scrubbing)
        }
    }

    fun triggerDetentClick() {
        if (_state.value.staticSfxEnabled) {
            staticNoise.triggerDetentClick()
        }
    }

    fun setDJCadence(cadence: DJCadence) {
        prefs.edit().putString("gta6.djCadence", cadence.key).apply()
        _state.value = _state.value.copy(djCadence = cadence)
        val s = _state.value
        if (s.isPlaying && s.activeTier == RadioTier.LIVE_RADIO && s.currentStation != null) {
            tuneToStation(s.currentStation, playStatic = false)
        }
    }

    fun setStaticSfxEnabled(enabled: Boolean) {
        prefs.edit().putBoolean("gta6.staticSFXEnabled", enabled).apply()
        _state.value = _state.value.copy(staticSfxEnabled = enabled)
    }

    fun setDjVoiceOverMixEnabled(enabled: Boolean) {
        prefs.edit().putBoolean("gta6.djVoiceOverMixEnabled", enabled).apply()
        _state.value = _state.value.copy(djVoiceOverMixEnabled = enabled)
    }

    fun setShowBackdropSlideshow(enabled: Boolean) {
        prefs.edit().putBoolean("gta6.showBackdropSlideshow", enabled).apply()
        _state.value = _state.value.copy(showBackdropSlideshow = enabled)
    }

    fun setChineseLanguage(zh: Boolean) {
        prefs.edit().putString("gta6.language", if (zh) "zh" else "en").apply()
        _state.value = _state.value.copy(
            isChinese = zh,
            currentTrackTitle = if (!_state.value.isPlaying) {
                if (zh) "电台已关闭" else "Radio Off"
            } else {
                _state.value.currentTrackTitle
            }
        )
    }

    private fun refreshMetadataPreviewOnly() {
        val station = _state.value.currentStation ?: return
        val lib = libraryManager.libraryFor(station.id)
        val seg = BroadcastTimelineEngine.currentSegment(station, lib, _state.value.djCadence)
        _state.value = _state.value.copy(
            currentTrackTitle = seg.title,
            currentArtist = seg.artist,
            currentSegmentKind = seg.kind,
            currentSourceStatus = lib?.sourceStatus ?: StationSourceStatus.BUILT_IN_DEMO
        )
    }

    private fun startTicker() {
        tickerJob?.cancel()
        tickerJob = mainScope.launch {
            while (isActive) {
                delay(500L)
                sleepTickSubCounter++
                if (sleepTickSubCounter % 2 == 0) {
                    tickSleepTimerOneSecond()
                }
                val s = _state.value
                if (!s.isPlaying) continue
                if (!isOverlayCurrentlyPlaying && !sleepFadeTriggered && primaryPlayer.volume < 0.99f) {
                    primaryPlayer.volume = 1.0f
                }
                if (s.activeTier == RadioTier.ON_DEMAND) {
                    val elapsed = if (primaryPlayer.mediaItemCount > 0) {
                        primaryPlayer.currentPosition / 1000.0
                    } else {
                        (s.episodeElapsed + 0.5).coerceAtMost(s.currentEpisode?.duration ?: 9999.0)
                    }
                    _state.value = s.copy(episodeElapsed = elapsed)
                } else {
                    checkDualDeckOverlap()
                    val station = s.currentStation ?: continue
                    val lib = libraryManager.libraryFor(station.id)
                    val latest = BroadcastTimelineEngine.currentSegment(station, lib, s.djCadence)
                    if (latest.title != s.currentTrackTitle ||
                        latest.artist != s.currentArtist ||
                        latest.kind != s.currentSegmentKind
                    ) {
                        _state.value = s.copy(
                            currentTrackTitle = latest.title,
                            currentArtist = latest.artist,
                            currentSegmentKind = latest.kind
                        )
                        updateActiveMediaMetadata(station, latest.title, latest.artist)
                    }
                }
            }
        }
    }

    private fun stopDualDeckOverlayAndTimers() {
        tuningTimeoutJob?.cancel()
        tuningTimeoutJob = null
        autoCacheTriggerJob?.cancel()
        autoCacheTriggerJob = null
        overlayStopJob?.cancel()
        overlayStopJob = null
        primaryRampJob?.cancel()
        overlayRampJob?.cancel()
        djOverlayPlayer.stop()
        djOverlayPlayer.clearMediaItems()
        djOverlayPlayer.volume = 1.0f
    }

    private fun stopAllAudio() {
        stopDualDeckOverlayAndTimers()
        activePlayingUri = null
        primaryPlayer.stop()
        primaryPlayer.clearMediaItems()
        primaryPlayer.volume = 1.0f
        demoSynth.stop()
        staticNoise.stop()
    }

    private fun updateActiveMediaMetadata(station: RadioStation, title: String, artist: String) {
        if (primaryPlayer.mediaItemCount <= 0) return
        val curItem = primaryPlayer.currentMediaItem ?: return
        val curUri = curItem.localConfiguration?.uri?.toString()
        if (activePlayingUri == null || curUri != activePlayingUri) return
        val updated = curItem.buildUpon()
            .setMediaMetadata(
                buildMediaMetadata(
                    title = title,
                    artist = "${station.name} (${station.frequency}) \u2022 $artist",
                    albumTitle = "${station.name} (${station.frequency})",
                    artworkBytes = loadArtworkBytes(station = station, episode = null)
                )
            )
            .build()
        primaryPlayer.replaceMediaItem(0, updated)
    }

    private fun buildMediaMetadata(
        title: String,
        artist: String,
        albumTitle: String?,
        artworkBytes: ByteArray?
    ): MediaMetadata {
        val builder = MediaMetadata.Builder()
            .setTitle(title)
            .setDisplayTitle(title)
            .setArtist(artist)
            .setSubtitle(artist)
        if (!albumTitle.isNullOrBlank()) {
            builder.setAlbumTitle(albumTitle)
        }
        if (artworkBytes != null && artworkBytes.isNotEmpty()) {
            builder.setArtworkData(artworkBytes, MediaMetadata.PICTURE_TYPE_FRONT_COVER)
        }
        return builder.build()
    }

    private fun loadArtworkBytes(station: RadioStation?, episode: OnDemandEpisode?): ByteArray? {
        val assetPath = when {
            episode != null && episode.artworkName.isNotBlank() -> "StationLogos/${episode.artworkName}.png"
            station != null -> station.logoAssetPath?.takeIf { it.isNotBlank() }
                ?: station.logoFilename?.takeIf { it.isNotBlank() }?.let { "StationLogos/$it" }
            else -> null
        } ?: return null

        artworkBytesCache.get(assetPath)?.let { return it }

        val bytes = runCatching {
            val rawBitmap = appContext.assets.open(assetPath).use { BitmapFactory.decodeStream(it) } ?: return null
            val maxSide = 512
            val w = rawBitmap.width
            val h = rawBitmap.height
            val scaled = if (w > maxSide || h > maxSide) {
                val scale = maxSide.toFloat() / maxOf(w, h)
                Bitmap.createScaledBitmap(
                    rawBitmap,
                    maxOf(1, (w * scale).toInt()),
                    maxOf(1, (h * scale).toInt()),
                    true
                )
            } else {
                rawBitmap
            }
            val out = ByteArrayOutputStream()
            scaled.compress(Bitmap.CompressFormat.PNG, 90, out)
            if (scaled !== rawBitmap) scaled.recycle()
            rawBitmap.recycle()
            out.toByteArray()
        }.getOrNull() ?: return null

        artworkBytesCache.put(assetPath, bytes)
        return bytes
    }

    private fun t(zh: String, en: String): String = if (_state.value.isChinese) zh else en

    companion object {
        @Volatile
        private var instance: RadioController? = null

        fun getInstance(context: Context): RadioController {
            return instance ?: synchronized(this) {
                instance ?: RadioController(context.applicationContext).also { instance = it }
            }
        }
    }
}
