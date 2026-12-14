import CoreGraphics
import CoreML
import CoreVideo
import Foundation
import UIKit

struct CarClassifierManifest: Codable {
    let version: Int?
    let name: String?
    let engine: String?
    let inputSize: Int?
    let modelURL: String
    let yolo384URL: String?
    let yolo640URL: String?
    let fastSam384URL: String?
    let vehicleDinoURL: String?
    let vehicleDinoMakesURL: String?
    let vehicleDinoModelsURL: String?
    let labelsURL: String?
    let labels: [String]?
    let visionApiURL: String?
}

struct YOLOLetterboxInfo: Equatable {
    let inputSize: Int
    let scale: CGFloat
    let padX: CGFloat
    let padY: CGFloat
    let scaledWidth: CGFloat
    let scaledHeight: CGFloat
}

struct YOLOSegmentationOutput {
    let polygons: [[CGPoint]]
    let maskImage: UIImage?
    let boundingBox: CGRect
    let confidence: Float
    let classID: Int
}

@MainActor
final class CoreMLVehicleModelManager: ObservableObject {
    static let shared = CoreMLVehicleModelManager()

    /// COCO 80-class IDs corresponding to vehicles (`car`, `motorcycle`, `bus`, `truck`).
    nonisolated static let cocoVehicleClassIDs: Set<Int> = [2, 3, 5, 7]

    nonisolated static func isCOCOVehicleClass(_ id: Int) -> Bool {
        cocoVehicleClassIDs.contains(id)
    }

    @Published var manifestURL: String {
        didSet { UserDefaults.standard.set(manifestURL, forKey: "scanner.coreMLManifestURL") }
    }
    @Published private(set) var isDownloading = false
    @Published private(set) var isModelInstalled = false
    @Published private(set) var isFullThreeModelPackInstalled = false
    @Published private(set) var downloadProgress: Double = 0
    @Published private(set) var downloadDetailText: String = ""
    @Published private(set) var statusMessage: String?

    private let modelDir: URL
    private let yolo384URL: URL
    private let yolo640URL: URL
    private let fastSam384URL: URL
    private let legacySingleYoloURL: URL
    private let legacyClassifierURL: URL
    private let legacyLabelsURL: URL
    private let legacyDinoDir: URL

    private var cachedYolo384: MLModel?
    private var cachedYolo640: MLModel?
    private var cachedFastSam384: MLModel?

    private init() {
        self.manifestURL = UserDefaults.standard.string(forKey: "scanner.coreMLManifestURL") ?? ""
        let appSup = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.modelDir = appSup.appendingPathComponent("VehicleModels", isDirectory: true)
        self.yolo384URL = modelDir.appendingPathComponent("YOLO11nSeg384.mlmodelc", isDirectory: true)
        self.yolo640URL = modelDir.appendingPathComponent("YOLO11nSeg640.mlmodelc", isDirectory: true)
        self.fastSam384URL = modelDir.appendingPathComponent("FastSAMS384.mlmodelc", isDirectory: true)
        self.legacySingleYoloURL = modelDir.appendingPathComponent("YOLO11nSeg.mlmodelc", isDirectory: true)
        self.legacyClassifierURL = modelDir.appendingPathComponent("CarClassifier.mlmodelc", isDirectory: true)
        self.legacyLabelsURL = modelDir.appendingPathComponent("labels.json")
        self.legacyDinoDir = modelDir.appendingPathComponent("VehicleDINO", isDirectory: true)

        try? FileManager.default.createDirectory(at: modelDir, withIntermediateDirectories: true)
        cleanupLegacyModels()
        refreshInstalledState()
    }

    private func cleanupLegacyModels() {
        try? FileManager.default.removeItem(at: legacyClassifierURL)
        try? FileManager.default.removeItem(at: legacyLabelsURL)
        try? FileManager.default.removeItem(at: legacyDinoDir)
        let fm = FileManager.default
        if fm.fileExists(atPath: legacySingleYoloURL.path), !fm.fileExists(atPath: yolo384URL.path) {
            try? fm.moveItem(at: legacySingleYoloURL, to: yolo384URL)
        }
    }

