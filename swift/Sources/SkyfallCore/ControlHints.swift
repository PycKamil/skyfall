import Foundation

// ---------------------------------------------------------------------------
// What the common controls do
//
// A control's name often shares no word with the request: "change the screen
// resolution" is behind "Displays". Asked with names alone the model answers
// "none". The decide prompt therefore says after the name what a control does.
// The name itself stays as it is: the safety checks, the verification question
// and every rule still see only that.
// ---------------------------------------------------------------------------

/// The element decision for a click. Hints on other controls take some
/// probability from one that has none: "rename the budget file" still picks
/// that file's row, but no longer surely enough. Such a pick is asked for once
/// more by names alone, and counts as sure as that when it is the same one.
func decideClick(
    _ model: any Model, _ elements: [ModelElement], task: String, shortlist: Int? = nil, threshold: Double
) throws -> ModelDecision {
    var decision = try model.decide(elements, task: task, shortlist: shortlist)
    guard let index = decision.index, index < elements.count, decision.p < threshold,
        elements[index].hint == nil, elements.contains(where: { $0.hint != nil })
    else { return decision }
    let named = elements.map { ModelElement(role: $0.role, label: $0.label) }
    let plain = try model.decide(named, task: task, shortlist: shortlist)
    decision.decideMs += plain.prefillMs + plain.decideMs
    if plain.index == index { decision.p = max(decision.p, plain.p) }
    return decision
}

public enum ControlHints {
    /// Rows, cells and texts show what someone wrote, and a menu in the menu
    /// bar can be called like a button. In System Settings the rows are the
    /// app's own pages.
    private static let contentRoles: Set<String> = [
        "AXRow", "AXCell", "AXStaticText", "AXTextArea", "AXImage", "AXMenuBarItem", "AXMenuItem",
    ]
    private static let settingsId = "com.apple.systempreferences"

    /// What the control `label` of an app does; nil when it is not listed.
    static func hint(role: String, label: String, bundleId: String) -> String? {
        guard let controls = byApp[bundleId], role != "AXMenuBarItem", role != "AXMenuItem",
            bundleId == settingsId || !contentRoles.contains(role)
        else { return nil }
        // System Settings writes Wi-Fi with a hyphen that does not break.
        return controls[label.lowercased().replacingOccurrences(of: "\u{2011}", with: "-")]
    }

    /// The elements of an app's screen, each with what it does where known.
    public static func adding(to elements: [Element], bundleId: String?) -> [Element] {
        guard let bundleId, byApp[bundleId] != nil else { return elements }
        return elements.map { element in
            var element = element
            element.hint = hint(role: element.role, label: element.label, bundleId: bundleId)
            return element
        }
    }

    /// Bundle id, then the control's name in lower case.
    static let byApp: [String: [String: String]] = [
        // Finder
        "com.apple.finder": [
            "back": "return to the previously viewed folder or location",
            "forward": "go ahead again to the folder viewed before going back",
            "icon view": "show files as large thumbnails in a grid",
            "list view": "show files in rows with size, date, kind, sortable",
            "column view": "browse folder hierarchy in side by side panes, drill down",
            "gallery view": "large preview of selected file, flip through photos visually",
            "group": "arrange and sort files into sections by kind, date, size",
            "share": "send selected files via AirDrop, Mail, Messages, other apps",
            "edit tags": "add or remove colored labels to organize selected files",
            "action": "commands for selection: open, rename, info, duplicate, compress, trash",
            "search": "find files and folders by name, content or type",
        ],
        // Notes
        "com.apple.Notes": [
            "add folder": "create a new folder to organize and group notes",
            "toggle sidebar": "show or hide the folders and accounts list",
            "view options": "switch list or gallery layout, sort and arrange notes",
            "new note": "create a blank note, start writing, jot something down",
            "format": "text styles: title, heading, bold, italic, bulleted or numbered lists",
            "checklist": "add tickable to-do items, task list, shopping list",
            "table": "insert rows and columns grid to organize data",
            "media": "attach photos, videos, files, scans, sketches, audio recordings",
            "markup": "draw, sketch, handwrite, annotate with pen and highlighter",
            "write with siri": "AI help to compose, rewrite, proofread or summarize text",
            "share": "send note or invite others to collaborate on it",
            "more": "extra note actions: lock, pin, find, move, delete, print, export",
            "search": "find notes by title, words, text or attachment content",
        ],
        // System Settings
        "com.apple.systempreferences": [
            "wi-fi": "join wireless networks, turn wireless on or off, passwords, hotspot",
            "bluetooth": "pair and connect wireless headphones, keyboard, mouse, speakers, devices",
            "network": "internet connection, Ethernet, firewall, IP address, DNS, proxies",
            "vpn": "add, configure and connect virtual private network, secure tunnel",
            "battery": "charge level, power usage, low power mode, battery health, energy",
            "general": "about this Mac, software update, storage, login items, date, language",
            "accessibility": "vision, hearing, motor aids: VoiceOver, zoom, captions, contrast, pointer size",
            "appearance": "light or dark mode, accent color, highlight, theme, scroll bars",
            "desktop & dock": "Dock size and position, widgets, windows, Stage Manager, Mission Control",
            "displays": "screen resolution, brightness, external monitors, arrangement, Night Shift",
            "menu bar": "choose icons and controls shown in top bar, clock, autohide",
        ],
        // Calendar
        "com.apple.iCal": [
            "calendars": "show or hide individual calendars, list of accounts, color categories",
            "inbox": "pending meeting invitations and notifications, accept or decline",
            "add event": "create a new appointment, meeting or reminder on the schedule",
            "day": "hour by hour schedule of a single date",
            "week": "seven day overview of appointments by time",
            "month": "whole month grid, see dates and events at a glance",
            "year": "twelve month overview, jump to distant dates",
            "today": "jump back to the current date",
            "search": "find events and appointments by title, person, location or notes",
        ],
        // Freeform
        "com.apple.freeform": [
            "new folder": "create a folder to organize and group boards",
            "sidebar": "show or hide list of boards, folders, favorites, shared, deleted",
            "go back": "return to the previous screen, the all boards overview",
            "content hub": "browse list of items on board: photos, links, files, collaborators' content",
            "drawing tools": "draw, sketch, handwrite freehand with pens, markers, crayon, eraser",
            "insert text box": "add typed words, labels, headings anywhere on the board",
            "insert shape": "add rectangles, circles, arrows, lines, diagrams, connectors",
            "insert sticky note": "add colored note card for quick ideas, reminders, brainstorming",
            "insert table": "add rows and columns grid to organize information",
            "insert media": "add photos, videos, files, links, scans from Mac",
            "share board": "invite people to collaborate, send or export the board",
            "new board": "create a blank canvas, start a fresh whiteboard",
        ],
    ]
}
