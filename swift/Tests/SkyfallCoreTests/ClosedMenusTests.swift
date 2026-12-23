import Foundation
import Testing
@testable import SkyfallCore

@Suite struct ClosedMenusTests {
    private func command(_ path: String, enabled: Bool = true) -> Element {
        var titles = path.components(separatedBy: " > ")
        let label = titles.removeLast()
        var element = Element(id: "?", role: "AXMenuItem", label: label, x: 0, y: 0, width: 40, height: 24, enabled: enabled)
        element.menu = titles
        return element
    }

    private var menus: [Element] {
        [
            command("File > New"), command("File > Save"), command("File > Save As…"), command("File > Duplicate"),
            command("File > Print…"), command("File > Export As > PDF…"), command("File > Export As > Text…"),
            command("Edit > Find > Find…"), command("Edit > Delete"), command("View > Actual Size"),
            command("View > Merge All Windows", enabled: false), command("Format > Text > Bold"),
            command("Insert > Text"), command("Window > Zoom"), command("View > Zoom"),
        ]
    }

    private func match(_ request: String, screen: [Element] = []) -> String? {
        menuCommand(request, screen: screen, menus: { menus })?.shownName
    }

    @Test("A command is found by its exact name", arguments: [
        ("Actual size.", "View › Actual Size"),
        ("Please export as PDF", "File › Export As › PDF…"),
        ("file export as pdf", "File › Export As › PDF…"),
        ("Could you duplicate this file, please?", "File › Duplicate"),
        ("Export this document as PDF.", "File › Export As › PDF…"),
        ("print the page", "File › Print…"),
        ("choose Save As", "File › Save As…"),
        ("save", "File › Save"),
        ("view zoom", "View › Zoom"),
    ])
    func exactName(request: String, expected: String) {
        #expect(match(request) == expected)
    }

    @Test("Anything looser is left to the model", arguments: [
        "zoom", "merge all windows", "export", "delete the file", "open the file", "make the text bold",
        "save the date", "what is the actual size?", "type duplicate", "duplicate the budget file", "",
    ])
    func looser(request: String) {
        #expect(match(request) == nil)
    }

    @Test("What is on screen under that name comes first")
    func screenFirst() {
        let button = Element(id: "A", role: "AXButton", label: "Duplicate", x: 0, y: 0, width: 9, height: 9, enabled: true)
        #expect(match("duplicate", screen: [button]) == nil)
    }

    @Test("Menus are not read for a request that cannot be a name")
    func notReadForLongRequests() {
        var reads = 0
        _ = menuCommand("write a note to Dana about the lunch we had on Friday", screen: []) { reads += 1; return menus }
        #expect(reads == 0)
    }

    @Test("A risky command still asks")
    func riskyAsks() throws {
        let decide = { (request: String) in
            menuDecision(
                request, screen: [], frontApp: nil, timings: Timings(), totalStarted: .now(), menus: { menus }
            )
        }
        #expect(try #require(decide("delete")).needsConfirmation)
        #expect(try #require(decide("duplicate")).needsConfirmation == false)
    }

    @Test("A later part of a request can be a menu command")
    func plannedStep() throws {
        let planned = try planNextStep(
            goal: "open the budget and then export as pdf", done: ["click Budget"], elements: [], appName: "Test",
            model: SilentModel(), menus: { menus }
        )
        guard case .click(let element) = planned.step else { Issue.record("\(planned.step)"); return }
        #expect(element.shownName == "File › Export As › PDF…")
    }

    /// The Window menu of macOS 27, with a "Left" and a "Center" of other menus.
    private var windowMenus: [Element] {
        [
            "Window > Fill", "Window > Center", "Window > Zoom", "Format > Text > Center", "Format > Text > Left",
            "Window > Full Screen Tile > Left of Screen", "Window > Move & Resize > Left & Right",
            "Window > Move & Resize > Return to Previous Size",
        ].map { command($0) }
            + ["Left", "Right", "Top", "Bottom", "Top Left", "Top Right", "Bottom Left", "Bottom Right"]
            .map { command("Window > Move & Resize > \($0)") }
    }

    @Test("Everyday words for moving the window", arguments: [
        ("Put this window on the left half of the screen, please.", "Move & Resize › Left"),
        ("move the window to the right", "Move & Resize › Right"),
        ("move the window to the top right corner of the screen", "Move & Resize › Top Right"),
        ("snap to the bottom left", "Move & Resize › Bottom Left"),
        ("tile the window left", "Move & Resize › Left"),
        ("maximize this window", "Fill"),
        ("fill the screen with this window", "Fill"),
        ("center the window", "Center"),
        ("put the window in the middle of the screen", "Center"),
        ("put the window back how it was", "Move & Resize › Return to Previous Size"),
        ("restore the window", "Move & Resize › Return to Previous Size"),
    ])
    func windowPlace(request: String, expected: String) throws {
        let found = try #require(menuCommand(request, screen: [], menus: { windowMenus }))
        #expect(found.shownName == "Window › " + expected)
        // No earlier rule takes the request for something else.
        #expect(parseRequest(request) == nil)
        let tree = try parseTreeFile(repoRoot().appendingPathComponent("bench/everyday/textedit_tree.txt"))
        var timings = Timings()
        let args = ActArgs(
            task: request, treeFile: nil, image: nil, threshold: 0.5, noVision: true, shortlist: nil,
            model: URL(fileURLWithPath: "/none"), litertLib: nil, dispatchDir: nil
        )
        #expect(cascadeRules(args, elements: tree, frontApp: nil, timings: &timings, totalStarted: .now()) == nil)
    }

    @Test("Not about the front window", arguments: [
        "move this to the left", "put the picture on the left of the screen", "move the window to the other screen",
        "center the text", "center this", "fill the form", "restore the file", "put the window title on the left",
        "don't move the window to the left", "move the left window", "snap a photo of the screen",
        "move the window to the left and then close it",
    ])
    func notTheWindow(request: String) {
        #expect(windowCommand(request) == nil)
    }

    @Test("An app without the command leaves it to the model")
    func noWindowMenu() {
        #expect(menuCommand("maximize this window", screen: [], menus: { menus }) == nil)
    }

    @Test("Moving the window is done after one step, also as part of a longer request")
    func windowStepEnds() throws {
        func next(_ goal: String, _ done: [String]) throws -> NextStep {
            try planNextStep(
                goal: goal, done: done, elements: [], appName: "Test", model: SilentModel(), menus: { windowMenus }
            ).step
        }
        let alone = try next("put this window on the left half of the screen", ["click Left"])
        guard case .complete = alone else { Issue.record("\(alone)"); return }
        let goal = "open the budget and then put the window on the right half"
        let second = try next(goal, ["click Budget"])
        guard case .click(let element) = second else { Issue.record("\(second)"); return }
        #expect(element.shownName == "Window › Move & Resize › Right")
        let end = try next(goal, ["click Budget", "click Right"])
        guard case .complete = end else { Issue.record("\(end)"); return }
    }
}
