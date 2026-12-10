import Foundation

private struct BundledGTAVIData: Decodable {
    let game: String
    let stations: [BundledStation]

    struct BundledStation: Decodable {
        let id: String
        let name: String
        let duration: Double
        let hosts: String
        let isTalk: Bool
        let isUnlockable: Bool
        let logoFilename: String
        let tracks: [TimedTrack]
        let songs: [String]
        let streamURL: String?
        let fallbackStreamURL: String?
    }
}

private struct StationStyling {
    let frequency: String
    let genre: String
    let accentHex: String
    let secondaryHex: String
    let synthGenre: SynthGenre
}

final class RadioCatalog {
    static let shared = RadioCatalog()

    let playableStations: [RadioStation]
    let allStationsWithOff: [RadioStation]
    let quickCarPlayStationIDs: [String] = [
        "flash-fm",
        "vice-city-fm",
        "v-rock",
        "emotion-98-3",
        "cocoteo-fm",
        "afrobank-fm",
        "vcrr"
    ]
    let builtInEpisodes: [OnDemandEpisode]

    private static let stylingTable: [String: StationStyling] = [
        "flash-fm": StationStyling(frequency: "102.5 FM", genre: "Pop & Dance Hits", accentHex: "#FF4F7A", secondaryHex: "#FF9F43", synthGenre: .synthPop),
        "cocoteo-fm": StationStyling(frequency: "97.5 FM", genre: "Latin / Reggaeton / Dembow", accentHex: "#FF6B35", secondaryHex: "#FFD166", synthGenre: .latin),
        "dirty-south-classics": StationStyling(frequency: "91.3 FM", genre: "Southern Hip-Hop", accentHex: "#E83E8C", secondaryHex: "#8B3DFF", synthGenre: .hipHop),
        "back-country-radio": StationStyling(frequency: "95.7 FM", genre: "Country", accentHex: "#E09F3E", secondaryHex: "#9E2A2B", synthGenre: .country),
        "afrobank-fm": StationStyling(frequency: "94.1 FM", genre: "Afrobeats & Amapiano", accentHex: "#00D084", secondaryHex: "#FFBE0B", synthGenre: .latin),
        "the-chamber-106-6": StationStyling(frequency: "106.6 FM", genre: "Heavy & Thrash Metal", accentHex: "#E63946", secondaryHex: "#590D22", synthGenre: .rockMetal),
        "vice-city-fm": StationStyling(frequency: "103.1 FM", genre: "Indie / Synthwave / Electro", accentHex: "#00F5D4", secondaryHex: "#8B3DFF", synthGenre: .synthPop),
        "v-rock": StationStyling(frequency: "106.1 FM", genre: "Hard Rock & Classic Metal", accentHex: "#FF2A54", secondaryHex: "#FF8800", synthGenre: .rockMetal),
        "emotion-98-3": StationStyling(frequency: "98.3 FM", genre: "'80s Power Ballads & Synth", accentHex: "#C77DFF", secondaryHex: "#FF4F7A", synthGenre: .synthPop),
        "vcrr": StationStyling(frequency: "100.7 FM", genre: "Vice City Rap Radio", accentHex: "#8B3DFF", secondaryHex: "#00BBF9", synthGenre: .hipHop),
        "honey-fm": StationStyling(frequency: "104.3 FM", genre: "Contemporary R&B & Pop", accentHex: "#FFB703", secondaryHex: "#FB8500", synthGenre: .synthPop),
        "stockyard-fm": StationStyling(frequency: "99.1 FM", genre: "Alt Country & Crossover", accentHex: "#F4A261", secondaryHex: "#2A9D8F", synthGenre: .country),
        "worldwide-fm": StationStyling(frequency: "92.3 FM", genre: "Global Grooves & Jazz-Funk", accentHex: "#00B4D8", secondaryHex: "#90E0EF", synthGenre: .houseTechno),
        "circoloco-records-radio": StationStyling(frequency: "101.9 FM", genre: "Underground House & Techno", accentHex: "#F72585", secondaryHex: "#7209B7", synthGenre: .houseTechno),
        "kaleidoscope-fm": StationStyling(frequency: "93.5 FM", genre: "Psychedelic & Alt Rock", accentHex: "#9B5DE5", secondaryHex: "#00F5D4", synthGenre: .rockMetal),
        "radio-la-ola": StationStyling(frequency: "96.9 FM", genre: "Tropical & Latin Alt", accentHex: "#06D6A0", secondaryHex: "#118AB2", synthGenre: .latin),
        "radio-on-u": StationStyling(frequency: "90.5 FM", genre: "Reggae, Dub & Roots", accentHex: "#52B788", secondaryHex: "#FFCA3A", synthGenre: .latin),
        "gloriana-blues-radio": StationStyling(frequency: "89.9 FM", genre: "Delta & Classic Blues", accentHex: "#4EA8DE", secondaryHex: "#5E60CE", synthGenre: .jazzBlues),
        "leonida-jazz-radio": StationStyling(frequency: "88.7 FM", genre: "Smooth & Classic Jazz", accentHex: "#48CAE4", secondaryHex: "#0F6B8A", synthGenre: .jazzBlues),
        "symphony-fm": StationStyling(frequency: "88.1 FM", genre: "Classical Orchestral", accentHex: "#E5C158", secondaryHex: "#7B2CBF", synthGenre: .classical),
        "the-vault-radio": StationStyling(frequency: "107.3 FM", genre: "Club & Electronic (Unlockable)", accentHex: "#3A86FF", secondaryHex: "#FF006E", synthGenre: .houseTechno),
        "wktt": StationStyling(frequency: "AM 820", genre: "Klang Talk Radio", accentHex: "#FF595E", secondaryHex: "#FFCA3A", synthGenre: .talkAmbient),
        "the-wipe": StationStyling(frequency: "AM 740", genre: "Leonida Talk & Advice", accentHex: "#00C2CB", secondaryHex: "#FF4F7A", synthGenre: .talkAmbient)
    ]

