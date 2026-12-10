import CoreImage
import CoreVideo
import Foundation
import UIKit
import Vision

struct VehicleGateDecision: Equatable {
    let isVehicle: Bool
    let score: Float
    let matchedLabel: String?
}

enum VehicleVisionFilter {
    private static let strongVehicleTokens: Set<String> = [
        "car", "automobile", "vehicle", "sedan", "coupe", "convertible", "suv",
        "jeep", "truck", "pickup", "van", "minivan", "bus", "minibus", "school_bus",
        "motorcycle", "motorbike", "scooter", "moped", "racer", "racecar",
        "sports_car", "racing_car", "limousine", "cab", "taxi", "wagon",
        "station_wagon", "hatchback", "roadster", "supercar", "motor_vehicle",
        "land_vehicle", "passenger_car", "automotive", "go_kart", "tow_truck",
        "fire_engine", "ambulance", "tractor", "recreational_vehicle",
        "dune_buggy", "police_van", "moving_van", "garbage_truck", "trailer_truck",
        "electric_car", "ev", "tesla", "crossover", "mpv", "fastback", "off_road"
    ]

    private static let vehiclePartTokens: Set<String> = [
        "wheel", "car_wheel", "tire", "headlight", "grille", "bumper",
        "windshield", "license_plate", "car_mirror"
    ]

    private static let toyModelTokens: Set<String> = [
        "toy", "lego", "model", "miniature", "diecast", "plaything"
    ]

    private static let nonVehicleBlocklistTokens: Set<String> = [
        "keyboard", "computer_keyboard", "space_bar", "typewriter", "laptop",
        "notebook_computer", "monitor", "screen", "display", "television",
        "desktop_computer", "mouse", "computer_mouse", "charger", "adapter",
        "power_supply", "cable", "cord", "plug", "phone", "cellphone",
        "smartphone", "mobile_phone", "tablet", "electronics", "electronic",
        "desk", "table", "furniture", "chair", "cup", "mug", "coffee",
        "bottle", "drink", "glass", "plate", "bowl", "food", "cheese",
        "fruit", "snack", "person", "human", "face", "hand", "finger",
        "arm", "clothing", "shirt", "shoe", "book", "paper", "document",
        "pen", "pencil", "watch", "clock", "plant", "flower", "dog",
        "cat", "pillow", "bed", "lamp", "remote_control"
    ]

    /// Evaluates Vision classification labels with strict token-boundary matching so words like
    /// "card" or "carpet" never falsely match "car", and non-vehicles (keyboards, chargers,
    /// electronics, desks, food) are rejected while real vehicles and scale/LEGO models pass.
    static func evaluate(labels: [(identifier: String, confidence: Float)]) -> VehicleGateDecision {
        var bestVehicleConf: Float = 0
        var bestVehicleLabel: String?
        var bestPartConf: Float = 0
        var bestPartLabel: String?
        var bestToyConf: Float = 0
        var bestBlockedConf: Float = 0

        for entry in labels {
            let normalized = entry.identifier
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
                .replacingOccurrences(of: "-", with: "_")
                .replacingOccurrences(of: " ", with: "_")
            let tokens = Set(normalized.split(separator: "_").map(String.init))

            if strongVehicleTokens.contains(normalized) || !tokens.isDisjoint(with: strongVehicleTokens) {
                if entry.confidence > bestVehicleConf {
                    bestVehicleConf = entry.confidence
                    bestVehicleLabel = entry.identifier
                }
            }
            if vehiclePartTokens.contains(normalized) || !tokens.isDisjoint(with: vehiclePartTokens) {
                if entry.confidence > bestPartConf {
                    bestPartConf = entry.confidence
                    bestPartLabel = entry.identifier
                }
            }
            if toyModelTokens.contains(normalized) || !tokens.isDisjoint(with: toyModelTokens) {
                bestToyConf = max(bestToyConf, entry.confidence)
            }
            if nonVehicleBlocklistTokens.contains(normalized) || !tokens.isDisjoint(with: nonVehicleBlocklistTokens) {
                bestBlockedConf = max(bestBlockedConf, entry.confidence)
            }
        }

        if bestVehicleConf >= 0.15, !(bestBlockedConf >= 0.55 && bestBlockedConf > bestVehicleConf * 1.6) {
            return VehicleGateDecision(isVehicle: true, score: bestVehicleConf, matchedLabel: bestVehicleLabel)
        }
        if (bestVehicleConf >= 0.12 || bestPartConf >= 0.18), bestToyConf >= 0.15, bestBlockedConf < 0.40 {
            let combined = max(bestVehicleConf, bestPartConf) + bestToyConf * 0.25
            return VehicleGateDecision(isVehicle: true, score: combined, matchedLabel: bestVehicleLabel ?? bestPartLabel)
        }
        if bestPartConf >= 0.35, bestBlockedConf < 0.30 {
            return VehicleGateDecision(isVehicle: true, score: bestPartConf, matchedLabel: bestPartLabel)
        }
        return VehicleGateDecision(isVehicle: false, score: 0, matchedLabel: nil)
    }

