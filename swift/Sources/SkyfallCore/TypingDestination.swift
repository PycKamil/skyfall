import Foundation

/// Resolve the destination separately from the text. A draft can contain
/// "search", and a channel can be called #search.
package enum TypingDestination: Sendable {
    case text, message, search

    package var question: String {
        switch self {
        case .text: "Which field should I type in? Please name it."
        case .message: "Which chat should I type in? Open it and repeat the request."
        case .search: "Open the search box and repeat the request."
        }
    }

    /// Use only the instruction that supplied this payload. A later
    /// "click Search" is a different step.
    package static func intent(in part: String, payload: String) -> Self {
        let instruction = part.replacingOccurrences(of: payload, with: " ")
        let terms = Set(words(instruction))
        if !terms.isDisjoint(with: ["search", "find"]) || plainText(instruction).contains("look up") {
            return .search
        }
        if !terms.isDisjoint(with: ["chat", "message", "reply"]) { return .message }
        return .text
    }

    private static func isMessage(_ field: Element) -> Bool {
        guard field.role == "AXTextField" || field.role == "AXTextArea",
            field.subrole != "AXSearchField" else { return false }
        // Keep the channel marker. Normalizing it away makes
        // "Message #search" indistinguishable from "Message search".
        let raw = field.label.lowercased()
        if raw.hasPrefix("message #") || raw.hasPrefix("message @") { return true }
        let label = plainText(raw)
        if label.hasPrefix("message ") {
            return !isSearchField(field) && (label.hasPrefix("message to ") || field.role == "AXTextArea")
        }
        return label == "imessage" || label == "message" || label == "reply" || label.hasPrefix("reply to ")
            || ["type a message", "write a message", "send a message", "write a reply",
                "type a reply", "chat input", "chat message"].contains(label)
    }

    /// A generic typing request can use one ordinary editor, even with
    /// a toolbar search or a font-size combo box alongside it.
    package func target(in elements: [Element]) -> Element? {
        let fields = elements.filter { $0.enabled && isTextField($0.role) }
        let candidates: [Element]
        switch self {
        case .search:
            candidates = fields.filter { isSearchField($0) && !Self.isMessage($0) }
        case .message:
            candidates = fields.filter(Self.isMessage)
        case .text:
            let editors = fields.filter {
                $0.role != "AXComboBox" && !isAddressBarLabel($0.label)
                    && plainText($0.label) != "channel or user name"
                    && (Self.isMessage($0) || !isSearchField($0))
            }
            // A bare "type" can use a lone search box. A picker or a
            // disabled editor still signals another possible destination.
            if editors.isEmpty {
                let page = elements.filter { isTextField($0.role) && !isAddressBarLabel($0.label) }
                candidates = page.count == 1 ? page.filter(isSearchField) : []
            } else {
                candidates = editors
            }
        }
        guard candidates.count == 1, var field = candidates.first,
            !isSecureField(role: field.role, subrole: field.subrole), !isSecretField(field.label)
        else { return nil }
        field.typingDestination = self
        return field
    }

    /// An inferred choice must still be unique. A field chosen by name
    /// must still identify just that field, even if a dialog appeared.
    package static func stillMatches(_ target: Element, in elements: [Element]) -> Bool {
        let current: Element?
        if let destination = target.typingDestination {
            current = destination.target(in: elements)
        } else {
            let matches = elements.filter { $0.role == target.role && $0.label == target.label }
            current = matches.count == 1 ? matches.first : nil
        }
        guard let current, current.enabled, current.role == target.role, current.label == target.label,
            current.subrole == target.subrole, current.dialog == target.dialog,
            !isSecureField(role: current.role, subrole: current.subrole), !isSecretField(current.label)
        else { return false }
        guard let ref = target.ref else { return true }
        return current.ref?.isSame(as: ref) == true
    }

    /// Look for the instruction before removing quotes. In
    /// 'type "in the chat tomorrow"' every word belongs to the draft.
    static func draftBody(_ task: String) -> String? {
        let request = withoutPoliteOpening(task)
        let lower = request.lowercased()
        for prefix in [
            "type in the chat box", "type in the chat field", "type in the chat",
            "draft a message saying", "draft a message that says",
        ] where lower == prefix || lower.hasPrefix(prefix + " ") {
            return String(request.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }
}
