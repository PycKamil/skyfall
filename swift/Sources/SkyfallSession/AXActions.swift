import AppKit
import ApplicationServices
import Foundation
import SkyfallCore

// ---------------------------------------------------------------------------
// AX actions: press and insert through Accessibility before posting CGEvents
//
// A button or link that exposes AXPress can be activated without moving the
// pointer. Text fields can take AXSelectedText. CGEvents remain the fallback.
// ---------------------------------------------------------------------------

public enum AXActions {
    public static let messagingTimeout: Float = axMessagingTimeout

    /// Press a walked element. The element itself is addressed, so the cost
    /// does not depend on the size of the app.
    public static func press(_ element: Element, pid: pid_t) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        guard let ref = element.ref else {
            return press(
                at: CGPoint(x: element.center.x, y: element.center.y), pid: pid, label: element.label
            )
        }
        return press(ref.element)
    }

    /// Choose a command of a closed menu. There is no click to fall back on.
    public static func choose(_ command: Element) -> Bool {
        guard AXIsProcessTrusted(), let ref = command.ref else { return false }
        return press(ref.element)
    }

    /// Press the element under `point` whose label matches, when it supports
    /// AXPress (a vision target has no walked element).
    public static func press(at point: CGPoint, pid: pid_t, label: String?) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        guard let hit = element(at: point, pid: pid, label: label) else { return false }
        return press(hit)
    }

    private static func press(_ element: AXUIElement) -> Bool {
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        var actions: CFArray?
        guard AXUIElementCopyActionNames(element, &actions) == .success,
            let names = actions as? [String], names.contains(kAXPressAction as String)
        else { return false }
        switch AXUIElementPerformAction(element, kAXPressAction as CFString) {
        case .success:
            return true
        case .cannotComplete:
            // The press was delivered but the app did not answer in time -
            // typically a button that opens a modal dialog. Clicking as well
            // would press it twice.
            return true
        default:
            return false
        }
    }

    /// Only the verified AX element can receive this action. Never send
    /// keystrokes to the focus or a click at the old coordinates.
    static func performRequiredControl(_ action: PlannedAction, pid: pid_t) -> Bool {
        guard pid > 0, let target = action.targetElement, let ref = target.ref, AXIsProcessTrusted() else { return false }
        var owner: pid_t = 0
        guard AXUIElementGetPid(ref.element, &owner) == .success, owner == pid else { return false }
        switch action {
        case .click:
            return press(ref.element)
        case .type(let text, _):
            guard !isDeniedTypedText(text) else { return false }
            return insert(text, into: ref.element, requiredRole: target.role)
        default:
            return false
        }
    }

    /// Focus `field` and insert `text` through AXSelectedText, falling back to
    /// AXValue only on a non-secure field that is confirmed empty or has its
    /// entire value selected.
    public static func insert(_ text: String, into field: Element, pid: pid_t) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let found = field.ref?.element ?? element(
            at: CGPoint(x: field.center.x, y: field.center.y), pid: pid, label: field.label
        )
        guard let hit = found else { return false }
        return insert(text, into: hit)
    }

    private static func insert(_ text: String, into hit: AXUIElement, requiredRole: String? = nil) -> Bool {
        AXUIElementSetMessagingTimeout(hit, messagingTimeout)
        let role = string(hit, kAXRoleAttribute as String) ?? ""
        let subrole = string(hit, kAXSubroleAttribute as String)
        let secure = isSecureField(role: role, subrole: subrole)
        if let requiredRole, role != requiredRole || !isTextField(role) || secure { return false }
        let wasFocused = isTrue(hit, kAXFocusedAttribute as String)
        _ = AXUIElementSetAttributeValue(hit, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        // Safari selects all of a page's field when it gets the focus. Nobody
        // chose that text, so it must not be replaced: go to its end instead.
        // Native fields, such as an address bar, are meant to be replaced.
        if !secure, !wasFocused, string(hit, kAXSelectedTextAttribute as String)?.isEmpty == false,
            isInWebPage(hit), let value = string(hit, kAXValueAttribute as String) {
            _ = select(CFRange(location: value.utf16.count, length: 0), in: hit)
        }
        let before = string(hit, kAXValueAttribute as String)
        let beforeSelected = secure ? nil : string(hit, kAXSelectedTextAttribute as String)
        let inserted = AXUIElementSetAttributeValue(
            hit, kAXSelectedTextAttribute as CFString, text as CFTypeRef
        ) == .success
        // Web fields (Safari) and NSSecureTextField can report .success for
        // AXSelectedText without changing the field. Trust the write only when
        // the readback shows a change (or the field cannot be read at all);
        // otherwise let the caller click and post keystrokes.
        if inserted, landed(text, in: hit, secure: secure, before: before, beforeSelected: beforeSelected) {
            return true
        }
        guard canOverwriteWithAXValue(secure: secure, before: before, beforeSelected: beforeSelected) else {
            return false
        }
        let set = AXUIElementSetAttributeValue(hit, kAXValueAttribute as CFString, text as CFTypeRef) == .success
        return set && landed(text, in: hit, secure: false, before: before, beforeSelected: beforeSelected)
    }

    /// Setting AXValue replaces the entire field, so it is only safe as an
    /// insertion fallback on a non-secure field that is confirmed empty or has
    /// its entire value selected.
    static func canOverwriteWithAXValue(secure: Bool, before: String?, beforeSelected: String?) -> Bool {
        !secure && (before == "" || (before != nil && beforeSelected == before))
    }

    /// Whether an AX insertion of `text` took effect given the field's readable
    /// value (and selection for non-secure fields) before and after the write.
    static func insertionLanded(
        text: String,
        secure: Bool,
        before: String?,
        beforeSelected: String? = nil,
        after: String?,
        afterSelected: String? = nil
    ) -> Bool {
        if text.isEmpty { return true }
        guard let after else { return true }
        if secure {
            guard let before else { return true }
            return after != before
        }
        guard after.contains(text) else { return false }
        guard let before else { return true }
        if after != before { return true }
        // Replacing a selection identical to `text` leaves AXValue unchanged
        // while collapsing the selection to empty.
        return beforeSelected == text && afterSelected?.isEmpty == true
    }

    /// True when `field` has the focus and some of its text is selected.
    static func hasSelection(_ field: Element, pid: pid_t) -> Bool {
        guard let ref = field.ref, isFocused(field, pid: pid) else { return false }
        return string(ref.element, kAXSelectedTextAttribute as String)?.isEmpty == false
    }

    /// Select what a password field holds, so that typing replaces it: added
    /// to the old password, the new one would be wrong. False when `field` is
    /// no password field, is empty or does not have the focus.
    static func selectPassword(in field: Element, pid: pid_t) -> Bool {
        guard let hit = field.ref?.element,
            isSecureField(
                role: string(hit, kAXRoleAttribute as String) ?? "",
                subrole: string(hit, kAXSubroleAttribute as String)
            ),
            let length = string(hit, kAXValueAttribute as String)?.utf16.count, length > 0,
            isFocused(field, pid: pid)
        else { return false }
        return select(CFRange(location: 0, length: length), in: hit)
    }

    /// Select `range`. True when the field reads it back: some take a moment.
    private static func select(_ range: CFRange, in field: AXUIElement) -> Bool {
        var wanted = range
        guard let value = AXValueCreate(.cfRange, &wanted),
            AXUIElementSetAttributeValue(field, kAXSelectedTextRangeAttribute as CFString, value) == .success
        else { return false }
        for attempt in 0..<4 {
            if attempt > 0 { usleep(40_000) }
            var read: CFTypeRef?
            var now = CFRange()
            if AXUIElementCopyAttributeValue(field, kAXSelectedTextRangeAttribute as CFString, &read) == .success,
                let read, CFGetTypeID(read) == AXValueGetTypeID(),
                AXValueGetValue(read as! AXValue, .cfRange, &now),
                now.location == range.location, now.length == range.length { return true }
        }
        return false
    }

    private static func isTrue(_ element: AXUIElement, _ attribute: String) -> Bool {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success
            && (value as? Bool) == true
    }

    private static func isInWebPage(_ element: AXUIElement) -> Bool {
        var current = element
        for _ in 0..<60 {
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &parent) == .success,
                let parent, CFGetTypeID(parent) == AXUIElementGetTypeID()
            else { return false }
            current = parent as! AXUIElement
            if string(current, kAXRoleAttribute as String) == "AXWebArea" { return true }
        }
        return false
    }

    /// True when typing goes to `field`.
    static func isFocused(_ field: Element, pid: pid_t) -> Bool {
        guard let ref = field.ref else { return false }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, messagingTimeout)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
            let focused
        else { return false }
        return CFEqual(focused, ref.element)
    }

    /// False when `element` is scrolled out of view, so that a click at its
    /// place would land on something else.
    static func isInView(_ element: Element, pid: pid_t) -> Bool {
        let center = CGPoint(x: element.center.x, y: element.center.y)
        if let area = element.area,
            !CGRect(x: area.x, y: area.y, width: area.width, height: area.height).contains(center) { return false }
        return SkyfallCore.workingWindowFrame(pid: pid)?.contains(center) ?? true
    }

    /// True when the field reflects the insertion, or its value is not
    /// readable as a string (nothing to check against). Polls briefly: some
    /// apps apply the change on their next run-loop turn.
    private static func landed(
        _ text: String, in field: AXUIElement, secure: Bool, before: String?, beforeSelected: String?
    ) -> Bool {
        if text.isEmpty { return true }
        for attempt in 0..<4 {
            if attempt > 0 { usleep(40_000) }
            let current = string(field, kAXValueAttribute as String)
            let afterSelected = (!secure && beforeSelected == text && current == before)
                ? string(field, kAXSelectedTextAttribute as String)
                : nil
            if insertionLanded(
                text: text,
                secure: secure,
                before: before,
                beforeSelected: beforeSelected,
                after: current,
                afterSelected: afterSelected
            ) {
                return true
            }
        }
        return false
    }

    /// Wait until `pid` has an on-screen window, or `limit` seconds pass.
    public static func waitForWindow(pid: pid_t, limit: Double = 1.0, cancelled: () -> Bool = { false }) -> Bool {
        let deadline = Date().addingTimeInterval(limit)
        while Date() < deadline {
            if cancelled() { return false }
            if SkyfallCore.frontWindowFrame(pid: pid) != nil { return true }
            unminimize(pid: pid)
            Thread.sleep(forTimeInterval: 0.05)
        }
        return SkyfallCore.frontWindowFrame(pid: pid) != nil
    }

    private static func unminimize(pid: pid_t) {
        guard AXIsProcessTrusted() else { return }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, messagingTimeout)
        var windows: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &windows) == .success,
            let array = windows as? [AXUIElement]
        else { return }
        for window in array {
            AXUIElementSetMessagingTimeout(window, messagingTimeout)
            var minimized: CFTypeRef?
            if AXUIElementCopyAttributeValue(window, kAXMinimizedAttribute as CFString, &minimized) == .success,
                let flag = minimized as? Bool, flag
            {
                AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }
        }
    }

    /// The app's element under `point`: one hit test, not a search. A named
    /// element with another label is not the target.
    private static func element(at point: CGPoint, pid: pid_t, label: String?) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, messagingTimeout)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit) == .success,
            let hit
        else { return nil }
        if let label, !label.isEmpty {
            let hitLabel = string(hit, kAXTitleAttribute as String)
                ?? string(hit, kAXDescriptionAttribute as String) ?? ""
            if !hitLabel.isEmpty, hitLabel.caseInsensitiveCompare(label) != .orderedSame { return nil }
        }
        return hit
    }

    struct RawAXNode {
        var role: String
        var title: String?
        var description: String?
        var value: String?
    }

    /// First non-empty accessibility name across title, description, and value.
    static func firstNonEmptyLabel(_ candidates: [String?]) -> String {
        candidates
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty } ?? ""
    }

    private static func rawNode(_ element: AXUIElement) -> RawAXNode {
        RawAXNode(
            role: string(element, kAXRoleAttribute as String) ?? "",
            title: string(element, kAXTitleAttribute as String),
            description: string(element, kAXDescriptionAttribute as String),
            value: string(element, kAXValueAttribute as String)
        )
    }

    /// Resolve a hit AX node and up to 3 parent nodes into an `Element` for
    /// safety inspection, using the first non-empty name for both control and parents.
    static func resolveHitElement(
        hit: RawAXNode, parents: [RawAXNode], at point: CGPoint,
        hitRef: AXRef? = nil, parentRefs: [AXRef?] = []
    ) -> Element? {
        let label = firstNonEmptyLabel([hit.title, hit.description, hit.value])
        if !clickableRoles.contains(hit.role) {
            for (index, parent) in parents.prefix(3).enumerated() {
                let parentLabel = firstNonEmptyLabel([parent.title, parent.description, parent.value])
                if clickableRoles.contains(parent.role), !parentLabel.isEmpty {
                    let ref = index < parentRefs.count ? parentRefs[index] : nil
                    return Element(
                        id: "", role: parent.role, label: parentLabel,
                        x: Double(point.x), y: Double(point.y), width: 1, height: 1, enabled: true,
                        ref: ref
                    )
                }
            }
        }
        guard !hit.role.isEmpty || !label.isEmpty else { return nil }
        return Element(
            id: "", role: hit.role, label: label,
            x: Double(point.x), y: Double(point.y), width: 1, height: 1, enabled: true,
            ref: hitRef
        )
    }

    /// Read the live AX element under `point` in `pid` for safety inspection.
    static func hitElement(at point: CGPoint, pid: pid_t) -> Element? {
        guard AXIsProcessTrusted(), pid > 0, point.x.isFinite, point.y.isFinite,
            let hit = element(at: point, pid: pid, label: nil)
        else { return nil }
        AXUIElementSetMessagingTimeout(hit, messagingTimeout)
        let hitNode = rawNode(hit)
        var parents: [RawAXNode] = []
        var parentRefs: [AXRef?] = []
        if !clickableRoles.contains(hitNode.role) {
            var current = hit
            for _ in 0..<3 {
                var parent: CFTypeRef?
                guard AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &parent) == .success,
                    let parent, CFGetTypeID(parent) == AXUIElementGetTypeID()
                else { break }
                current = parent as! AXUIElement
                AXUIElementSetMessagingTimeout(current, messagingTimeout)
                parents.append(rawNode(current))
                parentRefs.append(AXRef(current))
            }
        }
        return resolveHitElement(
            hit: hitNode, parents: parents, at: point, hitRef: AXRef(hit), parentRefs: parentRefs
        )
    }

    /// The app whose window lies over `point` when the click is meant for
    /// `pid` (or for `element`, which can belong to a helper of that app); nil
    /// when nothing is in the way. The window list alone would report overlays
    /// that let clicks through, so both it and Accessibility must agree.
    /// `includingMenus` also looks at menus, menu bar popovers and whatever
    /// else lies above ordinary windows.
    static func appCovering(
        _ point: CGPoint, pid: pid_t, element: Element? = nil, ownPid: pid_t, includingMenus: Bool = false
    ) -> (name: String, pid: pid_t)? {
        var allowed: Set<pid_t> = [pid, ownPid]
        var elementPid: pid_t = 0
        if let ref = element?.ref, AXUIElementGetPid(ref.element, &elementPid) == .success { allowed.insert(elementPid) }
        let windows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
        ) as? [[String: Any]] ?? []
        let there = windows.compactMap { window -> WindowOverPoint? in
            guard let layer = window[kCGWindowLayer as String] as? Int,
                let owner = window[kCGWindowOwnerPID as String] as? pid_t, owner != ownPid,
                window[kCGWindowAlpha as String] as? Double ?? 1 > 0,
                let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary), frame.contains(point)
            else { return nil }
            return WindowOverPoint(
                layer: layer, owner: owner, name: window[kCGWindowOwnerName as String] as? String ?? "Another app"
            )
        }
        let top = coveringWindow(there, allowed: allowed, includingMenus: includingMenus) {
            elementOnScreen(at: point).map(owners(of:)) ?? []
        }
        return top.map { ($0.name, $0.owner) }
    }

    struct WindowOverPoint: Equatable {
        var layer: Int, owner: pid_t, name: String
    }

    /// The window in the way among those over a point, front to back. `hit`
    /// gives the processes of what Accessibility finds there: first the
    /// element's own, then that of the window it is in.
    static func coveringWindow(
        _ windows: [WindowOverPoint], allowed: Set<pid_t>, includingMenus: Bool, hit: () -> [pid_t]
    ) -> WindowOverPoint? {
        // From layer 20 on are the Dock, the menu bar and menus.
        let ordinary = windows.first { (0..<20).contains($0.layer) }.flatMap { allowed.contains($0.owner) ? nil : $0 }
        let above = includingMenus ? windows.filter { $0.layer >= 20 && !allowed.contains($0.owner) } : []
        guard ordinary != nil || !above.isEmpty else { return nil }
        let owners = hit()
        guard let element = owners.first, !allowed.contains(element) else { return nil }
        // The Dock has a clear window over the whole screen, and the mouse
        // pointer is one too: up there only the window that would get the
        // click counts.
        return above.first { owners.contains($0.owner) } ?? ordinary
    }

    /// The process of an element, and of its window: a web page belongs to a
    /// helper of the app that shows it.
    private static func owners(of element: AXUIElement) -> [pid_t] {
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success else { return [] }
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        var window: CFTypeRef?, windowPid: pid_t = 0
        guard AXUIElementCopyAttributeValue(element, kAXWindowAttribute as CFString, &window) == .success,
            let window, CFGetTypeID(window) == AXUIElementGetTypeID(),
            AXUIElementGetPid(window as! AXUIElement, &windowPid) == .success
        else { return [pid] }
        return [pid, windowPid]
    }

    /// The control the user clicked at `point`, and the process it belongs to;
    /// nil for text fields, plain areas and Skyfall's own windows.
    static func clickedControl(at point: CGPoint, ownPid: pid_t) -> (name: String, pid: pid_t)? {
        guard AXIsProcessTrusted(), var element = elementOnScreen(at: point) else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success, pid != ownPid else { return nil }
        for _ in 0..<3 {
            AXUIElementSetMessagingTimeout(element, messagingTimeout)
            if let role = string(element, kAXRoleAttribute as String), clickableRoles.contains(role),
                let label = [kAXTitleAttribute, kAXDescriptionAttribute]
                    .compactMap({ string(element, $0 as String) }).first(where: { !$0.isEmpty }) {
                return (String(label.prefix(labelMaxChars)), pid)
            }
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXParentAttribute as CFString, &parent) == .success,
                let parent, CFGetTypeID(parent) == AXUIElementGetTypeID()
            else { return nil }
            element = parent as! AXUIElement
        }
        return nil
    }

    /// Whether a control of process `owner` is one of the app `pid`, or of the
    /// helper process `element` belongs to, as on a web page.
    static func belongs(_ owner: pid_t, to pid: pid_t, or element: Element) -> Bool {
        if owner == pid { return true }
        var elementPid: pid_t = 0
        guard let ref = element.ref, AXUIElementGetPid(ref.element, &elementPid) == .success else { return false }
        return owner == elementPid
    }

    /// The name of a button or another control on top of `field` at `point`:
    /// pressing the mouse there would not reach the field. With the process it
    /// belongs to, as a menu or a popover can be another app's; `pid` for one
    /// from the same helper process as the field.
    static func controlOver(_ field: Element, at point: CGPoint, pid: pid_t) -> (name: String, pid: pid_t)? {
        guard let hit = elementOnScreen(at: point), let role = string(hit, kAXRoleAttribute as String),
            clickableRoles.contains(role), field.ref.map({ CFEqual($0.element, hit) }) != true
        else { return nil }
        var owner: pid_t = 0, fieldPid: pid_t = 0
        guard AXUIElementGetPid(hit, &owner) == .success else { return ("another control", 0) }
        if let ref = field.ref, AXUIElementGetPid(ref.element, &fieldPid) == .success, owner == fieldPid { owner = pid }
        let name = [kAXTitleAttribute, kAXDescriptionAttribute]
            .compactMap { string(hit, $0 as String) }.first { !$0.isEmpty }
        return (name ?? "another control", owner)
    }

    private static let clickableRoles: Set<String> = [
        "AXButton", "AXLink", "AXMenuItem", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton",
        "AXDisclosureTriangle", "AXCell", "AXRow", "AXTab",
    ]

    private static func elementOnScreen(at point: CGPoint) -> AXUIElement? {
        let everything = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(everything, messagingTimeout)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(everything, Float(point.x), Float(point.y), &hit) == .success
        else { return nil }
        return hit
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
            let value, CFGetTypeID(value) == CFStringGetTypeID()
        else { return nil }
        return (value as! CFString) as String
    }
}
