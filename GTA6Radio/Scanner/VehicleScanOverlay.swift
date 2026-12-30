import SwiftUI

// One clock per scan. Only a visible result can start the fade countdown.
struct VehicleScanTiming {
    typealias Instant = ContinuousClock.Instant
    static let card: Duration = .milliseconds(100)
    let startedAt: Instant
    let reduceMotion: Bool
    private(set) var sweep: Range<Instant>?
    private(set) var fadeAt: Instant?

    init(startedAt: Instant = .now, reduceMotion: Bool = false) {
        self.startedAt = startedAt
        self.reduceMotion = reduceMotion
    }

    // Replacing a live outline with the captured mask must not restart the wave.
    mutating func shapeReady(at now: Instant = .now) {
        guard sweep == nil else { return }
        let start = max(startedAt + .milliseconds(230), now)
        let end = reduceMotion ? start + .milliseconds(150)
            : max(startedAt + .milliseconds(830), start + .milliseconds(430))
        sweep = start..<end
    }

    var earliestLock: Instant {
        max(startedAt + .milliseconds(667), sweep?.upperBound ?? startedAt)
    }

    mutating func resultShown(at now: Instant = .now) {
        fadeAt = max(startedAt + .milliseconds(2460), now + .milliseconds(400))
    }
}

extension ExtractedVehicleContour {
    var hasShape: Bool { maskImage != nil || polygons.contains { $0.count >= 3 } }

    // A still Vision request can miss a car that was visible in the live preview.
    // Only reuse a matching camera frame, never an imported photo or a rotated preview.
    func withPreviewFallback(_ preview: LiveContourDetection?) -> Self {
        guard !hasShape, let preview, imageSize == preview.imageSize else { return self }
        return Self(polygons: preview.polygons, maskImage: preview.maskImage, imageSize: imageSize,
                    normalizedBoundingBox: preview.boundingBox, croppedJPEGData: croppedJPEGData,
                    dominantColorChinese: dominantColorChinese, dominantColorEnglish: dominantColorEnglish,
                    isFallbackOutline: true, isVehicleDetected: isVehicleDetected)
    }
}

struct VehicleScanOverlay: View {
    let maskImage: UIImage?
    let polygons: [[CGPoint]]
    let boundingBox: CGRect
    let imageSize: CGSize
    let viewportSize: CGSize
    // History items have no start time. Live and still masks share one clock.
    let timing: VehicleScanTiming?
    var reticle: CGPoint?

    @State private var progress: CGFloat = 0
    @State private var faded = false
    @State private var finish: CGFloat = 0

    var body: some View {
        let hasShape = maskImage != nil || polygons.contains { $0.count >= 3 }
        let geometry = VehicleScanGeometry(box: boundingBox, image: imageSize, viewport: viewportSize, reticle: reticle)
        let outline = Path { path in
            guard maskImage == nil else { return }
            for polygon in polygons where polygon.count >= 3 {
                path.addLines(polygon.map { geometry.project($0) })
                path.closeSubpath()
            }
        }
        let silhouette = Group {
            if let maskImage {
                Image(uiImage: maskImage).resizable().interpolation(.high)
                    .frame(width: geometry.imageRect.width, height: geometry.imageRect.height)
                    .frame(width: viewportSize.width, height: viewportSize.height).clipped()
            } else {
                outline.fill(.white)
            }
        }
        ZStack {
            if hasShape && timing == nil {
                // History retains its saved-scan treatment.
                let tint = LinearGradient(
                    colors: [Color(hex: "#00C8F0"), Color(hex: "#18B4EA"), Color(hex: "#4C6EF5"), Color(hex: "#8A50EB")],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ).mask(silhouette)
                tint.opacity(0.72).blendMode(.color)
                tint.opacity(0.30)
                tint.opacity(0.06).blendMode(.screen)
            } else if hasShape, let timing, !faded {
                VehicleScanSweep(geometry: geometry, progress: progress, reduceMotion: timing.reduceMotion)
                    .mask(silhouette)
                    .opacity(1 - finish)
            }
        }
        .frame(width: viewportSize.width, height: viewportSize.height)
        .allowsHitTesting(false)
        .task(id: timing?.sweep) {
            guard let sweep = timing?.sweep else { return }
            do {
                try await Task.sleep(until: sweep.lowerBound, tolerance: .milliseconds(2), clock: .continuous)
                try Task.checkCancellation()
                let duration = max(0, ContinuousClock.now.duration(to: sweep.upperBound) / .seconds(1))
                withAnimation(.linear(duration: duration)) { progress = 1 }
            } catch { return }
        }
        .task(id: timing?.fadeAt) {
            guard let fadeAt = timing?.fadeAt else { return }
            do {
                try await Task.sleep(until: fadeAt, tolerance: .milliseconds(2), clock: .continuous)
                try Task.checkCancellation()
                withAnimation(.linear(duration: 0.18)) { finish = 1 } completion: { faded = true }
            } catch { return }
        }
    }
}

