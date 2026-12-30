import Foundation
import ServiceManagement

enum MacStationNames {
    static let zhNames: [String: String] = [
        "flash-fm": "闪光 FM",
        "cocoteo-fm": "可可特奥 FM",
        "dirty-south-classics": "南方嘻哈经典",
        "back-country-radio": "乡村公路电台",
        "afrobank-fm": "非洲银行 FM",
        "the-chamber-106-6": "密室 106.6",
        "vice-city-fm": "罪恶都市 FM",
        "v-rock": "V-ROCK 摇滚电台",
        "emotion-98-3": "情感 98.3",
        "vcrr": "罪恶都市说唱电台",
        "honey-fm": "蜂蜜 FM",
        "stockyard-fm": "畜牧场 FM",
        "worldwide-fm": "放眼世界 FM",
        "circoloco-records-radio": "Circoloco 唱片电台",
        "kaleidoscope-fm": "万花筒 FM",
        "radio-la-ola": "海浪电台",
        "radio-on-u": "On-U 雷鬼电台",
        "gloriana-blues-radio": "葛罗利安纳蓝调电台",
        "leonida-jazz-radio": "雷奥奈达爵士电台",
        "symphony-fm": "交响乐 FM",
        "the-vault-radio": "避世窟",
        "wktt": "WKTT 脱口秀",
        "the-wipe": "The Wipe 午夜访谈"
    ]

    static func displayName(for station: RadioStation, isChinese: Bool) -> String {
        guard isChinese else { return station.name }
        return zhNames[station.id] ?? station.name
    }

    static func formatKeycap(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        switch trimmed {
        case "", "ArrowLeft", "Left": return "←"
        case "ArrowRight", "Right": return "→"
        case "ArrowUp", "Up": return "↑"
        case "ArrowDown", "Down": return "↓"
        case "Space", " ": return "␣"
        default:
            return trimmed.count == 1 ? trimmed.uppercased() : trimmed
        }
    }
}

struct MacAppConfig: Codable, Equatable {
    var language: String
    var displayMode: String // "gta6" | "gta5"
    var djCadence: String   // "authentic" | "frequent" | "musicOnly"
    var staticSFXEnabled: Bool
    var djVoiceOverMixEnabled: Bool
    var autoVolumeLevelingEnabled: Bool
    var useGTAMusicFunSource: Bool
    var trialSourceBaseURL: String
    var useCustomRemoteSource: Bool
    var remoteManifestOrBaseURL: String
    var autoCacheEnabled: Bool
    var volume: Double
    var lastGameID: String
    var lastStationID: String
    var lastStationByGame: [String: String]
    var favoriteStationIDs: [String]
    var packFolders: [String]
    var importedFiles: [String]

    // Desktop Overlay & Hotkey Settings
    var topEdgeTriggerEnabled: Bool
    var topEdgeTriggerWidthPct: Int
    var topEdgeHoverDelayMs: Int
    var autoHideEnabled: Bool
    var autoHideDelayMs: Int
    var holdToShowHotkey: Bool
    var backdropDim: Double
    var launchAtStartup: Bool
    var autoPlayOnLaunch: Bool

    // Global Hotkeys
    var hotkeyToggleHud: String
    var hotkeyNextStation: String
    var hotkeyPrevStation: String
    var hotkeyPlayPause: String
    var hotkeySwitchStyle: String

    // In-HUD Station Switch Keys
    var hudPrevKey: String
    var hudNextKey: String
    var disclaimerAccepted: Bool

    // v1.0.18: Self Radio, Multi-Monitor, Fullscreen Guard & Era Switch Hotkeys
    var customStations: [CustomStationConfig]
    var targetScreen: String // "primary" | "cursor" | screen localizedName/number
    var pauseInFullscreenExclusive: Bool
    var hotkeyPrevGame: String
    var desktop = MacDesktopPreferences()
    var hotkeyNextGame: String

