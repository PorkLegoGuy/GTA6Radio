import Foundation

/// A timestamped track entry inside a continuous station recording.
struct TimedTrack: Codable, Hashable, Sendable {
    let t: Double
    let title: String

    var parsedArtistAndTrack: (artist: String, track: String) {
        for sep in [" — ", " - ", " – "] {
            let parts = title.components(separatedBy: sep)
            if parts.count >= 2 {
                let artist = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                let song = parts.dropFirst().joined(separator: sep).trimmingCharacters(in: .whitespacesAndNewlines)
                return (artist, song)
            }
        }
        return ("", title)
    }

    var isCommercialOrBreak: Bool {
        let lower = title.lowercased()
        return lower.contains("commercial") || lower.contains("advert") || lower.contains("break")
    }
}

enum BroadcastSegmentKind: String, Codable, Sendable {
    case music = "LIVE"
    case dj = "DJ"
    case ad = "AD"
    case ident = "IDENT"
    case news = "NEWS"
    case talk = "TALK"
    case demo = "DEMO"
    case off = "OFF"

    var localizedBadge: String {
        switch self {
        case .music: return LocalizationManager.t("直播中", "LIVE")
        case .dj: return LocalizationManager.t("DJ 主持", "DJ")
        case .ad: return LocalizationManager.t("广告", "AD")
        case .ident: return LocalizationManager.t("台呼", "IDENT")
        case .news: return LocalizationManager.t("新闻", "NEWS")
        case .talk: return LocalizationManager.t("脱口秀", "TALK")
        case .demo: return LocalizationManager.t("演示", "DEMO")
        case .off: return LocalizationManager.t("已关闭", "OFF")
        }
    }
}

enum SynthGenre: String, Codable, Sendable {
    case synthPop
    case latin
    case hipHop
    case rockMetal
    case houseTechno
    case jazzBlues
    case classical
    case talkAmbient
    case country
}

struct RadioStation: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let frequency: String
    let genre: String
    let hosts: String
    let duration: TimeInterval
    let accentHex: String
    let secondaryHex: String
    let isTalk: Bool
    let isUnlockable: Bool
    let isRadioOff: Bool
    let logoFilename: String?
    let timedTracks: [TimedTrack]
    let songList: [String]
    let synthGenre: SynthGenre
    let defaultStreamURL: URL?
    let fallbackStreamURL: URL?

    static let radioOff = RadioStation(
        id: "radio-off",
        name: "Radio Off",
        frequency: "OFF",
        genre: "Silent Cabin",
        hosts: "",
        duration: 0,
        accentHex: "#7A7485",
        secondaryHex: "#2C2636",
        isTalk: false,
        isUnlockable: false,
        isRadioOff: true,
        logoFilename: nil,
        timedTracks: [],
        songList: [],
        synthGenre: .talkAmbient,
        defaultStreamURL: nil,
        fallbackStreamURL: nil
    )
}

struct OnDemandEpisode: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let showName: String
    let title: String
    let host: String
    let duration: TimeInterval
    let description: String
    let accentHex: String
    let artworkName: String?
    let localFileURL: URL?
    let remoteURL: URL?
    let fallbackRemoteURL: URL?
    let synthGenre: SynthGenre

    init(
        id: String,
        showName: String,
        title: String,
        host: String,
        duration: TimeInterval,
        description: String,
        accentHex: String = "#FF4F7A",
        artworkName: String? = nil,
        localFileURL: URL? = nil,
        remoteURL: URL? = nil,
        fallbackRemoteURL: URL? = nil,
        synthGenre: SynthGenre = .talkAmbient
    ) {
        self.id = id
        self.showName = showName
        self.title = title
        self.host = host
        self.duration = duration
        self.description = description
        self.accentHex = accentHex
        self.artworkName = artworkName
        self.localFileURL = localFileURL
        self.remoteURL = remoteURL
        self.fallbackRemoteURL = fallbackRemoteURL
        self.synthGenre = synthGenre
    }
}
