import SwiftUI
import UniformTypeIdentifiers

struct OfflineModelSettings: View {
    @ObservedObject var settings: ScannerSettingsStore
    let chinese: Bool
    @State private var picking = false
    @State private var busy = false
    @State private var message = ""
    @State private var removal: OfflineVehicleModels.Kind?

    var body: some View {
        Section {
            ForEach(OfflineVehicleModels.Kind.allCases, id: \.self) { kind in
                HStack {
                    Text(kind.title)
                    Spacer()
                    if settings.offlineModels.contains(kind) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        Button(chinese ? "移除" : "Remove", role: .destructive) { removal = kind }
                            .buttonStyle(.borderless)
                    } else {
                        Text(kind == .classifier ? "67.6 MB" : "96.9 MB").foregroundStyle(.secondary)
                    }
                }
            }
            if busy {
                HStack { ProgressView(); Text(chinese ? "正在处理模型…" : "Processing model…") }
            } else {
                Button { picking = true } label: {
                    Label(chinese ? "从文件导入 .vrcar" : "Import .vrcar files", systemImage: "folder.badge.plus")
                }
            }
            if !message.isEmpty { Text(message).font(.caption).foregroundStyle(.secondary) }
        } header: {
            Text(chinese ? "离线车型识别" : "Offline vehicle recognition")
        } footer: {
            Text(chinese ? "从本版 GitHub Release 下载任一模型，存到「文件」后导入。两款都装会综合排序。每款只需在本机编译一次，导入时请保持此页面打开。" : "Save either pack from this version’s GitHub release to Files. Import both for combined ranking. Keep this sheet open during the first compilation.")
        }
        .disabled(busy)
        .fileImporter(isPresented: $picking, allowedContentTypes: [UTType(filenameExtension: "vrcar") ?? .data], allowsMultipleSelection: true) { result in
            guard case .success(let files) = result else {
                message = chinese ? "无法打开文件，请先将模型下载到本机。" : "Save the model on this device and try again."
                return
            }
            busy = true
            message = ""
            Task { @MainActor in
                var notes: [String] = []
                for file in files {
                    do {
                        let kind = try await OfflineVehicleModels.shared.install(file)
                        notes.append(kind.title + (chinese ? " 已就绪" : " is ready"))
                    } catch OfflineVehicleModels.Failure.invalidPack {
                        notes.append(file.lastPathComponent + (chinese ? " 校验失败，请重新下载与当前版本匹配的文件。" : " failed verification. Download the matching release file again."))
                    } catch {
                        notes.append(file.lastPathComponent + " · " + error.localizedDescription)
                    }
                    settings.offlineModels = OfflineVehicleModels.installed()
                }
                message = notes.joined(separator: "\n")
                busy = false
            }
        }
        .confirmationDialog(chinese ? "移除后需要重新导入" : "You will need to import the model again.",
                            isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }),
                            titleVisibility: .visible, presenting: removal) { kind in
            Button((chinese ? "移除 " : "Remove ") + kind.title, role: .destructive) {
                busy = true
                message = ""
                Task { @MainActor in
                    do { try await OfflineVehicleModels.shared.remove(kind) }
                    catch { message = error.localizedDescription }
                    settings.offlineModels = OfflineVehicleModels.installed()
                    busy = false
                }
            }
        }
    }
}
