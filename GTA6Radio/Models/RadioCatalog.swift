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

private struct BundledMultiGameCatalog: Decodable {
    let defaultGameId: String?
    let games: [BundledGame]

    struct BundledGame: Decodable {
        let id: String
        let title: String
        let shortTitle: String
        let chineseTitle: String?
        let year: Int
        let accentHex: String?
        let secondaryHex: String?
        let logoAsset: String?
        let backdropAssets: [String]?
        let hasOnDemand: Bool?
        let stations: [BundledGameStation]
    }

    struct BundledGameStation: Decodable {
        let id: String
        let slug: String?
        let name: String
        let frequency: String?
        let genre: String?
        let accentHex: String?
        let secondaryHex: String?
        let synthGenre: String?
        let duration: Double
        let hosts: String?
        let isTalk: Bool?
        let isUnlockable: Bool?
        let logoFilename: String?
        let logoAsset: String?
        let streamURL: String?
        let fallbackStreamURL: String?
        let tracks: [TimedTrack]?
        let songs: [String]?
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

    private let baseGames: [GTAGame]
    private let baseVIStations: [RadioStation]
    private(set) var games: [GTAGame]
    var defaultGame: GTAGame {
        games.first(where: { $0.id == "vi" }) ?? games.last!
    }
    private(set) var playableStations: [RadioStation]
    private(set) var allPlayableStations: [RadioStation]
    private(set) var allStationsWithOff: [RadioStation]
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

        var loadedGames: [GTAGame] = []
        if let multiURL = Bundle.main.url(forResource: "gta_games_catalog", withExtension: "json"),
           let multiData = try? Data(contentsOf: multiURL),
           let multiDecoded = try? JSONDecoder().decode(BundledMultiGameCatalog.self, from: multiData) {
            for bg in multiDecoded.games {
                let gameStations: [RadioStation]
                if bg.id == "vi" {
                    gameStations = loaded
                } else {
                    gameStations = bg.stations.map { item in
                        let isTalk = item.isTalk ?? false
                        let synth = item.synthGenre.flatMap(SynthGenre.init(rawValue:)) ?? (isTalk ? .talkAmbient : .synthPop)
                        return RadioStation(
                            id: item.id,
                            gameID: bg.id,
                            name: item.name,
                            frequency: item.frequency ?? "99.9 FM",
                            genre: item.genre ?? (isTalk ? "Talk Radio" : "GTA Radio"),
                            hosts: item.hosts ?? "",
                            duration: item.duration,
                            accentHex: item.accentHex ?? bg.accentHex ?? "#FF4F7A",
                            secondaryHex: item.secondaryHex ?? bg.secondaryHex ?? "#8B3DFF",
                            isTalk: isTalk,
                            isUnlockable: item.isUnlockable ?? false,
                            isRadioOff: false,
                            logoFilename: item.logoFilename,
                            logoAssetPath: item.logoAsset,
                            timedTracks: item.tracks ?? [],
                            songList: item.songs ?? [],
                            synthGenre: synth,
                            defaultStreamURL: item.streamURL.flatMap(URL.init(string:)),
                            fallbackStreamURL: item.fallbackStreamURL.flatMap(URL.init(string:))
                        )
                    }
                }
                loadedGames.append(
                    GTAGame(
                        id: bg.id,
                        title: bg.title,
                        shortTitle: bg.shortTitle,
                        chineseTitle: bg.chineseTitle ?? bg.shortTitle,
                        year: bg.year,
                        accentHex: bg.accentHex ?? "#FF4F7A",
                        secondaryHex: bg.secondaryHex ?? "#8B3DFF",
                        logoAsset: bg.logoAsset ?? "GameAssets/GameLogos/\(bg.id).webp",
                        backdropAssets: bg.backdropAssets ?? [],
                        hasOnDemand: bg.hasOnDemand ?? (bg.id == "vi"),
                        stations: gameStations
                    )
                )
            }
        }

        if loadedGames.isEmpty {
            loadedGames = [
                GTAGame(
                    id: "vi",
                    title: "Grand Theft Auto VI",
                    shortTitle: "GTA VI",
                    chineseTitle: "侠盗猎车手 VI",
                    year: 2026,
                    accentHex: "#FF4F7A",
                    secondaryHex: "#8B3DFF",
                    logoAsset: "GameAssets/GameLogos/vi.webp",
                    backdropAssets: [],
                    hasOnDemand: true,
                    stations: loaded
                )
            ]
        }

        self.baseGames = loadedGames
        self.baseVIStations = loaded
        self.games = loadedGames
        self.playableStations = loaded
        self.allPlayableStations = loadedGames.flatMap(\.stations)
        self.allStationsWithOff = [.radioOff] + self.allPlayableStations

