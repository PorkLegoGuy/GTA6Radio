import MediaPlayer
import UIKit

final class CarPlayArtworkRenderer {
    static let shared = CarPlayArtworkRenderer()

    private var cache: [String: UIImage] = [:]
    private let nowPlayingArtworkCache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 32
        return c
    }()

    private init() {}

    func image(for station: RadioStation, size: CGSize = CGSize(width: 120, height: 120), circular: Bool = false) -> UIImage {
        let key = "\(station.id)-\(Int(size.width))x\(Int(size.height))-\(circular ? "c" : "s")"
        if let cached = cache[key] {
            return cached
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 2.0
        format.opaque = false

        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let rendered = renderer.image { ctx in
            let rect = CGRect(origin: .zero, size: size)
            let cg = ctx.cgContext

            let path: UIBezierPath = circular
                ? UIBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
                : UIBezierPath(rect: rect)
            path.addClip()

            let bgColor = UIColor(hex: "#141018")
            bgColor.setFill()
            cg.fill(rect)

            if station.isRadioOff {
                let cfg = UIImage.SymbolConfiguration(pointSize: size.width * 0.42, weight: .bold)
                if let power = UIImage(systemName: "power", withConfiguration: cfg)?
                    .withTintColor(UIColor(hex: "#FF4F7A"), renderingMode: .alwaysOriginal) {
                    let iconSize = power.size
                    let origin = CGPoint(x: (size.width - iconSize.width) / 2, y: (size.height - iconSize.height) / 2)
                    power.draw(at: origin)
                }
            } else if let logo = StationLogoLoader.image(for: station) {
                // Full-bleed edge-to-edge 1:1 square station artwork
                let scale = max(rect.width / max(logo.size.width, 1), rect.height / max(logo.size.height, 1))
                let drawSize = CGSize(width: logo.size.width * scale, height: logo.size.height * scale)
                let drawRect = CGRect(
                    x: (size.width - drawSize.width) / 2,
                    y: (size.height - drawSize.height) / 2,
                    width: drawSize.width,
                    height: drawSize.height
                )
                logo.draw(in: drawRect)
            }

            cg.resetClip()
            UIColor.white.withAlphaComponent(0.22).setStroke()
            path.lineWidth = max(1.5, size.width * 0.02)
            path.stroke()
        }

        cache[key] = rendered
        return rendered
    }

    func cachedNowPlayingArtwork(for station: RadioStation) -> MPMediaItemArtwork? {
        let logoName = station.isRadioOff ? nil : ((station.logoFilename as NSString?)?.deletingPathExtension ?? station.id)
        return cachedSquareArtwork(named: logoName, accentHex: station.accentHex, isOff: station.isRadioOff)
    }

    func cachedNowPlayingArtwork(forEpisode episode: OnDemandEpisode) -> MPMediaItemArtwork? {
        cachedSquareArtwork(named: episode.artworkName, accentHex: episode.accentHex, isOff: false)
    }

    func prepareNowPlayingArtworkAsync(for station: RadioStation, completion: @escaping @Sendable (MPMediaItemArtwork?) -> Void) {
        let logoName = station.isRadioOff ? nil : ((station.logoFilename as NSString?)?.deletingPathExtension ?? station.id)
        let accentHex = station.accentHex
        let isOff = station.isRadioOff
        DispatchQueue.global(qos: .utility).async {
            let art = self.highResSquareArtwork(named: logoName, accentHex: accentHex, isOff: isOff)
            DispatchQueue.main.async {
                completion(art)
            }
        }
    }

    func prepareNowPlayingArtworkAsync(forEpisode episode: OnDemandEpisode, completion: @escaping @Sendable (MPMediaItemArtwork?) -> Void) {
        let logoName = episode.artworkName
        let accentHex = episode.accentHex
        DispatchQueue.global(qos: .utility).async {
            let art = self.highResSquareArtwork(named: logoName, accentHex: accentHex, isOff: false)
            DispatchQueue.main.async {
                completion(art)
            }
        }
    }

    func nowPlayingArtwork(for station: RadioStation) -> MPMediaItemArtwork? {
        let logoName = station.isRadioOff ? nil : ((station.logoFilename as NSString?)?.deletingPathExtension ?? station.id)
        return highResSquareArtwork(named: logoName, accentHex: station.accentHex, isOff: station.isRadioOff)
    }

    func nowPlayingArtwork(forEpisode episode: OnDemandEpisode) -> MPMediaItemArtwork? {
        highResSquareArtwork(named: episode.artworkName, accentHex: episode.accentHex, isOff: false)
    }

    private func cachedSquareArtwork(named logoName: String?, accentHex: String, isOff: Bool) -> MPMediaItemArtwork? {
        let size = CGSize(width: 512, height: 512)
        let cacheKey = (isOff ? "off-\(accentHex)" : "\(logoName ?? "default")-\(accentHex)") as NSString
        guard let cached = nowPlayingArtworkCache.object(forKey: cacheKey) else { return nil }
        return MPMediaItemArtwork(boundsSize: size) { _ in cached }
    }

    private func highResSquareArtwork(named logoName: String?, accentHex: String, isOff: Bool) -> MPMediaItemArtwork {
        let size = CGSize(width: 512, height: 512)
        let cacheKey = (isOff ? "off-\(accentHex)" : "\(logoName ?? "default")-\(accentHex)") as NSString

        let preRenderedImage: UIImage
        if let cached = nowPlayingArtworkCache.object(forKey: cacheKey) {
            preRenderedImage = cached
        } else {
            let sourceImage = isOff ? nil : (StationLogoLoader.image(named: logoName) ?? StationLogoLoader.fullResolutionImage(named: logoName))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1.0
            format.opaque = true
            let renderer = UIGraphicsImageRenderer(size: size, format: format)
            let rendered = renderer.image { ctx in
                let rect = CGRect(origin: .zero, size: size)
                UIColor(hex: "#141018").setFill()
                ctx.cgContext.fill(rect)
                if isOff {
                    let cfg = UIImage.SymbolConfiguration(pointSize: size.width * 0.42, weight: .bold)
                    if let power = UIImage(systemName: "power", withConfiguration: cfg)?
                        .withTintColor(UIColor(hex: accentHex), renderingMode: .alwaysOriginal) {
                        let origin = CGPoint(
                            x: (size.width - power.size.width) / 2,
                            y: (size.height - power.size.height) / 2
                        )
                        power.draw(at: origin)
                    }
                } else if let sourceImage {
                    let scale = max(
                        size.width / max(sourceImage.size.width, 1),
                        size.height / max(sourceImage.size.height, 1)
                    )
                    let drawSize = CGSize(width: sourceImage.size.width * scale, height: sourceImage.size.height * scale)
                    let drawRect = CGRect(
                        x: (size.width - drawSize.width) / 2,
                        y: (size.height - drawSize.height) / 2,
                        width: drawSize.width,
                        height: drawSize.height
                    )
                    sourceImage.draw(in: drawRect)
                }
            }
            nowPlayingArtworkCache.setObject(rendered, forKey: cacheKey)
            preRenderedImage = rendered
        }

        return MPMediaItemArtwork(boundsSize: size) { _ in
            preRenderedImage
        }
    }
}
