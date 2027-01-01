import ApplicationServices
import Foundation

// ---------------------------------------------------------------------------
// Closed menus: the app's commands, without opening a menu
//
// The items of a closed menu have no place on screen, so the tree leaves them
// out. The system still knows them, and an item can be pressed as it is. A
// request that says the name of a command ("export as PDF") needs no model
// and no look at the screen then.
//
// Only the exact name counts. Anything looser is left to the model, which
// sees the screen.
// ---------------------------------------------------------------------------

/// A longer menu is a list of the user's own things (history, bookmarks,
/// fonts), not of commands.
private let maxMenuItems = 60
/// A bar that takes longer to read is not used: with a part of it missing, a
/// name could look unique that is not.
private let menuBudgetMs: Double = 300
private let menuItemAttributes = ["AXRole", "AXTitle", "AXEnabled", "AXChildren"]

extension Element {
    /// How a person would name it: "File › Export as PDF…" for a command of a
    /// closed menu, the label for everything else.
    public var shownName: String {
        menu.map { ($0 + [label]).joined(separator: " \u{203A} ") } ?? label
    }

    /// The same command, in a fresh reading of the menus.
    public func isSameCommand(as other: Element) -> Bool { menu == other.menu && label == other.label }
}

/// Every command the app's menus offer now. The Apple menu is left out: it
/// belongs to the system. Empty when the menus cannot be read in time, or an
/// item does not answer.
public func closedMenuCommands(pid: pid_t) -> [Element] {
    guard pid > 0, AXIsProcessTrusted() else { return [] }
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, axMessagingTimeout)
    guard let bar = axCopyAttribute(app, "AXMenuBar").0.flatMap(axElement(of:)),
        let titles = axCopyAttribute(bar, "AXChildren").0
    else { return [] }
    let deadline = WebAccessibility.nowMs() + menuBudgetMs
    var commands: [Element] = []

    /// False when the time ran out or an item did not answer.
    func read(_ menu: AXUIElement, path: [String], frame: CGRect, depth: Int) -> Bool {
        guard depth < 5, let children = axCopyAttribute(menu, "AXChildren").0 else { return true }
        let items = cfArrayElements(children).compactMap(axElement(of:))
        guard items.count <= maxMenuItems else { return true }
        for item in items {
            guard WebAccessibility.nowMs() < deadline else { return false }
            let attrs = axCopyAttributes(item, menuItemAttributes)
            guard !attrs.isEmpty else { return false }
            guard cfToString(attrs["AXRole"]) == "AXMenuItem", let title = cfToString(attrs["AXTitle"]),
                !title.isEmpty
            else { continue }
            let label = cleanLabel(title)
            let submenus = attrs["AXChildren"].map(cfArrayElements)?.compactMap(axElement(of:)) ?? []
            if let submenu = submenus.first {
                guard read(submenu, path: path + [label], frame: frame, depth: depth + 1) else { return false }
                continue
            }
            var command = Element(
                id: "?", role: "AXMenuItem", label: label, x: frame.minX, y: frame.minY,
                width: frame.width, height: frame.height, enabled: cfToBool(attrs["AXEnabled"]) ?? true,
                ref: AXRef(item)
            )
            command.menu = path
            commands.append(command)
        }
        return true
    }

    for title in cfArrayElements(titles).compactMap(axElement(of:)).dropFirst() {
        let attrs = axCopyAttributes(title, ["AXTitle", "AXPosition", "AXSize", "AXChildren"])
        guard !attrs.isEmpty else { return [] }
        guard let name = cfToString(attrs["AXTitle"]), let position = axPoint(attrs["AXPosition"]),
            let size = axSize(attrs["AXSize"]),
            let menu = attrs["AXChildren"].map(cfArrayElements)?.first.flatMap(axElement(of:))
        else { continue }
        // Only the title of the menu has a place: that is what gets shown.
        let frame = CGRect(x: position.0, y: position.1, width: size.0, height: size.1)
        guard read(menu, path: [cleanLabel(name)], frame: frame, depth: 0) else { return [] }
    }
    return commands
}

