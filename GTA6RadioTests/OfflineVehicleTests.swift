import XCTest
import UniformTypeIdentifiers
@testable import GTA6Radio

final class OfflineVehicleTests: XCTestCase {
    func testLogoIndexOnlyMapsRealMakes() {
        XCTAssertEqual(VehicleRemoteLogo.slug("Benz", style: .realBrand), "mercedes-benz")
        XCTAssertEqual(VehicleRemoteLogo.slug("Li Auto", style: .realBrand), "li-auto")
        XCTAssertEqual(VehicleRemoteLogo.slug("小米", style: .realBrand), "xiaomi")
        XCTAssertNil(VehicleRemoteLogo.slug("unknown.example/test", style: .realBrand))
        XCTAssertNil(VehicleRemoteLogo.slug("BMW", style: .gtaParody))
    }

    func testSubjectCheckRejectsUnclearOrNonVehiclePictures() {
        var subjects = [Float](repeating: 0, count: 49)
        XCTAssertFalse(OfflineVehicleModels.matchesVehicle(subjects, scale: 100))
        subjects[11] = 0.3
        subjects[12] = 0.29
        XCTAssertFalse(OfflineVehicleModels.matchesVehicle(subjects, scale: 100))
        subjects[11] = 0.35
        XCTAssertTrue(OfflineVehicleModels.matchesVehicle(subjects, scale: 100))
        subjects[48] = 0.41
        XCTAssertFalse(OfflineVehicleModels.matchesVehicle(subjects, scale: 100))
    }

    func testBadOrTruncatedImportsDoNotInstall() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let manager = OfflineVehicleModels(root: root)
        let file = root.appendingPathComponent("bad.vrcar")
        let header = Data(#"{"kind":"VehicleClassifier","labels":[["x","y","z"]],"scale":1,"sizes":[1,1,1]}"#.utf8)
        let prefix = Data("VRCAR1\n".utf8) + Data([0, 0, 0, UInt8(header.count)]) + header
        for contents in [Data(), Data(repeating: 0, count: 50), prefix, prefix + Data([1,2,3]), prefix + Data([1,2,3,4])] {
            try contents.write(to: file)
            do {
                try await manager.install(file)
                XCTFail("Accepted a damaged model")
            } catch OfflineVehicleModels.Failure.invalidPack { }
            XCTAssertEqual(OfflineVehicleModels.installed(in: root), [])
            XCTAssertEqual(try fm.contentsOfDirectory(atPath: root.path), [file.lastPathComponent])
        }
    }

    @MainActor func testOfflineIsIndependentOfCloudSetup() throws {
        let type = try XCTUnwrap(UTType(filenameExtension: "vrcar"))
        XCTAssertTrue(type.conforms(to: .data))
        XCTAssertEqual(type.identifier, "com.leonida.viceradio.vrcar")
        let settings = ScannerSettingsStore.shared
        let previous = (settings.backendMode, settings.offlineModels)
        defer { (settings.backendMode, settings.offlineModels) = previous }
        settings.backendMode = .offline
        settings.offlineModels = []
        XCTAssertTrue(settings.effectiveEndpoint.isEmpty)
        XCTAssertFalse(settings.isBackendReady)
        settings.offlineModels = [.siglip]
        XCTAssertTrue(settings.isBackendReady)
        settings.offlineModels = [.classifier]
        XCTAssertTrue(settings.isBackendReady)
    }

    func testDownloadCatalogUsesPinnedReleaseAssets() {
        let classifier = OfflineVehicleModels.Kind.classifier
        let siglip = OfflineVehicleModels.Kind.siglip
        XCTAssertEqual(classifier.downloadURL.absoluteString,
            "https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-VehicleClassifier-v1.vrcar")
        XCTAssertEqual(siglip.downloadURL.absoluteString,
            "https://github.com/PorkLegoGuy/GTA6Radio/releases/download/v1.0.19/ViceRadio-SigLIP-v1.vrcar")
        XCTAssertEqual(classifier.downloadBytes, 67_597_081)
        XCTAssertEqual(siglip.downloadBytes, 96_889_185)
        XCTAssertEqual(classifier.digest.count, 64)
        XCTAssertEqual(siglip.digest.count, 64)
    }

    func testDownloadValidationRejectsErrorsAndWrongLengths() throws {
        let kind = OfflineVehicleModels.Kind.classifier
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        FileManager.default.createFile(atPath: file.path, contents: nil)
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        func response(_ code: Int = 200, length: Int64? = nil, url: URL? = nil) -> HTTPURLResponse {
            HTTPURLResponse(url: url ?? kind.downloadURL, statusCode: code, httpVersion: nil,
                headerFields: length.map { ["Content-Length": String($0)] })!
        }
        try handle.truncate(atOffset: UInt64(kind.downloadBytes))
        XCTAssertNoThrow(try OfflineModelDownloads.validate(response: response(length: kind.downloadBytes), file: file, kind: kind))
        XCTAssertNoThrow(try OfflineModelDownloads.validate(response: response(), file: file, kind: kind))
        for status in [206, 403, 404, 500] {
            XCTAssertThrowsError(try OfflineModelDownloads.validate(response: response(status), file: file, kind: kind))
        }
        XCTAssertThrowsError(try OfflineModelDownloads.validate(response: response(length: 1), file: file, kind: kind))
        XCTAssertThrowsError(try OfflineModelDownloads.validate(response: response(url: URL(string: "http://example.com/model")), file: file, kind: kind))
        for length in [kind.downloadBytes - 1, kind.downloadBytes + 1] {
            try handle.truncate(atOffset: UInt64(length))
            XCTAssertThrowsError(try OfflineModelDownloads.validate(response: response(), file: file, kind: kind))
        }
    }

