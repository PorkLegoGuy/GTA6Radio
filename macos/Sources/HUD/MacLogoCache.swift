import AppKit
import Foundation
import ImageIO
import MediaPlayer

final class MacLogoCache {
    static let shared = MacLogoCache()

    private let thumbCache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 48
        return c
    }()

    private let artworkCache: NSCache<NSString, MPMediaItemArtwork> = {
        let c = NSCache<NSString, MPMediaItemArtwork>()
        c.countLimit = 36
        return c
    }()

    private var didPreload = false

    private init() {}

    func preloadAll() {
        guard !didPreload else { return }
        didPreload = true
        let stationKeys = RadioCatalog.shared.allPlayableStations.compactMap { st -> String? in
            if let asset = st.logoAssetPath, !asset.isEmpty {
                return asset
            }
            return (st.logoFilename as NSString?)?.deletingPathExtension ?? st.id
        }
        let episodeKeys = RadioCatalog.shared.builtInEpisodes.compactMap { $0.artworkName }
        let gameKeys = RadioCatalog.shared.games.compactMap { $0.logoAsset.isEmpty ? nil : $0.logoAsset }
        let allKeys = stationKeys + episodeKeys + gameKeys

        Task.detached(priority: .utility) {
            for key in allKeys {
                if key.contains("/") {
                    _ = self.image(atAssetPath: key)
                } else {
                    _ = self.image(named: key)
                }
            }
        }
    }

    func image(for station: RadioStation) -> NSImage? {
        guard !station.isRadioOff else { return nil }
        if let customLogo = station.customLogoPath, !customLogo.isEmpty,
           let img = imageFromFilePath(customLogo) {
            return img
        }
        if let assetPath = station.logoAssetPath, !assetPath.isEmpty,
           let img = image(atAssetPath: assetPath) {
            return img
        }
        let stem = (station.logoFilename as NSString?)?.deletingPathExtension ?? station.id
        return image(named: stem) ?? image(named: station.id)
    }

    func imageFromFilePath(_ filePath: String?, maxPixelSize: Int = 360) -> NSImage? {
        guard let filePath, !filePath.isEmpty else { return nil }
        let cacheKey = "file:\(filePath)@\(maxPixelSize)" as NSString
        if let hit = thumbCache.object(forKey: cacheKey) {
            return hit
        }
        let url = URL(fileURLWithPath: filePath)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let img = downsampleImage(at: url, maxPixelSize: CGFloat(maxPixelSize)) ?? NSImage(contentsOf: url)
        if let img {
            thumbCache.setObject(img, forKey: cacheKey)
        }
        return img
    }

    func invalidateFileCache(for filePath: String?) {
        guard let filePath, !filePath.isEmpty else { return }
        thumbCache.removeObject(forKey: "file:\(filePath)@360" as NSString)
        thumbCache.removeObject(forKey: "file:\(filePath)@240" as NSString)
    }

    func image(atAssetPath rawPath: String?, maxPixelSize: Int = 240) -> NSImage? {
        guard let rawPath, !rawPath.isEmpty else { return nil }
        let cacheKey = "\(rawPath)@\(maxPixelSize)" as NSString
        if let hit = thumbCache.object(forKey: cacheKey) {
            return hit
        }
        guard let resourceRoot = Bundle.main.resourceURL else { return nil }
        let clean = rawPath.hasPrefix("/") ? String(rawPath.dropFirst()) : rawPath
        let fileURL = resourceRoot.appendingPathComponent(clean)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return nil
        }
        let img = downsampleImage(at: fileURL, maxPixelSize: CGFloat(maxPixelSize)) ?? NSImage(contentsOf: fileURL)
        if let img {
            thumbCache.setObject(img, forKey: cacheKey)
        }
        return img
    }

    func image(named rawName: String?) -> NSImage? {
        guard let rawName, !rawName.isEmpty else { return nil }
        if rawName.hasPrefix("file:") {
            let path = String(rawName.dropFirst(5))
            return imageFromFilePath(path)
        }
        if rawName.hasPrefix("/") {
            return imageFromFilePath(rawName)
        }
        if rawName.contains("/") {
            return image(atAssetPath: rawName)
        }
        let stem = (rawName as NSString).deletingPathExtension
        let key = stem as NSString
        if let hit = thumbCache.object(forKey: key) {
            return hit
        }
        guard let url = Bundle.main.url(forResource: stem, withExtension: "png", subdirectory: "StationLogos") else {
            return nil
        }
        let img = downsampleImage(at: url, maxPixelSize: 240) ?? NSImage(contentsOf: url)
        if let img {
            thumbCache.setObject(img, forKey: key)
        }
        return img
    }

    func nowPlayingArtwork(for station: RadioStation) -> MPMediaItemArtwork? {
        if let customLogo = station.customLogoPath, !customLogo.isEmpty,
           let img = imageFromFilePath(customLogo) {
            return MPMediaItemArtwork(boundsSize: CGSize(width: 360, height: 360)) { _ in img }
        }
        let stem = (station.logoFilename as NSString?)?.deletingPathExtension ?? station.id
        return cachedArtwork(named: stem)
    }

    func nowPlayingArtwork(forEpisode episode: OnDemandEpisode) -> MPMediaItemArtwork? {
        cachedArtwork(named: episode.artworkName)
    }

    private func cachedArtwork(named name: String?) -> MPMediaItemArtwork? {
        guard let name, !name.isEmpty else { return nil }
        let key = name as NSString
        if let hit = artworkCache.object(forKey: key) {
            return hit
        }
        guard let img = image(named: name) else { return nil }
        let art = MPMediaItemArtwork(boundsSize: CGSize(width: 240, height: 240)) { _ in img }
        artworkCache.setObject(art, forKey: key)
        return art
    }

    private func downsampleImage(at url: URL, maxPixelSize: CGFloat) -> NSImage? {
        let srcOpts = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let src = CGImageSourceCreateWithURL(url as CFURL, srcOpts) else { return nil }
        let opts = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ] as CFDictionary
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }
}