    func refreshInstalledState() {
        let fm = FileManager.default
        let has384 = fm.fileExists(atPath: yolo384URL.path)
        let has640 = fm.fileExists(atPath: yolo640URL.path)
        let hasSam = fm.fileExists(atPath: fastSam384URL.path)
        isModelInstalled = has384 || has640 || hasSam
        isFullThreeModelPackInstalled = has384 && has640 && hasSam
    }

    nonisolated static func deriveDefaultModelManifestURL(fromRadioSourceURL raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let parsed = URL(string: trimmed),
              let scheme = parsed.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        let baseDir: URL = parsed.pathExtension.lowercased() == "json"
            ? parsed.deletingLastPathComponent()
            : parsed
        let cleanBase = baseDir.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !cleanBase.isEmpty else { return nil }
        return "\(cleanBase)/models/car_model_manifest.json"
    }

    nonisolated static func makeLetterboxInfo(origWidth: CGFloat, origHeight: CGFloat, inputSize: Int = 384) -> YOLOLetterboxInfo {
        let safeW = max(1, origWidth)
        let safeH = max(1, origHeight)
        let target = CGFloat(inputSize)
        let scale = min(target / safeW, target / safeH)
        let scaledW = safeW * scale
        let scaledH = safeH * scale
        let padX = (target - scaledW) * 0.5
        let padY = (target - scaledH) * 0.5
        return YOLOLetterboxInfo(
            inputSize: inputSize,
            scale: scale,
            padX: padX,
            padY: padY,
            scaledWidth: scaledW,
            scaledHeight: scaledH
        )
    }

    nonisolated static func unmapNormalizedPoint(xInput: CGFloat, yInput: CGFloat, info: YOLOLetterboxInfo) -> CGPoint {
        let nx = max(0, min(1, (xInput - info.padX) / max(1, info.scaledWidth)))
        let ny = max(0, min(1, (yInput - info.padY) / max(1, info.scaledHeight)))
        return CGPoint(x: nx, y: ny)
    }

    nonisolated static var bundledModelManifestURL: String {
        let raw = Bundle.main.object(forInfoDictionaryKey: "ViceModelManifestURL") as? String ?? ""
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "$(VICE_MODEL_MANIFEST_URL)" else { return "" }
        return trimmed
    }

    var effectiveManifestURL: String {
        let trimmed = manifestURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        if let derived = Self.deriveDefaultModelManifestURL(fromRadioSourceURL: RadioLibraryManager.shared.remoteManifestOrBaseURL) {
            return derived
        }
        return Self.bundledModelManifestURL
    }

    func applyDerivedRadioSourceURLIfNeeded() {
        guard manifestURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if let derived = Self.deriveDefaultModelManifestURL(fromRadioSourceURL: RadioLibraryManager.shared.remoteManifestOrBaseURL) {
            manifestURL = derived
        }
    }

    // MARK: - Download 3-Model R2 Segmentation Pack (YOLO-384 + YOLO-640 + FastSAM-s-384)

    func downloadAndCompileModel() async {
        let trimmed = effectiveManifestURL
        guard !trimmed.isEmpty, let url = URL(string: trimmed) else {
            statusMessage = LocalizationManager.t("请先填写 R2 清单 car_model_manifest.json 地址", "Enter your R2 manifest.json URL first")
            return
        }
        if manifestURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            manifestURL = trimmed
        }

        isDownloading = true
        downloadProgress = 0
        downloadDetailText = ""
        statusMessage = LocalizationManager.t("正在拉取 R2 分割模型清单...", "Fetching R2 model manifest...")
        defer { isDownloading = false }

        do {
            var targets: [(name: String, url: URL, compiledDest: URL)] = []

            if trimmed.lowercased().hasSuffix(".json") {
                let (manifestData, mResp) = try await URLSession.shared.data(from: url)
                if let http = mResp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    statusMessage = LocalizationManager.t("清单请求失败 HTTP \(http.statusCode)", "Manifest HTTP \(http.statusCode)")
                    return
                }
                let decoded = try JSONDecoder().decode(CarClassifierManifest.self, from: manifestData)

                if let u384 = (decoded.yolo384URL ?? decoded.modelURL).nonEmptyURL {
                    targets.append(("YOLO-384", u384, yolo384URL))
                }
                if let u640 = decoded.yolo640URL?.nonEmptyURL {
                    targets.append(("YOLO-640", u640, yolo640URL))
                }
                if let uSam = decoded.fastSam384URL?.nonEmptyURL {
                    targets.append(("FastSAM-s-384", uSam, fastSam384URL))
                }
                if let visionURL = decoded.visionApiURL?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !visionURL.isEmpty {
                    ScannerSettingsStore.shared.discoveredWorkerEndpoint = visionURL
                }
            } else {
                targets.append(("YOLO-384", url, yolo384URL))
            }

