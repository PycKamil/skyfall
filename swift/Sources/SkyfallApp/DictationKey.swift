import AppKit
import Carbon.HIToolbox
import SkyfallL10n

/// A modifier that can be a key of its own. Alone it types nothing, so no app misses it.
enum DictationModifier: String, CaseIterable {
    case rightOption, leftOption, rightCommand, leftCommand, rightControl, leftControl, rightShift, leftShift, function

    init?(keyCode: UInt16) {
        guard let found = Self.allCases.first(where: { $0.keyCode == keyCode }) else { return nil }
        self = found
    }

    var keyCode: UInt16 {
        switch self {
        case .rightOption: 61
        case .leftOption: 58
        case .rightCommand: 54
        case .leftCommand: 55
        case .rightControl: 62
        case .leftControl: 59
        case .rightShift: 60
        case .leftShift: 56
        case .function: 63
        }
    }

    /// The bit that says this very key is down, not the one on the other side.
    private var mask: UInt {
        switch self {
        case .rightOption: 0x40
        case .leftOption: 0x20
        case .rightCommand: 0x10
        case .leftCommand: 0x8
        case .rightControl: 0x2000
        case .leftControl: 0x1
        case .rightShift: 0x4
        case .leftShift: 0x2
        case .function: NSEvent.ModifierFlags.function.rawValue
        }
    }

    private var flag: NSEvent.ModifierFlags {
        switch self {
        case .rightOption, .leftOption: .option
        case .rightCommand, .leftCommand: .command
        case .rightControl, .leftControl: .control
        case .rightShift, .leftShift: .shift
        case .function: .function
        }
    }

    func isDown(_ flags: NSEvent.ModifierFlags) -> Bool { flags.rawValue & mask != 0 }

    /// No other kind of modifier is down.
    func isAlone(_ flags: NSEvent.ModifierFlags) -> Bool {
        flags.intersection([.command, .control, .option, .shift, .function]).subtracting(flag).isEmpty
    }
}

/// The key the person chose: a modifier alone, or a shortcut.
enum DictationKey: Hashable, RawRepresentable {
    case off
    case modifier(DictationModifier)
    case shortcut(code: UInt16, flags: UInt, name: String)

    static let defaultsKey = "skyfall.dictationKey"
    static let pasteDefaultsKey = "skyfall.pasteDictationKey"

    static func saved(_ key: String = defaultsKey, in defaults: UserDefaults = .standard) -> DictationKey {
        defaults.string(forKey: key).flatMap(Self.init) ?? .off
    }

    init?(rawValue: String) {
        let parts = rawValue.split(separator: " ", maxSplits: 2).map(String.init)
        if rawValue == "off" {
            self = .off
        } else if let modifier = DictationModifier(rawValue: rawValue) {
            self = .modifier(modifier)
        } else if parts.count == 3, let code = UInt16(parts[0]), let flags = UInt(parts[1]) {
            self = .shortcut(code: code, flags: flags, name: parts[2])
        } else {
            return nil
        }
    }

    var rawValue: String {
        switch self {
        case .off: "off"
        case .modifier(let modifier): modifier.rawValue
        case .shortcut(let code, let flags, let name): "\(code) \(flags) \(name)"
        }
    }

    /// A shortcut that takes nothing people need: an F key, or two modifiers and
    /// a key. With one, ⌘C or ⌃C would be gone in every app.
    static func shortcut(keyCode: UInt16, flags: NSEvent.ModifierFlags, characters: String?) -> DictationKey? {
        let modifiers = flags.intersection([.command, .control, .option, .shift])
        let isFunctionKey = functionKeys.contains(Int(keyCode))
        guard isFunctionKey || modifiers.rawValue.nonzeroBitCount >= 2,
            let name = names[Int(keyCode)] ?? characters.flatMap(printable)
        else { return nil }
        return .shortcut(code: keyCode, flags: modifiers.rawValue, name: name)
    }

