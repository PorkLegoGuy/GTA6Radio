import ImageIO
import SwiftUI
import UIKit

enum StationLogoLoader {
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 48
        return c
    }()
    private static var hasPreloadedStations = false

    private static let fullResCache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 16
        return c
    }()

    static func image(for station: RadioStation) -> UIImage? {
        guard !station.isRadioOff else { return nil }
        let stem = (station.logoFilename as NSString?)?.deletingPathExtension ?? station.id
        if let cached = image(named: stem) {
            return cached
        }
        return image(named: station.id)
    }

    static func image(named rawName: String?) -> UIImage? {
        guard let rawName, !rawName.isEmpty else { return nil }
        let stem = (rawName as NSString).deletingPathExtension
        let cacheKey = stem as NSString
        if let cached = cache.object(forKey: cacheKey) {
            return cached
        }
        guard let url = Bundle.main.url(forResource: stem, withExtension: "png", subdirectory: "StationLogos") else {
            return nil
        }
        let decoded = downsampledImage(at: url, maxPixelSize: 280) ?? UIImage(contentsOfFile: url.path)
        if let decoded {
            cache.setObject(decoded, forKey: cacheKey)
        }
        return decoded
    }

    static func fullResolutionImage(named rawName: String?) -> UIImage? {
        guard let rawName, !rawName.isEmpty else { return nil }
        let stem = (rawName as NSString).deletingPathExtension
        let cacheKey = stem as NSString
        if let cached = fullResCache.object(forKey: cacheKey) {
            return cached
        }
        guard let url = Bundle.main.url(forResource: stem, withExtension: "png", subdirectory: "StationLogos"),
              let img = UIImage(contentsOfFile: url.path) else {
            return nil
        }
        fullResCache.setObject(img, forKey: cacheKey)
        return img
    }

    static func gtaVIBadge() -> UIImage? {
        image(named: "gta-vi-badge")
    }

    static func preloadAll(stations: [RadioStation]) {
        guard !hasPreloadedStations else { return }
        hasPreloadedStations = true
        let stems: [String] = stations.compactMap { st in
            guard !st.isRadioOff else { return nil }
            return (st.logoFilename as NSString?)?.deletingPathExtension ?? st.id
        }
        Task.detached(priority: .utility) {
            for stem in stems {
                _ = image(named: stem)
            }
        }
    }

    private static func downsampledImage(at url: URL, maxPixelSize: CGFloat) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else {
            return nil
        }
        let thumbOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ] as CFDictionary
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }
}

struct StationEmblemView: View, Equatable {
    let station: RadioStation
    var size: CGFloat = 76
    var isSelected: Bool = false

    static func == (lhs: StationEmblemView, rhs: StationEmblemView) -> Bool {
        lhs.station.id == rhs.station.id && lhs.size == rhs.size && lhs.isSelected == rhs.isSelected
    }

    var body: some View {
        ZStack {
            if station.isRadioOff {
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: "#25202E"), Color(hex: "#141018")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                VStack(spacing: max(2, size * 0.05)) {
                    Image(systemName: "power")
                        .font(.system(size: size * 0.34, weight: .bold))
                        .foregroundStyle(isSelected ? LeonidaTheme.coralPink : LeonidaTheme.warmIvory.opacity(0.9))
                    if size >= 48 {
                        Text(LocalizationManager.t("关闭", "OFF"))
                            .font(.system(size: max(9, size * 0.14), weight: .black, design: .monospaced))
                            .foregroundStyle(LeonidaTheme.warmIvory.opacity(0.8))
                    }
                }
            } else if let uiImage = StationLogoLoader.image(for: station) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipped()
            } else {
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: station.accentHex), Color(hex: station.secondaryHex)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Text(station.name.prefix(3).uppercased())
                    .font(.system(size: size * 0.24, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .overlay(
            Rectangle()
                .strokeBorder(
                    isSelected ? Color.white : Color.white.opacity(0.14),
                    lineWidth: isSelected ? max(2.5, size * 0.042) : 1
                )
        )
        .shadow(
            color: isSelected ? Color.white.opacity(0.28) : .clear,
            radius: isSelected ? 8 : 0,
            y: isSelected ? 2 : 0
        )
    }
}
