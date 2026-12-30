import SwiftUI
import ImageIO

/// Look up known brands locally. An unrecognized make never becomes a network request.
enum VehicleRemoteLogo {
    static func key(_ name: String) -> String {
        VehicleBrandCatalog.normalizeRawMake(name).lowercased().filter { $0.isLetter || $0.isNumber }
    }
    private static let catalog: [String: String] = {
        guard let path = Bundle.main.url(forResource: "vehicle-makes", withExtension: "txt"),
              let names = try? String(contentsOf: path, encoding: .utf8) else { return [:] }
        var map = [String: String]()
        for row in names.split(separator: "\n") {
            let aliases = row.split(separator: "|").map(String.init)
            for name in aliases { map[key(name)] = aliases.first }
        }
        return map
    }()
    static func slug(_ make: String, style: ScannerLogoStyle) -> String? {
        style == .realBrand ? catalog[key(make)] : nil
    }
    static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 16
        cache.totalCostLimit = 4 * 1024 * 1024
        return cache
    }()
    static func fetch(_ slug: String) async -> UIImage? {
        guard let url = URL(string: "https://raw.githubusercontent.com/filippofilip95/car-logos-dataset/master/logos/optimized/\(slug).png") else { return nil }
        let request = URLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 5)
        guard let (temp, response) = try? await URLSession.shared.download(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200, !Task.isCancelled else { return nil }
        defer { try? FileManager.default.removeItem(at: temp) }
        guard let size = try? temp.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 2_097_152,
              let source = CGImageSourceCreateWithURL(temp as CFURL, nil),
              CGImageSourceGetType(source) as String? == "public.png",
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 288,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else { return nil }
        let result = UIImage(cgImage: image)
        cache.setObject(result, forKey: slug as NSString, cost: image.bytesPerRow * image.height)
        return result
    }
}

struct VehicleWatermark: View {
    let result: VehicleScanResult
    let style: ScannerLogoStyle
    let specs: Bool
    let size: CGFloat
    let exporting: Bool
    @AppStorage("scanner.backendMode") private var mode = ScannerBackendMode.worker.rawValue
    @State private var fetched: (String, UIImage)?

    var body: some View {
        let slug = VehicleRemoteLogo.slug(result.make, style: style)
        let online = mode != ScannerBackendMode.offline.rawValue && result.offlineAlternates == nil && !exporting
        Group {
            if let slug, let logo = fetched?.0 == slug ? fetched?.1 : VehicleRemoteLogo.cache.object(forKey: slug as NSString) {
                Image(uiImage: logo).resizable().scaledToFit().frame(width: size, height: size)
                    .saturation(0).brightness(0.28).opacity(0.20)
            } else {
                VehicleBrandLogoView(make: result.make, style: specs ? .realBrand : style, size: size)
                    .saturation(0).brightness(0.12).opacity(0.09)
            }
        }
        .task(id: online ? slug : nil) {
            guard online, let slug, VehicleRemoteLogo.cache.object(forKey: slug as NSString) == nil,
                  let image = await VehicleRemoteLogo.fetch(slug), !Task.isCancelled else { return }
            fetched = (slug, image)
        }
    }
}