        self.builtInEpisodes = [
            OnDemandEpisode(
                id: "drunk-kings",
                showName: "Drunk Kings",
                title: "Drunk Kings: Full GTA VI Roundtable",
                host: "DJ EFN, DJ Stevie J, Wax & N.O.R.E.",
                duration: 2414,
                description: "Hip-hop and culture roundtable podcast featuring Denzel Curry, HoodBrat and Krissy.",
                accentHex: "#FF9F1C",
                artworkName: "drunk-kings",
                remoteURL: URL(string: "https://audio.gtamusic.fun/stations/7sqUadYuiyM.m4a"),
                fallbackRemoteURL: URL(string: "https://audio.gtamusic.fun/stations/7sqUadYuiyM.m4a"),
                synthGenre: .talkAmbient
            ),
            OnDemandEpisode(
                id: "final-act",
                showName: "Final Act",
                title: "Final Act: Floyd Hebert & Debra McRae",
                host: "Reagan Carter (Renée Felice Smith)",
                duration: 3063,
                description: "Investigative true-crime podcast revisiting the murders of Floyd Hebert and Debra McRae, featuring Wade Hebert, J.B. Bradshaw and Dave Norton.",
                accentHex: "#C77DFF",
                artworkName: "final-act",
                remoteURL: URL(string: "https://audio.gtamusic.fun/stations/gzDouepDNR4.m4a"),
                fallbackRemoteURL: URL(string: "https://audio.gtamusic.fun/stations/gzDouepDNR4.m4a"),
                synthGenre: .talkAmbient
            ),
            OnDemandEpisode(
                id: "fuck-marry-murder",
                showName: "Fuck, Marry, Murder",
                title: "Fuck, Marry, Murder: Complete Episodes",
                host: "Chloe Fineman & Sarah Sherman",
                duration: 3947,
                description: "Comedy and true-crime podcast starring Chloe Fineman as Amber and Sarah Sherman as Sienna with Allegra Henderson, Andy Lucien, Armando Riesco and Bill English.",
                accentHex: "#EF233C",
                artworkName: "fuck-marry-murder",
                remoteURL: URL(string: "https://audio.gtamusic.fun/stations/yGq7Edtl-ps.m4a"),
                fallbackRemoteURL: URL(string: "https://audio.gtamusic.fun/stations/yGq7Edtl-ps.m4a"),
                synthGenre: .talkAmbient
            ),
            OnDemandEpisode(
                id: "the-safe-trap",
                showName: "The Safe Trap",
                title: "The Safe Trap: Full Broadcast Archive",
                host: "Freddie Gibbs, The Alchemist, Reena & Donny DuLo",
                duration: 2116,
                description: "Leonida On Demand podcast starring Freddie Gibbs as Freddie and The Alchemist, with Shaundrea Tijera DeWitt and Poondaga.",
                accentHex: "#00F5D4",
                artworkName: "the-safe-trap",
                remoteURL: URL(string: "https://audio.gtamusic.fun/stations/r49m8lWlv2U.m4a"),
                fallbackRemoteURL: URL(string: "https://audio.gtamusic.fun/stations/r49m8lWlv2U.m4a"),
                synthGenre: .talkAmbient
            ),
            OnDemandEpisode(
                id: "vice-city-true-stories",
                showName: "Vice City True Stories",
                title: "Vice City True Stories: Documentary Series",
                host: "Billy Corben & Bradley Walker",
                duration: 1465,
                description: "Documentary-style Vice City podcast narrated by Billy Corben and hosted by Bradley Walker with Yul Vazquez, Lucy Lopez and Yancey Arias.",
                accentHex: "#FF4F7A",
                artworkName: "vice-city-true-stories",
                remoteURL: URL(string: "https://audio.gtamusic.fun/stations/B1pkLW8on_o.m4a"),
                fallbackRemoteURL: URL(string: "https://audio.gtamusic.fun/stations/B1pkLW8on_o.m4a"),
                synthGenre: .talkAmbient
            ),
            OnDemandEpisode(
                id: "the-sniper-of-la-perle",
                showName: "The Sniper of La Perle",
                title: "The Sniper of La Perle (Unlockable Mixtape)",
                host: "Kodak Black • Presented by Michaël Brun",
                duration: 2387,
                description: "Unlockable Haitian and Caribbean mixtape station hosted by Kodak Black and presented by Michaël Brun featuring 22 tracks.",
                accentHex: "#FFD166",
                artworkName: "the-sniper-of-la-perle",
                remoteURL: URL(string: "https://audio.gtamusic.fun/stations/zYTQuZuzSqY.m4a"),
                fallbackRemoteURL: URL(string: "https://audio.gtamusic.fun/stations/zYTQuZuzSqY.m4a"),
                synthGenre: .latin
            ),
            OnDemandEpisode(
                id: "thrillbilly-mud-club-radio",
                showName: "Thrillbilly Mud Club Radio",
                title: "Thrillbilly Mud Club Radio (Pirate Broadcast)",
                host: "Kelly County Pirate Feed",
                duration: 5021,
                description: "Localized pirate radio station around Kelly County blending thrash metal, nu-metal and southern hip-hop (20 songs).",
                accentHex: "#F77F00",
                artworkName: "thrillbilly-mud-club-radio",
                remoteURL: URL(string: "https://audio.gtamusic.fun/stations/3aHdUYVFH9g.m4a"),
                fallbackRemoteURL: URL(string: "https://audio.gtamusic.fun/stations/3aHdUYVFH9g.m4a"),
                synthGenre: .rockMetal
            )
        ]
    }