    static func classifyCGImage(_ cgImage: CGImage) -> [(identifier: String, confidence: Float)] {
        let req = VNClassifyImageRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([req])
            return (req.results ?? []).prefix(15).map { ($0.identifier, $0.confidence) }
        } catch {
            return []
        }
    }
}

struct ExtractedVehicleContour {
    /// Polygons in normalized [0, 1] top-left coordinate space relative to `imageSize`.
    let polygons: [[CGPoint]]
    let maskImage: UIImage?
    let imageSize: CGSize
    let normalizedBoundingBox: CGRect
    let croppedJPEGData: Data
    let dominantColorChinese: String
    let dominantColorEnglish: String
    let isFallbackOutline: Bool
    let isVehicleDetected: Bool

    init(
        polygons: [[CGPoint]],
        maskImage: UIImage? = nil,
        imageSize: CGSize,
        normalizedBoundingBox: CGRect,
        croppedJPEGData: Data,
        dominantColorChinese: String,
        dominantColorEnglish: String,
        isFallbackOutline: Bool,
        isVehicleDetected: Bool
    ) {
        self.polygons = polygons
        self.maskImage = maskImage
        self.imageSize = imageSize
        self.normalizedBoundingBox = normalizedBoundingBox
        self.croppedJPEGData = croppedJPEGData
        self.dominantColorChinese = dominantColorChinese
        self.dominantColorEnglish = dominantColorEnglish
        self.isFallbackOutline = isFallbackOutline
        self.isVehicleDetected = isVehicleDetected
    }
}

struct LiveContourDetection {
    let polygons: [[CGPoint]]
    let maskImage: UIImage?
    let imageSize: CGSize
    let boundingBox: CGRect
    let isCenterTargetLocked: Bool

    init(
        polygons: [[CGPoint]],
        maskImage: UIImage? = nil,
        imageSize: CGSize,
        boundingBox: CGRect,
        isCenterTargetLocked: Bool
    ) {
        self.polygons = polygons
        self.maskImage = maskImage
        self.imageSize = imageSize
        self.boundingBox = boundingBox
        self.isCenterTargetLocked = isCenterTargetLocked
    }
}

enum VisionContourExtractor {

    private static let sharedCIContext = CIContext(options: [.useSoftwareRenderer: false])

    /// Projects a normalized `[0, 1]` point in top-left image space into a SwiftUI viewport using
    /// exact `.scaledToFill` / `.resizeAspectFill` centering so white silhouettes match screen pixels 1:1.
    static func projectNormalizedPoint(_ pt: CGPoint, imageSize: CGSize, viewportSize: CGSize) -> CGPoint {
        let imgW = max(1, imageSize.width)
        let imgH = max(1, imageSize.height)
        let vpW = max(1, viewportSize.width)
        let vpH = max(1, viewportSize.height)
        let scale = max(vpW / imgW, vpH / imgH)
        let drawnW = imgW * scale
        let drawnH = imgH * scale
        let originX = (vpW - drawnW) * 0.5
        let originY = (vpH - drawnH) * 0.5
        return CGPoint(
            x: originX + pt.x * drawnW,
            y: originY + pt.y * drawnH
        )
    }

