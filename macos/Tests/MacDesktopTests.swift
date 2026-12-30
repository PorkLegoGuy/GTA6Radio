import AppKit
import XCTest
@testable import ViceRadioMac

final class MacDesktopTests: XCTestCase {
    func testLegacySettingsAndDesktopRoundTrip() throws {
        var config = try JSONDecoder().decode(MacAppConfig.self, from: Data(#"{"favoriteStationIDs":["flash-fm"],"language":"zh"}"#.utf8))
        XCTAssertFalse(config.desktop.gameMode || config.desktop.favoritesWheel || config.desktop.miniPlayer)
        XCTAssertEqual(config.favoriteStationIDs, ["flash-fm"])
        XCTAssertNotNil(MacHotkeyManager.parseHotkey(config.desktop.shortcut))
        config.desktop.gameMode = true
        config.desktop.miniPlayer = true
        config.desktop.favoritesWheel = true
        config.desktop.origin = CGPoint(x: -420, y: 161)
        config.desktop.clickThrough = true
        config.desktop.pageSize = 16
        let copy = try JSONDecoder().decode(MacAppConfig.self, from: JSONEncoder().encode(config))
        XCTAssertEqual(copy, config)
        XCTAssertEqual(copy.desktop.slots, 16)
    }

    func testScreenAndLayoutBounds() {
        let first = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let second = first.offsetBy(dx: -1920, dy: 0)
        XCTAssertFalse(MacHotkeyManager.coversDisplay(window: first, display: second))
        XCTAssertTrue(MacHotkeyManager.coversDisplay(window: second.insetBy(dx: 2, dy: 2), display: second))
        var p = MacDesktopPreferences()
        XCTAssertTrue(first.contains(p.frame(in: first)))
        p.origin = .init(x: 8400, y: -1000)
        for cover in [true, false] {
            p.coverLayout = cover
            XCTAssertTrue(second.contains(p.frame(in: second)))
        }
        p.opacity = -1
        XCTAssertEqual(p.alpha, 0.35)
        p.opacity = 101
        XCTAssertEqual(p.alpha, 1)
    }

    @MainActor func testMiniPlayerPanelLifecycle() throws {
        guard !NSScreen.screens.isEmpty else { throw XCTSkip("Requires a display") }
        let audio = MacAudioController.shared
        let saved = audio.config.desktop
        let mini = MacMiniPlayer.shared
        defer {
            mini.configure(MacDesktopPreferences(), accepted: true)
            audio.config.desktop = saved
        }
        var prefs = MacDesktopPreferences()
        prefs.miniPlayer = true
        prefs.clickThrough = true
        audio.config.desktop = prefs
        mini.configure(prefs, accepted: true)
        let panel = try XCTUnwrap(NSApp.windows.first { $0 is NSPanel && $0.frame.size == prefs.miniSize && $0.isVisible })
        XCTAssertTrue(panel.ignoresMouseEvents)
        prefs.coverLayout = true
        prefs.clickThrough = false
        audio.config.desktop = prefs
        mini.configure(prefs, accepted: true)
        XCTAssertEqual(panel.frame.size, prefs.miniSize)
        XCTAssertFalse(panel.ignoresMouseEvents)
        mini.configure(prefs, accepted: false)
        XCTAssertFalse(panel.isVisible)
    }

    func testCatalogFiltersAndOrdering() throws {
        let catalog = RadioCatalog.shared
        catalog.applyCustomStations([CustomStationConfig(id: "private-radio", name: "Local FM", folderPath: "/tmp")])
        defer { catalog.applyCustomStations([]) }
        let all = MacFavorite.catalog(catalog.games)
        XCTAssertEqual(all.count, 160)
        let custom = try XCTUnwrap(all.first { $0.id == "private-radio" })
        XCTAssertEqual(custom.game.id, "custom")
        XCTAssertTrue(custom.matches("local fm"))
        let items = MacFavorite.ordered(all, ids: [custom.id, "flash-fm", custom.id, "stale"])
        XCTAssertEqual(items.map(\.id), [custom.id, "flash-fm"])
        XCTAssertTrue(items.last?.matches("闪光") == true)
        var ids = items.map(\.id)
        MacFavorite.move("flash-fm", by: -1, in: &ids)
        XCTAssertEqual(ids, ["flash-fm", custom.id])
    }

    func testWheelPagesWrapAndClamp() {
        for n in [8,12,16] {
            var selection = MacFavoriteSelection()
            XCTAssertEqual(selection.next(-1, count: 0, pageSize: n), 0)
            XCTAssertEqual(selection.next(-1, count: n + 3, pageSize: n), n + 2)
            XCTAssertEqual(selection.next(-1, count: n + 3, pageSize: n, paging: true), n)
            selection.index = n + 2
            XCTAssertEqual(selection.next(1, count: n + 3, pageSize: n, paging: true), 0)
            XCTAssertEqual(selection.next(1, count: 1, pageSize: n), 0)
        }
    }
}
