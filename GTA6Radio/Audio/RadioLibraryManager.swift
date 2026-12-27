import AVFoundation
import Combine
import Foundation
import UIKit

@MainActor
final class RadioLibraryManager: ObservableObject {
    static let shared = RadioLibraryManager()

    @Published private(set) var librariesByStation: [String: StationAudioLibrary] = [:]
    @Published private(set) var customEpisodes: [OnDemandEpisode] = []
    @Published private(set) var customStations: [CustomStationConfig] = []
    @Published private(set) var pinnedOfflineStationIDs: Set<String> = []
    @Published private(set) var isRefreshingRemote = false
    @Published private(set) var lastSyncMessage: String?
    @Published private(set) var downloadingStations: Set<String> = []
    @Published private(set) var cachedClipsCountByStation: [String: Int] = [:]
    @Published private(set) var totalClipsCountByStation: [String: Int] = [:]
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

    @Published var trialSourceBaseURL: String {
        didSet {
            UserDefaults.standard.set(trialSourceBaseURL, forKey: Self.trialSourceBaseURLKey)
        }
    }

    @Published var autoCacheEnabled: Bool {
        didSet {
            UserDefaults.standard.set(autoCacheEnabled, forKey: Self.autoCacheEnabledKey)
            if !autoCacheEnabled {
                cancelAutoCache()
            }
        }
    }

    private static let podcastOnlyStationIDs: Set<String> = [
        "the-sniper-of-la-perle",
        "drunk-kings",
        "final-act",
        "fuck-marry-murder",
        "the-safe-trap",
        "vice-city-true-stories",
        "thrillbilly-mud-club-radio"
    ]
    static let defaultTrialSourceBaseURL = "https://audio.gtamusic.fun/stations"
    private static let useCustomRemoteKey = "gta6.useCustomRemoteSource"
    private static let remoteURLKey = "gta6.remoteManifestOrBaseURL"
    private static let useGTAMusicFunKey = "gta6.useGTAMusicFunSource"
    private static let trialSourceBaseURLKey = "gta6.trialSourceBaseURL"
    private static let autoCacheEnabledKey = "gta6.autoCacheEnabled"
    private static let r2OfflineMirrorMigrationKey = "gta6.r2OfflineMirrorV2"
    private static let pinnedOfflineStationsKey = "gta6.pinnedOfflineStationIDs"
    private static let pinnedOfflineMigrationKey = "gta6.pinnedOfflineMigrationV1"
    private static let customStationsKey = "gta6.customStationsV1"
    private static let maxAutoCacheBytes: Int64 = 2_500_000_000
    static let supportedAudioExtensions: Set<String> = ["m4a", "mp3", "flac", "aac", "wav", "caf", "aiff", "mp4"]
    private static let supportedExtensions: Set<String> = supportedAudioExtensions

