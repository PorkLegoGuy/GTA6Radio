import AppKit
import Combine
import SwiftUI

final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class OverlayPanelController: ObservableObject {
    static let shared = OverlayPanelController()

    @Published var showingFavorites = false
    @Published var favoriteSelection = MacFavoriteSelection()
    @Published var hoveredWheelSlot: MacWheelSlot?
    @Published var volumeToastText: String?
    @Published var isShowingDisclaimer: Bool = false

    private(set) var isHudVisible = false
    private var pointerOnControls = false
    private var lastInteractionAt = Date()
    private var lastWheelStepAt: CFTimeInterval = 0
    private var volumeToastWorkItem: DispatchWorkItem?
    private var autoHideTimer: Timer?
    private var localKeyMonitor: Any?
    private var localScrollMonitor: Any?

    private lazy var panel: OverlayPanel = makePanel()

    private init() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                if self?.isHudVisible == true {
                    self?.resizeToActiveScreen()
                }
            }
        }
    }

    func toggleHud() {
        if isShowingDisclaimer { return }
        if isHudVisible { hideHud() } else { showHud(activate: true) }
    }

    func showDisclaimer() {
        isShowingDisclaimer = true
        showHud(activate: true)
    }

    func acceptDisclaimer() {
        guard isShowingDisclaimer else { return }
        isShowingDisclaimer = false
        let audio = MacAudioController.shared
        audio.updateConfig { $0.disclaimerAccepted = true }
        lastInteractionAt = Date()
        if audio.config.autoPlayOnLaunch && !audio.isPlaying {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                if !audio.isPlaying {
                    audio.tuneToStation(audio.currentStation, playStatic: false)
                }
            }
        }
    }

    func toggleFavorites() {
        let audio = MacAudioController.shared
        guard audio.config.desktop.favoritesWheel, audio.config.disclaimerAccepted, !isShowingDisclaimer else { return }
        if showingFavorites && isHudVisible { hideHud(); return }
        favoriteSelection.index = audio.orderedFavorites.firstIndex { $0.id == audio.currentStation.id } ?? 0
        showHud(favorites: true)
    }

    func moveFavorite(_ delta: Int, page: Bool = false) {
        let audio = MacAudioController.shared
        favoriteSelection.index = favoriteSelection.next(delta, count: audio.orderedFavorites.count,
                                                         pageSize: audio.config.desktop.slots, paging: page)
    }

    func confirmFavorite(_ item: MacFavorite) {
        MacAudioController.shared.tuneFavorite(item)
        hideHud()
    }

    func showHud(activate: Bool = true, favorites: Bool = false) {
        showingFavorites = favorites
        pointerOnControls = false
        resizeToActiveScreen()
        hoveredWheelSlot = nil
        lastInteractionAt = Date()
        isHudVisible = true
        MacMiniPlayer.shared.updateVisibility()

        panel.alphaValue = 0
        if activate {
            panel.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: false)
        } else {
            panel.orderFrontRegardless()
        }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            panel.animator().alphaValue = 1.0
        }

        installLocalMonitors()
        startAutoHideTimer()
    }

    func hideHud() {
        guard isHudVisible, !isShowingDisclaimer else { return }
        isHudVisible = false
        MacMiniPlayer.shared.updateVisibility()
        pointerOnControls = false
        hoveredWheelSlot = nil
        stopAutoHideTimer()
        removeLocalMonitors()

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.12
            panel.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, !self.isHudVisible else { return }
                self.panel.orderOut(nil)
                self.showingFavorites = false
            }
        })
    }

    func commitHoveredWheelSlotAndHide() {
        if MacAudioController.shared.config.displayMode == "gta5", let slot = hoveredWheelSlot {
            MacAudioController.shared.selectWheelSlot(slot, allowToggle: false)
        }
        hideHud()
    }

    func setPointerOnControls(_ onControls: Bool) {
        pointerOnControls = onControls
        lastInteractionAt = Date()
    }

    func showVolumeToast(volume: Double) {
        volumeToastText = "\(Int((volume * 100).rounded()))%"
        volumeToastWorkItem?.cancel()
        let wi = DispatchWorkItem { [weak self] in
            self?.volumeToastText = nil
        }
        volumeToastWorkItem = wi
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1, execute: wi)
    }

    private func makePanel() -> OverlayPanel {
        let initialFrame = resolvedTargetScreen()?.frame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let p = OverlayPanel(
            contentRect: initialFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = false
        p.hidesOnDeactivate = false

        let root = MacHudRootView(
            controller: MacAudioController.shared,
            overlayState: self
        )
        let hosting = NSHostingView(rootView: root)
        hosting.autoresizingMask = [.width, .height]
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        p.contentView = hosting
        return p
    }

    func resizeToActiveScreen() {
        guard let scr = resolvedTargetScreen() else { return }
        if panel.frame != scr.frame {
            panel.setFrame(scr.frame, display: true)
        }
    }

    static func screenID(for screen: NSScreen) -> String {
        if let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            return "display-\(num.uint32Value)"
        }
        return "name-\(screen.localizedName)"
    }

    static func availableScreens() -> [(id: String, title: String, screen: NSScreen)] {
        let screens = NSScreen.screens
        let primary = screens.first
        return screens.enumerated().map { idx, scr in
            let id = screenID(for: scr)
            let w = Int(scr.frame.width)
            let h = Int(scr.frame.height)
            let badge = (scr == primary) ? " ★" : ""
            return (id, "\(idx + 1): \(scr.localizedName) (\(w)×\(h))\(badge)", scr)
        }
    }

    func resolvedTargetScreen() -> NSScreen? {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return nil }
        let pref = MacAudioController.shared.config.targetScreen
        switch pref {
        case "cursor":
            let mouse = NSEvent.mouseLocation
            return screens.first(where: { $0.frame.contains(mouse) }) ?? screens.first
        case "", "primary":
            return screens.first
        default:
            if let matched = screens.first(where: { Self.screenID(for: $0) == pref || $0.localizedName == pref }) {
                return matched
            }
            return screens.first
        }
    }

    private func startAutoHideTimer() {
        autoHideTimer?.invalidate()
        let timer = Timer.scheduledTimer(withTimeInterval: 0.20, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isHudVisible else { return }
                let cfg = MacAudioController.shared.config
                if self.isShowingDisclaimer || self.showingFavorites || !cfg.autoHideEnabled || self.pointerOnControls {
                    self.lastInteractionAt = Date()
                    return
                }
                let elapsedMs = Date().timeIntervalSince(self.lastInteractionAt) * 1000.0
                if elapsedMs >= Double(cfg.autoHideDelayMs) {
                    self.hideHud()
                }
            }
        }
        timer.tolerance = 0.05
        autoHideTimer = timer
    }

    private func stopAutoHideTimer() {
        autoHideTimer?.invalidate()
        autoHideTimer = nil
    }

    private func installLocalMonitors() {
        removeLocalMonitors()
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] ev in
            guard let self, self.isHudVisible else { return ev }
            self.lastInteractionAt = Date()
            if self.handleKeyDown(ev) {
                return nil
            }
            return ev
        }
        localScrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] ev in
            guard let self, self.isHudVisible else { return ev }
            self.lastInteractionAt = Date()
            if ev.modifierFlags.contains(.control) {
                let delta = ev.scrollingDeltaY > 0 ? 0.05 : -0.05
                MacAudioController.shared.nudgeVolume(delta: delta)
                self.showVolumeToast(volume: MacAudioController.shared.config.volume)
                return nil
            }
            let now = CFAbsoluteTimeGetCurrent()
            if now - self.lastWheelStepAt >= 0.105 {
                let d = abs(ev.scrollingDeltaX) > abs(ev.scrollingDeltaY) ? ev.scrollingDeltaX : ev.scrollingDeltaY
                if abs(d) > 0.2 {
                    self.lastWheelStepAt = now
                    if self.showingFavorites { self.moveFavorite(d < 0 ? 1 : -1) }
                    else { MacAudioController.shared.stepActive(delta: d < 0 ? 1 : -1) }
                }
            }
            return ev
        }
    }

    private func removeLocalMonitors() {
        if let m = localKeyMonitor { NSEvent.removeMonitor(m); localKeyMonitor = nil }
        if let m = localScrollMonitor { NSEvent.removeMonitor(m); localScrollMonitor = nil }
    }

    private func handleKeyDown(_ ev: NSEvent) -> Bool {
        let audio = MacAudioController.shared
        let cfg = audio.config
        let prevKey = MacStationNames.formatKeycap(cfg.hudPrevKey).lowercased()
        let nextKey = MacStationNames.formatKeycap(cfg.hudNextKey).lowercased()
        let chars = ev.charactersIgnoringModifiers?.lowercased() ?? ""

        if isShowingDisclaimer {
            if ev.keyCode == 36 || ev.keyCode == 49 { // Return or Space accepts disclaimer
                acceptDisclaimer()
            }
            return true
        }

        if ev.keyCode == 53 { // Esc
            hideHud()
            return true
        }
        if showingFavorites {
            switch ev.keyCode {
            case 123, 126: moveFavorite(-1)
            case 124, 125: moveFavorite(1)
            case 116: moveFavorite(-1, page: true)
            case 121: moveFavorite(1, page: true)
            case 36, 76, 49:
                let items = audio.orderedFavorites
                if items.indices.contains(favoriteSelection.index) { confirmFavorite(items[favoriteSelection.index]) }
            default: return false
            }
            return true
        }
        if ev.keyCode == 123 || (!chars.isEmpty && chars == prevKey) { // Left
            audio.stepActive(delta: -1)
            return true
        }
        if ev.keyCode == 124 || (!chars.isEmpty && chars == nextKey) { // Right
            audio.stepActive(delta: 1)
            return true
        }
        if cfg.displayMode == "gta6" {
            if ev.keyCode == 126 { audio.cycleHudTier(delta: -1); return true }
            if ev.keyCode == 125 { audio.cycleHudTier(delta: 1); return true }
        }
        if ev.keyCode == 49 || chars == "x" { // Space or X
            audio.togglePlayPause()
            return true
        }
        if chars == "=" || chars == "+" {
            audio.nudgeVolume(delta: 0.05)
            showVolumeToast(volume: audio.config.volume)
            return true
        }
        if chars == "-" {
            audio.nudgeVolume(delta: -0.05)
            showVolumeToast(volume: audio.config.volume)
            return true
        }
        return false
    }
}

