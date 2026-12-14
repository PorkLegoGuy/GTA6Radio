import CoreImage
import ImageIO
import SwiftUI
import UIKit

private struct BackdropPair {
    let sharp: UIImage
    let blurred: UIImage?
}

private enum BackdropImageStore {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private static let sharpCache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 32
        return c
    }()
    private static let blurCache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 32
        return c
    }()

    static let portraitURLs: [URL] = urls(inSubdir: "Backdrops/Portrait")
    static let landscapeURLs: [URL] = urls(inSubdir: "Backdrops/Landscape")

    static func cachedPair(forIndex index: Int, isLandscape: Bool, customURLs: [URL] = []) -> BackdropPair? {
        guard let url = url(forIndex: index, isLandscape: isLandscape, customURLs: customURLs) else { return nil }
        let key = url.path as NSString
        guard let sharp = sharpCache.object(forKey: key) else { return nil }
        return BackdropPair(sharp: sharp, blurred: blurCache.object(forKey: key))
    }

    static func loadPairAsync(forIndex index: Int, isLandscape: Bool, customURLs: [URL] = []) async -> BackdropPair? {
        if let hit = cachedPair(forIndex: index, isLandscape: isLandscape, customURLs: customURLs) {
            return hit
        }
        guard let targetURL = url(forIndex: index, isLandscape: isLandscape, customURLs: customURLs) else { return nil }
        let maxPx: CGFloat = isLandscape ? 1400 : 1180
        return await Task.detached(priority: .utility) {
            let key = targetURL.path as NSString
            let sharp: UIImage?
            if let hit = sharpCache.object(forKey: key) {
                sharp = hit
            } else if let loaded = downsample(at: targetURL, maxPixelSize: maxPx) ?? UIImage(contentsOfFile: targetURL.path) {
                sharpCache.setObject(loaded, forKey: key)
                sharp = loaded
            } else {
                sharp = nil
            }
            guard let sharp else { return nil }

            let blurred: UIImage?
            if let hit = blurCache.object(forKey: key) {
                blurred = hit
            } else if let tiny = downsample(at: targetURL, maxPixelSize: 256),
                      let preblurred = preblur(tiny, radius: 12) {
                blurCache.setObject(preblurred, forKey: key)
                blurred = preblurred
            } else {
                blurred = nil
            }
            return BackdropPair(sharp: sharp, blurred: blurred)
        }.value
    }

    private static func url(forIndex index: Int, isLandscape: Bool, customURLs: [URL] = []) -> URL? {
        if !customURLs.isEmpty {
            return customURLs[abs(index) % customURLs.count]
        }
        let primary = isLandscape ? landscapeURLs : portraitURLs
        let fallback = isLandscape ? portraitURLs : landscapeURLs
        let list = primary.isEmpty ? fallback : primary
        guard !list.isEmpty else { return nil }
        return list[abs(index) % list.count]
    }

    private static func urls(inSubdir subdir: String) -> [URL] {
        let found = Bundle.main.urls(forResourcesWithExtension: "jpg", subdirectory: subdir) ?? []
        return found.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private static func downsample(at url: URL, maxPixelSize: CGFloat) -> UIImage? {
        let srcOpts = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let src = CGImageSourceCreateWithURL(url as CFURL, srcOpts) else { return nil }
        let opts = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ] as CFDictionary
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts) else { return nil }
        return UIImage(cgImage: cg)
    }

    private static func preblur(_ image: UIImage, radius: Double) -> UIImage? {
        guard let ciInput = CIImage(image: image) else { return nil }
        let clamped = ciInput.clampedToExtent()
        guard let filter = CIFilter(name: "CIGaussianBlur") else { return nil }
        filter.setValue(clamped, forKey: kCIInputImageKey)
        filter.setValue(radius, forKey: kCIInputRadiusKey)
        guard let output = filter.outputImage?.cropped(to: ciInput.extent),
              let cg = ciContext.createCGImage(output, from: ciInput.extent) else {
            return nil
        }
        return UIImage(cgImage: cg)
    }
}

struct SlowMoBackdropView: View {
    var gameID: String = "vi"
    var gameBackdropAssets: [String] = []
    let accentHex: String
    let secondaryHex: String
    let isScrubbing: Bool
    let isBuffering: Bool
    let isMuted: Bool
    let showSlideshow: Bool
    let switchTrigger: Int

