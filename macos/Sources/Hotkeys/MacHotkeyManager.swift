import AppKit
import Carbon
import CoreGraphics
import Foundation

struct ParsedMacHotkey: Equatable {
    let keyCode: UInt32
    let carbonModifiers: UInt32
}

@MainActor
final class MacHotkeyManager {
    static let shared = MacHotkeyManager()

    private static let hkSignature: OSType = 0x5649_4345 // 'VICE'
    private static let idToggleHud: UInt32 = 1
    private static let idNextStation: UInt32 = 2
    private static let idPrevStation: UInt32 = 3
    private static let idPlayPause: UInt32 = 4
    private static let idSwitchStyle: UInt32 = 5
    private static let idPrevGame: UInt32 = 6
    private static let idNextGame: UInt32 = 7
    private static let idFavorites: UInt32 = 8

    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRefs: [EventHotKeyRef?] = []
    private var topEdgeTimer: Timer?
    private var topEdgeEnteredAt: Date?
    private var holdToggleActive = false

    private init() {
        installCarbonHandler()
    }

    func refreshAll() {
        registerHotkeys()
        syncTopEdgeTimer()
    }

    func syncTopEdgeTimer() {
        topEdgeTimer?.invalidate()
        topEdgeTimer = nil

        let cfg = MacAudioController.shared.config
        guard !cfg.desktop.gameMode, cfg.displayMode == "gta6", cfg.topEdgeTriggerEnabled else {
            topEdgeEnteredAt = nil
            return
        }

        let timer = Timer.scheduledTimer(withTimeInterval: 0.10, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.checkTopEdgeHover()
            }
        }
        timer.tolerance = 0.03
        topEdgeTimer = timer
    }

    private func checkTopEdgeHover() {
        let panel = OverlayPanelController.shared
        guard !panel.isHudVisible else {
            topEdgeEnteredAt = nil
            return
        }
        let cfg = MacAudioController.shared.config
        guard !cfg.desktop.gameMode, cfg.displayMode == "gta6", cfg.topEdgeTriggerEnabled else {
            topEdgeEnteredAt = nil
            return
        }

        let pt = NSEvent.mouseLocation
        guard let scr = NSScreen.screens.first(where: { $0.frame.contains(pt) }) else {
            topEdgeEnteredAt = nil
            return
        }
        if cfg.targetScreen != "cursor", let targetScr = panel.resolvedTargetScreen(), scr != targetScr {
            topEdgeEnteredAt = nil
            return
        }
        if cfg.pauseInFullscreenExclusive && Self.isFullscreenAppActive(on: scr) {
            topEdgeEnteredAt = nil
            return
        }
        let pct = max(15.0, min(100.0, Double(cfg.topEdgeTriggerWidthPct))) / 100.0
        let zoneW = scr.frame.width * pct
        let zoneLeft = scr.frame.minX + (scr.frame.width - zoneW) * 0.5
        let zoneRight = zoneLeft + zoneW
        // Cocoa screen coordinates have Y=maxY at top edge
        let inHotzone = (pt.y >= scr.frame.maxY - 4.0) && (pt.x >= zoneLeft && pt.x <= zoneRight)
        if inHotzone {
            if let entered = topEdgeEnteredAt {
                if Date().timeIntervalSince(entered) * 1000.0 >= Double(cfg.topEdgeHoverDelayMs) {
                    topEdgeEnteredAt = nil
                    panel.showHud(activate: true)
                }
            } else {
                topEdgeEnteredAt = Date()
            }
        } else {
            topEdgeEnteredAt = nil
        }
    }

    private func installCarbonHandler() {
        var specs = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
        ]
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, eventRef, _ -> OSStatus in
                guard let eventRef else { return noErr }
                var hkID = EventHotKeyID()
                let status = GetEventParameter(
                    eventRef,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hkID
                )
                guard status == noErr else { return status }
                let kind = GetEventKind(eventRef)
                Task { @MainActor in
                    MacHotkeyManager.shared.handleHotKeyEvent(id: hkID.id, isRelease: kind == UInt32(kEventHotKeyReleased))
                }
                return noErr
            },
            2,
            &specs,
            nil,
            &eventHandlerRef
        )
    }

    private func registerHotkeys() {
        for ref in hotKeyRefs {
            if let ref { UnregisterEventHotKey(ref) }
        }
        hotKeyRefs.removeAll()

        let cfg = MacAudioController.shared.config
        var mapping: [(UInt32, String)] = [
            (Self.idToggleHud, cfg.hotkeyToggleHud),
            (Self.idNextStation, cfg.hotkeyNextStation),
            (Self.idPrevStation, cfg.hotkeyPrevStation),
            (Self.idPlayPause, cfg.hotkeyPlayPause),
            (Self.idSwitchStyle, cfg.hotkeySwitchStyle),
            (Self.idPrevGame, cfg.hotkeyPrevGame),
            (Self.idNextGame, cfg.hotkeyNextGame)
        ]

        if cfg.desktop.favoritesWheel { mapping.append((Self.idFavorites, cfg.desktop.shortcut)) }
        for (id, spec) in mapping {
            guard let parsed = Self.parseHotkey(spec) else { continue }
            var ref: EventHotKeyRef?
            let hkID = EventHotKeyID(signature: Self.hkSignature, id: id)
            let err = RegisterEventHotKey(parsed.keyCode, parsed.carbonModifiers, hkID, GetApplicationEventTarget(), 0, &ref)
            if err == noErr {
                hotKeyRefs.append(ref)
            }
        }
    }

    private func handleHotKeyEvent(id: UInt32, isRelease: Bool) {
        let audio = MacAudioController.shared
        let panel = OverlayPanelController.shared

        guard audio.config.disclaimerAccepted else { return }
        switch id {
        case Self.idFavorites where !isRelease:
            holdToggleActive = false
            panel.toggleFavorites()
        case Self.idToggleHud:
            if panel.showingFavorites && !isRelease { panel.hideHud() }
            if audio.config.holdToShowHotkey {
                if !isRelease {
                    holdToggleActive = true
                    if !panel.isHudVisible {
                        panel.showHud(activate: true)
                    }
                } else if holdToggleActive {
                    holdToggleActive = false
                    panel.commitHoveredWheelSlotAndHide()
                }
            } else if !isRelease {
                panel.toggleHud()
            }
        case Self.idNextStation where !isRelease:
            if !audio.config.desktop.gameMode && !panel.isHudVisible { panel.showHud(activate: false) }
            audio.stepActive(delta: 1)
        case Self.idPrevStation where !isRelease:
            if !audio.config.desktop.gameMode && !panel.isHudVisible { panel.showHud(activate: false) }
            audio.stepActive(delta: -1)
        case Self.idPlayPause where !isRelease:
            audio.togglePlayPause()
        case Self.idSwitchStyle where !isRelease:
            let next = audio.config.displayMode == "gta6" ? "gta5" : "gta6"
            audio.updateConfig { $0.displayMode = next }
            syncTopEdgeTimer()
            if !audio.config.desktop.gameMode && !panel.isHudVisible { panel.showHud(activate: true) }
        case Self.idPrevGame where !isRelease:
            if !audio.config.desktop.gameMode && !panel.isHudVisible { panel.showHud(activate: false) }
            audio.stepGame(delta: -1)
        case Self.idNextGame where !isRelease:
            if !audio.config.desktop.gameMode && !panel.isHudVisible { panel.showHud(activate: false) }
            audio.stepGame(delta: 1)
        default:
            break
        }
    }

    static func isFullscreenAppActive(on screen: NSScreen) -> Bool {
        guard let frontApp = NSWorkspace.shared.frontmostApplication,
              frontApp.bundleIdentifier != Bundle.main.bundleIdentifier else {
            return false
        }
        // In macOS native fullscreen Space or borderless fullscreen game, the menu bar auto-hides so visibleFrame reaches maxY
        let menuBarHidden = abs(screen.visibleFrame.maxY - screen.frame.maxY) < 1.0
            && abs(screen.visibleFrame.height - screen.frame.height) < 1.0
        // Also check CoreGraphics window bounds for frontmost PID covering >=98% of the screen
        let pid = frontApp.processIdentifier
        guard let infoList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return menuBarHidden
        }
        let originY = NSScreen.screens.first?.frame.maxY ?? 0
        let display = CGRect(x: screen.frame.minX, y: originY - screen.frame.maxY,
                             width: screen.frame.width, height: screen.frame.height)
        for win in infoList {
            guard let ownerPID = win[kCGWindowOwnerPID as String] as? pid_t, ownerPID == pid,
                  let layer = win[kCGWindowLayer as String] as? Int, layer >= 0,
                  let boundsDict = win[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: boundsDict) else {
                continue
            }
            if coversDisplay(window: rect, display: display) {
                return true
            }
        }
        return false
    }

    nonisolated static func coversDisplay(window: CGRect, display: CGRect) -> Bool {
        let overlap = window.intersection(display)
        return !overlap.isNull && overlap.width >= display.width * 0.98 && overlap.height >= display.height * 0.98
    }

    nonisolated static func parseHotkey(_ spec: String) -> ParsedMacHotkey? {
        let parts = spec.split(separator: "+").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !parts.isEmpty else { return nil }

        var mods: UInt32 = 0
        var keyCode: UInt32?

        for p in parts {
            switch p.lowercased() {
            case "cmd", "command", "⌘": mods |= UInt32(cmdKey)
            case "opt", "option", "alt", "⌥": mods |= UInt32(optionKey)
            case "ctrl", "control", "⌃": mods |= UInt32(controlKey)
            case "shift", "⇧": mods |= UInt32(shiftKey)
            default:
                keyCode = carbonKeyCode(for: p)
            }
        }

        guard let resolvedKey = keyCode else { return nil }
        return ParsedMacHotkey(keyCode: resolvedKey, carbonModifiers: mods)
    }

    nonisolated static func formatNSEvent(_ ev: NSEvent, singleKeyOnly: Bool) -> String? {
        let keyName = readableKeyName(for: ev.keyCode, chars: ev.charactersIgnoringModifiers)
        guard let keyName else { return nil }
        if singleKeyOnly {
            return keyName
        }
        var tokens: [String] = []
        if ev.modifierFlags.contains(.control) { tokens.append("Control") }
        if ev.modifierFlags.contains(.option) { tokens.append("Option") }
        if ev.modifierFlags.contains(.shift) { tokens.append("Shift") }
        if ev.modifierFlags.contains(.command) { tokens.append("Command") }
        guard !tokens.isEmpty else { return nil }
        tokens.append(keyName)
        return tokens.joined(separator: "+")
    }

    private nonisolated static func readableKeyName(for keyCode: UInt16, chars: String?) -> String? {
        switch keyCode {
        case 123: return "Left"
        case 124: return "Right"
        case 125: return "Down"
        case 126: return "Up"
        case 49: return "Space"
        case 36: return "Return"
        case 48: return "Tab"
        default:
            if let c = chars?.trimmingCharacters(in: .whitespacesAndNewlines), c.count == 1 {
                return c.uppercased()
            }
            return nil
        }
    }

    private nonisolated static func carbonKeyCode(for token: String) -> UInt32? {
        let table: [String: UInt32] = [
            "a": UInt32(kVK_ANSI_A), "b": UInt32(kVK_ANSI_B), "c": UInt32(kVK_ANSI_C),
            "d": UInt32(kVK_ANSI_D), "e": UInt32(kVK_ANSI_E), "f": UInt32(kVK_ANSI_F),
            "g": UInt32(kVK_ANSI_G), "h": UInt32(kVK_ANSI_H), "i": UInt32(kVK_ANSI_I),
            "j": UInt32(kVK_ANSI_J), "k": UInt32(kVK_ANSI_K), "l": UInt32(kVK_ANSI_L),
            "m": UInt32(kVK_ANSI_M), "n": UInt32(kVK_ANSI_N), "o": UInt32(kVK_ANSI_O),
            "p": UInt32(kVK_ANSI_P), "q": UInt32(kVK_ANSI_Q), "r": UInt32(kVK_ANSI_R),
            "s": UInt32(kVK_ANSI_S), "t": UInt32(kVK_ANSI_T), "u": UInt32(kVK_ANSI_U),
            "v": UInt32(kVK_ANSI_V), "w": UInt32(kVK_ANSI_W), "x": UInt32(kVK_ANSI_X),
            "y": UInt32(kVK_ANSI_Y), "z": UInt32(kVK_ANSI_Z),
            "0": UInt32(kVK_ANSI_0), "1": UInt32(kVK_ANSI_1), "2": UInt32(kVK_ANSI_2),
            "3": UInt32(kVK_ANSI_3), "4": UInt32(kVK_ANSI_4), "5": UInt32(kVK_ANSI_5),
            "6": UInt32(kVK_ANSI_6), "7": UInt32(kVK_ANSI_7), "8": UInt32(kVK_ANSI_8),
            "9": UInt32(kVK_ANSI_9),
            "space": UInt32(kVK_Space), "left": UInt32(kVK_LeftArrow), "arrowleft": UInt32(kVK_LeftArrow),
            "right": UInt32(kVK_RightArrow), "arrowright": UInt32(kVK_RightArrow),
            "up": UInt32(kVK_UpArrow), "arrowup": UInt32(kVK_UpArrow),
            "down": UInt32(kVK_DownArrow), "arrowdown": UInt32(kVK_DownArrow),
            "return": UInt32(kVK_Return), "tab": UInt32(kVK_Tab)
        ]
        return table[token.lowercased()]
    }
}
