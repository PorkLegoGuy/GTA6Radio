package com.leonida.viceradio.model

enum class SynthGenre {
    SYNTH_POP,
    HIP_HOP,
    LATIN,
    ROCK_METAL,
    COUNTRY,
    HOUSE_TECHNO,
    JAZZ_BLUES,
    CLASSICAL,
    TALK_AMBIENT
}

enum class BroadcastSegmentKind {
    MUSIC,
    DJ,
    AD,
    IDENT,
    NEWS,
    TALK,
    DEMO,
    OFF;

    fun localizedBadge(isChinese: Boolean): String = when (this) {
        MUSIC -> if (isChinese) "正在播放" else "MUSIC"
        DJ -> if (isChinese) "DJ 串场" else "DJ TALK"
        AD -> if (isChinese) "电台广告" else "COMMERCIAL"
        IDENT -> if (isChinese) "台呼" else "IDENT"
        NEWS -> if (isChinese) "新闻" else "NEWS"
        TALK -> if (isChinese) "脱口秀" else "TALK"
        DEMO -> if (isChinese) "演示模式" else "DEMO"
        OFF -> if (isChinese) "已关闭" else "OFF"
    }
}

enum class StationSourceStatus {
    BUILT_IN_DEMO,
    REMOTE_STREAM,
    CACHED_OFFLINE,
    LOCAL_FILES;

    fun localizedBadge(isChinese: Boolean): String = when (this) {
        BUILT_IN_DEMO -> if (isChinese) "演示" else "Demo"
        REMOTE_STREAM -> if (isChinese) "在线" else "Live Stream"
        CACHED_OFFLINE -> if (isChinese) "离线缓存" else "Cached"
        LOCAL_FILES -> if (isChinese) "本地电台" else "Local"
    }
}

enum class RadioDisplayMode(val key: String) {
    GTA6_CAROUSEL("gta6Carousel"),
    CLASSIC_WHEEL("classicWheel");

    companion object {
        fun fromKey(key: String?): RadioDisplayMode =
            entries.firstOrNull { it.key == key } ?: GTA6_CAROUSEL
    }
}

enum class RadioTier {
    LIVE_RADIO,
    ON_DEMAND
}

enum class DJCadence(val key: String) {
    FREQUENT("frequent"),
    BALANCED("balanced"),
    MUSIC_ONLY("musicOnly");

    companion object {
        fun fromKey(key: String?): DJCadence =
            entries.firstOrNull { it.key == key } ?: BALANCED
    }
}

data class TimedTrack(
    val t: Double,
    val title: String
) {
    fun parsedArtistAndTrack(): Pair<String, String> {
        val cleaned = title.trim()
        val emIdx = cleaned.indexOf(" \u2014 ")
        if (emIdx >= 0) {
            return cleaned.substring(0, emIdx).trim() to cleaned.substring(emIdx + 3).trim()
        }
        val dashIdx = cleaned.indexOf(" - ")
        if (dashIdx >= 0) {
            return cleaned.substring(0, dashIdx).trim() to cleaned.substring(dashIdx + 3).trim()
        }
        return "" to cleaned
    }

    val isCommercialOrBreak: Boolean
        get() {
            val lower = title.lowercase()
            return listOf("commercial", "advert", "news break", "station id", "jingle", "[ad]")
                .any { lower.contains(it) }
        }
}

data class GTAGame(
    val id: String,
    val title: String,
    val shortTitle: String,
    val chineseTitle: String,
    val year: Int,
    val accentHex: String,
    val secondaryHex: String,
    val logoAsset: String,
    val backdropAssets: List<String>,
    val hasOnDemand: Boolean,
    val stations: List<RadioStation>
) {
    fun localizedTitle(isChinese: Boolean): String = if (isChinese) chineseTitle else title
}

data class CustomStationConfig(
    val id: String,
    val name: String,
    val frequency: String = "108.0 FM",
    val treeUri: String? = null,
    val fileUris: List<String> = emptyList(),
    val logoPath: String? = null,
    val shuffle: Boolean = true
)

data class RadioStation(
    val id: String,
    val name: String,
    val frequency: String,
    val genre: String,
    val hosts: String,
    val duration: Double,
    val accentHex: String,
    val secondaryHex: String,
    val isTalk: Boolean,
    val isUnlockable: Boolean,
    val logoFilename: String?,
    val timedTracks: List<TimedTrack>,
    val songList: List<String>,
    val synthGenre: SynthGenre,
    val defaultStreamUrl: String?,
    val fallbackStreamUrl: String? = null,
    val gameId: String = "vi",
    val logoAssetPath: String? = null,
    val isCustomStation: Boolean = false,
    val shuffle: Boolean = true,
    val customLogoPath: String? = null
)

data class AudioClip(
    val id: String,
    val title: String,
    val artist: String,
    val kind: BroadcastSegmentKind,
    val duration: Double,
    val localPath: String?,
    val remoteUrl: String?,
    val relativePath: String,
    val byteSize: Long = 0L,
    val album: String = "",
    val year: String = "",
    val contentUri: String? = null,
    val artworkPath: String? = null
) {
    fun withLocalPath(newPath: String?): AudioClip = copy(localPath = newPath)

    val playbackUri: String?
        get() = contentUri ?: localPath?.let { "file://$it" } ?: remoteUrl
}

data class StationAudioLibrary(
    val stationId: String,
    val continuous: AudioClip? = null,
    val tracks: List<AudioClip> = emptyList(),
    val djClips: List<AudioClip> = emptyList(),
    val ads: List<AudioClip> = emptyList(),
    val idents: List<AudioClip> = emptyList(),
    val news: List<AudioClip> = emptyList(),
    val sourceStatus: StationSourceStatus = StationSourceStatus.BUILT_IN_DEMO
) {
    val allClips: List<AudioClip>
        get() = buildList {
            if (continuous != null) add(continuous)
            addAll(tracks)
            addAll(djClips)
            addAll(ads)
            addAll(idents)
            addAll(news)
        }

    val isEmpty: Boolean
        get() = continuous == null &&
            tracks.isEmpty() &&
            djClips.isEmpty() &&
            ads.isEmpty() &&
            idents.isEmpty() &&
            news.isEmpty()
}

data class OnDemandEpisode(
    val id: String,
    val showName: String,
    val title: String,
    val host: String,
    val duration: Double,
    val description: String,
    val accentHex: String,
    val artworkName: String,
    val synthGenre: SynthGenre,
    val localPath: String? = null,
    val remoteUrl: String? = null,
    val fallbackRemoteUrl: String? = null,
    val relativePath: String = ""
) {
    val playbackUri: String?
        get() = localPath?.let { "file://$it" } ?: remoteUrl
}