    func applyCustomStations(_ configs: [CustomStationConfig]) {
        let customStations: [RadioStation] = configs.compactMap { cfg in
            let trimmedName = cfg.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedName.isEmpty else { return nil }
            let trimmedFreq = cfg.frequency.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedLogo = cfg.logoPath?.trimmingCharacters(in: .whitespacesAndNewlines)
            return RadioStation(
                id: cfg.id,
                gameID: "custom",
                name: trimmedName,
                frequency: trimmedFreq.isEmpty ? "108.0 FM" : trimmedFreq,
                genre: "Self Radio",
                hosts: "",
                duration: 3600,
                accentHex: "#00F5D4",
                secondaryHex: "#FF4F7A",
                isTalk: false,
                isUnlockable: false,
                isRadioOff: false,
                logoFilename: nil,
                logoAssetPath: "StationLogos/app-brand-mark.png",
                timedTracks: [],
                songList: [],
                synthGenre: .synthPop,
                defaultStreamURL: nil,
                fallbackStreamURL: nil,
                isCustomStation: true,
                shuffle: cfg.shuffle,
                customLogoPath: (trimmedLogo?.isEmpty == false) ? trimmedLogo : nil
            )
        }

        var updatedGames: [GTAGame] = baseGames.map { g in
            guard g.id == "vi" else { return g }
            return GTAGame(
                id: g.id,
                title: g.title,
                shortTitle: g.shortTitle,
                chineseTitle: g.chineseTitle,
                year: g.year,
                accentHex: g.accentHex,
                secondaryHex: g.secondaryHex,
                logoAsset: g.logoAsset,
                backdropAssets: g.backdropAssets,
                hasOnDemand: g.hasOnDemand,
                stations: baseVIStations + customStations
            )
        }

        if !customStations.isEmpty {
            let viBackdrops = baseGames.first(where: { $0.id == "vi" })?.backdropAssets ?? []
            updatedGames.append(
                GTAGame(
                    id: "custom",
                    title: "Self Radio",
                    shortTitle: "Self FM",
                    chineseTitle: "自建本地电台",
                    year: 2026,
                    accentHex: "#00F5D4",
                    secondaryHex: "#FF4F7A",
                    logoAsset: "StationLogos/app-brand-mark.png",
                    backdropAssets: viBackdrops,
                    hasOnDemand: false,
                    stations: customStations
                )
            )
        }

        self.games = updatedGames
        self.playableStations = baseVIStations + customStations
        var seen = Set<String>()
        var dedupedAll: [RadioStation] = []
        for st in updatedGames.flatMap(\.stations) where seen.insert(st.id).inserted {
            dedupedAll.append(st)
        }
        self.allPlayableStations = dedupedAll
        self.allStationsWithOff = [.radioOff] + dedupedAll
    }

    func game(id: String) -> GTAGame? {
        games.first { $0.id == id }
    }

    func stations(forGameID gameID: String) -> [RadioStation] {
        game(id: gameID)?.stations ?? playableStations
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
            RadioStation(id: "flash-fm", name: "Flash FM", frequency: "102.5 FM", genre: "Pop & Dance Hits", hosts: "Robyn and Alex Consani", duration: 19645, accentHex: "#FF4F7A", secondaryHex: "#FF9F43", isTalk: false, isUnlockable: false, isRadioOff: false, logoFilename: "flash-fm.png", timedTracks: [TimedTrack(t: 0, title: "Chappell Roan — HOT TO GO!")], songList: [], synthGenre: .synthPop, defaultStreamURL: URL(string: "https://audio.gtamusic.fun/stations/p331__yVXW0.m4a"), fallbackStreamURL: URL(string: "https://audio.gtamusic.fun/stations/p331__yVXW0.m4a")),
            RadioStation(id: "vice-city-fm", name: "Vice City FM", frequency: "103.1 FM", genre: "Indie / Synthwave", hosts: "\"Weird Al\" Yankovic & Brigitte Nielsen", duration: 22136, accentHex: "#00F5D4", secondaryHex: "#8B3DFF", isTalk: false, isUnlockable: false, isRadioOff: false, logoFilename: "vice-city-fm.png", timedTracks: [], songList: [], synthGenre: .synthPop, defaultStreamURL: URL(string: "https://audio.gtamusic.fun/stations/ZF_ae0Nyb5A.m4a"), fallbackStreamURL: URL(string: "https://audio.gtamusic.fun/stations/ZF_ae0Nyb5A.m4a"))
        ]
    }
}
