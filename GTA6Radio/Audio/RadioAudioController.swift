import AVFoundation
import Combine
import Foundation
import MediaPlayer
import UIKit

extension Notification.Name {
    static let gta6RadioStateDidChange = Notification.Name("gta6RadioStateDidChange")
}

@MainActor
final class RadioAudioController: ObservableObject {
    static let shared = RadioAudioController()

    // MARK: - Playback & UI State
    @Published private(set) var currentGame: GTAGame = RadioCatalog.shared.defaultGame
    @Published private(set) var currentStation: RadioStation = RadioCatalog.shared.defaultGame.stations.first ?? .radioOff
    @Published private(set) var lastPlayableStationID: String = RadioCatalog.shared.defaultGame.stations.first?.id ?? "flash-fm"
    @Published private(set) var isPlaying: Bool = false
    @Published private(set) var isBuffering: Bool = false

    @Published private(set) var currentTrackTitle: String = LocalizationManager.t("点击播放开始调频", "Press Play to Tune")
    @Published private(set) var currentArtist: String = ""
    @Published private(set) var currentAlbum: String = ""
    @Published private(set) var currentYear: String = ""
    @Published private(set) var currentTrackArtworkImage: UIImage?
    @Published private(set) var isCustomStationControllable: Bool = false
    @Published private(set) var isCustomPaused: Bool = false
    @Published private(set) var customTrackElapsed: TimeInterval = 0
    @Published private(set) var customTrackDuration: TimeInterval = 0
    @Published private(set) var customTrackIndex: Int = 0
    @Published private(set) var customTrackCount: Int = 0
    @Published private(set) var currentSegmentKind: BroadcastSegmentKind = .off
    @Published private(set) var currentSourceStatus: StationSourceStatus = .builtInDemo

    var games: [GTAGame] {
        catalog.games
    }

    var isRadioMuted: Bool {
        !isPlaying || currentStation.isRadioOff
    }

    var hasPausedMedia: Bool {
        isCustomPaused || (!isPlaying && activeTier == .onDemand && currentEpisode != nil && currentSegmentKind != .off)
    }

    // Only a change of playback source may change the media controls and timeline.
    @Published private(set) var activeTier: RadioTier = .liveRadio {
        didSet {
            if oldValue != activeTier {
                HapticManager.shared.heavySwitch()
                NotificationCenter.default.post(name: .gta6RadioStateDidChange, object: nil)
            }
        }
    }

    @Published var displayMode: RadioDisplayMode {
        didSet { UserDefaults.standard.set(displayMode.rawValue, forKey: "gta6.displayMode") }
    }

    @Published var djCadence: DJCadence {
        didSet {
            UserDefaults.standard.set(djCadence.rawValue, forKey: "gta6.djCadence")
            if isPlaying && activeTier == .liveRadio && !currentStation.isRadioOff {
                tuneToStation(currentStation, playStatic: false)
            }
        }
    }

    @Published var steeringWheelMode: SteeringWheelMode {
        didSet { UserDefaults.standard.set(steeringWheelMode.rawValue, forKey: "gta6.steeringWheelMode") }
    }

    @Published var staticSFXEnabled: Bool {
        didSet { UserDefaults.standard.set(staticSFXEnabled, forKey: "gta6.staticSFXEnabled") }
    }

    @Published var djVoiceOverMixEnabled: Bool {
        didSet { UserDefaults.standard.set(djVoiceOverMixEnabled, forKey: "gta6.djVoiceOverMixEnabled") }
    }

    @Published var showBackdropSlideshow: Bool {
        didSet { UserDefaults.standard.set(showBackdropSlideshow, forKey: "gta6.showBackdropSlideshow") }
    }

    @Published var autoVolumeLevelingEnabled: Bool {
        didSet {
            UserDefaults.standard.set(autoVolumeLevelingEnabled, forKey: "gta6.autoVolumeLevelingEnabled")
            AudioLevelingSettings.shared.isEnabled = autoVolumeLevelingEnabled
        }
    }

    @Published var isScrubbingSelector: Bool = false
    @Published var staticFlashCounter: Int = 0

    @Published private(set) var favoriteStationIDs: Set<String> {
        didSet {
            UserDefaults.standard.set(Array(favoriteStationIDs), forKey: "gta6.favorites")
            NotificationCenter.default.post(name: .gta6RadioStateDidChange, object: nil)
        }
    }

    // On-Demand & Sleep Timer state
    @Published private(set) var currentEpisode: OnDemandEpisode?
    @Published private(set) var episodeElapsed: TimeInterval = 0
    @Published private(set) var episodeDuration: TimeInterval = 0
    @Published private(set) var sleepTimerRemainingSeconds: Int? = nil

    var isSleepTimerActive: Bool {
        sleepTimerRemainingSeconds != nil
    }

    var sleepTimerFormattedRemaining: String {
        guard let total = sleepTimerRemainingSeconds, total > 0 else { return "00:00" }
        return Self.formatSleepCountdown(seconds: total)
    }

    nonisolated static func formatSleepCountdown(seconds: Int) -> String {
        let clamped = max(0, seconds)
        let h = clamped / 3600
        let m = (clamped % 3600) / 60
        let s = clamped % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    // MARK: - Audio Internals
    private var player = AVPlayer()
    private var djOverlayPlayer = AVPlayer()
    private let staticNoise = StaticNoiseGenerator()
    private let demoSynth = ProceduralDemoSynth()
    private let libraryManager = RadioLibraryManager.shared
    private let catalog = RadioCatalog.shared

    private var playerItemObserver: NSKeyValueObservation?
    private var timeControlObserver: NSKeyValueObservation?
    private var overlayItemObserver: NSKeyValueObservation?
    private var periodicTimeObserver: Any?
    private var overlayTimeObserver: Any?
    private var endOfItemObserver: NSObjectProtocol?
    private var failedToEndObserver: NSObjectProtocol?
    private var stalledObserver: NSObjectProtocol?
    private var overlayEndObserver: NSObjectProtocol?
    private var overlayFailedToEndObserver: NSObjectProtocol?
    private var timelineTimer: Timer?
    private var libraryCancellable: AnyCancellable?
    private var tuningTimeoutTask: Task<Void, Never>?
    private var autoCacheTriggerTask: Task<Void, Never>?
    private var stallWatchdogTask: Task<Void, Never>?
    private var volumeRampTimers: [ObjectIdentifier: Timer] = [:]
    private var activeSegment: ResolvedBroadcastSegment?
    private var activeScheduleIndex: Int?
    private var overlapTriggeredForCurrentSegment: Bool = false
    private var activeOverlaySegment: ResolvedBroadcastSegment?
    private var isPrimaryPlayingMusicBedForOverlay: Bool = false
    private var overlayDuckTriggerTask: Task<Void, Never>?
    private var activePlayingURL: URL?
    private var prewarmedAsset: AVURLAsset?
    private var preloadedNextSegment: ResolvedBroadcastSegment?
    private var currentClipStartedAt: Date = Date()
    private var consecutivePrimaryFailures: Int = 0
    private var sleepFadeTriggered: Bool = false
    private var isAudioSessionActive = false
    private var audioSessionActivation: Task<Void, Never>?

    private init() {
        let defaults = UserDefaults.standard
        let savedDisplay = defaults.string(forKey: "gta6.displayMode").flatMap(RadioDisplayMode.init(rawValue:))
        self.displayMode = savedDisplay ?? .gta6Carousel

        let savedCadence = defaults.string(forKey: "gta6.djCadence").flatMap(DJCadence.init(rawValue:))
        self.djCadence = savedCadence ?? .authentic

        let savedWheel = defaults.string(forKey: "gta6.steeringWheelMode").flatMap(SteeringWheelMode.init(rawValue:))
        self.steeringWheelMode = savedWheel ?? .switchStation

        self.staticSFXEnabled = defaults.object(forKey: "gta6.staticSFXEnabled") as? Bool ?? true
        self.djVoiceOverMixEnabled = defaults.object(forKey: "gta6.djVoiceOverMixEnabled") as? Bool ?? true
        self.showBackdropSlideshow = defaults.object(forKey: "gta6.showBackdropSlideshow") as? Bool ?? true
        let savedAGC = defaults.object(forKey: "gta6.autoVolumeLevelingEnabled") as? Bool ?? true
        self.autoVolumeLevelingEnabled = savedAGC
        AudioLevelingSettings.shared.isEnabled = savedAGC

        let legacyDefaults = ["flash-fm", "vice-city-fm", "v-rock", "emotion-98-3"]
        var savedFavs = defaults.stringArray(forKey: "gta6.favorites") ?? []
        if !defaults.bool(forKey: "gta6.favoritesV2Cleaned") {
            let legacySet = Set(legacyDefaults)
            let savedSet = Set(savedFavs)
            if legacySet.isSubset(of: savedSet) {
                savedFavs = savedFavs.filter { !legacySet.contains($0) }
                defaults.set(savedFavs, forKey: "gta6.favorites")
            }
            defaults.set(true, forKey: "gta6.favoritesV2Cleaned")
        }
        self.favoriteStationIDs = Set(savedFavs)

        if let savedStationID = defaults.string(forKey: "gta6.lastStationID"),
           let restored = catalog.station(id: savedStationID),
           !restored.isRadioOff {
            self.currentStation = restored
            self.lastPlayableStationID = restored.id
        }

        for deck in [player, djOverlayPlayer] {
            deck.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
            deck.allowsExternalPlayback = true
            deck.automaticallyWaitsToMinimizeStalling = false
        }
        bindTimeControlObserver(to: player)

        configureAudioSession()
        configureRemoteCommands()
        refreshMetadataPreviewOnly()
        startTimelineTicker()

        libraryCancellable = libraryManager.$libraryRevision
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.preloadedNextSegment = nil
                self.prewarmedAsset = nil
                if let refreshedGame = self.catalog.game(id: self.currentGame.id) {
                    self.currentGame = refreshedGame
                } else {
                    self.currentGame = self.catalog.defaultGame
                }
                if let refreshedStation = self.catalog.station(id: self.currentStation.id) {
                    self.currentStation = refreshedStation
                } else if let fallbackStation = self.currentGame.stations.first {
                    self.currentStation = fallbackStation
                }
                self.objectWillChange.send()
                guard self.isPlaying,
                      self.activeTier == .liveRadio,
                      !self.currentStation.isRadioOff else {
                    if self.activeTier == .liveRadio && self.currentSegmentKind != .off {
                        self.refreshMetadataPreviewOnly()
                    }
                    return
                }
                let latestLibrary = self.libraryManager.library(for: self.currentStation.id)
                let latestStatus = latestLibrary?.sourceStatus ?? .builtInDemo
                let latestSegment = BroadcastTimelineEngine.currentSegment(
                    for: self.currentStation,
                    library: latestLibrary,
                    cadence: self.djCadence
                )
                // If background auto-cache just persisted a clip locally, do NOT interrupt an already-playing clip.
                let sameActiveClip: Bool = {
                    guard let activeClip = self.activeSegment?.clip, let latestClip = latestSegment.clip else {
                        return false
                    }
                    if activeClip.id == latestClip.id && activeClip.relativePath == latestClip.relativePath {
                        return true
                    }
                    if let activeURL = self.activePlayingURL,
                       !activeURL.isFileURL,
                       activeURL == latestClip.remoteURL {
                        return true
                    }
                    return false
                }()
                if sameActiveClip {
                    self.currentSourceStatus = latestStatus
                    return
                }

                let latestURL = latestSegment.clip.flatMap { $0.localURL ?? $0.remoteURL }
                if latestStatus != self.currentSourceStatus || latestURL != self.activePlayingURL {
                    self.tuneToStation(self.currentStation, playStatic: false)
                }
            }

        if ProcessInfo.processInfo.arguments.contains("--start-muted") {
            turnRadioOff()
        }
    }

