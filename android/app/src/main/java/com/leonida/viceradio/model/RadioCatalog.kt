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
            id = "ep-wipe-dr-nita",
            showName = "The Wipe On Demand",
            title = "Ask Dr. Nita: Leonida Relationships After Dark",
            host = "Dr. Nita (Anitta)",
            duration = 1480.0,
            description = "Late-night call-in advice from Vice City's sharpest relationship therapist.",
            accentHex = "#00C2CB",
            artworkName = "the-wipe",
            synthGenre = SynthGenre.TALK_AMBIENT
        ),
        OnDemandEpisode(
            id = "ep-wktt-bastion",
            showName = "WKTT Podcast Archive",
            title = "The Richard Bastion Show: Gator Watch Special",
            host = "Richard Bastion (Jason Sudeikis)",
            duration = 1845.0,
            description = "Unfiltered Leonida talk radio covering Grassrivers mysteries and HOA wars.",
            accentHex = "#FF595E",
            artworkName = "wktt",
            synthGenre = SynthGenre.TALK_AMBIENT
        ),
        OnDemandEpisode(
            id = "ep-vault-mix",
            showName = "The Vault Sessions",
            title = "Midnight Under The Vault (Continuous Mix)",
            host = "DJ Pretzel",
            duration = 2420.0,
            description = "High-energy underground club set recorded live inside The Vault.",
            accentHex = "#3A86FF",
            artworkName = "the-vault-radio",
            synthGenre = SynthGenre.HOUSE_TECHNO
        ),
        OnDemandEpisode(
            id = "ep-vice-city-synth",
            showName = "Vice City FM Specials",
            title = "Neon Dusk Synthwave Anthology",
            host = "DJ Al & Madame Brigitte",
            duration = 2110.0,
            description = "Cruising down Ocean Drive at sunset with classic and modern synth cuts.",
            accentHex = "#00F5D4",
            artworkName = "vice-city-fm",
            synthGenre = SynthGenre.SYNTH_POP
        )
    )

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
            defaultStreamUrl = "https://radio.mingg.qzz.io/stations/flash-fm.m4a",
            fallbackStreamUrl = "https://audio.gtamusic.fun/stations/p331__yVXW0.m4a"
        )
    )
}
