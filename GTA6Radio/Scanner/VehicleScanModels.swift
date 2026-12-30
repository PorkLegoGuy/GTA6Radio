import Combine
import CoreGraphics
import Foundation
import UIKit

enum ScannerCurrency: String, CaseIterable, Identifiable, Codable {
    case cny = "CNY"
    case twd = "TWD"
    case usd = "USD"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .cny: return "¥"
        case .twd: return "NT$"
        case .usd: return "$"
        }
    }
}

struct VehicleScanResult: Identifiable, Codable, Hashable {
    let id: String
    let scannedAt: Date
    let make: String
    let model: String
    let chassisCode: String
    let years: String
    let accessStatus: String
    let isLockedStatus: Bool
    let securityLevel: String
    let trackerLevel: String
    let estimatedPrice: String
    let distinctiveFeature: String
    let vehicleClass: String
    let isAIIdentified: Bool
    let imageFilename: String?
    let maskFilename: String?
    let normalizedBoxValues: [CGFloat]?
    let isFullFrameImage: Bool?
    let offlineAlternates: [String]?

    init(
        id: String,
        scannedAt: Date,
        make: String,
        model: String,
        chassisCode: String,
        years: String,
        accessStatus: String,
        isLockedStatus: Bool,
        securityLevel: String,
        trackerLevel: String,
        estimatedPrice: String,
        distinctiveFeature: String,
        vehicleClass: String,
        isAIIdentified: Bool,
        imageFilename: String?,
        maskFilename: String? = nil,
        normalizedBoxValues: [CGFloat]? = nil,
        isFullFrameImage: Bool? = nil,
        offlineAlternates: [String]? = nil
    ) {
        self.id = id
        self.scannedAt = scannedAt
        self.make = make
        self.model = model
        self.chassisCode = chassisCode
        self.years = years
        self.accessStatus = accessStatus
        self.isLockedStatus = isLockedStatus
        self.securityLevel = securityLevel
        self.trackerLevel = trackerLevel
        self.estimatedPrice = estimatedPrice
        self.distinctiveFeature = distinctiveFeature
        self.vehicleClass = vehicleClass
        self.isAIIdentified = isAIIdentified
        self.imageFilename = imageFilename
        self.maskFilename = maskFilename
        self.normalizedBoxValues = normalizedBoxValues
        self.isFullFrameImage = isFullFrameImage
        self.offlineAlternates = offlineAlternates
    }

    var savedNormalizedBox: CGRect? {
        guard let v = normalizedBoxValues, v.count == 4 else { return nil }
        return CGRect(x: v[0], y: v[1], width: v[2], height: v[3])
    }

    static func demoSample(isChinese: Bool, currency: ScannerCurrency) -> VehicleScanResult {
        let price = switch currency {
        case .cny: "¥560,000"
        case .twd: "NT$2,300,000"
        case .usd: "$78,000"
        }
        return VehicleScanResult(
            id: UUID().uuidString,
            scannedAt: Date(),
            make: "MERCEDES-BENZ",
            model: "S-CLASS",
            chassisCode: "W220",
            years: "1998-2005",
            accessStatus: isChinese ? "已上锁" : "LOCKED",
            isLockedStatus: true,
            securityLevel: isChinese ? "有警报" : "ALARMED",
            trackerLevel: isChinese ? "进阶" : "ADVANCED",
            estimatedPrice: price,
            distinctiveFeature: isChinese ? "双横幅镀铬水箱护罩" : "Twin-Slat Chrome Grille",
            vehicleClass: isChinese ? "豪华大型房车" : "Full-Size Luxury Sedan",
            isAIIdentified: true,
            imageFilename: nil
        )
    }
}

enum ScannerBackendMode: String, CaseIterable, Identifiable, Codable {
    case worker = "worker"
    case customVisionAPI = "visionAPI"
    case offline

    var id: String { rawValue }
}

@MainActor
final class ScannerSettingsStore: ObservableObject {
    static let shared = ScannerSettingsStore()
    static let scannerGuideURL = "https://github.com/PorkLegoGuy/GTA6Radio/blob/main/docs/WAINK_SCANNER_GUIDE.md"
    static let defaultVisionModel = "gpt-4o-mini"