private struct MacHudRootView: View {
    @ObservedObject var controller: MacAudioController
    @ObservedObject var overlayState: OverlayPanelController
    @State private var flashOpacity: Double = 0

    var body: some View {
        ZStack {
            LiquidGlassBackdropView(dimOpacity: controller.config.backdropDim)
                .ignoresSafeArea()
                .onTapGesture {
                    if !overlayState.isShowingDisclaimer {
                        overlayState.hideHud()
                    }
                }

            // Soft vignette matching GTA mode
            RadialGradient(
                colors: [
                    Color.black.opacity(controller.config.displayMode == "gta5" ? 0.16 : 0.22),
                    Color.black.opacity(controller.config.displayMode == "gta5" ? 0.50 : 0.42)
                ],
                center: controller.config.displayMode == "gta5" ? .center : .top,
                startRadius: 40,
                endRadius: 960
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            if flashOpacity > 0.005 {
                Color.white.opacity(0.08 * flashOpacity)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }

            if overlayState.isShowingDisclaimer {
                firstLaunchDisclaimerCard
            } else if overlayState.showingFavorites {
                MacFavoritesWheel(audio: controller, overlay: overlayState)
            } else if controller.config.displayMode == "gta5" {
                MacGTA5WheelView(
                    controller: controller,
                    hoveredSlot: $overlayState.hoveredWheelSlot,
                    onPointerHoverChanged: { overlayState.setPointerOnControls($0) },
                    onSelectSlot: { slot, allowToggle in
                        controller.selectWheelSlot(slot, allowToggle: allowToggle)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                            overlayState.hideHud()
                        }
                    }
                )
            } else {
                MacGTA6HudView(
                    controller: controller,
                    onPointerHoverChanged: { overlayState.setPointerOnControls($0) },
                    onDismiss: { overlayState.hideHud() }
                )
            }

            let dockClearance: CGFloat = {
                guard let screen = overlayState.resolvedTargetScreen() ?? NSScreen.main else { return 92 }
                let dockHeight = max(0, screen.visibleFrame.minY - screen.frame.minY)
                return max(88, dockHeight + 18)
            }()

            if !overlayState.isShowingDisclaimer && !overlayState.showingFavorites {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    ZStack(alignment: .bottom) {
                        LinearGradient(
                            colors: [.clear, Color.black.opacity(0.24)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: dockClearance + 110)
                        .allowsHitTesting(false)

                        MacGameSelectorBar(
                            controller: controller,
                            onPointerHoverChanged: { overlayState.setPointerOnControls($0) }
                        )
                        .padding(.top, 14)
                        .padding(.horizontal, 16)
                        .padding(.bottom, dockClearance)
                    }
                }
                .ignoresSafeArea(edges: .bottom)
            }

            if let toast = overlayState.volumeToastText {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 7)
                        .macLiquidGlassCapsule(interactive: false)
                        .padding(.bottom, dockClearance + 96)
                }
                .allowsHitTesting(false)
            }
        }
        .onChange(of: controller.staticFlashCounter) { _, _ in
            flashOpacity = 1.0
            withAnimation(.easeOut(duration: 0.16)) {
                flashOpacity = 0.0
            }
        }
    }

    private var firstLaunchDisclaimerCard: some View {
        let zh = controller.config.isChinese
        return VStack(spacing: 16) {
            Text(zh ? "非官方粉丝项目" : "Unofficial fan project")
                .font(.system(size: 21, weight: .bold))
                .foregroundStyle(.white)

            Text(
                zh
                ? "本客户端为免费、非商业开源粉丝项目，与 Rockstar Games 或 Take-Two Interactive 无任何官方关联或背书。Grand Theft Auto 及所有相关名称、徽标与美术作品均归其各自权利人所有。所有音乐、电台录音与美术素材均归其版权方所有，仅用于非商业粉丝交流目的，部分电台台标为粉丝自制。如有版权方提出下架要求，我们将第一时间配合移除。"
                : "This client is a free, non-commercial open-source fan project and is not affiliated with or endorsed by Rockstar Games or Take-Two Interactive. Grand Theft Auto and all related names, logos and artwork are trademarks of their owners. All music, station recordings and artwork belong to their respective rights holders and are used here for non-commercial fan purposes. Some station logos are fan-made. Any takedown request from rights holders will be complied with promptly."
            )
            .font(.system(size: 13.5, weight: .regular))
            .foregroundStyle(Color.white.opacity(0.92))
            .multilineTextAlignment(.leading)
            .lineSpacing(4)

            Button {
                overlayState.acceptDisclaimer()
            } label: {
                Text(zh ? "我知道了" : "Got it")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color(red: 0.07, green: 0.07, blue: 0.09))
                    .padding(.horizontal, 28)
                    .padding(.vertical, 9)
                    .background(Capsule().fill(Color.white))
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 24)
        .frame(maxWidth: 480)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(red: 0.08, green: 0.09, blue: 0.12).opacity(0.86))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                )
        )
        .shadow(color: .black.opacity(0.65), radius: 28, y: 12)
        .padding(24)
    }
}
