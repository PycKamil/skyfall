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
        // Another display, not a half of this one.
        "move this window to the right display", "put the window on the left screen",
        "move the window to the screen on the right", "put this window on the left half of the right screen",
        // Something in the app, not its window.
        "snap this to the left", "move it to the top of the screen", "tile that right", "fill the screen with this",
        "center it in the window", "put this at the top of the window", "snap to the left of the window",
    ])
    func notTheWindow(request: String) {
        #expect(windowCommand(request) == nil)
    }

    @Test("A window of some size is refused, not guessed at (#105)", arguments: [
        "can you resize this window to be about half as wide?", "make this window smaller", "make the window a bit wider",
        "resize the window to 800 by 600", "resize the window to 800x600", "make the window 50% smaller",
        "shrink this window", "make my window twice as tall, please", "make the window half the size of the screen",
    ])
    func windowSize(request: String) throws {
        let zoom = Element(id: "A", role: "AXZoomButton", label: "zoom", x: 0, y: 0, width: 9, height: 9, enabled: true)
        let decision = try #require(menuDecision(
            request, screen: [zoom], frontApp: nil, timings: Timings(), totalStarted: .now(), menus: { windowMenus }
        ))
        guard case .decline? = decision.actions.first else { Issue.record("\(decision.actions)"); return }
        #expect(decision.actions.count == 1)
        // The planner would look for a control to click instead.
        #expect(decision.requiresAnswer)
        #expect(!decision.needsConfirmation)
        // No earlier rule takes the request for something else.
        var timings = Timings()
        let args = ActArgs(
            task: request, treeFile: nil, image: nil, threshold: 0.5, noVision: true, shortlist: nil,
            model: URL(fileURLWithPath: "/none"), litertLib: nil, dispatchDir: nil
        )
        #expect(cascadeRules(args, elements: [zoom], frontApp: nil, timings: &timings, totalStarted: .now()) == nil)
    }

    @Test("Not a request for a window size", arguments: [
        "resize this window", "make the window full screen", "maximize this window", "make a new window",
        "make the text in this window bigger", "make this window's text bigger", "make it smaller", "make this smaller",
        "resize the image to 800 by 600", "resize the window to the left half", "don't make the window smaller",
        "make the window smaller and then click save", "how do I make this window smaller?", "set the window title to 2",
        "make the window transparent", "narrow the search", "make the window color darker",
    ])
    func notAWindowSize(request: String) {
        #expect(!asksForWindowSize(request))
    }

    @Test("An app's own command or button for the size is still used")
    func ownWindowSize() {
        let button = Element(
            id: "A", role: "AXButton", label: "Shrink Window", x: 0, y: 0, width: 9, height: 9, enabled: true
        )
        let own = command("Window > Make Window Smaller")
        #expect(menuCommand("make the window smaller", screen: [], menus: { [own] })?.label == "Make Window Smaller")
        #expect(!refusesWindowSize("shrink this window", screen: [button], menus: { windowMenus }))
        #expect(!refusesWindowSize("make this window smaller", screen: [], menus: { [own] }))
        #expect(refusesWindowSize("make this window smaller", screen: [button], menus: { windowMenus }))
    }

    @Test("A window size later in a request is refused too")
    func windowSizeStep() throws {
        let step = try next("open the budget and then make the window half as wide", ["click Budget"], menus: windowMenus)
        guard case .refuse = step else { Issue.record("\(step)"); return }
    }

    private static let windowUndos = [
        "You made it full screen, can you please undo that?", "you made the window full screen. undo that",
        "Oops, you resized the window, undo it please", "undo the window change", "undo the full screen",
        "no, that made my window too big, undo",
    ]

    private func decide(_ request: String, screen: [Element] = [], menus: [Element]) -> Decision? {
        menuDecision(
            request, screen: screen, frontApp: nil, timings: Timings(), totalStarted: .now(), menus: { menus }
        )
    }

    @Test("Undoing a window change uses the Window menu (#105)", arguments: windowUndos)
    func windowUndo(request: String) throws {
        let back = command("Window > Move & Resize > Return to Previous Size", enabled: false)
        let exit = command("View > Exit Full Screen")
        #expect(try #require(decide(request, menus: windowMenus)).element?.label == "Return to Previous Size")
        // In full screen there is no size to return to.
        #expect(try #require(decide(request, menus: [back, exit])).element?.label == "Exit Full Screen")
        #expect(try #require(decide(request, menus: [windowMenus.last!, exit])).element?.label == "Exit Full Screen")
        // No earlier rule takes the request for something else.
        var timings = Timings()
        let args = ActArgs(
            task: request, treeFile: nil, image: nil, threshold: 0.5, noVision: true, shortlist: nil,
            model: URL(fileURLWithPath: "/none"), litertLib: nil, dispatchDir: nil
        )
        #expect(cascadeRules(args, elements: [], frontApp: nil, timings: &timings, totalStarted: .now()) == nil)
    }

    @Test("With nothing to undo it says so, and clicks nothing", arguments: windowUndos)
    func windowUndoRefused(request: String) throws {
        let row = Element(id: "A", role: "AXButton", label: "Screen notes", x: 0, y: 0, width: 9, height: 9, enabled: true)
        let decision = try #require(decide(request, screen: [row], menus: menus))
        guard case .decline? = decision.actions.first else { Issue.record("\(decision.actions)"); return }
        #expect(decision.requiresAnswer)
        let step = try next(request, [], menus: menus)
        guard case .refuse = step else { Issue.record("\(step)"); return }
    }

    @Test("Undoing a window change is one step", arguments: windowUndos)
    func windowUndoEnds(request: String) throws {
        let first = try next(request, [], menus: windowMenus)
        guard case .click(let element) = first else { Issue.record("\(first)"); return }
        #expect(element.label == "Return to Previous Size")
        for done in ["click Return to Previous Size", "click Exit Full Screen"] {
            let end = try next(request, [done], menus: windowMenus)
            guard case .complete = end else { Issue.record("\(end)"); return }
        }
    }

    @Test("Another undo is not about the window", arguments: [
        "undo", "undo that", "undo typing", "you deleted the wrong line, undo that", "undo the window title",
        "you made the text too big, undo that", "you closed the window, undo that", "undo close window",
        "make the window full screen", "you made it full screen", "don't undo the window change",
        "you made it full screen, undo that and click save", "how do I undo the window resize?",
    ])
    func notAWindowUndo(request: String) {
        #expect(!undoesWindowChange(request))
    }

    @Test("The app's own command and button come before the ones of macOS")
    func ownCommandFirst() {
        let own = windowMenus + [command("Window > Center Window")]
        #expect(menuCommand("center the window", screen: [], menus: { own })?.label == "Center Window")
        #expect(menuCommand("center this window", screen: [], menus: { [own.last!] })?.label == "Center Window")
        let button = Element(
            id: "A", role: "AXButton", label: "Maximize Window", x: 0, y: 0, width: 9, height: 9, enabled: true
        )
        for request in ["maximize the window", "maximize this window"] {
            #expect(menuCommand(request, screen: [button], menus: { windowMenus }) == nil)
        }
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

    private func next(
        _ goal: String, _ done: [String], app: String = "Test", menus: [Element], model: SilentModel = SilentModel()
    ) throws -> NextStep {
        try planNextStep(goal: goal, done: done, elements: [], appName: app, model: model, menus: { menus }).step
    }

    @Test("The same move can be asked for twice")
    func windowMovedTwice() throws {
        let goal = "open Safari and maximize the window and then open Calculator and maximize the window"
        let one = ["open Safari", "click Fill"]
        let open = try next(goal, one, app: "Safari", menus: windowMenus)
        guard case .open(let app) = open else { Issue.record("\(open)"); return }
        #expect(app.name == "Calculator")
        let two = one + ["open Calculator"]
        let again = try next(goal, two, app: "Calculator", menus: windowMenus)
        guard case .click(let element) = again else { Issue.record("\(again)"); return }
        #expect(element.label == "Fill")
        let end = try next(goal, two + ["click Fill"], app: "Calculator", menus: windowMenus)
        guard case .complete = end else { Issue.record("\(end)"); return }
    }

    @Test("A move done with the app's own control is done", arguments: [
        ("maximize the window", "click Maximize"), ("center this window", "click Center Window"),
        ("maximize the window", "click Zoom"), ("put the window in the middle", "click Center Window"),
        ("put the window on the left half", "click Move Window to Left Side of Screen"),
        ("snap the window to the right", "click Tile Window to Right of Screen"),
    ])
    func ownControlEnds(goal: String, step: String) throws {
        let end = try next(goal, [step], menus: [])
        guard case .complete = end else { Issue.record("\(end)"); return }
    }

    @Test("A click for an earlier part is not the move", arguments: [
        ("click left and then move the window to the left", "click Left", "Left"),
        ("center the text and then center the window", "click Center", "Center"),
        ("go back and then put the window back", "click Back", "Return to Previous Size"),
        ("select the left column and then move the window to the left", "click Left Column", "Left"),
    ])
    func earlierClickIsNoMove(goal: String, step: String, expected: String) throws {
        let move = try next(goal, [step], menus: windowMenus)
        guard case .click(let element) = move else { Issue.record("\(move)"); return }
        #expect(element.label == expected)
        #expect(element.menu?.first == "Window")
        let end = try next(goal, [step, "click \(expected)"], menus: windowMenus)
        guard case .complete = end else { Issue.record("\(end)"); return }
    }

    @Test("The next app's own button of the same name is clicked too, once")
    func ownButtonInTwoApps() throws {
        let goal = "open Safari and maximize the window and then open Calculator and maximize the window"
        let button = Element(
            id: "A", role: "AXButton", label: "Maximize", x: 0, y: 0, width: 9, height: 9, enabled: true
        )
        let model = SilentModel()
        model.pick = "Maximize"
        func next(_ done: [String]) throws -> NextStep {
            try planNextStep(goal: goal, done: done, elements: [button], appName: "Calculator", model: model).step
        }
        let two = ["open Safari", "click Maximize", "open Calculator"]
        let again = try next(two)
        guard case .click(let element) = again else { Issue.record("\(again)"); return }
        #expect(element.label == "Maximize")
        let end = try next(two + ["click Maximize"])
        guard case .complete = end else { Issue.record("\(end)"); return }
    }

    @Test("\"Put the window on the left\" carries no text to type")
    func windowIsNoText() throws {
        let model = SilentModel()
        model.reply = "window"
        let step = try next("open the budget and put the window on the left", ["click Budget"], menus: windowMenus, model: model)
        guard case .click(let element) = step else { Issue.record("\(step)"); return }
        #expect(element.label == "Left")
    }
}