    // MARK: - Public Controls

    func enterGame(_ game: GTAGame, autoPlay: Bool = true) {
        if autoPlay && (isPlaying || hasPausedMedia) && currentGame.id == game.id {
            if !game.hasOnDemand && activeTier == .onDemand {
                activeTier = .liveRadio
            }
            return
        }
        currentGame = game
        if !game.hasOnDemand && activeTier == .onDemand {
            activeTier = .liveRadio
        }
        let perGameKey = "gta.lastStation.\(game.id)"
        let savedID = UserDefaults.standard.string(forKey: perGameKey)
        let target = game.stations.first(where: { $0.id == savedID })
            ?? game.stations.first
            ?? .radioOff
        guard !target.isRadioOff else { return }

        if autoPlay {
            tuneToStation(target, playStatic: true)
        } else {
            currentStation = target
            lastPlayableStationID = target.id
            refreshMetadataPreviewOnly()
            updateNowPlayingInfo()
        }
    }

    func stepNextFromHome() {
        HapticManager.shared.detent()
        if activeTier == .onDemand {
            let list = allEpisodes()
            guard !list.isEmpty else { return }
            if let current = currentEpisode, let idx = list.firstIndex(where: { $0.id == current.id }) {
                playEpisode(list[(idx + 1) % list.count])
            } else {
                playEpisode(list[0])
            }
        } else if isCustomStationControllable {
            stepCustomTrack(delta: 1)
        } else {
            stepStation(delta: 1)
        }
    }

    func togglePlayPause() {
        if !isPlaying {
            resumePlayback(playStatic: true)
        } else if (activeTier == .onDemand && currentEpisode != nil) || isCustomStationControllable {
            pausePlayback()
        } else if activeTier == .liveRadio && player.currentItem == nil && djOverlayPlayer.currentItem == nil && currentSourceStatus != .builtInDemo {
            // Recover automatically if both decks became idle unexpectedly.
            tuneToStation(currentStation, playStatic: true)
        } else {
            turnRadioOff()
        }
    }

    private func resumePlayback(playStatic: Bool) {
        guard !isPlaying else { return }
        if hasPausedMedia, let item = player.currentItem, item.status != .failed {
            activateAudioSessionForPlayback()
            isCustomPaused = false
            isPlaying = true
            if let url = activePlayingURL, !url.isFileURL {
                isBuffering = true
                scheduleTuningTimeout(for: url)
            }
            player.playImmediately(atRate: 1.0)
            updateNowPlayingInfo()
            NotificationCenter.default.post(name: .gta6RadioStateDidChange, object: nil)
        } else if activeTier == .onDemand, let episode = currentEpisode {
            playEpisode(episode, startOffset: hasPausedMedia ? episodeElapsed : 0)
        } else {
            let target = currentStation.isRadioOff
                ? (currentGame.stations.first(where: { $0.id == lastPlayableStationID }) ?? currentGame.stations.first ?? .radioOff)
                : currentStation
            tuneToStation(target, playStatic: playStatic)
        }
    }

    func stepCustomTrack(delta: Int) {
        guard activeTier == .liveRadio, isCustomStationControllable, !currentStation.isRadioOff else { return }
        let library = libraryManager.library(for: currentStation.id)
        let baseIdx = activeScheduleIndex
            ?? BroadcastTimelineEngine.currentSegment(for: currentStation, library: library, cadence: djCadence).scheduleIndex
            ?? 0
        guard let nextSeg = BroadcastTimelineEngine.segment(
            for: currentStation,
            library: library,
            cadence: djCadence,
            atIndex: baseIdx + delta
        ) else { return }
        isCustomPaused = false
        HapticManager.shared.detent()
        startLiveSegment(nextSeg, library: library, playStatic: false, initialVolume: 1.0)
    }

    func seekCustomTrack(to seconds: TimeInterval) {
        guard activeTier == .liveRadio, isCustomStationControllable else { return }
        let maxDur = max(1.0, customTrackDuration)
        let clamped = max(0, min(seconds, maxDur))
        customTrackElapsed = clamped
        if player.currentItem != nil {
            let cm = CMTime(seconds: clamped, preferredTimescale: 600)
            player.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
        }
        updateNowPlayingInfo()
    }

    func setSleepTimer(minutes: Int) {
        HapticManager.shared.softTap()
        guard minutes > 0 else {
            cancelSleepTimer()
            return
        }
        sleepFadeTriggered = false
        sleepTimerRemainingSeconds = minutes * 60
        if isPlaying {
            player.volume = 1.0
        }
    }

    func cancelSleepTimer() {
        sleepFadeTriggered = false
        if sleepTimerRemainingSeconds != nil {
            sleepTimerRemainingSeconds = nil
        }
        cancelVolumeRamps()
        if isPlaying && djOverlayPlayer.timeControlStatus != .playing {
            player.volume = 1.0
        }
    }

    func turnRadioOff() {
        HapticManager.shared.heavySwitch()
        sleepFadeTriggered = false
        sleepTimerRemainingSeconds = nil
        stopAllAudio()
        if currentStation.isRadioOff {
            currentStation = currentGame.stations.first(where: { $0.id == lastPlayableStationID })
                ?? currentGame.stations.first
                ?? .radioOff
        } else {
            lastPlayableStationID = currentStation.id
        }
        isPlaying = false
        isCustomPaused = false
        currentTrackTitle = LocalizationManager.t("电台已关闭", "Radio Off")
        currentArtist = LocalizationManager.t("车内广播已静音", "Leonida Audio Muted")
        currentAlbum = ""
        currentYear = ""
        currentTrackArtworkImage = nil
        currentSegmentKind = .off
        currentSourceStatus = .builtInDemo
        updateNowPlayingInfo()
        NotificationCenter.default.post(name: .gta6RadioStateDidChange, object: nil)
    }