    init(
        language: String,
        displayMode: String,
        djCadence: String,
        staticSFXEnabled: Bool,
        djVoiceOverMixEnabled: Bool,
        autoVolumeLevelingEnabled: Bool,
        useGTAMusicFunSource: Bool,
        trialSourceBaseURL: String = "https://audio.gtamusic.fun/stations",
        useCustomRemoteSource: Bool,
        remoteManifestOrBaseURL: String,
        autoCacheEnabled: Bool,
        volume: Double,
        lastGameID: String = "vi",
        lastStationID: String,
        lastStationByGame: [String: String] = ["vi": "flash-fm"],
        favoriteStationIDs: [String],
        packFolders: [String],
        importedFiles: [String],
        topEdgeTriggerEnabled: Bool,
        topEdgeTriggerWidthPct: Int,
        topEdgeHoverDelayMs: Int,
        autoHideEnabled: Bool,
        autoHideDelayMs: Int,
        holdToShowHotkey: Bool,
        backdropDim: Double,
        launchAtStartup: Bool,
        autoPlayOnLaunch: Bool,
        hotkeyToggleHud: String,
        hotkeyNextStation: String,
        hotkeyPrevStation: String,
        hotkeyPlayPause: String,
        hotkeySwitchStyle: String,
        hudPrevKey: String,
        hudNextKey: String,
        disclaimerAccepted: Bool,
        customStations: [CustomStationConfig] = [],
        targetScreen: String = "primary",
        pauseInFullscreenExclusive: Bool = true,
        hotkeyPrevGame: String = "Option+Up",
        hotkeyNextGame: String = "Option+Down"
    ) {
        self.language = language
        self.displayMode = displayMode
        self.djCadence = djCadence
        self.staticSFXEnabled = staticSFXEnabled
        self.djVoiceOverMixEnabled = djVoiceOverMixEnabled
        self.autoVolumeLevelingEnabled = autoVolumeLevelingEnabled
        self.useGTAMusicFunSource = useGTAMusicFunSource
        self.trialSourceBaseURL = trialSourceBaseURL
        self.useCustomRemoteSource = useCustomRemoteSource
        self.remoteManifestOrBaseURL = remoteManifestOrBaseURL
        self.autoCacheEnabled = autoCacheEnabled
        self.volume = volume
        self.lastGameID = lastGameID
        self.lastStationID = lastStationID
        self.lastStationByGame = lastStationByGame
        self.favoriteStationIDs = favoriteStationIDs
        self.packFolders = packFolders
        self.importedFiles = importedFiles
        self.topEdgeTriggerEnabled = topEdgeTriggerEnabled
        self.topEdgeTriggerWidthPct = topEdgeTriggerWidthPct
        self.topEdgeHoverDelayMs = topEdgeHoverDelayMs
        self.autoHideEnabled = autoHideEnabled
        self.autoHideDelayMs = autoHideDelayMs
        self.holdToShowHotkey = holdToShowHotkey
        self.backdropDim = backdropDim
        self.launchAtStartup = launchAtStartup
        self.autoPlayOnLaunch = autoPlayOnLaunch
        self.hotkeyToggleHud = hotkeyToggleHud
        self.hotkeyNextStation = hotkeyNextStation
        self.hotkeyPrevStation = hotkeyPrevStation
        self.hotkeyPlayPause = hotkeyPlayPause
        self.hotkeySwitchStyle = hotkeySwitchStyle
        self.hudPrevKey = hudPrevKey
        self.hudNextKey = hudNextKey
        self.disclaimerAccepted = disclaimerAccepted
        self.customStations = customStations
        self.targetScreen = targetScreen
        self.pauseInFullscreenExclusive = pauseInFullscreenExclusive
        self.hotkeyPrevGame = hotkeyPrevGame
        self.hotkeyNextGame = hotkeyNextGame
    }

