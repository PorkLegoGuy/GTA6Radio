import AppKit
import AVFoundation
import Combine
import Foundation
import MediaPlayer

extension Notification.Name {
    static let gta6RadioStateDidChange = Notification.Name("gta6RadioStateDidChange")
}

enum MacHudTier: String, CaseIterable {
    case favorites
    case liveRadio
    case onDemand
}

struct MacWheelSlot: Identifiable {
    let id: String
    let isEpisode: Bool
    let station: RadioStation?
    let episode: OnDemandEpisode?
    let artworkName: String
    let displayName: String
}

@MainActor
final class MacAudioController: ObservableObject {
    static let shared = MacAudioController()

    @Published var config: MacAppConfig
    @Published var currentGame: GTAGame
    @Published var hudTier: MacHudTier = .liveRadio
    @Published var currentStation: RadioStation
    @Published var currentEpisode: OnDemandEpisode?
    @Published var isPlaying: Bool = false
    @Published var isBuffering: Bool = false
    @Published var currentTrackTitle: String = "STANDBY"
    @Published var currentArtist: String = ""
    @Published var currentAlbum: String = ""
    @Published var currentYear: String = ""
    @Published var currentTrackArtwork: NSImage?
    @Published var isCustomStationControllable: Bool = false
    @Published var isCustomPaused: Bool = false
    @Published var customTrackElapsed: TimeInterval = 0
    @Published var customTrackDuration: TimeInterval = 0
    @Published var customTrackIndex: Int = 0
    @Published var customTrackCount: Int = 0
    @Published var currentSegmentKind: BroadcastSegmentKind = .demo
    @Published var episodeElapsed: TimeInterval = 0
    @Published var episodeDuration: TimeInterval = 0
    @Published var staticFlashCounter: Int = 0
    @Published var sleepTimerRemainingSeconds: Int?
    @Published var downloadingStations: Set<String> = []
    @Published var scanResult = MacPackScanResult()

    var onRequestStateSync: (() -> Void)?

    var games: [GTAGame] { RadioCatalog.shared.games }
    var playableStations: [RadioStation] { currentGame.stations }

    private let player = AVPlayer()
    private let djOverlayPlayer = AVPlayer()
    private let staticNoise = StaticNoiseGenerator()
    private let demoSynth = ProceduralDemoSynth()

    private var scanRevision = 0
    private var sourceRevision = 0
    private var remoteLibraries: [String: StationAudioLibrary] = [:]
    private var libraries: [String: StationAudioLibrary] = [:]
    private var localEpisodes: [OnDemandEpisode] = []

    private var activeSegment: ResolvedBroadcastSegment?
    private var activeScheduleIndex: Int?
    private var overlapTriggeredForCurrentSegment = false
    private var activeOverlaySegment: ResolvedBroadcastSegment?
    private var isPrimaryPlayingMusicBedForOverlay = false
    private var overlayDuckTriggerTask: Task<Void, Never>?
    private var resolvingTask: Task<Void, Never>?
    private var tuningTimeoutTask: Task<Void, Never>?
    private var volumeRampTimers: [ObjectIdentifier: Timer] = [:]
    private var timelineTimer: Timer?
    private var activePlayingURL: URL?
    private var sleepFadeTriggered = false

    private var primaryItemObserver: NSKeyValueObservation?
    private var periodicTimeObserver: Any?
    private var endOfItemObserver: NSObjectProtocol?
    private var failedToEndObserver: NSObjectProtocol?
    private var stalledObserver: NSObjectProtocol?
    private var overlayEndObserver: NSObjectProtocol?
    private var overlayFailedToEndObserver: NSObjectProtocol?
    private var timeControlObserver: NSKeyValueObservation?
    private var overlayItemObserver: NSKeyValueObservation?

    private init() {
        let loaded = MacConfigStore.load()
        self.config = loaded
        LocalizationManager.shared.language = loaded.isChinese ? .zhHans : .en
        AudioLevelingSettings.shared.isEnabled = loaded.autoVolumeLevelingEnabled
        RadioCatalog.shared.applyCustomStations(loaded.customStations)

        let allGames = RadioCatalog.shared.games
        let initialGame = allGames.first(where: { $0.id == loaded.lastGameID }) ?? RadioCatalog.shared.defaultGame
        self.currentGame = initialGame

        let stations = initialGame.stations
        let preferredID = loaded.lastStationByGame[initialGame.id] ?? loaded.lastStationID
        self.currentStation = stations.first(where: { $0.id == preferredID })
            ?? stations.first(where: { $0.id == "flash-fm" })
            ?? stations[0]

        player.allowsExternalPlayback = false
        djOverlayPlayer.allowsExternalPlayback = false
        player.volume = Float(loaded.volume)
        djOverlayPlayer.volume = Float(loaded.volume)

        configureRemoteCommands()
        bindTimeControlObserver()
        startTimelineTicker()

        MacLogoCache.shared.preload(stations: stations)
        rescanPacksAndRebuild(shouldAutoSyncRemote: loaded.useCustomRemoteSource)
        refreshMetadataPreviewOnly()
    }

    var isRadioMuted: Bool { !isPlaying }

    private func makeStationSlot(_ st: RadioStation) -> MacWheelSlot {
        let assetName: String
        if let customLogo = st.customLogoPath, !customLogo.isEmpty {
            assetName = "file:\(customLogo)"
        } else {
            assetName = st.logoAssetPath ?? ((st.logoFilename as NSString?)?.deletingPathExtension ?? st.id)
        }
        return MacWheelSlot(
            id: st.id,
            isEpisode: false,
            station: st,
            episode: nil,
            artworkName: assetName,
            displayName: MacStationNames.displayName(for: st, isChinese: config.isChinese)
        )
    }

    var stripItems: [MacWheelSlot] {
        switch hudTier {
        case .onDemand where currentGame.hasOnDemand:
            return allEpisodes().map { ep in
                MacWheelSlot(
                    id: ep.id,
                    isEpisode: true,
                    station: nil,
                    episode: ep,
                    artworkName: ep.artworkName ?? "gta-vi-badge",
                    displayName: ep.showName
                )
            }
        case .favorites:
            let favs = Set(config.favoriteStationIDs)
            let filtered = playableStations.filter { favs.contains($0.id) }
            let list = filtered.isEmpty ? playableStations : filtered
            return list.map(makeStationSlot)
        default:
            return playableStations.map(makeStationSlot)
        }
    }

    /// Floating slots for classic wheel (GTA VI: 23 live stations + 7 podcasts; other eras: live stations).
    var wheelSlots: [MacWheelSlot] {
        let live = playableStations.map(makeStationSlot)
        guard currentGame.hasOnDemand else {
            return live
        }
        let eps = allEpisodes()
        let pods = RadioCatalog.shared.builtInEpisodes.map { builtIn in
            let matched = eps.first(where: { $0.id == builtIn.id || $0.artworkName == builtIn.artworkName }) ?? builtIn
            return MacWheelSlot(
                id: "pod:\(matched.id)",
                isEpisode: true,
                station: nil,
                episode: matched,
                artworkName: matched.artworkName ?? builtIn.artworkName ?? "gta-vi-badge",
                displayName: matched.showName
            )
        }
        return live + pods
    }