    func pausePlayback() {
        guard isPlaying else { return }
        isCustomPaused = activeTier == .liveRadio && isCustomStationControllable
        stallWatchdogTask?.cancel()
        stallWatchdogTask = nil
        tuningTimeoutTask?.cancel()
        tuningTimeoutTask = nil
        autoCacheTriggerTask?.cancel()
        autoCacheTriggerTask = nil
        cancelVolumeRamps()
        player.pause()
        djOverlayPlayer.pause()
        demoSynth.stop()
        staticNoise.stop()
        isPlaying = false
        isBuffering = false
        updateNowPlayingInfo()
        NotificationCenter.default.post(name: .gta6RadioStateDidChange, object: nil)
    }

    func selectStation(_ station: RadioStation) {
        if activeTier == .liveRadio && station.id == currentStation.id {
            togglePlayPause()
        } else {
            tuneToStation(station)
        }
    }

    func tuneToStation(_ station: RadioStation, playStatic: Bool = true) {
        if station.isRadioOff {
            turnRadioOff()
            return
        }

        activeTier = .liveRadio
        currentEpisode = nil
        activateAudioSessionForPlayback()
        stopDualDeckOverlayAndTimers()

        currentStation = station
        lastPlayableStationID = station.id
        UserDefaults.standard.set(station.id, forKey: "gta6.lastStationID")
        UserDefaults.standard.set(station.id, forKey: "gta.lastStation.\(station.gameID)")

        if playStatic {
            staticFlashCounter += 1
            HapticManager.shared.detent()
        }

        let library = libraryManager.library(for: station.id)
        var segment = BroadcastTimelineEngine.currentSegment(for: station, library: library, cadence: djCadence)
        if !segment.isContinuousRecording,
           (segment.segmentDuration - segment.offsetInSegment) < 3.5,
           let nextSeg = BroadcastTimelineEngine.nextSegment(for: station, library: library, cadence: djCadence) {
            segment = nextSeg
        }

        startLiveSegment(segment, library: library, playStatic: playStatic, initialVolume: 1.0)
    }

    private func startLiveSegment(
        _ segment: ResolvedBroadcastSegment,
        library: StationAudioLibrary?,
        playStatic: Bool,
        initialVolume: Float
    ) {
        activeSegment = segment
        activeScheduleIndex = segment.scheduleIndex
        overlapTriggeredForCurrentSegment = false
        isCustomPaused = false
        currentTrackTitle = segment.title
        currentArtist = segment.artist
        currentAlbum = segment.album
        currentYear = segment.year
        currentTrackArtworkImage = Self.resolveClipArtworkImage(segment.clip)
        isCustomStationControllable = currentStation.isCustomStation && !segment.isContinuousRecording && segment.totalTracks > 0
        customTrackElapsed = segment.offsetInSegment
        customTrackDuration = segment.segmentDuration
        customTrackIndex = (segment.scheduleIndex ?? 0) + 1
        customTrackCount = segment.totalTracks
        currentSegmentKind = segment.kind
        currentSourceStatus = library?.sourceStatus ?? .builtInDemo
        isPlaying = true
        currentClipStartedAt = Date()

        if let clip = segment.clip, let url = clip.localURL ?? clip.remoteURL {
            demoSynth.stop()
            if url.isFileURL && playStatic && staticSFXEnabled {
                staticNoise.triggerTuningBurst(duration: 0.20, includeClick: true)
            }
            playAVURL(
                url,
                startOffset: segment.offsetInSegment,
                duration: segment.segmentDuration,
                isLooping: segment.isContinuousRecording,
                initialVolume: initialVolume,
                startContinuousStatic: staticSFXEnabled && !url.isFileURL && playStatic,
                includeStaticClick: playStatic,
                segment: segment
            )
            prewarmNextClip(for: currentStation, library: library, fromIndex: segment.scheduleIndex)
        } else {
            activePlayingURL = nil
            prewarmedAsset = nil
            preloadedNextSegment = nil
            isBuffering = false
            staticNoise.stopTuningStatic(fadeOutDuration: 0.2)
            if playStatic && staticSFXEnabled {
                staticNoise.triggerTuningBurst(duration: 0.24, includeClick: true)
            }
            player.pause()
            player.replaceCurrentItem(with: nil)
            demoSynth.start(genre: currentStation.synthGenre)
        }

        updateNowPlayingInfo()
        NotificationCenter.default.post(name: .gta6RadioStateDidChange, object: nil)
    }

    func stepStation(delta: Int) {
        let pool = currentGame.stations
        let ids = pool.map(\.id)
        let currentID = currentStation.isRadioOff ? nil : currentStation.id
        let nextIdx = BroadcastTimelineEngine.stepStation(ids: ids, currentID: currentID, delta: delta)
        guard nextIdx >= 0, nextIdx < pool.count else { return }
        tuneToStation(pool[nextIdx], playStatic: true)
    }

    func toggleFavorite(_ stationID: String) {
        guard stationID != RadioStation.radioOff.id else { return }
        HapticManager.shared.softTap()
        if favoriteStationIDs.contains(stationID) {
            favoriteStationIDs.remove(stationID)
        } else {
            favoriteStationIDs.insert(stationID)
        }
        updateNowPlayingInfo()
    }

    func isFavorite(_ stationID: String) -> Bool {
        favoriteStationIDs.contains(stationID)
    }

    func playEpisode(_ episode: OnDemandEpisode, startOffset: TimeInterval = 0) {
        activeTier = .onDemand
        currentEpisode = episode
        isCustomStationControllable = false
        isCustomPaused = false
        currentAlbum = ""
        currentYear = ""
        currentTrackArtworkImage = nil
        activateAudioSessionForPlayback()
        episodeElapsed = min(max(0, startOffset), episode.duration)
        episodeDuration = episode.duration
        isPlaying = true
        currentTrackTitle = episode.title
        currentArtist = "\(episode.showName) • \(episode.host)"
        currentSegmentKind = .talk

        staticFlashCounter += 1
        if staticSFXEnabled {
            staticNoise.triggerDetentClick()
        }
        HapticManager.shared.heavySwitch()

        let remoteEpisodeURL: URL? = libraryManager.useGTAMusicFunSource
            ? libraryManager.resolvedTrialPodcastURL(for: episode)
            : episode.remoteURL
        if let url = episode.localFileURL ?? remoteEpisodeURL {
            demoSynth.stop()
            stopDualDeckOverlayAndTimers()
            currentSourceStatus = episode.localFileURL != nil ? .localFiles : .remoteStream
            playAVURL(
                url,
                startOffset: episodeElapsed,
                duration: episode.duration,
                isLooping: false,
                initialVolume: 1.0,
                startContinuousStatic: staticSFXEnabled && !url.isFileURL,
                includeStaticClick: false,
                segment: nil
            )
        } else {
            activePlayingURL = nil
            isBuffering = false
            staticNoise.stopTuningStatic(fadeOutDuration: 0.2)
            player.pause()
            player.replaceCurrentItem(with: nil)
            currentSourceStatus = .builtInDemo
            demoSynth.start(genre: episode.synthGenre)
        }

        updateNowPlayingInfo()
        NotificationCenter.default.post(name: .gta6RadioStateDidChange, object: nil)
    }

