import AppKit
import SwiftUI
import UniformTypeIdentifiers

private enum SettingsTab: String, CaseIterable, Identifiable {
    case general
    case desktop
    case selfRadio
    case sources
    case keys
    case about

    var id: String { rawValue }

    func title(zh: Bool) -> String {
        switch self {
        case .desktop: return zh ? "桌面与游戏" : "Desktop & Games"
        case .general: return zh ? "常规与外观" : "General"
        case .selfRadio: return zh ? "自建本地电台" : "Self Radio"
        case .sources: return zh ? "音源与音频包" : "Sources & Packs"
        case .keys: return zh ? "快捷键" : "Shortcuts"
        case .about: return zh ? "关于" : "About"
        }
    }

    var icon: String {
        switch self {
        case .desktop: return "gamecontroller.fill"
        case .general: return "slider.horizontal.3"
        case .selfRadio: return "music.note.house.fill"
        case .sources: return "antenna.radiowaves.left.and.right"
        case .keys: return "keyboard"
        case .about: return "info.circle"
        }
    }
}

@MainActor
final class MacSettingsWindowController: ObservableObject {
    @Published fileprivate var selectedTab: SettingsTab = .general
    func showDesktop() { selectedTab = .desktop; show() }
    static let shared = MacSettingsWindowController()

    private var window: NSWindow?

    private init() {}

