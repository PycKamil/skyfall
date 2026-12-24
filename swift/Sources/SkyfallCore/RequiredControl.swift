import Foundation

/// These words translate only for a rule that found its control. In particular,
/// a search box is not a request to open a URL or to press Return.
struct ControlWords: Sendable {
    let commands: CommandWords
    let whichButton: String
    let whichField: String
}

public enum RequiredControl: Sendable {
    case button(String)
    case textField(inBrowser: Bool)
    case searchField
    case namedField(String)

    /// A button or field picked by another rule or the model, in any language.
    /// Pointed controls, menu commands and row-specific targets have their own checks.
    public static func confirmed(_ action: PlannedAction) -> RequiredControl? {
        guard let target = action.targetElement, !target.isPointed, !target.label.isEmpty,
            target.menu == nil, target.context == nil, target.on == nil
        else { return nil }
        switch action {
        case .click where target.role == "AXButton": return .button(normalizeLabel(target.label))
        case .type where isTextField(target.role): return .namedField(normalizeLabel(target.label))
        default: return nil
        }
    }

    private func matches(_ element: Element) -> Bool {
        guard element.enabled, element.menu == nil, element.on == nil, element.width > 0, element.height > 0
        else { return false }
        switch self {
        case .button(let name):
            return element.role == "AXButton" && normalizeLabel(element.label) == name
        case .textField:
            return (isTextField(element.role) || element.role == SECURE_TEXT_ROLE || element.role == "AXComboBox")
                && !ADDRESS_BAR_LABELS.contains(plainText(element.label))
        case .namedField(let name):
            return isTextField(element.role) && normalizeLabel(element.label) == name
        case .searchField:
            return searchFieldTarget([element]) != nil
        }
    }

    private func eligible(_ element: Element) -> Bool {
        if case .button = self { return true }
        guard isTextField(element.role), !element.label.isEmpty, !isSecretField(element.label) else { return false }
        let info = field(of: element)
        if info.secure { return false }
        if case .namedField = self { return true }
        guard Set(words(element.label)).isDisjoint(with: ["address", "adresse", "url", "otp", "pin", "cvv", "cvc"])
        else { return false }
        if case .textField(inBrowser: false) = self { return true }
        return element.ref == nil || info.inPage
    }

    fileprivate func candidates(in elements: [Element]) -> [Element] { elements.filter(matches) }

    fileprivate func action(on target: Element, payload: String) -> PlannedAction? {
        guard eligible(target) else { return nil }
        if case .button = self { return .click(element: target, x: target.center.x, y: target.center.y) }
        return .type(text: payload, into: target)
    }

    /// Check the whole choice again. Merely finding the old element would
    /// miss a second eligible control that appeared while Confirm was up.
    public func recheck(_ target: Element, in elements: [Element]) -> Element? {
        let choices = candidates(in: elements)
        guard choices.count == 1, let current = choices.first, eligible(current),
            target.label == current.label, target.dialog == current.dialog,
            case .found = relocateExactly(target, in: [current])
        else { return nil }
        return current
    }
}

func controlPlan(_ args: ActArgs, elements: [Element], frontApp: FrontAppInfo?, keymap: Keymap?) -> InstantPlan? {
    let task = withoutPoliteOpening(args.task)
    for language in Language.all {
        guard let controls = language.controlCommands, let command = controls.commands.english(for: task) else { continue }
        let control: RequiredControl
        let payload: String
        let question: String
        if command.hasPrefix("click the button ") {
            payload = withoutPoliteEnding(String(command.dropFirst("click the button ".count)))
            control = .button(normalizeLabel(payload))
            question = controls.whichButton
        } else {
            guard let frontApp, !isTerminalApp(frontApp.name, bundleId: frontApp.bundleId),
                !runsCode(name: frontApp.name, bundleId: frontApp.bundleId)
            else { return nil }
            let browser = frontApp.bundleId.map { keymap?.browsers.contains($0) == true } ?? false
            if command.hasPrefix("search for "), browser {
                control = .searchField
                payload = String(command.dropFirst("search for ".count))
            } else if command.hasPrefix("type ") {
                control = .textField(inBrowser: browser)
                payload = String(command.dropFirst("type ".count))
            } else {
                return nil
            }
            guard payload.first?.isWhitespace == false, !payload.hasSuffix("?") else { return nil }
            question = controls.whichField
        }
        guard !payload.isEmpty, payload.count <= 256,
            payload.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil
        else { return nil }
        let choices = control.candidates(in: elements + args.overflow)
        guard let target = choices.first else { return nil }
        guard choices.count == 1, let action = control.action(on: target, payload: payload) else {
            return InstantPlan(steps: [.ask(question: question)], continues: false, note: nil, questionIsFinal: true)
        }
        return InstantPlan(steps: [action], continues: false, note: nil, requiredControl: control)
    }
    return nil
}
