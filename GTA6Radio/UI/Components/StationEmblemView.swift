import ImageIO
import SwiftUI
import UIKit

enum StationLogoLoader {
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 220
        return c
    }()
    private static let backdropCache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 8
        return c
    }()
    private static var hasPreloadedStations = false
    private static var hasPreloadedHomeAssets = false

    private static let fullResCache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 16
        return c
    }()

    static func image(for station: RadioStation) -> UIImage? {
        guard !station.isRadioOff else { return nil }
        if let customLogo = station.customLogoPath, !customLogo.isEmpty,
           let img = imageFromFilePath(customLogo, maxPixelSize: 512) {
            return img
        }
        if let assetPath = station.logoAssetPath,
           let img = image(atAssetPath: assetPath) {
            return img
        }
        let stem = (station.logoFilename as NSString?)?.deletingPathExtension ?? station.id
        if let cached = image(named: stem) {
            return cached
        }
        return image(named: station.id)
    }

    static func imageFromFilePath(_ filePath: String, maxPixelSize: CGFloat = 512) -> UIImage? {
        guard !filePath.isEmpty else { return nil }
        let cacheKey = "file:\(filePath):\(Int(maxPixelSize))" as NSString
        if let cached = cache.object(forKey: cacheKey) {
            return cached
        }
        let url = URL(fileURLWithPath: filePath)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let decoded = downsampledImage(at: url, maxPixelSize: maxPixelSize) ?? UIImage(contentsOfFile: url.path)
        if let decoded {
            cache.setObject(decoded, forKey: cacheKey)
        }
        return decoded
    }

    static func invalidateFileCache(for filePath: String) {
        cache.removeObject(forKey: "file:\(filePath):512" as NSString)
    }

    static func image(atAssetPath assetPath: String, maxPixelSize: CGFloat = 512) -> UIImage? {
        guard !assetPath.isEmpty else { return nil }
        let cacheKey = "asset:\(assetPath):\(Int(maxPixelSize))" as NSString
        if let cached = cache.object(forKey: cacheKey) {
            return cached
        }
        guard let resURL = Bundle.main.resourceURL?.appendingPathComponent(assetPath),
              FileManager.default.fileExists(atPath: resURL.path) else {
            return nil
        }
        let decoded = downsampledImage(at: resURL, maxPixelSize: maxPixelSize) ?? UIImage(contentsOfFile: resURL.path)
        if let decoded {
            cache.setObject(decoded, forKey: cacheKey)
        }
        return decoded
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
        let decoded = downsampledImage(at: url, maxPixelSize: 512) ?? UIImage(contentsOfFile: url.path)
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

    static func appBrandMark() -> UIImage? {
        image(named: "app-brand-mark")
    }

    static func backdropImage(atAssetPath assetPath: String, maxPixelSize: CGFloat = 1920) -> UIImage? {
        guard !assetPath.isEmpty else { return nil }
        let cacheKey = "bd:\(assetPath):\(Int(maxPixelSize))" as NSString
        if let cached = backdropCache.object(forKey: cacheKey) {
            return cached
        }
        guard let resURL = Bundle.main.resourceURL?.appendingPathComponent(assetPath),
              FileManager.default.fileExists(atPath: resURL.path) else {
            return nil
        }
        let decoded = downsampledImage(at: resURL, maxPixelSize: maxPixelSize) ?? UIImage(contentsOfFile: resURL.path)
        if let decoded {
            backdropCache.setObject(decoded, forKey: cacheKey)
        }
        return decoded
    }

    static func preloadHomeAssets(games: [GTAGame]) {
        guard !hasPreloadedHomeAssets else { return }
        hasPreloadedHomeAssets = true
        let items: [(logo: String, backdrop: String?)] = games.map { ($0.logoAsset, $0.backdropAssets.first) }
        Task.detached(priority: .userInitiated) {
            for item in items.prefix(6) {
                _ = image(atAssetPath: item.logo, maxPixelSize: 640)
                if let bd = item.backdrop {
                    _ = backdropImage(atAssetPath: bd, maxPixelSize: 1920)
                }
            }
        }
    }

    static func preloadAll(stations: [RadioStation]) {
        guard !hasPreloadedStations else { return }
        hasPreloadedStations = true
        let items: [(assetPath: String?, stem: String)] = stations.compactMap { st in
            guard !st.isRadioOff else { return nil }
            let stem = (st.logoFilename as NSString?)?.deletingPathExtension ?? st.id
            return (st.logoAssetPath, stem)
        }
        Task.detached(priority: .utility) {
            for item in items {
                if let p = item.assetPath {
                    _ = image(atAssetPath: p)
                } else {
                    _ = image(named: item.stem)
                }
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
    var isCircular: Bool = false

    static func == (lhs: StationEmblemView, rhs: StationEmblemView) -> Bool {
        lhs.station.id == rhs.station.id
            && lhs.station.customLogoPath == rhs.station.customLogoPath
            && lhs.size == rhs.size
            && lhs.isSelected == rhs.isSelected
            && lhs.isCircular == rhs.isCircular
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
        .clipShape(isCircular ? AnyShape(Circle()) : AnyShape(Rectangle()))
        .overlay {
            if isCircular {
                Circle()
                    .strokeBorder(
                        isSelected ? Color.white : Color.white.opacity(0.22),
                        lineWidth: isSelected ? max(2.2, size * 0.045) : 1
                    )
            } else {
                Rectangle()
                    .strokeBorder(
                        isSelected ? Color.white : Color.white.opacity(0.14),
                        lineWidth: isSelected ? max(2.5, size * 0.042) : 1
                    )
            }
        }
        .shadow(
            color: isSelected ? Color.white.opacity(0.28) : .clear,
            radius: isSelected ? 8 : 0,
            y: isSelected ? 2 : 0
        )
    }
}