            guard !targets.isEmpty else {
                statusMessage = LocalizationManager.t("清单中未找到有效的 CoreML 模型地址", "No valid CoreML model URL found in manifest")
                return
            }

            let count = Double(targets.count)
            for (idx, item) in targets.enumerated() {
                let baseShare = Double(idx) / count
                let span = 1.0 / count
                statusMessage = LocalizationManager.t(
                    "正在下载 \(item.name) (\(idx + 1)/\(targets.count))...",
                    "Downloading \(item.name) (\(idx + 1)/\(targets.count))..."
                )

                let rawFile = modelDir.appendingPathComponent("raw_\(idx).mlmodel")
                try await streamDownload(from: item.url, to: rawFile) { frac, detail in
                    self.downloadProgress = min(0.98, baseShare + frac * span * 0.90)
                    self.downloadDetailText = "\(item.name) · \(detail)"
                }

                statusMessage = LocalizationManager.t(
                    "正在编译 \(item.name) 到 Neural Engine...",
                    "Compiling \(item.name)..."
                )
                downloadProgress = min(0.99, baseShare + span * 0.95)
                let compiledTemp = try await MLModel.compileModel(at: rawFile)
                try? FileManager.default.removeItem(at: rawFile)
                try? FileManager.default.removeItem(at: item.compiledDest)
                try FileManager.default.moveItem(at: compiledTemp, to: item.compiledDest)
            }