    func allEpisodes() -> [OnDemandEpisode] {
        var merged = localEpisodes
        for ep in RadioCatalog.shared.builtInEpisodes {
            let exists = merged.contains { $0.id == ep.id || $0.artworkName == ep.artworkName }
            if !exists { merged.append(ep) }
        }
        return merged
    }

    func isFavorite(_ stationID: String) -> Bool {
        config.favoriteStationIDs.contains(stationID)
    }

    var orderedFavorites: [MacFavorite] {
        MacFavorite.ordered(MacFavorite.catalog(games), ids: config.favoriteStationIDs)
    }

    func tuneFavorite(_ item: MacFavorite) {
        currentGame = item.game
        config.lastGameID = item.game.id
        hudTier = .liveRadio
        tuneToStation(item.station)
        MacConfigStore.save(config)
    }

    func stepMiniPlayer(_ delta: Int) {
        if hudTier == .onDemand {
            let episodes = allEpisodes()
            guard !episodes.isEmpty else { return }
            let current = episodes.firstIndex { $0.id == currentEpisode?.id } ?? 0
            playEpisode(episodes[(current + delta + episodes.count) % episodes.count])
        } else if isCustomStationControllable {
            stepCustomTrack(delta: delta)
        } else {
            stepActive(delta: delta)
        }
    }

    func toggleFavorite(_ stationID: String) {
        var favs = config.favoriteStationIDs
        if favs.contains(stationID) {
            favs.removeAll { $0 == stationID }
        } else {
            favs.append(stationID)
        }
        updateConfig { $0.favoriteStationIDs = favs }
    }

    func updateConfig(_ mutate: (inout MacAppConfig) -> Void) {
        let prev = config
        mutate(&config)
        MacConfigStore.save(config)
        LocalizationManager.shared.language = config.isChinese ? .zhHans : .en
        AudioLevelingSettings.shared.isEnabled = config.autoVolumeLevelingEnabled

        if prev.volume != config.volume {
            applyLiveVolume()
        }
        if prev.launchAtStartup != config.launchAtStartup {
            MacConfigStore.applyLaunchAtLogin(config.launchAtStartup)
        }
        if prev.customStations != config.customStations {
            RadioCatalog.shared.applyCustomStations(config.customStations)
            if let refreshedGame = RadioCatalog.shared.game(id: currentGame.id) {
                currentGame = refreshedGame
            } else {
                currentGame = RadioCatalog.shared.defaultGame
            }
            if let refreshedStation = RadioCatalog.shared.station(id: currentStation.id) {
                currentStation = refreshedStation
            } else if let first = currentGame.stations.first {
                currentStation = first
            }
            rescanPacksAndRebuild(shouldAutoSyncRemote: false)
        } else if prev.packFolders != config.packFolders || prev.importedFiles != config.importedFiles {
            rescanPacksAndRebuild(shouldAutoSyncRemote: false)
        } else if prev.useGTAMusicFunSource != config.useGTAMusicFunSource
                    || prev.trialSourceBaseURL != config.trialSourceBaseURL
                    || prev.useCustomRemoteSource != config.useCustomRemoteSource
                    || prev.remoteManifestOrBaseURL != config.remoteManifestOrBaseURL {
            sourceRevision &+= 1
            if prev.remoteManifestOrBaseURL != config.remoteManifestOrBaseURL || !config.useCustomRemoteSource {
                remoteLibraries.removeAll()
            }
            rebuildLibraries()
            if config.useCustomRemoteSource && config.remoteManifestOrBaseURL.lowercased().hasSuffix(".json") {
                Task { await syncCustomRemoteSource() }
            }
            if isPlaying && hudTier != .onDemand {
                tuneToStation(currentStation, playStatic: false)
            }
        }
        if prev.djCadence != config.djCadence && isPlaying && hudTier != .onDemand {
            tuneToStation(currentStation, playStatic: false)
        }
        onRequestStateSync?()
    }

    func applyLiveVolume() {
        let master = Float(max(0.0, min(1.0, config.volume)))
        player.volume = isPrimaryPlayingMusicBedForOverlay ? master * 0.34 : master
        djOverlayPlayer.volume = master
    }

    func nudgeVolume(delta: Double) {
        let next = max(0.0, min(1.0, config.volume + delta))
        updateConfig { $0.volume = next }
    }

    func triggerDetentClick() {
        guard config.staticSFXEnabled else { return }
        staticNoise.triggerDetentClick()
    }

    func stepGame(delta: Int) {
        let list = games
        guard list.count > 1 else { return }
        let curIdx = list.firstIndex(where: { $0.id == currentGame.id }) ?? 0
        let nextIdx = (((curIdx + delta) % list.count) + list.count) % list.count
        selectGame(list[nextIdx], autoPlay: true)
    }

    func selectGame(_ game: GTAGame, autoPlay: Bool = true) {
        if currentGame.id == game.id {
            if autoPlay && !isPlaying {
                tuneToStation(currentStation, playStatic: true)
            }
            return
        }
        currentGame = game
        if config.lastGameID != game.id {
            config.lastGameID = game.id
        }
        if hudTier == .onDemand && !game.hasOnDemand {
            hudTier = .liveRadio
            currentEpisode = nil
        }
        let savedID = config.lastStationByGame[game.id]
        let nextStation = game.stations.first(where: { $0.id == savedID })
            ?? game.stations.first
            ?? currentStation
        if autoPlay || isPlaying {
            tuneToStation(nextStation, playStatic: true)
        } else {
            currentStation = nextStation
            config.lastStationID = nextStation.id
            MacConfigStore.save(config)
            refreshMetadataPreviewOnly()
        }
        onRequestStateSync?()
    }

    func setHudTier(_ tier: MacHudTier) {
        let resolvedTier: MacHudTier = (tier == .onDemand && !currentGame.hasOnDemand) ? .liveRadio : tier
        let wasOnDemand = hudTier == .onDemand
        hudTier = resolvedTier
        triggerDetentClick()
        if resolvedTier == .onDemand {
            if let ep = currentEpisode {
                if !isPlaying || wasOnDemand == false {
                    playEpisode(ep)
                }
            } else if let first = allEpisodes().first {
                playEpisode(first)
            }
        } else {
            let items = stripItems
            if let matched = items.first(where: { $0.id == currentStation.id })?.station {
                if wasOnDemand || currentEpisode != nil {
                    tuneToStation(matched, playStatic: true)
                }
            } else if let firstSt = items.first?.station {
                tuneToStation(firstSt, playStatic: true)
            }
        }
    }