    /// Scores a vehicle candidate box so when 2+ cars appear in frame, the car inside/nearest
    /// the center focus bracket (or the largest prominent vehicle) wins consistently.
    static func rankVehicleCandidate(box: CGRect, confidence: Float) -> Float {
        let centerZone = CGRect(x: 0.42, y: 0.42, width: 0.16, height: 0.16)
        let centerBonus: Float
        if box.contains(CGPoint(x: 0.5, y: 0.5)) {
            centerBonus = 2.0
        } else if box.intersects(centerZone) {
            centerBonus = 1.0
        } else {
            centerBonus = 0.0
        }
        let area = max(0, box.width * box.height)
        let sizeBoost = Float(sqrt(area)) * 1.15
        let distPenalty = Float(hypot(box.midX - 0.5, box.midY - 0.5)) * 0.85
        return centerBonus + sizeBoost - distPenalty + confidence * 0.35
    }

    /// Live viewfinder contour detector prioritizing YOLO11n-seg CoreML segmentation
    /// when downloaded from R2, with per-instance Vision vehicle gate fallback otherwise.
    static func detectLiveVehicleContour(
        from pixelBuffer: CVPixelBuffer,
        orientation: CGImagePropertyOrientation = .right
    ) async -> LiveContourDetection? {
        let yoloInstalled = await MainActor.run { CoreMLVehicleModelManager.shared.isModelInstalled }
        if yoloInstalled {
            let uprightCI = CIImage(cvPixelBuffer: pixelBuffer).oriented(orientation)
            let extent = uprightCI.extent
            if let uprightCG = await Task.detached(priority: .userInitiated, operation: {
                sharedCIContext.createCGImage(uprightCI, from: extent)
            }).value,
               let yoloSeg = await CoreMLVehicleModelManager.shared.segmentLiveWithYOLO384(in: uprightCG) {
                return LiveContourDetection(
                    polygons: yoloSeg.polygons,
                    maskImage: yoloSeg.maskImage,
                    imageSize: CGSize(width: uprightCG.width, height: uprightCG.height),
                    boundingBox: yoloSeg.boundingBox,
                    isCenterTargetLocked: true
                )
            }
            return nil
        }

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNGenerateForegroundInstanceMaskRequest()
                let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: orientation, options: [:])
                do {
                    try handler.perform([request])
                    guard let obs = request.results?.first, !obs.allInstances.isEmpty else {
                        continuation.resume(returning: nil)
                        return
                    }

                    let uprightCI = CIImage(cvPixelBuffer: pixelBuffer).oriented(orientation)
                    let extent = uprightCI.extent
                    guard extent.width > 8, extent.height > 8 else {
                        continuation.resume(returning: nil)
                        return
                    }

                    var bestCandidate: (polygons: [[CGPoint]], box: CGRect, locked: Bool, ciMask: CIImage, rank: Float)?
                    var evaluated = 0
                    for idx in obs.allInstances {
                        if evaluated >= 4 { break }
                        evaluated += 1

                        let singleSet = IndexSet(integer: idx)
                        guard let maskBuffer = try? obs.generateScaledMaskForImage(forInstances: singleSet, from: handler) else {
                            continue
                        }
                        let ciMask = CIImage(cvPixelBuffer: maskBuffer)
                        guard let maskCG = sharedCIContext.createCGImage(ciMask, from: ciMask.extent),
                              let polys = traceContours(fromMaskCGImage: maskCG),
                              !polys.isEmpty else {
                            continue
                        }
                        let box = boundingBox(for: polys)
                        let area = box.width * box.height
                        guard area >= 0.025, area <= 0.88 else { continue }

                        let padded = box.insetBy(dx: -0.08, dy: -0.08)
                            .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                        let cropRect = CGRect(
                            x: extent.minX + padded.minX * extent.width,
                            y: extent.minY + (1.0 - padded.maxY) * extent.height,
                            width: max(32, padded.width * extent.width),
                            height: max(32, padded.height * extent.height)
                        ).intersection(extent)

                        guard let cropCG = sharedCIContext.createCGImage(uprightCI.cropped(to: cropRect), from: cropRect) else {
                            continue
                        }
                        let labels = VehicleVisionFilter.classifyCGImage(cropCG)
                        let decision = VehicleVisionFilter.evaluate(labels: labels)
                        guard decision.isVehicle else { continue }

                        let locked = area >= 0.030 && area <= 0.85
                            && (0.15...0.85).contains(box.midX)
                            && (0.15...0.85).contains(box.midY)
                        let rank = rankVehicleCandidate(box: box, confidence: decision.score)

                        if bestCandidate == nil || rank > bestCandidate!.rank {
                            bestCandidate = (polys, box, locked, ciMask, rank)
                        }
                    }

                    guard let winner = bestCandidate else {
                        continuation.resume(returning: nil)
                        return
                    }
                    let alphaMask = makeAlphaMaskImage(from: winner.ciMask)
                    continuation.resume(returning: LiveContourDetection(
                        polygons: winner.polygons,
                        maskImage: alphaMask,
                        imageSize: CGSize(width: extent.width, height: extent.height),
                        boundingBox: winner.box,
                        isCenterTargetLocked: winner.locked
                    ))
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    static func makeAlphaMaskImage(from ciMask: CIImage) -> UIImage? {
        let extent = ciMask.extent
        guard !extent.isInfinite, !extent.isNull, !extent.isEmpty, extent.width > 1, extent.height > 1 else {
            return nil
        }

        var workingMask = ciMask
        let minDim = min(extent.width, extent.height)
        if minDim >= 120, let erode = CIFilter(name: "CIMorphologyMinimum") {
            let radius = max(1.6, min(3.0, minDim / 340.0))
            erode.setValue(ciMask.clampedToExtent(), forKey: kCIInputImageKey)
            erode.setValue(radius, forKey: kCIInputRadiusKey)
            if let eroded = erode.outputImage?.cropped(to: extent) {
                workingMask = eroded
            }
        }

        guard let matrix = CIFilter(name: "CIColorMatrix") else { return nil }
        matrix.setValue(workingMask, forKey: kCIInputImageKey)
        matrix.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputRVector")
        matrix.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputGVector")
        matrix.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputBVector")
        // Inward eroded threshold ramp: <= 0.60 -> alpha 0.0 (zero outer spill), >= 0.76 -> alpha 1.0
        matrix.setValue(CIVector(x: 6.25, y: 0, z: 0, w: 0), forKey: "inputAVector")
        matrix.setValue(CIVector(x: 1, y: 1, z: 1, w: -3.75), forKey: "inputBiasVector")
        guard let ramped = matrix.outputImage?.cropped(to: extent) else { return nil }

        let clampedImage: CIImage
        if let clamp = CIFilter(name: "CIColorClamp") {
            clamp.setValue(ramped, forKey: kCIInputImageKey)
            clamp.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputMinComponents")
            clamp.setValue(CIVector(x: 1, y: 1, z: 1, w: 1), forKey: "inputMaxComponents")
            clampedImage = (clamp.outputImage ?? ramped).cropped(to: extent)
        } else {
            clampedImage = ramped
        }

        guard let cg = sharedCIContext.createCGImage(clampedImage, from: extent) else {
            return nil
        }
        return UIImage(cgImage: cg)
    }

    static func extractOutlineAndCrop(from uiImage: UIImage) async -> ExtractedVehicleContour {
        let fixed = normalizedUpImage(uiImage)
        guard let cgImage = fixed.cgImage else {
            return rejectedContour(for: fixed)
        }
        let imgSize = CGSize(width: cgImage.width, height: cgImage.height)

        // Priority 1: YOLO vehicle segmentation, refined with native full-res Vision matte when cleanly aligned
        if let yoloSeg = await CoreMLVehicleModelManager.shared.segmentAndRefineStill(in: cgImage) {
            let hiResMask = await refineMaskWithVisionInstance(cgImage: cgImage, targetBox: yoloSeg.boundingBox)
            let cropped = cropAndEncodeJPEG(cgImage: cgImage, normalizedBox: yoloSeg.boundingBox)
            let colorNames = sampleDominantColor(cgImage: cgImage, normalizedBox: yoloSeg.boundingBox)
            return ExtractedVehicleContour(
                polygons: yoloSeg.polygons,
                maskImage: hiResMask ?? yoloSeg.maskImage,
                imageSize: imgSize,
                normalizedBoundingBox: yoloSeg.boundingBox,
                croppedJPEGData: cropped,
                dominantColorChinese: colorNames.zh,
                dominantColorEnglish: colorNames.en,
                isFallbackOutline: false,
                isVehicleDetected: true
            )
        }

        // Priority 2: Native Vision Foreground Instance Mask (prefers verified vehicles,
        // falls back to strongest central object so ambiguous EVs/Teslas still get crisp cutouts).
        if let instanceMatch = await detectBestVehicleForegroundInstance(cgImage: cgImage) {
            let cropped = cropAndEncodeJPEG(cgImage: cgImage, normalizedBox: instanceMatch.boundingBox)
            let colorNames = sampleDominantColor(cgImage: cgImage, normalizedBox: instanceMatch.boundingBox)
            return ExtractedVehicleContour(
                polygons: instanceMatch.polygons,
                maskImage: instanceMatch.maskImage,
                imageSize: imgSize,
                normalizedBoundingBox: instanceMatch.boundingBox,
                croppedJPEGData: cropped,
                dominantColorChinese: colorNames.zh,
                dominantColorEnglish: colorNames.en,
                isFallbackOutline: false,
                isVehicleDetected: true
            )
        }

        // Priority 3: On explicit hold-to-scan / photo import, NEVER block locally; forward
        // the frame to Cloudflare Workers AI so ambiguous/close-up cars (e.g. Tesla) succeed
        // and the cloud model acts as the authoritative `isVehicle` gate.
        if let contrastPolygons = detectDirectContours(cgImage: cgImage, imageSize: imgSize),
           !contrastPolygons.isEmpty {
            let bbox = boundingBox(for: contrastPolygons)
            let cropped = cropAndEncodeJPEG(cgImage: cgImage, normalizedBox: bbox)
            let colorNames = sampleDominantColor(cgImage: cgImage, normalizedBox: bbox)
            return ExtractedVehicleContour(
                polygons: contrastPolygons,
                maskImage: nil,
                imageSize: imgSize,
                normalizedBoundingBox: bbox,
                croppedJPEGData: cropped,
                dominantColorChinese: colorNames.zh,
                dominantColorEnglish: colorNames.en,
                isFallbackOutline: true,
                isVehicleDetected: true
            )
        }

        let fullBox = CGRect(x: 0.08, y: 0.14, width: 0.84, height: 0.72)
        let cropped = cropAndEncodeJPEG(cgImage: cgImage, normalizedBox: fullBox)
        let colorNames = sampleDominantColor(cgImage: cgImage, normalizedBox: fullBox)
        return ExtractedVehicleContour(
            polygons: [],
            maskImage: nil,
            imageSize: imgSize,
            normalizedBoundingBox: fullBox,
            croppedJPEGData: cropped,
            dominantColorChinese: colorNames.zh,
            dominantColorEnglish: colorNames.en,
            isFallbackOutline: true,
            isVehicleDetected: true
        )
    }

    /// Ramer-Douglas-Peucker polyline simplification keeping closed silhouette crisp and lightweight.
    static func simplifyPolygon(_ points: [CGPoint], tolerance: CGFloat) -> [CGPoint] {
        guard points.count > 4 else { return points }
        var maxDist: CGFloat = 0
        var maxIdx = 0
        let first = points.first!
        let last = points.last!

        for i in 1..<(points.count - 1) {
            let d = perpendicularDistance(points[i], lineStart: first, lineEnd: last)
            if d > maxDist {
                maxDist = d
                maxIdx = i
            }
        }

        if maxDist > tolerance {
            let left = simplifyPolygon(Array(points[0...maxIdx]), tolerance: tolerance)
            let right = simplifyPolygon(Array(points[maxIdx..<points.count]), tolerance: tolerance)
            return Array(left.dropLast()) + right
        } else {
            return [first, last]
        }
    }

    // MARK: - Native Vision Instance Mask + Contour Pipeline

    private static func refineMaskWithVisionInstance(cgImage: CGImage, targetBox: CGRect) async -> UIImage? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNGenerateForegroundInstanceMaskRequest()
                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                do {
                    try handler.perform([request])
                    guard let obs = request.results?.first, !obs.allInstances.isEmpty else {
                        continuation.resume(returning: nil)
                        return
                    }
                    let expandedTarget = targetBox.insetBy(dx: -0.04, dy: -0.04)
                    var best: (mask: CIImage, iou: CGFloat)?
                    for idx in obs.allInstances.prefix(6) {
                        guard let buf = try? obs.generateScaledMaskForImage(forInstances: IndexSet(integer: idx), from: handler) else {
                            continue
                        }
                        let ciMask = CIImage(cvPixelBuffer: buf)
                        guard let maskCG = sharedCIContext.createCGImage(ciMask, from: ciMask.extent),
                              let polys = traceContours(fromMaskCGImage: maskCG),
                              !polys.isEmpty else {
                            continue
                        }
                        let instBox = boundingBox(for: polys)
                        guard expandedTarget.contains(instBox) else { continue }
                        let iou = CoreMLVehicleModelManager.intersectionOverUnion(instBox, targetBox)
                        guard iou >= 0.50 else { continue }
                        if best == nil || iou > best!.iou {
                            best = (ciMask, iou)
                        }
                    }
                    guard let win = best else {
                        continuation.resume(returning: nil)
                        return
                    }
                    continuation.resume(returning: makeAlphaMaskImage(from: win.mask))
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private static func detectBestVehicleForegroundInstance(
        cgImage: CGImage
    ) async -> (polygons: [[CGPoint]], maskImage: UIImage?, boundingBox: CGRect)? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNGenerateForegroundInstanceMaskRequest()
                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                do {
                    try handler.perform([request])
                    guard let obs = request.results?.first,
                          !obs.allInstances.isEmpty else {
                        continuation.resume(returning: nil)
                        return
                    }

                    let w = CGFloat(cgImage.width)
                    let h = CGFloat(cgImage.height)
                    var bestVerified: (polygons: [[CGPoint]], box: CGRect, ciMask: CIImage, rank: Float)?
                    var bestCentralFallback: (polygons: [[CGPoint]], box: CGRect, ciMask: CIImage, rank: Float)?
                    var evaluated = 0

                    for idx in obs.allInstances {
                        if evaluated >= 6 { break }
                        evaluated += 1

                        let singleSet = IndexSet(integer: idx)
                        guard let maskBuffer = try? obs.generateScaledMaskForImage(forInstances: singleSet, from: handler) else {
                            continue
                        }
                        let ciMask = CIImage(cvPixelBuffer: maskBuffer)
                        guard let maskCG = sharedCIContext.createCGImage(ciMask, from: ciMask.extent),
                              let polys = traceContours(fromMaskCGImage: maskCG),
                              !polys.isEmpty else {
                            continue
                        }
                        let box = boundingBox(for: polys)
                        let area = box.width * box.height
                        guard area >= 0.02, area <= 0.92 else { continue }

                        let padded = box.insetBy(dx: -0.08, dy: -0.08)
                            .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                        let cropRect = CGRect(
                            x: padded.origin.x * w,
                            y: padded.origin.y * h,
                            width: max(32, padded.width * w),
                            height: max(32, padded.height * h)
                        )
                        let croppedCG = cgImage.cropping(to: cropRect) ?? cgImage
                        let labels = VehicleVisionFilter.classifyCGImage(croppedCG)
                        let decision = VehicleVisionFilter.evaluate(labels: labels)

                        if decision.isVehicle {
                            let rank = rankVehicleCandidate(box: box, confidence: decision.score)
                            if bestVerified == nil || rank > bestVerified!.rank {
                                bestVerified = (polys, box, ciMask, rank)
                            }
                        } else if area >= 0.025 && area <= 0.90 {
                            let rank = rankVehicleCandidate(box: box, confidence: 0.15)
                            if bestCentralFallback == nil || rank > bestCentralFallback!.rank {
                                bestCentralFallback = (polys, box, ciMask, rank)
                            }
                        }
                    }

                    guard let winner = bestVerified ?? bestCentralFallback else {
                        continuation.resume(returning: nil)
                        return
                    }
                    let alphaMask = makeAlphaMaskImage(from: winner.ciMask)
                    continuation.resume(returning: (winner.polygons, alphaMask, winner.box))
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private static func detectDirectContours(cgImage: CGImage, imageSize: CGSize) -> [[CGPoint]]? {
        let req = VNDetectContoursRequest()
        req.contrastAdjustment = 1.8
        req.detectsDarkOnLight = true
        req.maximumImageDimension = 512
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        guard (try? handler.perform([req])) != nil,
              let obs = req.results?.first else {
            return nil
        }
        return extractPolygons(from: obs, minArea: 0.04)
    }

    static func traceContours(fromMaskCGImage maskCG: CGImage) -> [[CGPoint]]? {
        let req = VNDetectContoursRequest()
        req.contrastAdjustment = 2.0
        req.detectsDarkOnLight = false
        req.maximumImageDimension = 512
        let handler = VNImageRequestHandler(cgImage: maskCG, options: [:])
        guard (try? handler.perform([req])) != nil,
              let obs = req.results?.first else {
            return nil
        }
        return extractPolygons(from: obs, minArea: 0.015)
    }

    private static func extractPolygons(from observation: VNContoursObservation, minArea: CGFloat) -> [[CGPoint]] {
        var result: [[CGPoint]] = []
        for i in 0..<observation.topLevelContourCount {
            guard let contour = try? observation.contour(at: i) else { continue }
            let pts = contour.normalizedPoints.map { simdPt in
                CGPoint(x: CGFloat(simdPt.x), y: 1.0 - CGFloat(simdPt.y))
            }
            guard pts.count >= 6 else { continue }
            let box = boundingBox(for: [pts])
            if box.width * box.height < minArea { continue }
            let simplified = simplifyPolygon(pts, tolerance: 0.0028)
            if simplified.count >= 4 {
                result.append(simplified)
            }
        }
        return Array(
            result.sorted { a, b in
                let ba = boundingBox(for: [a])
                let bb = boundingBox(for: [b])
                return (ba.width * ba.height) > (bb.width * bb.height)
            }.prefix(1)
        )
    }

    // MARK: - Cropping, Fast Compression (576px-640px, <= 1 MB), & Color Helpers

    static func prepareFastUploadJPEG(from image: UIImage, normalizedBox: CGRect? = nil) -> Data {
        let fixed = normalizedUpImage(image)
        guard let cgImage = fixed.cgImage else {
            return encodeBoundedJPEG(fixed, maxDimension: 576)
        }
        let box = normalizedBox ?? CGRect(x: 0.06, y: 0.12, width: 0.88, height: 0.76)
        let w = CGFloat(cgImage.width)
        let h = CGFloat(cgImage.height)
        let padded = box.insetBy(dx: -0.10, dy: -0.10)
            .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        let cropRect = CGRect(
            x: padded.origin.x * w,
            y: padded.origin.y * h,
            width: max(32, padded.width * w),
            height: max(32, padded.height * h)
        )
        let croppedCG = cgImage.cropping(to: cropRect) ?? cgImage
        return encodeFastUploadJPEG(UIImage(cgImage: croppedCG), maxDimension: 576)
    }

    static func encodeFastUploadJPEG(_ image: UIImage, maxDimension: CGFloat = 576, maxBytes: Int = 1_048_576) -> Data {
        let resized = resizeIfNeeded(image, maxDim: maxDimension)
        for q in [0.75, 0.65, 0.54, 0.42] {
            if let data = resized.jpegData(compressionQuality: q), data.count <= maxBytes {
                return data
            }
        }
        return resized.jpegData(compressionQuality: 0.34) ?? Data()
    }

    static func prepareUploadJPEG(from cgImage: CGImage, normalizedBox: CGRect) -> Data {
        let w = CGFloat(cgImage.width)
        let h = CGFloat(cgImage.height)
        let padded = normalizedBox.insetBy(dx: -0.10, dy: -0.10)
            .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        let cropRect = CGRect(
            x: padded.origin.x * w,
            y: padded.origin.y * h,
            width: max(32, padded.width * w),
            height: max(32, padded.height * h)
        )
        let croppedCG = cgImage.cropping(to: cropRect) ?? cgImage
        return encodeFastUploadJPEG(UIImage(cgImage: croppedCG), maxDimension: 640)
    }

    static func encodeBoundedJPEG(_ image: UIImage, maxDimension: CGFloat = 1024, maxBytes: Int = 1_048_576) -> Data {
        let resized = resizeIfNeeded(image, maxDim: maxDimension)
        for q in [0.82, 0.72, 0.62, 0.50, 0.40] {
            if let data = resized.jpegData(compressionQuality: q), data.count <= maxBytes {
                return data
            }
        }
        return resized.jpegData(compressionQuality: 0.32) ?? Data()
    }

    private static func cropAndEncodeJPEG(cgImage: CGImage, normalizedBox: CGRect) -> Data {
        prepareUploadJPEG(from: cgImage, normalizedBox: normalizedBox)
    }

    private static func resizeIfNeeded(_ image: UIImage, maxDim: CGFloat) -> UIImage {
        let pxW = max(1, image.size.width * image.scale)
        let pxH = max(1, image.size.height * image.scale)
        let longest = max(pxW, pxH)
        guard longest > maxDim || image.scale != 1.0 else { return image }
        let ratio = longest > maxDim ? (maxDim / longest) : 1.0
        let target = CGSize(width: max(1, (pxW * ratio).rounded()), height: max(1, (pxH * ratio).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    private static func normalizedUpImage(_ image: UIImage) -> UIImage {
        if image.imageOrientation == .up && image.scale == 1.0 { return image }
        let target = CGSize(width: max(1, image.size.width * image.scale), height: max(1, image.size.height * image.scale))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    static func boundingBox(for polygons: [[CGPoint]]) -> CGRect {
        var minX: CGFloat = 1, minY: CGFloat = 1, maxX: CGFloat = 0, maxY: CGFloat = 0
        for poly in polygons {
            for p in poly {
                minX = min(minX, p.x)
                minY = min(minY, p.y)
                maxX = max(maxX, p.x)
                maxY = max(maxY, p.y)
            }
        }
        return CGRect(x: minX, y: minY, width: max(0.05, maxX - minX), height: max(0.05, maxY - minY))
    }

    private static func perpendicularDistance(_ p: CGPoint, lineStart a: CGPoint, lineEnd b: CGPoint) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let denom = hypot(dx, dy)
        guard denom > 0.00001 else { return hypot(p.x - a.x, p.y - a.y) }
        return abs(dy * p.x - dx * p.y + b.x * a.y - b.y * a.x) / denom
    }

    private static func sampleDominantColor(cgImage: CGImage, normalizedBox: CGRect) -> (zh: String, en: String) {
        let w = cgImage.width
        let h = cgImage.height
        let cx = Int((normalizedBox.midX) * CGFloat(w)).clamped(to: 0..<max(1, w))
        let cy = Int((normalizedBox.midY) * CGFloat(h)).clamped(to: 0..<max(1, h))

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(
            data: &pixel,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return ("银灰色", "Silver")
        }
        ctx.draw(cgImage, in: CGRect(x: -cx, y: -(h - 1 - cy), width: w, height: h))
        let r = Double(pixel[0]) / 255.0
        let g = Double(pixel[1]) / 255.0
        let b = Double(pixel[2]) / 255.0
        let maxC = max(r, max(g, b))
        let minC = min(r, min(g, b))
        let sat = maxC - minC

        if sat < 0.14 {
            if maxC < 0.25 { return ("曜石黑", "Obsidian Black") }
            if maxC > 0.78 { return ("珍珠白", "Pearl White") }
            return ("钛银灰", "Titanium Silver")
        }
        if r >= g && r >= b {
            return g > 0.45 ? ("香槟金", "Champagne Gold") : ("烈焰红", "Crimson Red")
        }
        if g >= r && g >= b { return ("翡翠绿", "Emerald Green") }
        return ("深海蓝", "Deep Blue")
    }

    private static func rejectedContour(for image: UIImage) -> ExtractedVehicleContour {
        let jpeg = encodeBoundedJPEG(image)
        return ExtractedVehicleContour(
            polygons: [],
            imageSize: image.size.width > 0 && image.size.height > 0 ? image.size : CGSize(width: 720, height: 1280),
            normalizedBoundingBox: CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8),
            croppedJPEGData: jpeg,
            dominantColorChinese: "未知",
            dominantColorEnglish: "Unknown",
            isFallbackOutline: true,
            isVehicleDetected: false
        )
    }
}

private extension Comparable {
    func clamped(to range: Range<Self>) -> Self {
        if self < range.lowerBound { return range.lowerBound }
        return self >= range.upperBound ? range.lowerBound : self
    }
}