private let menuChoosers: Set<String> = ["choose", "select", "pick", "click", "press", "use", "hit", "run"]
private let articles: Set<String> = ["the", "a", "an"]
/// "Print this page" is Print. Only for commands that mean the document in
/// front anyway: "open this file" is about a file on screen.
private let documentVerbs: Set<String> = [
    "duplicate", "print", "save", "export", "revert", "minimize", "archive",
]
private let documentNouns: Set<String> = ["document", "file", "page", "note", "image", "picture", "window"]

/// The names a request may be saying, the most literal first.
private func commandNames(_ request: String) -> [[String]] {
    let said = words(withoutPoliteEnding(withoutPoliteOpening(request)))
    guard !said.isEmpty else { return [] }
    var names = [said]
    if let first = said.first, menuChoosers.contains(first), said.count > 1 { names.append(Array(said.dropFirst())) }
    if let first = said.first, documentVerbs.contains(first) {
        var short: [String] = []
        for word in said {
            if documentNouns.contains(word), let before = short.last, ["this", "the", "my"].contains(before) {
                short.removeLast()
            } else {
                short.append(word)
            }
        }
        if short != said { names.append(short) }
    }
    return names.map { $0.filter { !articles.contains($0) } }.filter { !$0.isEmpty }
}

/// Words that point at the front window: "center this window".
private let windowPointers: Set<String> = ["this", "the", "a", "my", "current"]
private let windowMovers: Set<String> = ["move", "put", "place", "snap", "tile", "resize"]
/// Words around the place in "put this window on the left half of the screen".
private let windowFillers: Set<String> = [
    "this", "that", "the", "a", "my", "it", "current", "window", "to", "on", "in", "into", "at", "of",
    "with", "screen", "display", "half", "side", "corner", "quarter",
]
private let windowPlaces: [[String]: String] = [
    ["left"]: "Left", ["right"]: "Right", ["top"]: "Top", ["bottom"]: "Bottom",
    ["top", "left"]: "Top Left", ["top", "right"]: "Top Right",
    ["bottom", "left"]: "Bottom Left", ["bottom", "right"]: "Bottom Right",
]

/// The macOS command of the Window menu a request to move the front window
/// means. The window has to be what is moved, or nothing at all with "screen",
/// "snap" or "tile": "snap this to the left" can be about a shape in a
/// drawing. Any other word leaves it to the model.
func windowCommand(_ request: String) -> (menu: String, label: String)? {
    if undoesWindowChange(request) { return ("Move & Resize", "Return to Previous Size") }
    let said = words(withoutPoliteEnding(withoutPoliteOpening(request)))
    guard let verb = said.first else { return nil }
    // "Put this at the top of the window" and "the left window" are not it.
    let window = said.dropFirst().first { !windowPointers.contains($0) } == "window"
    guard window || verb == "fill" || !said.contains("window") else { return nil }
    guard said.contains("window") || said.allSatisfy({ !["this", "that", "it"].contains($0) }) else { return nil }
    let rest = said.dropFirst().filter { !windowFillers.contains($0) }
    switch verb {
    case "maximize", "maximise":
        return window && rest.isEmpty ? ("Window", "Fill") : nil
    case "fill":
        return said.contains("screen") && rest.isEmpty ? ("Window", "Fill") : nil
    case "center", "centre":
        return window && rest.isEmpty ? ("Window", "Center") : nil
    case "restore":
        return window && rest.isEmpty ? ("Move & Resize", "Return to Previous Size") : nil
    case _ where windowMovers.contains(verb):
        guard window || said.contains("screen") || verb == "snap" || verb == "tile" else { return nil }
        // Only "the left half of the screen" is about this one: "the left
        // screen" and "the screen on the right" are other displays.
        if let index = said.firstIndex(where: { ["screen", "display"].contains($0) }),
            said[..<index].last(where: { !windowPointers.contains($0) }) != "of" { return nil }
        if let place = windowPlaces[rest] { return ("Move & Resize", place) }
        if [["center"], ["centre"], ["middle"]].contains(rest) { return ("Window", "Center") }
        if window, [["back"], ["back", "how", "was"], ["back", "where", "was"]].contains(rest) {
            return ("Move & Resize", "Return to Previous Size")
        }
        return nil
    default:
        return nil
    }
}

