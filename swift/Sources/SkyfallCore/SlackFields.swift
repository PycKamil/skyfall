import Foundation

/// Search, a channel picker, a conversation and a thread can all be in
/// the same Slack window. Tree order cannot tell which one to type in.
package enum SlackFields {
    package static let chooseChat = "Which chat should I type in? Open it and repeat the request."
    package static let openSearch = "Open the search box in Slack and repeat the request."

    package static func applies(to app: FrontAppInfo?) -> Bool {
        app?.bundleId?.lowercased() == "com.tinyspeck.slackmacgap" || app?.name.lowercased() == "slack"
    }

    private static func isComposer(_ field: Element) -> Bool {
        field.role == "AXTextArea" && words(field.label).first == "message" && !isSecretField(field.label)
    }

    private static func isSearch(_ field: Element) -> Bool {
        // “Message #search” is still a composer.
        field.role != "AXTextArea" && (field.role == "AXSearchField" || isSearchField(field))
            && !isSecretField(field.label)
    }

    package static func search(in elements: [Element]) -> Element? {
        let fields = elements.filter { $0.enabled && isTextField($0.role) && isSearch($0) }
        return fields.count == 1 ? fields[0] : nil
    }

    /// A plain "type" could also mean an open editor. Only an explicit
    /// chat request can rule that editor out.
    package static func composer(in elements: [Element], explicit: Bool = false) -> Element? {
        var found: Element?
        for field in elements where field.enabled && isTextField(field.role) {
            if isComposer(field) {
                guard found == nil else { return nil }
                found = field
            } else if !explicit, !isSearch(field), plainText(field.label) != "channel or user name" {
                return nil
            }
        }
        return found
    }

    /// A thread may have opened next to the draft, or a different
    /// conversation may have taken its place.
    package static func stillMatches(_ target: Element, in elements: [Element]) -> Bool {
        let current: Element?
        if isComposer(target) {
            current = composer(in: elements, explicit: true)
        } else if isSearch(target) {
            current = search(in: elements)
        } else {
            return true
        }
        guard let current, current.role == target.role, current.label == target.label,
            current.dialog == target.dialog else { return false }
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
