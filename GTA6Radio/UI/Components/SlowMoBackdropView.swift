import CoreImage
import ImageIO
import SwiftUI
import UIKit

private enum BackdropImageStore {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private static let sharpCache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 12
        return c
    }()
    private static let blurCache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 12
        return c
    }()

    static let portraitURLs: [URL] = urls(inSubdir: "Backdrops/Portrait")
    static let landscapeURLs: [URL] = urls(inSubdir: "Backdrops/Landscape")

    static func pair(forIndex index: Int, isLandscape: Bool) -> (sharp: UIImage, blurred: UIImage?)? {
        let primary = isLandscape ? landscapeURLs : portraitURLs
        let fallback = isLandscape ? portraitURLs : landscapeURLs
        let urls = primary.isEmpty ? fallback : primary
        guard !urls.isEmpty else { return nil }

        let url = urls[abs(index) % urls.count]
        let key = url.path as NSString

        let sharp: UIImage?
        if let hit = sharpCache.object(forKey: key) {
            sharp = hit
        } else if let loaded = downsample(at: url, maxPixelSize: isLandscape ? 1600 : 1290) {
            sharpCache.setObject(loaded, forKey: key)
            sharp = loaded
        } else {
            sharp = UIImage(contentsOfFile: url.path)
        }
        guard let sharp else { return nil }

        let blurred: UIImage?
        if let hit = blurCache.object(forKey: key) {
            blurred = hit
        } else if let tiny = downsample(at: url, maxPixelSize: 320),
                  let preblurred = preblur(tiny, radius: 14) {
            blurCache.setObject(preblurred, forKey: key)
            blurred = preblurred
        } else {
            blurred = nil
        }

        return (sharp, blurred)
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
    let accentHex: String
    let secondaryHex: String
    let isScrubbing: Bool
    let isBuffering: Bool
    let isMuted: Bool
    let showSlideshow: Bool
    let switchTrigger: Int

    @State private var slideIndex: Int = 0
    @State private var isTransitionBlurring: Bool = false
    @State private var blurClearTask: Task<Void, Never>?

    private var shouldBlur: Bool {
        isScrubbing || isBuffering || isTransitionBlurring || isMuted
    }

    var body: some View {
        GeometryReader { proxy in
            let isLandscape = proxy.size.width > proxy.size.height

            ZStack {
                LeonidaTheme.charcoalGlass

                if showSlideshow,
                   let images = BackdropImageStore.pair(forIndex: slideIndex, isLandscape: isLandscape) {
                    Image(uiImage: images.sharp)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                        .opacity(shouldBlur ? 0.25 : 0.72)

                    if let blurred = images.blurred {
                        Image(uiImage: blurred)
                            .resizable()
                            .scaledToFill()
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .scaleEffect(1.04)
                            .clipped()
                            .opacity(shouldBlur ? 0.62 : 0.0)
                    }
                }

                // Atmospheric station accent wash (heavier while switching, subtle while playing)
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
            .animation(.easeOut(duration: 0.32), value: shouldBlur)
            .animation(.easeInOut(duration: 0.9), value: slideIndex)
        }
        .ignoresSafeArea()
        .onChange(of: switchTrigger) { _, _ in
            slideIndex &+= 1
            blurClearTask?.cancel()
            isTransitionBlurring = true
            blurClearTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 420_000_000)
                guard !Task.isCancelled else { return }
                isTransitionBlurring = false
            }
        }
        .onReceive(Timer.publish(every: 14, on: .main, in: .common).autoconnect()) { _ in
            guard showSlideshow else { return }
            slideIndex &+= 1
        }
    }
}