    init(from decoder: Decoder) throws {
        let d = MacAppConfig.makeDefault()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        desktop = try c.decodeIfPresent(MacDesktopPreferences.self, forKey: .desktop) ?? d.desktop
        language = try c.decodeIfPresent(String.self, forKey: .language) ?? d.language
        displayMode = try c.decodeIfPresent(String.self, forKey: .displayMode) ?? d.displayMode
        djCadence = try c.decodeIfPresent(String.self, forKey: .djCadence) ?? d.djCadence
        staticSFXEnabled = try c.decodeIfPresent(Bool.self, forKey: .staticSFXEnabled) ?? d.staticSFXEnabled
        djVoiceOverMixEnabled = try c.decodeIfPresent(Bool.self, forKey: .djVoiceOverMixEnabled) ?? d.djVoiceOverMixEnabled
        autoVolumeLevelingEnabled = try c.decodeIfPresent(Bool.self, forKey: .autoVolumeLevelingEnabled) ?? d.autoVolumeLevelingEnabled
        useGTAMusicFunSource = try c.decodeIfPresent(Bool.self, forKey: .useGTAMusicFunSource) ?? d.useGTAMusicFunSource
        useCustomRemoteSource = try c.decodeIfPresent(Bool.self, forKey: .useCustomRemoteSource) ?? d.useCustomRemoteSource
        remoteManifestOrBaseURL = try c.decodeIfPresent(String.self, forKey: .remoteManifestOrBaseURL) ?? d.remoteManifestOrBaseURL
        autoCacheEnabled = try c.decodeIfPresent(Bool.self, forKey: .autoCacheEnabled) ?? d.autoCacheEnabled
        volume = try c.decodeIfPresent(Double.self, forKey: .volume) ?? d.volume
        lastStationID = try c.decodeIfPresent(String.self, forKey: .lastStationID) ?? d.lastStationID
        favoriteStationIDs = try c.decodeIfPresent([String].self, forKey: .favoriteStationIDs) ?? d.favoriteStationIDs
        packFolders = try c.decodeIfPresent([String].self, forKey: .packFolders) ?? d.packFolders
        importedFiles = try c.decodeIfPresent([String].self, forKey: .importedFiles) ?? d.importedFiles
        topEdgeTriggerEnabled = try c.decodeIfPresent(Bool.self, forKey: .topEdgeTriggerEnabled) ?? d.topEdgeTriggerEnabled
        topEdgeTriggerWidthPct = try c.decodeIfPresent(Int.self, forKey: .topEdgeTriggerWidthPct) ?? d.topEdgeTriggerWidthPct
        topEdgeHoverDelayMs = try c.decodeIfPresent(Int.self, forKey: .topEdgeHoverDelayMs) ?? d.topEdgeHoverDelayMs
        autoHideEnabled = try c.decodeIfPresent(Bool.self, forKey: .autoHideEnabled) ?? d.autoHideEnabled
        autoHideDelayMs = try c.decodeIfPresent(Int.self, forKey: .autoHideDelayMs) ?? d.autoHideDelayMs
        holdToShowHotkey = try c.decodeIfPresent(Bool.self, forKey: .holdToShowHotkey) ?? d.holdToShowHotkey
        backdropDim = try c.decodeIfPresent(Double.self, forKey: .backdropDim) ?? d.backdropDim
        launchAtStartup = try c.decodeIfPresent(Bool.self, forKey: .launchAtStartup) ?? d.launchAtStartup
        autoPlayOnLaunch = try c.decodeIfPresent(Bool.self, forKey: .autoPlayOnLaunch) ?? d.autoPlayOnLaunch
        hotkeyToggleHud = try c.decodeIfPresent(String.self, forKey: .hotkeyToggleHud) ?? d.hotkeyToggleHud
        hotkeyNextStation = try c.decodeIfPresent(String.self, forKey: .hotkeyNextStation) ?? d.hotkeyNextStation
        hotkeyPrevStation = try c.decodeIfPresent(String.self, forKey: .hotkeyPrevStation) ?? d.hotkeyPrevStation
        hotkeyPlayPause = try c.decodeIfPresent(String.self, forKey: .hotkeyPlayPause) ?? d.hotkeyPlayPause
        hotkeySwitchStyle = try c.decodeIfPresent(String.self, forKey: .hotkeySwitchStyle) ?? d.hotkeySwitchStyle
        hudPrevKey = try c.decodeIfPresent(String.self, forKey: .hudPrevKey) ?? d.hudPrevKey
        hudNextKey = try c.decodeIfPresent(String.self, forKey: .hudNextKey) ?? d.hudNextKey
        disclaimerAccepted = try c.decodeIfPresent(Bool.self, forKey: .disclaimerAccepted) ?? false
        trialSourceBaseURL = try c.decodeIfPresent(String.self, forKey: .trialSourceBaseURL) ?? d.trialSourceBaseURL
        lastGameID = try c.decodeIfPresent(String.self, forKey: .lastGameID) ?? d.lastGameID
        lastStationByGame = try c.decodeIfPresent([String: String].self, forKey: .lastStationByGame) ?? d.lastStationByGame
        customStations = try c.decodeIfPresent([CustomStationConfig].self, forKey: .customStations) ?? d.customStations
        targetScreen = try c.decodeIfPresent(String.self, forKey: .targetScreen) ?? d.targetScreen
        pauseInFullscreenExclusive = try c.decodeIfPresent(Bool.self, forKey: .pauseInFullscreenExclusive) ?? d.pauseInFullscreenExclusive
        hotkeyPrevGame = try c.decodeIfPresent(String.self, forKey: .hotkeyPrevGame) ?? d.hotkeyPrevGame
        hotkeyNextGame = try c.decodeIfPresent(String.self, forKey: .hotkeyNextGame) ?? d.hotkeyNextGame
    }