    private var remoteManifest: AudioManifest?
    private var isAdjustingSourceToggles = false
    private var autoCacheTask: Task<Void, Never>?
    private var activeAutoCacheStationID: String?
    private lazy var autoCacheSession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.waitsForConnectivity = true
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 300
        cfg.httpMaximumConnectionsPerHost = 1
        return URLSession(configuration: cfg)
    }()

    var documentsStationsURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("Stations", isDirectory: true)
    }

    var customStationsRootURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("CustomStations", isDirectory: true)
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
        var rawCustom = defaults.object(forKey: Self.useCustomRemoteKey) as? Bool ?? false
        var rawBackup = defaults.object(forKey: Self.useGTAMusicFunKey) as? Bool ?? true
        var rawAutoCache = defaults.object(forKey: Self.autoCacheEnabledKey) as? Bool ?? false

        if !defaults.bool(forKey: Self.r2OfflineMirrorMigrationKey) {
            defaults.set(true, forKey: Self.r2OfflineMirrorMigrationKey)
            rawCustom = false
            rawBackup = true
            rawAutoCache = false
            defaults.set(false, forKey: Self.useCustomRemoteKey)
            defaults.set(true, forKey: Self.useGTAMusicFunKey)
            defaults.set(false, forKey: Self.autoCacheEnabledKey)
            let fm = FileManager.default
            if let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first {
                try? fm.removeItem(at: caches.appendingPathComponent("remote_manifest_cache.json"))
                try? fm.removeItem(at: caches.appendingPathComponent("StationCache", isDirectory: true))
            }
        }

        let initialCustom = resolvedRemote.isEmpty ? false : rawCustom
        let initialBackup = initialCustom ? false : rawBackup

        let savedTrialBase = defaults.string(forKey: Self.trialSourceBaseURLKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.trialSourceBaseURL = savedTrialBase.isEmpty ? Self.defaultTrialSourceBaseURL : savedTrialBase
        self.isAdjustingSourceToggles = true
        self.useCustomRemoteSource = initialCustom
        self.remoteManifestOrBaseURL = resolvedRemote
        self.useGTAMusicFunSource = initialBackup
        self.autoCacheEnabled = rawAutoCache
        self.isAdjustingSourceToggles = false

        if defaults.object(forKey: Self.useCustomRemoteKey) as? Bool != initialCustom {
            defaults.set(initialCustom, forKey: Self.useCustomRemoteKey)
        }
        if defaults.object(forKey: Self.useGTAMusicFunKey) as? Bool != initialBackup {
            defaults.set(initialBackup, forKey: Self.useGTAMusicFunKey)
        }

        ensureDirectoryStructure()

        // Load pinned offline station IDs & migrate existing manual caches so auto-cache never deletes them
        var loadedPinned = Set(defaults.stringArray(forKey: Self.pinnedOfflineStationsKey) ?? [])
        if !defaults.bool(forKey: Self.pinnedOfflineMigrationKey) {
            defaults.set(true, forKey: Self.pinnedOfflineMigrationKey)
            if let existingFolders = try? FileManager.default.contentsOfDirectory(
                at: cacheStationsURL,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) {
                for folder in existingFolders where directorySize(at: folder) > 4096 {
                    loadedPinned.insert(Self.stationIDFromCacheFolderName(folder.lastPathComponent))
                }
            }
            defaults.set(Array(loadedPinned), forKey: Self.pinnedOfflineStationsKey)
        }
        self.pinnedOfflineStationIDs = loadedPinned

        // Load Self Radio custom stations and register into shared RadioCatalog
        if let rawCustomData = defaults.data(forKey: Self.customStationsKey),
           let decodedCustom = try? JSONDecoder().decode([CustomStationConfig].self, from: rawCustomData) {
            self.customStations = decodedCustom
        }
        RadioCatalog.shared.applyCustomStations(self.customStations)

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
        try? fm.createDirectory(at: customStationsRootURL, withIntermediateDirectories: true)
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

        // 1b. Scan Self Radio custom stations (CustomStations/<id>/ or security-scoped / custom folderPath)
        for cfg in customStations {
            let stationDir = resolveCustomStationFolder(for: cfg)
            var lib = StationAudioLibrary(stationId: cfg.id, sourceStatus: .localFiles)
            scanCustomStationFolder(stationDir, stationID: cfg.id, stationName: cfg.name, into: &lib)
            if !lib.isEmpty {
                result[cfg.id] = lib
            }
        }

        // 2. Merge custom remote manifest / base URL when custom remote source is enabled (attaching per-clip local cache)
        if useCustomRemoteSource {
            if let manifest = remoteManifest {
                mergeRemoteManifest(manifest, into: &result, episodes: &importedEpisodes)
            } else if !remoteManifestOrBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      !remoteManifestOrBaseURL.lowercased().hasSuffix(".json") {
                mergeSimpleBaseURL(remoteManifestOrBaseURL, into: &result)
            }
        }

        // 3. Built-in editable trial stream (gtamusic.fun by default) for stations without local/custom audio
        if useGTAMusicFunSource {
            for station in RadioCatalog.shared.allPlayableStations {
                guard result[station.id] == nil, let streamURL = resolvedTrialStreamURL(for: station) else { continue }
                let cachedURL = existingContinuousCachedURL(
                    for: station.id,
                    relativePath: streamURL.lastPathComponent,
                    remoteURL: streamURL
                )
                let clip = AudioClip(
                    id: "gtamusic-\(station.id)",
                    title: station.name,
                    artist: station.hosts,
                    kind: station.isTalk ? .talk : .music,
                    duration: station.duration,
                    localURL: cachedURL,
                    remoteURL: streamURL,
                    relativePath: streamURL.lastPathComponent,
                    byteSize: 0
                )
                var lib = StationAudioLibrary(
                    stationId: station.id,
                    sourceStatus: cachedURL != nil ? .cachedOffline : .remoteStream
                )
                lib.continuous = clip
                result[station.id] = lib
            }
        }

        // 4. Offline cache fallback for stations not yet populated (e.g., offline / sources turned off)
        if let cacheFolders = try? fm.contentsOfDirectory(
            at: cacheStationsURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) {
            for folder in cacheFolders {
                let isDir = (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                guard isDir else { continue }
                let stationID = Self.stationIDFromCacheFolderName(folder.lastPathComponent)
                if result[stationID] == nil {
                    var lib = StationAudioLibrary(stationId: stationID, sourceStatus: .cachedOffline)
                    scanCachedStationFolder(folder, stationID: stationID, into: &lib)
                    if !lib.isEmpty {
                        result[stationID] = lib
                    }
                }
            }
        }

        var cachedCounts: [String: Int] = [:]
        var totalCounts: [String: Int] = [:]
        for (sid, lib) in result {
            let clips = lib.allClips
            totalCounts[sid] = clips.count
            cachedCounts[sid] = clips.filter { $0.localURL != nil }.count
        }

        self.librariesByStation = result
        self.cachedClipsCountByStation = cachedCounts
        self.totalClipsCountByStation = totalCounts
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

    func saveTrialSourceBaseURL(_ rawURL: String) {
        let cleaned = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if cleaned.isEmpty {
            resetTrialSourceBaseURL()
            return
        }
        trialSourceBaseURL = cleaned
        rescanLocalLibrary()
        lastSyncMessage = LocalizationManager.t("已保存试用源地址并立即生效", "Saved trial source URL")
    }

    func resetTrialSourceBaseURL() {
        trialSourceBaseURL = Self.defaultTrialSourceBaseURL
        rescanLocalLibrary()
        lastSyncMessage = LocalizationManager.t("已恢复默认 gtamusic.fun 试用源", "Restored default gtamusic.fun trial source")
    }

    func resolvedTrialStreamURL(for station: RadioStation) -> URL? {
        guard let original = station.defaultStreamURL ?? station.fallbackStreamURL else { return nil }
        let base = trialSourceBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if base.isEmpty || base == Self.defaultTrialSourceBaseURL {
            return original
        }
        guard let parsedBase = URL(string: base) else { return original }
        return parsedBase.appendingPathComponent(original.lastPathComponent)
    }

    func resolvedTrialPodcastURL(for episode: OnDemandEpisode) -> URL? {
        guard let original = episode.remoteURL ?? episode.fallbackRemoteURL else { return nil }
        let base = trialSourceBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if base.isEmpty || base == Self.defaultTrialSourceBaseURL {
            return original
        }
        guard let parsedBase = URL(string: base) else { return original }
        return parsedBase.appendingPathComponent(original.lastPathComponent)
    }

    private static func cacheFolderName(for stationID: String) -> String {
        stationID.replacingOccurrences(of: ":", with: "__")
    }

    private static func stationIDFromCacheFolderName(_ folderName: String) -> String {
        folderName.replacingOccurrences(of: "__", with: ":")
    }

    func cachedFileURL(for stationID: String, relativePath: String, remoteURL: URL?) -> URL {
        let folderName = Self.cacheFolderName(for: stationID)
        let stationCacheDir = cacheStationsURL.appendingPathComponent(folderName, isDirectory: true)
        let prefix = "\(stationID)/"
        let rawRel = relativePath.hasPrefix(prefix)
            ? String(relativePath.dropFirst(prefix.count))
            : relativePath
        let relSubpath = rawRel.isEmpty ? (remoteURL?.lastPathComponent ?? "clip.m4a") : rawRel
        return stationCacheDir.appendingPathComponent(relSubpath)
    }

    func existingCachedURL(for stationID: String, relativePath: String, remoteURL: URL?) -> URL? {
        let target = cachedFileURL(for: stationID, relativePath: relativePath, remoteURL: remoteURL)
        let fm = FileManager.default
        guard fm.fileExists(atPath: target.path),
              !target.lastPathComponent.hasSuffix(".part"),
              !target.lastPathComponent.hasPrefix(".staging-"),
              let size = (try? target.resourceValues(forKeys: [.fileSizeKey]).fileSize),
              size > 16_384 else {
            return nil
        }
        return target
    }

    func existingContinuousCachedURL(for stationID: String, relativePath: String, remoteURL: URL?) -> URL? {
        if let exact = existingCachedURL(for: stationID, relativePath: relativePath, remoteURL: remoteURL) {
            return exact
        }
        let folder = cacheStationsURL.appendingPathComponent(Self.cacheFolderName(for: stationID), isDirectory: true)
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }
        let audioFiles = items.filter { url in
            guard !url.lastPathComponent.hasSuffix(".part"),
                  !url.lastPathComponent.hasPrefix(".staging-"),
                  Self.supportedExtensions.contains(url.pathExtension.lowercased()),
                  let vals = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  vals.isRegularFile == true,
                  (vals.fileSize ?? 0) > 65_536 else {
                return false
            }
            return true
        }
        return audioFiles.count == 1 ? audioFiles[0] : nil
    }

    func isCachedStationFile(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        let cacheRoot = cacheStationsURL.standardizedFileURL.path
        let candidate = url.standardizedFileURL.path
        return candidate.hasPrefix(cacheRoot + "/") || candidate == cacheRoot
    }

    func evictCorruptCachedFile(at url: URL) {
        guard isCachedStationFile(url) else { return }
        try? FileManager.default.removeItem(at: url)
        rescanLocalLibrary()
    }

    private nonisolated func validateAndStageDownloadedAudio(
        tempURL: URL,
        response: URLResponse,
        destinationURL: URL
    ) async -> URL? {
        let fm = FileManager.default
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            try? fm.removeItem(at: tempURL)
            return nil
        }
        let size = (try? tempURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let expected = response.expectedContentLength
        if size <= 16_384 || (expected > 0 && Int64(size) < expected) {
            try? fm.removeItem(at: tempURL)
            return nil
        }
        let ext = destinationURL.pathExtension.isEmpty ? "m4a" : destinationURL.pathExtension
        let stagingURL = destinationURL
            .deletingLastPathComponent()
            .appendingPathComponent(".staging-\(UUID().uuidString.prefix(8)).\(ext)")
        do {
            try fm.createDirectory(at: destinationURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: stagingURL.path) {
                try? fm.removeItem(at: stagingURL)
            }
            try fm.moveItem(at: tempURL, to: stagingURL)
            let playable = (try? await AVURLAsset(url: stagingURL).load(.isPlayable)) ?? false
            guard playable else {
                try? fm.removeItem(at: stagingURL)
                return nil
            }
            return stagingURL
        } catch {
            try? fm.removeItem(at: tempURL)
            try? fm.removeItem(at: stagingURL)
            return nil
        }
    }

    func cancelAutoCache() {
        autoCacheTask?.cancel()
        autoCacheTask = nil
        activeAutoCacheStationID = nil
    }

    /// Background-caches listened stations (active & upcoming clips first, then full library) without blocking playback.
    func scheduleAutoCache(for stationID: String, priorityClips: [AudioClip]) {
        guard autoCacheEnabled,
              stationID != RadioStation.radioOff.id,
              let lib = librariesByStation[stationID],
              lib.sourceStatus != .localFiles else {
            return
        }

        var ordered: [AudioClip] = []
        var seenKeys: Set<String> = []
        for clip in priorityClips + lib.allClips {
            guard let remoteURL = clip.remoteURL else { continue }
            let key = "\(clip.id)|\(clip.relativePath)"
            guard !seenKeys.contains(key) else { continue }
            seenKeys.insert(key)
            if existingCachedURL(for: stationID, relativePath: clip.relativePath, remoteURL: remoteURL) == nil {
                ordered.append(clip)
            }
        }
        guard !ordered.isEmpty else { return }

        if activeAutoCacheStationID == stationID, autoCacheTask != nil {
            return
        }

        autoCacheTask?.cancel()
        activeAutoCacheStationID = stationID
        let session = autoCacheSession

        autoCacheTask = Task(priority: .utility) { [weak self] in
            guard let self else { return }
            let fm = FileManager.default

            for clip in ordered {
                if Task.isCancelled || !self.autoCacheEnabled { break }
                guard let remoteURL = clip.remoteURL else { continue }
                if self.existingCachedURL(for: stationID, relativePath: clip.relativePath, remoteURL: remoteURL) != nil {
                    continue
                }

                let target = self.cachedFileURL(for: stationID, relativePath: clip.relativePath, remoteURL: remoteURL)
                do {
                    try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                    let (tempURL, response) = try await session.download(from: remoteURL)
                    if Task.isCancelled {
                        try? fm.removeItem(at: tempURL)
                        break
                    }
                    guard let stagingURL = await self.validateAndStageDownloadedAudio(
                        tempURL: tempURL,
                        response: response,
                        destinationURL: target
                    ) else {
                        continue
                    }
                    if fm.fileExists(atPath: target.path) {
                        try? fm.removeItem(at: target)
                    }
                    try fm.moveItem(at: stagingURL, to: target)

                    let stationFolder = self.cacheStationsURL.appendingPathComponent(Self.cacheFolderName(for: stationID), isDirectory: true)
                    try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: stationFolder.path)

                    self.attachCachedClipURL(
                        stationID: stationID,
                        clipID: clip.id,
                        relativePath: clip.relativePath,
                        localURL: target
                    )
                    self.enforceCacheLimit(protectedStationID: stationID)
                } catch {
                    continue
                }
            }

            if self.activeAutoCacheStationID == stationID {
                self.activeAutoCacheStationID = nil
                self.autoCacheTask = nil
            }
        }
    }

    func attachCachedClipURL(stationID: String, clipID: String, relativePath: String, localURL: URL) {
        guard var lib = librariesByStation[stationID] else { return }

        func mapClips(_ list: [AudioClip]) -> [AudioClip] {
            list.map { clip in
                (clip.id == clipID || clip.relativePath == relativePath) ? clip.withLocalURL(localURL) : clip
            }
        }

        if let cont = lib.continuous, cont.id == clipID || cont.relativePath == relativePath {
            lib.continuous = cont.withLocalURL(localURL)
        }
        lib.tracks = mapClips(lib.tracks)
        lib.djClips = mapClips(lib.djClips)
        lib.ads = mapClips(lib.ads)
        lib.idents = mapClips(lib.idents)
        lib.news = mapClips(lib.news)

        let all = lib.allClips
        let cachedCount = all.filter { $0.localURL != nil }.count
        if lib.sourceStatus != .localFiles {
            lib.sourceStatus = (!all.isEmpty && cachedCount == all.count) ? .cachedOffline : .remoteStream
        }

        librariesByStation[stationID] = lib
        cachedClipsCountByStation[stationID] = cachedCount
        totalClipsCountByStation[stationID] = all.count
        libraryRevision &+= 1
        NotificationCenter.default.post(name: .gta6RadioStateDidChange, object: nil)
    }

    private func enforceCacheLimit(protectedStationID: String) {
        let fm = FileManager.default
        guard let folders = try? fm.contentsOfDirectory(
            at: cacheStationsURL,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        var protectedFolders: Set<String> = [Self.cacheFolderName(for: protectedStationID)]
        for sid in pinnedOfflineStationIDs {
            protectedFolders.insert(Self.cacheFolderName(for: sid))
        }
        for sid in downloadingStations {
            protectedFolders.insert(Self.cacheFolderName(for: sid))
        }

        let unpinnedCandidates = folders
            .filter { !protectedFolders.contains($0.lastPathComponent) }
            .sorted { a, b in
                let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return da < db
            }

        var unpinnedBytes: Int64 = unpinnedCandidates.reduce(0) { $0 + directorySize(at: $1) }
        guard unpinnedBytes > Self.maxAutoCacheBytes else { return }

        for folder in unpinnedCandidates {
            if unpinnedBytes <= Self.maxAutoCacheBytes { break }
            let sz = directorySize(at: folder)
            try? fm.removeItem(at: folder)
            unpinnedBytes -= sz
        }
    }

    func downloadStationOffline(_ stationID: String) async {
        guard let lib = librariesByStation[stationID] else { return }
        let clips = lib.allClips.filter { $0.remoteURL != nil }
        guard !clips.isEmpty else { return }

        pinnedOfflineStationIDs.insert(stationID)
        UserDefaults.standard.set(Array(pinnedOfflineStationIDs), forKey: Self.pinnedOfflineStationsKey)
        downloadingStations.insert(stationID)
        defer { downloadingStations.remove(stationID) }

        let fm = FileManager.default
        let stationCacheDir = cacheStationsURL.appendingPathComponent(Self.cacheFolderName(for: stationID), isDirectory: true)
        try? fm.createDirectory(at: stationCacheDir, withIntermediateDirectories: true)

        var saved = 0
        for clip in clips {
            guard let remoteURL = clip.remoteURL else { continue }
            if existingCachedURL(for: stationID, relativePath: clip.relativePath, remoteURL: remoteURL) != nil {
                saved += 1
                continue
            }
            let target = cachedFileURL(for: stationID, relativePath: clip.relativePath, remoteURL: remoteURL)
            do {
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                let (tempURL, response) = try await autoCacheSession.download(from: remoteURL)
                guard let stagingURL = await validateAndStageDownloadedAudio(
                    tempURL: tempURL,
                    response: response,
                    destinationURL: target
                ) else {
                    continue
                }
                if fm.fileExists(atPath: target.path) { try? fm.removeItem(at: target) }
                try fm.moveItem(at: stagingURL, to: target)
                saved += 1
            } catch {
                lastSyncMessage = LocalizationManager.t(
                    "\(stationID) 缓存失败：\(error.localizedDescription)",
                    "Cache failed for \(stationID): \(error.localizedDescription)"
                )
            }
        }

        rescanLocalLibrary()
        lastSyncMessage = LocalizationManager.t(
            "已离线缓存 \(saved) 个音频文件，户外弱网/无网可用",
            "Cached \(saved) file(s) for offline playback"
        )
    }

    func clearCache(for stationID: String) {
        if activeAutoCacheStationID == stationID {
            cancelAutoCache()
        }
        pinnedOfflineStationIDs.remove(stationID)
        UserDefaults.standard.set(Array(pinnedOfflineStationIDs), forKey: Self.pinnedOfflineStationsKey)
        let dir = cacheStationsURL.appendingPathComponent(Self.cacheFolderName(for: stationID), isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        rescanLocalLibrary()
        lastSyncMessage = LocalizationManager.t("已清除 \(stationID) 的离线缓存", "Cleared cache for \(stationID)")
    }

    func clearAllCache() {
        cancelAutoCache()
        pinnedOfflineStationIDs.removeAll()
        UserDefaults.standard.set([], forKey: Self.pinnedOfflineStationsKey)
        try? FileManager.default.removeItem(at: cacheStationsURL)
        try? FileManager.default.createDirectory(at: cacheStationsURL, withIntermediateDirectories: true)
        rescanLocalLibrary()
        lastSyncMessage = LocalizationManager.t("已清空全部离线缓存", "Cleared all offline cache")
    }

    // MARK: - Self Radio Custom Stations Management

    func resolveCustomStationFolder(for cfg: CustomStationConfig) -> URL {
        if !cfg.folderPath.isEmpty {
            let candidate = URL(fileURLWithPath: cfg.folderPath, isDirectory: true)
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return customStationsRootURL.appendingPathComponent(cfg.id, isDirectory: true)
    }

    func customStationTrackCount(for stationID: String) -> Int {
        librariesByStation[stationID]?.tracks.count ?? 0
    }

    func saveCustomStation(
        existingID: String?,
        name: String,
        frequency: String,
        shuffle: Bool,
        logoImageData: Data?,
        importedURLs: [URL]
    ) async -> CustomStationConfig? {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return nil }
        let trimmedFreq = frequency.trimmingCharacters(in: .whitespacesAndNewlines)
        let stationID = existingID ?? "custom-\(UUID().uuidString.prefix(8).lowercased())"
        let fm = FileManager.default
        let stationDir = customStationsRootURL.appendingPathComponent(stationID, isDirectory: true)
        let tracksDir = stationDir.appendingPathComponent("Tracks", isDirectory: true)
        try? fm.createDirectory(at: tracksDir, withIntermediateDirectories: true)

        var resolvedLogoPath = customStations.first(where: { $0.id == stationID })?.logoPath
        if let logoImageData, let uiImg = UIImage(data: logoImageData), let png = uiImg.pngData() {
            let logoURL = stationDir.appendingPathComponent("logo.png")
            try? png.write(to: logoURL, options: [.atomic])
            StationLogoLoader.invalidateFileCache(for: logoURL.path)
            resolvedLogoPath = logoURL.path
        }

        for url in importedURLs {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                if let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) {
                    for case let child as URL in enumerator {
                        let ext = child.pathExtension.lowercased()
                        let fname = child.lastPathComponent.lowercased()
                        if Self.supportedExtensions.contains(ext) || ["cover.jpg", "cover.png", "folder.jpg", "folder.png", "front.jpg", "front.png"].contains(fname) {
                            let dest = tracksDir.appendingPathComponent(child.lastPathComponent)
                            if fm.fileExists(atPath: dest.path) { try? fm.removeItem(at: dest) }
                            try? fm.copyItem(at: child, to: dest)
                        }
                    }
                }
            } else if Self.supportedExtensions.contains(url.pathExtension.lowercased()) {
                let dest = tracksDir.appendingPathComponent(url.lastPathComponent)
                if fm.fileExists(atPath: dest.path) { try? fm.removeItem(at: dest) }
                try? fm.copyItem(at: url, to: dest)
            }
        }

        let updatedCfg = CustomStationConfig(
            id: stationID,
            name: trimmedName,
            frequency: trimmedFreq.isEmpty ? "108.0 FM" : trimmedFreq,
            folderPath: stationDir.path,
            logoPath: resolvedLogoPath,
            shuffle: shuffle
        )

        if let idx = customStations.firstIndex(where: { $0.id == stationID }) {
            customStations[idx] = updatedCfg
        } else {
            customStations.append(updatedCfg)
        }
        persistCustomStations()
        RadioCatalog.shared.applyCustomStations(customStations)
        rescanLocalLibrary()
        return updatedCfg
    }

    func deleteCustomStation(id: String) {
        if let existing = customStations.first(where: { $0.id == id }) {
            if let lp = existing.logoPath {
                StationLogoLoader.invalidateFileCache(for: lp)
            }
        }
        customStations.removeAll { $0.id == id }
        let stationDir = customStationsRootURL.appendingPathComponent(id, isDirectory: true)
        try? FileManager.default.removeItem(at: stationDir)
        persistCustomStations()
        RadioCatalog.shared.applyCustomStations(customStations)
        rescanLocalLibrary()
    }

    private func persistCustomStations() {
        if let encoded = try? JSONEncoder().encode(customStations) {
            UserDefaults.standard.set(encoded, forKey: Self.customStationsKey)
        }
    }

    private func scanCustomStationFolder(_ folder: URL, stationID: String, stationName: String, into lib: inout StationAudioLibrary) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: folder.path),
              let enumerator = fm.enumerator(
                  at: folder,
                  includingPropertiesForKeys: [.isRegularFileKey],
                  options: [.skipsHiddenFiles]
              ) else { return }

        var folderCoverURL: URL?
        var audioFiles: [URL] = []
        for case let fileURL as URL in enumerator {
            let fname = fileURL.lastPathComponent.lowercased()
            if fname == "logo.png" { continue }
            if folderCoverURL == nil && ["cover.jpg", "cover.jpeg", "cover.png", "folder.jpg", "folder.png", "front.jpg", "front.png", "artwork.jpg", "artwork.png"].contains(fname) {
                folderCoverURL = fileURL
                continue
            }
            if Self.supportedExtensions.contains(fileURL.pathExtension.lowercased()) {
                audioFiles.append(fileURL)
            }
        }
        audioFiles.sort { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        for fileURL in audioFiles {
            let relPath = fileURL.path.replacingOccurrences(of: folder.path + "/", with: "")
            let clip = buildClip(
                from: fileURL,
                remoteURL: nil,
                kind: .music,
                relativePath: relPath,
                fallbackArtist: stationName,
                fallbackArtworkURL: folderCoverURL
            )
            lib.tracks.append(clip)
        }
        lib.sourceStatus = .localFiles
    }

    func cachedByteCount(for stationID: String) -> Int64 {
        let dir = cacheStationsURL.appendingPathComponent(Self.cacheFolderName(for: stationID), isDirectory: true)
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

    private func scanCachedStationFolder(_ folder: URL, stationID: String, into lib: inout StationAudioLibrary) {
        let fm = FileManager.default
        let catalogStation = RadioCatalog.shared.station(id: stationID)
        if let items = try? fm.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) {
            let hasSubdirs = items.contains { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            let topFiles = items.filter { url in
                guard !url.lastPathComponent.hasSuffix(".part"),
                      !url.lastPathComponent.hasPrefix(".staging-"),
                      Self.supportedExtensions.contains(url.pathExtension.lowercased()),
                      let vals = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                      vals.isRegularFile == true,
                      (vals.fileSize ?? 0) > 16_384 else {
                    return false
                }
                return true
            }
            if !hasSubdirs, topFiles.count == 1, let singleFile = topFiles.first, let st = catalogStation, !st.isCustomStation {
                let probed = buildClip(
                    from: singleFile,
                    remoteURL: nil,
                    kind: st.isTalk ? .talk : .music,
                    relativePath: singleFile.lastPathComponent,
                    fallbackArtist: st.hosts
                )
                let resolvedDuration = probed.duration > 185 ? probed.duration : max(probed.duration, st.duration)
                lib.continuous = AudioClip(
                    id: "cached-\(stationID)",
                    title: st.name,
                    artist: st.hosts,
                    kind: st.isTalk ? .talk : .music,
                    duration: resolvedDuration,
                    localURL: singleFile,
                    remoteURL: nil,
                    relativePath: singleFile.lastPathComponent,
                    byteSize: probed.byteSize
                )
                lib.sourceStatus = .cachedOffline
                return
            }
        }
        scanStationFolder(folder, into: &lib, status: .cachedOffline)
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

            guard result[stationID] == nil else { continue } // Local files take priority

            var lib = StationAudioLibrary(stationId: stationID, sourceStatus: .remoteStream)
            if let cont = entry.continuous {
                lib.continuous = makeRemoteClip(cont, kind: .music, baseDir: baseDirURL, stationID: stationID, isContinuous: true)
            }
            lib.tracks = (entry.tracks ?? []).compactMap { makeRemoteClip($0, kind: .music, baseDir: baseDirURL, stationID: stationID) }
            lib.djClips = (entry.dj ?? []).compactMap { makeRemoteClip($0, kind: .dj, baseDir: baseDirURL, stationID: stationID) }
            lib.ads = (entry.ads ?? []).compactMap { makeRemoteClip($0, kind: .ad, baseDir: baseDirURL, stationID: stationID) }
            lib.idents = (entry.idents ?? []).compactMap { makeRemoteClip($0, kind: .ident, baseDir: baseDirURL, stationID: stationID) }
            lib.news = (entry.news ?? []).compactMap { makeRemoteClip($0, kind: .news, baseDir: baseDirURL, stationID: stationID) }

            let allClips = lib.allClips
            if !allClips.isEmpty {
                let cachedCount = allClips.filter { $0.localURL != nil }.count
                lib.sourceStatus = cachedCount == allClips.count ? .cachedOffline : .remoteStream
                result[stationID] = lib
            }
        }
    }

    private func podcastVisualMetadata(forShow showName: String, path: String, explicitID: String? = nil) -> (artworkName: String, accentHex: String) {
        let key = "\(explicitID ?? "") \(showName) \(path)".lowercased()
        if key.contains("drunk-kings") || key.contains("drunk kings") {
            return ("drunk-kings", "#FF9F1C")
        }
        if key.contains("final-act") || key.contains("final act") {
            return ("final-act", "#C77DFF")
        }
        if key.contains("fuck-marry-murder") || key.contains("fuck, marry") {
            return ("fuck-marry-murder", "#EF233C")
        }
        if key.contains("safe-trap") || key.contains("safe trap") {
            return ("the-safe-trap", "#00F5D4")
        }
        if key.contains("true-stories") || key.contains("true stories") {
            return ("vice-city-true-stories", "#FF4F7A")
        }
        if key.contains("sniper") || key.contains("la-perle") {
            return ("the-sniper-of-la-perle", "#FFD166")
        }
        if key.contains("thrillbilly") || key.contains("mud-club") {
            return ("thrillbilly-mud-club-radio", "#F77F00")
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
        case "final-act": return "Final Act"
        case "fuck-marry-murder": return "Fuck, Marry, Murder"
        case "the-safe-trap": return "The Safe Trap"
        case "vice-city-true-stories": return "Vice City True Stories"
        case "thrillbilly-mud-club-radio": return "Thrillbilly Mud Club Radio"
        default: return "Leonida On Demand"
        }
    }

    private func defaultShowHost(for stationID: String) -> String {
        switch stationID {
        case "the-sniper-of-la-perle": return "Kodak Black • Michaël Brun"
        case "drunk-kings": return "DJ EFN, DJ Stevie J, Wax & N.O.R.E."
        case "final-act": return "Reagan Carter (Renée Felice Smith)"
        case "fuck-marry-murder": return "Chloe Fineman & Sarah Sherman"
        case "the-safe-trap": return "Freddie Gibbs & The Alchemist"
        case "vice-city-true-stories": return "Billy Corben & Bradley Walker"
        case "thrillbilly-mud-club-radio": return "Kelly County Pirate Feed"
        default: return "Leonida Network"
        }
    }

    private func mergeSimpleBaseURL(_ rawBase: String, into result: inout [String: StationAudioLibrary]) {
        guard let baseURL = URL(string: rawBase.hasSuffix("/") ? rawBase : rawBase + "/") else { return }
        for station in RadioCatalog.shared.allPlayableStations {
            guard result[station.id] == nil else { continue }
            let slug = station.id.split(separator: ":").last.map(String.init) ?? station.id
            let relPath = station.gameID == "vi" ? "\(station.id).m4a" : "games/\(station.gameID)/\(slug).m4a"
            let fileURL = baseURL.appendingPathComponent(relPath)
            let cachedURL = existingContinuousCachedURL(for: station.id, relativePath: relPath, remoteURL: fileURL)
            let clip = AudioClip(
                id: "remote-\(station.id)",
                title: station.name,
                artist: station.hosts,
                kind: station.isTalk ? .talk : .music,
                duration: station.duration,
                localURL: cachedURL,
                remoteURL: fileURL,
                relativePath: relPath,
                byteSize: 0
            )
            var lib = StationAudioLibrary(
                stationId: station.id,
                sourceStatus: cachedURL != nil ? .cachedOffline : .remoteStream
            )
            lib.continuous = clip
            result[station.id] = lib
        }
    }

    private func makeRemoteClip(
        _ clip: AudioManifest.ManifestClip,
        kind: BroadcastSegmentKind,
        baseDir: URL?,
        stationID: String,
        isContinuous: Bool = false
    ) -> AudioClip? {
        guard let remoteURL = resolveRemoteURL(path: clip.path, baseDir: baseDir) else { return nil }
        let cachedURL = isContinuous
            ? existingContinuousCachedURL(for: stationID, relativePath: clip.path, remoteURL: remoteURL)
            : existingCachedURL(for: stationID, relativePath: clip.path, remoteURL: remoteURL)
        return AudioClip(
            id: clip.id ?? clip.path,
            title: clip.title,
            artist: clip.artist ?? "",
            kind: kind,
            duration: clip.duration,
            localURL: cachedURL,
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

    private func buildClip(
        from url: URL,
        remoteURL: URL?,
        kind: BroadcastSegmentKind,
        relativePath: String,
        fallbackArtist: String = "",
        fallbackArtworkURL: URL? = nil
    ) -> AudioClip {
        let asset = AVURLAsset(url: url)
        let durationSeconds = CMTimeGetSeconds(asset.duration)
        let safeDuration = (durationSeconds.isFinite && durationSeconds > 0) ? durationSeconds : 180.0

        let rawStem = url.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: "_", with: " ")
        var parsedArtist = fallbackArtist
        var title = rawStem
        for sep in [" - ", " — ", " – "] {
            let parts = rawStem.components(separatedBy: sep)
            if parts.count >= 2 {
                parsedArtist = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                title = parts.dropFirst().joined(separator: sep).trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }
        var artist = parsedArtist
        var album = ""
        var year = ""
        var embeddedArt: Data?

        for item in asset.commonMetadata {
            if item.commonKey == .commonKeyTitle, let value = item.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
                title = value
            } else if item.commonKey == .commonKeyArtist, let value = item.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
                artist = value
            } else if item.commonKey == .commonKeyAlbumName, let value = item.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
                album = value
            } else if item.commonKey == .commonKeyCreationDate, let value = item.stringValue, value.count >= 4 {
                year = String(value.prefix(4))
            } else if item.commonKey == .commonKeyArtwork, embeddedArt == nil {
                if let d = item.dataValue, !d.isEmpty {
                    embeddedArt = d
                } else if let d = item.value as? Data, !d.isEmpty {
                    embeddedArt = d
                }
            }
        }

        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { Int64($0) } ?? 0
        return AudioClip(
            id: relativePath,
            title: title,
            artist: artist,
            album: album,
            year: year,
            kind: kind,
            duration: safeDuration,
            localURL: url,
            remoteURL: remoteURL,
            relativePath: relativePath,
            byteSize: size,
            artworkURL: fallbackArtworkURL,
            embeddedArtworkData: embeddedArt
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

        for station in RadioCatalog.shared.allPlayableStations {
            if slug == station.id || (station.gameID == "vi" && slug.contains(station.id)) {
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
