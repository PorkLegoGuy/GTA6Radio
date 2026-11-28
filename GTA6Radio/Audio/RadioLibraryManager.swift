import AVFoundation
import Combine
import Foundation
import UIKit

@MainActor
final class RadioLibraryManager: ObservableObject {
    static let shared = RadioLibraryManager()

    @Published private(set) var librariesByStation: [String: StationAudioLibrary] = [:]
    @Published private(set) var customEpisodes: [OnDemandEpisode] = []
    @Published private(set) var isRefreshingRemote = false
    @Published private(set) var lastSyncMessage: String?
    @Published private(set) var downloadingStations: Set<String> = []
    @Published private(set) var libraryRevision: Int = 0

    @Published var useCustomRemoteSource: Bool {
        didSet {
            UserDefaults.standard.set(useCustomRemoteSource, forKey: Self.useCustomRemoteKey)
            guard !isAdjustingSourceToggles else { return }
            if useCustomRemoteSource && remoteManifestOrBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                isAdjustingSourceToggles = true
                useCustomRemoteSource = false
                isAdjustingSourceToggles = false
                UserDefaults.standard.set(false, forKey: Self.useCustomRemoteKey)
                lastSyncMessage = LocalizationManager.t("请先输入自定义源链接并点击「保存」", "Please enter and save a custom URL first")
                return
            }
            if useCustomRemoteSource && useGTAMusicFunSource {
                isAdjustingSourceToggles = true
                useGTAMusicFunSource = false
                isAdjustingSourceToggles = false
            }
            rescanLocalLibrary()
            if useCustomRemoteSource,
               remoteManifest == nil,
               remoteManifestOrBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasSuffix(".json") {
                Task { @MainActor in
                    await self.syncRemoteSource()
                }
            }
        }
    }

    @Published var remoteManifestOrBaseURL: String {
        didSet {
            UserDefaults.standard.set(remoteManifestOrBaseURL, forKey: Self.remoteURLKey)
            if oldValue.trimmingCharacters(in: .whitespacesAndNewlines) != remoteManifestOrBaseURL.trimmingCharacters(in: .whitespacesAndNewlines) {
                remoteManifest = nil
                if useCustomRemoteSource,
                   !remoteManifestOrBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasSuffix(".json") {
                    rescanLocalLibrary()
                }
            }
        }
    }

    @Published var useGTAMusicFunSource: Bool {
        didSet {
            UserDefaults.standard.set(useGTAMusicFunSource, forKey: Self.useGTAMusicFunKey)
            guard !isAdjustingSourceToggles else { return }
            if useGTAMusicFunSource && useCustomRemoteSource {
                isAdjustingSourceToggles = true
                useCustomRemoteSource = false
                isAdjustingSourceToggles = false
            }
            rescanLocalLibrary()
        }
    }

    private static let podcastOnlyStationIDs: Set<String> = [
        "the-sniper-of-la-perle",
        "drunk-kings",
        "fuck-marry-murder"
    ]
    private static let useCustomRemoteKey = "gta6.useCustomRemoteSource"
    private static let remoteURLKey = "gta6.remoteManifestOrBaseURL"
    private static let useGTAMusicFunKey = "gta6.useGTAMusicFunSource"
    private static let supportedExtensions: Set<String> = ["m4a", "mp3", "aac", "wav", "caf", "mp4"]

    private var remoteManifest: AudioManifest?
    private var isAdjustingSourceToggles = false

    var documentsStationsURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("Stations", isDirectory: true)
    }

    var cacheStationsURL: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return caches.appendingPathComponent("StationCache", isDirectory: true)
    }

    var cachedManifestURL: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return caches.appendingPathComponent("remote_manifest_cache.json")
    }

    private init() {
        let defaults = UserDefaults.standard
        let resolvedRemote = defaults.string(forKey: Self.remoteURLKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rawCustom = defaults.object(forKey: Self.useCustomRemoteKey) as? Bool ?? false
        let initialCustom = resolvedRemote.isEmpty ? false : rawCustom
        let rawBackup = defaults.object(forKey: Self.useGTAMusicFunKey) as? Bool ?? true
        let initialBackup = initialCustom ? false : rawBackup

        self.isAdjustingSourceToggles = true
        self.useCustomRemoteSource = initialCustom
        self.remoteManifestOrBaseURL = resolvedRemote
        self.useGTAMusicFunSource = initialBackup
        self.isAdjustingSourceToggles = false

        if defaults.object(forKey: Self.useCustomRemoteKey) as? Bool != initialCustom {
            defaults.set(initialCustom, forKey: Self.useCustomRemoteKey)
        }
        if defaults.object(forKey: Self.useGTAMusicFunKey) as? Bool != initialBackup {
            defaults.set(initialBackup, forKey: Self.useGTAMusicFunKey)
        }

        ensureDirectoryStructure()

        if initialCustom,
           resolvedRemote.lowercased().hasSuffix(".json"),
           let cachedData = try? Data(contentsOf: cachedManifestURL),
           let cachedManifest = try? JSONDecoder().decode(AudioManifest.self, from: cachedData) {
            self.remoteManifest = cachedManifest
        }

        rescanLocalLibrary()
        if useCustomRemoteSource && remoteManifestOrBaseURL.lowercased().hasSuffix(".json") {
            Task { @MainActor in
                await self.syncRemoteSource()
            }
        }
    }

    func ensureDirectoryStructure() {
        let fm = FileManager.default
        try? fm.createDirectory(at: documentsStationsURL, withIntermediateDirectories: true)
        try? fm.createDirectory(at: cacheStationsURL, withIntermediateDirectories: true)
    }

    func library(for stationID: String) -> StationAudioLibrary? {
        librariesByStation[stationID]
    }

    func sourceStatus(for stationID: String) -> StationSourceStatus {
        librariesByStation[stationID]?.sourceStatus ?? .builtInDemo
    }

    /// Scans Documents/Stations (supports gtamusic.fun single-file layout AND split DJ/Ads/Tracks folders)
    /// plus Caches/StationCache and merges remote manifest entries.
    func rescanLocalLibrary() {
        var result: [String: StationAudioLibrary] = [:]
        var importedEpisodes: [OnDemandEpisode] = []
        let fm = FileManager.default

        // 1. Scan Documents/Stations
        if let topItems = try? fm.contentsOfDirectory(
            at: documentsStationsURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) {
            for item in topItems {
                let isDir = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if isDir {
                    let folderName = item.lastPathComponent.lowercased()
                    if folderName == "podcasts" || folderName == "ondemand" || folderName == "on-demand" {
                        importedEpisodes.append(contentsOf: scanPodcastFolder(item))
                    } else if folderName == "gta-vi" || folderName == "gtavi" || folderName == "vi" {
                        scanFlatContinuousFolder(item, into: &result, status: .localFiles)
                    } else {
                        let stationID = resolveStationID(from: folderName)
                        var lib = result[stationID] ?? StationAudioLibrary(stationId: stationID, sourceStatus: .localFiles)
                        scanStationFolder(item, into: &lib, status: .localFiles)
                        if !lib.isEmpty {
                            result[stationID] = lib
                        }
                    }
                } else if Self.supportedExtensions.contains(item.pathExtension.lowercased()) {
                    // Flat file at Stations/<station-id>.m4a
                    let stem = item.deletingPathExtension().lastPathComponent
                    let stationID = resolveStationID(from: stem)
                    let clip = buildClip(from: item, remoteURL: nil, kind: .music, relativePath: item.lastPathComponent)
                    var lib = result[stationID] ?? StationAudioLibrary(stationId: stationID, sourceStatus: .localFiles)
                    if clip.duration >= 1200 || lib.continuous == nil {
                        lib.continuous = clip
                    } else {
                        lib.tracks.append(clip)
                    }
                    result[stationID] = lib
                }
            }
        }

        // 2. Scan offline cache (Caches/StationCache/<station-id>/...)
        if let cacheFolders = try? fm.contentsOfDirectory(
            at: cacheStationsURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) {
            for folder in cacheFolders {
                let isDir = (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                guard isDir else { continue }
                let stationID = folder.lastPathComponent
                if result[stationID] == nil {
                    var lib = StationAudioLibrary(stationId: stationID, sourceStatus: .cachedOffline)
                    scanStationFolder(folder, into: &lib, status: .cachedOffline)
                    if !lib.isEmpty {
                        result[stationID] = lib
                    }
                }
            }
        }

        // 3. Merge custom remote manifest / base URL when custom remote source is enabled
        if useCustomRemoteSource {
            if let manifest = remoteManifest {
                mergeRemoteManifest(manifest, into: &result, episodes: &importedEpisodes)
            } else if !remoteManifestOrBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      !remoteManifestOrBaseURL.lowercased().hasSuffix(".json") {
                mergeSimpleBaseURL(remoteManifestOrBaseURL, into: &result)
            }
        }

        // 4. Built-in backup trial stream from gtamusic.fun for stations without local/cached/custom audio
        if useGTAMusicFunSource {
            for station in RadioCatalog.shared.playableStations {
                guard result[station.id] == nil, let streamURL = station.defaultStreamURL else { continue }
                let clip = AudioClip(
                    id: "gtamusic-\(station.id)",
                    title: station.name,
                    artist: station.hosts,
                    kind: station.isTalk ? .talk : .music,
                    duration: station.duration,
                    localURL: nil,
                    remoteURL: streamURL,
                    relativePath: streamURL.lastPathComponent,
                    byteSize: 0
                )
                var lib = StationAudioLibrary(stationId: station.id, sourceStatus: .remoteStream)
                lib.continuous = clip
                result[station.id] = lib
            }
        }

        self.librariesByStation = result
        self.customEpisodes = importedEpisodes
        self.libraryRevision &+= 1
        NotificationCenter.default.post(name: .gta6RadioStateDidChange, object: nil)
    }

    /// Imports user-picked audio files or folders into Documents/Stations.
    func importFromDocumentPicker(urls: [URL]) async {
        let fm = FileManager.default
        var importedCount = 0

        for url in urls {
            let needsStop = url.startAccessingSecurityScopedResource()
            defer {
                if needsStop { url.stopAccessingSecurityScopedResource() }
            }

            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            let destination = documentsStationsURL.appendingPathComponent(url.lastPathComponent)

            do {
                if fm.fileExists(atPath: destination.path) {
                    try fm.removeItem(at: destination)
                }
                if isDir {
                    try fm.copyItem(at: url, to: destination)
                    importedCount += 1
                } else if Self.supportedExtensions.contains(url.pathExtension.lowercased()) {
                    try fm.copyItem(at: url, to: destination)
                    importedCount += 1
                }
            } catch {
                lastSyncMessage = "Import failed: \(error.localizedDescription)"
            }
        }

        rescanLocalLibrary()
        if importedCount > 0 {
            lastSyncMessage = "Imported \(importedCount) item(s) into Stations"
        }
    }

    /// Explicitly commits and persists a custom remote source URL entered by the user.
    func saveCustomRemoteURL(_ rawURL: String) {
        let cleaned = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        remoteManifestOrBaseURL = cleaned
        if cleaned.isEmpty {
            remoteManifest = nil
            try? FileManager.default.removeItem(at: cachedManifestURL)
            if useCustomRemoteSource {
                useCustomRemoteSource = false
            } else {
                rescanLocalLibrary()
            }
            lastSyncMessage = LocalizationManager.t("已清空并保存自定义远端源链接", "Cleared custom remote URL")
        } else {
            lastSyncMessage = LocalizationManager.t("已保存自定义远端源链接", "Saved custom remote URL")
            if useCustomRemoteSource {
                if cleaned.lowercased().hasSuffix(".json") {
                    Task { @MainActor in
                        await self.syncRemoteSource()
                    }
                } else {
                    rescanLocalLibrary()
                }
            }
        }
    }

    /// Fetches a remote manifest.json (or validates a gtamusic.fun-compatible base audio URL).
    func syncRemoteSource() async {
        let trimmed = remoteManifestOrBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed) else {
            remoteManifest = nil
            try? FileManager.default.removeItem(at: cachedManifestURL)
            lastSyncMessage = LocalizationManager.t("请先输入自定义源链接并点击「保存」", "Please enter and save a custom URL first")
            rescanLocalLibrary()
            return
        }

        if !useCustomRemoteSource {
            useCustomRemoteSource = true
        }

        isRefreshingRemote = true
        defer { isRefreshingRemote = false }

        if trimmed.lowercased().hasSuffix(".json") {
            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    lastSyncMessage = LocalizationManager.t("拉取清单失败（HTTP \(http.statusCode)）", "HTTP \(http.statusCode) fetching manifest")
                    return
                }
                let decoded = try JSONDecoder().decode(AudioManifest.self, from: data)
                try? data.write(to: cachedManifestURL, options: [.atomic])
                remoteManifest = decoded
                rescanLocalLibrary()
                let liveCount = decoded.stations.filter { !Self.podcastOnlyStationIDs.contains(resolveStationID(from: $0.id)) }.count
                let podCount = customEpisodes.count
                lastSyncMessage = LocalizationManager.t(
                    "已同步 \(liveCount) 个电台、\(podCount) 期播客并立即生效",
                    "Synced \(liveCount) station(s) & \(podCount) podcast(s)"
                )
            } catch {
                lastSyncMessage = LocalizationManager.t("同步失败：\(error.localizedDescription)", "Sync error: \(error.localizedDescription)")
            }
        } else {
            // Simple base URL mode (e.g. http://192.168.1.50:8080/gta-vi/)
            remoteManifest = nil
            rescanLocalLibrary()
            lastSyncMessage = LocalizationManager.t("已连接自定义基础音频地址并立即生效", "Connected base audio URL for streaming")
        }
    }

    func downloadStationOffline(_ stationID: String) async {
        guard let lib = librariesByStation[stationID], lib.sourceStatus == .remoteStream else { return }
        let clips = lib.allClips.filter { $0.remoteURL != nil }
        guard !clips.isEmpty else { return }

        downloadingStations.insert(stationID)
        defer { downloadingStations.remove(stationID) }

        let fm = FileManager.default
        let stationCacheDir = cacheStationsURL.appendingPathComponent(stationID, isDirectory: true)
        try? fm.createDirectory(at: stationCacheDir, withIntermediateDirectories: true)

        var saved = 0
        for clip in clips {
            guard let remoteURL = clip.remoteURL else { continue }
            let prefix = "\(stationID)/"
            let rawRel = clip.relativePath.hasPrefix(prefix)
                ? String(clip.relativePath.dropFirst(prefix.count))
                : clip.relativePath
            let relSubpath = rawRel.isEmpty ? remoteURL.lastPathComponent : rawRel
            let target = stationCacheDir.appendingPathComponent(relSubpath)
            do {
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                let (tempURL, _) = try await URLSession.shared.download(from: remoteURL)
                if fm.fileExists(atPath: target.path) {
                    try fm.removeItem(at: target)
                }
                try fm.moveItem(at: tempURL, to: target)
                saved += 1
            } catch {
                lastSyncMessage = "Cache failed for \(stationID): \(error.localizedDescription)"
            }
        }

        rescanLocalLibrary()
        lastSyncMessage = "Cached \(saved) file(s) for offline CarPlay playback"
    }

    func clearCache(for stationID: String) {
        let dir = cacheStationsURL.appendingPathComponent(stationID, isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        rescanLocalLibrary()
        lastSyncMessage = "Cleared cache for \(stationID)"
    }

    func clearAllCache() {
        try? FileManager.default.removeItem(at: cacheStationsURL)
        try? FileManager.default.createDirectory(at: cacheStationsURL, withIntermediateDirectories: true)
        rescanLocalLibrary()
        lastSyncMessage = "Cleared all offline cache"
    }

    func cachedByteCount(for stationID: String) -> Int64 {
        let dir = cacheStationsURL.appendingPathComponent(stationID, isDirectory: true)
        return directorySize(at: dir)
    }

    func totalCachedByteCount() -> Int64 {
        directorySize(at: cacheStationsURL)
    }

    // MARK: - Private Scanning Helpers

    private func scanFlatContinuousFolder(_ folder: URL, into result: inout [String: StationAudioLibrary], status: StationSourceStatus) {
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
            return
        }
        for file in files where Self.supportedExtensions.contains(file.pathExtension.lowercased()) {
            let stationID = resolveStationID(from: file.deletingPathExtension().lastPathComponent)
            let clip = buildClip(from: file, remoteURL: nil, kind: .music, relativePath: file.lastPathComponent)
            var lib = result[stationID] ?? StationAudioLibrary(stationId: stationID, sourceStatus: status)
            lib.continuous = clip
            result[stationID] = lib
        }
    }

    private func scanStationFolder(_ folder: URL, into lib: inout StationAudioLibrary, status: StationSourceStatus) {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        for case let fileURL as URL in enumerator {
            guard Self.supportedExtensions.contains(fileURL.pathExtension.lowercased()) else { continue }
            let relPath = fileURL.path.replacingOccurrences(of: folder.path + "/", with: "")
            let kind = classifyClip(relativePath: relPath)
            let clip = buildClip(from: fileURL, remoteURL: nil, kind: kind, relativePath: relPath)

            if clip.duration >= 1200 && lib.continuous == nil && kind == .music {
                lib.continuous = clip
            } else {
                switch kind {
                case .dj: lib.djClips.append(clip)
                case .ad: lib.ads.append(clip)
                case .ident: lib.idents.append(clip)
                case .news: lib.news.append(clip)
                default: lib.tracks.append(clip)
                }
            }
        }
        lib.sourceStatus = status
    }

    private func scanPodcastFolder(_ folder: URL) -> [OnDemandEpisode] {
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
            return []
        }
        return files
            .filter { Self.supportedExtensions.contains($0.pathExtension.lowercased()) }
            .map { file in
                let clip = buildClip(from: file, remoteURL: nil, kind: .talk, relativePath: file.lastPathComponent)
                return OnDemandEpisode(
                    id: "local-\(file.lastPathComponent)",
                    showName: "Imported On Demand",
                    title: clip.title,
                    host: clip.artist.isEmpty ? "Local Audio" : clip.artist,
                    duration: max(clip.duration, 60),
                    description: "Imported local episode (\(file.lastPathComponent))",
                    accentHex: "#FF4F7A",
                    localFileURL: file,
                    remoteURL: nil,
                    synthGenre: .talkAmbient
                )
            }
    }

    private func mergeRemoteManifest(_ manifest: AudioManifest, into result: inout [String: StationAudioLibrary], episodes: inout [OnDemandEpisode]) {
        let baseString = manifest.baseURL ?? remoteManifestOrBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let manifestURL = URL(string: baseString)
        let baseDirURL: URL? = {
            guard let manifestURL else { return nil }
            if manifestURL.pathExtension.lowercased() == "json" {
                return manifestURL.deletingLastPathComponent()
            }
            return manifestURL
        }()

        var seenEpisodePaths: Set<String> = Set(episodes.compactMap { $0.remoteURL?.path })

        for ep in manifest.podcasts ?? [] {
            let remote = resolveRemoteURL(path: ep.path, baseDir: baseDirURL)
            if let remotePath = remote?.path {
                seenEpisodePaths.insert(remotePath)
            }
            let meta = podcastVisualMetadata(forShow: ep.showName, path: ep.path)
            episodes.append(OnDemandEpisode(
                id: ep.id,
                showName: ep.showName,
                title: ep.title,
                host: ep.host ?? "Leonida Network",
                duration: ep.duration,
                description: ep.description ?? "",
                accentHex: meta.accentHex,
                artworkName: meta.artworkName,
                localFileURL: nil,
                remoteURL: remote,
                synthGenre: .talkAmbient
            ))
        }

        for entry in manifest.stations {
            let stationID = resolveStationID(from: entry.id)
            if Self.podcastOnlyStationIDs.contains(stationID) {
                let extraClips = (entry.tracks ?? []) + (entry.continuous.map { [$0] } ?? [])
                for clip in extraClips {
                    guard let remote = resolveRemoteURL(path: clip.path, baseDir: baseDirURL) else { continue }
                    guard !seenEpisodePaths.contains(remote.path) else { continue }
                    seenEpisodePaths.insert(remote.path)
                    let meta = podcastVisualMetadata(forShow: entry.name ?? stationID, path: clip.path, explicitID: stationID)
                    episodes.append(OnDemandEpisode(
                        id: clip.id ?? clip.path,
                        showName: entry.name ?? defaultShowTitle(for: stationID),
                        title: clip.title,
                        host: clip.artist ?? defaultShowHost(for: stationID),
                        duration: clip.duration,
                        description: LocalizationManager.t("Leonida 点播节目与特别混音", "Leonida On Demand Show & Mix"),
                        accentHex: meta.accentHex,
                        artworkName: meta.artworkName,
                        localFileURL: nil,
                        remoteURL: remote,
                        synthGenre: .talkAmbient
                    ))
                }
                continue
            }

            guard result[stationID] == nil else { continue } // Local or cached takes priority

            var lib = StationAudioLibrary(stationId: stationID, sourceStatus: .remoteStream)
            if let cont = entry.continuous {
                lib.continuous = makeRemoteClip(cont, kind: .music, baseDir: baseDirURL)
            }
            lib.tracks = (entry.tracks ?? []).compactMap { makeRemoteClip($0, kind: .music, baseDir: baseDirURL) }
            lib.djClips = (entry.dj ?? []).compactMap { makeRemoteClip($0, kind: .dj, baseDir: baseDirURL) }
            lib.ads = (entry.ads ?? []).compactMap { makeRemoteClip($0, kind: .ad, baseDir: baseDirURL) }
            lib.idents = (entry.idents ?? []).compactMap { makeRemoteClip($0, kind: .ident, baseDir: baseDirURL) }
            lib.news = (entry.news ?? []).compactMap { makeRemoteClip($0, kind: .news, baseDir: baseDirURL) }

            if !lib.isEmpty {
                result[stationID] = lib
            }
        }
    }

    private func podcastVisualMetadata(forShow showName: String, path: String, explicitID: String? = nil) -> (artworkName: String, accentHex: String) {
        let key = "\(explicitID ?? "") \(showName) \(path)".lowercased()
        if key.contains("drunk-kings") || key.contains("drunk kings") {
            return ("drunk-kings", "#FF9F1C")
        }
        if key.contains("fuck-marry-murder") || key.contains("fuck, marry") {
            return ("fuck-marry-murder", "#EF233C")
        }
        if key.contains("sniper") || key.contains("la-perle") {
            return ("the-sniper-of-la-perle", "#FFD166")
        }
        if key.contains("the-wipe") || key.contains("the wipe") {
            return ("the-wipe", "#00C2CB")
        }
        if key.contains("wktt") {
            return ("wktt", "#FF595E")
        }
        if key.contains("vault") {
            return ("the-vault-radio", "#3A86FF")
        }
        return ("gta-vi-badge", "#8B3DFF")
    }

    private func defaultShowTitle(for stationID: String) -> String {
        switch stationID {
        case "the-sniper-of-la-perle": return "The Sniper of La Perle"
        case "drunk-kings": return "Drunk Kings"
        case "fuck-marry-murder": return "Fuck, Marry, Murder"
        default: return "Leonida On Demand"
        }
    }

    private func defaultShowHost(for stationID: String) -> String {
        switch stationID {
        case "the-sniper-of-la-perle": return "Kodak Black"
        case "drunk-kings": return "Drunk Kings Crew"
        case "fuck-marry-murder": return "Leonida True Crime"
        default: return "Leonida Network"
        }
    }

    private func mergeSimpleBaseURL(_ rawBase: String, into result: inout [String: StationAudioLibrary]) {
        guard let baseURL = URL(string: rawBase.hasSuffix("/") ? rawBase : rawBase + "/") else { return }
        for station in RadioCatalog.shared.playableStations {
            guard result[station.id] == nil else { continue }
            let fileURL = baseURL.appendingPathComponent("\(station.id).m4a")
            let clip = AudioClip(
                id: "remote-\(station.id)",
                title: station.name,
                artist: station.hosts,
                kind: station.isTalk ? .talk : .music,
                duration: station.duration,
                localURL: nil,
                remoteURL: fileURL,
                relativePath: "\(station.id).m4a",
                byteSize: 0
            )
            var lib = StationAudioLibrary(stationId: station.id, sourceStatus: .remoteStream)
            lib.continuous = clip
            result[station.id] = lib
        }
    }

    private func makeRemoteClip(_ clip: AudioManifest.ManifestClip, kind: BroadcastSegmentKind, baseDir: URL?) -> AudioClip? {
        guard let remoteURL = resolveRemoteURL(path: clip.path, baseDir: baseDir) else { return nil }
        return AudioClip(
            id: clip.id ?? clip.path,
            title: clip.title,
            artist: clip.artist ?? "",
            kind: kind,
            duration: clip.duration,
            localURL: nil,
            remoteURL: remoteURL,
            relativePath: clip.path,
            byteSize: clip.byteSize ?? 0
        )
    }

    private func resolveRemoteURL(path: String, baseDir: URL?) -> URL? {
        if path.lowercased().hasPrefix("http://") || path.lowercased().hasPrefix("https://") {
            return URL(string: path)
        }
        guard let baseDir else { return nil }
        let cleaned = path.hasPrefix("/") ? String(path.dropFirst()) : path
        return baseDir.appendingPathComponent(cleaned)
    }

    private func buildClip(from url: URL, remoteURL: URL?, kind: BroadcastSegmentKind, relativePath: String) -> AudioClip {
        let asset = AVURLAsset(url: url)
        let durationSeconds = CMTimeGetSeconds(asset.duration)
        let safeDuration = (durationSeconds.isFinite && durationSeconds > 0) ? durationSeconds : 180.0

        var title = url.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
        var artist = ""

        for item in asset.commonMetadata {
            if item.commonKey == .commonKeyTitle, let value = item.stringValue, !value.isEmpty {
                title = value
            } else if item.commonKey == .commonKeyArtist, let value = item.stringValue, !value.isEmpty {
                artist = value
            }
        }

        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { Int64($0) } ?? 0
        return AudioClip(
            id: relativePath,
            title: title,
            artist: artist,
            kind: kind,
            duration: safeDuration,
            localURL: url,
            remoteURL: remoteURL,
            relativePath: relativePath,
            byteSize: size
        )
    }

    private func classifyClip(relativePath: String) -> BroadcastSegmentKind {
        let lower = relativePath.lowercased()
        if lower.contains("/dj/") || lower.contains("dj_") || lower.contains("_dj") || lower.contains("banter") || lower.contains("host") {
            return .dj
        }
        if lower.contains("/ads/") || lower.contains("/commercial") || lower.contains("advert") || lower.contains("_ad_") || lower.hasPrefix("ad_") {
            return .ad
        }
        if lower.contains("/idents/") || lower.contains("ident") || lower.contains("jingle") || lower.contains("bumper") {
            return .ident
        }
        if lower.contains("/news/") || lower.contains("weazel") || lower.contains("weather") || lower.contains("traffic") {
            return .news
        }
        return .music
    }

    private func resolveStationID(from rawName: String) -> String {
        let slug = rawName.lowercased()
            .replacingOccurrences(of: "_", with: "-")
            .replacingOccurrences(of: " ", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        for station in RadioCatalog.shared.playableStations {
            if slug == station.id || slug.contains(station.id) {
                return station.id
            }
        }
        if slug.contains("flash") { return "flash-fm" }
        if slug.contains("emotion") { return "emotion-98-3" }
        if slug.contains("v-rock") || slug.contains("vrock") { return "v-rock" }
        if slug.contains("vcrr") || slug.contains("rap-radio") { return "vcrr" }
        if slug.contains("vice-city") { return "vice-city-fm" }
        if slug.contains("afrobank") { return "afrobank-fm" }
        if slug.contains("cocoteo") { return "cocoteo-fm" }
        if slug.contains("chamber") { return "the-chamber-106-6" }
        if slug.contains("circoloco") { return "circoloco-records-radio" }
        if slug.contains("vault") { return "the-vault-radio" }
        if slug.contains("wipe") { return "the-wipe" }
        if slug.contains("wktt") { return "wktt" }
        return slug
    }

    private func directorySize(at url: URL) -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let size = try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                total += Int64(size)
            }
        }
        return total
    }
}
