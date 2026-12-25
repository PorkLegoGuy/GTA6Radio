import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct LibrarySettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var controller: RadioAudioController
    @ObservedObject var libraryManager: RadioLibraryManager
    @ObservedObject private var l10n = LocalizationManager.shared

    @State private var showPicker = false
    @State private var draftCustomURL: String = ""
    @State private var showSelfRadioSheet = false
    @State private var editingCustomStation: CustomStationConfig?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(l10n.isChinese ? "界面语言 / Language" : "Language", selection: $l10n.language) {
                        ForEach(AppLanguage.allCases) { lang in
                            Text(lang.displayName).tag(lang)
                        }
                    }

                    Picker(l10n.isChinese ? "界面风格" : "HUD Style", selection: $controller.displayMode) {
                        ForEach(RadioDisplayMode.allCases) { mode in
                            Text(mode.localizedTitle).tag(mode)
                        }
                    }

                    Picker(l10n.isChinese ? "DJ 与广告频率" : "DJ & Ad Cadence", selection: $controller.djCadence) {
                        ForEach(DJCadence.allCases) { cadence in
                            Text(cadence.localizedTitle).tag(cadence)
                        }
                    }

                    Picker(l10n.isChinese ? "锁屏 / 耳机按键" : "Lock Screen / Remote", selection: $controller.steeringWheelMode) {
                        ForEach(SteeringWheelMode.allCases) { mode in
                            Text(mode.localizedTitle).tag(mode)
                        }
                    }

                    Toggle(l10n.isChinese ? "自动音量均衡" : "Auto Volume Leveling", isOn: $controller.autoVolumeLevelingEnabled)
                    Toggle(l10n.isChinese ? "调频电流声与音效" : "FM Static & Dial SFX", isOn: $controller.staticSFXEnabled)
                    Toggle(l10n.isChinese ? "DJ 叠播混音" : "DJ Voice-Over Mix", isOn: $controller.djVoiceOverMixEnabled)
                    Toggle(l10n.isChinese ? "动态背景" : "Dynamic Backdrop", isOn: $controller.showBackdropSlideshow)
                } header: {
                    Text(l10n.isChinese ? "播放设置" : "Playback")
                }

                Section {
                    Button {
                        editingCustomStation = nil
                        showSelfRadioSheet = true
                    } label: {
                        Label(
                            l10n.isChinese ? "新建自建本地电台" : "Create Self Radio Station",
                            systemImage: "plus.circle.fill"
                        )
                    }

                    ForEach(libraryManager.customStations) { cs in
                        let count = libraryManager.customStationTrackCount(for: cs.id)
                        HStack(spacing: 10) {
                            if let lp = cs.logoPath, let img = StationLogoLoader.imageFromFilePath(lp, maxPixelSize: 120) {
                                Image(uiImage: img)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 34, height: 34)
                                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            } else {
                                Image(systemName: "dot.radiowaves.left.and.right")
                                    .foregroundStyle(LeonidaTheme.cyanGlow)
                                    .frame(width: 34, height: 34)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(cs.name)
                                    .font(.subheadline.weight(.semibold))
                                Text("\(cs.frequency) • " + (l10n.isChinese ? "\(count) 首曲目" : "\(count) tracks"))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(l10n.isChinese ? "播放" : "Play") {
                                if let st = RadioCatalog.shared.station(id: cs.id) {
                                    if let customGame = RadioCatalog.shared.game(id: "custom") {
                                        controller.enterGame(customGame, autoPlay: false)
                                    }
                                    controller.tuneToStation(st, playStatic: true)
                                    dismiss()
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(LeonidaTheme.cyanGlow)
                            .controlSize(.mini)

                            Button(l10n.isChinese ? "编辑" : "Edit") {
                                editingCustomStation = cs
                                showSelfRadioSheet = true
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)

                            Button(role: .destructive) {
                                libraryManager.deleteCustomStation(id: cs.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                            }
                            .buttonStyle(.bordered)
                            .tint(.red)
                            .controlSize(.mini)
                        }
                    }
                } header: {
                    Text(l10n.isChinese ? "自建本地电台 (Self Radio)" : "Self Radio (Custom Stations)")
                }

                Section {
                    NavigationLink {
                        ScannerSettingsSheet(
                            settings: ScannerSettingsStore.shared,
                            coreMLManager: CoreMLVehicleModelManager.shared
                        )
                    } label: {
                        Label(
                            l10n.isChinese ? "望尻相机设置" : "WAiNK Scanner",
                            systemImage: "viewfinder.circle.fill"
                        )
                    }
                } header: {
                    Text(l10n.isChinese ? "望尻相机" : "WAiNK Scanner")
                }

                Section {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(l10n.isChinese ? "启用 gtamusic.fun 在线试用播放源" : "Enable gtamusic.fun Trial Stream Source")

                            Group {
                                if l10n.isChinese {
                                    Text("第三方公共试用源，受网络环境或站点状态影响可能随时失效；如需稳定播放，请参照 [配置文档](https://github.com/PorkLegoGuy/GTA6Radio/blob/main/docs/CUSTOM_SOURCE_GUIDE.md) 接入自建源。")
                                } else {
                                    Text("Public third-party trial source; availability depends on network and upstream status. For reliable playback, follow the [setup guide](https://github.com/PorkLegoGuy/GTA6Radio/blob/main/docs/CUSTOM_SOURCE_GUIDE.md) to configure your own source.")
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .tint(Color(red: 0.25, green: 0.62, blue: 1.0))
                            .fixedSize(horizontal: false, vertical: true)
                        }

                        Spacer(minLength: 8)

                        Toggle("", isOn: $libraryManager.useGTAMusicFunSource)
                            .labelsHidden()
                            .accessibilityLabel(l10n.isChinese ? "启用 gtamusic.fun 在线试用播放源" : "Enable gtamusic.fun Trial Stream Source")
                    }

                    Toggle(
                        l10n.isChinese ? "自定义远端源" : "Custom Remote Source",
                        isOn: $libraryManager.useCustomRemoteSource
                    )

                    HStack(spacing: 8) {
                        TextField(
                            "https://.../manifest.json",
                            text: $draftCustomURL
                        )
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .opacity(libraryManager.useCustomRemoteSource ? 1.0 : 0.72)

                        Button(l10n.isChinese ? "保存" : "Save") {
                            libraryManager.saveCustomRemoteURL(draftCustomURL)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(LeonidaTheme.coralPink)
                        .controlSize(.small)
                    }

                    HStack {
                        Button {
                            libraryManager.saveCustomRemoteURL(draftCustomURL)
                            Task {
                                await libraryManager.syncRemoteSource()
                            }
                        } label: {
                            if libraryManager.isRefreshingRemote {
                                ProgressView()
                            } else {
                                Label(
                                    l10n.isChinese ? "同步远端清单" : "Sync Remote",
                                    systemImage: "icloud.and.arrow.down"
                                )
                            }
                        }

                        Spacer()

                        Text("\(l10n.isChinese ? "缓存：" : "Cache: ")\(ByteCountFormatter.string(fromByteCount: libraryManager.totalCachedByteCount(), countStyle: .file))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Toggle(
                        l10n.isChinese ? "自动离线缓存" : "Auto Offline Cache",
                        isOn: $libraryManager.autoCacheEnabled
                    )

                    if libraryManager.totalCachedByteCount() > 0 {
                        Button(role: .destructive) {
                            libraryManager.clearAllCache()
                        } label: {
                            Label(
                                l10n.isChinese ? "清空缓存" : "Clear Cache",
                                systemImage: "trash"
                            )
                        }
                    }

                    if let msg = libraryManager.lastSyncMessage {
                        Text(msg)
                            .font(.caption)
                            .foregroundStyle(LeonidaTheme.coralPink)
                    }
                } header: {
                    Text(l10n.isChinese ? "音源" : "Audio Sources")
                }

                Section {
                    Button {
                        showPicker = true
                    } label: {
                        Label(
                            l10n.isChinese ? "导入 .m4a 或电台目录" : "Import .m4a or Folder",
                            systemImage: "folder.badge.plus"
                        )
                    }

                    Button {
                        libraryManager.rescanLocalLibrary()
                    } label: {
                        Label(
                            l10n.isChinese ? "扫描本地目录 (Documents/Stations)" : "Rescan Documents/Stations",
                            systemImage: "arrow.clockwise"
                        )
                    }
                } header: {
                    Text(l10n.isChinese ? "本地音频" : "Local Audio")
                }

                Section {
                    ForEach(controller.currentGame.stations) { station in
                        let status = libraryManager.sourceStatus(for: station.id)
                        let lib = libraryManager.library(for: station.id)
                        let cachedCount = libraryManager.cachedClipsCountByStation[station.id] ?? 0
                        let totalCount = libraryManager.totalClipsCountByStation[station.id] ?? 0
                        HStack {
                            StationEmblemView(station: station, size: 36, isSelected: false)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(station.name)
                                    .font(.subheadline.weight(.semibold))
                                Text(stationSubtitle(lib: lib, status: status, cached: cachedCount, total: totalCount))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if status == .remoteStream {
                                HStack(spacing: 6) {
                                    if cachedCount > 0 {
                                        Button(l10n.isChinese ? "清除" : "Clear") {
                                            libraryManager.clearCache(for: station.id)
                                        }
                                        .buttonStyle(.bordered)
                                        .tint(.red)
                                        .controlSize(.mini)
                                    }
                                    if libraryManager.downloadingStations.contains(station.id) {
                                        ProgressView()
                                    } else {
                                        Button(l10n.isChinese ? "缓存" : "Cache") {
                                            Task {
                                                await libraryManager.downloadStationOffline(station.id)
                                            }
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.mini)
                                    }
                                }
                            } else if status == .cachedOffline {
                                Button(l10n.isChinese ? "清除" : "Clear") {
                                    libraryManager.clearCache(for: station.id)
                                }
                                .buttonStyle(.bordered)
                                .tint(.red)
                                .controlSize(.mini)
                            } else {
                                Text(status.localizedBadgeText)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    Text(l10n.isChinese
                         ? "\(controller.currentGame.shortTitle) 电台音源状态 (\(controller.currentGame.stations.count) 台)"
                         : "\(controller.currentGame.shortTitle) Station Status (\(controller.currentGame.stations.count))")
                }

                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Vice Radio")
                                .font(.headline.weight(.bold))
                            Text(l10n.isChinese
                                 ? "版本 \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")"
                                 : "Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("by PorkLegoGuy")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(LeonidaTheme.coralPink)
                    }

                    if let projectRepoURL = URL(string: "https://github.com/PorkLegoGuy/GTA6Radio") {
                        Link(destination: projectRepoURL) {
                            Label(
                                l10n.isChinese
                                    ? "本项目开源地址（PorkLegoGuy/GTA6Radio）"
                                    : "Project GitHub (PorkLegoGuy/GTA6Radio)",
                                systemImage: "chevron.left.forwardslash.chevron.right"
                            )
                        }
                    }

                    Text(l10n.isChinese
                         ? "本项目设计灵感、电台曲目数据以及默认备用试用音源均来自原作者 ShrikarT 的开源项目 gtamusic.fun（gta-radio-player），特此致谢。"
                         : "Design inspiration, station metadata, and the backup test audio source come from original author ShrikarT's open-source project gtamusic.fun (gta-radio-player).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 2)

                    if let authorRepoURL = URL(string: "https://github.com/ShrikarT/gta-radio-player") {
                        Link(destination: authorRepoURL) {
                            Label(
                                l10n.isChinese
                                    ? "原作者 GitHub（ShrikarT/gta-radio-player）"
                                    : "Original Author GitHub (ShrikarT/gta-radio-player)",
                                systemImage: "arrow.up.right.square"
                            )
                        }
                    }

                    if let authorSiteURL = URL(string: "https://gtamusic.fun") {
                        Link(destination: authorSiteURL) {
                            Label(
                                l10n.isChinese
                                    ? "原作者项目网站（gtamusic.fun）"
                                    : "Original Project Website (gtamusic.fun)",
                                systemImage: "globe"
                            )
                        }
                    }
                } header: {
                    Text(l10n.isChinese ? "关于" : "About")
                } footer: {
                    Text(l10n.isChinese
                         ? "采用 MIT 协议开源。所有 GTA VI 电台名称、台标与素材商标均归 Rockstar Games 及其权利人所有；本应用不包含任何受版权保护的游戏音频文件。"
                         : "Open-sourced under the MIT License. All GTA VI station names and logos remain trademarks of Rockstar Games and their respective rights holders; this app bundles no copyrighted game audio.")
                }
            }
            .navigationTitle(l10n.isChinese ? "设置" : "Settings")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(l10n.isChinese ? "完成" : "Done") { dismiss() }
                }
            }
            .onAppear {
                draftCustomURL = libraryManager.remoteManifestOrBaseURL
            }
            .sheet(isPresented: $showPicker) {
                DocumentLibraryPicker { urls in
                    Task {
                        await libraryManager.importFromDocumentPicker(urls: urls)
                    }
                }
            }
            .sheet(isPresented: $showSelfRadioSheet) {
                SelfRadioEditorSheet(
                    libraryManager: libraryManager,
                    existing: editingCustomStation,
                    isChinese: l10n.isChinese
                ) { saved in
                    if let st = RadioCatalog.shared.station(id: saved.id) {
                        controller.tuneToStation(st, playStatic: true)
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func stationSubtitle(lib: StationAudioLibrary?, status: StationSourceStatus, cached: Int, total: Int) -> String {
        guard let lib else {
            return l10n.isChinese ? "内置演示合成器 + 实时曲目表" : "Built-in Demo Synth + Real Tracklist"
        }
        let cacheBadge: String
        if status == .remoteStream && cached > 0 && total > 0 {
            cacheBadge = l10n.isChinese ? " • 已缓存 \(cached)/\(total)" : " • Cached \(cached)/\(total)"
        } else {
            cacheBadge = ""
        }
        if lib.continuous != nil {
            return (l10n.isChinese ? "\(status.localizedTitle) • 完整连续电台流" : "\(status.localizedTitle) • Continuous Mix") + cacheBadge
        }
        if l10n.isChinese {
            return "\(status.localizedTitle) • \(lib.tracks.count) 曲, \(lib.djClips.count) DJ, \(lib.ads.count) 广告\(cacheBadge)"
        }
        return "\(status.localizedTitle) • \(lib.tracks.count) tracks, \(lib.djClips.count) DJ, \(lib.ads.count) ads\(cacheBadge)"
    }
}

private struct SelfRadioEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var libraryManager: RadioLibraryManager
    let existing: CustomStationConfig?
    let isChinese: Bool
    var onSaved: (CustomStationConfig) -> Void

    @State private var name: String = ""
    @State private var frequency: String = "108.0 FM"
    @State private var shuffle: Bool = true
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var logoData: Data?
    @State private var pendingAudioURLs: [URL] = []
    @State private var showAudioPicker = false
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            Form {
                Section(isChinese ? "电台信息" : "Station Info") {
                    TextField(isChinese ? "电台名称（如 Self Radio）" : "Station Name", text: $name)
                    TextField("108.0 FM", text: $frequency)
                    Toggle(
                        isChinese ? "24/7 随机轮播（关闭则顺序播放）" : "24/7 Radio Shuffle (Off = Sequential)",
                        isOn: $shuffle
                    )
                }

                Section(isChinese ? "自定义台标" : "Station Logo") {
                    HStack(spacing: 12) {
                        if let logoData, let img = UIImage(data: logoData) {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 52, height: 52)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        } else if let lp = existing?.logoPath,
                                  let img = StationLogoLoader.imageFromFilePath(lp, maxPixelSize: 160) {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 52, height: 52)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                            Label(
                                isChinese ? "从相册选择台标图片" : "Pick Logo from Photos",
                                systemImage: "photo.on.rectangle"
                            )
                        }
                    }
                }

                Section(isChinese ? "本地音乐曲库" : "Local Music Files") {
                    Button {
                        showAudioPicker = true
                    } label: {
                        Label(
                            isChinese ? "选择音乐文件夹或多首音频文件" : "Pick Music Folder or Audio Files",
                            systemImage: "folder.badge.plus"
                        )
                    }
                    if !pendingAudioURLs.isEmpty {
                        Text(isChinese ? "待导入 \(pendingAudioURLs.count) 项音频/目录" : "\(pendingAudioURLs.count) item(s) queued for import")
                            .font(.caption)
                            .foregroundStyle(LeonidaTheme.cyanGlow)
                    } else if let existing {
                        let count = libraryManager.customStationTrackCount(for: existing.id)
                        Text(isChinese ? "当前已收录 \(count) 首曲目（支持追加导入）" : "Currently \(count) track(s) imported")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(isChinese ? "支持 MP3 / FLAC / M4A / WAV / AAC 及内嵌专辑封面" : "Supports MP3 / FLAC / M4A / WAV / AAC & embedded cover art")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(existing == nil ? (isChinese ? "新建自建电台" : "New Self Radio") : (isChinese ? "编辑自建电台" : "Edit Self Radio"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(isChinese ? "取消" : "Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isChinese ? "保存" : "Save") {
                        isSaving = true
                        Task {
                            if let saved = await libraryManager.saveCustomStation(
                                existingID: existing?.id,
                                name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Self Radio" : name,
                                frequency: frequency,
                                shuffle: shuffle,
                                logoImageData: logoData,
                                importedURLs: pendingAudioURLs
                            ) {
                                onSaved(saved)
                            }
                            isSaving = false
                            dismiss()
                        }
                    }
                    .disabled(isSaving)
                }
            }
            .onAppear {
                if let existing {
                    name = existing.name
                    frequency = existing.frequency
                    shuffle = existing.shuffle
                }
            }
            .onChange(of: selectedPhotoItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        await MainActor.run { logoData = data }
                    }
                }
            }
            .sheet(isPresented: $showAudioPicker) {
                DocumentLibraryPicker { urls in
                    pendingAudioURLs.append(contentsOf: urls)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

private struct DocumentLibraryPicker: UIViewControllerRepresentable {
    let onPick: ([URL]) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let types: [UTType] = [.folder, .audio, .mpeg4Audio, .mp3, .wav, .aiff]
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: false)
        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: ([URL]) -> Void
        init(onPick: @escaping ([URL]) -> Void) { self.onPick = onPick }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls)
        }
    }
}
