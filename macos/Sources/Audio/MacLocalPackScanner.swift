import AVFoundation
import CryptoKit
import Foundation

struct MacFolderSummary: Identifiable, Hashable {
    let id: String
    let path: String
    let exists: Bool
    let stationCount: Int
    let fileCount: Int
}

struct MacPackScanResult {
    var libraries: [String: StationAudioLibrary] = [:]
    var podcasts: [OnDemandEpisode] = []
    var folderSummaries: [MacFolderSummary] = []
    var cachedStations: Set<String> = []
    var totalLocalFiles: Int = 0
    var totalCacheBytes: Int64 = 0
}

enum MacLocalPackScanner {
    static let supportedExtensions: Set<String> = ["m4a", "mp3", "flac", "wav", "aac", "aiff", "caf", "ogg"]

    private static let podcastIDs: Set<String> = [
        "drunk-kings",
        "final-act",
        "fuck-marry-murder",
        "the-safe-trap",
        "vice-city-true-stories",
        "the-sniper-of-la-perle",
        "thrillbilly-mud-club-radio"
    ]

    static func scanAll(config: MacAppConfig) -> MacPackScanResult {
        MacConfigStore.ensureDirectories()
        var result = MacPackScanResult()
        var folderURLs: [URL] = [MacConfigStore.defaultPacksDir]
        for path in config.packFolders {
            let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                let u = URL(fileURLWithPath: trimmed, isDirectory: true)
                if !folderURLs.contains(where: { $0.standardizedFileURL == u.standardizedFileURL }) {
                    folderURLs.append(u)
                }
            }
        }

        let fm = FileManager.default
        var episodeMap: [String: OnDemandEpisode] = [:]

        for root in folderURLs {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: root.path, isDirectory: &isDir), isDir.boolValue else {
                result.folderSummaries.append(MacFolderSummary(id: root.path, path: root.path, exists: false, stationCount: 0, fileCount: 0))
                continue
            }

            var folderStations: Set<String> = []
            var folderFiles = 0

            guard let enumerator = fm.enumerator(
                at: root,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            ) else {
                result.folderSummaries.append(MacFolderSummary(id: root.path, path: root.path, exists: true, stationCount: 0, fileCount: 0))
                continue
            }

            for case let fileURL as URL in enumerator {
                let ext = fileURL.pathExtension.lowercased()
                guard supportedExtensions.contains(ext) else { continue }
                let vals = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                guard vals?.isRegularFile == true else { continue }

                let rel = relativeComponents(of: fileURL, base: root)
                guard !rel.isEmpty else { continue }
                let topFolder = rel.first ?? ""

                if let matchedPodcastID = resolvePodcastID(for: topFolder) {
                    let baseEp = RadioCatalog.shared.builtInEpisodes.first(where: { $0.id == matchedPodcastID })
                    let ep = OnDemandEpisode(
                        id: matchedPodcastID,
                        showName: baseEp?.showName ?? prettifyTitle(topFolder),
                        title: cleanTitle(fileURL.deletingPathExtension().lastPathComponent),
                        host: baseEp?.host ?? "Leonida Local Pack",
                        duration: probeDurationSync(url: fileURL, fallback: baseEp?.duration ?? 1800),
                        description: baseEp?.description ?? "",
                        accentHex: baseEp?.accentHex ?? "#FF4F7A",
                        artworkName: baseEp?.artworkName ?? matchedPodcastID,
                        localFileURL: fileURL,
                        remoteURL: baseEp?.remoteURL,
                        fallbackRemoteURL: baseEp?.fallbackRemoteURL,
                        synthGenre: baseEp?.synthGenre ?? .talkAmbient
                    )
                    episodeMap[matchedPodcastID] = ep
                    folderFiles += 1
                    continue
                }

                guard let stationID = resolveStationSlug(for: rel) else { continue }
                let subPath = rel.dropLast().joined(separator: "/").lowercased()
                let fileNameLower = fileURL.deletingPathExtension().lastPathComponent.lowercased()
                let kind = classifyClipKind(subPath: subPath, fileNameLower: fileNameLower)
                let sizeBytes = Int64(vals?.fileSize ?? 0)
                let duration = probeDurationSync(url: fileURL, fallback: ext == "ogg" ? 190 : 180)
                let parsed = parseArtistTrack(fileURL.deletingPathExtension().lastPathComponent, fallbackArtist: stationID)
                let clip = AudioClip(
                    id: "\(stationID)-\(fileURL.lastPathComponent)",
                    title: parsed.title,
                    artist: parsed.artist,
                    kind: kind,
                    duration: duration,
                    localURL: fileURL,
                    remoteURL: nil,
                    relativePath: rel.joined(separator: "/"),
                    byteSize: sizeBytes
                )

                var lib = result.libraries[stationID] ?? StationAudioLibrary(stationId: stationID, sourceStatus: .localFiles)
                lib.sourceStatus = .localFiles
                if duration > 1100 && lib.tracks.isEmpty && kind == .music {
                    lib.continuous = clip
                } else {
                    append(clip, to: &lib)
                }
                result.libraries[stationID] = lib
                folderStations.insert(stationID)
                folderFiles += 1
                result.totalLocalFiles += 1
            }