    func cycleHudTier(delta: Int) {
        let all: [MacHudTier] = currentGame.hasOnDemand ? MacHudTier.allCases : [.favorites, .liveRadio]
        let cur = all.firstIndex(of: hudTier) ?? min(1, all.count - 1)
        let next = max(0, min(all.count - 1, cur + delta))
        if all[next] != hudTier {
            setHudTier(all[next])
        }
    }

    func stepActive(delta: Int) {
        if config.displayMode == "gta5" {
            let slots = wheelSlots
            guard slots.count > 1 else { return }
            let curIdx = slots.firstIndex(where: { isSlotActive($0) }) ?? 0
            let nextIdx = (((curIdx + delta) % slots.count) + slots.count) % slots.count
            selectWheelSlot(slots[nextIdx], allowToggle: false)
            return
        }
        let items = stripItems
        guard items.count > 1 else { return }
        let curID = hudTier == .onDemand ? (currentEpisode?.id ?? items[0].id) : currentStation.id
        let nextIdx = BroadcastTimelineEngine.stepStation(ids: items.map(\.id), currentID: curID, delta: delta)
        guard nextIdx >= 0, nextIdx < items.count else { return }
        let target = items[nextIdx]
        if let ep = target.episode {
            playEpisode(ep)
        } else if let st = target.station {
            tuneToStation(st, playStatic: true)
        }
    }

    func isSlotActive(_ slot: MacWheelSlot) -> Bool {
        if slot.isEpisode {
            return hudTier == .onDemand && currentEpisode?.id == slot.episode?.id
        }
        return hudTier != .onDemand && currentStation.id == slot.station?.id
    }

    func selectWheelSlot(_ slot: MacWheelSlot, allowToggle: Bool) {
        if isSlotActive(slot) {
            if allowToggle { togglePlayPause() }
            return
        }
        if let ep = slot.episode {
            playEpisode(ep)
        } else if let st = slot.station {
            tuneToStation(st, playStatic: true)
        }
    }

    func togglePlayPause() {
        if hudTier == .onDemand, let ep = currentEpisode {
            if isPlaying {
                isPlaying = false
                player.pause()
                demoSynth.stop()
                staticNoise.stop()
            } else {
                isPlaying = true
                if let item = player.currentItem, item.status != .failed {
                    player.play()
                } else {
                    playEpisode(ep)
                    return
                }
            }
            updateNowPlayingInfo()
            return
        }

        if hudTier != .onDemand && isCustomStationControllable {
            if isPlaying {
                isPlaying = false
                isCustomPaused = true
                player.pause()
                staticNoise.stop()
            } else if isCustomPaused, let item = player.currentItem, item.status != .failed {
                isPlaying = true
                isCustomPaused = false
                player.play()
            } else {
                isCustomPaused = false
                tuneToStation(currentStation, playStatic: true)
                return
            }
            updateNowPlayingInfo()
            return
        }

        if isPlaying {
            turnRadioOff()
        } else {
            tuneToStation(currentStation, playStatic: true)
        }
    }

    func stepCustomTrack(delta: Int) {
        guard hudTier != .onDemand, isCustomStationControllable else { return }
        let lib = libraries[currentStation.id]
        let baseIdx = activeScheduleIndex
            ?? BroadcastTimelineEngine.currentSegment(for: currentStation, library: lib, cadence: config.resolvedCadence).scheduleIndex
            ?? 0
        guard let nextSeg = BroadcastTimelineEngine.segment(
            for: currentStation,
            library: lib,
            cadence: config.resolvedCadence,
            atIndex: baseIdx + delta
        ) else { return }
        isCustomPaused = false
        triggerDetentClick()
        startLiveSegment(nextSeg, playStatic: false, initialVolume: Float(config.volume))
    }

    func seekCustomTrack(to seconds: TimeInterval) {
        guard hudTier != .onDemand, isCustomStationControllable else { return }
        let maxDur = max(1, customTrackDuration)
        let clamped = max(0, min(seconds, maxDur))
        customTrackElapsed = clamped
        let cm = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
        updateNowPlayingInfo()
    }

    func turnRadioOff() {
        cancelSleepTimer()
        stopDualDeckOverlayAndTimers()
        tuningTimeoutTask?.cancel()
        tuningTimeoutTask = nil
        activePlayingURL = nil
        cleanupPrimaryObservers()
        player.pause()
        player.replaceCurrentItem(with: nil)
        demoSynth.stop()
        staticNoise.stop()
        isPlaying = false
        isCustomPaused = false
        isBuffering = false
        currentAlbum = ""
        currentYear = ""
        currentTrackArtwork = nil
        updateNowPlayingInfo()
    }

    func tuneToStation(_ station: RadioStation, playStatic: Bool = true) {
        if hudTier == .onDemand { hudTier = .liveRadio }
        currentEpisode = nil
        stopDualDeckOverlayAndTimers()
        currentStation = station
        if config.lastStationID != station.id || config.lastStationByGame[currentGame.id] != station.id {
            config.lastStationID = station.id
            config.lastStationByGame[currentGame.id] = station.id
            MacConfigStore.save(config)
        }

        if playStatic {
            staticFlashCounter &+= 1
            if config.staticSFXEnabled {
                staticNoise.triggerDetentClick()
            }
        }

        let library = libraries[station.id]
        var segment = BroadcastTimelineEngine.currentSegment(for: station, library: library, cadence: config.resolvedCadence)
        if !segment.isContinuousRecording,
           (segment.segmentDuration - segment.offsetInSegment) < 3.5,
           let nextSeg = BroadcastTimelineEngine.nextSegment(for: station, library: library, cadence: config.resolvedCadence) {
            segment = nextSeg
        }
        startLiveSegment(segment, playStatic: playStatic, initialVolume: Float(config.volume))
    }

    private func startLiveSegment(
        _ segment: ResolvedBroadcastSegment,
        playStatic: Bool,
        initialVolume: Float
    ) {
        resolvingTask?.cancel()
        tuningTimeoutTask?.cancel()
        cleanupPrimaryObservers()
        activePlayingURL = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        activeSegment = segment
        activeScheduleIndex = segment.scheduleIndex
        overlapTriggeredForCurrentSegment = false
        isCustomPaused = false
        currentTrackTitle = segment.title
        currentArtist = segment.artist
        currentAlbum = segment.album
        currentYear = segment.year
        currentTrackArtwork = Self.resolveClipArtwork(segment.clip)
        isCustomStationControllable = currentStation.isCustomStation && !segment.isContinuousRecording && segment.totalTracks > 0
        customTrackElapsed = segment.offsetInSegment
        customTrackDuration = segment.segmentDuration
        customTrackIndex = (segment.scheduleIndex ?? 0) + 1
        customTrackCount = segment.totalTracks
        currentSegmentKind = segment.kind
        isPlaying = true

        if let clip = segment.clip, let url = clip.localURL ?? clip.remoteURL {
            demoSynth.stop()
            if url.isFileURL && playStatic && config.staticSFXEnabled {
                staticNoise.triggerTuningBurst(duration: 0.20, includeClick: true)
            }
            resolvingTask = Task { @MainActor [weak self] in
                guard !Task.isCancelled else { return }
                let result = await MacLocalPackScanner.resolvePlayableURL(for: url)
                guard !Task.isCancelled, let self, self.isPlaying else { return }
                guard let resolved = result else {
                    self.fallbackToDemo(for: self.currentStation, playStatic: false)
                    return
                }
                self.playAVURL(
                    resolved,
                    startOffset: segment.offsetInSegment,
                    duration: segment.segmentDuration,
                    isLooping: segment.isContinuousRecording,
                    initialVolume: initialVolume,
                    startContinuousStatic: self.config.staticSFXEnabled && !resolved.isFileURL && playStatic,
                    includeStaticClick: playStatic,
                    segment: segment
                )
            }
        } else {
            fallbackToDemo(for: currentStation, playStatic: playStatic)
        }

        updateNowPlayingInfo()
    }