/// The command that ends full screen, where there is no previous size to return to.
let fullScreenExit = "Exit Full Screen"

private let undoWords: [[String]] = [["undo"], ["undo", "that"], ["undo", "it"], ["undo", "this"]]
/// What was done to the window, in "undo the window change".
private let windowChanges: Set<String> = ["change", "move", "resize", "resizing", "full", "fullscreen"]
/// Words that say what happened to the window: "oops, you made it full screen".
private let changeFillers: Set<String> = [
    "oops", "no", "wait", "you", "ve", "it", "s", "this", "that", "the", "my", "a", "window", "screen", "just",
    "have", "has", "is", "was", "now", "made", "turned", "went", "got", "gone", "moved", "resized", "changed",
    "into", "to", "too", "all", "full", "fullscreen", "big", "bigger", "small", "smaller", "wrong", "size",
]

/// True for "you made it full screen, can you undo that?" and "undo the window
/// resize". ⌘Z would undo something in the document instead. The window or
/// full screen has to be named, and any other word leaves it to the model.
func undoesWindowChange(_ request: String) -> Bool {
    func namesWindow(_ said: [String]) -> Bool {
        said.contains("window") || said.contains("fullscreen")
            || zip(said, said.dropFirst()).contains { $0 == "full" && $1 == "screen" }
    }
    var clauses = withoutPoliteEnding(request).split(whereSeparator: { ",.;!?".contains($0) })
        .map { words(withoutPoliteEnding(withoutPoliteOpening(String($0)))) }.filter { !$0.isEmpty }
    guard let last = clauses.popLast(), last.first == "undo" else { return false }
    if clauses.isEmpty {
        let rest = last.dropFirst()
        return namesWindow(last) && rest.contains(where: windowChanges.contains)
            && rest.allSatisfy { windowChanges.contains($0) || ["the", "that", "this", "my", "window", "screen"].contains($0) }
    }
    let told = clauses.flatMap { $0 }
    return undoWords.contains(last) && namesWindow(told) && told.allSatisfy(changeFillers.contains)
}

/// What is said when there is no window change that macOS can undo.
let windowUndoRefusal = "I can't undo that window change. I can move the window to one half of the screen, "
    + "fill the screen with it or center it."

/// What to say to a request about the window that no command does, instead of
/// a guess at the nearest control; nil for every other request.
func windowRefusal(_ request: String, screen: [Element], menus: () -> [Element]) -> String? {
    if undoesWindowChange(request) {
        // A video has its own button for it.
        return screen.contains { $0.enabled && words($0.label) == words(fullScreenExit) } ? nil : windowUndoRefusal
    }
    return refusesWindowSize(request, screen: screen, menus: menus) ? windowSizeRefusal : nil
}

/// Verbs that change the size of a window, and those that say how by themselves.
private let windowSizers: Set<String> = ["resize", "make", "set", "shrink", "enlarge", "widen", "narrow", "halve"]
private let sizingVerbs: Set<String> = ["shrink", "enlarge", "widen", "narrow", "halve"]
private let sizeAmounts: Set<String> = [
    "smaller", "bigger", "larger", "wider", "narrower", "taller", "shorter", "half", "third", "thirds",
    "quarter", "quarters", "twice", "double", "triple",
]
/// Words around the amount in "make this window about half as wide as it is now".
private let sizeFillers: Set<String> = [
    "to", "by", "be", "about", "around", "roughly", "a", "an", "the", "of", "as", "at", "its", "it", "is", "now",
    "than", "current", "original", "size", "width", "height", "wide", "tall", "high", "big", "large", "small",
    "bit", "little", "lot", "much", "slightly", "one", "two", "three", "times", "percent", "pixels", "points", "px",
    "x", "and", "screen",
]

/// What is said to a request for a window of some size: macOS has no command
/// for that, and the nearest control, the zoom button, does something else.
let windowSizeRefusal = "I can't resize a window by an amount. I can move it to one half of the screen, "
    + "fill the screen with it or center it."

