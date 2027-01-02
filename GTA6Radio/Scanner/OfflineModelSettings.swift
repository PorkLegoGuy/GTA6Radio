import SwiftUI
import UniformTypeIdentifiers

struct OfflineModelSettings: View {
    @ObservedObject var settings: ScannerSettingsStore
    let chinese: Bool
    @ObservedObject private var downloads = OfflineModelDownloads.shared
    @State private var picking = false
    @State private var removal: OfflineVehicleModels.Kind?

    var body: some View {
        Section {
            ForEach(OfflineVehicleModels.Kind.allCases, id: \.self) { kind in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(kind.title)
                            Text(kind.downloadSize).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if settings.offlineModels.contains(kind) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            Button(chinese ? "移除" : "Remove", role: .destructive) { removal = kind }
                                .buttonStyle(.borderless)
                                .disabled(downloads.isBusy)
                        } else if downloads.activeKind != kind {
                            Button {
                                downloads.download(kind, settings: settings, chinese: chinese)
                            } label: {
                                Label(chinese ? "下载" : "Download", systemImage: "arrow.down.circle")
                            }
                            .buttonStyle(.borderless)
                            .disabled(downloads.isBusy)
                        }
                    }
                    if downloads.activeKind == kind {
                        if downloads.phase == .downloading {
                            ProgressView(value: downloads.fraction)
                            HStack {
                                Text(ByteCountFormatter.string(fromByteCount: downloads.receivedBytes, countStyle: .decimal)
                                     + " / " + kind.downloadSize)
                                Spacer()
                                Text("\(Int(downloads.fraction * 100))%")
                            }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        } else {
                            HStack {
                                ProgressView()
                                Text(chinese ? "正在校验并编译模型…" : "Verifying and compiling model…")
                                    .font(.caption)
                            }
                        }
                        Button(downloads.cancelling ? (chinese ? "正在取消…" : "Cancelling…") : (chinese ? "取消" : "Cancel")) {
                            downloads.cancel()
                        }
                        .buttonStyle(.borderless)
                        .disabled(downloads.cancelling)
                    }
                }
            }
            if downloads.isBusy && downloads.activeKind == nil {
                HStack { ProgressView(); Text(chinese ? "正在处理模型…" : "Processing model…") }
            }
            Button { picking = true } label: {
                Label(chinese ? "从文件导入 .vrcar" : "Import .vrcar files", systemImage: "folder.badge.plus")
            }.disabled(downloads.isBusy)
            if !downloads.message.isEmpty {
                Text(downloads.message).font(.caption).foregroundStyle(.secondary)
            }
            Link(chinese ? "模型来源与许可 ↗" : "Model sources and licences ↗",
                 destination: URL(string: "https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/MODEL-NOTICES.txt")!)
                .font(.caption)
        } header: {
            Text(chinese ? "离线车型识别" : "Offline vehicle recognition")
        } footer: {
            Text(chinese
                 ? "点「下载」从项目 GitHub 仓库获取模型，校验后自动安装。两款都装会综合排序，模型不占安装包体积。首次安装需要在本机编译，请保持应用在前台。下载中可关闭设置，取消或失败后可重新下载，也保留文件导入。iOS 车身轮廓使用系统 Vision，无需分割模型。"
                 : "Download from the project’s GitHub release and install automatically after verification. Both models can rank matches together. Models are kept outside the app bundle. Keep the app in the foreground for the first compilation. You can close settings during a download or download again after cancellation or failure. File import is also available. iOS uses Apple Vision for outlines, so no segmentation model is needed.")
        }
        .onAppear { settings.offlineModels = OfflineVehicleModels.installed() }
        .fileImporter(isPresented: $picking, allowedContentTypes: [UTType(filenameExtension: "vrcar") ?? .data], allowsMultipleSelection: true) { result in
            if case .success(let files) = result {
                downloads.importFiles(files, settings: settings, chinese: chinese)
            } else if case .failure(let error) = result {
                downloads.message = error.localizedDescription
            }
        }
        .confirmationDialog(chinese ? "移除后可重新下载或导入" : "You can download or import the model again.",
                            isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }),
                            titleVisibility: .visible, presenting: removal) { kind in
            Button((chinese ? "移除 " : "Remove ") + kind.title, role: .destructive) {
                downloads.remove(kind, settings: settings, chinese: chinese)
            }
        }
    }
}

/// The shared owner survives settings dismissal. Only one model operation runs at a time.
@MainActor
final class OfflineModelDownloads: ObservableObject {
    static let shared = OfflineModelDownloads()
    enum Phase { case idle, downloading, installing, importing, removing }
    enum Failure: Error { case invalidResponse, unexpectedSize }
    @Published private(set) var phase = Phase.idle
    @Published private(set) var activeKind: OfflineVehicleModels.Kind?
    @Published private(set) var receivedBytes: Int64 = 0
    @Published private(set) var cancelling = false
    @Published var message = ""
    typealias Fetch = @Sendable (OfflineVehicleModels.Kind, @escaping @Sendable (Int64) -> Void) async throws -> URL
    private let fetch: Fetch
    init(fetch: @escaping Fetch = { kind, progress in
        try await OfflineModelDownloads.fetchPack(kind, progress: progress)
    }) { self.fetch = fetch }
    private var work: Task<Void, Never>?
    private var operationID: UUID?
    var isBusy: Bool { phase != .idle }
    var fraction: Double {
        guard let activeKind else { return 0 }
        return min(1, max(0, Double(receivedBytes) / Double(activeKind.downloadBytes)))
    }