    func show() {
        OverlayPanelController.shared.hideHud()
        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 840, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        w.title = "Vice Radio"
        w.titlebarAppearsTransparent = true
        w.isReleasedWhenClosed = false
        w.center()
        w.minSize = NSSize(width: 720, height: 500)
        w.contentView = NSHostingView(rootView: MacSettingsView(controller: MacAudioController.shared))
        window = w
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

private struct MacSettingsView: View {
    @ObservedObject var controller: MacAudioController
    @ObservedObject private var navigation = MacSettingsWindowController.shared
    @State private var pasteFolderText: String = ""
    @State private var remoteURLDraft: String = ""
    @State private var customSleepMinutes: String = ""
    @State private var inspectedGameID: String = ""

    // Self Radio editor state
    @State private var editingCustomID: String?
    @State private var customNameDraft: String = ""
    @State private var customFreqDraft: String = "108.0 FM"
    @State private var customFolderDraft: String = ""
    @State private var customLogoDraft: String = ""
    @State private var customShuffleDraft: Bool = true

    private var zh: Bool { controller.config.isChinese }

    var body: some View {
        NavigationSplitView {
            List(SettingsTab.allCases, selection: $navigation.selectedTab) { tab in
                Label(tab.title(zh: zh), systemImage: tab.icon)
                    .tag(tab)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 195, max: 230)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch navigation.selectedTab {
                    case .desktop: MacDesktopSettings(audio: controller)
                    case .general: generalTab
                    case .selfRadio: selfRadioTab
                    case .sources: sourcesTab
                    case .keys: keysTab
                    case .about: aboutTab
                    }
                }
                .padding(24)
                .frame(maxWidth: 680, alignment: .leading)
            }
        }
        .onAppear {
            remoteURLDraft = controller.config.remoteManifestOrBaseURL
            if inspectedGameID.isEmpty {
                inspectedGameID = controller.currentGame.id
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - 1. General Tab

    private var generalTab: some View {
        let cfg = controller.config
        return VStack(alignment: .leading, spacing: 16) {
            Text(zh ? "常规与外观" : "General & Appearance")
                .font(.title2.bold())

            GroupBox {
                VStack(spacing: 12) {
                    Picker(zh ? "语言 / Language" : "Language", selection: Binding(
                        get: { cfg.language },
                        set: { val in controller.updateConfig { $0.language = val } }
                    )) {
                        Text("简体中文").tag("zh")
                        Text("English").tag("en")
                    }

                    Divider()

                    Picker(zh ? "界面风格" : "HUD Style", selection: Binding(
                        get: { cfg.displayMode },
                        set: { val in
                            controller.updateConfig { $0.displayMode = val }
                            MacHotkeyManager.shared.syncTopEdgeTimer()
                        }
                    )) {
                        Text(zh ? "GTA VI 顶部横排" : "GTA VI Top Bar").tag("gta6")
                        Text(zh ? "GTA V 全屏轮盘" : "GTA V Fullscreen Wheel").tag("gta5")
                    }

                    Divider()

                    HStack(spacing: 10) {
                        Picker(zh ? "呼出显示器" : "Target Display", selection: Binding(
                            get: { cfg.targetScreen.isEmpty ? "primary" : cfg.targetScreen },
                            set: { val in
                                controller.updateConfig { $0.targetScreen = val }
                                OverlayPanelController.shared.resizeToActiveScreen()
                            }
                        )) {
                            Text(zh ? "主显示器（默认）" : "Primary Display").tag("primary")
                            Text(zh ? "跟随鼠标所在屏幕" : "Follow Mouse Cursor").tag("cursor")
                            ForEach(OverlayPanelController.availableScreens(), id: \.id) { item in
                                Text(item.title).tag(item.id)
                            }
                        }

                        Button(zh ? "预览" : "Preview") {
                            OverlayPanelController.shared.showHud(activate: true)
                        }
                        .buttonStyle(.bordered)
                    }

                    Divider()

                    Picker(zh ? "快捷键呼出" : "Hotkey Behavior", selection: Binding(
                        get: { cfg.holdToShowHotkey },
                        set: { val in controller.updateConfig { $0.holdToShowHotkey = val } }
                    )) {
                        Text(zh ? "按住显示，松开隐藏" : "Hold to Show").tag(true)
                        Text(zh ? "按一下切换显示" : "Toggle").tag(false)
                    }

                    Divider()

                    Toggle(zh ? "顶部边缘触发（横排）" : "Top-Edge Trigger", isOn: Binding(
                        get: { cfg.topEdgeTriggerEnabled },
                        set: { val in
                            controller.updateConfig { $0.topEdgeTriggerEnabled = val }
                            MacHotkeyManager.shared.syncTopEdgeTimer()
                        }
                    ))

                    Toggle(zh ? "全屏应用 / 游戏时暂停边缘呼出" : "Pause Top-Edge in Fullscreen Apps", isOn: Binding(
                        get: { cfg.pauseInFullscreenExclusive },
                        set: { val in controller.updateConfig { $0.pauseInFullscreenExclusive = val } }
                    ))

                    Toggle(zh ? "鼠标离开自动隐藏" : "Auto-Hide HUD", isOn: Binding(
                        get: { cfg.autoHideEnabled },
                        set: { val in controller.updateConfig { $0.autoHideEnabled = val } }
                    ))

                    HStack {
                        Text(zh ? "自动隐藏延迟" : "Auto-Hide Delay")
                        Spacer()
                        Slider(value: Binding(
                            get: { Double(cfg.autoHideDelayMs) },
                            set: { val in controller.updateConfig { $0.autoHideDelayMs = Int(val) } }
                        ), in: 2000...15000, step: 500)
                        .frame(width: 200)
                        Text(String(format: "%.1fs", Double(cfg.autoHideDelayMs) / 1000.0))
                            .monospacedDigit()
                            .frame(width: 48, alignment: .trailing)
                    }

                    HStack {
                        Text(zh ? "背景暗度" : "Backdrop Dim")
                        Spacer()
                        Slider(value: Binding(
                            get: { cfg.backdropDim },
                            set: { val in controller.updateConfig { $0.backdropDim = val } }
                        ), in: 0.15...0.70, step: 0.01)
                        .frame(width: 200)
                        Text("\(Int((cfg.backdropDim * 100).rounded()))%")
                            .monospacedDigit()
                            .frame(width: 48, alignment: .trailing)
                    }
                }
                .padding(8)
            }

            Text(zh ? "播放与系统" : "Playback & System")
                .font(.headline)

            GroupBox {
                VStack(spacing: 12) {
                    HStack {
                        Text(zh ? "音量" : "Volume")
                        Spacer()
                        Slider(value: Binding(
                            get: { cfg.volume },
                            set: { val in controller.updateConfig { $0.volume = val } }
                        ), in: 0...1)
                        .frame(width: 200)
                        Text("\(Int((cfg.volume * 100).rounded()))%")
                            .monospacedDigit()
                            .frame(width: 48, alignment: .trailing)
                    }

                    Divider()

                    HStack(spacing: 8) {
                        Text(zh ? "定时关闭" : "Sleep Timer")
                        Spacer()
                        TextField(zh ? "分钟" : "Min", text: $customSleepMinutes)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 64)
                        Button(zh ? "设定" : "Set") {
                            let clean = customSleepMinutes.trimmingCharacters(in: .whitespacesAndNewlines)
                            if let mins = Int(clean), (1...480).contains(mins) {
                                controller.setSleepTimer(minutes: mins)
                                customSleepMinutes = ""
                            }
                        }
                        .buttonStyle(.bordered)
                        Menu {
                            ForEach([0, 15, 30, 45, 60, 90], id: \.self) { m in
                                Button(m == 0 ? (zh ? "关闭" : "Off") : (zh ? "\(m) 分钟后关闭" : "\(m) min")) {
                                    controller.setSleepTimer(minutes: m)
                                }
                            }
                        } label: {
                            if let rem = controller.sleepTimerRemainingSeconds {
                                Text("\(rem / 60):\(String(format: "%02d", rem % 60))")
                                    .monospacedDigit()
                            } else {
                                Text(zh ? "预设" : "Preset")
                            }
                        }
                        .frame(width: 96)
                    }

                    Divider()

                    Toggle(zh ? "开机自启动" : "Launch at Login", isOn: Binding(
                        get: { cfg.launchAtStartup },
                        set: { val in controller.updateConfig { $0.launchAtStartup = val } }
                    ))

                    Toggle(zh ? "启动时自动播放" : "Auto-Play on Launch", isOn: Binding(
                        get: { cfg.autoPlayOnLaunch },
                        set: { val in controller.updateConfig { $0.autoPlayOnLaunch = val } }
                    ))
                }
                .padding(8)
            }
        }
    }

    // MARK: - 1b. Self Radio Custom Stations

    private var selfRadioTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(zh ? "自建本地电台 (Self Radio)" : "Self Radio (Custom Stations)")
                .font(.title2.bold())

            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    Text(editingCustomID == nil
                         ? (zh ? "新建本地电台" : "Create Custom Station")
                         : (zh ? "编辑本地电台" : "Edit Custom Station"))
                        .font(.headline)

                    HStack(spacing: 10) {
                        TextField(zh ? "电台名称（如 Self Radio）" : "Station Name", text: $customNameDraft)
                            .textFieldStyle(.roundedBorder)
                        TextField("108.0 FM", text: $customFreqDraft)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 110)
                    }

                    HStack(spacing: 8) {
                        TextField(zh ? "音乐文件夹路径（直接扫描，零拷贝）" : "Music folder path (zero-copy scan)", text: $customFolderDraft)
                            .textFieldStyle(.roundedBorder)
                        Button(zh ? "选文件夹…" : "Pick Folder…") {
                            let panel = NSOpenPanel()
                            panel.canChooseFiles = false
                            panel.canChooseDirectories = true
                            panel.allowsMultipleSelection = false
                            if panel.runModal() == .OK, let u = panel.url {
                                customFolderDraft = u.path
                                if customNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    customNameDraft = u.lastPathComponent
                                }
                            }
                        }
                    }