    private static func printable(_ text: String) -> String? {
        guard text.count == 1, let scalar = text.unicodeScalars.first, scalar.properties.generalCategory != .control,
            scalar.properties.generalCategory != .privateUse, !scalar.properties.isWhitespace
        else { return nil }
        return text.uppercased()
    }

    private static let functionKeys = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ]
    private static let names: [Int: String] = Dictionary(
        uniqueKeysWithValues: functionKeys.enumerated().map { ($1, "F\($0 + 1)") }
    ).merging([
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
    ]) { $1 }

    func title(l10n: L10n) -> String {
        switch self {
        case .off: l10n.string("dictation.key.off", table: .settings)
        case .modifier(let modifier): l10n.string("dictation.key." + modifier.rawValue, table: .settings)
        case .shortcut(_, let flags, let name): Self.symbols(.init(rawValue: flags)) + name
        }
    }

    private static func symbols(_ flags: NSEvent.ModifierFlags) -> String {
        [(NSEvent.ModifierFlags.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
            .filter { flags.contains($0.0) }.map(\.1).joined()
    }

    /// Nil for a modifier, which `DictationKeyWatcher` sees, and when the
    /// shortcut is taken.
    @MainActor func hotKey(
        l10n: L10n = .english, released: (() -> Void)? = nil, pressed: @escaping () -> Void
    ) -> GlobalHotKey? {
        guard case .shortcut(let code, let raw, _) = self else { return nil }
        let flags = NSEvent.ModifierFlags(rawValue: raw)
        let modifiers = [(NSEvent.ModifierFlags.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey)]
            .filter { flags.contains($0.0) }.reduce(0) { $0 | $1.1 }
        return GlobalHotKey(
            keyCode: UInt32(code), modifiers: UInt32(modifiers), l10n: l10n, released: released, pressed: pressed
        )
    }
}

/// Tells a held modifier from a shortcut: any other key while it is down means
/// that the person is typing, not dictating.
struct DictationKeyWatcher {
    enum Edge { case pressed, released, cancelled }

    let key: DictationKey
    private var isHeld = false

    init(_ key: DictationKey) { self.key = key }

    mutating func note(isKeyDown: Bool, keyCode: UInt16, flags: NSEvent.ModifierFlags) -> Edge? {
        guard case .modifier(let own) = key else { return nil }
        guard !isKeyDown, keyCode == own.keyCode else {
            defer { isHeld = false }
            return isHeld ? .cancelled : nil
        }
        if !own.isDown(flags) {
            defer { isHeld = false }
            return isHeld ? .released : nil
        }
        guard !isHeld, own.isAlone(flags) else { return nil }
        isHeld = true
        return .pressed
    }

    /// ⌘-click and the like. Without the key held a click is nothing to it.
    mutating func noteClick() -> Edge? {
        defer { isHeld = false }
        return isHeld ? .cancelled : nil
    }
}

/// What the person presses while a key is recorded. A modifier counts when it
/// comes up again and nothing else was pressed: until then it may be the
/// beginning of a shortcut.
struct DictationKeyRecording {
    enum Result: Equatable { case recorded(DictationKey), refused, cancelled }

    let allowsModifier: Bool
    private var alone: DictationModifier?

    init(allowsModifier: Bool) { self.allowsModifier = allowsModifier }

    mutating func note(isKeyDown: Bool, keyCode: UInt16, flags: NSEvent.ModifierFlags, characters: String? = nil) -> Result? {
        guard !isKeyDown else {
            alone = nil
            if keyCode == UInt16(kVK_Escape) { return .cancelled }
            return DictationKey.shortcut(keyCode: keyCode, flags: flags, characters: characters).map { .recorded($0) } ?? .refused
        }
        guard let modifier = DictationModifier(keyCode: keyCode) else { return nil }
        if modifier.isDown(flags) {
            alone = modifier.isAlone(flags) ? modifier : nil
            return nil
        }
        guard alone == modifier else { return nil }
        alone = nil
        return allowsModifier ? .recorded(.modifier(modifier)) : .refused
    }
}