    private init() {
        var loaded: [RadioStation] = []

        if let url = Bundle.main.url(forResource: "gtavi_data", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(BundledGTAVIData.self, from: data) {
            loaded = decoded.stations.map { item in
                let style = Self.stylingTable[item.id] ?? StationStyling(
                    frequency: "99.9 FM",
                    genre: item.isTalk ? "Talk Radio" : "Leonida Music",
                    accentHex: "#FF4F7A",
                    secondaryHex: "#8B3DFF",
                    synthGenre: item.isTalk ? .talkAmbient : .synthPop
                )
                return RadioStation(
                    id: item.id,
                    name: item.name,
                    frequency: style.frequency,
                    genre: style.genre,
                    hosts: item.hosts,
                    duration: item.duration,
                    accentHex: style.accentHex,
                    secondaryHex: style.secondaryHex,
                    isTalk: item.isTalk,
                    isUnlockable: item.isUnlockable,
                    isRadioOff: false,
                    logoFilename: item.logoFilename,
                    timedTracks: item.tracks,
                    songList: item.songs,
                    synthGenre: style.synthGenre,
                    defaultStreamURL: item.streamURL.flatMap(URL.init(string:)),
                    fallbackStreamURL: item.fallbackStreamURL.flatMap(URL.init(string:))
                )
            }
        }

        if loaded.isEmpty {
            loaded = Self.fallbackStations()
        }

        self.playableStations = loaded
        self.allStationsWithOff = [.radioOff] + loaded

        self.builtInEpisodes = [
            OnDemandEpisode(
                id: "ep-wipe-dr-nita",
                showName: "The Wipe On Demand",
                title: "Ask Dr. Nita: Leonida Relationships After Dark",
                host: "Dr. Nita (Anitta)",
                duration: 1480,
                description: "Late-night call-in advice from Vice City's sharpest relationship therapist.",
                accentHex: "#00C2CB",
                artworkName: "the-wipe",
                synthGenre: .talkAmbient
            ),
            OnDemandEpisode(
                id: "ep-wktt-bastion",
                showName: "WKTT Podcast Archive",
                title: "The Richard Bastion Show: Gator Watch Special",
                host: "Richard Bastion (Jason Sudeikis)",
                duration: 1845,
                description: "Unfiltered Leonida talk radio covering Grassrivers mysteries and HOA wars.",
                accentHex: "#FF595E",
                artworkName: "wktt",
                synthGenre: .talkAmbient
            ),
            OnDemandEpisode(
                id: "ep-vault-mix",
                showName: "The Vault Sessions",
                title: "Midnight Under The Vault (Continuous Mix)",
                host: "DJ Pretzel",
                duration: 2420,
                description: "High-energy underground club set recorded live inside The Vault.",
                accentHex: "#3A86FF",
                artworkName: "the-vault-radio",
                synthGenre: .houseTechno
            ),
            OnDemandEpisode(
                id: "ep-vice-city-synth",
                showName: "Vice City FM Specials",
                title: "Neon Dusk Synthwave Anthology",
                host: "DJ Al & Madame Brigitte",
                duration: 2110,
                description: "Cruising down Ocean Drive at sunset with classic and modern synth cuts.",
                accentHex: "#00F5D4",
                artworkName: "vice-city-fm",
                synthGenre: .synthPop
            )
        ]
    }

    func station(id: String) -> RadioStation? {
        allStationsWithOff.first { $0.id == id }
    }

    func musicStations() -> [RadioStation] {
        playableStations.filter { !$0.isTalk }
    }

    func talkStations() -> [RadioStation] {
        playableStations.filter { $0.isTalk }
    }

    private static func fallbackStations() -> [RadioStation] {
        [
            RadioStation(id: "flash-fm", name: "Flash FM", frequency: "102.5 FM", genre: "Pop & Dance Hits", hosts: "Robyn and Alex Consani", duration: 19645, accentHex: "#FF4F7A", secondaryHex: "#FF9F43", isTalk: false, isUnlockable: false, isRadioOff: false, logoFilename: "flash-fm.png", timedTracks: [TimedTrack(t: 0, title: "Chappell Roan — HOT TO GO!")], songList: [], synthGenre: .synthPop, defaultStreamURL: URL(string: "https://radio.mingg.qzz.io/stations/flash-fm.m4a"), fallbackStreamURL: URL(string: "https://audio.gtamusic.fun/stations/p331__yVXW0.m4a")),
            RadioStation(id: "vice-city-fm", name: "Vice City FM", frequency: "103.1 FM", genre: "Indie / Synthwave", hosts: "\"Weird Al\" Yankovic & Brigitte Nielsen", duration: 22136, accentHex: "#00F5D4", secondaryHex: "#8B3DFF", isTalk: false, isUnlockable: false, isRadioOff: false, logoFilename: "vice-city-fm.png", timedTracks: [], songList: [], synthGenre: .synthPop, defaultStreamURL: URL(string: "https://radio.mingg.qzz.io/stations/vice-city-fm.m4a"), fallbackStreamURL: URL(string: "https://audio.gtamusic.fun/stations/ZF_ae0Nyb5A.m4a"))
        ]
    }
}