struct VehicleScanGeometry {
    let imageRect: CGRect
    let bounds: CGRect
    let origin: CGPoint
    let reach: CGFloat
    let gradientEnd: CGPoint

    init(box: CGRect, image: CGSize, viewport: CGSize, reticle: CGPoint? = nil) {
        let scale = max(viewport.width / max(1, image.width), viewport.height / max(1, image.height))
        let width = image.width * scale, height = image.height * scale
        let rect = CGRect(x: (viewport.width - width) / 2, y: (viewport.height - height) / 2,
                          width: width, height: height)
        imageRect = rect
        let projected = CGRect(x: rect.minX + box.minX * width, y: rect.minY + box.minY * height,
                               width: box.width * width, height: box.height * height)
        let visible = projected.intersection(CGRect(origin: .zero, size: viewport))
        bounds = visible.isEmpty ? CGRect(origin: .zero, size: viewport) : visible
        // Weight the vertical colour shift consistently on wide and narrow cars.
        let dx = 0.48 / max(1, bounds.width), dy = 0.52 / max(1, bounds.height)
        let length = dx * dx + dy * dy
        gradientEnd = CGPoint(x: bounds.minX + dx / length, y: bounds.minY + dy / length)
        // Offset the wave towards the near flank, keeping its seed inside the visible body.
        let x = min(max((reticle?.x ?? viewport.width / 2) - 0.17 * bounds.width,
                        bounds.minX + 0.18 * bounds.width), bounds.midX)
        let y = min(max((reticle?.y ?? viewport.height / 2) + 0.12 * bounds.height,
                        bounds.minY + 0.42 * bounds.height), bounds.minY + 0.68 * bounds.height)
        origin = CGPoint(x: x, y: y)
        reach = max(1, hypot(bounds.maxX - x, max(y - bounds.minY, bounds.maxY - y)) * 1.13)
    }

    func project(_ p: CGPoint) -> CGPoint {
        CGPoint(x: imageRect.minX + p.x * imageRect.width, y: imageRect.minY + p.y * imageRect.height)
    }

    func radius(at progress: CGFloat) -> CGFloat {
        reach * min(1, max(0, progress))
    }
}

struct VehicleScanSweep: View, Animatable {
    let geometry: VehicleScanGeometry
    var progress: CGFloat
    let reduceMotion: Bool

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    private static let glass = Gradient(stops: [
        .init(color: Color(hex: "#00BBF0"), location: 0),
        .init(color: Color(hex: "#009AEA"), location: 0.27),
        .init(color: Color(hex: "#9C79D1"), location: 0.47),
        .init(color: Color(hex: "#C658BC"), location: 0.72),
        .init(color: Color(hex: "#FF28B9"), location: 1)
    ])
    // A broad, translucent front leaves the paint, reflections and shadows visible.
    private static let crest = Gradient(stops: [
        .init(color: .white.opacity(0), location: 0.54),
        .init(color: Color(hex: "#F6CAED").opacity(0.06), location: 0.76),
        .init(color: Color(hex: "#F6CAED").opacity(0.19), location: 0.87),
        .init(color: .white.opacity(0), location: 1)
    ])
    private static let feather = Gradient(stops: [
        .init(color: .white, location: 0.83),
        .init(color: .white.opacity(0.58), location: 0.92),
        .init(color: .white.opacity(0), location: 1)
    ])

    var body: some View {
        Canvas { ctx, size in
            guard progress > 0 else { return }
            let box = geometry.bounds
            let area = Path(CGRect(origin: .zero, size: size))
            ctx.opacity = 0.20 * (reduceMotion ? progress : min(1, progress * 3.5))
            ctx.fill(area, with: .linearGradient(Self.glass,
                startPoint: CGPoint(x: box.minX, y: box.minY),
                endPoint: geometry.gradientEnd))
            guard !reduceMotion, progress < 1 else { return }
            let radius = geometry.radius(at: progress)
            ctx.opacity = min(1, (1 - progress) * 8, progress * 3.5)
            ctx.fill(area, with: .radialGradient(Self.crest, center: geometry.origin, startRadius: 0, endRadius: radius))
            ctx.opacity = 1
            ctx.blendMode = .destinationIn
            ctx.fill(area, with: .radialGradient(Self.feather, center: geometry.origin, startRadius: 0, endRadius: radius))
        }
    }
}
