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
        let stems = RadioCatalog.shared.playableStations.compactMap { st in
            (st.logoFilename as NSString?)?.deletingPathExtension ?? st.id
        } + RadioCatalog.shared.builtInEpisodes.compactMap { $0.artworkName }

        Task.detached(priority: .utility) {
            for stem in stems {
                _ = self.image(named: stem)
            }
        }
    }

    func image(for station: RadioStation) -> NSImage? {
        guard !station.isRadioOff else { return nil }
        let stem = (station.logoFilename as NSString?)?.deletingPathExtension ?? station.id
        return image(named: stem) ?? image(named: station.id)
    }

    func image(named rawName: String?) -> NSImage? {
        guard let rawName, !rawName.isEmpty else { return nil }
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