            result.folderSummaries.append(
                MacFolderSummary(
                    id: root.path,
                    path: root.path,
                    exists: true,
                    stationCount: folderStations.count,
                    fileCount: folderFiles
                )
            )
        }

        // Imported loose files
        for path in config.importedFiles {
            let fileURL = URL(fileURLWithPath: path)
            guard fm.fileExists(atPath: fileURL.path) else { continue }
            let comps = fileURL.pathComponents.map { $0.lowercased() }
            if let stationID = resolveStationSlug(for: Array(comps.suffix(3))) {
                let dur = probeDurationSync(url: fileURL, fallback: 180)
                let parsed = parseArtistTrack(fileURL.deletingPathExtension().lastPathComponent, fallbackArtist: stationID)
                let clip = AudioClip(
                    id: "import-\(fileURL.lastPathComponent)",
                    title: parsed.title,
                    artist: parsed.artist,
                    kind: .music,
                    duration: dur,
                    localURL: fileURL,
                    remoteURL: nil,
                    relativePath: fileURL.lastPathComponent,
                    byteSize: 0
                )
                var lib = result.libraries[stationID] ?? StationAudioLibrary(stationId: stationID, sourceStatus: .localFiles)
                lib.sourceStatus = .localFiles
                lib.tracks.append(clip)
                result.libraries[stationID] = lib
                result.totalLocalFiles += 1
            }
        }

        // Scan Self Radio custom stations directly from user-selected folders (zero-copy)
        for cs in config.customStations {
            let trimmedFolder = cs.folderPath.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedFolder.isEmpty else { continue }
            let folderURL = URL(fileURLWithPath: trimmedFolder, isDirectory: true)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: folderURL.path, isDirectory: &isDir), isDir.boolValue else { continue }
            guard let enumerator = fm.enumerator(
                at: folderURL,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            var folderCoverURL: URL?
            var audioFiles: [URL] = []
            for case let fileURL as URL in enumerator {
                let fname = fileURL.lastPathComponent.lowercased()
                if folderCoverURL == nil && ["cover.jpg", "cover.jpeg", "cover.png", "folder.jpg", "folder.png", "front.jpg", "front.png", "artwork.jpg", "artwork.png"].contains(fname) {
                    folderCoverURL = fileURL
                    continue
                }
                if supportedExtensions.contains(fileURL.pathExtension.lowercased()) {
                    audioFiles.append(fileURL)
                }
            }
            audioFiles.sort { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            var lib = StationAudioLibrary(stationId: cs.id, sourceStatus: .localFiles)
            for fileURL in audioFiles {
                let rel = relativeComponents(of: fileURL, base: folderURL).joined(separator: "/")
                let meta = extractAudioMetadata(from: fileURL, fallbackArtist: cs.name)
                let vals = try? fileURL.resourceValues(forKeys: [.fileSizeKey])
                let clip = AudioClip(
                    id: "\(cs.id)-\(rel.isEmpty ? fileURL.lastPathComponent : rel)",
                    title: meta.title,
                    artist: meta.artist,
                    album: meta.album,
                    year: meta.year,
                    kind: .music,
                    duration: meta.duration,
                    localURL: fileURL,
                    remoteURL: nil,
                    relativePath: rel.isEmpty ? fileURL.lastPathComponent : rel,
                    byteSize: Int64(vals?.fileSize ?? 0),
                    artworkURL: folderCoverURL,
                    embeddedArtworkData: meta.embeddedArtwork
                )
                lib.tracks.append(clip)
                result.totalLocalFiles += 1
            }
            if !lib.isEmpty {
                result.libraries[cs.id] = lib
            }
        }

        // Offline Cache directory scan
        let cacheRoot = MacConfigStore.cacheDir
        if let cacheFiles = try? fm.contentsOfDirectory(at: cacheRoot, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) {
            let validIDs = Set(RadioCatalog.shared.allPlayableStations.map { $0.id })
            for f in cacheFiles {
                let sz = Int64((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                result.totalCacheBytes += sz
                let stem = f.deletingPathExtension().lastPathComponent
                let restoredID = stem.replacingOccurrences(of: "__", with: ":")
                if validIDs.contains(restoredID) {
                    result.cachedStations.insert(restoredID)
                } else if validIDs.contains(stem) {
                    result.cachedStations.insert(stem)
                }
            }
        }

        result.podcasts = Array(episodeMap.values)
        return result
    }

    private static func safeCacheFileStem(for stationID: String) -> String {
        stationID
            .replacingOccurrences(of: ":", with: "__")
            .replacingOccurrences(of: "/", with: "_")
    }

    static func cachedAudioURL(forStationID stationID: String) -> URL? {
        let safe = safeCacheFileStem(for: stationID)
        let candidate = MacConfigStore.cacheDir.appendingPathComponent("\(safe).m4a")
        if let size = (try? candidate.resourceValues(forKeys: [.fileSizeKey]).fileSize), size > 16_384 {
            return candidate
        }
        if safe != stationID {
            let legacy = MacConfigStore.cacheDir.appendingPathComponent("\(stationID).m4a")
            if let size = (try? legacy.resourceValues(forKeys: [.fileSizeKey]).fileSize), size > 16_384 {
                return legacy
            }
        }
        return nil
    }

    /// Resolves any audio URL; if it's a local `.ogg` file and ffmpeg is installed, transcodes to `.m4a` cleanly once so AVPlayer plays it natively.
    static func resolvePlayableURL(for url: URL) async -> URL? {
        guard url.isFileURL, url.pathExtension.lowercased() == "ogg" else {
            return url
        }
        guard let ffmpeg = findFFmpegPath() else {
            return nil
        }
        let fm = FileManager.default
        try? fm.createDirectory(at: MacConfigStore.oggTranscodeCacheDir, withIntermediateDirectories: true)
        let hash = SHA256.hash(data: Data(url.path.utf8)).map { String(format: "%02x", $0) }.joined()
        let outURL = MacConfigStore.oggTranscodeCacheDir.appendingPathComponent("\(hash.prefix(24)).m4a")
        if fm.fileExists(atPath: outURL.path) {
            return outURL
        }
        return await Task.detached(priority: .userInitiated) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: ffmpeg)
            proc.arguments = ["-y", "-v", "error", "-i", url.path, "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", outURL.path]
            proc.standardOutput = Pipe()
            proc.standardError = Pipe()
            do {
                try proc.run()
                proc.waitUntilExit()
                return (proc.terminationStatus == 0 && fm.fileExists(atPath: outURL.path)) ? outURL : nil
            } catch {
                return nil
            }
        }.value
    }

    static func findFFmpegPath() -> String? {
        let candidates = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg", "/usr/bin/ffmpeg"]
        for c in candidates where FileManager.default.isExecutableFile(atPath: c) {
            return c
        }
        return nil
    }

    static func clearCache(stationID: String?) {
        let fm = FileManager.default
        let root = MacConfigStore.cacheDir
        if let stationID, !stationID.isEmpty {
            let target = root.appendingPathComponent("\(safeCacheFileStem(for: stationID)).m4a")
            try? fm.removeItem(at: target)
        } else if let items = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
            for item in items { try? fm.removeItem(at: item) }
        }
    }

    static func downloadStationOffline(station: RadioStation, preferredURL: URL? = nil) async -> Bool {
        guard let remote = preferredURL ?? station.defaultStreamURL ?? station.fallbackStreamURL else { return false }
        let dest = MacConfigStore.cacheDir.appendingPathComponent("\(safeCacheFileStem(for: station.id)).m4a")
        let fm = FileManager.default
        let candidates = [preferredURL, station.defaultStreamURL, station.fallbackStreamURL].compactMap { $0 }
        for url in candidates {
            let staging = MacConfigStore.cacheDir.appendingPathComponent(".staging-\(UUID().uuidString.prefix(8)).m4a")
            do {
                try fm.createDirectory(at: MacConfigStore.cacheDir, withIntermediateDirectories: true)
                let (tmp, resp) = try await URLSession.shared.download(from: url)
                if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    try? fm.removeItem(at: tmp)
                    continue
                }
                let size = (try? tmp.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                let expected = resp.expectedContentLength
                if size <= 16_384 || (expected > 0 && Int64(size) < expected) {
                    try? fm.removeItem(at: tmp)
                    continue
                }
                if fm.fileExists(atPath: staging.path) { try? fm.removeItem(at: staging) }
                try fm.moveItem(at: tmp, to: staging)
                let playable = (try? await AVURLAsset(url: staging).load(.isPlayable)) ?? false
                guard playable else {
                    try? fm.removeItem(at: staging)
                    continue
                }
                if fm.fileExists(atPath: dest.path) {
                    try? fm.removeItem(at: dest)
                }
                try fm.moveItem(at: staging, to: dest)
                return true
            } catch {
                try? fm.removeItem(at: staging)
            }
        }
        _ = remote
        return false
    }

    static func resolveStationSlug(for components: [String]) -> String? {
        let gameMatchedStations: [RadioStation] = {
            let folderNorms = Set(components.dropLast().map { normalizeSlug($0) })
            if let matchedGame = RadioCatalog.shared.games.first(where: { game in
                folderNorms.contains(normalizeSlug(game.id)) || folderNorms.contains(normalizeSlug(game.shortTitle))
            }) {
                return matchedGame.stations
            }
            return []
        }()
        let searchPools: [[RadioStation]] = [
            gameMatchedStations,
            RadioCatalog.shared.playableStations,
            RadioCatalog.shared.allPlayableStations
        ]
        for pool in searchPools where !pool.isEmpty {
            for comp in components.reversed() {
                let norm = normalizeSlug(comp)
                for st in pool {
                    let slugPart = st.id.split(separator: ":", maxSplits: 1).last.map(String.init) ?? st.id
                    let idNorm = normalizeSlug(st.id)
                    let slugNorm = normalizeSlug(slugPart)
                    let nameNorm = normalizeSlug(st.name)
                    if norm == idNorm || norm == slugNorm || norm == nameNorm
                        || norm.contains(slugNorm) || slugNorm.contains(norm) {
                        return st.id
                    }
                }
            }
        }
        return nil
    }

    private static func resolvePodcastID(for component: String) -> String? {
        let norm = normalizeSlug(component)
        return podcastIDs.first { norm == $0 || norm.contains($0) }
    }

    private static func normalizeSlug(_ raw: String) -> String {
        raw.lowercased()
            .replacingOccurrences(of: "_", with: "-")
            .replacingOccurrences(of: " ", with: "-")
            .replacingOccurrences(of: "fm", with: "fm")
    }

    private static func relativeComponents(of url: URL, base: URL) -> [String] {
        let baseComps = base.standardizedFileURL.pathComponents
        let fileComps = url.standardizedFileURL.pathComponents
        guard fileComps.count > baseComps.count else { return [] }
        return Array(fileComps.dropFirst(baseComps.count))
    }

    private static func classifyClipKind(subPath: String, fileNameLower: String) -> BroadcastSegmentKind {
        if subPath.contains("ident") || fileNameLower.contains("ident") || fileNameLower.contains("bumper") {
            return .ident
        }
        if subPath.contains("ad") || subPath.contains("commercial") || fileNameLower.contains("commercial") {
            return .ad
        }
        if subPath.contains("news") || subPath.contains("weazel") {
            return .news
        }
        if subPath.contains("dj") || subPath.contains("host") || subPath.contains("banter")
            || fileNameLower.contains("dj_") || fileNameLower.contains("_dj") || fileNameLower.contains("intro") || fileNameLower.contains("outro") {
            return .dj
        }
        return .music
    }

    private static func append(_ clip: AudioClip, to lib: inout StationAudioLibrary) {
        switch clip.kind {
        case .music: lib.tracks.append(clip)
        case .dj: lib.djClips.append(clip)
        case .ad: lib.ads.append(clip)
        case .ident: lib.idents.append(clip)
        case .news: lib.news.append(clip)
        case .talk: lib.tracks.append(clip)
        case .demo, .off: break
        }
    }

    static func extractAudioMetadata(from url: URL, fallbackArtist: String) -> (title: String, artist: String, album: String, year: String, duration: TimeInterval, embeddedArtwork: Data?) {
        let ext = url.pathExtension.lowercased()
        let dur = probeDurationSync(url: url, fallback: ext == "ogg" ? 190 : 180)
        let parsed = parseArtistTrack(url.deletingPathExtension().lastPathComponent, fallbackArtist: fallbackArtist)
        var title = parsed.title
        var artist = parsed.artist
        var album = ""
        var year = ""
        var embeddedArt: Data?

        if ext != "ogg" {
            let asset = AVURLAsset(url: url)
            for item in asset.commonMetadata {
                if item.commonKey == .commonKeyTitle, let v = item.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty {
                    title = v
                } else if item.commonKey == .commonKeyArtist, let v = item.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty {
                    artist = v
                } else if item.commonKey == .commonKeyAlbumName, let v = item.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty {
                    album = v
                } else if item.commonKey == .commonKeyCreationDate, let v = item.stringValue, v.count >= 4 {
                    year = String(v.prefix(4))
                } else if item.commonKey == .commonKeyArtwork, embeddedArt == nil {
                    if let d = item.dataValue, !d.isEmpty {
                        embeddedArt = d
                    } else if let d = item.value as? Data, !d.isEmpty {
                        embeddedArt = d
                    }
                }
            }
        }
        return (title, artist, album, year, dur, embeddedArt)
    }

    private static func probeDurationSync(url: URL, fallback: TimeInterval) -> TimeInterval {
        if url.pathExtension.lowercased() == "ogg" { return fallback }
        if let file = try? AVAudioFile(forReading: url), file.processingFormat.sampleRate > 0 {
            let dur = Double(file.length) / file.processingFormat.sampleRate
            if dur.isFinite && dur > 0.5 { return dur }
        }
        return fallback
    }

    private static func parseArtistTrack(_ raw: String, fallbackArtist: String) -> (artist: String, title: String) {
        let cleaned = cleanTitle(raw)
        for sep in [" - ", " — ", " – "] {
            let parts = cleaned.components(separatedBy: sep)
            if parts.count >= 2 {
                return (parts[0].trimmingCharacters(in: .whitespaces), parts.dropFirst().joined(separator: sep).trimmingCharacters(in: .whitespaces))
            }
        }
        return (fallbackArtist, cleaned)
    }

    private static func cleanTitle(_ raw: String) -> String {
        raw.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func prettifyTitle(_ raw: String) -> String {
        raw.replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
            .capitalized
    }
}
