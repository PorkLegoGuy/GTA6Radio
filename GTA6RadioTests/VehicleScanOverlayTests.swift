import SwiftUI
import XCTest
@testable import GTA6Radio

final class VehicleScanOverlayTests: XCTestCase {
    func testRevealStartsInsideOffCenterCarAndCoversVisibleCarAfterAspectFill() {
        let geometry = VehicleScanGeometry(box: CGRect(x: 0.55, y: 0.2, width: 0.4, height: 0.6),
                                           image: CGSize(width: 800, height: 400),
                                           viewport: CGSize(width: 300, height: 400))
        XCTAssertEqual(geometry.origin.x, 209.8, accuracy: 0.01)
        XCTAssertEqual(geometry.origin.y, 228.8, accuracy: 0.01)
        XCTAssertEqual(geometry.bounds.maxX, 300, accuracy: 0.01)
        XCTAssertEqual(geometry.radius(at: 0), 0)
        XCTAssertEqual(geometry.radius(at: 0.5), geometry.reach / 2, accuracy: 0.01)
        XCTAssertGreaterThan(geometry.radius(at: 1), hypot(110, 120) as CGFloat)
    }

    func testSweepUsesSafeAreaReticleOverFullBleedPreview() {
        let center = CGPoint(x: 201, y: 450)
        let geometry = VehicleScanGeometry(box: CGRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6),
                                           image: CGSize(width: 720, height: 1280),
                                           viewport: CGSize(width: 402, height: 874), reticle: center)
        XCTAssertEqual(geometry.origin.x, center.x - geometry.bounds.width * 0.17, accuracy: 0.01)
        XCTAssertEqual(geometry.origin.y, center.y + geometry.bounds.height * 0.12, accuracy: 0.01)
        XCTAssertEqual(geometry.project(CGPoint(x: 0.5, y: 0.5)).y, 437, accuracy: 0.01)
    }

    @MainActor
    func testSoftSweepKeepsPaintVisibleAndRespectsCutouts() throws {
        let size = CGSize(width: 200, height: 200)
        let mask = UIGraphicsImageRenderer(size: size).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 20, y: 40, width: 160, height: 120))
            ctx.cgContext.clear(CGRect(x: 60, y: 90, width: 20, height: 20))
        }
        let geometry = VehicleScanGeometry(box: CGRect(x: 0.1, y: 0.2, width: 0.8, height: 0.6),
                                           image: size, viewport: size)
        func render(_ progress: CGFloat) throws -> CGImage {
            let sweep = VehicleScanSweep(geometry: geometry, progress: progress, reduceMotion: false)
                .frame(width: 200, height: 200).mask(Image(uiImage: mask).resizable())
            let renderer = ImageRenderer(content: sweep)
            renderer.scale = 1
            return try XCTUnwrap(renderer.cgImage)
        }
        func alpha(_ image: CGImage, _ x: Int) throws -> Int {
            let pixel = try XCTUnwrap(image.cropping(to: CGRect(x: x, y: 100, width: 1, height: 1)))
            var value = [UInt8](repeating: 0, count: 4)
            let context = try XCTUnwrap(CGContext(data: &value, width: 1, height: 1, bitsPerComponent: 8,
                                                  bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return Int(value[3])
        }
        let early = try render(0.25)
        XCTAssertGreaterThan(try alpha(early, 90), 40)
        XCTAssertGreaterThan(try alpha(early, 97), try alpha(early, 90))
        XCTAssertEqual(try alpha(early, 175), 0)
        let full = try render(1)
        XCTAssertEqual(try alpha(full, 19), 0)
        XCTAssertEqual(try alpha(full, 70), 0)
        XCTAssertEqual(try alpha(full, 20), try alpha(full, 40), accuracy: 2)
        XCTAssertEqual(try alpha(full, 175), 51, accuracy: 2)
    }

    func testSlowResponseKeepsFullMaskUntilResultIsShown() {
        let start = ContinuousClock.now
        var scan = VehicleScanTiming(startedAt: start)
        scan.shapeReady(at: start)
        let first = scan.sweep
        XCTAssertEqual(first?.lowerBound, start + .milliseconds(230))
        XCTAssertEqual(first?.upperBound, start + .milliseconds(830))
        scan.shapeReady(at: start + .milliseconds(550))
        XCTAssertEqual(scan.sweep, first)
        XCTAssertNil(scan.fadeAt)
        let response = start + .seconds(15)
        XCTAssertLessThan(scan.earliestLock, response)
        let shown = response + VehicleScanTiming.card
        scan.resultShown(at: shown)
        XCTAssertEqual(scan.fadeAt, shown + .milliseconds(400))
    }

    func testFastResultWaitsForFullCoverageAndKeepsOriginalFade() {
        let start = ContinuousClock.now
        var scan = VehicleScanTiming(startedAt: start)
        scan.shapeReady(at: start)
        XCTAssertEqual(scan.earliestLock, start + .milliseconds(830))
        scan.resultShown(at: scan.earliestLock + VehicleScanTiming.card)
        XCTAssertEqual(scan.fadeAt, start + .milliseconds(2460))
    }

    func testLateContourGetsItsOwnSweepAndMissingContourDoesNotBlock() {
        let start = ContinuousClock.now
        var scan = VehicleScanTiming(startedAt: start)
        XCTAssertNil(scan.sweep)
        XCTAssertEqual(scan.earliestLock, start + .milliseconds(667))
        let ready = start + .seconds(3)
        scan.shapeReady(at: ready)
        XCTAssertEqual(scan.sweep?.lowerBound, ready)
        XCTAssertEqual(scan.earliestLock, ready + .milliseconds(430))
        var reduced = VehicleScanTiming(startedAt: start, reduceMotion: true)
        reduced.shapeReady(at: ready)
        XCTAssertEqual(reduced.earliestLock, ready + .milliseconds(150))
    }

    func testStillCanKeepMatchingLiveOutlineWithoutOverridingAnotherPhoto() {
        let size = CGSize(width: 720, height: 1280)
        let polygon: [CGPoint] = [.zero, CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1)]
        let preview = LiveContourDetection(polygons: [polygon], imageSize: size,
            boundingBox: CGRect(x: 0, y: 0, width: 1, height: 1), isCenterTargetLocked: true)
        func still(size: CGSize, polygons: [[CGPoint]] = []) -> ExtractedVehicleContour {
            ExtractedVehicleContour(polygons: polygons, imageSize: size, normalizedBoundingBox: .zero,
                croppedJPEGData: Data(), dominantColorChinese: "", dominantColorEnglish: "",
                isFallbackOutline: true, isVehicleDetected: true)
        }
        let empty = still(size: size)
        XCTAssertFalse(empty.withPreviewFallback(nil).hasShape)
        XCTAssertEqual(empty.withPreviewFallback(preview).polygons, [polygon])
        let rotated = still(size: CGSize(width: 1280, height: 720))
        XCTAssertFalse(rotated.withPreviewFallback(preview).hasShape)
        let full = still(size: size, polygons: [Array(polygon.reversed())])
        XCTAssertEqual(full.withPreviewFallback(preview).polygons, full.polygons)
    }

    func testLoopUsesCompleteTicksAndQuietSeams() {
        let recorded = ScannerSoundEngine.makeRecordedLoop([Float](repeating: 1, count: 29_415)).dropFirst(44)
        XCTAssertEqual(recorded.count, 2 * 4 * 6_566)
        XCTAssertTrue(recorded.prefix(2).allSatisfy { $0 == 0 })
        XCTAssertTrue(recorded.suffix(2).allSatisfy { $0 == 0 })
        var tick = [Float](repeating: 0, count: 6_566)
        tick[0] = 1
        let pcm = ScannerSoundEngine.makeTickLoop(tick).dropFirst(44)
        XCTAssertEqual(pcm.count, 2 * tick.count)
        XCTAssertTrue(pcm.prefix(3528).allSatisfy { $0 == 0 })
        XCTAssertTrue(pcm.dropFirst(3528).prefix(2).contains { $0 != 0 })
        XCTAssertTrue(pcm.suffix(2).allSatisfy { $0 == 0 })
    }

    @MainActor
    func testLoadingAudioLoopsUntilLockErrorCancelOrMute() async throws {
        let sound = ScannerSoundEngine.shared
        let settings = ScannerSettingsStore.shared
        let original = settings.soundEffectsEnabled
        defer {
            sound.stopAll()
            settings.soundEffectsEnabled = original
        }
        settings.soundEffectsEnabled = true
        sound.startScanningLoop()
        try await Task.sleep(for: .seconds(3))
        XCTAssertTrue(sound.isScanningLoopPlaying)
        sound.playLockConfirm()
        XCTAssertFalse(sound.isScanningLoopPlaying)
        sound.startScanningLoop()
        XCTAssertTrue(sound.isScanningLoopPlaying)
        sound.playScanError()
        XCTAssertFalse(sound.isScanningLoopPlaying)
        sound.startScanningLoop()
        sound.stopScanningLoop()
        XCTAssertFalse(sound.isScanningLoopPlaying)
        settings.soundEffectsEnabled = false
        sound.startScanningLoop()
        XCTAssertFalse(sound.isScanningLoopPlaying)
    }
}