            cachedYolo384 = nil
            cachedYolo640 = nil
            cachedFastSam384 = nil
            cleanupLegacyModels()
            refreshInstalledState()
            downloadProgress = 1.0
            downloadDetailText = ""
            statusMessage = isFullThreeModelPackInstalled
                ? LocalizationManager.t("三合一精准抠图包已就绪（YOLO-384 + YOLO-640 + FastSAM-s）", "3-Model Segmentation Pack Ready")
                : LocalizationManager.t("车体分割模型已就绪", "Segmentation Model Ready")
        } catch {
            downloadDetailText = ""
            statusMessage = LocalizationManager.t("安装失败：\(error.localizedDescription)", "Install failed: \(error.localizedDescription)")
        }
    }

    func removeInstalledModel() {
        for u in [yolo384URL, yolo640URL, fastSam384URL, legacySingleYoloURL, legacyClassifierURL] {
            try? FileManager.default.removeItem(at: u)
        }
        cachedYolo384 = nil
        cachedYolo640 = nil
        cachedFastSam384 = nil
        refreshInstalledState()
        statusMessage = LocalizationManager.t("已删除本地分割模型缓存", "Removed segmentation models")
    }

    // MARK: - 3-Model Segmentation Pipeline (YOLO-384 + YOLO-640 + FastSAM-s-384)

    func segmentLiveWithYOLO384(in cgImage: CGImage) async -> YOLOSegmentationOutput? {
        let model = loadYolo384Model()
        let samModel = loadFastSam384Model()
        guard model != nil || samModel != nil else { return nil }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                if let model,
                   let yoloRes = Self.runSegmentationModel(
                       model: model,
                       cgImage: cgImage,
                       inputSize: 384,
                       vehicleClassesOnly: true,
                       scoreThreshold: 0.18,
                       targetBoxToMatch: nil
                   ) {
                    continuation.resume(returning: yoloRes)
                    return
                }
                if let samModel,
                   let samCenter = Self.runSegmentationModel(
                       model: samModel,
                       cgImage: cgImage,
                       inputSize: 384,
                       vehicleClassesOnly: false,
                       scoreThreshold: 0.30,
                       targetBoxToMatch: nil
                   ) {
                    let w = CGFloat(cgImage.width)
                    let h = CGFloat(cgImage.height)
                    let padded = samCenter.boundingBox.insetBy(dx: -0.08, dy: -0.08)
                        .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                    let cropRect = CGRect(
                        x: padded.origin.x * w,
                        y: padded.origin.y * h,
                        width: max(32, padded.width * w),
                        height: max(32, padded.height * h)
                    )
                    let cropCG = cgImage.cropping(to: cropRect) ?? cgImage
                    let labels = VehicleVisionFilter.classifyCGImage(cropCG)
                    let decision = VehicleVisionFilter.evaluate(labels: labels)
                    if decision.isVehicle {
                        continuation.resume(returning: samCenter)
                        return
                    }
                }
                continuation.resume(returning: nil)
            }
        }
    }

    func segmentAndRefineStill(in cgImage: CGImage) async -> YOLOSegmentationOutput? {
        let model640 = loadYolo640Model()
        let model384 = loadYolo384Model()
        let samModel = loadFastSam384Model()

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                var baseSeg: YOLOSegmentationOutput?
                var used640 = false
                if let model640 {
                    baseSeg = Self.runSegmentationModel(
                        model: model640,
                        cgImage: cgImage,
                        inputSize: 640,
                        vehicleClassesOnly: true,
                        scoreThreshold: 0.20,
                        targetBoxToMatch: nil
                    )
                    used640 = (baseSeg != nil)
                }
                if baseSeg == nil, let model384 {
                    baseSeg = Self.runSegmentationModel(
                        model: model384,
                        cgImage: cgImage,
                        inputSize: 384,
                        vehicleClassesOnly: true,
                        scoreThreshold: 0.20,
                        targetBoxToMatch: nil
                    )
                }

                if let yoloMatch = baseSeg {
                    // Preserve YOLO-640's higher-res mask; only refine with FastSAM-s-384 when running YOLO-384.
                    if !used640,
                       let samModel,
                       let samRefined = Self.runSegmentationModel(
                           model: samModel,
                           cgImage: cgImage,
                           inputSize: 384,
                           vehicleClassesOnly: false,
                           scoreThreshold: 0.28,
                           targetBoxToMatch: yoloMatch.boundingBox
                       ) {
                        continuation.resume(returning: YOLOSegmentationOutput(
                            polygons: samRefined.polygons,
                            maskImage: samRefined.maskImage ?? yoloMatch.maskImage,
                            boundingBox: yoloMatch.boundingBox,
                            confidence: max(yoloMatch.confidence, samRefined.confidence),
                            classID: yoloMatch.classID
                        ))
                        return
                    }
                    continuation.resume(returning: yoloMatch)
                    return
                }

                // If YOLO misses a close-up die-cast or LEGO car model, let FastSAM segment center object
                // and verify it through VehicleVisionFilter so keyboards/chargers stay strictly rejected.
                if let samModel,
                   let samCenter = Self.runSegmentationModel(
                       model: samModel,
                       cgImage: cgImage,
                       inputSize: 384,
                       vehicleClassesOnly: false,
                       scoreThreshold: 0.30,
                       targetBoxToMatch: nil
                   ) {
                    let w = CGFloat(cgImage.width)
                    let h = CGFloat(cgImage.height)
                    let padded = samCenter.boundingBox.insetBy(dx: -0.08, dy: -0.08)
                        .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                    let cropRect = CGRect(
                        x: padded.origin.x * w,
                        y: padded.origin.y * h,
                        width: max(32, padded.width * w),
                        height: max(32, padded.height * h)
                    )
                    let cropCG = cgImage.cropping(to: cropRect) ?? cgImage
                    let labels = VehicleVisionFilter.classifyCGImage(cropCG)
                    let decision = VehicleVisionFilter.evaluate(labels: labels)
                    if decision.isVehicle {
                        continuation.resume(returning: samCenter)
                        return
                    }
                }

                continuation.resume(returning: nil)
            }
        }
    }

    // MARK: - CoreML Model Loaders & Segmentation Helpers

    private func loadYolo384Model() -> MLModel? {
        if let cachedYolo384 { return cachedYolo384 }
        guard FileManager.default.fileExists(atPath: yolo384URL.path),
              let loaded = try? Self.loadCompiledModel(at: yolo384URL) else { return nil }
        cachedYolo384 = loaded
        return loaded
    }

    private func loadYolo640Model() -> MLModel? {
        if let cachedYolo640 { return cachedYolo640 }
        guard FileManager.default.fileExists(atPath: yolo640URL.path),
              let loaded = try? Self.loadCompiledModel(at: yolo640URL) else { return nil }
        cachedYolo640 = loaded
        return loaded
    }

    private func loadFastSam384Model() -> MLModel? {
        if let cachedFastSam384 { return cachedFastSam384 }
        guard FileManager.default.fileExists(atPath: fastSam384URL.path),
              let loaded = try? Self.loadCompiledModel(at: fastSam384URL) else { return nil }
        cachedFastSam384 = loaded
        return loaded
    }

    private nonisolated static func loadCompiledModel(at url: URL) throws -> MLModel {
        let cfg = MLModelConfiguration()
        cfg.computeUnits = .all
        return try MLModel(contentsOf: url, configuration: cfg)
    }

    private nonisolated static func runSegmentationModel(
        model: MLModel,
        cgImage: CGImage,
        inputSize: Int,
        vehicleClassesOnly: Bool,
        scoreThreshold: Float,
        targetBoxToMatch: CGRect?
    ) -> YOLOSegmentationOutput? {
        let info = makeLetterboxInfo(
            origWidth: CGFloat(cgImage.width),
            origHeight: CGFloat(cgImage.height),
            inputSize: inputSize
        )
        guard let pixelBuffer = makeLetterboxedPixelBuffer(from: cgImage, info: info),
              let input = try? MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(pixelBuffer: pixelBuffer)]),
              let output = try? model.prediction(from: input),
              let detections = output.featureValue(for: "detections")?.multiArrayValue,
              let protos = output.featureValue(for: "protos")?.multiArrayValue else {
            return nil
        }

        let detShape = detections.shape.map(\.intValue)
        let protoShape = protos.shape.map(\.intValue)
        guard detShape.count == 3, protoShape.count == 4,
              detShape[1] > 36, protoShape[1] == 32 else {
            return nil
        }

        let numChannels = detShape[1]
        let numClasses = numChannels - 36
        let maskOffset = 4 + numClasses
        let numAnchors = detShape[2]
        let mh = protoShape[2]
        let mw = protoShape[3]
        let inputF = Double(inputSize)

        var bestAnchor = -1
        var bestClassID = 2
        var bestScore: Float = 0
        var bestRank: Float = -Float.infinity

        detections.withUnsafeBytes { detRaw in
            let isF16 = detections.dataType == .float16
            let strides = detections.strides.map(\.intValue)
            let s1 = strides[1]
            let s2 = strides[2]

            @inline(__always)
            func readDet(_ c: Int, _ a: Int) -> Float {
                let idx = c * s1 + a * s2
                if isF16 {
                    return float16ToFloat32(detRaw.bindMemory(to: UInt16.self)[idx])
                } else {
                    return detRaw.bindMemory(to: Float32.self)[idx]
                }
            }

            let candidateClasses: [Int] = vehicleClassesOnly
                ? cocoVehicleClassIDs.filter { $0 < numClasses }
                : Array(0..<numClasses)

            for a in 0..<numAnchors {
                var topClass = -1
                var topConf: Float = 0
                for cid in candidateClasses {
                    let conf = readDet(4 + cid, a)
                    if conf > topConf {
                        topConf = conf
                        topClass = cid
                    }
                }
                guard topConf >= scoreThreshold else { continue }

                let cx = CGFloat(readDet(0, a))
                let cy = CGFloat(readDet(1, a))
                let bw = CGFloat(readDet(2, a))
                let bh = CGFloat(readDet(3, a))

                let topLeft = unmapNormalizedPoint(xInput: cx - bw * 0.5, yInput: cy - bh * 0.5, info: info)
                let botRight = unmapNormalizedPoint(xInput: cx + bw * 0.5, yInput: cy + bh * 0.5, info: info)
                let candBox = CGRect(
                    x: topLeft.x,
                    y: topLeft.y,
                    width: max(0.01, botRight.x - topLeft.x),
                    height: max(0.01, botRight.y - topLeft.y)
                )
                let area = candBox.width * candBox.height
                guard area >= 0.015, area <= 0.92 else { continue }

                let rank: Float
                if let targetBoxToMatch {
                    let iou = intersectionOverUnion(candBox, targetBoxToMatch)
                    guard iou >= 0.45 else { continue }
                    rank = Float(iou) * 2.0 + topConf * 0.25
                } else {
                    rank = VisionContourExtractor.rankVehicleCandidate(box: candBox, confidence: topConf)
                }

                if rank > bestRank {
                    bestRank = rank
                    bestScore = topConf
                    bestClassID = max(0, topClass)
                    bestAnchor = a
                }
            }
        }

        guard bestAnchor >= 0 else { return nil }

        var cx: Double = 0
        var cy: Double = 0
        var bw: Double = 0
        var bh: Double = 0
        var maskCoeffs = [Float](repeating: 0, count: 32)

        detections.withUnsafeBytes { detRaw in
            let isF16 = detections.dataType == .float16
            let strides = detections.strides.map(\.intValue)
            let s1 = strides[1]
            let s2 = strides[2]

            @inline(__always)
            func readDet(_ c: Int) -> Float {
                let idx = c * s1 + bestAnchor * s2
                if isF16 {
                    return float16ToFloat32(detRaw.bindMemory(to: UInt16.self)[idx])
                } else {
                    return detRaw.bindMemory(to: Float32.self)[idx]
                }
            }

            cx = Double(readDet(0))
            cy = Double(readDet(1))
            bw = Double(readDet(2))
            bh = Double(readDet(3))
            for k in 0..<32 {
                maskCoeffs[k] = readDet(maskOffset + k)
            }
        }

        let x1 = max(0.0, cx - bw * 0.5)
        let x2 = min(inputF, cx + bw * 0.5)
        let y1 = max(0.0, cy - bh * 0.5)
        let y2 = min(inputF, cy + bh * 0.5)

        let activeX1 = max(0, Int(floor(Double(info.padX) / inputF * Double(mw))))
        let activeX2 = min(mw, max(activeX1 + 2, Int(ceil(Double(info.padX + info.scaledWidth) / inputF * Double(mw)))))
        let activeY1 = max(0, Int(floor(Double(info.padY) / inputF * Double(mh))))
        let activeY2 = min(mh, max(activeY1 + 2, Int(ceil(Double(info.padY + info.scaledHeight) / inputF * Double(mh)))))

        let activeW = activeX2 - activeX1
        let activeH = activeY2 - activeY1
        guard activeW >= 4, activeH >= 4 else { return nil }

        let bx1 = max(activeX1, Int(floor(x1 / inputF * Double(mw))))
        let bx2 = min(activeX2, Int(ceil(x2 / inputF * Double(mw))))
        let by1 = max(activeY1, Int(floor(y1 / inputF * Double(mh))))
        let by2 = min(activeY2, Int(ceil(y2 / inputF * Double(mh))))
        guard bx2 > bx1, by2 > by1 else { return nil }

        var maskPixels = [UInt8](repeating: 0, count: activeW * activeH)
        var logitGrid = [Float](repeating: -10.0, count: mw * mh)
        var foregroundCount = 0

        protos.withUnsafeBytes { protoRaw in
            let isF16 = protos.dataType == .float16
            let ps = protos.strides.map(\.intValue)
            let p1 = ps[1]
            let p2 = ps[2]
            let p3 = ps[3]

            let padBx1 = max(0, bx1 - 1)
            let padBx2 = min(mw, bx2 + 1)
            let padBy1 = max(0, by1 - 1)
            let padBy2 = min(mh, by2 + 1)

            for py in padBy1..<padBy2 {
                let gRow = py * mw
                for px in padBx1..<padBx2 {
                    var sum: Float = 0
                    for c in 0..<32 {
                        let idx = c * p1 + py * p2 + px * p3
                        let v: Float = isF16
                            ? float16ToFloat32(protoRaw.bindMemory(to: UInt16.self)[idx])
                            : protoRaw.bindMemory(to: Float32.self)[idx]
                        sum += maskCoeffs[c] * v
                    }
                    logitGrid[gRow + px] = sum
                    if py >= by1 && py < by2 && px >= bx1 && px < bx2, sum > 0.45 {
                        maskPixels[(py - activeY1) * activeW + (px - activeX1)] = 255
                        foregroundCount += 1
                    }
                }
            }
        }

        guard foregroundCount >= 12 else { return nil }

        // Upsample continuous logits 4x bilinearly with inward-eroded threshold [0.63..0.75]
        // so YOLO/FastSAM masks never show coarse 24px block steps or edge leakage.
        let scaleUp = 4
        let outW = max(64, min(640, Int((Double(info.scaledWidth) / inputF * Double(mw) * Double(scaleUp)).rounded())))
        let outH = max(64, min(640, Int((Double(info.scaledHeight) / inputF * Double(mh) * Double(scaleUp)).rounded())))
        var alphaPixels = [UInt8](repeating: 0, count: outW * outH * 4)

        for oy in 0..<outH {
            let v = (Double(oy) + 0.5) / Double(outH)
            let yIn = Double(info.padY) + v * Double(info.scaledHeight)
            guard yIn >= y1 && yIn <= y2 else { continue }
            let fy = max(0.0, min(Double(mh - 1), yIn / inputF * Double(mh) - 0.5))
            let y0 = Int(floor(fy))
            let y1i = min(mh - 1, y0 + 1)
            let wy = Float(fy - Double(y0))
            let row0 = y0 * mw
            let row1 = y1i * mw
            let outRow = oy * outW

            for ox in 0..<outW {
                let u = (Double(ox) + 0.5) / Double(outW)
                let xIn = Double(info.padX) + u * Double(info.scaledWidth)
                guard xIn >= x1 && xIn <= x2 else { continue }
                let fx = max(0.0, min(Double(mw - 1), xIn / inputF * Double(mw) - 0.5))
                let x0 = Int(floor(fx))
                let x1i = min(mw - 1, x0 + 1)
                let wx = Float(fx - Double(x0))

                let l00 = logitGrid[row0 + x0]
                let l10 = logitGrid[row0 + x1i]
                let l01 = logitGrid[row1 + x0]
                let l11 = logitGrid[row1 + x1i]
                let top = l00 + (l10 - l00) * wx
                let bot = l01 + (l11 - l01) * wx
                let logit = top + (bot - top) * wy

                let prob = 1.0 / (1.0 + expf(-logit))
                let soft = max(0.0, min(1.0, (prob - 0.63) / 0.12))
                if soft > 0 {
                    let a = UInt8((soft * 255.0).rounded())
                    let p4 = (outRow + ox) * 4
                    alphaPixels[p4] = a
                    alphaPixels[p4 + 1] = a
                    alphaPixels[p4 + 2] = a
                    alphaPixels[p4 + 3] = a
                }
            }
        }

        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let provider = CGDataProvider(data: Data(maskPixels) as CFData),
              let maskCG = CGImage(
                  width: activeW,
                  height: activeH,
                  bitsPerComponent: 8,
                  bitsPerPixel: 8,
                  bytesPerRow: activeW,
                  space: colorSpace,
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: true,
                  intent: .defaultIntent
              ),
              let polys = VisionContourExtractor.traceContours(fromMaskCGImage: maskCG),
              !polys.isEmpty else {
            return nil
        }

        var alphaMaskImage: UIImage?
        let rgbSpace = CGColorSpaceCreateDeviceRGB()
        if let alphaProvider = CGDataProvider(data: Data(alphaPixels) as CFData),
           let alphaCG = CGImage(
               width: outW,
               height: outH,
               bitsPerComponent: 8,
               bitsPerPixel: 32,
               bytesPerRow: outW * 4,
               space: rgbSpace,
               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
               provider: alphaProvider,
               decode: nil,
               shouldInterpolate: true,
               intent: .defaultIntent
           ) {
            alphaMaskImage = UIImage(cgImage: alphaCG)
        }

        let box = VisionContourExtractor.boundingBox(for: polys)
        return YOLOSegmentationOutput(
            polygons: polys,
            maskImage: alphaMaskImage,
            boundingBox: box,
            confidence: bestScore,
            classID: bestClassID
        )
    }

    nonisolated static func intersectionOverUnion(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let inter = a.intersection(b)
        guard !inter.isNull, inter.width > 0, inter.height > 0 else { return 0 }
        let interArea = inter.width * inter.height
        let unionArea = (a.width * a.height) + (b.width * b.height) - interArea
        return unionArea > 0 ? (interArea / unionArea) : 0
    }

    private nonisolated static func makeLetterboxedPixelBuffer(
        from cgImage: CGImage,
        info: YOLOLetterboxInfo
    ) -> CVPixelBuffer? {
        var pb: CVPixelBuffer?
        let attrs: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true
        ]
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            info.inputSize,
            info.inputSize,
            kCVPixelFormatType_32BGRA,
            attrs as CFDictionary,
            &pb
        )
        guard status == kCVReturnSuccess, let pixelBuffer = pb else { return nil }
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: CVPixelBufferGetBaseAddress(pixelBuffer),
            width: info.inputSize,
            height: info.inputSize,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
            space: colorSpace,
            bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        ) else {
            return nil
        }

        let gray = 114.0 / 255.0
        ctx.setFillColor(red: gray, green: gray, blue: gray, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: info.inputSize, height: info.inputSize))
        ctx.interpolationQuality = .high
        ctx.draw(
            cgImage,
            in: CGRect(x: info.padX, y: info.padY, width: info.scaledWidth, height: info.scaledHeight)
        )
        return pixelBuffer
    }

    private nonisolated static func float16ToFloat32(_ h: UInt16) -> Float {
        let sign = UInt32((h & 0x8000)) << 16
        let exp = Int((h >> 10) & 0x1F)
        let mant = UInt32(h & 0x03FF)
        if exp == 0 {
            if mant == 0 {
                return Float(bitPattern: sign)
            }
            var m = mant
            var e: UInt32 = 112
            while (m & 0x0400) == 0 {
                m <<= 1
                e -= 1
            }
            let normMant = (m & 0x03FF) << 13
            return Float(bitPattern: sign | (e << 23) | normMant)
        } else if exp == 31 {
            return Float(bitPattern: sign | 0x7F80_0000 | (mant << 13))
        } else {
            let newExp = UInt32(exp + 112) << 23
            return Float(bitPattern: sign | newExp | (mant << 13))
        }
    }

    private func streamDownload(
        from remoteURL: URL,
        to localURL: URL,
        onProgress: @escaping @MainActor (Double, String) -> Void
    ) async throws {
        try await Task.detached(priority: .userInitiated) {
            let (asyncBytes, resp) = try await URLSession.shared.bytes(from: remoteURL)
            if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw NSError(
                    domain: "R2Download",
                    code: http.statusCode,
                    userInfo: [NSLocalizedDescriptionKey: LocalizationManager.t("下载失败 HTTP \(http.statusCode)", "HTTP \(http.statusCode)")]
                )
            }
            let totalBytes = max(resp.expectedContentLength, 0)
            try? FileManager.default.removeItem(at: localURL)
            FileManager.default.createFile(atPath: localURL.path, contents: nil)
            let handle = try FileHandle(forWritingTo: localURL)
            defer { try? handle.close() }

            var buffer = Data()
            buffer.reserveCapacity(65_536)
            var receivedBytes: Int64 = 0
            var lastReportedBytes: Int64 = 0
            for try await byte in asyncBytes {
                buffer.append(byte)
                receivedBytes += 1
                if buffer.count >= 65_536 {
                    handle.write(buffer)
                    buffer.removeAll(keepingCapacity: true)
                }
                if receivedBytes - lastReportedBytes >= 393_216 {
                    lastReportedBytes = receivedBytes
                    let frac = totalBytes > 0 ? min(1.0, Double(receivedBytes) / Double(totalBytes)) : 0
                    let detail = totalBytes > 0
                        ? String(format: "%.1f / %.1f MB", Double(receivedBytes) / 1_048_576, Double(totalBytes) / 1_048_576)
                        : String(format: "%.1f MB", Double(receivedBytes) / 1_048_576)
                    await onProgress(frac, detail)
                }
            }
            if !buffer.isEmpty {
                handle.write(buffer)
            }
        }.value
    }
}

private extension String {
    var nonEmptyURL: URL? {
        let t = trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        return URL(string: t)
    }
}