/// True for "make this window half as wide" and "resize the window to 800 by
/// 600". As with `windowCommand`, any other word leaves it to the model.
func asksForWindowSize(_ request: String) -> Bool {
    let said = words(withoutPoliteEnding(withoutPoliteOpening(request)))
    guard let verb = said.first, windowSizers.contains(verb), windowCommand(request) == nil,
        let window = said.dropFirst().firstIndex(where: { !windowPointers.contains($0) }), said[window] == "window"
    else { return false }
    func isNumber(_ word: String) -> Bool {
        word.contains(where: \.isNumber) && word.allSatisfy { $0.isNumber || "px".contains($0) }
    }
    let rest = said[(window + 1)...]
    guard rest.allSatisfy({ sizeAmounts.contains($0) || sizeFillers.contains($0) || isNumber($0) }) else { return false }
    return sizingVerbs.contains(verb) || rest.contains { sizeAmounts.contains($0) || isNumber($0) }
}

/// The refusal for a request for a window of some size, unless something on
/// `screen` or in the menus has that name.
func refusesWindowSize(_ request: String, screen: [Element], menus: () -> [Element]) -> Bool {
    guard asksForWindowSize(request) else { return false }
    // "Shrink this window" is the app's own "Shrink Window" too.
    func name(_ text: String) -> [String] { words(text).filter { !windowPointers.contains($0) } }
    let wanted = name(withoutPoliteEnding(withoutPoliteOpening(request)))
    return !(screen + menus()).contains { $0.enabled && name($0.label) == wanted }
}

/// The one command a request says by name; nil when none or several fit, and
/// when something on `screen` has that name: what can be seen comes first.
/// `menus` is read only for a request short enough to be a name.
public func menuCommand(_ request: String, screen: [Element], menus: () -> [Element]) -> Element? {
    var names = commandNames(request)
    guard let longest = names.first, typingPayload(request) == nil else { return nil }
    if let command = windowCommand(request) {
        // The app's own "Center Window" comes before the one of macOS.
        names.append(longest.filter { !windowPointers.contains($0) })
        if undoesWindowChange(request) { names.append(words(fullScreenExit)) }
        names.append(words(command.menu + " " + command.label))
    } else if longest.count > 8 {
        return nil
    }
    func plain(_ text: String) -> [String] { words(text).filter { !articles.contains($0) } }
    guard !screen.contains(where: { element in element.enabled && names.contains(plain(element.label)) })
    else { return nil }
    let commands = menus().filter(\.enabled)
    for name in names {
        // "PDF" in "Export As" is "export as PDF", and "file export as PDF".
        let hits = commands.filter { command in
            var full = plain(command.label)
            if full == name { return true }
            for title in (command.menu ?? []).reversed() {
                full = plain(title) + full
                if full == name { return true }
            }
            return false
        }
        if !hits.isEmpty { return hits.count == 1 ? hits[0] : nil }
    }
    return nil
}

/// The decision for a request that says the name of a menu command, or asks
/// for a window change that no command gives.
public func menuDecision(
    _ request: String, screen: [Element], frontApp: FrontAppInfo?, timings: Timings,
    totalStarted: DispatchTime, menus: () -> [Element]
) -> Decision? {
    let said = CustomWords.apply(request)
    guard let command = menuCommand(said, screen: screen, menus: menus) else {
        guard let refusal = windowRefusal(said, screen: screen, menus: menus) else { return nil }
        var decision = baseDecision(
            task: request, stage: .rule, element: nil, click: nil, p: 1.0,
            timings: timings, note: "rule: no command for this window change"
        )
        decision.refuse(refusal)
        return finish(decision, totalStarted: totalStarted, frontApp: frontApp)
    }
    let (x, y) = command.center
    var decision = baseDecision(
        task: request, stage: .rule, element: command, click: Click(x: x, y: y), p: 1.0,
        timings: timings, note: "rule: menu command \(command.shownName)"
    )
    decision.actions = [.click(element: command, x: x, y: y)]
    return finish(decision, totalStarted: totalStarted, frontApp: frontApp)
}
