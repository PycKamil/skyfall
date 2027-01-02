import AppKit
import Carbon.HIToolbox
import SkyfallL10n

/// The shortcut that opens the text field from any app. While it is set, no
/// other app gets that key, so it can be changed or turned off.
enum TypeShortcut: Hashable {
    case custom(code: UInt16, flags: UInt, key: String)

    static let presets: [String: Self] = [
        "controlSpace": .controlSpace, "controlShiftSpace": .controlShiftSpace,
        "commandShiftSpace": .commandShiftSpace, "off": .off,
    ]
    static let allCases: [Self] = [.controlSpace, .controlShiftSpace, .commandShiftSpace, .off]
    case controlSpace, controlShiftSpace, commandShiftSpace, off

    static let defaultsKey = "skyfall.typeShortcut"

    static func saved(in defaults: UserDefaults = .standard) -> TypeShortcut {
        if let name = defaults.string(forKey: defaultsKey) { return presets[name] ?? .controlSpace }
        guard let value = defaults.dictionary(forKey: defaultsKey),
              let code = value["code"] as? UInt16, let flags = value["flags"] as? UInt,
              let key = value["key"] as? String else { return .controlSpace }
        return recorded(code: code, flags: .init(rawValue: flags), key: key) ?? .controlSpace
    }

    func save(in defaults: UserDefaults = .standard) {
        if case let .custom(code, flags, key) = self {
            defaults.set(["code": code, "flags": flags, "key": key] as [String: Any],
                         forKey: Self.defaultsKey)
        } else {
            defaults.set(Self.presets.first { $0.value == self }?.key, forKey: Self.defaultsKey)
        }
    }

    /// A shortcut that takes nothing people need in other apps. ⌘C or ⌃C alone
    /// would be gone everywhere, and ⌥ or ⌥⇧ with a letter types characters.
    static func recorded(code: UInt16, flags: NSEvent.ModifierFlags, key: String) -> Self? {
        let modifiers = flags.intersection([.command, .option, .control, .shift])
        guard !modifiers.isDisjoint(with: [.command, .control]) else { return nil }
        if code == kVK_Space {
            return allCases.first { $0.menuModifiers == modifiers }
                ?? .custom(code: code, flags: modifiers.rawValue, key: " ")
        }
        guard modifiers.rawValue.nonzeroBitCount >= 2,
              code < 128, code != kVK_Escape, key.count == 1,
              key.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0)
                  && !CharacterSet.whitespacesAndNewlines.contains($0)
                  && !(0xF700...0xF8FF).contains($0.value) }) else { return nil }
        return .custom(code: code, flags: modifiers.rawValue, key: key)
    }

    @MainActor static func record(l10n: L10n) -> Self? {
        let alert = NSAlert()
        alert.messageText = l10n.string("shortcuts.record", table: .settings)
        alert.informativeText = l10n.string("shortcuts.instructions", table: .settings)
        alert.addButton(withTitle: l10n.string("cancel", table: .settings))
        var result: Self?
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.window === alert.window else { return event }
            if event.keyCode == kVK_Escape {
                NSApp.abortModal()
            } else if !event.isARepeat, let key = event.characters(byApplyingModifiers: []),
                      let shortcut = recorded(code: event.keyCode, flags: event.modifierFlags, key: key) {
                result = shortcut
                NSApp.stopModal()
            } else {
                NSSound.beep()
            }
            return nil
        }
        defer { if let monitor { NSEvent.removeMonitor(monitor) } }
        alert.runModal()
        return result
    }

    var menuKey: String {
        switch self {
        case let .custom(_, _, key): key
        case .off: ""
        default: " "
        }
    }

    var title: String { title(l10n: .english) }

    func title(l10n: L10n) -> String {
        switch self {
        case let .custom(_, _, key):
            (menuModifiers.contains(.control) ? "⌃" : "") + (menuModifiers.contains(.option) ? "⌥" : "")
                + (menuModifiers.contains(.shift) ? "⇧" : "") + (menuModifiers.contains(.command) ? "⌘" : "")
                + (key == " " ? l10n.string("shortcuts.space", table: .settings) : key.uppercased())
        case .controlSpace: l10n.string("shortcuts.control", table: .settings)
        case .controlShiftSpace: l10n.string("shortcuts.controlShift", table: .settings)
        case .commandShiftSpace: l10n.string("shortcuts.commandShift", table: .settings)
        case .off: l10n.string("off", table: .settings)
        }
    }

    var menuModifiers: NSEvent.ModifierFlags {
        switch self {
        case let .custom(_, flags, _): .init(rawValue: flags)
        case .controlSpace: .control
        case .controlShiftSpace: [.control, .shift]
        case .commandShiftSpace: [.command, .shift]
        case .off: []
        }
    }

    @MainActor func hotKey(
        l10n: L10n = .english, released: (() -> Void)? = nil, _ pressed: @escaping () -> Void
    ) -> GlobalHotKey? {
        guard self != .off else { return nil }
        var code = UInt32(kVK_Space)
        if case let .custom(keyCode, _, _) = self { code = UInt32(keyCode) }
        var modifiers = 0
        if menuModifiers.contains(.control) { modifiers |= controlKey }
        if menuModifiers.contains(.option) { modifiers |= optionKey }
        if menuModifiers.contains(.command) { modifiers |= cmdKey }
        if menuModifiers.contains(.shift) { modifiers |= shiftKey }
        return GlobalHotKey(
            keyCode: code, modifiers: UInt32(modifiers),
            l10n: l10n, released: released, pressed: pressed
        )
    }
}

