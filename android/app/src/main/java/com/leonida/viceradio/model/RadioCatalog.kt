package com.leonida.viceradio.model

import android.content.Context
import org.json.JSONObject

object RadioCatalog {

    private data class StationStyling(
        val frequency: String,
        val genre: String,
        val accentHex: String,
        val secondaryHex: String,
        val synthGenre: SynthGenre
    )

    private val stylingTable: Map<String, StationStyling> = mapOf(
        "flash-fm" to StationStyling("102.5 FM", "Pop & Dance Hits", "#FF4F7A", "#FF9F43", SynthGenre.SYNTH_POP),
        "cocoteo-fm" to StationStyling("97.5 FM", "Latin / Reggaeton / Dembow", "#FF6B35", "#FFD166", SynthGenre.LATIN),
        "dirty-south-classics" to StationStyling("91.3 FM", "Southern Hip-Hop", "#E83E8C", "#8B3DFF", SynthGenre.HIP_HOP),
        "back-country-radio" to StationStyling("95.7 FM", "Country", "#E09F3E", "#9E2A2B", SynthGenre.COUNTRY),
        "afrobank-fm" to StationStyling("94.1 FM", "Afrobeats & Amapiano", "#00D084", "#FFBE0B", SynthGenre.LATIN),
        "the-chamber-106-6" to StationStyling("106.6 FM", "Heavy & Thrash Metal", "#E63946", "#590D22", SynthGenre.ROCK_METAL),
        "vice-city-fm" to StationStyling("103.1 FM", "Indie / Synthwave / Electro", "#00F5D4", "#8B3DFF", SynthGenre.SYNTH_POP),
        "v-rock" to StationStyling("106.1 FM", "Hard Rock & Classic Metal", "#FF2A54", "#FF8800", SynthGenre.ROCK_METAL),
        "emotion-98-3" to StationStyling("98.3 FM", "'80s Power Ballads & Synth", "#C77DFF", "#FF4F7A", SynthGenre.SYNTH_POP),
        "vcrr" to StationStyling("100.7 FM", "Vice City Rap Radio", "#8B3DFF", "#00BBF9", SynthGenre.HIP_HOP),
        "honey-fm" to StationStyling("104.3 FM", "Contemporary R&B & Pop", "#FFB703", "#FB8500", SynthGenre.SYNTH_POP),
        "stockyard-fm" to StationStyling("99.1 FM", "Alt Country & Crossover", "#F4A261", "#2A9D8F", SynthGenre.COUNTRY),
        "worldwide-fm" to StationStyling("92.3 FM", "Global Grooves & Jazz-Funk", "#00B4D8", "#90E0EF", SynthGenre.HOUSE_TECHNO),
        "circoloco-records-radio" to StationStyling("101.9 FM", "Underground House & Techno", "#F72585", "#7209B7", SynthGenre.HOUSE_TECHNO),
        "kaleidoscope-fm" to StationStyling("93.5 FM", "Psychedelic & Alt Rock", "#9B5DE5", "#00F5D4", SynthGenre.ROCK_METAL),
        "radio-la-ola" to StationStyling("96.9 FM", "Tropical & Latin Alt", "#06D6A0", "#118AB2", SynthGenre.LATIN),
        "radio-on-u" to StationStyling("90.5 FM", "Reggae, Dub & Roots", "#52B788", "#FFCA3A", SynthGenre.LATIN),
        "gloriana-blues-radio" to StationStyling("89.9 FM", "Delta & Classic Blues", "#4EA8DE", "#5E60CE", SynthGenre.JAZZ_BLUES),
        "leonida-jazz-radio" to StationStyling("88.7 FM", "Smooth & Classic Jazz", "#48CAE4", "#0F6B8A", SynthGenre.JAZZ_BLUES),
        "symphony-fm" to StationStyling("88.1 FM", "Classical Orchestral", "#E5C158", "#7B2CBF", SynthGenre.CLASSICAL),
        "the-vault-radio" to StationStyling("107.3 FM", "Club & Electronic (Unlockable)", "#3A86FF", "#FF006E", SynthGenre.HOUSE_TECHNO),
        "wktt" to StationStyling("AM 820", "Klang Talk Radio", "#FF595E", "#FFCA3A", SynthGenre.TALK_AMBIENT),
        "the-wipe" to StationStyling("AM 740", "Leonida Talk & Advice", "#00C2CB", "#FF4F7A", SynthGenre.TALK_AMBIENT)
    )

