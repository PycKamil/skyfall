import Foundation

/// What is left of the bar while nothing goes on.
enum IdleBar: String, CaseIterable {
    /// The small round icon.
    case icon
    /// Nothing; the menu bar extra stays.
    case hidden
    /// The whole bar, as long as Skyfall listens or may act in every app.
    case open

    static let defaultsKey = "skyfall.idleBar"

    static func saved(in defaults: UserDefaults = .standard) -> IdleBar {
        defaults.string(forKey: defaultsKey).flatMap(Self.init) ?? .icon
    }

    func save(in defaults: UserDefaults = .standard) { defaults.set(rawValue, forKey: Self.defaultsKey) }

    var title: String {
        switch self {
        case .icon: "Small icon"
        case .hidden: "Hidden"
        case .open: "Whole bar"
        }
    }

    var detail: String {
        switch self {
        case .icon: "The bar opens when you speak or type."
        case .hidden: "The bar appears when you speak or type."
        case .open: "Open while Skyfall listens or may use all apps."
        }
    }
}
