import Foundation

/// Supports both single-file continuous recordings (gtamusic.fun layout)
/// and multi-file split packs (tracks / dj / ads / idents / news / podcasts).
struct AudioManifest: Codable, Sendable {
    let version: Int?
    let baseURL: String?
    let stations: [ManifestStation]
    let podcasts: [ManifestEpisode]?

    struct ManifestStation: Codable, Sendable {
        let id: String
        let name: String?
        let continuous: ManifestClip?
        let tracks: [ManifestClip]?
        let dj: [ManifestClip]?
        let ads: [ManifestClip]?
        let idents: [ManifestClip]?
        let news: [ManifestClip]?

        var totalClipCount: Int {
            (continuous == nil ? 0 : 1)
                + (tracks?.count ?? 0)
                + (dj?.count ?? 0)
                + (ads?.count ?? 0)
                + (idents?.count ?? 0)
                + (news?.count ?? 0)
        }
    }

    struct ManifestClip: Codable, Hashable, Sendable {
        let id: String?
        let title: String
        let artist: String?
        let path: String
        let duration: Double
        let byteSize: Int64?
    }

    struct ManifestEpisode: Codable, Hashable, Sendable {
        let id: String
        let showName: String
        let title: String
        let host: String?
        let path: String
        let duration: Double
        let description: String?
    }
}

struct AudioClip: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let artist: String
    let album: String
    let year: String
    let kind: BroadcastSegmentKind
    let duration: TimeInterval
    let localURL: URL?
    let remoteURL: URL?
    let relativePath: String
    let byteSize: Int64
    let artworkURL: URL?
    let embeddedArtworkData: Data?

    init(
        id: String,
        title: String,
        artist: String,
        album: String = "",
        year: String = "",
        kind: BroadcastSegmentKind,
        duration: TimeInterval,
        localURL: URL?,
        remoteURL: URL?,
        relativePath: String,
        byteSize: Int64,
        artworkURL: URL? = nil,
        embeddedArtworkData: Data? = nil
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.year = year
        self.kind = kind
        self.duration = duration
        self.localURL = localURL
        self.remoteURL = remoteURL
        self.relativePath = relativePath
        self.byteSize = byteSize
        self.artworkURL = artworkURL
        self.embeddedArtworkData = embeddedArtworkData
    }

    func withLocalURL(_ newLocalURL: URL?) -> AudioClip {
        AudioClip(
            id: id,
            title: title,
            artist: artist,
            album: album,
            year: year,
            kind: kind,
            duration: duration,
            localURL: newLocalURL,
            remoteURL: remoteURL,
            relativePath: relativePath,
            byteSize: byteSize,
            artworkURL: artworkURL,
            embeddedArtworkData: embeddedArtworkData
        )
    }
}

struct StationAudioLibrary: Equatable, Sendable {
    let stationId: String
    var continuous: AudioClip?
    var tracks: [AudioClip] = []
    var djClips: [AudioClip] = []
    var ads: [AudioClip] = []
    var idents: [AudioClip] = []
    var news: [AudioClip] = []
    var sourceStatus: StationSourceStatus = .builtInDemo

    var isEmpty: Bool {
        continuous == nil && tracks.isEmpty && djClips.isEmpty && ads.isEmpty && idents.isEmpty && news.isEmpty
    }

    var allClips: [AudioClip] {
        var result: [AudioClip] = []
        if let continuous { result.append(continuous) }
        result.append(contentsOf: tracks)
        result.append(contentsOf: djClips)
        result.append(contentsOf: ads)
        result.append(contentsOf: idents)
        result.append(contentsOf: news)
        return result
    }
}