    nonisolated static func defaultVisionPrompt(isChinese: Bool, currency: ScannerCurrency) -> String {
        let sym = currency.symbol
        let langLabel = isChinese ? "Simplified Chinese" : "concise English"
        return [
            "Inspect whether the main subject clearly shows a real vehicle or scale/die-cast/LEGO car model.",
            "If it does NOT show a vehicle or toy car (e.g. keyboard, desk, charger, person, cup, food, dark/blank screen), return ONLY: {\"v\":0,\"reason\":\"\(isChinese ? "未检测到车辆 · 请将准星对准真车或车模" : "No vehicle detected")\"}",
            "If vehicle/toy car, return ONE-LINE raw JSON (no markdown) with exact schema:",
            "{\"v\":1,\"l\":0,\"mk\":\"OEM_BRAND_UPPERCASE\",\"md\":\"MODEL_UPPERCASE\",\"ch\":\"CHASSIS_OR_SPEC\",\"yr\":\"YYYY-YYYY\",\"sc\":1,\"tr\":1,\"pr\":\"\(sym)280,000\",\"ft\":\"4-8 word feature in \(langLabel)\",\"cl\":\"body style in \(langLabel)\"}",
            "Rules:",
            "- l: 1 if ANY headlight, LED DRL, taillight, lightbar, or brake light is glowing/lit; 0 if all lamps are unlit/dark.",
            "- sc: 0=pre-1998 classic/economy/bike, 1=1998-2017 mainstream, 2=2018+ EV/luxury/sports.",
            "- tr: 0=pre-1998/economy/bike/toy, 1=mainstream, 2=EV/luxury/flagship.",
            "- pr: realistic full-size vehicle price formatted in \(currency.rawValue) with \(sym)."
        ].joined(separator: "\n")
    }

    @Published var offlineModels = OfflineVehicleModels.installed()
    @Published var backendMode: ScannerBackendMode {
        didSet { UserDefaults.standard.set(backendMode.rawValue, forKey: "scanner.backendMode") }
    }

    @Published var customEndpoint: String {
        didSet { UserDefaults.standard.set(customEndpoint, forKey: "scanner.customEndpoint") }
    }

    @Published var workerAuthToken: String {
        didSet { UserDefaults.standard.set(workerAuthToken, forKey: "scanner.workerAuthToken") }
    }

    @Published var visionAPIEndpoint: String {
        didSet { UserDefaults.standard.set(visionAPIEndpoint, forKey: "scanner.visionAPIEndpoint") }
    }

    @Published var visionAPIKey: String {
        didSet { UserDefaults.standard.set(visionAPIKey, forKey: "scanner.visionAPIKey") }
    }

    @Published var visionModelName: String {
        didSet { UserDefaults.standard.set(visionModelName, forKey: "scanner.visionModelName") }
    }

    @Published var visionCustomPrompt: String {
        didSet { UserDefaults.standard.set(visionCustomPrompt, forKey: "scanner.visionCustomPrompt") }
    }

    @Published var discoveredWorkerEndpoint: String {
        didSet { UserDefaults.standard.set(discoveredWorkerEndpoint, forKey: "scanner.discoveredEndpoint") }
    }

    @Published var soundEffectsEnabled: Bool {
        didSet { UserDefaults.standard.set(soundEffectsEnabled, forKey: "scanner.sfxEnabled") }
    }

    @Published var currency: ScannerCurrency {
        didSet { UserDefaults.standard.set(currency.rawValue, forKey: "scanner.currency") }
    }

    @Published var logoStyle: ScannerLogoStyle {
        didSet { UserDefaults.standard.set(logoStyle.rawValue, forKey: "scanner.logoStyle") }
    }

    let deviceIdentifier: String

    private init() {
        let d = UserDefaults.standard
        self.backendMode = ScannerBackendMode(rawValue: d.string(forKey: "scanner.backendMode") ?? "") ?? .worker
        self.customEndpoint = d.string(forKey: "scanner.customEndpoint") ?? ""
        self.workerAuthToken = d.string(forKey: "scanner.workerAuthToken") ?? ""
        self.visionAPIEndpoint = d.string(forKey: "scanner.visionAPIEndpoint") ?? ""
        self.visionAPIKey = d.string(forKey: "scanner.visionAPIKey") ?? ""
        let savedModel = d.string(forKey: "scanner.visionModelName")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.visionModelName = savedModel.isEmpty ? Self.defaultVisionModel : savedModel
        self.visionCustomPrompt = d.string(forKey: "scanner.visionCustomPrompt") ?? ""
        self.discoveredWorkerEndpoint = d.string(forKey: "scanner.discoveredEndpoint") ?? ""
        self.soundEffectsEnabled = d.object(forKey: "scanner.sfxEnabled") as? Bool ?? true
        self.currency = ScannerCurrency(rawValue: d.string(forKey: "scanner.currency") ?? "") ?? .cny
        self.logoStyle = ScannerLogoStyle(rawValue: d.string(forKey: "scanner.logoStyle") ?? "") ?? .realBrand
        if let existingID = d.string(forKey: "scanner.deviceID"), !existingID.isEmpty {
            self.deviceIdentifier = existingID
        } else {
            let newID = UUID().uuidString
            d.set(newID, forKey: "scanner.deviceID")
            self.deviceIdentifier = newID
        }
    }