    static func makeDefault() -> MacAppConfig {
        let preferred = Locale.preferredLanguages.first?.lowercased() ?? "zh"
        let lang = preferred.hasPrefix("zh") ? "zh" : "en"
        return MacAppConfig(
            language: lang,
            displayMode: "gta6",
            djCadence: DJCadence.authentic.rawValue,
            staticSFXEnabled: true,
            djVoiceOverMixEnabled: true,
            autoVolumeLevelingEnabled: true,
            useGTAMusicFunSource: true,
            trialSourceBaseURL: "https://audio.gtamusic.fun/stations",
            useCustomRemoteSource: false,
            remoteManifestOrBaseURL: "",
            autoCacheEnabled: false,
            volume: 0.85,
            lastGameID: "vi",
            lastStationID: "flash-fm",
            lastStationByGame: ["vi": "flash-fm"],
            favoriteStationIDs: [],
            packFolders: [],
            importedFiles: [],
            topEdgeTriggerEnabled: true,
            topEdgeTriggerWidthPct: 55,
            topEdgeHoverDelayMs: 110,
            autoHideEnabled: true,
            autoHideDelayMs: 4500,
            holdToShowHotkey: true,
            backdropDim: 0.36,
            launchAtStartup: false,
            autoPlayOnLaunch: true,
            hotkeyToggleHud: "Option+R",
            hotkeyNextStation: "Option+Right",
            hotkeyPrevStation: "Option+Left",
            hotkeyPlayPause: "Option+Space",
            hotkeySwitchStyle: "Option+Shift+G",
            hudPrevKey: "ArrowLeft",
            hudNextKey: "ArrowRight",
            disclaimerAccepted: false
        )
    }

    var resolvedCadence: DJCadence {
        DJCadence(rawValue: djCadence) ?? .authentic
    }

    var isChinese: Bool {
        language == "zh"
    }
}

enum MacConfigStore {
    private static let testDirectory = FileManager.default.temporaryDirectory
        .appendingPathComponent("ViceRadioTests-" + UUID().uuidString, isDirectory: true)

    static var appSupportDir: URL {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return testDirectory }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("ViceRadio", isDirectory: true)
    }

    static var defaultPacksDir: URL {
        appSupportDir.appendingPathComponent("RadioPacks", isDirectory: true)
    }

    static var cacheDir: URL {
        appSupportDir.appendingPathComponent("Cache", isDirectory: true)
    }

    static var oggTranscodeCacheDir: URL {
        appSupportDir.appendingPathComponent("OggCache", isDirectory: true)
    }

    static var configURL: URL {
        appSupportDir.appendingPathComponent("config.json")
    }

    static func ensureDirectories() {
        let fm = FileManager.default
        try? fm.createDirectory(at: appSupportDir, withIntermediateDirectories: true)
        try? fm.createDirectory(at: defaultPacksDir, withIntermediateDirectories: true)
        try? fm.createDirectory(at: cacheDir, withIntermediateDirectories: true)
    }

    static func load() -> MacAppConfig {
        ensureDirectories()
        guard let data = try? Data(contentsOf: configURL),
              let decoded = try? JSONDecoder().decode(MacAppConfig.self, from: data) else {
            let fallback = MacAppConfig.makeDefault()
            save(fallback)
            return fallback
        }
        return decoded
    }

    static func save(_ config: MacAppConfig) {
        ensureDirectories()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(config) {
            try? data.write(to: configURL, options: .atomic)
        }
    }

    @discardableResult
    static func applyLaunchAtLogin(_ enabled: Bool) -> Bool {
        guard #available(macOS 13.0, *) else { return false }
        let service = SMAppService.mainApp
        do {
            if enabled {
                if service.status != .enabled {
                    try service.register()
                }
            } else {
                if service.status == .enabled {
                    try service.unregister()
                }
            }
            return true
        } catch {
            return false
        }
    }
}
