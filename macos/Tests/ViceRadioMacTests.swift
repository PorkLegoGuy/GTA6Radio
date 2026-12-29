import Carbon
import XCTest
@testable import ViceRadioMac

final class ViceRadioMacTests: XCTestCase {

    func testMacArtworkIncludesAllGamesStationsAndPodcasts() {
        let cache = MacLogoCache.shared
        for game in RadioCatalog.shared.games {
            XCTAssertNotNil(cache.image(atAssetPath: game.logoAsset), game.id)
            for station in game.stations where !station.isRadioOff {
                XCTAssertNotNil(cache.image(for: station), station.id)
            }
        }
        for episode in RadioCatalog.shared.builtInEpisodes {
            XCTAssertNotNil(cache.image(named: episode.artworkName), episode.id)
        }
        XCTAssertNotNil(cache.image(atAssetPath: "StationLogos/app-brand-mark.png"))
    }

    func testCatalogLoadsAll23StationsAnd7OfficialPodcasts() {
        let catalog = RadioCatalog.shared
        XCTAssertEqual(catalog.playableStations.count, 23)
        XCTAssertEqual(catalog.builtInEpisodes.count, 7)

        for ep in catalog.builtInEpisodes {
            XCTAssertNotNil(ep.remoteURL)
            XCTAssertNotNil(ep.fallbackRemoteURL)
            XCTAssertTrue(ep.remoteURL?.absoluteString.hasPrefix("https://audio.gtamusic.fun/stations/") == true)
        }
    }

    @MainActor
    func testWheelSlotsTotal30MatchingWindows() {
        let ctrl = MacAudioController.shared
        let prevGame = ctrl.currentGame
        defer { ctrl.selectGame(prevGame, autoPlay: false) }
        ctrl.selectGame(RadioCatalog.shared.defaultGame, autoPlay: false)
        XCTAssertEqual(ctrl.wheelSlots.count, 30)
        XCTAssertEqual(ctrl.wheelSlots.filter { !$0.isEpisode }.count, 23)
        XCTAssertEqual(ctrl.wheelSlots.filter { $0.isEpisode }.count, 7)
    }

    func testConfigDefaultsAndJSONRoundTrip() throws {
        let def = MacAppConfig.makeDefault()
        XCTAssertEqual(def.hotkeyToggleHud, "Option+R")
        XCTAssertEqual(def.displayMode, "gta6")
        XCTAssertEqual(def.backdropDim, 0.36, accuracy: 0.001)
        XCTAssertTrue(def.remoteManifestOrBaseURL.isEmpty)
        XCTAssertFalse(def.disclaimerAccepted)

        let data = try JSONEncoder().encode(def)
        let decoded = try JSONDecoder().decode(MacAppConfig.self, from: data)
        XCTAssertEqual(def, decoded)

        // Ensure legacy config JSON missing `disclaimerAccepted` decodes cleanly as false
        let legacyDict = ["language": "zh", "displayMode": "gta6"]
        let legacyData = try JSONSerialization.data(withJSONObject: legacyDict)
        let legacyDecoded = try JSONDecoder().decode(MacAppConfig.self, from: legacyData)
        XCTAssertFalse(legacyDecoded.disclaimerAccepted)
    }

    @MainActor
    func testOnDemandPodcastTierSteppingCyclesAll7Podcasts() {
        let ctrl = MacAudioController.shared
        let prevGame = ctrl.currentGame
        defer { ctrl.selectGame(prevGame, autoPlay: false) }
        ctrl.selectGame(RadioCatalog.shared.defaultGame, autoPlay: false)
        let previousConfig = ctrl.config
        defer { ctrl.config = previousConfig }
        ctrl.config.displayMode = "gta6"
        ctrl.config.staticSFXEnabled = false
        ctrl.config.useCustomRemoteSource = false
        ctrl.config.useGTAMusicFunSource = true
        ctrl.config.trialSourceBaseURL = MacConfigStore.appSupportDir.absoluteString
        ctrl.setHudTier(.onDemand)
        XCTAssertEqual(ctrl.hudTier, .onDemand)
        XCTAssertEqual(ctrl.stripItems.count, 7)

        let firstID = ctrl.currentEpisode?.id
        XCTAssertEqual(firstID, "drunk-kings")
        ctrl.stepActive(delta: 1)
        XCTAssertEqual(ctrl.currentEpisode?.id, "final-act")
        ctrl.stepActive(delta: -2)
        XCTAssertEqual(ctrl.currentEpisode?.id, "thrillbilly-mud-club-radio")
        ctrl.turnRadioOff()
    }

    func testHotkeyParserParsesOptionAndModifiers() {
        let optR = MacHotkeyManager.parseHotkey("Option+R")
        XCTAssertNotNil(optR)
        XCTAssertEqual(optR?.keyCode, UInt32(kVK_ANSI_R))
        XCTAssertEqual(optR?.carbonModifiers, UInt32(optionKey))

        let cmdShiftG = MacHotkeyManager.parseHotkey("Command+Shift+G")
        XCTAssertNotNil(cmdShiftG)
        XCTAssertEqual(cmdShiftG?.keyCode, UInt32(kVK_ANSI_G))
        XCTAssertEqual(cmdShiftG?.carbonModifiers, UInt32(cmdKey | shiftKey))

        XCTAssertNil(MacHotkeyManager.parseHotkey(""))
    }

    func testLocalPackScannerSlugResolution() {
        XCTAssertEqual(MacLocalPackScanner.resolveStationSlug(for: ["RadioPacks", "Flash FM", "track.m4a"]), "flash-fm")
        XCTAssertEqual(MacLocalPackScanner.resolveStationSlug(for: ["RadioPacks", "v-rock", "song.ogg"]), "v-rock")
        XCTAssertEqual(MacLocalPackScanner.resolveStationSlug(for: ["RadioPacks", "wktt", "DJ & Idents", "id.m4a"]), "wktt")
    }

    func testV1018ConfigAndSelfRadioCatalogMerge() {
        defer { RadioCatalog.shared.applyCustomStations([]) }
        let def = MacAppConfig.makeDefault()
        XCTAssertEqual(def.targetScreen, "primary")
        XCTAssertTrue(def.pauseInFullscreenExclusive)
        XCTAssertEqual(def.hotkeyPrevGame, "Option+Up")
        XCTAssertEqual(def.hotkeyNextGame, "Option+Down")
        XCTAssertNotNil(MacHotkeyManager.parseHotkey(def.hotkeyPrevGame))
        XCTAssertNotNil(MacHotkeyManager.parseHotkey(def.hotkeyNextGame))

        let cs = CustomStationConfig(id: "custom-mac", name: "Mac Self FM", frequency: "107.9 FM", folderPath: "/tmp", shuffle: false)
        RadioCatalog.shared.applyCustomStations([cs])
        XCTAssertEqual(RadioCatalog.shared.playableStations.count, 24)
        XCTAssertEqual(RadioCatalog.shared.game(id: "custom")?.stations.first?.name, "Mac Self FM")
    }

    func testCacheValidatorRejectsTruncatedStubFile() throws {
        let testStationID = "unit-test-cache-stub"
        let stubURL = MacConfigStore.cacheDir.appendingPathComponent("\(testStationID).m4a")
        defer { try? FileManager.default.removeItem(at: stubURL) }
        try FileManager.default.createDirectory(at: MacConfigStore.cacheDir, withIntermediateDirectories: true)
        try Data(repeating: 0x41, count: 1024).write(to: stubURL)
        XCTAssertNil(MacLocalPackScanner.cachedAudioURL(forStationID: testStationID))
    }
}