/// A shortcut that works in every app. The system hands it over as a hot key:
/// it needs no permission, and the app in front does not get the keystroke.
@MainActor
final class GlobalHotKey {
    private static let signature: OSType = 0x534B_5946 // 'SKYF'
    private static var lastId: UInt32 = 0

    let id: EventHotKeyID
    private let pressed: () -> Void
    private let released: (() -> Void)?
    // Written once in init and read in deinit.
    nonisolated(unsafe) private var hotKey: EventHotKeyRef?
    nonisolated(unsafe) private var handler: EventHandlerRef?

    /// nil when the system refuses the shortcut.
    init?(
        keyCode: UInt32, modifiers: UInt32, l10n: L10n = .english,
        released: (() -> Void)? = nil, pressed: @escaping () -> Void
    ) {
        Self.lastId += 1
        id = EventHotKeyID(signature: Self.signature, id: Self.lastId)
        self.pressed = pressed
        self.released = released
        var types = [EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)
        )]
        if released != nil {
            types.append(EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)
            ))
        }
        let installed = types.withUnsafeBufferPointer { eventTypes in
            InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                var id = EventHotKeyID()
                let status = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                    nil, MemoryLayout<EventHotKeyID>.size, nil, &id
                )
                guard status == noErr else { return status }
                let (signature, number) = (id.signature, id.id)
                let owner = Unmanaged<GlobalHotKey>.fromOpaque(context).takeUnretainedValue()
                // The application's events arrive on the main thread.
                return MainActor.assumeIsolated {
                    guard signature == owner.id.signature, number == owner.id.id else {
                        return OSStatus(eventNotHandledErr)
                    }
                    if GetEventKind(event) == UInt32(kEventHotKeyReleased) {
                        owner.released?()
                    } else {
                        owner.pressed()
                    }
                    return noErr
                }
            }, eventTypes.count, eventTypes.baseAddress,
            Unmanaged.passUnretained(self).toOpaque(), &handler
            )
        }
        guard installed == noErr,
            RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &hotKey) == noErr
        else {
            NSLog("%@", l10n.string("shortcuts.unavailable", table: .settings))
            return nil
        }
    }

    /// Option-Space starts and stops the voice stream without sending either
    /// key to the app in front.
    static func holdToTalk(
        l10n: L10n = .english, released: @escaping () -> Void, pressed: @escaping () -> Void
    ) -> GlobalHotKey? {
        GlobalHotKey(
            keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey),
            l10n: l10n, released: released, pressed: pressed
        )
    }

    deinit {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
    }
}
