import SwiftUI
import UniformTypeIdentifiers

struct LibrarySettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var controller: RadioAudioController
    @ObservedObject var libraryManager: RadioLibraryManager
    @ObservedObject private var l10n = LocalizationManager.shared

    @State private var showPicker = false
    @State private var draftCustomURL: String = ""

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

private struct DocumentLibraryPicker: UIViewControllerRepresentable {
    let onPick: ([URL]) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let types: [UTType] = [.folder, .audio, .mpeg4Audio, .mp3]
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
