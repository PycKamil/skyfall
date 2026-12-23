import Foundation

public enum UILanguage: String, CaseIterable, Sendable, Equatable {
    case english = "en"
    case simplifiedChinese = "zh-Hans"

    public var locale: Locale {
        Locale(identifier: rawValue)
    }

    public var localeLanguage: Locale.Language {
        Locale.Language(identifier: rawValue)
    }

    public static func parse(_ raw: String) -> UILanguage? {
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch normalized {
        case "en", "en-us", "en-gb", "english":
            return .english
        case "zh-hans", "zh_hans", "zh-cn", "zh_cn", "zh-sg", "zh_sg":
            return .simplifiedChinese
        default:
            return nil
        }
    }
}

public enum UILanguagePreference: String, CaseIterable, Sendable, Equatable {
    case system = "system"
    case simplifiedChinese = "zh-Hans"
    case english = "en"

    public static let defaultsKey = "skyfall.interfaceLanguage"

    public static func load(from defaults: UserDefaults = .standard) -> UILanguagePreference {
        guard let raw = defaults.string(forKey: defaultsKey),
              let pref = UILanguagePreference(rawValue: raw)
        else {
            return .system
        }
        return pref
    }

    public func save(to defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.defaultsKey)
    }

    public var explicitLanguage: UILanguage? {
        switch self {
        case .system: return nil
        case .simplifiedChinese: return .simplifiedChinese
        case .english: return .english
        }
    }
}