    func seekEpisode(to seconds: TimeInterval) {
        guard activeTier == .onDemand, let episode = currentEpisode else { return }
        let clamped = max(0, min(seconds, max(episode.duration, episodeDuration)))
        episodeElapsed = clamped
        if player.currentItem != nil {
            let cmTime = CMTime(seconds: clamped, preferredTimescale: 600)
            player.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero)
        }
        updateNowPlayingInfo()
    }

    func skipEpisode(by delta: TimeInterval) {
        seekEpisode(to: episodeElapsed + delta)
    }

    func allEpisodes() -> [OnDemandEpisode] {
        let custom = libraryManager.customEpisodes
        guard !custom.isEmpty else { return catalog.builtInEpisodes }
        var seenIDs = Set(custom.map(\.id))
        var merged = custom
        for ep in catalog.builtInEpisodes where !seenIDs.contains(ep.id) {
            seenIDs.insert(ep.id)
            merged.append(ep)
        }
        return merged
    }

    func livePreviewSubtitle(for station: RadioStation) -> String {
        if station.isRadioOff {
            return LocalizationManager.t("静音车内广播", "Mute Cabin Audio")
        }
        let library = libraryManager.library(for: station.id)
        let segment = BroadcastTimelineEngine.currentSegment(for: station, library: library, cadence: djCadence)
        if !segment.artist.isEmpty && segment.artist != station.name {
            return "\(segment.artist) — \(segment.title)"
        }
        return segment.title
    }

    // MARK: - Audio Session & Remote Commands

    private func activateAudioSessionForPlayback() {
        guard !isAudioSessionActive, audioSessionActivation == nil else { return }
        let session = AVAudioSession.sharedInstance()
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) {
            audioSessionActivation = Task { @MainActor [weak self] in
                guard !Task.isCancelled else { return }
                let activated = (try? await session.activate(options: [])) ?? false
                // An interruption may have invalidated this request while awaiting the route.
                guard !Task.isCancelled, let self else { return }
                self.audioSessionActivation = nil
                self.isAudioSessionActive = activated
            }
            return
        }
        #endif
        do {
            try session.setActive(true)
            isAudioSessionActive = true
        } catch {
            isAudioSessionActive = false
        }
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, policy: .longFormAudio, options: [])
        } catch {
            try? session.setCategory(.playback, mode: .default, options: [])
        }
        UIApplication.shared.beginReceivingRemoteControlEvents()
        activateAudioSessionForPlayback()

        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self else { return }
            guard let info = note.userInfo,
                  let typeRaw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
            let options = AVAudioSession.InterruptionOptions(rawValue: info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            MainActor.assumeIsolated {
                self.handleInterruption(type, options: options)
            }
        }

        NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let reasonRaw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  AVAudioSession.RouteChangeReason(rawValue: reasonRaw) == .oldDeviceUnavailable else { return }
            MainActor.assumeIsolated { self?.pausePlayback() }
        }
    }

    private func handleInterruption(_ type: AVAudioSession.InterruptionType, options: AVAudioSession.InterruptionOptions) {
        if type == .began {
            audioSessionActivation?.cancel()
            audioSessionActivation = nil
            isAudioSessionActive = false
            cancelVolumeRamps()
            player.pause()
            djOverlayPlayer.pause()
            staticNoise.stop()
            demoSynth.stop()
        } else if type == .ended && isPlaying {
            guard options.contains(.shouldResume) else {
                pausePlayback()
                return
            }
            activateAudioSessionForPlayback()
            if player.currentItem != nil { player.play() }
            if djOverlayPlayer.currentItem != nil { djOverlayPlayer.play() }
            if player.currentItem == nil && djOverlayPlayer.currentItem == nil {
                demoSynth.start(genre: currentEpisode?.synthGenre ?? currentStation.synthGenre)
            }
            updateNowPlayingInfo()
        }
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()

        // Ensure Lock Screen & Control Center display Prev / Play-Pause / Next (never 15s skip)
        center.skipForwardCommand.isEnabled = false
        center.skipBackwardCommand.isEnabled = false
        center.seekForwardCommand.isEnabled = false
        center.seekBackwardCommand.isEnabled = false
        center.changePlaybackPositionCommand.isEnabled = false

        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                self?.resumePlayback(playStatic: false)
            }
            return .success
        }

        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.isPlaying { self.pausePlayback() }
            }
            return .success
        }

        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.isPlaying {
                    self.pausePlayback()
                } else {
                    self.resumePlayback(playStatic: false)
                }
            }
            return .success
        }

        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.handleRemoteStep(delta: 1)
            }
            return .success
        }

        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.handleRemoteStep(delta: -1)
            }
            return .success
        }
    }

    private func handleRemoteStep(delta: Int) {
        if activeTier == .onDemand {
            let list = allEpisodes()
            guard !list.isEmpty else { return }
            if let current = currentEpisode, let idx = list.firstIndex(where: { $0.id == current.id }) {
                let nextIdx = (idx + delta + list.count) % list.count
                playEpisode(list[nextIdx])
            } else {
                playEpisode(list[0])
            }
            return
        }

        if isCustomStationControllable {
            stepCustomTrack(delta: delta)
            return
        }

        if steeringWheelMode == .switchStation {
            stepStation(delta: delta)
        } else {
            // Re-tune current station cleanly (advance segment in multi-file mode or refresh)
            tuneToStation(currentStation, playStatic: true)
        }
    }

    // MARK: - AVPlayer & Timeline Loop

    private func bindTimeControlObserver(to targetPlayer: AVPlayer) {
        timeControlObserver?.invalidate()
        timeControlObserver = targetPlayer.observe(\.timeControlStatus, options: [.new]) { [weak self] observedPlayer, _ in
            Task { @MainActor [weak self] in
                guard let self, observedPlayer === self.player else { return }
                if observedPlayer.timeControlStatus == .playing,
                   observedPlayer.currentItem?.status == .readyToPlay,
                   self.isPlaying {
                    self.confirmPrimaryPlaybackStarted()
                }
                if !self.currentStation.isRadioOff || self.activeTier == .onDemand {
                    self.updateNowPlayingInfo()
                }
            }
        }
    }

    private func cleanupPrimaryObservers() {
        playerItemObserver?.invalidate()
        playerItemObserver = nil
        stallWatchdogTask?.cancel()
        stallWatchdogTask = nil
        if let periodicTimeObserver {
            player.removeTimeObserver(periodicTimeObserver)
            self.periodicTimeObserver = nil
        }
        if let endOfItemObserver {
            NotificationCenter.default.removeObserver(endOfItemObserver)
            self.endOfItemObserver = nil
        }
        if let failedToEndObserver {
            NotificationCenter.default.removeObserver(failedToEndObserver)
            self.failedToEndObserver = nil
        }
        if let stalledObserver {
            NotificationCenter.default.removeObserver(stalledObserver)
            self.stalledObserver = nil
        }
    }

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
        autoCacheTriggerTask?.cancel()
        autoCacheTriggerTask = nil
        overlayDuckTriggerTask?.cancel()
        overlayDuckTriggerTask = nil
        cancelVolumeRamp(for: player)

        cleanupPrimaryObservers()
        activateAudioSessionForPlayback()

        let isLocalFile = url.isFileURL
        let tuningStartedAt = Date()
        activePlayingURL = url
        let item = AVPlayerItem(url: url)
        if !isLocalFile {
            item.preferredForwardBufferDuration = 4.0
            item.canUseNetworkResourcesForLiveStreamingWhilePaused = true
        }
        AudioLevelingTapFactory.attachLevelingMix(to: item, kind: segment?.kind ?? .music)

        let resolvedOffset = BroadcastTimelineEngine.catchUp(
            start: startOffset,
            elapsedMs: 0,
            duration: max(1, duration),
            loop: isLooping
        )
        isBuffering = !isLocalFile
        player.volume = initialVolume
        player.automaticallyWaitsToMinimizeStalling = false
        player.replaceCurrentItem(with: item)

        if startContinuousStatic {
            staticNoise.startContinuousTuningStatic(includeClick: includeStaticClick)
        }

        scheduleTuningTimeout(for: url)

        attachPrimaryObservers(
            for: item,
            segment: segment,
            expectedURL: url,
            initialSeekOffset: resolvedOffset,
            duration: duration,
            isLooping: isLooping,
            tuningStartedAt: tuningStartedAt
        )
    }

    private func attachPrimaryObservers(
        for item: AVPlayerItem,
        segment: ResolvedBroadcastSegment?,
        expectedURL: URL,
        initialSeekOffset: TimeInterval = 0,
        duration: TimeInterval = 0,
        isLooping: Bool = false,
        tuningStartedAt: Date = Date()
    ) {
        if let segment {
            attachPrimaryPeriodicObserver(for: item, segment: segment)
        }

        var didHandleReady = false
        playerItemObserver = item.observe(\.status, options: [.initial, .new]) { [weak self] observedItem, _ in
            Task { @MainActor [weak self] in
                guard let self, self.isPlaying, observedItem === self.player.currentItem else { return }
                switch observedItem.status {
                case .readyToPlay:
                    guard !didHandleReady else { return }
                    didHandleReady = true
                    self.activateAudioSessionForPlayback()

                    let targetOffset: TimeInterval = {
                        guard initialSeekOffset > 1.5 else { return 0 }
                        if isLooping {
                            let elapsedMs = max(0, Date().timeIntervalSince(tuningStartedAt) * 1000.0)
                            return BroadcastTimelineEngine.catchUp(
                                start: initialSeekOffset,
                                elapsedMs: elapsedMs,
                                duration: max(1, duration),
                                loop: true
                            )
                        }
                        return initialSeekOffset
                    }()

                    if targetOffset > 1.5 {
                        let cmTarget = CMTime(seconds: targetOffset, preferredTimescale: 600)
                        let tol = expectedURL.isFileURL
                            ? CMTime(seconds: 0.25, preferredTimescale: 600)
                            : CMTime(seconds: 1.0, preferredTimescale: 600)
                        observedItem.seek(to: cmTarget, toleranceBefore: tol, toleranceAfter: tol) { [weak self] _ in
                            Task { @MainActor [weak self] in
                                guard let self, self.isPlaying, observedItem === self.player.currentItem else { return }
                                self.player.playImmediately(atRate: 1.0)
                                if expectedURL.isFileURL || self.player.timeControlStatus == .playing {
                                    self.confirmPrimaryPlaybackStarted()
                                }
                            }
                        }
                    } else {
                        self.player.playImmediately(atRate: 1.0)
                        if expectedURL.isFileURL || self.player.timeControlStatus == .playing {
                            self.confirmPrimaryPlaybackStarted()
                        }
                    }
                case .failed:
                    self.tuningTimeoutTask?.cancel()
                    self.tuningTimeoutTask = nil
                    self.isBuffering = false
                    self.staticNoise.stopTuningStatic(fadeOutDuration: 0.25)
                    self.consecutivePrimaryFailures += 1
                    if self.consecutivePrimaryFailures < 3,
                       self.activeTier == .liveRadio,
                       segment?.isContinuousRecording == false,
                       !self.libraryManager.isCachedStationFile(expectedURL) {
                        self.advanceFromPrimaryEnd()
                    } else {
                        self.fallbackAfterNetworkFailure(failedURL: expectedURL)
                    }
                default:
                    break
                }
            }
        }

        endOfItemObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isPlaying, item === self.player.currentItem else { return }
                if self.activeTier == .liveRadio && !self.currentStation.isRadioOff {
                    if self.isPrimaryPlayingMusicBedForOverlay && self.activeOverlaySegment != nil {
                        self.promoteOverlayToPrimary()
                        return
                    }
                    if self.activeOverlaySegment != nil {
                        self.player.pause()
                        self.player.replaceCurrentItem(with: nil)
                        return
                    }
                    self.advanceFromPrimaryEnd()
                } else if self.activeTier == .onDemand {
                    self.handleRemoteStep(delta: 1)
                }
            }
        }

        failedToEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isPlaying, item === self.player.currentItem else { return }
                self.consecutivePrimaryFailures += 1
                if self.activeTier == .liveRadio && !self.currentStation.isRadioOff && self.consecutivePrimaryFailures < 3 && self.activeSegment?.isContinuousRecording == false {
                    self.advanceFromPrimaryEnd()
                } else {
                    self.fallbackAfterNetworkFailure(failedURL: expectedURL)
                }
            }
        }

        stalledObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemPlaybackStalled,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isPlaying, item === self.player.currentItem else { return }
                let stalledAt = CMTimeGetSeconds(item.currentTime())
                self.stallWatchdogTask?.cancel()
                self.stallWatchdogTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                    guard !Task.isCancelled, let self, self.isPlaying, self.player.currentItem === item else { return }
                    self.player.playImmediately(atRate: 1.0)
                    try? await Task.sleep(nanoseconds: 6_500_000_000)
                    guard !Task.isCancelled, self.isPlaying, self.player.currentItem === item else { return }
                    let nowTime = CMTimeGetSeconds(item.currentTime())
                    if self.player.timeControlStatus != .playing && abs(nowTime - stalledAt) < 0.5 {
                        if self.activeTier == .liveRadio && !self.currentStation.isRadioOff {
                            self.advanceFromPrimaryEnd()
                        }
                    }
                }
            }
        }
    }

    private func confirmPrimaryPlaybackStarted() {
        tuningTimeoutTask?.cancel()
        tuningTimeoutTask = nil
        stallWatchdogTask?.cancel()
        stallWatchdogTask = nil
        consecutivePrimaryFailures = 0

        if isBuffering {
            isBuffering = false
            staticNoise.stopTuningStatic(fadeOutDuration: 0.28)
        } else {
            staticNoise.stopTuningStatic(fadeOutDuration: 0.22)
        }
        enforcePrimaryVolumeInvariant()

        if activeTier == .liveRadio, !currentStation.isRadioOff, libraryManager.autoCacheEnabled {
            let stationID = currentStation.id
            let scheduleIdx = activeScheduleIndex
            autoCacheTriggerTask?.cancel()
            autoCacheTriggerTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 2_200_000_000)
                guard !Task.isCancelled, let self,
                      self.isPlaying,
                      self.activeTier == .liveRadio,
                      self.currentStation.id == stationID else {
                    return
                }
                let lib = self.libraryManager.library(for: stationID)
                let upcoming = BroadcastTimelineEngine.upcomingSegments(
                    for: self.currentStation,
                    library: lib,
                    cadence: self.djCadence,
                    fromIndex: scheduleIdx,
                    count: 4
                )
                let priorityClips = upcoming.compactMap(\.clip)
                self.libraryManager.scheduleAutoCache(for: stationID, priorityClips: priorityClips)
            }
        }
    }

    private func scheduleTuningTimeout(for url: URL) {
        tuningTimeoutTask?.cancel()
        tuningTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            guard !Task.isCancelled else { return }
            self?.handleTuningTimeout(expectedURL: url)
        }
    }

    private func handleTuningTimeout(expectedURL: URL) {
        guard isPlaying,
              isBuffering,
              activePlayingURL == expectedURL,
              !currentStation.isRadioOff else {
            return
        }
        isBuffering = false
        staticNoise.stopTuningStatic(fadeOutDuration: 0.28)
        playerItemObserver?.invalidate()
        playerItemObserver = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        activePlayingURL = nil

        if activeTier == .onDemand, let ep = currentEpisode {
            currentSourceStatus = .builtInDemo
            demoSynth.start(genre: ep.synthGenre)
        } else {
            currentSourceStatus = .builtInDemo
            demoSynth.start(genre: currentStation.synthGenre)
        }
        updateNowPlayingInfo()
        NotificationCenter.default.post(name: .gta6RadioStateDidChange, object: nil)
    }

    private func fallbackAfterNetworkFailure(failedURL: URL) {
        guard isPlaying else { return }

        // Self-heal corrupted or truncated cached files by evicting and falling back to online stream
        if failedURL.isFileURL && libraryManager.isCachedStationFile(failedURL) {
            let fallbackRemoteClipURL = activeSegment?.clip?.remoteURL
            libraryManager.evictCorruptCachedFile(at: failedURL)
            if activeTier == .onDemand, let ep = currentEpisode {
                let remoteURL = (libraryManager.useGTAMusicFunSource
                    ? libraryManager.resolvedTrialPodcastURL(for: ep)
                    : ep.remoteURL) ?? ep.fallbackRemoteURL
                if let remoteURL {
                    currentSourceStatus = .remoteStream
                    playAVURL(
                        remoteURL,
                        startOffset: episodeElapsed,
                        duration: ep.duration,
                        isLooping: false,
                        initialVolume: 1.0,
                        startContinuousStatic: staticSFXEnabled,
                        includeStaticClick: false,
                        segment: nil
                    )
                    updateNowPlayingInfo()
                    return
                }
            } else if activeTier == .liveRadio, !currentStation.isRadioOff {
                let streamURL = fallbackRemoteClipURL
                    ?? (libraryManager.useGTAMusicFunSource ? libraryManager.resolvedTrialStreamURL(for: currentStation) : nil)
                    ?? currentStation.defaultStreamURL
                    ?? currentStation.fallbackStreamURL
                if let streamURL {
                    let isCont = activeSegment?.isContinuousRecording ?? true
                    let dur = isCont ? max(currentStation.duration, 1) : max(activeSegment?.segmentDuration ?? 180, 1)
                    let offset = isCont
                        ? BroadcastTimelineEngine.liveOffset(duration: dur)
                        : (activeSegment?.offsetInSegment ?? 0)
                    currentSourceStatus = .remoteStream
                    playAVURL(
                        streamURL,
                        startOffset: offset,
                        duration: dur,
                        isLooping: isCont,
                        initialVolume: 1.0,
                        startContinuousStatic: staticSFXEnabled,
                        includeStaticClick: false,
                        segment: activeSegment
                    )
                    updateNowPlayingInfo()
                    return
                }
            }
        }

        if activeTier == .onDemand, let ep = currentEpisode {
            if !failedURL.isFileURL,
               let fallbackURL = ep.fallbackRemoteURL,
               failedURL != fallbackURL {
                playAVURL(
                    fallbackURL,
                    startOffset: episodeElapsed,
                    duration: ep.duration,
                    isLooping: false,
                    initialVolume: 1.0,
                    startContinuousStatic: staticSFXEnabled,
                    includeStaticClick: false,
                    segment: nil
                )
                return
            }
            activePlayingURL = nil
            demoSynth.start(genre: ep.synthGenre)
            currentSourceStatus = .builtInDemo
            updateNowPlayingInfo()
            NotificationCenter.default.post(name: .gta6RadioStateDidChange, object: nil)
            return
        }

        guard !currentStation.isRadioOff else { return }
        if activeTier == .liveRadio,
           libraryManager.useGTAMusicFunSource,
           !failedURL.isFileURL {
            let nextFallback: URL? = {
                if let primary = currentStation.defaultStreamURL, failedURL != primary {
                    return primary
                }
                if let mirrorFallback = currentStation.fallbackStreamURL, failedURL != mirrorFallback {
                    return mirrorFallback
                }
                return nil
            }()
            if let fallbackURL = nextFallback {
                let offset = BroadcastTimelineEngine.liveOffset(duration: max(currentStation.duration, 1))
                playAVURL(
                    fallbackURL,
                    startOffset: offset,
                    duration: currentStation.duration,
                    isLooping: true,
                    initialVolume: 1.0,
                    startContinuousStatic: staticSFXEnabled,
                    includeStaticClick: false,
                    segment: activeSegment
                )
                return
            }
        }
        activePlayingURL = nil
        demoSynth.start(genre: currentStation.synthGenre)
        currentSourceStatus = .builtInDemo
        updateNowPlayingInfo()
        NotificationCenter.default.post(name: .gta6RadioStateDidChange, object: nil)
    }

    private func advanceFromPrimaryEnd() {
        let library = libraryManager.library(for: currentStation.id)
        if let preloadedNextSegment {
            startLiveSegment(preloadedNextSegment, library: library, playStatic: false, initialVolume: 1.0)
            return
        }
        if let idx = activeScheduleIndex,
           let nextSeg = BroadcastTimelineEngine.segment(for: currentStation, library: library, cadence: djCadence, atIndex: idx + 1) {
            startLiveSegment(nextSeg, library: library, playStatic: false, initialVolume: 1.0)
            return
        }
        tuneToStation(currentStation, playStatic: false)
    }

    private func attachPrimaryPeriodicObserver(for item: AVPlayerItem, segment: ResolvedBroadcastSegment) {
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        periodicTimeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] currentTime in
            Task { @MainActor [weak self] in
                guard let self,
                      self.isPlaying,
                      self.activeTier == .liveRadio,
                      self.player.currentItem === item,
                      item.status == .readyToPlay else {
                    return
                }

                if self.isBuffering && (self.player.timeControlStatus == .playing || self.player.rate > 0) {
                    self.confirmPrimaryPlaybackStarted()
                }

                guard self.djVoiceOverMixEnabled,
                      !self.overlapTriggeredForCurrentSegment,
                      !segment.isContinuousRecording else {
                    return
                }

                let itemDur = CMTimeGetSeconds(item.duration)
                let totalDur = (itemDur.isFinite && itemDur > 5) ? itemDur : segment.segmentDuration
                let elapsed = CMTimeGetSeconds(currentTime)
                guard elapsed.isFinite, elapsed >= 0, totalDur > 1 else { return }

                let remaining = totalDur - elapsed
                let nextSeg = self.preloadedNextSegment ?? {
                    guard let idx = segment.scheduleIndex else { return nil }
                    let lib = self.libraryManager.library(for: self.currentStation.id)
                    return BroadcastTimelineEngine.segment(
                        for: self.currentStation,
                        library: lib,
                        cadence: self.djCadence,
                        atIndex: idx + 1
                    )
                }()
                guard let nextSeg,
                      let nextURL = nextSeg.clip?.localURL ?? nextSeg.clip?.remoteURL,
                      let cue = BroadcastTimelineEngine.mixCue(current: segment, next: nextSeg),
                      remaining <= cue.triggerBeforeEndSeconds,
                      remaining > 0.35 else {
                    return
                }

                self.overlapTriggeredForCurrentSegment = true
                switch cue.style {
                case .songIntoDJVoiceOver:
                    self.rampVolume(of: self.player, to: cue.duckVolume, duration: cue.fadeDuration)
                    self.startOverlayDeck(nextSeg, url: nextURL, initialVolume: 1.0, isMusicBed: false)
                    let tailFadeDelay = max(0.4, remaining - 2.0)
                    let fadeDuration = min(2.0, max(0.6, remaining - 0.25))
                    self.overlayDuckTriggerTask?.cancel()
                    self.overlayDuckTriggerTask = Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: UInt64(tailFadeDelay * 1_000_000_000))
                        guard !Task.isCancelled, let self, self.player.currentItem === item else { return }
                        self.rampVolume(of: self.player, to: 0.0, duration: fadeDuration)
                    }

                case .djIntroIntoSong:
                    self.startOverlayDeck(nextSeg, url: nextURL, initialVolume: 0.0, isMusicBed: true)
                    self.rampVolume(of: self.djOverlayPlayer, to: cue.duckVolume, duration: 0.7)

                case .musicCrossfade:
                    self.rampVolume(of: self.player, to: 0.0, duration: min(cue.fadeDuration, max(0.8, remaining - 0.15)))
                }
            }
        }
    }

    private func startOverlayDeck(_ segment: ResolvedBroadcastSegment, url: URL, initialVolume: Float, isMusicBed: Bool) {
        cleanupOverlayObservers()
        cancelVolumeRamp(for: djOverlayPlayer)
        activeOverlaySegment = segment
        isPrimaryPlayingMusicBedForOverlay = isMusicBed

        let overlayItem = AVPlayerItem(url: url)
        overlayItem.preferredForwardBufferDuration = 3.0
        overlayItem.canUseNetworkResourcesForLiveStreamingWhilePaused = true
        AudioLevelingTapFactory.attachLevelingMix(to: overlayItem, kind: segment.kind)
        djOverlayPlayer.volume = initialVolume
        djOverlayPlayer.replaceCurrentItem(with: overlayItem)

        overlayItemObserver = overlayItem.observe(\.status, options: [.new]) { [weak self] observed, _ in
            Task { @MainActor [weak self] in
                guard let self, observed === self.djOverlayPlayer.currentItem else { return }
                if observed.status == .readyToPlay, self.isPlaying {
                    self.djOverlayPlayer.playImmediately(atRate: 1.0)
                    if !isMusicBed {
                        self.activeSegment = segment
                        self.activeScheduleIndex = segment.scheduleIndex
                        self.currentTrackTitle = segment.title
                        self.currentArtist = segment.artist
                        self.currentSegmentKind = segment.kind
                        self.updateNowPlayingInfo()
                        NotificationCenter.default.post(name: .gta6RadioStateDidChange, object: nil)
                    }
                } else if observed.status == .failed {
                    self.cleanupOverlayObservers()
                    self.djOverlayPlayer.pause()
                    self.djOverlayPlayer.replaceCurrentItem(with: nil)
                    self.activeOverlaySegment = nil
                    self.isPrimaryPlayingMusicBedForOverlay = false
                    if self.isPlaying && self.activeTier == .liveRadio {
                        if self.player.currentItem == nil {
                            self.advanceFromPrimaryEnd()
                        } else {
                            self.overlapTriggeredForCurrentSegment = false
                            self.rampVolume(of: self.player, to: 1.0, duration: 0.45)
                        }
                    }
                }
            }
        }

        if !isMusicBed, let djIndex = segment.scheduleIndex {
            let lib = libraryManager.library(for: currentStation.id)
            let afterDJSeg = BroadcastTimelineEngine.segment(
                for: currentStation,
                library: lib,
                cadence: djCadence,
                atIndex: djIndex + 1
            )
            var startedSongUnderDJ = false
            let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
            overlayTimeObserver = djOverlayPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] t in
                Task { @MainActor [weak self] in
                    guard let self,
                          !startedSongUnderDJ,
                          self.isPlaying,
                          self.djVoiceOverMixEnabled,
                          self.djOverlayPlayer.currentItem === overlayItem,
                          overlayItem.status == .readyToPlay,
                          let afterDJSeg,
                          let cue = BroadcastTimelineEngine.mixCue(current: segment, next: afterDJSeg),
                          cue.style == .djIntroIntoSong,
                          let songURL = afterDJSeg.clip?.localURL ?? afterDJSeg.clip?.remoteURL else {
                        return
                    }
                    let dur = CMTimeGetSeconds(overlayItem.duration)
                    let totalDur = (dur.isFinite && dur > 2) ? dur : segment.segmentDuration
                    let elapsed = CMTimeGetSeconds(t)
                    guard elapsed.isFinite, totalDur > 1 else { return }
                    let rem = totalDur - elapsed
                    if rem <= cue.triggerBeforeEndSeconds && rem > 0.35 {
                        startedSongUnderDJ = true
                        self.isPrimaryPlayingMusicBedForOverlay = true
                        self.activeSegment = afterDJSeg
                        self.activeScheduleIndex = afterDJSeg.scheduleIndex
                        self.overlapTriggeredForCurrentSegment = false
                        self.currentTrackTitle = afterDJSeg.title
                        self.currentArtist = afterDJSeg.artist
                        self.currentSegmentKind = afterDJSeg.kind
                        self.playAVURL(
                            songURL,
                            startOffset: 0,
                            duration: afterDJSeg.segmentDuration,
                            isLooping: false,
                            initialVolume: 0.0,
                            startContinuousStatic: false,
                            includeStaticClick: false,
                            segment: afterDJSeg
                        )
                        self.rampVolume(of: self.player, to: cue.duckVolume, duration: 0.65)
                        self.prewarmNextClip(for: self.currentStation, library: lib, fromIndex: afterDJSeg.scheduleIndex)
                        self.updateNowPlayingInfo()
                        NotificationCenter.default.post(name: .gta6RadioStateDidChange, object: nil)
                    }
                }
            }
        }

        overlayEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: overlayItem,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isPlaying, overlayItem === self.djOverlayPlayer.currentItem else { return }
                let wasMusicBed = self.isPrimaryPlayingMusicBedForOverlay
                self.cleanupOverlayObservers()
                self.djOverlayPlayer.pause()
                self.djOverlayPlayer.replaceCurrentItem(with: nil)
                self.activeOverlaySegment = nil

                if wasMusicBed && !isMusicBed {
                    self.isPrimaryPlayingMusicBedForOverlay = false
                    self.overlapTriggeredForCurrentSegment = false
                    self.rampVolume(of: self.player, to: 1.0, duration: 0.70)
                } else {
                    self.isPrimaryPlayingMusicBedForOverlay = false
                    let lib = self.libraryManager.library(for: self.currentStation.id)
                    if let idx = segment.scheduleIndex,
                       let nextSeg = BroadcastTimelineEngine.segment(
                           for: self.currentStation,
                           library: lib,
                           cadence: self.djCadence,
                           atIndex: idx + 1
                       ) {
                        self.startLiveSegment(nextSeg, library: lib, playStatic: false, initialVolume: 1.0)
                    } else {
                        self.tuneToStation(self.currentStation, playStatic: false)
                    }
                }
            }
        }

        overlayFailedToEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: overlayItem,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isPlaying, overlayItem === self.djOverlayPlayer.currentItem else { return }
                self.cleanupOverlayObservers()
                self.djOverlayPlayer.pause()
                self.djOverlayPlayer.replaceCurrentItem(with: nil)
                self.activeOverlaySegment = nil
                self.isPrimaryPlayingMusicBedForOverlay = false
                if self.player.currentItem == nil {
                    self.advanceFromPrimaryEnd()
                } else {
                    self.overlapTriggeredForCurrentSegment = false
                    self.rampVolume(of: self.player, to: 1.0, duration: 0.45)
                }
            }
        }
    }

    private func enforcePrimaryVolumeInvariant() {
        guard isPlaying,
              activeTier == .liveRadio,
              player.currentItem != nil,
              activeOverlaySegment == nil,
              djOverlayPlayer.currentItem == nil,
              !overlapTriggeredForCurrentSegment else {
            return
        }
        let key = ObjectIdentifier(player)
        if player.volume < 0.98 && volumeRampTimers[key] == nil {
            rampVolume(of: player, to: 1.0, duration: 0.45)
        }
    }

    /// Promotes an already-playing incoming song on `djOverlayPlayer` to become the active primary `player` deck cleanly without rebuffering.
    private func promoteOverlayToPrimary() {
        guard let promotedSegment = activeOverlaySegment,
              let promotedItem = djOverlayPlayer.currentItem,
              promotedItem.status != .failed,
              let promotedURL = (promotedItem.asset as? AVURLAsset)?.url ?? promotedSegment.clip?.localURL ?? promotedSegment.clip?.remoteURL else {
            cleanupOverlayObservers()
            djOverlayPlayer.pause()
            djOverlayPlayer.replaceCurrentItem(with: nil)
            activeOverlaySegment = nil
            isPrimaryPlayingMusicBedForOverlay = false
            advanceFromPrimaryEnd()
            return
        }

        cleanupPrimaryObservers()
        cancelVolumeRamp(for: player)
        cancelVolumeRamp(for: djOverlayPlayer)
        player.pause()
        player.replaceCurrentItem(with: nil)

        cleanupOverlayObservers()
        overlayDuckTriggerTask?.cancel()
        overlayDuckTriggerTask = nil

        swap(&player, &djOverlayPlayer)
        bindTimeControlObserver(to: player)

        activeOverlaySegment = nil
        isPrimaryPlayingMusicBedForOverlay = false
        overlapTriggeredForCurrentSegment = false
        activeSegment = promotedSegment
        activeScheduleIndex = promotedSegment.scheduleIndex
        activePlayingURL = promotedURL
        currentTrackTitle = promotedSegment.title
        currentArtist = promotedSegment.artist
        currentSegmentKind = promotedSegment.kind
        consecutivePrimaryFailures = 0
        isBuffering = false

        attachPrimaryObservers(for: promotedItem, segment: promotedSegment, expectedURL: promotedURL)
        if isPlaying {
            player.playImmediately(atRate: 1.0)
        }
        rampVolume(of: player, to: 1.0, duration: 0.75)

        let lib = libraryManager.library(for: currentStation.id)
        prewarmNextClip(for: currentStation, library: lib, fromIndex: promotedSegment.scheduleIndex)
        updateNowPlayingInfo()
        NotificationCenter.default.post(name: .gta6RadioStateDidChange, object: nil)
    }

    private func rampVolume(of targetPlayer: AVPlayer, to targetVolume: Float, duration: TimeInterval) {
        let key = ObjectIdentifier(targetPlayer)
        volumeRampTimers[key]?.invalidate()
        volumeRampTimers.removeValue(forKey: key)

        let startVolume = targetPlayer.volume
        let delta = targetVolume - startVolume
        guard abs(delta) > 0.01, duration > 0.04 else {
            targetPlayer.volume = targetVolume
            return
        }

        let steps = max(4, Int(duration / 0.04))
        var currentStep = 0
        let timer = Timer.scheduledTimer(withTimeInterval: duration / Double(steps), repeats: true) { [weak self, weak targetPlayer] t in
            Task { @MainActor [weak self] in
                guard let targetPlayer else {
                    t.invalidate()
                    return
                }
                currentStep += 1
                let progress = min(1.0, Float(currentStep) / Float(steps))
                targetPlayer.volume = startVolume + delta * progress
                if currentStep >= steps {
                    t.invalidate()
                    self?.volumeRampTimers.removeValue(forKey: key)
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
        for timer in volumeRampTimers.values {
            timer.invalidate()
        }
        volumeRampTimers.removeAll()
    }

    private func cleanupOverlayObservers() {
        overlayItemObserver?.invalidate()
        overlayItemObserver = nil
        if let overlayTimeObserver {
            djOverlayPlayer.removeTimeObserver(overlayTimeObserver)
            self.overlayTimeObserver = nil
        }
        if let overlayEndObserver {
            NotificationCenter.default.removeObserver(overlayEndObserver)
            self.overlayEndObserver = nil
        }
        if let overlayFailedToEndObserver {
            NotificationCenter.default.removeObserver(overlayFailedToEndObserver)
            self.overlayFailedToEndObserver = nil
        }
    }

    private func stopDualDeckOverlayAndTimers() {
        tuningTimeoutTask?.cancel()
        tuningTimeoutTask = nil
        autoCacheTriggerTask?.cancel()
        autoCacheTriggerTask = nil
        overlayDuckTriggerTask?.cancel()
        overlayDuckTriggerTask = nil
        cancelVolumeRamps()
        cleanupOverlayObservers()
        djOverlayPlayer.pause()
        djOverlayPlayer.replaceCurrentItem(with: nil)
        activeOverlaySegment = nil
        overlapTriggeredForCurrentSegment = false
        isPrimaryPlayingMusicBedForOverlay = false
    }

    private func prewarmNextClip(for station: RadioStation, library: StationAudioLibrary?, fromIndex: Int?) {
        let nextSeg: ResolvedBroadcastSegment? = {
            if let fromIndex {
                return BroadcastTimelineEngine.segment(for: station, library: library, cadence: djCadence, atIndex: fromIndex + 1)
            }
            return BroadcastTimelineEngine.nextSegment(for: station, library: library, cadence: djCadence)
        }()
        preloadedNextSegment = nextSeg
        guard let url = nextSeg?.clip?.localURL ?? nextSeg?.clip?.remoteURL,
              !url.isFileURL else {
            prewarmedAsset = nil
            return
        }
        let asset = AVURLAsset(url: url)
        prewarmedAsset = asset
        Task.detached(priority: .utility) {
            _ = try? await asset.load(.isPlayable)
        }
    }

    private func stopAllAudio() {
        stopDualDeckOverlayAndTimers()
        cleanupPrimaryObservers()
        activePlayingURL = nil
        prewarmedAsset = nil
        preloadedNextSegment = nil
        activeScheduleIndex = nil
        isBuffering = false
        consecutivePrimaryFailures = 0
        player.pause()
        player.replaceCurrentItem(with: nil)
        player.volume = 1.0
        djOverlayPlayer.volume = 1.0
        demoSynth.stop()
        staticNoise.stop()
    }

    private func refreshMetadataPreviewOnly() {
        guard !currentStation.isRadioOff else { return }
        let library = libraryManager.library(for: currentStation.id)
        let segment = BroadcastTimelineEngine.currentSegment(for: currentStation, library: library, cadence: djCadence)
        currentTrackTitle = segment.title
        currentArtist = segment.artist
        currentAlbum = segment.album
        currentYear = segment.year
        currentTrackArtworkImage = Self.resolveClipArtworkImage(segment.clip)
        isCustomStationControllable = currentStation.isCustomStation && !segment.isContinuousRecording && segment.totalTracks > 0
        customTrackElapsed = segment.offsetInSegment
        customTrackDuration = segment.segmentDuration
        customTrackIndex = (segment.scheduleIndex ?? 0) + 1
        customTrackCount = segment.totalTracks
        currentSegmentKind = segment.kind
        currentSourceStatus = library?.sourceStatus ?? .builtInDemo
    }

    private func startTimelineTicker() {
        timelineTimer?.invalidate()
        timelineTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tickTimeline()
            }
        }
    }

    private func tickTimeline() {
        tickSleepTimer()
        guard isPlaying else { return }

        if activeTier == .onDemand, let ep = currentEpisode {
            if player.currentItem != nil {
                let sec = CMTimeGetSeconds(player.currentTime())
                if sec.isFinite && sec >= 0 {
                    episodeElapsed = sec
                }
            } else {
                episodeElapsed = min(ep.duration, episodeElapsed + 1.0)
            }
            return
        }

        guard !currentStation.isRadioOff else { return }
        if !sleepFadeTriggered {
            enforcePrimaryVolumeInvariant()
        }
        if isCustomStationControllable {
            if let item = player.currentItem {
                let sec = CMTimeGetSeconds(player.currentTime())
                if sec.isFinite && sec >= 0 { customTrackElapsed = sec }
                let dur = CMTimeGetSeconds(item.duration)
                if dur.isFinite && dur > 1 { customTrackDuration = dur }
            }
            return
        }
        let library = libraryManager.library(for: currentStation.id)
        let latest: ResolvedBroadcastSegment = {
            if let seg = activeSegment, !seg.isContinuousRecording {
                return seg
            }
            return BroadcastTimelineEngine.currentSegment(for: currentStation, library: library, cadence: djCadence)
        }()

        if latest.title != currentTrackTitle || latest.artist != currentArtist || latest.kind != currentSegmentKind {
            currentTrackTitle = latest.title
            currentArtist = latest.artist
            currentAlbum = latest.album
            currentYear = latest.year
            currentTrackArtworkImage = Self.resolveClipArtworkImage(latest.clip)
            currentSegmentKind = latest.kind
            updateNowPlayingInfo()
            NotificationCenter.default.post(name: .gta6RadioStateDidChange, object: nil)
        }
    }

    func tickSleepTimer() {
        guard let remaining = sleepTimerRemainingSeconds else { return }
        let next = remaining - 1
        if next <= 0 {
            sleepTimerRemainingSeconds = nil
            sleepFadeTriggered = false
            if isPlaying {
                turnRadioOff()
            }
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

    func refreshNowPlayingOnBackground() {
        guard isPlaying else { return }
        updateNowPlayingInfo()
    }

    private func updateNowPlayingInfo() {
        let center = MPNowPlayingInfoCenter.default()
        if isRadioMuted && activeTier == .liveRadio {
            center.playbackState = .stopped
        } else {
            center.playbackState = isPlaying ? .playing : .paused
        }

        var info: [String: Any] = [
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]

        if activeTier == .onDemand, let ep = currentEpisode {
            let itemSeconds = player.currentItem.map { CMTimeGetSeconds($0.duration) } ?? .nan
            let resolvedDuration = (itemSeconds.isFinite && itemSeconds > 1) ? itemSeconds : ep.duration
            info[MPMediaItemPropertyTitle] = ep.title
            info[MPMediaItemPropertyArtist] = "\(ep.showName) • \(ep.host)"
            info[MPMediaItemPropertyAlbumTitle] = "Vice Radio • \(ep.showName)"
            info[MPMediaItemPropertyPlaybackDuration] = resolvedDuration
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = episodeElapsed
            info[MPNowPlayingInfoPropertyIsLiveStream] = false
            if let artwork = CarPlayArtworkRenderer.shared.cachedNowPlayingArtwork(forEpisode: ep) {
                info[MPMediaItemPropertyArtwork] = artwork
                center.nowPlayingInfo = info
            } else {
                center.nowPlayingInfo = info
                let expectedID = ep.id
                CarPlayArtworkRenderer.shared.prepareNowPlayingArtworkAsync(forEpisode: ep) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        guard let self,
                              self.activeTier == .onDemand,
                              self.currentEpisode?.id == expectedID,
                              CarPlayArtworkRenderer.shared.cachedNowPlayingArtwork(forEpisode: ep) != nil else { return }
                        self.updateNowPlayingInfo()
                    }
                }
            }
        } else {
            let station = currentStation
            info[MPMediaItemPropertyTitle] = currentTrackTitle
            info[MPMediaItemPropertyArtist] = isRadioMuted
                ? "Leonida Radio"
                : "\(station.name) (\(station.frequency)) • \(currentArtist)"
            info[MPMediaItemPropertyAlbumTitle] = isRadioMuted
                ? "Vice Radio"
                : (currentAlbum.isEmpty ? station.name : "\(currentAlbum) • \(station.name)")
            if isCustomStationControllable {
                info[MPNowPlayingInfoPropertyIsLiveStream] = false
                info[MPMediaItemPropertyPlaybackDuration] = max(1, customTrackDuration)
                info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = customTrackElapsed
            } else {
                info[MPNowPlayingInfoPropertyIsLiveStream] = true
            }
            if let trackImg = currentTrackArtworkImage {
                let art = MPMediaItemArtwork(boundsSize: trackImg.size) { _ in trackImg }
                info[MPMediaItemPropertyArtwork] = art
                center.nowPlayingInfo = info
            } else if let customLogo = station.customLogoPath,
                      let customImg = StationLogoLoader.imageFromFilePath(customLogo, maxPixelSize: 512) {
                let art = MPMediaItemArtwork(boundsSize: customImg.size) { _ in customImg }
                info[MPMediaItemPropertyArtwork] = art
                center.nowPlayingInfo = info
            } else if let artwork = CarPlayArtworkRenderer.shared.cachedNowPlayingArtwork(for: station) {
                info[MPMediaItemPropertyArtwork] = artwork
                center.nowPlayingInfo = info
            } else {
                center.nowPlayingInfo = info
                let expectedID = station.id
                CarPlayArtworkRenderer.shared.prepareNowPlayingArtworkAsync(for: station) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        guard let self,
                              self.activeTier == .liveRadio,
                              self.currentStation.id == expectedID,
                              CarPlayArtworkRenderer.shared.cachedNowPlayingArtwork(for: station) != nil else { return }
                        self.updateNowPlayingInfo()
                    }
                }
            }
        }
    }

    private static func resolveClipArtworkImage(_ clip: AudioClip?) -> UIImage? {
        guard let clip else { return nil }
        if let data = clip.embeddedArtworkData, !data.isEmpty, let img = UIImage(data: data) {
            return img
        }
        if let url = clip.artworkURL {
            return StationLogoLoader.imageFromFilePath(url.path, maxPixelSize: 512)
        }
        return nil
    }
}