                    HStack(spacing: 8) {
                        TextField(zh ? "自定义台标图片路径（可选）" : "Custom station logo image (optional)", text: $customLogoDraft)
                            .textFieldStyle(.roundedBorder)
                        Button(zh ? "选台标…" : "Pick Logo…") {
                            let panel = NSOpenPanel()
                            panel.canChooseFiles = true
                            panel.canChooseDirectories = false
                            panel.allowsMultipleSelection = false
                            panel.allowedContentTypes = [.image]
                            if panel.runModal() == .OK, let u = panel.url {
                                customLogoDraft = u.path
                            }
                        }
                    }

                    Toggle(
                        zh ? "24/7 电台随机轮播（关闭则按曲目顺序播放）" : "24/7 Radio Shuffle (Off = Sequential Order)",
                        isOn: $customShuffleDraft
                    )

                    HStack(spacing: 10) {
                        Button(editingCustomID == nil ? (zh ? "添加自建电台" : "Add Station") : (zh ? "保存修改" : "Save Changes")) {
                            saveSelfRadioDraft()
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(customFolderDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        if editingCustomID != nil {
                            Button(zh ? "取消编辑" : "Cancel") {
                                resetSelfRadioDraft()
                            }
                        }
                    }

                    Text(zh ? "可拖入音乐文件夹和台标图片" : "Drop a music folder and a logo image here").foregroundStyle(.secondary)
                    Text(zh ? "支持 MP3 / FLAC / M4A / OGG / WAV / AAC，自动解析内嵌封面、歌手、专辑与年份。" : "Supports MP3 / FLAC / M4A / OGG / WAV / AAC with embedded cover art, artist, album & year.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(8)
            }

            .dropDestination(for: URL.self) { urls, _ in
                var accepted = false
                for url in urls where url.isFileURL {
                    if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                        customFolderDraft = url.path
                        if customNameDraft.isEmpty { customNameDraft = url.lastPathComponent }
                        accepted = true
                    } else if UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true {
                        customLogoDraft = url.path
                        accepted = true
                    }
                }
                return accepted
            }
            if !controller.config.customStations.isEmpty {
                Text(zh ? "已创建电台（\(controller.config.customStations.count) 台）" : "Created Stations (\(controller.config.customStations.count))")
                    .font(.headline)

                GroupBox {
                    VStack(spacing: 8) {
                        ForEach(controller.config.customStations) { cs in
                            let trackCount = controller.scanResult.libraries[cs.id]?.tracks.count ?? 0
                            HStack(spacing: 10) {
                                if let lp = cs.logoPath, let img = MacLogoCache.shared.imageFromFilePath(lp) {
                                    Image(nsImage: img)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 36, height: 36)
                                        .clipShape(RoundedRectangle(cornerRadius: 7))
                                } else {
                                    Image(systemName: "music.note.house.fill")
                                        .font(.system(size: 18))
                                        .frame(width: 36, height: 36)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(cs.name).font(.system(size: 13, weight: .bold))
                                    Text("\(cs.frequency) · " + (zh ? "\(trackCount) 首曲目" : "\(trackCount) tracks") + " · \(cs.folderPath)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Menu {
                                    ForEach([-1, 1], id: \.self) { offset in
                                        Button(offset == -1 ? (zh ? "上移" : "Move up") : (zh ? "下移" : "Move down")) {
                                            controller.updateConfig { cfg in
                                                guard let index = cfg.customStations.firstIndex(where: { $0.id == cs.id }),
                                                      cfg.customStations.indices.contains(index + offset) else { return }
                                                cfg.customStations.swapAt(index, index + offset)
                                            }
                                        }
                                    }
                                } label: { Image(systemName: "arrow.up.arrow.down") }.fixedSize()
                                Button(zh ? "播放" : "Play") {
                                    if let entry = MacFavorite.catalog(controller.games).first(where: { $0.id == cs.id }) {
                                        controller.tuneFavorite(entry)
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)

                                Button(zh ? "编辑" : "Edit") {
                                    editingCustomID = cs.id
                                    customNameDraft = cs.name
                                    customFreqDraft = cs.frequency
                                    customFolderDraft = cs.folderPath
                                    customLogoDraft = cs.logoPath ?? ""
                                    customShuffleDraft = cs.shuffle
                                }
                                .controlSize(.small)

                                Button(zh ? "访达" : "Reveal") {
                                    NSWorkspace.shared.open(URL(fileURLWithPath: cs.folderPath))
                                }
                                .controlSize(.small)

                                Button(zh ? "删除" : "Delete", role: .destructive) {
                                    MacLogoCache.shared.invalidateFileCache(for: cs.logoPath)
                                    controller.updateConfig {
                                        $0.customStations.removeAll { $0.id == cs.id }
                                        $0.favoriteStationIDs.removeAll { $0 == cs.id }
                                    }
                                    if editingCustomID == cs.id { resetSelfRadioDraft() }
                                }
                                .controlSize(.small)
                            }
                            Divider()
                        }
                    }
                    .padding(8)
                }
            }
        }
    }

