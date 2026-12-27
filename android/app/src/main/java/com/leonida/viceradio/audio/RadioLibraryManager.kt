package com.leonida.viceradio.audio

import android.content.Context
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import com.leonida.viceradio.model.AudioClip
import com.leonida.viceradio.model.BroadcastSegmentKind
import com.leonida.viceradio.model.CustomStationConfig
import com.leonida.viceradio.model.OnDemandEpisode
import com.leonida.viceradio.model.RadioCatalog
import com.leonida.viceradio.model.RadioStation
import com.leonida.viceradio.model.StationAudioLibrary
import com.leonida.viceradio.model.StationSourceStatus
import com.leonida.viceradio.model.SynthGenre
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.UUID

data class LibraryUiSnapshot(
    val librariesByStation: Map<String, StationAudioLibrary> = emptyMap(),
    val customEpisodes: List<OnDemandEpisode> = emptyList(),
    val customStations: List<CustomStationConfig> = emptyList(),
    val pinnedOfflineStationIds: Set<String> = emptySet(),
    val isRefreshingRemote: Boolean = false,
    val lastSyncMessage: String? = null,
    val downloadingStations: Set<String> = emptySet(),
    val cachedClipsCountByStation: Map<String, Int> = emptyMap(),
    val totalClipsCountByStation: Map<String, Int> = emptyMap(),
    val useCustomRemoteSource: Boolean = false,
    val remoteManifestOrBaseUrl: String = "",
    val useGTAMusicFunSource: Boolean = true,
    val trialSourceBaseUrl: String = RadioLibraryManager.DEFAULT_TRIAL_BASE_URL,
    val autoCacheEnabled: Boolean = false,
    val revision: Int = 0
)