    func download(_ kind: OfflineVehicleModels.Kind, settings: ScannerSettingsStore, chinese: Bool) {
        guard !isBusy else { return }
        let id = begin(.downloading, kind: kind)
        work = Task { [self] in
            defer { finish(settings: settings) }
            do {
                let file = try await fetch(kind) { [weak self] bytes in
                    Task { @MainActor in
                        guard self?.operationID == id, self?.phase == .downloading else { return }
                        self?.receivedBytes = bytes
                    }
                }
                defer { try? FileManager.default.removeItem(at: file) }
                try Task.checkCancellation()
                phase = .installing
                try await OfflineVehicleModels.shared.install(file, expectedKind: kind)
                message = kind.title + (chinese ? " 已就绪" : " is ready")
            } catch {
                if Task.isCancelled {
                    message = chinese ? "已取消，可点下载重试。" : "Cancelled. Tap Download to try again."
                } else if error is Failure || error is OfflineVehicleModels.Failure {
                    message = chinese ? "模型校验失败，请点下载重试。已有模型未改动。" : "Model verification failed. Tap Download to try again. Existing models were kept."
                } else {
                    message = (chinese ? "下载或安装失败，可点下载重试。" : "Download or installation failed. Tap Download to try again. ") + "\n" + error.localizedDescription
                }
            }
        }
    }

    nonisolated static func fetchPack(_ kind: OfflineVehicleModels.Kind,
                                     progress update: @escaping @Sendable (Int64) -> Void,
                                     resourceTimeout: TimeInterval = 3_600) async throws -> URL {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 45
        configuration.timeoutIntervalForResource = resourceTimeout
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let progress = ModelPackDownloadProgress(maximumBytes: kind.downloadBytes, update: update)
        do {
            let (file, response) = try await session.download(from: kind.downloadURL, delegate: progress)
            do {
                try Task.checkCancellation()
                try validate(response: response, file: file, kind: kind)
                return file
            } catch {
                try? FileManager.default.removeItem(at: file)
                throw error
            }
        } catch {
            if progress.exceededLimit { throw Failure.unexpectedSize }
            throw error
        }
    }

    /// Check the immutable release length before parsing weights. The installer also checks SHA-256.
    nonisolated static func validate(response: URLResponse, file: URL, kind: OfflineVehicleModels.Kind) throws {
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.url?.scheme == "https" else {
            throw Failure.invalidResponse
        }
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        guard (attributes[.size] as? NSNumber)?.int64Value == kind.downloadBytes,
              response.expectedContentLength < 0 || response.expectedContentLength == kind.downloadBytes else {
            throw Failure.unexpectedSize
        }
    }

    func cancel() {
        guard activeKind != nil, !cancelling else { return }
        cancelling = true
        work?.cancel()
    }

    func importFiles(_ files: [URL], settings: ScannerSettingsStore, chinese: Bool) {
        guard !isBusy, !files.isEmpty else { return }
        begin(.importing)
        work = Task {
            defer { finish(settings: settings) }
            var notes: [String] = []
            for file in files {
                do {
                    let kind = try await OfflineVehicleModels.shared.install(file)
                    notes.append(kind.title + (chinese ? " 已就绪" : " is ready"))
                } catch OfflineVehicleModels.Failure.invalidPack {
                    notes.append(file.lastPathComponent + (chinese ? " 校验失败，请重新下载。" : " failed verification. Download the file again."))
                } catch {
                    notes.append(file.lastPathComponent + " · " + error.localizedDescription)
                }
                settings.offlineModels = OfflineVehicleModels.installed()
            }
            message = notes.joined(separator: "\n")
        }
    }

    func remove(_ kind: OfflineVehicleModels.Kind, settings: ScannerSettingsStore, chinese: Bool) {
        guard !isBusy else { return }
        begin(.removing)
        work = Task {
            defer { finish(settings: settings) }
            do {
                try await OfflineVehicleModels.shared.remove(kind)
                message = kind.title + (chinese ? " 已移除" : " was removed")
            } catch { message = error.localizedDescription }
        }
    }

    @discardableResult private func begin(_ phase: Phase, kind: OfflineVehicleModels.Kind? = nil) -> UUID {
        let id = UUID()
        operationID = id
        self.phase = phase
        activeKind = kind
        receivedBytes = 0
        cancelling = false
        message = ""
        return id
    }

    private func finish(settings: ScannerSettingsStore) {
        settings.offlineModels = OfflineVehicleModels.installed()
        operationID = nil
        phase = .idle
        activeKind = nil
        cancelling = false
        work = nil
    }
}

/// URLSession writes to disk. Never buffer the ~100 MB pack in application memory.
private final class ModelPackDownloadProgress: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let maximumBytes: Int64
    private let update: @Sendable (Int64) -> Void
    private let lock = NSLock()
    private var oversized = false
    var exceededLimit: Bool { lock.withLock { oversized } }

    init(maximumBytes: Int64, update: @escaping @Sendable (Int64) -> Void) {
        self.maximumBytes = maximumBytes
        self.update = update
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesWritten > maximumBytes || totalBytesExpectedToWrite > maximumBytes {
            lock.withLock { oversized = true }
            downloadTask.cancel()
            return
        }
        update(totalBytesWritten)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
}