    val builtInEpisodes: List<OnDemandEpisode> = listOf(
        OnDemandEpisode(
            id = "drunk-kings",
            showName = "Drunk Kings",
            title = "Drunk Kings: Full GTA VI Roundtable",
            host = "DJ EFN, DJ Stevie J, Wax & N.O.R.E.",
            duration = 2414.0,
            description = "Hip-hop and culture roundtable podcast featuring Denzel Curry, HoodBrat and Krissy.",
            accentHex = "#FF9F1C",
            artworkName = "drunk-kings",
            synthGenre = SynthGenre.TALK_AMBIENT,
            remoteUrl = "https://audio.gtamusic.fun/stations/7sqUadYuiyM.m4a",
            fallbackRemoteUrl = "https://audio.gtamusic.fun/stations/7sqUadYuiyM.m4a"
        ),
        OnDemandEpisode(
            id = "final-act",
            showName = "Final Act",
            title = "Final Act: Floyd Hebert & Debra McRae",
            host = "Reagan Carter (Renée Felice Smith)",
            duration = 3063.0,
            description = "Investigative true-crime podcast revisiting the murders of Floyd Hebert and Debra McRae, featuring Wade Hebert, J.B. Bradshaw and Dave Norton.",
            accentHex = "#C77DFF",
            artworkName = "final-act",
            synthGenre = SynthGenre.TALK_AMBIENT,
            remoteUrl = "https://audio.gtamusic.fun/stations/gzDouepDNR4.m4a",
            fallbackRemoteUrl = "https://audio.gtamusic.fun/stations/gzDouepDNR4.m4a"
        ),
        OnDemandEpisode(
            id = "fuck-marry-murder",
            showName = "Fuck, Marry, Murder",
            title = "Fuck, Marry, Murder: Complete Episodes",
            host = "Chloe Fineman & Sarah Sherman",
            duration = 3947.0,
            description = "Comedy and true-crime podcast starring Chloe Fineman as Amber and Sarah Sherman as Sienna with Allegra Henderson, Andy Lucien, Armando Riesco and Bill English.",
            accentHex = "#EF233C",
            artworkName = "fuck-marry-murder",
            synthGenre = SynthGenre.TALK_AMBIENT,
            remoteUrl = "https://audio.gtamusic.fun/stations/yGq7Edtl-ps.m4a",
            fallbackRemoteUrl = "https://audio.gtamusic.fun/stations/yGq7Edtl-ps.m4a"
        ),
        OnDemandEpisode(
            id = "the-safe-trap",
            showName = "The Safe Trap",
            title = "The Safe Trap: Full Broadcast Archive",
            host = "Freddie Gibbs, The Alchemist, Reena & Donny DuLo",
            duration = 2116.0,
            description = "Leonida On Demand podcast starring Freddie Gibbs as Freddie and The Alchemist, with Shaundrea Tijera DeWitt and Poondaga.",
            accentHex = "#00F5D4",
            artworkName = "the-safe-trap",
            synthGenre = SynthGenre.TALK_AMBIENT,
            remoteUrl = "https://audio.gtamusic.fun/stations/r49m8lWlv2U.m4a",
            fallbackRemoteUrl = "https://audio.gtamusic.fun/stations/r49m8lWlv2U.m4a"
        ),
        OnDemandEpisode(
            id = "vice-city-true-stories",
            showName = "Vice City True Stories",
            title = "Vice City True Stories: Documentary Series",
            host = "Billy Corben & Bradley Walker",
            duration = 1465.0,
            description = "Documentary-style Vice City podcast narrated by Billy Corben and hosted by Bradley Walker with Yul Vazquez, Lucy Lopez and Yancey Arias.",
            accentHex = "#FF4F7A",
            artworkName = "vice-city-true-stories",
            synthGenre = SynthGenre.TALK_AMBIENT,
            remoteUrl = "https://audio.gtamusic.fun/stations/B1pkLW8on_o.m4a",
            fallbackRemoteUrl = "https://audio.gtamusic.fun/stations/B1pkLW8on_o.m4a"
        ),
        OnDemandEpisode(
            id = "the-sniper-of-la-perle",
            showName = "The Sniper of La Perle",
            title = "The Sniper of La Perle (Unlockable Mixtape)",
            host = "Kodak Black • Presented by Michaël Brun",
            duration = 2387.0,
            description = "Unlockable Haitian and Caribbean mixtape station hosted by Kodak Black and presented by Michaël Brun featuring 22 tracks.",
            accentHex = "#FFD166",
            artworkName = "the-sniper-of-la-perle",
            synthGenre = SynthGenre.LATIN,
            remoteUrl = "https://audio.gtamusic.fun/stations/zYTQuZuzSqY.m4a",
            fallbackRemoteUrl = "https://audio.gtamusic.fun/stations/zYTQuZuzSqY.m4a"
        ),
        OnDemandEpisode(
            id = "thrillbilly-mud-club-radio",
            showName = "Thrillbilly Mud Club Radio",
            title = "Thrillbilly Mud Club Radio (Pirate Broadcast)",
            host = "Kelly County Pirate Feed",
            duration = 5021.0,
            description = "Localized pirate radio station around Kelly County blending thrash metal, nu-metal and southern hip-hop (20 songs).",
            accentHex = "#F77F00",
            artworkName = "thrillbilly-mud-club-radio",
            synthGenre = SynthGenre.ROCK_METAL,
            remoteUrl = "https://audio.gtamusic.fun/stations/3aHdUYVFH9g.m4a",
            fallbackRemoteUrl = "https://audio.gtamusic.fun/stations/3aHdUYVFH9g.m4a"
        )
    )