    private func fallbackToDemo(for station: RadioStation, playStatic: Bool) {
        activePlayingURL = nil
        isBuffering = false
        staticNoise.stopTuningStatic(fadeOutDuration: 0.2)
        if playStatic && config.staticSFXEnabled {
            staticNoise.triggerTuningBurst(duration: 0.24, includeClick: true)
        }
        player.pause()
        player.replaceCurrentItem(with: nil)
        demoSynth.start(genre: station.synthGenre)
        updateNowPlayingInfo()
    }

    func playEpisode(_ episode: OnDemandEpisode) {
        hudTier = .onDemand
        stopDualDeckOverlayAndTimers()
        currentEpisode = episode
        isCustomStationControllable = false
        isCustomPaused = false
        currentAlbum = ""
        currentYear = ""
        currentTrackArtwork = nil
        episodeElapsed = 0
        episodeDuration = episode.duration
        currentTrackTitle = episode.title
        currentArtist = episode.host
        currentSegmentKind = .talk
        isPlaying = true
        staticFlashCounter &+= 1

        let resolvedRemote = resolvedEpisodeStreamURL(episode)
        if let url = episode.localFileURL ?? resolvedRemote ?? episode.fallbackRemoteURL {
            demoSynth.stop()
            if config.staticSFXEnabled {
                staticNoise.triggerTuningBurst(duration: 0.16, includeClick: true)
            }
            playAVURL(
                url,
                startOffset: 0,
                duration: episode.duration,
                isLooping: false,
                initialVolume: Float(config.volume),
                startContinuousStatic: false,
                includeStaticClick: false,
                segment: nil
            )
        } else {
            fallbackToDemo(for: currentStation, playStatic: false)
        }
        updateNowPlayingInfo()
    }

    func seekEpisode(to seconds: TimeInterval) {
        guard hudTier == .onDemand, let ep = currentEpisode else { return }
        let clamped = max(0, min(seconds, max(1, episodeDuration > 0 ? episodeDuration : ep.duration)))
        episodeElapsed = clamped
        let cm = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
        updateNowPlayingInfo()
    }

    func skipEpisode(by delta: TimeInterval) {
        seekEpisode(to: episodeElapsed + delta)
    }

    func livePreviewSubtitle(for station: RadioStation) -> String {
        let lib = libraries[station.id]
        let seg = BroadcastTimelineEngine.currentSegment(for: station, library: lib, cadence: config.resolvedCadence)
        return seg.artist.isEmpty ? seg.title : "\(seg.artist) — \(seg.title)"
    }

    func setSleepTimer(minutes: Int) {
        guard minutes > 0 else {
            cancelSleepTimer()
            return
        }
        sleepFadeTriggered = false
        sleepTimerRemainingSeconds = minutes * 60
    }

    func cancelSleepTimer() {
        sleepTimerRemainingSeconds = nil
        sleepFadeTriggered = false
        if isPlaying {
            cancelVolumeRamps()
            applyLiveVolume()
        }
    }