    private func saveSelfRadioDraft() {
        let folder = NSString(string: customFolderDraft.trimmingCharacters(in: .whitespacesAndNewlines)).expandingTildeInPath
        guard !folder.isEmpty else { return }
        let rawName = customNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = rawName.isEmpty ? URL(fileURLWithPath: folder).lastPathComponent : rawName
        let rawFreq = customFreqDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawLogo = NSString(string: customLogoDraft.trimmingCharacters(in: .whitespacesAndNewlines)).expandingTildeInPath
        let id = editingCustomID ?? "custom-\(UUID().uuidString.prefix(8).lowercased())"
        let item = CustomStationConfig(
            id: id,
            name: resolvedName,
            frequency: rawFreq.isEmpty ? "108.0 FM" : rawFreq,
            folderPath: folder,
            logoPath: rawLogo.isEmpty ? nil : rawLogo,
            shuffle: customShuffleDraft
        )
        MacLogoCache.shared.invalidateFileCache(for: item.logoPath)
        controller.updateConfig { cfg in
            if let idx = cfg.customStations.firstIndex(where: { $0.id == id }) {
                cfg.customStations[idx] = item
            } else {
                cfg.customStations.append(item)
            }
        }
        resetSelfRadioDraft()
    }

    private func resetSelfRadioDraft() {
        editingCustomID = nil
        customNameDraft = ""
        customFreqDraft = "108.0 FM"
        customFolderDraft = ""
        customLogoDraft = ""
        customShuffleDraft = true
    }