    fun loadGames(context: Context, customConfigs: List<CustomStationConfig> = emptyList()): List<GTAGame> {
        val viStations = loadStations(context)
        val parsed = runCatching {
            val raw = context.assets.open("gta_games_catalog.json").bufferedReader().use { it.readText() }
            parseGamesJson(raw, viStations)
        }.getOrElse { emptyList() }

        val baseGames = parsed.ifEmpty {
            listOf(
                GTAGame(
                    id = "vi",
                    title = "Grand Theft Auto VI",
                    shortTitle = "GTA VI",
                    chineseTitle = "侠盗猎车手 VI",
                    year = 2026,
                    accentHex = "#FF4F7A",
                    secondaryHex = "#8B3DFF",
                    logoAsset = "GameAssets/GameLogos/vi.webp",
                    backdropAssets = emptyList(),
                    hasOnDemand = true,
                    stations = viStations
                )
            )
        }
        return mergeCustomStations(baseGames, customConfigs)
    }

    fun mergeCustomStations(baseGames: List<GTAGame>, customConfigs: List<CustomStationConfig>): List<GTAGame> {
        val customStations = customConfigs.mapNotNull { cfg ->
            val trimmedName = cfg.name.trim()
            if (trimmedName.isEmpty()) return@mapNotNull null
            val freq = cfg.frequency.trim().ifEmpty { "108.0 FM" }
            RadioStation(
                id = cfg.id,
                name = trimmedName,
                frequency = freq,
                genre = "Self Radio",
                hosts = "",
                duration = 3600.0,
                accentHex = "#00F5D4",
                secondaryHex = "#FF4F7A",
                isTalk = false,
                isUnlockable = false,
                logoFilename = "app-brand-mark.png",
                timedTracks = emptyList(),
                songList = emptyList(),
                synthGenre = SynthGenre.SYNTH_POP,
                defaultStreamUrl = null,
                fallbackStreamUrl = null,
                gameId = "custom",
                logoAssetPath = "StationLogos/app-brand-mark.png",
                isCustomStation = true,
                shuffle = cfg.shuffle,
                customLogoPath = cfg.logoPath?.takeIf { it.isNotBlank() }
            )
        }
        if (customStations.isEmpty()) return baseGames

        val updated = baseGames.map { g ->
            if (g.id == "vi") g.copy(stations = g.stations + customStations) else g
        }.toMutableList()
        val viBackdrops = baseGames.firstOrNull { it.id == "vi" }?.backdropAssets.orEmpty()
        updated += GTAGame(
            id = "custom",
            title = "Self Radio",
            shortTitle = "Self FM",
            chineseTitle = "自建本地电台",
            year = 2026,
            accentHex = "#00F5D4",
            secondaryHex = "#FF4F7A",
            logoAsset = "StationLogos/app-brand-mark.png",
            backdropAssets = viBackdrops,
            hasOnDemand = false,
            stations = customStations
        )
        return updated
    }

