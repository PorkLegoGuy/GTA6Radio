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
    @Published private(set) var currentStation: RadioStation = RadioCatalog.shared.playableStations.first ?? .radioOff
    @Published private(set) var lastPlayableStationID: String = RadioCatalog.shared.playableStations.first?.id ?? "flash-fm"
    @Published private(set) var isPlaying: Bool = false
    @Published private(set) var isBuffering: Bool = false

    @Published private(set) var currentTrackTitle: String = LocalizationManager.t("点击播放开始调频", "Press Play to Tune")
    @Published private(set) var currentArtist: String = ""
    @Published private(set) var currentSegmentKind: BroadcastSegmentKind = .off
    @Published private(set) var currentSourceStatus: StationSourceStatus = .builtInDemo

    @Published var activeTier: RadioTier = .liveRadio {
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

    @Published var showBackdropSlideshow: Bool {
        didSet { UserDefaults.standard.set(showBackdropSlideshow, forKey: "gta6.showBackdropSlideshow") }
    }

    @Published var isScrubbingSelector: Bool = false
    @Published var staticFlashCounter: Int = 0

    @Published private(set) var favoriteStationIDs: Set<String> {
        didSet {
            UserDefaults.standard.set(Array(favoriteStationIDs), forKey: "gta6.favorites")
            NotificationCenter.default.post(name: .gta6RadioStateDidChange, object: nil)
        }
    }

    // On-Demand state
    @Published private(set) var currentEpisode: OnDemandEpisode?
    @Published private(set) var episodeElapsed: TimeInterval = 0
    @Published private(set) var episodeDuration: TimeInterval = 0

    // MARK: - Audio Internals
    private let player = AVPlayer()
    private let staticNoise = StaticNoiseGenerator()
    private let demoSynth = ProceduralDemoSynth()
    private let libraryManager = RadioLibraryManager.shared
    private let catalog = RadioCatalog.shared

    private var playerItemObserver: NSKeyValueObservation?
    private var timeControlObserver: NSKeyValueObservation?
    private var endOfItemObserver: NSObjectProtocol?
    private var timelineTimer: Timer?
    private var libraryCancellable: AnyCancellable?
    private var activeSegment: ResolvedBroadcastSegment?
    private var activePlayingURL: URL?
    private var prewarmedAsset: AVURLAsset?
    private var currentClipStartedAt: Date = Date()

    private init() {
        let defaults = UserDefaults.standard
        let savedDisplay = defaults.string(forKey: "gta6.displayMode").flatMap(RadioDisplayMode.init(rawValue:))
        self.displayMode = savedDisplay ?? .gta6Carousel

        let savedCadence = defaults.string(forKey: "gta6.djCadence").flatMap(DJCadence.init(rawValue:))
        self.djCadence = savedCadence ?? .authentic

        let savedWheel = defaults.string(forKey: "gta6.steeringWheelMode").flatMap(SteeringWheelMode.init(rawValue:))
        self.steeringWheelMode = savedWheel ?? .switchStation

        self.staticSFXEnabled = defaults.object(forKey: "gta6.staticSFXEnabled") as? Bool ?? true
        self.showBackdropSlideshow = defaults.object(forKey: "gta6.showBackdropSlideshow") as? Bool ?? true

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

        player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        player.allowsExternalPlayback = true
        timeControlObserver = player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if !self.currentStation.isRadioOff || self.activeTier == .onDemand {
                    self.updateNowPlayingInfo()
                }
            }
        }

        configureAudioSession()
        configureRemoteCommands()
        refreshMetadataPreviewOnly()
        startTimelineTicker()

        libraryCancellable = libraryManager.$libraryRevision
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                guard self.isPlaying,
                      self.activeTier == .liveRadio,
                      !self.currentStation.isRadioOff else {
                    if self.activeTier == .liveRadio {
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
                let latestURL = latestSegment.clip.flatMap { $0.localURL ?? $0.remoteURL }
                if latestStatus != self.currentSourceStatus || latestURL != self.activePlayingURL {
                    self.tuneToStation(self.currentStation, playStatic: false)
                }
            }

        if !ProcessInfo.processInfo.arguments.contains("--no-auto-tune") {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 500_000_000)
                if !self.isPlaying && !self.currentStation.isRadioOff {
                    self.tuneToStation(self.currentStation, playStatic: false)
                }
            }
        }
    }

    // MARK: - Public Controls

    func togglePlayPause() {
        if currentStation.isRadioOff || !isPlaying {
            let target = catalog.station(id: lastPlayableStationID) ?? catalog.playableStations.first ?? .radioOff
            if activeTier == .onDemand, let ep = currentEpisode {
                playEpisode(ep)
            } else {
                tuneToStation(target, playStatic: true)
            }
        } else {
            turnRadioOff()
        }
    }

    func turnRadioOff() {
        HapticManager.shared.heavySwitch()
        stopAllAudio()
        currentStation = .radioOff
        isPlaying = false
        currentTrackTitle = LocalizationManager.t("电台已关闭", "Radio Off")
        currentArtist = LocalizationManager.t("车内广播已静音", "Leonida Audio Muted")
        currentSegmentKind = .off
        currentSourceStatus = .builtInDemo
        updateNowPlayingInfo()
        NotificationCenter.default.post(name: .gta6RadioStateDidChange, object: nil)
    }

    func pausePlayback() {
        guard isPlaying else { return }
        player.pause()
        demoSynth.stop()
        staticNoise.stop()
        isPlaying = false
        isBuffering = false
        updateNowPlayingInfo()
        NotificationCenter.default.post(name: .gta6RadioStateDidChange, object: nil)
    }

    func tuneToStation(_ station: RadioStation, playStatic: Bool = true) {
        if station.isRadioOff {
            turnRadioOff()
            return
        }

        activeTier = .liveRadio
        currentEpisode = nil
        activateAudioSessionForPlayback()
        currentStation = station
        lastPlayableStationID = station.id
        UserDefaults.standard.set(station.id, forKey: "gta6.lastStationID")

        if playStatic {
            staticFlashCounter += 1
            if staticSFXEnabled {
                staticNoise.triggerTuningBurst(duration: 0.24, includeClick: true)
            }
            HapticManager.shared.detent()
        }

        let library = libraryManager.library(for: station.id)
        var segment = BroadcastTimelineEngine.currentSegment(for: station, library: library, cadence: djCadence)
        if !segment.isContinuousRecording,
           (segment.segmentDuration - segment.offsetInSegment) < 3.5,
           let nextSeg = BroadcastTimelineEngine.nextSegment(for: station, library: library, cadence: djCadence) {
            segment = nextSeg
        }

        activeSegment = segment
        currentTrackTitle = segment.title
        currentArtist = segment.artist
        currentSegmentKind = segment.kind
        currentSourceStatus = library?.sourceStatus ?? .builtInDemo
        isPlaying = true
        currentClipStartedAt = Date()

        if let clip = segment.clip, let url = clip.localURL ?? clip.remoteURL {
            demoSynth.stop()
            playAVURL(url, startOffset: segment.offsetInSegment, duration: segment.segmentDuration, isLooping: segment.isContinuousRecording)
            prewarmNextClip(for: station, library: library)
        } else {
            activePlayingURL = nil
            prewarmedAsset = nil
            player.pause()
            player.replaceCurrentItem(with: nil)
            demoSynth.start(genre: station.synthGenre)
        }

        updateNowPlayingInfo()
        NotificationCenter.default.post(name: .gta6RadioStateDidChange, object: nil)
    }

    func stepStation(delta: Int) {
        let ids = catalog.playableStations.map(\.id)
        let currentID = currentStation.isRadioOff ? nil : currentStation.id
        let nextIdx = BroadcastTimelineEngine.stepStation(ids: ids, currentID: currentID, delta: delta)
        guard nextIdx >= 0, nextIdx < catalog.playableStations.count else { return }
        tuneToStation(catalog.playableStations[nextIdx], playStatic: true)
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

    func playEpisode(_ episode: OnDemandEpisode) {
        activeTier = .onDemand
        currentEpisode = episode
        activateAudioSessionForPlayback()
        episodeElapsed = 0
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

        if let url = episode.localFileURL ?? episode.remoteURL {
            demoSynth.stop()
            currentSourceStatus = episode.localFileURL != nil ? .localFiles : .remoteStream
            playAVURL(url, startOffset: 0, duration: episode.duration, isLooping: false)
        } else {
            activePlayingURL = nil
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
        return custom.isEmpty ? catalog.builtInEpisodes : custom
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
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, policy: .longFormAudio, options: [])
            try session.setActive(true)
        } catch {
            try? session.setCategory(.playback, mode: .default, options: [])
            try? session.setActive(true)
        }
        UIApplication.shared.beginReceivingRemoteControlEvents()
    }

    private func configureAudioSession() {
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
            if type == .began {
                self.player.pause()
                self.demoSynth.stop()
            } else if type == .ended {
                if self.isPlaying && !self.currentStation.isRadioOff {
                    self.activateAudioSessionForPlayback()
                    if self.player.currentItem != nil {
                        self.player.play()
                    } else {
                        self.demoSynth.start(genre: self.currentStation.synthGenre)
                    }
                    self.updateNowPlayingInfo()
                }
            }
        }

        NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self else { return }
            guard let info = note.userInfo,
                  let reasonRaw = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw),
                  reason == .oldDeviceUnavailable else { return }
            Task { @MainActor [weak self] in
                self?.pausePlayback()
            }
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
                guard let self else { return }
                if !self.isPlaying {
                    self.activateAudioSessionForPlayback()
                    if !self.currentStation.isRadioOff, self.player.currentItem != nil, self.activeTier == .liveRadio {
                        self.tuneToStation(self.currentStation, playStatic: false)
                    } else if self.activeTier == .onDemand, self.player.currentItem != nil {
                        self.isPlaying = true
                        self.player.playImmediately(atRate: 1.0)
                        self.updateNowPlayingInfo()
                        NotificationCenter.default.post(name: .gta6RadioStateDidChange, object: nil)
                    } else {
                        self.togglePlayPause()
                    }
                }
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
                    self.activateAudioSessionForPlayback()
                    if !self.currentStation.isRadioOff, self.activeTier == .liveRadio {
                        self.tuneToStation(self.currentStation, playStatic: false)
                    } else if self.activeTier == .onDemand, self.player.currentItem != nil {
                        self.isPlaying = true
                        self.player.playImmediately(atRate: 1.0)
                        self.updateNowPlayingInfo()
                        NotificationCenter.default.post(name: .gta6RadioStateDidChange, object: nil)
                    } else {
                        self.togglePlayPause()
                    }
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

        if steeringWheelMode == .switchStation {
            stepStation(delta: delta)
        } else {
            // Re-tune current station cleanly (advance segment in multi-file mode or refresh)
            tuneToStation(currentStation, playStatic: true)
        }
    }

    // MARK: - AVPlayer & Timeline Loop

    private func playAVURL(_ url: URL, startOffset: TimeInterval, duration: TimeInterval, isLooping: Bool) {
        playerItemObserver?.invalidate()
        if let endOfItemObserver {
            NotificationCenter.default.removeObserver(endOfItemObserver)
        }

        activePlayingURL = url
        let item = AVPlayerItem(url: url)
        item.preferredForwardBufferDuration = 2.5
        item.canUseNetworkResourcesForLiveStreamingWhilePaused = true

        let resolvedOffset = BroadcastTimelineEngine.catchUp(
            start: startOffset,
            elapsedMs: 0,
            duration: max(1, duration),
            loop: isLooping
        )
        isBuffering = true
        player.automaticallyWaitsToMinimizeStalling = false
        player.replaceCurrentItem(with: item)

        if resolvedOffset > 1.5 {
            let earlyTarget = CMTime(seconds: resolvedOffset, preferredTimescale: 600)
            let tol = CMTime(seconds: 1.0, preferredTimescale: 600)
            item.seek(to: earlyTarget, toleranceBefore: tol, toleranceAfter: tol, completionHandler: nil)
        }

        playerItemObserver = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
            Task { @MainActor [weak self] in
                guard let self, observedItem === self.player.currentItem else { return }
                switch observedItem.status {
                case .readyToPlay:
                    self.isBuffering = false
                    if self.isPlaying {
                        self.player.playImmediately(atRate: 1.0)
                        self.updateNowPlayingInfo()
                    }
                case .failed:
                    self.isBuffering = false
                    if self.isPlaying && !self.currentStation.isRadioOff {
                        if self.activeTier == .liveRadio,
                           self.libraryManager.useGTAMusicFunSource,
                           !url.isFileURL,
                           let fallbackURL = self.currentStation.defaultStreamURL,
                           url != fallbackURL {
                            let offset = BroadcastTimelineEngine.liveOffset(duration: max(self.currentStation.duration, 1))
                            self.playAVURL(
                                fallbackURL,
                                startOffset: offset,
                                duration: self.currentStation.duration,
                                isLooping: true
                            )
                        } else {
                            // Fallback gracefully to procedural demo synth so driving audio never dies silently
                            self.activePlayingURL = nil
                            self.demoSynth.start(genre: self.currentStation.synthGenre)
                            self.currentSourceStatus = .builtInDemo
                        }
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
                guard let self else { return }
                if self.activeTier == .liveRadio && self.isPlaying && !self.currentStation.isRadioOff {
                    self.tuneToStation(self.currentStation, playStatic: false)
                } else if self.activeTier == .onDemand {
                    self.handleRemoteStep(delta: 1)
                }
            }
        }
    }

    private func prewarmNextClip(for station: RadioStation, library: StationAudioLibrary?) {
        guard let next = BroadcastTimelineEngine.nextSegment(for: station, library: library, cadence: djCadence),
              let url = next.clip?.localURL ?? next.clip?.remoteURL,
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
        playerItemObserver?.invalidate()
        playerItemObserver = nil
        activePlayingURL = nil
        prewarmedAsset = nil
        isBuffering = false
        player.pause()
        player.replaceCurrentItem(with: nil)
        demoSynth.stop()
        staticNoise.stop()
    }

    private func refreshMetadataPreviewOnly() {
        guard !currentStation.isRadioOff else { return }
        let library = libraryManager.library(for: currentStation.id)
        let segment = BroadcastTimelineEngine.currentSegment(for: currentStation, library: library, cadence: djCadence)
        currentTrackTitle = segment.title
        currentArtist = segment.artist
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
        let library = libraryManager.library(for: currentStation.id)
        let latest = BroadcastTimelineEngine.currentSegment(for: currentStation, library: library, cadence: djCadence)

        if latest.title != currentTrackTitle || latest.artist != currentArtist || latest.kind != currentSegmentKind {
            currentTrackTitle = latest.title
            currentArtist = latest.artist
            currentSegmentKind = latest.kind
            updateNowPlayingInfo()
            NotificationCenter.default.post(name: .gta6RadioStateDidChange, object: nil)
        }
    }

    func refreshNowPlayingOnBackground() {
        guard isPlaying else { return }
        activateAudioSessionForPlayback()
        updateNowPlayingInfo()
    }

    private func updateNowPlayingInfo() {
        let center = MPNowPlayingInfoCenter.default()
        if currentStation.isRadioOff && activeTier == .liveRadio {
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
            if let artwork = CarPlayArtworkRenderer.shared.nowPlayingArtwork(forEpisode: ep) {
                info[MPMediaItemPropertyArtwork] = artwork
            }
        } else {
            info[MPMediaItemPropertyTitle] = currentTrackTitle
            info[MPMediaItemPropertyArtist] = currentStation.isRadioOff
                ? "Leonida Radio"
                : "\(currentStation.name) (\(currentStation.frequency)) • \(currentArtist)"
            info[MPMediaItemPropertyAlbumTitle] = currentStation.isRadioOff ? "Vice Radio" : currentStation.name
            info[MPNowPlayingInfoPropertyIsLiveStream] = true
            if let artwork = CarPlayArtworkRenderer.shared.nowPlayingArtwork(for: currentStation) {
                info[MPMediaItemPropertyArtwork] = artwork
            }
        }
        center.nowPlayingInfo = info
    }
}
