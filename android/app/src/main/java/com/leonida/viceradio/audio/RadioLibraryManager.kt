package com.leonida.viceradio.audio

import android.content.Context
import android.content.SharedPreferences
import com.leonida.viceradio.model.AudioClip
import com.leonida.viceradio.model.BroadcastSegmentKind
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
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL

data class LibraryUiSnapshot(
    val librariesByStation: Map<String, StationAudioLibrary> = emptyMap(),
    val customEpisodes: List<OnDemandEpisode> = emptyList(),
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
    private val cachedManifestFile = File(cacheRoot, "remote_manifest.json")

    private var remoteManifest: ParsedManifest? = null
    private var autoCacheJob: Job? = null
    private var activeAutoCacheStationId: String? = null
    private var stationsCatalog: List<RadioStation> = emptyList()

    private val _state = MutableStateFlow(
        LibraryUiSnapshot(
            useCustomRemoteSource = prefs.getBoolean(KEY_USE_CUSTOM, false),
            remoteManifestOrBaseUrl = prefs.getString(KEY_REMOTE_URL, "") ?: "",
            useGTAMusicFunSource = prefs.getBoolean(KEY_USE_GTAMUSIC, true),
            trialSourceBaseUrl = prefs.getString(KEY_TRIAL_BASE_URL, DEFAULT_TRIAL_BASE_URL)
                ?.trim()?.ifBlank { DEFAULT_TRIAL_BASE_URL } ?: DEFAULT_TRIAL_BASE_URL,
            autoCacheEnabled = prefs.getBoolean(KEY_AUTO_CACHE, false)
        )
    )
    val state: StateFlow<LibraryUiSnapshot> = _state.asStateFlow()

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
                        val cached = existingCachedFile(sid, mc.path, rUrl)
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
                    val slug = station.id.substringAfterLast(':')
                    val relPath = if (station.gameId == "vi") "${station.id}.m4a" else "games/${station.gameId}/$slug.m4a"
                    val rUrl = "$base/$relPath"
                    val cached = existingCachedFile(station.id, relPath, rUrl)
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
                val url = resolvedTrialStreamUrl(station) ?: return@forEach
                val rel = "gtamusic-${safeFolderName(station.id)}.m4a"
                val cached = existingCachedFile(station.id, rel, url)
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

        _state.value = _state.value.copy(
            librariesByStation = resultMap,
            customEpisodes = customEpisodes,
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

        _state.value = _state.value.copy(downloadingStations = _state.value.downloadingStations + stationId)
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
        File(cacheStationsDir, safeFolderName(stationId)).deleteRecursively()
        rescanLibraries()
        _state.value = _state.value.copy(
            lastSyncMessage = t("已清除 $stationId 的离线缓存", "Cleared cache for $stationId")
        )
    }

    fun clearAllCache() {
        cancelAutoCache()
        cacheStationsDir.deleteRecursively()
        cacheStationsDir.mkdirs()
        rescanLibraries()
        _state.value = _state.value.copy(
            lastSyncMessage = t("已清空全部离线缓存", "Cleared all offline radio cache")
        )
    }

    fun totalCachedBytes(): Long {
        if (!cacheStationsDir.exists()) return 0L
        return cacheStationsDir.walkTopDown().filter { it.isFile }.sumOf { it.length() }
    }

    private fun safeFolderName(stationId: String): String = stationId.replace(":", "__")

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
        return if (file.exists() && file.isFile && file.length() > 1024L) file else null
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
            if (part.length() <= 1024L) {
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
        if (totalCachedBytes() <= MAX_AUTO_CACHE_BYTES) return
        val protected = safeFolderName(protectedStationId)
        val folders = cacheStationsDir.listFiles()?.filter { it.isDirectory && it.name != protected }
            ?.sortedBy { it.lastModified() } ?: return
        for (dir in folders) {
            if (totalCachedBytes() <= MAX_AUTO_CACHE_BYTES) break
            dir.deleteRecursively()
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
        private const val MAX_AUTO_CACHE_BYTES = 1_200_000_000L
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