    private fun parseGamesJson(rawJson: String, viStations: List<RadioStation>): List<GTAGame> {
        val root = JSONObject(rawJson)
        val arr = root.optJSONArray("games") ?: return emptyList()
        val games = ArrayList<GTAGame>(arr.length())
        for (i in 0 until arr.length()) {
            val g = arr.optJSONObject(i) ?: continue
            val gid = g.optString("id")
            if (gid.isBlank()) continue
            val bdArr = g.optJSONArray("backdropAssets")
            val backdrops = buildList {
                if (bdArr != null) {
                    for (b in 0 until bdArr.length()) {
                        val p = bdArr.optString(b)
                        if (p.isNotBlank()) add(p)
                    }
                }
            }
            val gameStations = if (gid == "vi") {
                viStations
            } else {
                parseGameStations(gid, g)
            }
            games += GTAGame(
                id = gid,
                title = g.optString("title", gid),
                shortTitle = g.optString("shortTitle", gid.uppercase()),
                chineseTitle = g.optString("chineseTitle", g.optString("shortTitle", gid)),
                year = g.optInt("year", 2026),
                accentHex = g.optString("accentHex", "#FF4F7A"),
                secondaryHex = g.optString("secondaryHex", "#8B3DFF"),
                logoAsset = g.optString("logoAsset", "GameAssets/GameLogos/$gid.webp"),
                backdropAssets = backdrops,
                hasOnDemand = g.optBoolean("hasOnDemand", gid == "vi"),
                stations = gameStations
            )
        }
        return games
    }

    private fun parseGameStations(gameId: String, gameObj: JSONObject): List<RadioStation> {
        val arr = gameObj.optJSONArray("stations") ?: return emptyList()
        val list = ArrayList<RadioStation>(arr.length())
        val defAccent = gameObj.optString("accentHex", "#FF4F7A")
        val defSecondary = gameObj.optString("secondaryHex", "#8B3DFF")
        for (i in 0 until arr.length()) {
            val obj = arr.optJSONObject(i) ?: continue
            val id = obj.optString("id")
            if (id.isBlank()) continue
            val isTalk = obj.optBoolean("isTalk", false)
            val synth = when (obj.optString("synthGenre")) {
                "rockMetal" -> SynthGenre.ROCK_METAL
                "hipHop" -> SynthGenre.HIP_HOP
                "latin" -> SynthGenre.LATIN
                "country" -> SynthGenre.COUNTRY
                "houseTechno" -> SynthGenre.HOUSE_TECHNO
                "jazzBlues" -> SynthGenre.JAZZ_BLUES
                "classical" -> SynthGenre.CLASSICAL
                "talkAmbient" -> SynthGenre.TALK_AMBIENT
                else -> if (isTalk) SynthGenre.TALK_AMBIENT else SynthGenre.SYNTH_POP
            }
            val tracksArr = obj.optJSONArray("tracks")
            val timedTracks = buildList {
                if (tracksArr != null) {
                    for (j in 0 until tracksArr.length()) {
                        val tObj = tracksArr.optJSONObject(j) ?: continue
                        add(TimedTrack(t = tObj.optDouble("t", 0.0), title = tObj.optString("title", "")))
                    }
                }
            }
            val streamRaw = obj.optString("streamURL", "").takeIf { it.isNotBlank() }
            val fallbackRaw = obj.optString("fallbackStreamURL", "").takeIf { it.isNotBlank() }
            list += RadioStation(
                id = id,
                name = obj.optString("name", id),
                frequency = obj.optString("frequency", if (isTalk) "AM 820" else "99.9 FM"),
                genre = obj.optString("genre", if (isTalk) "Talk Radio" else "GTA Radio"),
                hosts = obj.optString("hosts", ""),
                duration = obj.optDouble("duration", 3600.0),
                accentHex = obj.optString("accentHex", defAccent),
                secondaryHex = obj.optString("secondaryHex", defSecondary),
                isTalk = isTalk,
                isUnlockable = obj.optBoolean("isUnlockable", false),
                logoFilename = obj.optString("logoFilename", "").takeIf { it.isNotBlank() },
                timedTracks = timedTracks,
                songList = emptyList(),
                synthGenre = synth,
                defaultStreamUrl = streamRaw,
                fallbackStreamUrl = fallbackRaw,
                gameId = gameId,
                logoAssetPath = obj.optString("logoAsset", "").takeIf { it.isNotBlank() }
            )
        }
        return list
    }

