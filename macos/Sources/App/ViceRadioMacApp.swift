import AppKit
import Combine

@main
@MainActor
final class ViceRadioMacAppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private let desktopItem = NSMenuItem()
    private let favoritesItem = NSMenuItem()
    private let miniItem = NSMenuItem()
    private let quietItem = NSMenuItem()
    private var menuSettingsItem: NSMenuItem?
    private var menuToggleHudItem: NSMenuItem?
    private var menuPlayPauseItem: NSMenuItem?
    private var menuPrevItem: NSMenuItem?
    private var menuNextItem: NSMenuItem?
    private var menuStyleGta6Item: NSMenuItem?
    private var menuStyleGta5Item: NSMenuItem?
    private var menuMonitorItem: NSMenuItem?
    private var menuSleepTimerItem: NSMenuItem?
    private var menuSleepCancelItem: NSMenuItem?
    private var menuStartupItem: NSMenuItem?
    private var menuQuitItem: NSMenuItem?
    private var cancellables: Set<AnyCancellable> = []

    static func main() {
        let app = NSApplication.shared
        let delegate = ViceRadioMacAppDelegate()
        app.delegate = delegate
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        if !isRunningTests, let myId = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: myId).filter { $0 != .current }
            if !others.isEmpty {
                NSApp.terminate(nil)
                return
            }
        }

        NSApp.setActivationPolicy(.accessory)

        let audio = MacAudioController.shared
        _ = OverlayPanelController.shared
        if !isRunningTests {
            MacHotkeyManager.shared.refreshAll()
            MacMiniPlayer.shared.start(audio)
        }

        setupMenuBar()
        bindStateUpdates(audio: audio)

        if !isRunningTests {
            if !audio.config.disclaimerAccepted {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    OverlayPanelController.shared.showDisclaimer()
                }
            } else if audio.config.autoPlayOnLaunch {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    if !audio.isPlaying {
                        audio.tuneToStation(audio.currentStation, playStatic: false)
                    }
                }
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        MacSettingsWindowController.shared.show()
        return true
    }

    private func setupMenuBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let btn = item.button {
            if let sym = NSImage(systemSymbolName: "dot.radiowaves.left.and.right", accessibilityDescription: "Vice Radio") {
                sym.isTemplate = true
                btn.image = sym
            } else {
                btn.title = "VR"
            }
            btn.toolTip = "Vice Radio"
        }

        let menu = NSMenu()
        let miSettings = NSMenuItem(title: "", action: #selector(openSettings), keyEquivalent: ",")
        miSettings.target = self
        menuSettingsItem = miSettings

        let miToggleHud = NSMenuItem(title: "", action: #selector(toggleHud), keyEquivalent: "")
        miToggleHud.target = self
        menuToggleHudItem = miToggleHud

        let miPlayPause = NSMenuItem(title: "", action: #selector(togglePlayPause), keyEquivalent: "")
        miPlayPause.target = self
        menuPlayPauseItem = miPlayPause

        let miPrev = NSMenuItem(title: "", action: #selector(prevStation), keyEquivalent: "")
        miPrev.target = self
        menuPrevItem = miPrev

        let miNext = NSMenuItem(title: "", action: #selector(nextStation), keyEquivalent: "")
        miNext.target = self
        menuNextItem = miNext

        let miGta6 = NSMenuItem(title: "", action: #selector(switchToGta6), keyEquivalent: "")
        miGta6.target = self
        menuStyleGta6Item = miGta6

        let miGta5 = NSMenuItem(title: "", action: #selector(switchToGta5), keyEquivalent: "")
        miGta5.target = self
        menuStyleGta5Item = miGta5

        let miMonitor = NSMenuItem(title: "Display Monitor", action: nil, keyEquivalent: "")
        miMonitor.submenu = NSMenu()
        menuMonitorItem = miMonitor

        let miSleep = NSMenuItem(title: "Sleep Timer", action: nil, keyEquivalent: "")
        let sleepMenu = NSMenu()
        for mins in [15, 30, 45, 60, 90] {
            let preset = NSMenuItem(title: "\(mins) min", action: #selector(selectSleepPreset(_:)), keyEquivalent: "")
            preset.tag = mins
            preset.target = self
            sleepMenu.addItem(preset)
        }
        sleepMenu.addItem(.separator())
        let customSleep = NSMenuItem(title: "Custom…", action: #selector(promptCustomSleepTimer), keyEquivalent: "")
        customSleep.target = self
        sleepMenu.addItem(customSleep)
        let cancelSleep = NSMenuItem(title: "Cancel", action: #selector(cancelSleepTimer), keyEquivalent: "")
        cancelSleep.target = self
        sleepMenu.addItem(cancelSleep)
        miSleep.submenu = sleepMenu
        menuSleepTimerItem = miSleep
        menuSleepCancelItem = cancelSleep

        let miStartup = NSMenuItem(title: "", action: #selector(toggleStartup), keyEquivalent: "")
        miStartup.target = self
        menuStartupItem = miStartup

        let miQuit = NSMenuItem(title: "", action: #selector(quitApp), keyEquivalent: "q")
        miQuit.target = self
        menuQuitItem = miQuit

        menu.addItem(miSettings)
        desktopItem.action = #selector(openDesktop)
        miniItem.action = #selector(toggleMini)
        favoritesItem.action = #selector(openFavorites)
        quietItem.action = #selector(toggleQuiet)
        for item in [desktopItem, miniItem, favoritesItem, quietItem] {
            item.target = self
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(miToggleHud)
        menu.addItem(.separator())
        menu.addItem(miPlayPause)
        menu.addItem(miPrev)
        menu.addItem(miNext)
        menu.addItem(.separator())
        menu.addItem(miGta6)
        menu.addItem(miGta5)
        menu.addItem(miMonitor)
        menu.addItem(miSleep)
        menu.addItem(.separator())
        menu.addItem(miStartup)
        menu.addItem(.separator())
        menu.addItem(miQuit)

        item.menu = menu
        statusItem = item
        syncMenuLabels()
    }

    private func bindStateUpdates(audio: MacAudioController) {
        audio.onRequestStateSync = { [weak self] in
            self?.syncMenuLabels()
        }
        audio.$isPlaying
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.syncMenuLabels() }
            .store(in: &cancellables)
        audio.$currentStation
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.syncMenuLabels() }
            .store(in: &cancellables)
        audio.$sleepTimerRemainingSeconds
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.syncMenuLabels() }
            .store(in: &cancellables)
    }

    private func syncMenuLabels() {
        let audio = MacAudioController.shared
        let cfg = audio.config
        let zh = cfg.isChinese
        let hk = cfg.hotkeyToggleHud

        desktopItem.title = zh ? "桌面与游戏…" : "Desktop & Games…"
        miniItem.title = zh ? "迷你播放器" : "Mini Player"
        miniItem.state = cfg.desktop.miniPlayer ? .on : .off
        quietItem.title = zh ? "游戏免打扰" : "Game Mode"
        quietItem.state = cfg.desktop.gameMode ? .on : .off
        favoritesItem.title = (zh ? "收藏轮盘" : "Favorites Wheel") + " (" + cfg.desktop.shortcut + ")"
        favoritesItem.isHidden = !cfg.desktop.favoritesWheel
        menuSettingsItem?.title = zh ? "设置… / Settings" : "Settings…"
        menuToggleHudItem?.title = (zh ? "显示 / 隐藏电台 HUD" : "Show / Hide Radio HUD") + " (\(hk))"
        menuPlayPauseItem?.title = audio.isPlaying
            ? (zh ? "暂停 / 关闭广播" : "Pause / Mute Radio")
            : (zh ? "恢复 / 开启广播" : "Resume / Play Radio")
        menuPrevItem?.title = zh ? "上一个电台" : "Previous Station"
        menuNextItem?.title = zh ? "下一个电台" : "Next Station"

        menuStyleGta6Item?.title = zh ? "GTA VI 顶部横条" : "GTA VI Top Bar"
        menuStyleGta6Item?.state = cfg.displayMode == "gta6" ? .on : .off
        menuStyleGta5Item?.title = zh ? "GTA V 全屏轮盘" : "GTA V Fullscreen Wheel"
        menuStyleGta5Item?.state = cfg.displayMode == "gta5" ? .on : .off

        menuMonitorItem?.title = zh ? "呼出显示器" : "Target Display"
        if let monSub = menuMonitorItem?.submenu {
            monSub.removeAllItems()
            let choices: [(String, String)] = [
                ("primary", zh ? "主显示器（默认）" : "Primary Display"),
                ("cursor", zh ? "跟随鼠标所在屏幕" : "Follow Mouse Cursor")
            ] + OverlayPanelController.availableScreens().map { ($0.id, $0.title) }
            for (val, label) in choices {
                let it = NSMenuItem(title: label, action: #selector(selectTargetMonitor(_:)), keyEquivalent: "")
                it.representedObject = val
                it.target = self
                it.state = (cfg.targetScreen == val || (cfg.targetScreen.isEmpty && val == "primary")) ? .on : .off
                monSub.addItem(it)
            }
        }

        if let rem = audio.sleepTimerRemainingSeconds {
            let mmss = String(format: "%d:%02d", rem / 60, rem % 60)
            menuSleepTimerItem?.title = zh ? "定时关闭（\(mmss)）" : "Sleep Timer (\(mmss))"
            menuSleepCancelItem?.isHidden = false
        } else {
            menuSleepTimerItem?.title = zh ? "定时关闭" : "Sleep Timer"
            menuSleepCancelItem?.isHidden = true
        }
        if let sleepSub = menuSleepTimerItem?.submenu {
            for item in sleepSub.items {
                if item.tag > 0 {
                    item.title = zh ? "\(item.tag) 分钟后关闭" : "\(item.tag) min"
                } else if item.action == #selector(promptCustomSleepTimer) {
                    item.title = zh ? "自定义时间…" : "Custom…"
                } else if item.action == #selector(cancelSleepTimer) {
                    item.title = zh ? "取消定时" : "Cancel"
                }
            }
        }

        menuStartupItem?.title = zh ? "开机自启动" : "Launch at Login"
        menuStartupItem?.state = cfg.launchAtStartup ? .on : .off
        menuQuitItem?.title = zh ? "退出 Vice Radio" : "Quit Vice Radio"

        let stName = MacStationNames.displayName(for: audio.currentStation, isChinese: zh)
        statusItem?.button?.toolTip = audio.isPlaying
            ? "Vice Radio · \(stName) — \(audio.currentTrackTitle)"
            : "Vice Radio (\(zh ? "已静音" : "Muted"))"
    }

    @objc private func openSettings() { MacSettingsWindowController.shared.show() }
    @objc private func toggleHud() { OverlayPanelController.shared.toggleHud() }
    @objc private func togglePlayPause() { MacAudioController.shared.togglePlayPause() }
    @objc private func prevStation() { MacAudioController.shared.stepActive(delta: -1) }
    @objc private func nextStation() { MacAudioController.shared.stepActive(delta: 1) }
    @objc private func switchToGta6() {
        MacAudioController.shared.updateConfig { $0.displayMode = "gta6" }
        MacHotkeyManager.shared.syncTopEdgeTimer()
    }
    @objc private func switchToGta5() {
        MacAudioController.shared.updateConfig { $0.displayMode = "gta5" }
        MacHotkeyManager.shared.syncTopEdgeTimer()
    }
    @objc private func selectTargetMonitor(_ sender: NSMenuItem) {
        guard let val = sender.representedObject as? String else { return }
        MacAudioController.shared.updateConfig { $0.targetScreen = val }
        OverlayPanelController.shared.resizeToActiveScreen()
    }
    @objc private func selectSleepPreset(_ sender: NSMenuItem) {
        MacAudioController.shared.setSleepTimer(minutes: sender.tag)
    }
    @objc private func promptCustomSleepTimer() {
        MacAudioController.shared.promptCustomSleepTimer()
    }
    @objc private func cancelSleepTimer() {
        MacAudioController.shared.cancelSleepTimer()
    }
    @objc private func toggleStartup() {
        MacAudioController.shared.updateConfig { $0.launchAtStartup.toggle() }
    }
    @objc private func openDesktop() { MacSettingsWindowController.shared.showDesktop() }
    @objc private func openFavorites() { OverlayPanelController.shared.toggleFavorites() }
    @objc private func toggleMini() { MacAudioController.shared.updateConfig { $0.desktop.miniPlayer.toggle() } }
    @objc private func toggleQuiet() {
        MacAudioController.shared.updateConfig { $0.desktop.gameMode.toggle() }
        MacHotkeyManager.shared.syncTopEdgeTimer()
    }
    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
