import Combine
import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
    case zhHans = "zh-Hans"
    case en = "en"
    case system = "system"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .zhHans: return "简体中文"
        case .en: return "English"
        case .system: return "跟随系统 / System"
        }
    }
}

@MainActor
final class LocalizationManager: ObservableObject {
    static let shared = LocalizationManager()
    nonisolated static let languageKey = "gta6.appLanguage"

    @Published var language: AppLanguage {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: Self.languageKey)
            NotificationCenter.default.post(name: .gta6RadioStateDidChange, object: nil)
        }
    }

    private init() {
        let saved = UserDefaults.standard.string(forKey: Self.languageKey)
        self.language = saved.flatMap(AppLanguage.init(rawValue:)) ?? .zhHans
    }

    var isChinese: Bool {
        Self.resolveIsChinese(for: language)
    }

    nonisolated static func currentIsChinese() -> Bool {
        let raw = UserDefaults.standard.string(forKey: languageKey)
        let lang = raw.flatMap(AppLanguage.init(rawValue:)) ?? .zhHans
        return resolveIsChinese(for: lang)
    }

    nonisolated static func t(_ zh: String, _ en: String) -> String {
        currentIsChinese() ? zh : en
    }

    private nonisolated static func resolveIsChinese(for lang: AppLanguage) -> Bool {
        switch lang {
        case .zhHans:
            return true
        case .en:
            return false
        case .system:
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? "zh-hans"
            return preferred.hasPrefix("zh")
        }
    }
}