class RadioLibraryManager(
    private val context: Context,
    private val isChineseProvider: () -> Boolean
) {
    private val prefs: SharedPreferences =
        context.getSharedPreferences("vice_radio_prefs", Context.MODE_PRIVATE)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    private val cacheRoot = File(context.filesDir, "radio_cache")
    private val cacheStationsDir = File(cacheRoot, "Stations").apply { mkdirs() }
    private val customStationsDir = File(context.filesDir, "custom_stations").apply { mkdirs() }
    private val cachedManifestFile = File(cacheRoot, "remote_manifest.json")

    private var remoteManifest: ParsedManifest? = null
    private var autoCacheJob: Job? = null
    private var activeAutoCacheStationId: String? = null
    private var stationsCatalog: List<RadioStation> = emptyList()
    private var pinnedStationIds: MutableSet<String> = loadAndMigratePinnedStationIds()
    private var customStationsList: MutableList<CustomStationConfig> = loadCustomStationsFromPrefs()

    private val _state = MutableStateFlow(
        LibraryUiSnapshot(
            customStations = customStationsList.toList(),
            pinnedOfflineStationIds = pinnedStationIds.toSet(),
            useCustomRemoteSource = prefs.getBoolean(KEY_USE_CUSTOM, false),
            remoteManifestOrBaseUrl = prefs.getString(KEY_REMOTE_URL, "") ?: "",
            useGTAMusicFunSource = prefs.getBoolean(KEY_USE_GTAMUSIC, true),
            trialSourceBaseUrl = prefs.getString(KEY_TRIAL_BASE_URL, DEFAULT_TRIAL_BASE_URL)
                ?.trim()?.ifBlank { DEFAULT_TRIAL_BASE_URL } ?: DEFAULT_TRIAL_BASE_URL,
            autoCacheEnabled = prefs.getBoolean(KEY_AUTO_CACHE, false)
        )
    )
    val state: StateFlow<LibraryUiSnapshot> = _state.asStateFlow()

    val customStationConfigs: List<CustomStationConfig>
        get() = customStationsList.toList()

    fun updateStationsCatalog(stations: List<RadioStation>) {
        stationsCatalog = stations
    }

    fun initialize(stations: List<RadioStation>) {
        stationsCatalog = stations
        if (cachedManifestFile.exists() && _state.value.useCustomRemoteSource) {
            runCatching {
                remoteManifest = parseManifestJson(cachedManifestFile.readText())
            }
        }
        rescanLibraries()
        if (_state.value.useCustomRemoteSource &&
            remoteManifest == null &&
            _state.value.remoteManifestOrBaseUrl.trim().lowercase().endsWith(".json")
        ) {
            syncRemoteSource()
        }
    }

    fun libraryFor(stationId: String): StationAudioLibrary? =
        _state.value.librariesByStation[stationId]

    fun setUseGTAMusicFunSource(enabled: Boolean) {
        val current = _state.value
        val nextCustom = if (enabled && current.useCustomRemoteSource) false else current.useCustomRemoteSource
        prefs.edit()
            .putBoolean(KEY_USE_GTAMUSIC, enabled)
            .putBoolean(KEY_USE_CUSTOM, nextCustom)
            .apply()
        _state.value = current.copy(
            useGTAMusicFunSource = enabled,
            useCustomRemoteSource = nextCustom
        )
        rescanLibraries()
    }

    fun setUseCustomRemoteSource(enabled: Boolean) {
        val current = _state.value
        val trimmed = current.remoteManifestOrBaseUrl.trim()
        if (enabled && trimmed.isEmpty()) {
            prefs.edit().putBoolean(KEY_USE_CUSTOM, false).apply()
            _state.value = current.copy(
                useCustomRemoteSource = false,
                lastSyncMessage = t("请先输入自定义源链接并点击「保存」", "Please enter and save a custom URL first")
            )
            return
        }
        val nextGta = if (enabled && current.useGTAMusicFunSource) false else current.useGTAMusicFunSource
        prefs.edit()
            .putBoolean(KEY_USE_CUSTOM, enabled)
            .putBoolean(KEY_USE_GTAMUSIC, nextGta)
            .apply()
        _state.value = current.copy(
            useCustomRemoteSource = enabled,
            useGTAMusicFunSource = nextGta
        )
        rescanLibraries()
        if (enabled && remoteManifest == null && trimmed.lowercase().endsWith(".json")) {
            syncRemoteSource()
        }
    }

    fun setAutoCacheEnabled(enabled: Boolean) {
        prefs.edit().putBoolean(KEY_AUTO_CACHE, enabled).apply()
        _state.value = _state.value.copy(autoCacheEnabled = enabled)
        if (!enabled) cancelAutoCache()
    }

    fun saveCustomRemoteUrl(rawUrl: String) {
        val cleaned = rawUrl.trim()
        prefs.edit().putString(KEY_REMOTE_URL, cleaned).apply()
        if (cleaned.isEmpty()) {
            remoteManifest = null
            runCatching { cachedManifestFile.delete() }
            prefs.edit().putBoolean(KEY_USE_CUSTOM, false).apply()
            _state.value = _state.value.copy(
                remoteManifestOrBaseUrl = "",
                useCustomRemoteSource = false,
                lastSyncMessage = t("已清空并保存自定义远端源链接", "Cleared custom remote URL")
            )
            rescanLibraries()
        } else {
            remoteManifest = null
            _state.value = _state.value.copy(
                remoteManifestOrBaseUrl = cleaned,
                lastSyncMessage = t("已保存自定义远端源链接", "Saved custom remote URL")
            )
            if (_state.value.useCustomRemoteSource) {
                if (cleaned.lowercase().endsWith(".json")) syncRemoteSource() else rescanLibraries()
            }
        }
    }

    fun saveTrialSourceBaseUrl(rawUrl: String) {
        val cleaned = rawUrl.trim().trimEnd('/')
        if (cleaned.isEmpty()) {
            resetTrialSourceBaseUrl()
            return
        }
        prefs.edit().putString(KEY_TRIAL_BASE_URL, cleaned).apply()
        _state.value = _state.value.copy(
            trialSourceBaseUrl = cleaned,
            lastSyncMessage = t("已保存试用源地址并立即生效", "Saved trial source URL")
        )
        rescanLibraries()
    }

    fun resetTrialSourceBaseUrl() {
        prefs.edit().putString(KEY_TRIAL_BASE_URL, DEFAULT_TRIAL_BASE_URL).apply()
        _state.value = _state.value.copy(
            trialSourceBaseUrl = DEFAULT_TRIAL_BASE_URL,
            lastSyncMessage = t("已恢复默认 gtamusic.fun 试用源", "Restored default gtamusic.fun trial source")
        )
        rescanLibraries()
    }

    fun resolvedTrialStreamUrl(station: RadioStation): String? {
        val orig = station.defaultStreamUrl ?: station.fallbackStreamUrl ?: return null
        val base = _state.value.trialSourceBaseUrl.trim().trimEnd('/')
        if (base.isEmpty() || base == DEFAULT_TRIAL_BASE_URL) return orig
        val file = orig.substringAfterLast('/')
        return "$base/$file"
    }

    fun resolvedTrialPodcastUrl(episode: OnDemandEpisode): String? {
        val orig = episode.remoteUrl ?: episode.fallbackRemoteUrl ?: return null
        if (!_state.value.useGTAMusicFunSource) return orig
        val base = _state.value.trialSourceBaseUrl.trim().trimEnd('/')
        if (base.isEmpty() || base == DEFAULT_TRIAL_BASE_URL) return orig
        val file = orig.substringAfterLast('/')
        return "$base/$file"
    }

    fun syncRemoteSource() {
        val trimmed = _state.value.remoteManifestOrBaseUrl.trim()
        if (trimmed.isEmpty()) {
            _state.value = _state.value.copy(
                lastSyncMessage = t("请先输入自定义源链接并点击「保存」", "Please enter and save a custom URL first")
            )
            return
        }
        if (!_state.value.useCustomRemoteSource) {
            setUseCustomRemoteSource(true)
        }
        if (!trimmed.lowercase().endsWith(".json")) {
            remoteManifest = null
            rescanLibraries()
            _state.value = _state.value.copy(
                lastSyncMessage = t("已连接自定义基础音频地址并立即生效", "Connected base audio URL for streaming")
            )
            return
        }

        _state.value = _state.value.copy(isRefreshingRemote = true)
        scope.launch {
            try {
                val conn = (URL(trimmed).openConnection() as HttpURLConnection).apply {
                    connectTimeout = 15_000
                    readTimeout = 20_000
                    requestMethod = "GET"
                }
                val code = conn.responseCode
                if (code !in 200..299) {
                    _state.value = _state.value.copy(
                        isRefreshingRemote = false,
                        lastSyncMessage = t("拉取清单失败（HTTP $code）", "HTTP $code fetching manifest")
                    )
                    conn.disconnect()
                    return@launch
                }
                val body = conn.inputStream.bufferedReader().use { it.readText() }
                conn.disconnect()
                val parsed = parseManifestJson(body)
                cachedManifestFile.writeText(body)
                remoteManifest = parsed
                rescanLibraries()
                val liveCount = parsed.stations.count { resolveStationId(it.id) !in PODCAST_ONLY_IDS }
                val podCount = _state.value.customEpisodes.size
                _state.value = _state.value.copy(
                    isRefreshingRemote = false,
                    lastSyncMessage = t(
                        "已同步 $liveCount 个电台、$podCount 期播客并立即生效",
                        "Synced $liveCount station(s) & $podCount podcast(s)"
                    )
                )
            } catch (e: Throwable) {
                _state.value = _state.value.copy(
                    isRefreshingRemote = false,
                    lastSyncMessage = t("同步失败：${e.message ?: "Network error"}", "Sync error: ${e.message ?: "Network error"}")
                )
            }
        }
    }

    fun rescanLibraries() {
        val snapshot = _state.value
        val resultMap = LinkedHashMap<String, StationAudioLibrary>()
        val cachedCounts = HashMap<String, Int>()
        val totalCounts = HashMap<String, Int>()
        val customEpisodes = ArrayList<OnDemandEpisode>()

        val stationsById = stationsCatalog.associateBy { it.id }

        // 0. Scan Self Radio custom local stations first (highest priority)
        for (cfg in customStationsList) {
            val customLib = scanCustomStationLibrary(cfg)
            if (!customLib.isEmpty) {
                resultMap[cfg.id] = customLib
                cachedCounts[cfg.id] = customLib.tracks.size
                totalCounts[cfg.id] = customLib.tracks.size
            }
        }

        if (snapshot.useCustomRemoteSource) {
            val manifest = remoteManifest
            if (manifest != null) {
                val baseRaw = manifest.baseUrl ?: trimmedDirectoryBase(snapshot.remoteManifestOrBaseUrl)
                val base = baseRaw?.trimEnd('/') ?: ""
                manifest.stations.forEach { st ->
                    val sid = resolveStationId(st.id)
                    if (sid in PODCAST_ONLY_IDS) {
                        st.tracks.forEach { mc ->
                            val remoteUrl = buildUrl(base, mc.path)
                            val cachedFile = existingCachedFile(sid, mc.path, remoteUrl)
                            customEpisodes += OnDemandEpisode(
                                id = "pod-$sid-${mc.title.hashCode()}",
                                showName = st.name ?: sid,
                                title = mc.title,
                                host = mc.artist ?: (st.name ?: sid),
                                duration = mc.duration,
                                description = t("来自自定义远端音频源的播客节目", "Custom remote podcast episode"),
                                accentHex = "#00C2CB",
                                artworkName = "the-wipe",
                                synthGenre = SynthGenre.TALK_AMBIENT,
                                localPath = cachedFile?.absolutePath,
                                remoteUrl = remoteUrl,
                                relativePath = mc.path
                            )
                        }
                        return@forEach
                    }

                    fun mapClips(items: List<ManifestClipJson>, kind: BroadcastSegmentKind): List<AudioClip> =
                        items.mapIndexed { idx, mc ->
                            val rUrl = buildUrl(base, mc.path)
                            val cached = existingCachedFile(sid, mc.path, rUrl)
                            AudioClip(
                                id = mc.id ?: "$sid-${kind.name}-$idx-${mc.path.hashCode()}",
                                title = mc.title,
                                artist = mc.artist.orEmpty(),
                                kind = kind,
                                duration = mc.duration,
                                localPath = cached?.absolutePath,
                                remoteUrl = rUrl,
                                relativePath = mc.path,
                                byteSize = mc.byteSize ?: 0L
                            )
                        }

                    val cont = st.continuous?.let { mc ->
                        val rUrl = buildUrl(base, mc.path)
                        val cached = existingContinuousCachedFile(sid, mc.path, rUrl)
                        AudioClip(
                            id = mc.id ?: "$sid-cont",
                            title = mc.title,
                            artist = mc.artist.orEmpty(),
                            kind = if (stationsById[sid]?.isTalk == true) BroadcastSegmentKind.TALK else BroadcastSegmentKind.MUSIC,
                            duration = mc.duration,
                            localPath = cached?.absolutePath,
                            remoteUrl = rUrl,
                            relativePath = mc.path,
                            byteSize = mc.byteSize ?: 0L
                        )
                    }

                    val tracks = mapClips(st.tracks, BroadcastSegmentKind.MUSIC)
                    val dj = mapClips(st.dj, BroadcastSegmentKind.DJ)
                    val ads = mapClips(st.ads, BroadcastSegmentKind.AD)
                    val idents = mapClips(st.idents, BroadcastSegmentKind.IDENT)
                    val news = mapClips(st.news, BroadcastSegmentKind.NEWS)
                    val total = (if (cont != null) 1 else 0) + tracks.size + dj.size + ads.size + idents.size + news.size
                    val all = listOfNotNull(cont) + tracks + dj + ads + idents + news
                    val cachedN = all.count { it.localPath != null }
                    val status = if (total > 0 && cachedN == total) StationSourceStatus.CACHED_OFFLINE else StationSourceStatus.REMOTE_STREAM
                    resultMap[sid] = StationAudioLibrary(
                        stationId = sid,
                        continuous = cont,
                        tracks = tracks,
                        djClips = dj,
                        ads = ads,
                        idents = idents,
                        news = news,
                        sourceStatus = status
                    )
                    cachedCounts[sid] = cachedN
                    totalCounts[sid] = total
                }

                manifest.podcasts.forEach { ep ->
                    val rUrl = buildUrl(base, ep.path)
                    val cached = existingCachedFile("podcasts", ep.path, rUrl)
                    customEpisodes += OnDemandEpisode(
                        id = ep.id,
                        showName = ep.showName,
                        title = ep.title,
                        host = ep.host ?: ep.showName,
                        duration = ep.duration,
                        description = ep.description ?: "",
                        accentHex = "#00F5D4",
                        artworkName = "vice-city-fm",
                        synthGenre = SynthGenre.TALK_AMBIENT,
                        localPath = cached?.absolutePath,
                        remoteUrl = rUrl,
                        relativePath = ep.path
                    )
                }
            } else {
                val base = snapshot.remoteManifestOrBaseUrl.trim().trimEnd('/')
                stationsCatalog.forEach { station ->
                    if (station.isCustomStation || resultMap.containsKey(station.id)) return@forEach
                    val slug = station.id.substringAfterLast(':')
                    val relPath = if (station.gameId == "vi") "${station.id}.m4a" else "games/${station.gameId}/$slug.m4a"
                    val rUrl = "$base/$relPath"
                    val cached = existingContinuousCachedFile(station.id, relPath, rUrl)
                    val clip = AudioClip(
                        id = "${station.id}-remote",
                        title = station.name,
                        artist = station.hosts,
                        kind = if (station.isTalk) BroadcastSegmentKind.TALK else BroadcastSegmentKind.MUSIC,
                        duration = station.duration,
                        localPath = cached?.absolutePath,
                        remoteUrl = rUrl,
                        relativePath = relPath
                    )
                    resultMap[station.id] = StationAudioLibrary(
                        stationId = station.id,
                        continuous = clip,
                        sourceStatus = if (cached != null) StationSourceStatus.CACHED_OFFLINE else StationSourceStatus.REMOTE_STREAM
                    )
                    cachedCounts[station.id] = if (cached != null) 1 else 0
                    totalCounts[station.id] = 1
                }
            }
        } else if (snapshot.useGTAMusicFunSource) {
            stationsCatalog.forEach { station ->
                if (station.isCustomStation || resultMap.containsKey(station.id)) return@forEach
                val url = resolvedTrialStreamUrl(station) ?: return@forEach
                val rel = "gtamusic-${safeFolderName(station.id)}.m4a"
                val cached = existingContinuousCachedFile(station.id, rel, url)
                val clip = AudioClip(
                    id = "${station.id}-gtamusic",
                    title = station.name,
                    artist = station.hosts.ifEmpty { station.genre },
                    kind = if (station.isTalk) BroadcastSegmentKind.TALK else BroadcastSegmentKind.MUSIC,
                    duration = station.duration,
                    localPath = cached?.absolutePath,
                    remoteUrl = url,
                    relativePath = rel
                )
                resultMap[station.id] = StationAudioLibrary(
                    stationId = station.id,
                    continuous = clip,
                    sourceStatus = if (cached != null) StationSourceStatus.CACHED_OFFLINE else StationSourceStatus.REMOTE_STREAM
                )
                cachedCounts[station.id] = if (cached != null) 1 else 0
                totalCounts[station.id] = 1
            }
        }

        // Offline cache fallback when both online sources are toggled off
        cacheStationsDir.listFiles()?.filter { it.isDirectory }?.forEach { folder ->
            val sid = stationIdFromFolderName(folder.name)
            if (!resultMap.containsKey(sid)) {
                val files = folder.walkTopDown()
                    .filter { it.isFile && !it.name.endsWith(".part") && it.length() > 16_384L }
                    .toList()
                if (files.isNotEmpty()) {
                    val st = stationsById[sid]
                    if (files.size == 1 && ((st != null && !st.isCustomStation) || files[0].name.startsWith("gtamusic-") || files[0].length() > 2_000_000L)) {
                        val f = files[0]
                        val clip = AudioClip(
                            id = "$sid-cached",
                            title = st?.name ?: sid,
                            artist = st?.hosts.orEmpty(),
                            kind = if (st?.isTalk == true) BroadcastSegmentKind.TALK else BroadcastSegmentKind.MUSIC,
                            duration = st?.duration ?: 3600.0,
                            localPath = f.absolutePath,
                            remoteUrl = null,
                            relativePath = f.name,
                            byteSize = f.length()
                        )
                        resultMap[sid] = StationAudioLibrary(stationId = sid, continuous = clip, sourceStatus = StationSourceStatus.CACHED_OFFLINE)
                        cachedCounts[sid] = 1
                        totalCounts[sid] = 1
                    } else {
                        val clips = files.map { f ->
                            AudioClip(
                                id = "$sid-${f.name}",
                                title = f.nameWithoutExtension,
                                artist = st?.name ?: sid,
                                kind = BroadcastSegmentKind.MUSIC,
                                duration = 180.0,
                                localPath = f.absolutePath,
                                remoteUrl = null,
                                relativePath = f.name,
                                byteSize = f.length()
                            )
                        }
                        resultMap[sid] = StationAudioLibrary(stationId = sid, tracks = clips, sourceStatus = StationSourceStatus.CACHED_OFFLINE)
                        cachedCounts[sid] = clips.size
                        totalCounts[sid] = clips.size
                    }
                }
            }
        }

        _state.value = _state.value.copy(
            librariesByStation = resultMap,
            customEpisodes = customEpisodes,
            customStations = customStationsList.toList(),
            pinnedOfflineStationIds = pinnedStationIds.toSet(),
            cachedClipsCountByStation = cachedCounts,
            totalClipsCountByStation = totalCounts,
            revision = _state.value.revision + 1
        )
    }

    fun scheduleAutoCache(stationId: String, priorityClips: List<AudioClip> = emptyList()) {
        if (!_state.value.autoCacheEnabled) return
        val lib = _state.value.librariesByStation[stationId] ?: return
        val ordered = LinkedHashMap<String, AudioClip>()
        priorityClips.forEach { if (it.remoteUrl != null) ordered[it.id] = it }
        lib.allClips.forEach { if (it.remoteUrl != null && !ordered.containsKey(it.id)) ordered[it.id] = it }
        val toDownload = ordered.values.filter { it.localPath == null }.take(6)
        if (toDownload.isEmpty()) return

        cancelAutoCache()
        activeAutoCacheStationId = stationId
        autoCacheJob = scope.launch {
            var didSave = false
            for (clip in toDownload) {
                if (!isActive || !_state.value.autoCacheEnabled) break
                val rUrl = clip.remoteUrl ?: continue
                if (existingCachedFile(stationId, clip.relativePath, rUrl) != null) continue
                val ok = downloadClipToCache(stationId, clip.relativePath, rUrl)
                if (ok) {
                    didSave = true
                    enforceCacheLimit(stationId)
                }
            }
            if (didSave) rescanLibraries()
        }
    }

    fun cancelAutoCache() {
        autoCacheJob?.cancel()
        autoCacheJob = null
        activeAutoCacheStationId = null
    }

    fun downloadStationOffline(stationId: String) {
        val lib = _state.value.librariesByStation[stationId] ?: return
        val clips = lib.allClips.filter { it.remoteUrl != null }
        if (clips.isEmpty()) return

        pinnedStationIds.add(stationId)
        persistPinnedStationIds()
        _state.value = _state.value.copy(
            downloadingStations = _state.value.downloadingStations + stationId,
            pinnedOfflineStationIds = pinnedStationIds.toSet()
        )
        scope.launch {
            var saved = 0
            try {
                for (clip in clips) {
                    val rUrl = clip.remoteUrl ?: continue
                    if (existingCachedFile(stationId, clip.relativePath, rUrl) != null) {
                        saved++
                        continue
                    }
                    if (downloadClipToCache(stationId, clip.relativePath, rUrl)) {
                        saved++
                    }
                }
            } finally {
                rescanLibraries()
                _state.value = _state.value.copy(
                    downloadingStations = _state.value.downloadingStations - stationId,
                    lastSyncMessage = t(
                        "已离线缓存 $saved 个音频文件，户外弱网/无网可用",
                        "Cached $saved file(s) for offline playback"
                    )
                )
            }
        }
    }

    fun clearCache(stationId: String) {
        if (activeAutoCacheStationId == stationId) cancelAutoCache()
        pinnedStationIds.remove(stationId)
        persistPinnedStationIds()
        File(cacheStationsDir, safeFolderName(stationId)).deleteRecursively()
        rescanLibraries()
        _state.value = _state.value.copy(
            pinnedOfflineStationIds = pinnedStationIds.toSet(),
            lastSyncMessage = t("已清除 $stationId 的离线缓存", "Cleared cache for $stationId")
        )
    }

    fun clearAllCache() {
        cancelAutoCache()
        pinnedStationIds.clear()
        persistPinnedStationIds()
        cacheStationsDir.deleteRecursively()
        cacheStationsDir.mkdirs()
        rescanLibraries()
        _state.value = _state.value.copy(
            pinnedOfflineStationIds = emptySet(),
            lastSyncMessage = t("已清空全部离线缓存", "Cleared all offline radio cache")
        )
    }

    fun saveCustomStation(
        existingId: String?,
        name: String,
        frequency: String,
        shuffle: Boolean,
        treeUri: String?,
        fileUris: List<String>,
        logoUri: Uri?
    ): CustomStationConfig? {
        val trimmedName = name.trim()
        if (trimmedName.isEmpty()) return null
        val trimmedFreq = frequency.trim().ifEmpty { "108.0 FM" }
        val stationId = existingId ?: "custom-${UUID.randomUUID().toString().take(8)}"
        val stationFolder = File(customStationsDir, stationId).apply { mkdirs() }

        val existing = customStationsList.firstOrNull { it.id == stationId }
        var resolvedLogoPath = existing?.logoPath
        if (logoUri != null) {
            runCatching {
                val bmp = context.contentResolver.openInputStream(logoUri)?.use { BitmapFactory.decodeStream(it) }
                if (bmp != null) {
                    val maxSide = 512
                    val scaled = if (bmp.width > maxSide || bmp.height > maxSide) {
                        val r = maxSide.toFloat() / maxOf(bmp.width, bmp.height)
                        Bitmap.createScaledBitmap(bmp, maxOf(1, (bmp.width * r).toInt()), maxOf(1, (bmp.height * r).toInt()), true)
                    } else bmp
                    val outFile = File(stationFolder, "logo.png")
                    FileOutputStream(outFile).use { out -> scaled.compress(Bitmap.CompressFormat.PNG, 92, out) }
                    if (scaled !== bmp) scaled.recycle()
                    bmp.recycle()
                    resolvedLogoPath = outFile.absolutePath
                }
            }
        }

        val resolvedTree = treeUri?.takeIf { it.isNotBlank() } ?: existing?.treeUri
        val resolvedFiles = if (fileUris.isNotEmpty()) fileUris else (if (treeUri != null) emptyList() else existing?.fileUris.orEmpty())
        val updated = CustomStationConfig(
            id = stationId,
            name = trimmedName,
            frequency = trimmedFreq,
            treeUri = resolvedTree,
            fileUris = resolvedFiles,
            logoPath = resolvedLogoPath,
            shuffle = shuffle
        )
        val idx = customStationsList.indexOfFirst { it.id == stationId }
        if (idx >= 0) customStationsList[idx] = updated else customStationsList.add(updated)
        persistCustomStationsToPrefs()
        return updated
    }

    fun deleteCustomStation(stationId: String) {
        customStationsList.removeAll { it.id == stationId }
        runCatching { File(customStationsDir, stationId).deleteRecursively() }
        persistCustomStationsToPrefs()
    }

    private fun scanCustomStationLibrary(cfg: CustomStationConfig): StationAudioLibrary {
        val stationFolder = File(customStationsDir, cfg.id).apply { mkdirs() }
        val coversDir = File(stationFolder, "covers").apply { mkdirs() }
        val audioCandidates = ArrayList<Pair<Uri, String>>()
        var folderCoverPath: String? = null

        val treeStr = cfg.treeUri
        if (!treeStr.isNullOrBlank()) {
            runCatching {
                val tree = Uri.parse(treeStr)
                val docId = DocumentsContract.getTreeDocumentId(tree)
                collectDocumentTreeAudio(tree, docId, audioCandidates, onCoverFound = { coverUri ->
                    if (folderCoverPath == null) {
                        val coverFile = File(coversDir, "folder_cover.jpg")
                        runCatching {
                            context.contentResolver.openInputStream(coverUri)?.use { inp ->
                                FileOutputStream(coverFile).use { out -> inp.copyTo(out) }
                            }
                            if (coverFile.exists() && coverFile.length() > 128L) {
                                folderCoverPath = coverFile.absolutePath
                            }
                        }
                    }
                })
            }
        }
        for (rawUri in cfg.fileUris) {
            runCatching {
                val u = Uri.parse(rawUri)
                val displayName = queryDisplayName(u) ?: u.lastPathSegment?.substringAfterLast('/') ?: "Track.mp3"
                audioCandidates += (u to displayName)
            }
        }

        audioCandidates.sortWith { a, b -> a.second.compareTo(b.second, ignoreCase = true) }
        val clips = audioCandidates.mapIndexedNotNull { idx, (uri, displayName) ->
            buildClipFromContentUri(
                stationId = cfg.id,
                stationName = cfg.name,
                uri = uri,
                displayName = displayName,
                index = idx,
                coversDir = coversDir,
                fallbackCoverPath = folderCoverPath
            )
        }
        return StationAudioLibrary(
            stationId = cfg.id,
            tracks = clips,
            sourceStatus = StationSourceStatus.LOCAL_FILES
        )
    }

    private fun collectDocumentTreeAudio(
        treeUri: Uri,
        parentDocId: String,
        outAudio: MutableList<Pair<Uri, String>>,
        onCoverFound: (Uri) -> Unit,
        depth: Int = 0
    ) {
        if (depth > 3) return
        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, parentDocId)
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE
        )
        context.contentResolver.query(childrenUri, projection, null, null, null)?.use { cursor ->
            val idCol = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
            val nameCol = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
            val mimeCol = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_MIME_TYPE)
            while (cursor.moveToNext()) {
                val childId = if (idCol >= 0) cursor.getString(idCol) else continue
                val name = if (nameCol >= 0) cursor.getString(nameCol).orEmpty() else ""
                val mime = if (mimeCol >= 0) cursor.getString(mimeCol).orEmpty() else ""
                val docUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, childId)
                if (mime == DocumentsContract.Document.MIME_TYPE_DIR) {
                    collectDocumentTreeAudio(treeUri, childId, outAudio, onCoverFound, depth + 1)
                } else {
                    val lower = name.lowercase()
                    val ext = lower.substringAfterLast('.', "")
                    if (lower in COVER_FILENAMES) {
                        onCoverFound(docUri)
                    } else if (ext in SUPPORTED_LOCAL_AUDIO_EXTS || mime.startsWith("audio/")) {
                        outAudio += (docUri to name)
                    }
                }
            }
        }
    }

    private fun queryDisplayName(uri: Uri): String? {
        return runCatching {
            context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst()) c.getString(0) else null
            }
        }.getOrNull()
    }

    private fun buildClipFromContentUri(
        stationId: String,
        stationName: String,
        uri: Uri,
        displayName: String,
        index: Int,
        coversDir: File,
        fallbackCoverPath: String?
    ): AudioClip? {
        val stem = displayName.substringBeforeLast('.').replace('_', ' ').trim()
        var parsedArtist = stationName
        var parsedTitle = stem.ifEmpty { "Track ${index + 1}" }
        for (sep in listOf(" - ", " \u2014 ", " \u2013 ")) {
            val parts = stem.split(sep, limit = 2)
            if (parts.size == 2) {
                parsedArtist = parts[0].trim()
                parsedTitle = parts[1].trim()
                break
            }
        }
        var durationSec = 180.0
        var album = ""
        var year = ""
        var coverPath: String? = fallbackCoverPath

        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(context, uri)
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_TITLE)?.trim()?.takeIf { it.isNotEmpty() }?.let {
                parsedTitle = it
            }
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ARTIST)?.trim()?.takeIf { it.isNotEmpty() }?.let {
                parsedArtist = it
            }
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ALBUM)?.trim()?.takeIf { it.isNotEmpty() }?.let {
                album = it
            }
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_YEAR)?.trim()?.takeIf { it.length >= 4 }?.let {
                year = it.take(4)
            }
            retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull()?.let { ms ->
                if (ms > 500L) durationSec = ms / 1000.0
            }
            val artBytes = retriever.embeddedPicture
            if (artBytes != null && artBytes.isNotEmpty()) {
                val artFile = File(coversDir, "trk_${uri.toString().hashCode().toUInt().toString(16)}.jpg")
                if (!artFile.exists() || artFile.length() < 64L) {
                    runCatching { artFile.writeBytes(artBytes) }
                }
                if (artFile.exists() && artFile.length() > 64L) {
                    coverPath = artFile.absolutePath
                }
            }
        } catch (_: Throwable) {
        } finally {
            runCatching { retriever.release() }
        }

        return AudioClip(
            id = "$stationId-trk-$index-${displayName.hashCode()}",
            title = parsedTitle,
            artist = parsedArtist,
            kind = BroadcastSegmentKind.MUSIC,
            duration = durationSec,
            localPath = null,
            remoteUrl = null,
            relativePath = displayName,
            byteSize = 0L,
            album = album,
            year = year,
            contentUri = uri.toString(),
            artworkPath = coverPath
        )
    }

    private fun loadAndMigratePinnedStationIds(): MutableSet<String> {
        val stored = prefs.getStringSet(KEY_PINNED_STATIONS, emptySet())?.toMutableSet() ?: mutableSetOf()
        if (!prefs.getBoolean(KEY_PINNED_MIGRATION_V1, false)) {
            cacheStationsDir.listFiles()?.filter { it.isDirectory }?.forEach { dir ->
                val bytes = dir.walkTopDown().filter { it.isFile }.sumOf { it.length() }
                if (bytes > 4096L) {
                    stored.add(stationIdFromFolderName(dir.name))
                }
            }
            prefs.edit()
                .putBoolean(KEY_PINNED_MIGRATION_V1, true)
                .putStringSet(KEY_PINNED_STATIONS, stored.toSet())
                .apply()
        }
        return stored
    }

    private fun persistPinnedStationIds() {
        prefs.edit().putStringSet(KEY_PINNED_STATIONS, pinnedStationIds.toSet()).apply()
    }

    private fun loadCustomStationsFromPrefs(): MutableList<CustomStationConfig> {
        val raw = prefs.getString(KEY_CUSTOM_STATIONS, null) ?: return mutableListOf()
        return runCatching {
            val arr = JSONArray(raw)
            val list = ArrayList<CustomStationConfig>(arr.length())
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                val id = o.optString("id")
                val name = o.optString("name")
                if (id.isBlank() || name.isBlank()) continue
                val fArr = o.optJSONArray("fileUris")
                val files = buildList {
                    if (fArr != null) {
                        for (j in 0 until fArr.length()) {
                            val u = fArr.optString(j)
                            if (u.isNotBlank()) add(u)
                        }
                    }
                }
                list += CustomStationConfig(
                    id = id,
                    name = name,
                    frequency = o.optString("frequency", "108.0 FM"),
                    treeUri = o.optString("treeUri", "").takeIf { it.isNotBlank() },
                    fileUris = files,
                    logoPath = o.optString("logoPath", "").takeIf { it.isNotBlank() },
                    shuffle = o.optBoolean("shuffle", true)
                )
            }
            list.toMutableList()
        }.getOrElse { mutableListOf() }
    }

    private fun persistCustomStationsToPrefs() {
        val arr = JSONArray()
        for (c in customStationsList) {
            val o = JSONObject()
                .put("id", c.id)
                .put("name", c.name)
                .put("frequency", c.frequency)
                .put("shuffle", c.shuffle)
            if (!c.treeUri.isNullOrBlank()) o.put("treeUri", c.treeUri)
            if (!c.logoPath.isNullOrBlank()) o.put("logoPath", c.logoPath)
            if (c.fileUris.isNotEmpty()) {
                val fArr = JSONArray()
                c.fileUris.forEach { fArr.put(it) }
                o.put("fileUris", fArr)
            }
            arr.put(o)
        }
        prefs.edit().putString(KEY_CUSTOM_STATIONS, arr.toString()).apply()
    }

    fun totalCachedBytes(): Long {
        if (!cacheStationsDir.exists()) return 0L
        return cacheStationsDir.walkTopDown().filter { it.isFile }.sumOf { it.length() }
    }

    private fun safeFolderName(stationId: String): String = stationId.replace(":", "__")
    private fun stationIdFromFolderName(folderName: String): String = folderName.replace("__", ":")

    private fun cachedTargetFile(stationId: String, relativePath: String, remoteUrl: String): File {
        val stationDir = File(cacheStationsDir, safeFolderName(stationId))
        val prefix = "$stationId/"
        val rawRel = if (relativePath.startsWith(prefix)) relativePath.removePrefix(prefix) else relativePath
        val rel = rawRel.ifBlank { remoteUrl.substringAfterLast('/', "clip.m4a").ifBlank { "clip.m4a" } }
        return File(stationDir, rel)
    }

    private fun existingCachedFile(stationId: String, relativePath: String, remoteUrl: String?): File? {
        if (remoteUrl == null) return null
        val file = cachedTargetFile(stationId, relativePath, remoteUrl)
        return if (file.exists() && file.isFile && !file.name.endsWith(".part") && file.length() > 16_384L) file else null
    }

    private fun existingContinuousCachedFile(stationId: String, relativePath: String, remoteUrl: String?): File? {
        existingCachedFile(stationId, relativePath, remoteUrl)?.let { return it }
        val stationDir = File(cacheStationsDir, safeFolderName(stationId))
        val topFiles = stationDir.listFiles()
            ?.filter { it.isFile && !it.name.endsWith(".part") && it.length() > 65_536L && it.extension.lowercase() in SUPPORTED_LOCAL_AUDIO_EXTS }
            .orEmpty()
        return if (topFiles.size == 1) topFiles[0] else null
    }

    fun isCachedFileUri(uri: String?): Boolean {
        if (uri == null || !uri.startsWith("file://")) return false
        val path = uri.removePrefix("file://")
        val root = cacheStationsDir.absolutePath
        return path.startsWith("$root/") || path == root
    }

    fun evictCorruptCachedFile(uri: String) {
        if (!isCachedFileUri(uri)) return
        val file = File(uri.removePrefix("file://"))
        runCatching { file.delete() }
        rescanLibraries()
    }

    private fun isLikelyAudioContainerHeader(file: File): Boolean {
        if (!file.exists() || file.length() <= 16_384L) return false
        return runCatching {
            val head = ByteArray(16)
            val read = file.inputStream().use { it.read(head) }
            if (read < 8) return@runCatching false
            val firstNonSpace = head.take(read).map { it.toInt() and 0xFF }.firstOrNull { it > 0x20 } ?: return@runCatching false
            // Reject HTML / XML / JSON error bodies saved as audio
            firstNonSpace != '<'.code && firstNonSpace != '{'.code
        }.getOrDefault(false)
    }

    private fun downloadClipToCache(stationId: String, relativePath: String, remoteUrl: String): Boolean {
        val target = cachedTargetFile(stationId, relativePath, remoteUrl)
        val part = File(target.parentFile, "${target.name}.part")
        target.parentFile?.mkdirs()
        var conn: HttpURLConnection? = null
        return try {
            conn = (URL(remoteUrl).openConnection() as HttpURLConnection).apply {
                connectTimeout = 15_000
                readTimeout = 45_000
                requestMethod = "GET"
            }
            if (conn.responseCode !in 200..299) return false
            val expectedLength = conn.contentLengthLong
            conn.inputStream.use { input ->
                FileOutputStream(part).use { out ->
                    val buf = ByteArray(16_384)
                    while (true) {
                        val n = input.read(buf)
                        if (n < 0) break
                        out.write(buf, 0, n)
                    }
                }
            }
            val actualLength = part.length()
            if (actualLength <= 16_384L || (expectedLength > 0L && actualLength < expectedLength) || !isLikelyAudioContainerHeader(part)) {
                part.delete()
                return false
            }
            if (target.exists()) target.delete()
            part.renameTo(target)
        } catch (_: Throwable) {
            runCatching { part.delete() }
            false
        } finally {
            conn?.disconnect()
        }
    }

    private fun enforceCacheLimit(protectedStationId: String) {
        val protectedFolders = buildSet {
            add(safeFolderName(protectedStationId))
            pinnedStationIds.forEach { add(safeFolderName(it)) }
            _state.value.downloadingStations.forEach { add(safeFolderName(it)) }
        }
        val unpinnedFolders = cacheStationsDir.listFiles()
            ?.filter { it.isDirectory && it.name !in protectedFolders }
            ?.sortedBy { it.lastModified() }
            ?: return

        var unpinnedBytes = unpinnedFolders.sumOf { dir ->
            dir.walkTopDown().filter { it.isFile }.sumOf { it.length() }
        }
        if (unpinnedBytes <= MAX_AUTO_CACHE_BYTES) return

        for (dir in unpinnedFolders) {
            if (unpinnedBytes <= MAX_AUTO_CACHE_BYTES) break
            val sz = dir.walkTopDown().filter { it.isFile }.sumOf { it.length() }
            dir.deleteRecursively()
            unpinnedBytes -= sz
        }
    }

    private fun trimmedDirectoryBase(url: String): String? {
        val idx = url.lastIndexOf('/')
        return if (idx > 8) url.substring(0, idx) else null
    }

    private fun buildUrl(base: String, rel: String): String? {
        if (rel.startsWith("http://") || rel.startsWith("https://")) return rel
        if (base.isBlank()) return null
        val encodedPath = rel.split('/').joinToString("/") { seg ->
            java.net.URLEncoder.encode(seg, "UTF-8").replace("+", "%20")
        }
        return "$base/${encodedPath.trimStart('/')}"
    }

    private fun resolveStationId(raw: String): String {
        val norm = raw.lowercase().replace("_", "-")
        if (norm in setOf("flash-fm", "cocoteo-fm", "dirty-south-classics", "back-country-radio", "afrobank-fm", "the-chamber-106-6", "vice-city-fm", "v-rock", "emotion-98-3", "vcrr", "honey-fm", "stockyard-fm", "worldwide-fm", "circoloco-records-radio", "kaleidoscope-fm", "radio-la-ola", "radio-on-u", "gloriana-blues-radio", "leonida-jazz-radio", "symphony-fm", "the-vault-radio", "wktt", "the-wipe")) {
            return norm
        }
        return when (norm) {
            "vice-city-rap-radio" -> "vcrr"
            "circoloco-records" -> "circoloco-records-radio"
            else -> norm
        }
    }

    private fun parseManifestJson(raw: String): ParsedManifest {
        val obj = JSONObject(raw)
        val baseUrl = obj.optString("baseURL", "").takeIf { it.isNotBlank() }
        val stationsArr = obj.optJSONArray("stations")
        val stations = ArrayList<ManifestStationJson>()
        if (stationsArr != null) {
            for (i in 0 until stationsArr.length()) {
                val s = stationsArr.optJSONObject(i) ?: continue
                stations += ManifestStationJson(
                    id = s.optString("id"),
                    name = s.optString("name", "").takeIf { it.isNotBlank() },
                    continuous = s.optJSONObject("continuous")?.let(::parseClip),
                    tracks = parseClipArray(s.optJSONArray("tracks")),
                    dj = parseClipArray(s.optJSONArray("dj")),
                    ads = parseClipArray(s.optJSONArray("ads")),
                    idents = parseClipArray(s.optJSONArray("idents")),
                    news = parseClipArray(s.optJSONArray("news"))
                )
            }
        }
        val podsArr = obj.optJSONArray("podcasts")
        val pods = ArrayList<ManifestEpisodeJson>()
        if (podsArr != null) {
            for (i in 0 until podsArr.length()) {
                val p = podsArr.optJSONObject(i) ?: continue
                pods += ManifestEpisodeJson(
                    id = p.optString("id"),
                    showName = p.optString("showName"),
                    title = p.optString("title"),
                    host = p.optString("host", "").takeIf { it.isNotBlank() },
                    path = p.optString("path"),
                    duration = p.optDouble("duration", 1200.0),
                    description = p.optString("description", "").takeIf { it.isNotBlank() }
                )
            }
        }
        return ParsedManifest(baseUrl, stations, pods)
    }

    private fun parseClipArray(arr: org.json.JSONArray?): List<ManifestClipJson> {
        if (arr == null) return emptyList()
        return List(arr.length()) { idx -> parseClip(arr.optJSONObject(idx) ?: JSONObject()) }
    }

    private fun parseClip(c: JSONObject): ManifestClipJson = ManifestClipJson(
        id = c.optString("id", "").takeIf { it.isNotBlank() },
        title = c.optString("title", "Track"),
        artist = c.optString("artist", "").takeIf { it.isNotBlank() },
        path = c.optString("path", ""),
        duration = c.optDouble("duration", 180.0),
        byteSize = if (c.has("byteSize")) c.optLong("byteSize") else null
    )

    private fun t(zh: String, en: String): String = if (isChineseProvider()) zh else en

    private data class ParsedManifest(
        val baseUrl: String?,
        val stations: List<ManifestStationJson>,
        val podcasts: List<ManifestEpisodeJson>
    )

    private data class ManifestStationJson(
        val id: String,
        val name: String?,
        val continuous: ManifestClipJson?,
        val tracks: List<ManifestClipJson>,
        val dj: List<ManifestClipJson>,
        val ads: List<ManifestClipJson>,
        val idents: List<ManifestClipJson>,
        val news: List<ManifestClipJson>
    )

    private data class ManifestClipJson(
        val id: String?,
        val title: String,
        val artist: String?,
        val path: String,
        val duration: Double,
        val byteSize: Long?
    )

    private data class ManifestEpisodeJson(
        val id: String,
        val showName: String,
        val title: String,
        val host: String?,
        val path: String,
        val duration: Double,
        val description: String?
    )

    companion object {
        const val DEFAULT_TRIAL_BASE_URL = "https://audio.gtamusic.fun/stations"
        private const val KEY_USE_CUSTOM = "gta6.useCustomRemoteSource"
        private const val KEY_REMOTE_URL = "gta6.remoteManifestOrBaseURL"
        private const val KEY_USE_GTAMUSIC = "gta6.useGTAMusicFunSource"
        private const val KEY_TRIAL_BASE_URL = "gta6.trialSourceBaseURL"
        private const val KEY_AUTO_CACHE = "gta6.autoCacheEnabled"
        private const val KEY_R2_MIRROR_V2 = "gta6.r2OfflineMirrorV2"
        private const val KEY_PINNED_STATIONS = "gta6.pinnedOfflineStationIDs"
        private const val KEY_PINNED_MIGRATION_V1 = "gta6.pinnedOfflineMigrationV1"
        private const val KEY_CUSTOM_STATIONS = "gta6.customStationsV1"
        private const val MAX_AUTO_CACHE_BYTES = 2_500_000_000L
        private val SUPPORTED_LOCAL_AUDIO_EXTS = setOf("mp3", "flac", "m4a", "ogg", "wav", "aac", "opus", "mp4")
        private val COVER_FILENAMES = setOf("cover.jpg", "cover.jpeg", "cover.png", "folder.jpg", "folder.png", "front.jpg", "front.png", "artwork.jpg", "artwork.png")
        private val PODCAST_ONLY_IDS = setOf(
            "the-sniper-of-la-perle",
            "drunk-kings",
            "final-act",
            "fuck-marry-murder",
            "the-safe-trap",
            "vice-city-true-stories",
            "thrillbilly-mud-club-radio"
        )
    }
}