    // MARK: - 2. Shortcuts

    private var keysTab: some View {
        let cfg = controller.config
        return VStack(alignment: .leading, spacing: 16) {
            Text(zh ? "快捷键" : "Keyboard Shortcuts")
                .font(.title2.bold())

            Text(zh ? "全局快捷键" : "Global Hotkeys")
                .font(.headline)

            GroupBox {
                VStack(spacing: 10) {
                    hotkeyRow(label: zh ? "呼出 / 隐藏电台 HUD" : "Show / Hide Radio HUD", value: cfg.hotkeyToggleHud, singleKey: false) { val in
                        controller.updateConfig { $0.hotkeyToggleHud = val }
                        MacHotkeyManager.shared.refreshAll()
                    }
                    Divider()
                    hotkeyRow(label: zh ? "跨作品收藏轮盘" : "Favorites Wheel", value: cfg.desktop.shortcut, singleKey: false) { val in
                        controller.updateConfig { $0.desktop.shortcut = val }
                        MacHotkeyManager.shared.refreshAll()
                    }
                    Divider()
                    hotkeyRow(label: zh ? "切换上一个电台" : "Previous Station", value: cfg.hotkeyPrevStation, singleKey: false) { val in
                        controller.updateConfig { $0.hotkeyPrevStation = val }
                        MacHotkeyManager.shared.refreshAll()
                    }
                    Divider()
                    hotkeyRow(label: zh ? "切换下一个电台" : "Next Station", value: cfg.hotkeyNextStation, singleKey: false) { val in
                        controller.updateConfig { $0.hotkeyNextStation = val }
                        MacHotkeyManager.shared.refreshAll()
                    }
                    Divider()
                    hotkeyRow(label: zh ? "开启 / 关闭广播" : "Toggle Play / Mute", value: cfg.hotkeyPlayPause, singleKey: false) { val in
                        controller.updateConfig { $0.hotkeyPlayPause = val }
                        MacHotkeyManager.shared.refreshAll()
                    }
                    Divider()
                    hotkeyRow(label: zh ? "切换 GTA VI / GTA V 风格" : "Switch GTA VI / GTA V Style", value: cfg.hotkeySwitchStyle, singleKey: false) { val in
                        controller.updateConfig { $0.hotkeySwitchStyle = val }
                        MacHotkeyManager.shared.refreshAll()
                    }
                    Divider()
                    hotkeyRow(label: zh ? "切换上一部 GTA 作品" : "Previous GTA Era", value: cfg.hotkeyPrevGame, singleKey: false) { val in
                        controller.updateConfig { $0.hotkeyPrevGame = val }
                        MacHotkeyManager.shared.refreshAll()
                    }
                    Divider()
                    hotkeyRow(label: zh ? "切换下一部 GTA 作品" : "Next GTA Era", value: cfg.hotkeyNextGame, singleKey: false) { val in
                        controller.updateConfig { $0.hotkeyNextGame = val }
                        MacHotkeyManager.shared.refreshAll()
                    }
                }
                .padding(8)
            }

            Text(zh ? "HUD 切台键" : "HUD Switch Keys")
                .font(.headline)

            GroupBox {
                VStack(spacing: 10) {
                    hotkeyRow(label: zh ? "向左切换电台" : "Step Previous", value: cfg.hudPrevKey, singleKey: true) { val in
                        controller.updateConfig { $0.hudPrevKey = val }
                    }
                    Divider()
                    hotkeyRow(label: zh ? "向右切换电台" : "Step Next", value: cfg.hudNextKey, singleKey: true) { val in
                        controller.updateConfig { $0.hudNextKey = val }
                    }
                }
                .padding(8)
            }
        }
    }