    func testWrongModelAndDamagedPackPreserveExistingInstall() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let existing = root.appendingPathComponent("VehicleClassifier")
        try fm.createDirectory(at: existing.appendingPathComponent("Network.mlmodelc"), withIntermediateDirectories: true)
        let original = Data("existing metadata".utf8)
        try original.write(to: existing.appendingPathComponent("meta.json"))
        defer { try? fm.removeItem(at: root) }
        let manager = OfflineVehicleModels(root: root)
        let file = root.appendingPathComponent("wrong.vrcar")
        let header = Data(#"{"kind":"VehicleClassifier","labels":[["x","y","z"]],"scale":1,"sizes":[1,1,1]}"#.utf8)
        try (Data("VRCAR1\n".utf8) + Data([0, 0, 0, UInt8(header.count)]) + header + Data([1,2,3])).write(to: file)
        for expected in [OfflineVehicleModels.Kind.siglip, .classifier] {
            do {
                try await manager.install(file, expectedKind: expected)
                XCTFail("Accepted an unexpected or damaged pack")
            } catch OfflineVehicleModels.Failure.invalidPack { }
            XCTAssertEqual(try Data(contentsOf: existing.appendingPathComponent("meta.json")), original)
            XCTAssertEqual(OfflineVehicleModels.installed(in: root), [.classifier])
            XCTAssertEqual(Set(try fm.contentsOfDirectory(atPath: root.path)), ["VehicleClassifier", "wrong.vrcar"])
        }
    }


    @MainActor func testDownloadCanCancelAndRetryWithoutChangingMode() async throws {
        actor Requests {
            var count = 0
            func fetch(_ kind: OfflineVehicleModels.Kind) async throws -> URL {
                count += 1
                if count == 1 { try await Task.sleep(for: .seconds(30)) }
                throw URLError(.notConnectedToInternet)
            }
        }
        let requests = Requests()
        let downloads = OfflineModelDownloads { kind, _ in try await requests.fetch(kind) }
        let settings = ScannerSettingsStore.shared
        let previous = settings.backendMode
        defer { settings.backendMode = previous }
        settings.backendMode = .worker
        downloads.download(.classifier, settings: settings, chinese: true)
        XCTAssertTrue(downloads.isBusy)
        for _ in 0..<100 {
            if await requests.count == 1 { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        downloads.cancel()
        for _ in 0..<100 {
            if !downloads.isBusy { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertFalse(downloads.isBusy)
        XCTAssertTrue(downloads.message.contains("已取消"))
        XCTAssertEqual(settings.backendMode, .worker)
        downloads.download(.classifier, settings: settings, chinese: true)
        for _ in 0..<100 {
            if !downloads.isBusy { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let count = await requests.count
        XCTAssertEqual(count, 2)
        XCTAssertFalse(downloads.isBusy)
        XCTAssertTrue(downloads.message.contains("失败"))
        XCTAssertEqual(settings.backendMode, .worker)
    }

    func testGitHubDownloadAndInstallWhenEnabled() async throws {
        guard ProcessInfo.processInfo.environment["VICE_TEST_MODEL_DOWNLOAD"] == "1" else {
            throw XCTSkip("Set VICE_TEST_MODEL_DOWNLOAD=1 for the real GitHub download and Core ML install test")
        }
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let file = try await OfflineModelDownloads.fetchPack(.classifier, progress: { _ in }, resourceTimeout: 120)
        defer { try? fm.removeItem(at: file) }
        XCTAssertEqual((try fm.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.int64Value,
                       OfflineVehicleModels.Kind.classifier.downloadBytes)
        let manager = OfflineVehicleModels(root: root)
        let installed = try await manager.install(file, expectedKind: .classifier)
        XCTAssertEqual(installed, .classifier)
        XCTAssertEqual(OfflineVehicleModels.installed(in: root), [.classifier])
    }


    func testLocalReleasePackInstallsWhenEnabled() async throws {
        guard let path = ProcessInfo.processInfo.environment["VICE_TEST_MODEL_FIXTURE_ROOT"] else {
            throw XCTSkip("Set VICE_TEST_MODEL_FIXTURE_ROOT to a local release model directory")
        }
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let manager = OfflineVehicleModels(root: root)
        for kind in OfflineVehicleModels.Kind.allCases {
            let file = URL(fileURLWithPath: path).appendingPathComponent(kind.downloadURL.lastPathComponent)
            let installed = try await manager.install(file, expectedKind: kind)
            XCTAssertEqual(installed, kind)
        }
        XCTAssertEqual(OfflineVehicleModels.installed(in: root), OfflineVehicleModels.Kind.allCases)
    }

}