    fun loadStations(context: Context): List<RadioStation> {
        return runCatching {
            val raw = context.assets.open("gtavi_data.json").bufferedReader().use { it.readText() }
            parseStationsJson(raw)
        }.getOrElse { fallbackStations() }.ifEmpty { fallbackStations() }
    }

    fun parseStationsJson(rawJson: String): List<RadioStation> {
        val root = JSONObject(rawJson)
        val arr = root.optJSONArray("stations") ?: return emptyList()
        val list = ArrayList<RadioStation>(arr.length())
        for (i in 0 until arr.length()) {
            val obj = arr.optJSONObject(i) ?: continue
            val id = obj.optString("id")
            if (id.isBlank()) continue
            val isTalk = obj.optBoolean("isTalk", false)
            val style = stylingTable[id] ?: StationStyling(
                frequency = "99.9 FM",
                genre = if (isTalk) "Talk Radio" else "Leonida Music",
                accentHex = "#FF4F7A",
                secondaryHex = "#8B3DFF",
                synthGenre = if (isTalk) SynthGenre.TALK_AMBIENT else SynthGenre.SYNTH_POP
            )

            val tracksArr = obj.optJSONArray("tracks")
            val timedTracks = buildList {
                if (tracksArr != null) {
                    for (j in 0 until tracksArr.length()) {
                        val tObj = tracksArr.optJSONObject(j) ?: continue
                        add(TimedTrack(t = tObj.optDouble("t", 0.0), title = tObj.optString("title", "")))
                    }
                }
            }

            val songsArr = obj.optJSONArray("songs")
            val songs = buildList {
                if (songsArr != null) {
                    for (j in 0 until songsArr.length()) {
                        val s = songsArr.optString(j)
                        if (s.isNotBlank()) add(s)
                    }
                }
            }

            val streamRaw = obj.optString("streamURL", "").takeIf { it.isNotBlank() }
            val fallbackRaw = obj.optString("fallbackStreamURL", "").takeIf { it.isNotBlank() }
            list += RadioStation(
                id = id,
                name = obj.optString("name", id),
                frequency = style.frequency,
                genre = style.genre,
                hosts = obj.optString("hosts", ""),
                duration = obj.optDouble("duration", 3600.0),
                accentHex = style.accentHex,
                secondaryHex = style.secondaryHex,
                isTalk = isTalk,
                isUnlockable = obj.optBoolean("isUnlockable", false),
                logoFilename = obj.optString("logoFilename", "").takeIf { it.isNotBlank() },
                timedTracks = timedTracks,
                songList = songs,
                synthGenre = style.synthGenre,
                defaultStreamUrl = streamRaw,
                fallbackStreamUrl = fallbackRaw
            )
        }
        return list
    }

    private fun fallbackStations(): List<RadioStation> = listOf(
        RadioStation(
            id = "flash-fm",
            name = "Flash FM",
            frequency = "102.5 FM",
            genre = "Pop & Dance Hits",
            hosts = "Robyn and Alex Consani",
            duration = 19645.0,
            accentHex = "#FF4F7A",
            secondaryHex = "#FF9F43",
            isTalk = false,
            isUnlockable = false,
            logoFilename = "flash-fm.png",
            timedTracks = listOf(TimedTrack(0.0, "Chappell Roan \u2014 HOT TO GO!")),
            songList = emptyList(),
            synthGenre = SynthGenre.SYNTH_POP,
            defaultStreamUrl = "https://audio.gtamusic.fun/stations/p331__yVXW0.m4a",
            fallbackStreamUrl = "https://audio.gtamusic.fun/stations/p331__yVXW0.m4a"
        )
    )
}