    @State private var slideIndex: Int = 0
    @State private var isLandscapeLayout: Bool = false
    @State private var currentPair: BackdropPair?
    @State private var slideLoadTask: Task<Void, Never>?

    private var customBackdropURLs: [URL] {
        guard gameID != "vi", !gameBackdropAssets.isEmpty, let resURL = Bundle.main.resourceURL else {
            return []
        }
        return gameBackdropAssets.compactMap { rel in
            let u = resURL.appendingPathComponent(rel)
            return FileManager.default.fileExists(atPath: u.path) ? u : nil
        }
    }

    private var shouldBlur: Bool {
        isScrubbing || isBuffering || isMuted
    }

    var body: some View {
        GeometryReader { proxy in
            let isLandscape = proxy.size.width > proxy.size.height

            ZStack {
                LeonidaTheme.charcoalGlass

                if showSlideshow, let images = currentPair {
                    Image(uiImage: images.sharp)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                        .opacity(shouldBlur ? 0.25 : 0.72)

                    if shouldBlur, let blurred = images.blurred {
                        Image(uiImage: blurred)
                            .resizable()
                            .scaledToFill()
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .scaleEffect(1.04)
                            .clipped()
                            .opacity(0.62)
                    }
                }

                // Atmospheric station accent wash (heavier when paused/buffering, subtle while playing)
                RadialGradient(
                    colors: [
                        Color(hex: accentHex).opacity(shouldBlur ? 0.34 : 0.16),
                        Color(hex: secondaryHex).opacity(shouldBlur ? 0.18 : 0.08),
                        LeonidaTheme.charcoalGlass.opacity(shouldBlur ? 0.78 : 0.42)
                    ],
                    center: .top,
                    startRadius: 20,
                    endRadius: max(proxy.size.width, proxy.size.height) * 0.9
                )

                // Top & bottom protective gradient for Liquid Glass HUD contrast
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.46),
                        Color.black.opacity(0.14),
                        Color.black.opacity(0.62)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
            .animation(.easeOut(duration: 0.24), value: shouldBlur)
            .onAppear {
                isLandscapeLayout = isLandscape
                loadBackdropNow(index: slideIndex, isLandscape: isLandscape)
            }
            .onChange(of: isLandscape) { _, newValue in
                isLandscapeLayout = newValue
                loadBackdropNow(index: slideIndex, isLandscape: newValue)
            }
            .onChange(of: gameID) { _, _ in
                slideIndex = 0
                loadBackdropNow(index: 0, isLandscape: isLandscapeLayout)
            }
        }
        .ignoresSafeArea()
        .onChange(of: switchTrigger) { _, _ in
            guard showSlideshow else { return }
            scheduleDebouncedSlideAdvance(delayNs: 450_000_000)
        }
        .onReceive(Timer.publish(every: 14, on: .main, in: .common).autoconnect()) { _ in
            guard showSlideshow else { return }
            scheduleDebouncedSlideAdvance(delayNs: 0)
        }
        .onDisappear {
            slideLoadTask?.cancel()
        }
    }

    private func loadBackdropNow(index: Int, isLandscape: Bool) {
        let custom = customBackdropURLs
        if let hit = BackdropImageStore.cachedPair(forIndex: index, isLandscape: isLandscape, customURLs: custom) {
            currentPair = hit
            return
        }
        slideLoadTask?.cancel()
        slideLoadTask = Task { @MainActor in
            if let loaded = await BackdropImageStore.loadPairAsync(forIndex: index, isLandscape: isLandscape, customURLs: custom),
               !Task.isCancelled {
                currentPair = loaded
            }
        }
    }

    private func scheduleDebouncedSlideAdvance(delayNs: UInt64) {
        slideLoadTask?.cancel()
        let landscape = isLandscapeLayout
        let custom = customBackdropURLs
        slideLoadTask = Task { @MainActor in
            if delayNs > 0 {
                try? await Task.sleep(nanoseconds: delayNs)
                guard !Task.isCancelled else { return }
            }
            slideIndex &+= 1
            let targetIndex = slideIndex
            if let hit = BackdropImageStore.cachedPair(forIndex: targetIndex, isLandscape: landscape, customURLs: custom) {
                currentPair = hit
                return
            }
            if let loaded = await BackdropImageStore.loadPairAsync(forIndex: targetIndex, isLandscape: landscape, customURLs: custom),
               !Task.isCancelled {
                currentPair = loaded
            }
        }
    }
}
