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
}
