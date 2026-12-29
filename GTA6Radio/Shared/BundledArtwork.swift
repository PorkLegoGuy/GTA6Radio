import Foundation

/// Catalog paths stay portable across the original and compact resource bundles.
enum BundledArtwork {
    static func url(for path: String) -> URL? {
        guard let original = Bundle.main.resourceURL?.appendingPathComponent(path) else { return nil }
        if path.hasPrefix("StationLogos/"), original.pathExtension == "png" {
            let compact = original.deletingPathExtension().appendingPathExtension("webp")
            if FileManager.default.fileExists(atPath: compact.path) { return compact }
        }
        return FileManager.default.fileExists(atPath: original.path) ? original : nil
    }

    static func backdrops(in subdirectory: String) -> [URL] {
        ["jpg", "webp"].flatMap {
            Bundle.main.urls(forResourcesWithExtension: $0, subdirectory: subdirectory) ?? []
        }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}
