import AppKit
import Combine
import SwiftUI

private final class MiniPanel: NSPanel {
    var prefs = MacDesktopPreferences()
    private var moveObserver: Any?
    private var savePosition: DispatchWorkItem?
    private func beginMoving(_ event: NSEvent) {
        if let moveObserver { NotificationCenter.default.removeObserver(moveObserver) }
        moveObserver = NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: self, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.scheduleSave() }
        }
        performDrag(with: event)
    }
    private func scheduleSave() {
        savePosition?.cancel()
        let task = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if NSEvent.pressedMouseButtons & 1 != 0 { self.scheduleSave(); return }
            self.endMoving()
            let point = self.frame.origin
            MacAudioController.shared.updateConfig { $0.desktop.origin = point }
        }
        savePosition = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: task)
    }
    func endMoving() {
        savePosition?.cancel()
        savePosition = nil
        if let moveObserver { NotificationCenter.default.removeObserver(moveObserver) }
        moveObserver = nil
    }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .rightMouseDown {
            MacSettingsWindowController.shared.showDesktop()
            return
        }
        if event.type == .leftMouseDown {
            let p = event.locationInWindow
            let onButtons = prefs.coverLayout ? p.y < 56 : p.x >= frame.width - 132
            if !onButtons {
                if event.clickCount == 2 { OverlayPanelController.shared.showHud() }
                else if !prefs.locked {
                    beginMoving(event)
                }
                return
            }
        }
        super.sendEvent(event)
    }
}

@MainActor
final class MacMiniPlayer {
    static let shared = MacMiniPlayer()
    private var panel: MiniPanel?
    private var timer: Timer?
    private var subscriptions = Set<AnyCancellable>()
    private var prefs = MacDesktopPreferences()

    func start(_ audio: MacAudioController) {
        audio.$config.map { ($0.desktop, $0.disclaimerAccepted, $0.targetScreen) }
            .removeDuplicates { $0 == $1 }.receive(on: RunLoop.main)
            .sink { [weak self] prefs, accepted, _ in self?.configure(prefs, accepted: accepted) }
            .store(in: &subscriptions)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.place() }.store(in: &subscriptions)
    }

    func configure(_ next: MacDesktopPreferences, accepted: Bool) {
        prefs = next
        guard next.miniPlayer, accepted else {
            timer?.invalidate()
            timer = nil
            panel?.endMoving()
            panel?.orderOut(nil)
            panel = nil
            return
        }
        if panel == nil {
            let win = MiniPanel(contentRect: CGRect(origin: .zero, size: next.miniSize),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            win.isOpaque = false
            win.backgroundColor = .clear
            win.hidesOnDeactivate = false
            win.hasShadow = true
            win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            win.isReleasedWhenClosed = false
            let host = NSHostingView(rootView: MacMiniView(audio: .shared))
            host.sizingOptions = []
            win.contentView = host
            panel = win
        }
        panel?.prefs = next
        panel?.level = next.pinned ? .floating : .normal
        panel?.ignoresMouseEvents = next.clickThrough
        panel?.alphaValue = next.alpha
        place()
        timer?.invalidate()
        timer = nil
        if next.gameMode {
            let check = Timer.scheduledTimer(withTimeInterval: 0.85, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.updateVisibility() }
            }
            check.tolerance = 0.15
            timer = check
        }
    }

    private func place() {
        guard let panel else { return }
        let preferred = prefs.origin.flatMap { point in NSScreen.screens.first { $0.frame.contains(point) } }
        guard let screen = preferred ?? OverlayPanelController.shared.resolvedTargetScreen() else { return }
        panel.endMoving()
        panel.setFrame(prefs.frame(in: screen.visibleFrame), display: true)
        updateVisibility()
    }

    func updateVisibility() {
        guard let panel else { return }
        let hide = OverlayPanelController.shared.isHudVisible ||
            (prefs.gameMode && panel.screen.map { MacHotkeyManager.isFullscreenAppActive(on: $0) } == true)
        if hide && panel.isVisible { panel.orderOut(nil) }
        if !hide && !panel.isVisible { panel.orderFrontRegardless() }
    }
}

struct MacMiniView: View {
    @ObservedObject var audio: MacAudioController
    private var zh: Bool { audio.config.isChinese }
    private var cover: Bool { audio.config.desktop.coverLayout }
    private var image: NSImage? {
        if let episode = audio.currentEpisode { return MacLogoCache.shared.image(named: episode.artworkName) }
        return audio.currentTrackArtwork ?? MacLogoCache.shared.image(for: audio.currentStation)
    }
    private var art: some View {
        let edge: CGFloat = cover ? 176 : 60
        return ZStack {
            RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.1))
            if let image { Image(nsImage: image).resizable().scaledToFit() }
            else { Image(systemName: "radio.fill").font(.title) }
        }.frame(width: edge, height: edge).clipShape(RoundedRectangle(cornerRadius: 12))
    }
    private var metadata: some View {
        VStack(alignment: cover ? .center : .leading, spacing: 3) {
            Text(audio.currentEpisode == nil ? MacStationNames.displayName(for: audio.currentStation, isChinese: zh) : (zh ? "播客点播" : "ON DEMAND"))
                .font(.system(size: 10, weight: .bold)).tracking(0.7).foregroundStyle(Color.mint)
            Text(audio.currentTrackTitle).font(.system(size: 14, weight: .bold))
            Text(audio.currentArtist.isEmpty ? audio.currentStation.frequency : audio.currentArtist)
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.72))
        }.lineLimit(1).frame(maxWidth: .infinity, alignment: cover ? .center : .leading)
    }
    private var controls: some View {
        HStack(spacing: cover ? 15 : 4) {
            Button { audio.stepMiniPlayer(-1) } label: { Image(systemName: "backward.fill").frame(width: 32, height: 34) }
                .help(zh ? "上一项" : "Previous")
            Button { audio.togglePlayPause() } label: {
                Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill").foregroundStyle(Color.black)
                    .frame(width: 36, height: 36).background(.white, in: Circle())
            }.help(zh ? "播放或暂停" : "Play or pause")
            Button { audio.stepMiniPlayer(1) } label: { Image(systemName: "forward.fill").frame(width: 32, height: 34) }
                .help(zh ? "下一项" : "Next")
        }.font(.system(size: 15, weight: .bold)).buttonStyle(.plain)
    }
    var body: some View {
        Group {
            if cover { VStack(spacing: 8) { art; metadata; controls } }
            else { HStack(spacing: 12) { art; metadata; controls } }
        }
        .padding(13).frame(width: audio.config.desktop.miniSize.width, height: audio.config.desktop.miniSize.height)
        .foregroundStyle(.white)
        .background(LinearGradient(colors: [Color(red: 0.17, green: 0.11, blue: 0.24), Color(red: 0.045, green: 0.06, blue: 0.11)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.17)))
    }
}
