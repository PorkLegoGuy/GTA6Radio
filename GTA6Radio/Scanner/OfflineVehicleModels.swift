import Accelerate
import CoreML
import CryptoKit
import Foundation
import Vision

/// One serial owner for installation, removal and inference. Keep weights out of the bundle and backups.
actor OfflineVehicleModels {
    static let shared = OfflineVehicleModels()
    enum Kind: String, Codable, CaseIterable {
        case classifier = "VehicleClassifier", siglip = "SigLIP"
        var side: Int { self == .classifier ? 380 : 224 }
        var title: String { self == .classifier ? "EfficientNet-B4" : "SigLIP" }
        var downloadBytes: Int64 { self == .classifier ? 67_597_081 : 96_889_185 }
        var downloadURL: URL {
            URL(string: "https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-\(rawValue)-v1.vrcar")!
        }
        var downloadSize: String { self == .classifier ? "67.6 MB" : "96.9 MB" }
        // Pin the complete release files, including metadata and label order, before invoking Core ML.
        var digest: String {
            switch self {
            case .classifier: return "d3287635441df85991da1e134b400bff50fa7424643c118ec1da95178a2afc3d"
            case .siglip: return "c281d3592f201ddd37cdda20737cb9df28a3848503ac28c4e4a4b6cda8117803"
            }
        }
    }
    enum Failure: Error { case invalidPack, incompatible, noModel, uncertain, noVehicle }
    struct Guess {
        let make, model, year: String
        let score: Float
        var name: String { make + " " + model }
    }
    private struct Header: Decodable {
        let kind: Kind
        let labels: [[String]]
        let scale: Float
        let sizes: [Int]
    }
    private static let base = URL.applicationSupportDirectory.appendingPathComponent("VehicleRecognition/v1")
    private let root: URL
    init(root: URL = OfflineVehicleModels.base) { self.root = root }

    nonisolated static func installed(in directory: URL = base) -> [Kind] {
        Kind.allCases.filter { kind in
            let folder = directory.appendingPathComponent(kind.rawValue)
            let files = ["Network.mlmodelc", "meta.json"] + (kind == .siglip ? ["vehicles.f16", "subjects.f16"] : [])
            return files.allSatisfy { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path) }
        }
    }

    @discardableResult
    func install(_ file: URL, expectedKind: Kind? = nil) throws -> Kind {
        let scoped = file.startAccessingSecurityScopedResource()
        defer { if scoped { file.stopAccessingSecurityScopedResource() } }
        let source = try FileHandle(forReadingFrom: file)
        defer { try? source.close() }
        let length = try source.seekToEnd()
        guard (12...120_000_000).contains(length) else { throw Failure.invalidPack }
        try source.seek(toOffset: 0)
        var digest = SHA256()
        func read(_ count: Int) throws -> Data {
            guard let bytes = try source.read(upToCount: count), bytes.count == count else { throw Failure.invalidPack }
            digest.update(data: bytes)
            return bytes
        }
        guard try read(7) == Data("VRCAR1\n".utf8) else { throw Failure.invalidPack }
        let size = try read(4).reduce(0) { $0 * 256 + Int($1) }
        guard (1...1_048_576).contains(size) else { throw Failure.invalidPack }
        let meta = try read(size)
        guard let header = try? JSONDecoder().decode(Header.self, from: meta),
              expectedKind == nil || header.kind == expectedKind,
              header.sizes.count == (header.kind == .classifier ? 3 : 5),
              header.sizes.allSatisfy({ (1...110_000_000).contains($0) }),
              header.sizes.reduce(11 + size, +) == Int(length),
              (1...12000).contains(header.labels.count), header.labels.allSatisfy({ $0.count == 3 }),
              header.kind != .siglip || (header.sizes[3] == header.labels.count * 768 * 2 && header.sizes[4] == 49 * 768 * 2) else { throw Failure.invalidPack }

        let fm = FileManager.default
        var directory = root
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try directory.setResourceValues(flags)
        let stage = root.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: stage) }
        let package = stage.appendingPathComponent("Network.mlpackage")
        let data = package.appendingPathComponent("Data/com.apple.CoreML")
        try fm.createDirectory(at: data.appendingPathComponent("weights"), withIntermediateDirectories: true)
        let parts = [package.appendingPathComponent("Manifest.json"), data.appendingPathComponent("model.mlmodel"),
                     data.appendingPathComponent("weights/weight.bin"), stage.appendingPathComponent("vehicles.f16"),
                     stage.appendingPathComponent("subjects.f16")]
        for (path, count) in zip(parts, header.sizes) {
            guard fm.createFile(atPath: path.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
            let output = try FileHandle(forWritingTo: path)
            defer { try? output.close() }
            var remaining = count
            while remaining > 0 {
                try Task.checkCancellation()
                let chunk = min(remaining, 1_048_576)
                try output.write(contentsOf: read(chunk))
                remaining -= chunk
            }
        }
        guard digest.finalize().map({ String(format: "%02x", $0) }).joined() == header.kind.digest else {
            throw Failure.invalidPack
        }
        let compiled = try MLModel.compileModel(at: package)
        defer { try? fm.removeItem(at: compiled) }
        try fm.moveItem(at: compiled, to: stage.appendingPathComponent("Network.mlmodelc"))
        try fm.removeItem(at: package)
        try meta.write(to: stage.appendingPathComponent("meta.json"))
        _ = try openModel(at: stage, header: header)
        try Task.checkCancellation()
        let target = root.appendingPathComponent(header.kind.rawValue)
        if fm.fileExists(atPath: target.path) {
            _ = try fm.replaceItemAt(target, withItemAt: stage)
        } else {
            try fm.moveItem(at: stage, to: target)
        }
        return header.kind
    }

    func remove(_ kind: Kind) throws {
        try FileManager.default.removeItem(at: root.appendingPathComponent(kind.rawValue))
    }

    private func openModel(at folder: URL, header: Header) throws -> MLModel {
        let config = MLModelConfiguration()
        #if targetEnvironment(simulator)
        config.computeUnits = .cpuOnly
        #endif
        let net = try MLModel(contentsOf: folder.appendingPathComponent("Network.mlmodelc"), configuration: config)
        let desc = net.modelDescription
        guard let image = desc.inputDescriptionsByName["image"]?.imageConstraint,
              image.pixelsWide == header.kind.side, image.pixelsHigh == header.kind.side,
              let output = desc.outputDescriptionsByName["scores"]?.multiArrayConstraint,
              output.shape.map(\.intValue) == [1, header.kind == .classifier ? header.labels.count : 768] else {
            throw Failure.incompatible
        }
        return net
    }

    private func scores(_ image: CGImage, folder: URL, header: Header, visionConfirmed: Bool) throws -> [Float] {
        let net = try openModel(at: folder, header: header)
        let pixels = try MLFeatureValue(cgImage: image, pixelsWide: header.kind.side, pixelsHigh: header.kind.side,
            pixelFormatType: kCVPixelFormatType_32BGRA, options: [.cropAndScale: VNImageCropAndScaleOption.scaleFill.rawValue])
        let input = try MLDictionaryFeatureProvider(dictionary: ["image": pixels])
        guard let tensor = try net.prediction(from: input).featureValue(for: "scores")?.multiArrayValue else {
            throw Failure.incompatible
        }
        let values = (0..<tensor.count).map { tensor[$0].floatValue }
        if header.kind == .classifier { return values }
        guard values.count == 768 else { throw Failure.incompatible }
        func similarities(_ file: String, rows: Int) throws -> [Float] {
            let bytes = try Data(contentsOf: folder.appendingPathComponent(file), options: .mappedIfSafe)
            guard bytes.count == rows * 768 * 2 else { throw Failure.incompatible }
            let matrix = bytes.withUnsafeBytes { $0.bindMemory(to: Float16.self).map(Float.init) }
            var results = [Float](repeating: 0, count: rows)
            vDSP_mmul(matrix, 1, values, 1, &results, 1, vDSP_Length(rows), 1, 768)
            return results
        }
        if !visionConfirmed {
            let subjects = try similarities("subjects.f16", rows: 49)
            guard Self.matchesVehicle(subjects, scale: header.scale) else { throw Failure.noVehicle }
        }
        return try similarities("vehicles.f16", rows: header.labels.count)
    }

    // subjects.txt starts with 12 vehicle prompts followed by 37 common distractors.
    nonisolated static func matchesVehicle(_ subjects: [Float], scale: Float) -> Bool {
        guard subjects.count == 49, let car = subjects.prefix(12).max(),
              let other = subjects.dropFirst(12).max() else { return false }
        return (car - other) * scale >= 2
    }

    /// Sum year variants before comparing models. These scores rank candidates, not calibrated probabilities.
    func predict(_ image: CGImage, visionConfirmed: Bool) throws -> [Guess] {
        let models = Self.installed(in: root)
        guard !models.isEmpty else { throw Failure.noModel }
        guard visionConfirmed || models.contains(.siglip) else { throw Failure.noVehicle }
        var totals: [String: (best: Guess, sum: Float)] = [:]
        for kind in models.reversed() {
            try Task.checkCancellation()
            let path = root.appendingPathComponent(kind.rawValue)
            let meta = try Data(contentsOf: path.appendingPathComponent("meta.json"))
            let header = try JSONDecoder().decode(Header.self, from: meta)
            let raw = try autoreleasepool { try scores(image, folder: path, header: header, visionConfirmed: visionConfirmed) }
            guard raw.count == header.labels.count, let maxScore = raw.max(), raw.allSatisfy(\.isFinite) else {
                throw Failure.incompatible
            }
            let votes = raw.map { exp(($0 - maxScore) * header.scale) }
            let weight: Float = models.count == 1 ? 1 : (kind == .classifier ? 0.30 : 0.70)
            let factor = weight / votes.reduce(0, +)
            for (fields, vote) in zip(header.labels, votes) where vote * factor > 0.000001 {
                guard fields.count == 3 else { throw Failure.incompatible }
                let guess = Guess(make: fields[0], model: fields[1], year: fields[2], score: vote * factor)
                let key = fields.prefix(2).map { $0.uppercased().filter { $0.isLetter || $0.isNumber } }.joined(separator: "/")
                var entry = totals[key] ?? (best: guess, sum: 0)
                if guess.score > entry.best.score { entry.best = guess }
                entry.sum += guess.score
                totals[key] = entry
            }
        }
        let ranked = totals.values.sorted { $0.sum > $1.sum }
        guard let top = ranked.first, top.sum >= 0.05 else { throw Failure.uncertain }
        return ranked.prefix(3).map { Guess(make: $0.best.make, model: $0.best.model, year: $0.best.year, score: $0.sum) }
    }
}