    @MainActor
    func promptCustomSleepTimer() {
        let zh = config.isChinese
        let alert = NSAlert()
        alert.messageText = zh ? "自定义定时关闭" : "Custom Sleep Timer"
        alert.informativeText = zh ? "请输入分钟数（1 – 480 分钟）" : "Enter minutes (1–480):"
        alert.alertStyle = .informational
        alert.addButton(withTitle: zh ? "确定" : "Set Timer")
        alert.addButton(withTitle: zh ? "取消" : "Cancel")

        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 160, height: 24))
        input.placeholderString = "30"
        if let rem = sleepTimerRemainingSeconds, rem > 0 {
            input.stringValue = "\(max(1, Int(ceil(Double(rem) / 60.0))))"
        }
        alert.accessoryView = input
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            let trimmed = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if let mins = Int(trimmed), (1...480).contains(mins) {
                setSleepTimer(minutes: mins)
            }
        }
    }

    // MARK: - Libraries & R2 / Custom Remote Mirror

    func rescanPacksAndRebuild(shouldAutoSyncRemote: Bool = false) {
        scanRevision &+= 1
        let revision = scanRevision
        let cfg = config
        Task.detached(priority: .utility) { [weak self] in
            let scan = MacLocalPackScanner.scanAll(config: cfg)
            await MainActor.run { [weak self] in
                guard let self, self.scanRevision == revision else { return }
                self.scanResult = scan
                self.localEpisodes = scan.podcasts
                self.rebuildLibraries()
                if shouldAutoSyncRemote && self.config.useCustomRemoteSource {
                    Task { await self.syncCustomRemoteSource() }
                }
            }
        }
    }

    func resolvedTrialURL(for url: URL?) -> URL? {
        guard let url else { return nil }
        let rawBase = config.trialSourceBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawBase.isEmpty else { return url }
        let cleanBase = rawBase.hasSuffix("/") ? String(rawBase.dropLast()) : rawBase
        let defaultBase = "https://audio.gtamusic.fun/stations"
        if cleanBase == defaultBase {
            return url
        }
        let filename = url.lastPathComponent
        guard !filename.isEmpty else { return url }
        return URL(string: "\(cleanBase)/\(filename)") ?? url
    }

    func resolvedCustomStreamURL(for station: RadioStation) -> URL? {
        let raw = config.remoteManifestOrBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, !raw.lowercased().hasSuffix(".json") else { return nil }
        let base = raw.hasSuffix("/") ? String(raw.dropLast()) : raw
        let gameID = station.gameID.isEmpty ? "vi" : station.gameID
        if gameID == "vi" {
            let path = base.hasSuffix("/stations") ? "\(base)/\(station.id).m4a" : "\(base)/stations/\(station.id).m4a"
            return URL(string: path)
        }
        let slug = station.id.split(separator: ":", maxSplits: 1).last.map(String.init) ?? station.id
        return URL(string: "\(base)/games/\(gameID)/\(slug).m4a")
    }

    func resolvedEpisodeStreamURL(_ episode: OnDemandEpisode) -> URL? {
        if config.useCustomRemoteSource {
            let raw = config.remoteManifestOrBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if !raw.isEmpty && !raw.lowercased().hasSuffix(".json") {
                let base = raw.hasSuffix("/") ? String(raw.dropLast()) : raw
                let path = base.hasSuffix("/podcasts") ? "\(base)/\(episode.id).m4a" : "\(base)/podcasts/\(episode.id).m4a"
                if let u = URL(string: path) {
                    return u
                }
            }
        }
        if config.useGTAMusicFunSource {
            return resolvedTrialURL(for: episode.remoteURL ?? episode.fallbackRemoteURL)
        }
        return episode.remoteURL
    }

    func rebuildLibraries() {
        var nextLibs: [String: StationAudioLibrary] = [:]
        for st in RadioCatalog.shared.allPlayableStations {
            // 1. Local folder pack priority
            if let localLib = scanResult.libraries[st.id], !localLib.isEmpty {
                nextLibs[st.id] = localLib
                continue
            }
            // 2. Offline cached single recording
            if let cachedURL = MacLocalPackScanner.cachedAudioURL(forStationID: st.id) {
                let clip = AudioClip(
                    id: "cached-\(st.id)",
                    title: st.name,
                    artist: st.hosts,
                    kind: st.isTalk ? .talk : .music,
                    duration: st.duration,
                    localURL: cachedURL,
                    remoteURL: nil,
                    relativePath: "\(st.id).m4a",
                    byteSize: 0
                )
                nextLibs[st.id] = StationAudioLibrary(stationId: st.id, continuous: clip, sourceStatus: .cachedOffline)
                continue
            }
            // 3. Custom Remote manifest library or static base URL
            if config.useCustomRemoteSource {
                if let remoteLib = remoteLibraries[st.id], !remoteLib.isEmpty {
                    nextLibs[st.id] = remoteLib
                    continue
                }
                if let customURL = resolvedCustomStreamURL(for: st) {
                    let clip = AudioClip(
                        id: "custom-\(st.id)",
                        title: st.name,
                        artist: st.hosts,
                        kind: st.isTalk ? .talk : .music,
                        duration: st.duration,
                        localURL: nil,
                        remoteURL: customURL,
                        relativePath: "\(st.id).m4a",
                        byteSize: 0
                    )
                    nextLibs[st.id] = StationAudioLibrary(stationId: st.id, continuous: clip, sourceStatus: .remoteStream)
                    continue
                }
            }
            // 4. Built-in editable gtamusic.fun trial source
            if config.useGTAMusicFunSource, let rawURL = st.defaultStreamURL ?? st.fallbackStreamURL,
               let url = resolvedTrialURL(for: rawURL) {
                let clip = AudioClip(
                    id: "trial-\(st.id)",
                    title: st.name,
                    artist: st.hosts,
                    kind: st.isTalk ? .talk : .music,
                    duration: st.duration,
                    localURL: nil,
                    remoteURL: url,
                    relativePath: "\(st.id).m4a",
                    byteSize: 0
                )
                nextLibs[st.id] = StationAudioLibrary(stationId: st.id, continuous: clip, sourceStatus: .remoteStream)
            }
        }
        libraries = nextLibs
        onRequestStateSync?()
    }

    func stationStatusLabel(for station: RadioStation) -> String {
        let lib = libraries[station.id]
        let zh = config.isChinese
        switch lib?.sourceStatus {
        case .localFiles: return zh ? "本地" : "Local"
        case .cachedOffline: return zh ? "缓存" : "Cached"
        case .remoteStream: return zh ? "在线" : "Stream"
        default: return zh ? "演示" : "Demo"
        }
    }

    func isStationCachedOffline(_ stationID: String) -> Bool {
        MacLocalPackScanner.cachedAudioURL(forStationID: stationID) != nil
    }

    func cacheStationOffline(_ station: RadioStation) {
        guard !downloadingStations.contains(station.id) else { return }
        downloadingStations.insert(station.id)
        let preferred: URL? = config.useCustomRemoteSource
            ? resolvedCustomStreamURL(for: station)
            : resolvedTrialURL(for: station.defaultStreamURL ?? station.fallbackStreamURL)
        Task {
            _ = await MacLocalPackScanner.downloadStationOffline(station: station, preferredURL: preferred)
            downloadingStations.remove(station.id)
            rescanPacksAndRebuild(shouldAutoSyncRemote: false)
        }
    }

    func clearOfflineCache(stationID: String?) {
        MacLocalPackScanner.clearCache(stationID: stationID)
        rescanPacksAndRebuild(shouldAutoSyncRemote: false)
    }

    func syncCustomRemoteSource() async {
        guard config.useCustomRemoteSource else { return }
        sourceRevision &+= 1
        let revision = sourceRevision
        let raw = config.remoteManifestOrBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, let url = URL(string: raw) else { return }
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let manifest = try? JSONDecoder().decode(AudioManifest.self, from: data) else { return }

        guard revision == sourceRevision, config.useCustomRemoteSource, !Task.isCancelled else { return }
        let manifestBase = url.deletingLastPathComponent()
        let baseURL = manifest.baseURL.flatMap(URL.init(string:)) ?? manifestBase

        func clipURL(_ path: String) -> URL? {
            if let u = URL(string: path), u.scheme != nil { return u }
            return URL(string: path, relativeTo: baseURL)?.absoluteURL
        }

        var nextRemote: [String: StationAudioLibrary] = [:]
        for st in manifest.stations {
            var lib = StationAudioLibrary(stationId: st.id, sourceStatus: .remoteStream)
            if let c = st.continuous, let u = clipURL(c.path) {
                lib.continuous = AudioClip(id: c.id ?? st.id, title: c.title, artist: c.artist ?? "", kind: .music, duration: c.duration, localURL: nil, remoteURL: u, relativePath: c.path, byteSize: c.byteSize ?? 0)
            }
            for (arr, kind) in [(st.tracks, BroadcastSegmentKind.music), (st.dj, .dj), (st.ads, .ad), (st.idents, .ident), (st.news, .news)] {
                for c in arr ?? [] {
                    guard let u = clipURL(c.path) else { continue }
                    let clip = AudioClip(id: c.id ?? c.path, title: c.title, artist: c.artist ?? "", kind: kind, duration: c.duration, localURL: nil, remoteURL: u, relativePath: c.path, byteSize: c.byteSize ?? 0)
                    switch kind {
                    case .music, .talk: lib.tracks.append(clip)
                    case .dj: lib.djClips.append(clip)
                    case .ad: lib.ads.append(clip)
                    case .ident: lib.idents.append(clip)
                    case .news: lib.news.append(clip)
                    case .demo, .off: break
                    }
                }
            }
            nextRemote[st.id] = lib
        }
        remoteLibraries = nextRemote
        rebuildLibraries()
        if isPlaying && hudTier != .onDemand {
            tuneToStation(currentStation, playStatic: false)
        }
    }

    // MARK: - AVPlayer Internals & Failover

    private func playAVURL(
        _ url: URL,
        startOffset: TimeInterval,
        duration: TimeInterval,
        isLooping: Bool,
        initialVolume: Float,
        startContinuousStatic: Bool,
        includeStaticClick: Bool,
        segment: ResolvedBroadcastSegment?
    ) {
        tuningTimeoutTask?.cancel()
        tuningTimeoutTask = nil
        overlayDuckTriggerTask?.cancel()
        overlayDuckTriggerTask = nil
        cancelVolumeRamp(for: player)
        cleanupPrimaryObservers()

        activePlayingURL = url
        let isLocalFile = url.isFileURL
        let item = AVPlayerItem(url: url)
        if !isLocalFile {
            item.preferredForwardBufferDuration = 4.0
        }
        AudioLevelingTapFactory.attachLevelingMix(to: item, kind: segment?.kind ?? .music)

        let resolvedOffset = BroadcastTimelineEngine.catchUp(start: startOffset, elapsedMs: 0, duration: max(1, duration), loop: isLooping)
        isBuffering = !isLocalFile
        player.volume = initialVolume
        player.automaticallyWaitsToMinimizeStalling = false
        player.replaceCurrentItem(with: item)

        if startContinuousStatic {
            staticNoise.startContinuousTuningStatic(includeClick: includeStaticClick)
        }

        tuningTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            guard !Task.isCancelled else { return }
            self?.handleTuningTimeout(expectedURL: url)
        }

        attachPrimaryObservers(for: item, segment: segment, expectedURL: url, initialSeekOffset: resolvedOffset)
    }

    private func attachPrimaryObservers(
        for item: AVPlayerItem,
        segment: ResolvedBroadcastSegment?,
        expectedURL: URL,
        initialSeekOffset: TimeInterval = 0
    ) {
        if let segment {
            attachPrimaryPeriodicObserver(for: item, segment: segment)
        }

        var didHandleReady = false
        primaryItemObserver = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            Task { @MainActor [weak self] in
                guard let self, self.isPlaying, self.player.currentItem === item else { return }
                switch item.status {
                case .readyToPlay:
                    guard !didHandleReady else { return }
                    didHandleReady = true
                    if initialSeekOffset > 1.5 {
                        let cmTarget = CMTime(seconds: initialSeekOffset, preferredTimescale: 600)
                        let tol = expectedURL.isFileURL
                            ? CMTime(seconds: 0.25, preferredTimescale: 600)
                            : CMTime(seconds: 1.0, preferredTimescale: 600)
                        item.seek(to: cmTarget, toleranceBefore: tol, toleranceAfter: tol) { [weak self] _ in
                            Task { @MainActor [weak self] in
                                guard let self, self.isPlaying, self.player.currentItem === item else { return }
                                self.player.play()
                                self.confirmPrimaryPlaybackStarted()
                            }
                        }
                    } else {
                        self.player.play()
                        self.confirmPrimaryPlaybackStarted()
                    }
                case .failed:
                    self.fallbackAfterNetworkFailure(failedURL: expectedURL)
                default:
                    break
                }
            }
        }

        endOfItemObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isPlaying, self.player.currentItem === item else { return }
                if self.hudTier == .onDemand {
                    self.stepActive(delta: 1)
                } else if segment?.isContinuousRecording == true {
                    let nextOffset = BroadcastTimelineEngine.liveOffset(duration: max(1, segment?.segmentDuration ?? 1800))
                    self.player.seek(to: CMTime(seconds: nextOffset, preferredTimescale: 600))
                    self.player.play()
                } else {
                    self.advanceFromPrimaryEnd()
                }
            }
        }

        failedToEndObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.player.currentItem === item else { return }
                self.fallbackAfterNetworkFailure(failedURL: expectedURL)
            }
        }
    }

    private func bindTimeControlObserver() {
        timeControlObserver = player.observe(\.timeControlStatus, options: [.new]) { [weak self] p, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if p.timeControlStatus == .playing {
                    self.confirmPrimaryPlaybackStarted()
                }
            }
        }
    }

    private func confirmPrimaryPlaybackStarted() {
        guard isPlaying else { return }
        tuningTimeoutTask?.cancel()
        tuningTimeoutTask = nil
        if isBuffering {
            isBuffering = false
            staticNoise.stopTuningStatic(fadeOutDuration: 0.25)
        }
        demoSynth.stop()
    }

    private func handleTuningTimeout(expectedURL: URL) {
        guard isPlaying, activePlayingURL == expectedURL else { return }
        if player.timeControlStatus != .playing {
            fallbackAfterNetworkFailure(failedURL: expectedURL)
        }
    }

    private func fallbackAfterNetworkFailure(failedURL: URL) {
        guard isPlaying, activePlayingURL == failedURL else { return }
        tuningTimeoutTask?.cancel()
        tuningTimeoutTask = nil
        cleanupPrimaryObservers()

        if failedURL.isFileURL,
           failedURL.standardizedFileURL.path.hasPrefix(MacConfigStore.cacheDir.standardizedFileURL.path + "/") {
            try? FileManager.default.removeItem(at: failedURL)
            rescanPacksAndRebuild(shouldAutoSyncRemote: false)
            if hudTier != .onDemand,
               let onlineURL = resolvedTrialURL(for: currentStation.defaultStreamURL ?? currentStation.fallbackStreamURL) {
                let seg = activeSegment ?? BroadcastTimelineEngine.currentSegment(for: currentStation, library: libraries[currentStation.id], cadence: config.resolvedCadence)
                playAVURL(onlineURL, startOffset: seg.offsetInSegment, duration: seg.segmentDuration, isLooping: seg.isContinuousRecording, initialVolume: Float(config.volume), startContinuousStatic: config.staticSFXEnabled, includeStaticClick: false, segment: seg)
                return
            }
        }

        if hudTier == .onDemand,
           let ep = currentEpisode,
           let backup = ep.fallbackRemoteURL,
           failedURL != backup {
            playAVURL(backup, startOffset: episodeElapsed, duration: ep.duration, isLooping: false, initialVolume: Float(config.volume), startContinuousStatic: false, includeStaticClick: false, segment: nil)
            return
        }

        if hudTier != .onDemand,
           let backup = currentStation.fallbackStreamURL,
           failedURL != backup {
            let seg = activeSegment ?? BroadcastTimelineEngine.currentSegment(for: currentStation, library: libraries[currentStation.id], cadence: config.resolvedCadence)
            playAVURL(backup, startOffset: seg.offsetInSegment, duration: seg.segmentDuration, isLooping: seg.isContinuousRecording, initialVolume: Float(config.volume), startContinuousStatic: config.staticSFXEnabled, includeStaticClick: false, segment: seg)
            return
        }

        fallbackToDemo(for: currentStation, playStatic: false)
    }

    private func attachPrimaryPeriodicObserver(for item: AVPlayerItem, segment: ResolvedBroadcastSegment) {
        guard config.djVoiceOverMixEnabled, !segment.isContinuousRecording else { return }
        periodicTimeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self, self.isPlaying, self.player.currentItem === item, !self.overlapTriggeredForCurrentSegment else { return }
                let lib = self.libraries[self.currentStation.id]
                guard let nextSeg = BroadcastTimelineEngine.nextSegment(for: self.currentStation, library: lib, cadence: self.config.resolvedCadence),
                      let cue = BroadcastTimelineEngine.mixCue(current: segment, next: nextSeg) else { return }
                let itemDur = CMTimeGetSeconds(item.duration)
                let dur = (itemDur.isFinite && itemDur > 1) ? itemDur : segment.segmentDuration
                let rem = dur - CMTimeGetSeconds(time)
                if rem > 0.2 && rem <= cue.triggerBeforeEndSeconds {
                    self.overlapTriggeredForCurrentSegment = true
                    self.startOverlayDeck(nextSegment: nextSeg, cue: cue)
                }
            }
        }
    }

    private func startOverlayDeck(nextSegment: ResolvedBroadcastSegment, cue: RadioMixCue) {
        guard let clip = nextSegment.clip, let url = clip.localURL ?? clip.remoteURL else { return }
        cleanupOverlayObservers()
        activeOverlaySegment = nextSegment

        let item = AVPlayerItem(url: url)
        AudioLevelingTapFactory.attachLevelingMix(to: item, kind: nextSegment.kind)
        djOverlayPlayer.replaceCurrentItem(with: item)

        let master = Float(config.volume)
        switch cue.style {
        case .songIntoDJVoiceOver:
            isPrimaryPlayingMusicBedForOverlay = true
            rampVolume(of: player, to: master * cue.duckVolume, duration: cue.fadeDuration)
            djOverlayPlayer.volume = master
            djOverlayPlayer.play()
        case .djIntroIntoSong:
            djOverlayPlayer.volume = master * 0.42
            djOverlayPlayer.play()
            rampVolume(of: djOverlayPlayer, to: master * 0.72, duration: cue.fadeDuration)
        case .musicCrossfade:
            djOverlayPlayer.volume = 0.0
            djOverlayPlayer.play()
            rampVolume(of: player, to: 0.0, duration: cue.fadeDuration)
            rampVolume(of: djOverlayPlayer, to: master, duration: cue.fadeDuration)
        }

        overlayEndObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isPlaying, self.djOverlayPlayer.currentItem === item else { return }
                self.isPrimaryPlayingMusicBedForOverlay = false
                self.rampVolume(of: self.player, to: Float(self.config.volume), duration: 0.45)
                self.cleanupOverlayObservers()
            }
        }
    }

    private func advanceFromPrimaryEnd() {
        let lib = libraries[currentStation.id]
        if let overlaySeg = activeOverlaySegment, djOverlayPlayer.currentItem != nil {
            activeOverlaySegment = nil
            activeSegment = overlaySeg
            activeScheduleIndex = overlaySeg.scheduleIndex
            overlapTriggeredForCurrentSegment = false
            isPrimaryPlayingMusicBedForOverlay = false
            currentTrackTitle = overlaySeg.title
            currentArtist = overlaySeg.artist
            currentSegmentKind = overlaySeg.kind
            let transferred = djOverlayPlayer.currentItem
            cleanupOverlayObservers()
            djOverlayPlayer.replaceCurrentItem(with: nil)
            cleanupPrimaryObservers()
            if let transferred, let url = overlaySeg.clip?.localURL ?? overlaySeg.clip?.remoteURL {
                activePlayingURL = url
                player.replaceCurrentItem(with: transferred)
                rampVolume(of: player, to: Float(config.volume), duration: 0.4)
                player.play()
                attachPrimaryObservers(for: transferred, segment: overlaySeg, expectedURL: url)
                updateNowPlayingInfo()
                return
            }
        }

        if let nextIdx = activeScheduleIndex.map({ $0 + 1 }),
           let nextSeg = BroadcastTimelineEngine.segment(for: currentStation, library: lib, cadence: config.resolvedCadence, atIndex: nextIdx) {
            startLiveSegment(nextSeg, playStatic: false, initialVolume: Float(config.volume))
        } else {
            let seg = BroadcastTimelineEngine.currentSegment(for: currentStation, library: lib, cadence: config.resolvedCadence)
            startLiveSegment(seg, playStatic: false, initialVolume: Float(config.volume))
        }
    }

    private func rampVolume(of targetPlayer: AVPlayer, to targetVolume: Float, duration: TimeInterval) {
        cancelVolumeRamp(for: targetPlayer)
        let startVol = targetPlayer.volume
        guard duration > 0.04 else {
            targetPlayer.volume = targetVolume
            return
        }
        let steps = max(4, Int(duration / 0.05))
        var step = 0
        let key = ObjectIdentifier(targetPlayer)
        let timer = Timer.scheduledTimer(withTimeInterval: duration / Double(steps), repeats: true) { [weak self, weak targetPlayer] t in
            guard let self, let tp = targetPlayer else { t.invalidate(); return }
            step += 1
            let frac = min(1.0, Float(step) / Float(steps))
            tp.volume = startVol + (targetVolume - startVol) * frac
            if step >= steps {
                t.invalidate()
                MainActor.assumeIsolated {
                    self.volumeRampTimers[key] = nil
                }
            }
        }
        volumeRampTimers[key] = timer
    }

    private func cancelVolumeRamp(for targetPlayer: AVPlayer) {
        let key = ObjectIdentifier(targetPlayer)
        volumeRampTimers[key]?.invalidate()
        volumeRampTimers.removeValue(forKey: key)
    }

    private func cancelVolumeRamps() {
        for t in volumeRampTimers.values { t.invalidate() }
        volumeRampTimers.removeAll()
    }

    private func cleanupPrimaryObservers() {
        primaryItemObserver?.invalidate()
        primaryItemObserver = nil
        if let obs = periodicTimeObserver {
            player.removeTimeObserver(obs)
            periodicTimeObserver = nil
        }
        if let e = endOfItemObserver { NotificationCenter.default.removeObserver(e); endOfItemObserver = nil }
        if let f = failedToEndObserver { NotificationCenter.default.removeObserver(f); failedToEndObserver = nil }
        if let s = stalledObserver { NotificationCenter.default.removeObserver(s); stalledObserver = nil }
    }

    private func cleanupOverlayObservers() {
        if let e = overlayEndObserver { NotificationCenter.default.removeObserver(e); overlayEndObserver = nil }
        if let f = overlayFailedToEndObserver { NotificationCenter.default.removeObserver(f); overlayFailedToEndObserver = nil }
        overlayItemObserver = nil
    }

    private func stopDualDeckOverlayAndTimers() {
        resolvingTask?.cancel()
        resolvingTask = nil
        overlayDuckTriggerTask?.cancel()
        overlayDuckTriggerTask = nil
        cancelVolumeRamps()
        isPrimaryPlayingMusicBedForOverlay = false
        activeOverlaySegment = nil
        cleanupOverlayObservers()
        djOverlayPlayer.pause()
        djOverlayPlayer.replaceCurrentItem(with: nil)
    }

    private func startTimelineTicker() {
        timelineTimer?.invalidate()
        let timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tickTimeline()
            }
        }
        timer.tolerance = 0.2
        timelineTimer = timer
    }

    private func tickTimeline() {
        tickSleepTimer()
        guard isPlaying else { return }

        if hudTier == .onDemand, let ep = currentEpisode {
            if player.currentItem != nil {
                let cur = CMTimeGetSeconds(player.currentTime())
                if cur.isFinite && cur >= 0 { episodeElapsed = cur }
                if let durItem = player.currentItem?.duration {
                    let d = CMTimeGetSeconds(durItem)
                    if d.isFinite && d > 1 { episodeDuration = d }
                }
            } else {
                episodeElapsed = min(ep.duration, episodeElapsed + 1)
            }
            return
        }

        if isCustomStationControllable {
            if let item = player.currentItem {
                let cur = CMTimeGetSeconds(player.currentTime())
                if cur.isFinite && cur >= 0 { customTrackElapsed = cur }
                let d = CMTimeGetSeconds(item.duration)
                if d.isFinite && d > 1 { customTrackDuration = d }
            }
            return
        }

        let lib = libraries[currentStation.id]
        let latest: ResolvedBroadcastSegment = {
            if let seg = activeSegment, !seg.isContinuousRecording { return seg }
            return BroadcastTimelineEngine.currentSegment(for: currentStation, library: lib, cadence: config.resolvedCadence)
        }()
        if latest.title != currentTrackTitle || latest.artist != currentArtist || latest.kind != currentSegmentKind {
            currentTrackTitle = latest.title
            currentArtist = latest.artist
            currentAlbum = latest.album
            currentYear = latest.year
            currentTrackArtwork = Self.resolveClipArtwork(latest.clip)
            currentSegmentKind = latest.kind
            updateNowPlayingInfo()
        }
    }

    private func tickSleepTimer() {
        guard let rem = sleepTimerRemainingSeconds else { return }
        let next = rem - 1
        if next <= 0 {
            sleepTimerRemainingSeconds = nil
            sleepFadeTriggered = false
            if isPlaying { turnRadioOff() }
            return
        }
        sleepTimerRemainingSeconds = next
        if next <= 3 && !sleepFadeTriggered {
            sleepFadeTriggered = true
            if isPlaying {
                rampVolume(of: player, to: 0.0, duration: Double(next))
            }
        }
    }

    private func refreshMetadataPreviewOnly() {
        let lib = libraries[currentStation.id]
        let seg = BroadcastTimelineEngine.currentSegment(for: currentStation, library: lib, cadence: config.resolvedCadence)
        currentTrackTitle = seg.title
        currentArtist = seg.artist
        currentAlbum = seg.album
        currentYear = seg.year
        currentTrackArtwork = Self.resolveClipArtwork(seg.clip)
        isCustomStationControllable = currentStation.isCustomStation && !seg.isContinuousRecording && seg.totalTracks > 0
        customTrackElapsed = seg.offsetInSegment
        customTrackDuration = seg.segmentDuration
        customTrackIndex = (seg.scheduleIndex ?? 0) + 1
        customTrackCount = seg.totalTracks
        currentSegmentKind = seg.kind
    }

    // MARK: - macOS Media Keys & Control Center Now Playing

    private func configureRemoteCommands() {
        let rc = MPRemoteCommandCenter.shared()
        rc.skipForwardCommand.isEnabled = false
        rc.skipBackwardCommand.isEnabled = false
        rc.playCommand.isEnabled = true
        rc.pauseCommand.isEnabled = true
        rc.togglePlayPauseCommand.isEnabled = true
        rc.nextTrackCommand.isEnabled = true
        rc.previousTrackCommand.isEnabled = true

        rc.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if !self.isPlaying { self.togglePlayPause() }
            }
            return .success
        }
        rc.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.isPlaying { self.togglePlayPause() }
            }
            return .success
        }
        rc.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        rc.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.hudTier != .onDemand && self.isCustomStationControllable {
                    self.stepCustomTrack(delta: 1)
                } else {
                    self.stepActive(delta: 1)
                }
            }
            return .success
        }
        rc.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.hudTier != .onDemand && self.isCustomStationControllable {
                    self.stepCustomTrack(delta: -1)
                } else {
                    self.stepActive(delta: -1)
                }
            }
            return .success
        }
    }

    private func updateNowPlayingInfo() {
        let center = MPNowPlayingInfoCenter.default()
        center.playbackState = isPlaying ? .playing : .paused

        var info: [String: Any] = [
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]

        if hudTier == .onDemand, let ep = currentEpisode {
            info[MPMediaItemPropertyTitle] = ep.title
            info[MPMediaItemPropertyArtist] = "\(ep.showName) • \(ep.host)"
            info[MPMediaItemPropertyAlbumTitle] = "Vice Radio • \(ep.showName)"
            info[MPMediaItemPropertyPlaybackDuration] = episodeDuration > 1 ? episodeDuration : ep.duration
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = episodeElapsed
            info[MPNowPlayingInfoPropertyIsLiveStream] = false
            if let art = MacLogoCache.shared.nowPlayingArtwork(forEpisode: ep) {
                info[MPMediaItemPropertyArtwork] = art
            }
        } else {
            info[MPMediaItemPropertyTitle] = currentTrackTitle
            info[MPMediaItemPropertyArtist] = isRadioMuted
                ? "Leonida Radio"
                : "\(currentStation.name) (\(currentStation.frequency)) • \(currentArtist)"
            info[MPMediaItemPropertyAlbumTitle] = isRadioMuted
                ? "Vice Radio"
                : (currentAlbum.isEmpty ? currentStation.name : "\(currentAlbum) • \(currentStation.name)")
            if isCustomStationControllable {
                info[MPNowPlayingInfoPropertyIsLiveStream] = false
                info[MPMediaItemPropertyPlaybackDuration] = max(1, customTrackDuration)
                info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = customTrackElapsed
            } else {
                info[MPNowPlayingInfoPropertyIsLiveStream] = true
            }
            if let trkArt = currentTrackArtwork {
                info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: trkArt.size) { _ in trkArt }
            } else if let art = MacLogoCache.shared.nowPlayingArtwork(for: currentStation) {
                info[MPMediaItemPropertyArtwork] = art
            }
        }
        center.nowPlayingInfo = info
    }

    private static func resolveClipArtwork(_ clip: AudioClip?) -> NSImage? {
        guard let clip else { return nil }
        if let d = clip.embeddedArtworkData, !d.isEmpty, let img = NSImage(data: d) {
            return img
        }
        if let url = clip.artworkURL {
            return MacLogoCache.shared.imageFromFilePath(url.path)
        }
        return nil
    }
}