    nonisolated static func normalizeIdentifyURL(from rawHostOrURL: String) -> String {
        let trimmed = rawHostOrURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "$(VICE_SCANNER_HOST)" else { return "" }
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            let base = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if base.hasSuffix("/identify") {
                return base
            }
            return "\(base)/api/v2/identify"
        }
        let cleanHost = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return "https://\(cleanHost)/api/v2/identify"
    }

    nonisolated static func normalizeVisionChatURL(from rawURL: String) -> String {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let withScheme: String
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            withScheme = trimmed
        } else {
            withScheme = "https://\(trimmed)"
        }
        let clean = withScheme.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let lower = clean.lowercased()
        if lower.hasSuffix("/chat/completions") || lower.contains(":generatecontent") {
            return clean
        }
        if lower.hasSuffix("/v1") || lower.hasSuffix("/v1beta/openai") || lower.hasSuffix("/v4") || lower.hasSuffix("/compatible-mode/v1") {
            return "\(clean)/chat/completions"
        }
        return "\(clean)/v1/chat/completions"
    }

    var bundledSharedEndpoint: String {
        let host = Bundle.main.object(forInfoDictionaryKey: "ViceScannerHost") as? String ?? ""
        return Self.normalizeIdentifyURL(from: host)
    }

    var effectiveWorkerEndpoint: String {
        let custom = Self.normalizeIdentifyURL(from: customEndpoint)
        if !custom.isEmpty { return custom }
        let bundled = bundledSharedEndpoint
        if !bundled.isEmpty { return bundled }
        return Self.normalizeIdentifyURL(from: discoveredWorkerEndpoint)
    }

    var effectiveVisionEndpoint: String {
        Self.normalizeVisionChatURL(from: visionAPIEndpoint)
    }

    var effectiveEndpoint: String {
        switch backendMode {
        case .customVisionAPI: return effectiveVisionEndpoint
        case .worker: return effectiveWorkerEndpoint
        case .offline: return ""
        }
    }

    func resolvedVisionPrompt(isChinese: Bool) -> String {
        let trimmed = visionCustomPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        return Self.defaultVisionPrompt(isChinese: isChinese, currency: currency)
    }

    var isBackendReady: Bool {
        switch backendMode {
        case .offline: return !offlineModels.isEmpty
        case .worker:
            return !effectiveWorkerEndpoint.isEmpty
        case .customVisionAPI:
            return !effectiveVisionEndpoint.isEmpty && !visionModelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
}

@MainActor
final class VehicleScanHistoryStore: ObservableObject {
    static let shared = VehicleScanHistoryStore()

    @Published private(set) var items: [VehicleScanResult] = []
    private let historyURL: URL
    private let imagesDir: URL

    private init() {
        let appSup = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let base = appSup.appendingPathComponent("VehicleScanner", isDirectory: true)
        self.historyURL = base.appendingPathComponent("history.json")
        self.imagesDir = base.appendingPathComponent("Images", isDirectory: true)
        try? FileManager.default.createDirectory(at: imagesDir, withIntermediateDirectories: true)
        load()
    }

    func saveResult(
        _ result: VehicleScanResult,
        fullFrameImage: UIImage? = nil,
        maskImage: UIImage? = nil,
        normalizedBox: CGRect? = nil,
        imageData: Data
    ) {
        let filename = "\(result.id).jpg"
        let imgURL = imagesDir.appendingPathComponent(filename)
        let maskFname: String? = (maskImage != nil) ? "\(result.id)_mask.png" : nil
        let maskURL = maskFname.map { imagesDir.appendingPathComponent($0) }
        let boxValues = normalizedBox.map { [$0.origin.x, $0.origin.y, $0.size.width, $0.size.height] }
        let hasImage = (fullFrameImage != nil) || !imageData.isEmpty

        let stored = VehicleScanResult(
            id: result.id,
            scannedAt: result.scannedAt,
            make: result.make,
            model: result.model,
            chassisCode: result.chassisCode,
            years: result.years,
            accessStatus: result.accessStatus,
            isLockedStatus: result.isLockedStatus,
            securityLevel: result.securityLevel,
            trackerLevel: result.trackerLevel,
            estimatedPrice: result.estimatedPrice,
            distinctiveFeature: result.distinctiveFeature,
            vehicleClass: result.vehicleClass,
            isAIIdentified: result.isAIIdentified,
            imageFilename: hasImage ? filename : nil,
            maskFilename: maskFname,
            normalizedBoxValues: boxValues,
            isFullFrameImage: (fullFrameImage != nil),
            offlineAlternates: result.offlineAlternates
        )
        items.insert(stored, at: 0)
        var overflowURLs: [URL] = []
        if items.count > 40 {
            let overflow = items.dropFirst(40)
            for old in overflow {
                if let fname = old.imageFilename {
                    overflowURLs.append(imagesDir.appendingPathComponent(fname))
                }
                if let mname = old.maskFilename {
                    overflowURLs.append(imagesDir.appendingPathComponent(mname))
                }
            }
            items = Array(items.prefix(40))
        }
        let itemsSnapshot = items
        let targetHistoryURL = historyURL
        Task.detached(priority: .utility) {
            if let fullFrameImage {
                let jpeg = VisionContourExtractor.encodeBoundedJPEG(fullFrameImage, maxDimension: 1280, maxBytes: 1_048_576)
                if !jpeg.isEmpty {
                    try? jpeg.write(to: imgURL, options: [.atomic])
                } else if !imageData.isEmpty {
                    try? imageData.write(to: imgURL, options: [.atomic])
                }
            } else if !imageData.isEmpty {
                try? imageData.write(to: imgURL, options: [.atomic])
            }
            if let maskImage, let maskURL, let png = Self.encodeMaskPNG(maskImage) {
                try? png.write(to: maskURL, options: [.atomic])
            }
            for oldURL in overflowURLs {
                try? FileManager.default.removeItem(at: oldURL)
            }
            if let data = try? JSONEncoder().encode(itemsSnapshot) {
                try? data.write(to: targetHistoryURL, options: [.atomic])
            }
        }
    }

    func imageURL(for item: VehicleScanResult) -> URL? {
        guard let fname = item.imageFilename else { return nil }
        let url = imagesDir.appendingPathComponent(fname)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func maskImageURL(for item: VehicleScanResult) -> URL? {
        guard let fname = item.maskFilename else { return nil }
        let url = imagesDir.appendingPathComponent(fname)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private nonisolated static func encodeMaskPNG(_ mask: UIImage, maxDim: CGFloat = 640) -> Data? {
        let pxW = max(1, mask.size.width * mask.scale)
        let pxH = max(1, mask.size.height * mask.scale)
        let longest = max(pxW, pxH)
        let ratio = longest > maxDim ? (maxDim / longest) : 1.0
        let target = CGSize(width: max(1, (pxW * ratio).rounded()), height: max(1, (pxH * ratio).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        let resized = renderer.image { _ in
            mask.draw(in: CGRect(origin: .zero, size: target))
        }
        return resized.pngData()
    }

    func clearAll() {
        var urlsToDelete: [URL] = []
        for item in items {
            if let fname = item.imageFilename {
                urlsToDelete.append(imagesDir.appendingPathComponent(fname))
            }
            if let mname = item.maskFilename {
                urlsToDelete.append(imagesDir.appendingPathComponent(mname))
            }
        }
        items = []
        let targetHistoryURL = historyURL
        Task.detached(priority: .utility) {
            for u in urlsToDelete {
                try? FileManager.default.removeItem(at: u)
            }
            if let data = try? JSONEncoder().encode([VehicleScanResult]()) {
                try? data.write(to: targetHistoryURL, options: [.atomic])
            }
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: historyURL),
              let decoded = try? JSONDecoder().decode([VehicleScanResult].self, from: data) else {
            return
        }
        items = decoded
    }
}