    private func hotkeyRow(label: String, value: String, singleKey: Bool, onCapture: @escaping (String) -> Void) -> some View {
        HStack {
            Text(label)
            Spacer()
            KeyRecorderButton(currentValue: value, singleKeyOnly: singleKey, zh: zh, onCapture: onCapture)
        }
    }

    // MARK: - 3. Sources & Local Audio Packs

    private var sourcesTab: some View {
        let cfg = controller.config
        let inspectedGame = controller.games.first(where: { $0.id == inspectedGameID }) ?? controller.currentGame
        let inspectedStations = inspectedGame.stations.filter { !$0.isRadioOff }

        return VStack(alignment: .leading, spacing: 16) {
            Text(zh ? "音源与音频包" : "Sources & Audio Packs")
                .font(.title2.bold())

            GroupBox {
                VStack(spacing: 12) {
                    Picker(zh ? "DJ 与广告频率" : "DJ & Ad Cadence", selection: Binding(
                        get: { cfg.djCadence },
                        set: { val in controller.updateConfig { $0.djCadence = val } }
                    )) {
                        Text(zh ? "标准" : "Authentic").tag(DJCadence.authentic.rawValue)
                        Text(zh ? "高频" : "Frequent").tag(DJCadence.frequent.rawValue)
                        Text(zh ? "纯音乐" : "Music Only").tag(DJCadence.musicOnly.rawValue)
                    }
                    Toggle(zh ? "自动音量均衡" : "Auto Volume Leveling", isOn: Binding(
                        get: { cfg.autoVolumeLevelingEnabled },
                        set: { val in controller.updateConfig { $0.autoVolumeLevelingEnabled = val } }
                    ))
                    Toggle(zh ? "调频电流声" : "FM Static SFX", isOn: Binding(
                        get: { cfg.staticSFXEnabled },
                        set: { val in controller.updateConfig { $0.staticSFXEnabled = val } }
                    ))
                    Toggle(zh ? "DJ 叠播混音" : "DJ Voice-Over Mix", isOn: Binding(
                        get: { cfg.djVoiceOverMixEnabled },
                        set: { val in controller.updateConfig { $0.djVoiceOverMixEnabled = val } }
                    ))
                }
                .padding(8)
            }

            Text(zh ? "在线音源与缓存" : "Online Sources & Cache")
                .font(.headline)

            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(zh ? "启用 gtamusic.fun 在线试用播放源" : "Enable gtamusic.fun Trial Stream Source")

                            Group {
                                if zh {
                                    Text("第三方公共试用源，受网络环境或站点状态影响可能随时失效；如需稳定播放，请参照 [配置文档](https://github.com/PorkLegoGuy/GTA6Radio/blob/main/docs/CUSTOM_SOURCE_GUIDE.md) 接入自建源。")
                                } else {
                                    Text("Public third-party trial source; availability depends on network and upstream status. For reliable playback, follow the [setup guide](https://github.com/PorkLegoGuy/GTA6Radio/blob/main/docs/CUSTOM_SOURCE_GUIDE.md) to configure your own source.")
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .tint(.blue)
                            .fixedSize(horizontal: false, vertical: true)
                        }

                        Spacer(minLength: 8)

                        Toggle("", isOn: Binding(
                            get: { cfg.useGTAMusicFunSource },
                            set: { on in
                                controller.updateConfig {
                                    $0.useGTAMusicFunSource = on
                                    if on { $0.useCustomRemoteSource = false }
                                }
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .accessibilityLabel(zh ? "启用 gtamusic.fun 在线试用播放源" : "Enable gtamusic.fun Trial Stream Source")
                    }

                    Divider().padding(.vertical, 2)

                    Toggle(zh ? "自定义远端源" : "Custom Remote Source", isOn: Binding(
                        get: { cfg.useCustomRemoteSource },
                        set: { on in
                            controller.updateConfig {
                                $0.useCustomRemoteSource = on
                                if on { $0.useGTAMusicFunSource = false }
                            }
                        }
                    ))
                    HStack {
                        TextField("https://.../manifest.json", text: $remoteURLDraft)
                            .textFieldStyle(.roundedBorder)
                        Button(zh ? "保存并同步" : "Save & Sync") {
                            let clean = remoteURLDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            controller.updateConfig {
                                $0.remoteManifestOrBaseURL = clean
                                $0.useCustomRemoteSource = !clean.isEmpty
                                if !clean.isEmpty { $0.useGTAMusicFunSource = false }
                            }
                            if clean.lowercased().hasSuffix(".json") {
                                Task { await controller.syncCustomRemoteSource() }
                            }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    HStack {
                        Text(zh ? "离线缓存：\(ByteCountFormatter.string(fromByteCount: controller.scanResult.totalCacheBytes, countStyle: .file))" : "Offline Cache: \(ByteCountFormatter.string(fromByteCount: controller.scanResult.totalCacheBytes, countStyle: .file))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if controller.scanResult.totalCacheBytes > 0 {
                            Button(zh ? "清空缓存" : "Clear All", role: .destructive) {
                                controller.clearOfflineCache(stationID: nil)
                            }
                        }
                    }
                }
                .padding(8)
            }

            HStack(alignment: .firstTextBaseline) {
                Text(zh ? "本地音频包" : "Local Audio Packs")
                    .font(.headline)
                Spacer()
                Text(zh ? "已识别 \(controller.scanResult.totalLocalFiles) 个本地文件" : "\(controller.scanResult.totalLocalFiles) local files")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Button(zh ? "选择文件夹…" : "Select Folder…") {
                            pickFolder()
                        }
                        .buttonStyle(.borderedProminent)

                        Button(zh ? "添加音频文件…" : "Add Audio Files…") {
                            pickFiles()
                        }

                        Button(zh ? "重新扫描" : "Rescan") {
                            controller.rescanPacksAndRebuild()
                        }

                        Button(zh ? "打开默认目录" : "Default Folder") {
                            MacConfigStore.ensureDirectories()
                            NSWorkspace.shared.open(MacConfigStore.defaultPacksDir)
                        }
                    }

                    HStack {
                        TextField(zh ? "粘贴本地文件夹路径" : "Paste folder path…", text: $pasteFolderText)
                            .textFieldStyle(.roundedBorder)
                        Button(zh ? "添加" : "Add") {
                            let expanded = NSString(string: pasteFolderText.trimmingCharacters(in: .whitespacesAndNewlines)).expandingTildeInPath
                            if !expanded.isEmpty && !controller.config.packFolders.contains(expanded) {
                                controller.updateConfig { $0.packFolders.append(expanded) }
                                pasteFolderText = ""
                            }
                        }
                    }

                    Text(zh ? "支持 .m4a / .mp3 / .flac / .wav / .aac / .ogg" : "Supports .m4a / .mp3 / .flac / .wav / .aac / .ogg")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if !controller.scanResult.folderSummaries.isEmpty {
                        Divider().padding(.vertical, 2)

                        VStack(spacing: 8) {
                            ForEach(controller.scanResult.folderSummaries) { sum in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(sum.path)
                                            .font(.system(size: 12, weight: .medium))
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        Text(sum.exists
                                             ? (zh ? "\(sum.stationCount) 个电台 · \(sum.fileCount) 个文件" : "\(sum.stationCount) station(s) · \(sum.fileCount) file(s)")
                                             : (zh ? "目录不存在" : "Not found"))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button(zh ? "访达显示" : "Reveal") {
                                        NSWorkspace.shared.open(URL(fileURLWithPath: sum.path))
                                    }
                                    .controlSize(.small)

                                    if sum.path != MacConfigStore.defaultPacksDir.path {
                                        Button(zh ? "移除" : "Remove", role: .destructive) {
                                            controller.updateConfig { $0.packFolders.removeAll { $0 == sum.path } }
                                        }
                                        .controlSize(.small)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(8)
            }

            HStack {
                Text(zh ? "\(inspectedGame.shortTitle) 电台状态（\(inspectedStations.count) 台）" : "\(inspectedGame.shortTitle) Stations (\(inspectedStations.count))")
                    .font(.headline)
                Spacer()
                Picker("", selection: Binding(
                    get: { controller.games.contains(where: { $0.id == inspectedGameID }) ? inspectedGameID : controller.currentGame.id },
                    set: { inspectedGameID = $0 }
                )) {
                    ForEach(controller.games) { game in
                        let count = game.stations.filter { !$0.isRadioOff }.count
                        Text("\(game.shortTitle) (\(count))").tag(game.id)
                    }
                }
                .labelsHidden()
                .frame(width: 170)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 10)], spacing: 10) {
                ForEach(inspectedStations) { st in
                    HStack(spacing: 10) {
                        if let img = MacLogoCache.shared.image(for: st) {
                            Image(nsImage: img)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 34, height: 34)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(MacStationNames.displayName(for: st, isChinese: zh))
                                .font(.system(size: 12.5, weight: .semibold))
                                .lineLimit(1)
                            Text("\(st.frequency) · \(controller.stationStatusLabel(for: st))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if controller.downloadingStations.contains(st.id) {
                            ProgressView().controlSize(.small)
                        } else if controller.isStationCachedOffline(st.id) {
                            Button(zh ? "清除" : "Clear") { controller.clearOfflineCache(stationID: st.id) }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        } else if !st.isCustomStation && (cfg.useGTAMusicFunSource || cfg.useCustomRemoteSource) {
                            Button(zh ? "缓存" : "Cache") { controller.cacheStationOffline(st) }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                    }
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.05)))
                }
            }
        }
    }

    // MARK: - 5. About

    private var aboutTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(zh ? "关于 Vice Radio" : "About Vice Radio")
                .font(.title2.bold())

            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Vice Radio for macOS — v1.0.19 (Build 24)")
                        .font(.headline)
                    Text(zh ? "PorkLegoGuy · MIT 协议" : "PorkLegoGuy · MIT License")
                        .foregroundStyle(.secondary)
                    Divider()
                    HStack(spacing: 12) {
                        Button("GitHub: PorkLegoGuy/GTA6Radio") {
                            NSWorkspace.shared.open(URL(string: "https://github.com/PorkLegoGuy/GTA6Radio")!)
                        }
                        Button("ShrikarT/gta-radio-player") {
                            NSWorkspace.shared.open(URL(string: "https://github.com/ShrikarT/gta-radio-player")!)
                        }
                        Button("gtamusic.fun") {
                            NSWorkspace.shared.open(URL(string: "https://gtamusic.fun")!)
                        }
                    }
                    Text(zh
                         ? "声明：本项目为非官方粉丝复刻作品，所有 Grand Theft Auto VI 商标与电台素材版权归 Rockstar Games 所有，本软件不含受版权保护的游戏音频。"
                         : "Disclaimer: Unofficial fan project, not affiliated with Rockstar Games. Contains no copyrighted game audio files.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(8)
            }
        }
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            controller.updateConfig {
                if !$0.packFolders.contains(url.path) { $0.packFolders.append(url.path) }
            }
        }
    }

    private func pickFiles() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.audio]
        if panel.runModal() == .OK {
            let paths = panel.urls.map(\.path)
            controller.updateConfig {
                for p in paths where !$0.importedFiles.contains(p) {
                    $0.importedFiles.append(p)
                }
            }
        }
    }
}

private struct KeyRecorderButton: View {
    let currentValue: String
    let singleKeyOnly: Bool
    let zh: Bool
    let onCapture: (String) -> Void

    @State private var isRecording = false
    @State private var monitor: Any?

    var body: some View {
        Button {
            if isRecording {
                stopRecording()
            } else {
                startRecording()
            }
        } label: {
            Text(isRecording ? (zh ? "请按下按键…" : "Press keys…") : (singleKeyOnly ? MacStationNames.formatKeycap(currentValue) : currentValue))
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .frame(minWidth: 110)
        }
        .buttonStyle(.bordered)
        .onDisappear { stopRecording() }
    }

    private func startRecording() {
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { ev in
            if ev.keyCode == 53 { // Esc cancels
                stopRecording()
                return nil
            }
            if let formatted = MacHotkeyManager.formatNSEvent(ev, singleKeyOnly: singleKeyOnly) {
                stopRecording()
                onCapture(formatted)
                return nil
            }
            return nil
        }
    }

    private func stopRecording() {
        isRecording = false
        if let m = monitor {
            NSEvent.removeMonitor(m)
            monitor = nil
        }
    }
}
