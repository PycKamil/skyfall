import Foundation
import Synchronization
import Testing
@testable import SkyfallCore
@testable import SkyfallSession

// ---------------------------------------------------------------------------
// The live loop through its own planner: only the model's replies are
// scripted. Everything after them is the production path.
// ---------------------------------------------------------------------------

@Suite struct LiveLoopTests {
    private func control(_ label: String, _ role: String, y: Double) -> Element {
        Element(id: "?", role: role, label: label, x: 100, y: y, width: 80, height: 20, enabled: true)
    }

    private var screen: [Element] {
        [
            control("New Note", "AXButton", y: 100), control("Title", "AXTextField", y: 140),
            control("Body", "AXTextArea", y: 180), control("Share", "AXButton", y: 220),
            control("Remove", "AXButton", y: 260),
        ]
    }

    /// The first step clicks the element labelled `first`; a planned step
    /// picks the label next in `picks`, and nothing once they run out. `payload` is the model's reading of the
    /// text to type.
    private func harness(
        first: String = "New Note", picks: [String] = [], payload: String = "none",
        elements: [Element]? = nil
    ) throws -> (LiveHarness, FakeModel) {
        let model = FakeModel()
        let remaining = Picks(picks)
        model.generateReply = payload
        let elements = elements ?? screen
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-loop-\(UUID().uuidString).txt")
        try elements.map { "\($0.role)|\($0.label)|\($0.x)|\($0.y)|\($0.width)|\($0.height)" }
            .joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        let harness = LiveHarness(tree: url, elements: elements, appName: "Notepad", model: model)
        let poster = harness.poster
        model.picker = { options, _ in
            let wanted = poster.events.isEmpty ? first : remaining.next()
            return options.firstIndex { $0.label == wanted }
        }
        harness.enableLive()
        return (harness, model)
    }

    private final class Picks: @unchecked Sendable {
        private var left: [String]
        init(_ picks: [String]) { left = picks }
        func next() -> String? { left.isEmpty ? nil : left.removeFirst() }
    }

    private func run(_ harness: LiveHarness, _ request: String) async throws -> ResponseStatus? {
        harness.driver.submitRequest(request)
        try await harness.collector.waitUntil(timeout: 15) { $0.lastResponse() != nil }
        return harness.collector.all.lastResponse()
    }

    private func statuses(_ harness: LiveHarness) -> [String] {
        harness.collector.all.compactMap { if case .statusText(let text) = $0 { return text }; return nil }
    }

    private func speculation(_ harness: LiveHarness) -> String? {
        harness.driver.timeline?.speculation ?? harness.driver.completedTimelineRecords.last?.speculation
    }

    private func texts(_ harness: LiveHarness) -> [String] {
        harness.poster.events.filter { $0.hasPrefix("text ") }
    }

    // MARK: Verifying typed text

    /// A bare "type" must have an unambiguous destination before we
    /// can exercise delivery. The default screen has both Title and Body.
    private func documentHarness() throws -> LiveHarness {
        try harness(elements: [control("Document", "AXTextArea", y: 180)]).0
    }

    @Test("A focus notification cannot make dropped keystrokes count as done")
    func droppedTyping() async throws {
        let harness = try documentHarness()
        harness.driver.readTypingField = { _, _ in .init(value: "private draft with hello") }
        #expect(try await run(harness, "type hello") == .failed)
        #expect(texts(harness) == ["text hello"])
        #expect(!statuses(harness).contains("Done"))
        #expect(harness.session.snapshot.undoOffer == nil)
        let log = harness.log.entries()
        #expect(log.last?.result.hasPrefix("failed") == true)
        #expect(!String(describing: log).contains("private draft"))
    }

    @Test("A search submits only after the field reflects the query", arguments: ["", "red", "red shoes"])
    func typingBeforeReturn(_ value: String) async throws {
        let (harness, _) = try harness(elements: [control("Search", "AXTextField", y: 100)])
        // Return in a search field needs no confirmation.
        harness.driver.focusedFieldProvider = { FocusedField(role: "AXTextField", label: "Search") }
        harness.driver.readTypingField = { [poster = harness.poster] field, _ in
            #expect(field.label == "Search")
            return .init(value: poster.events.contains("text red shoes") ? value : "")
        }
        let status = try await run(harness, "search for red shoes")
        let landed = value == "red shoes"
        #expect(status == (landed ? .completed : .failed))
        #expect(texts(harness) == ["text red shoes"])
        #expect(harness.poster.events.contains("keyDown return") == landed)
    }

    @Test("A planned note cannot finish on typing history alone")
    func droppedPlannedTyping() async throws {
        let (harness, _) = try harness(payload: "Fresh milk")
        harness.driver.readTypingField = { _, _ in .init(value: "") }
        #expect(try await run(harness, "Make me a note that says fresh milk") == .failed)
        #expect(texts(harness) == ["text fresh milk"])
        #expect(!statuses(harness).contains("Done"))
    }

    @Test("A changed field can finish a note without a notification or a new label")
    func quietPlannedTyping() async throws {
        let (harness, _) = try harness(payload: "Fresh milk")
        harness.driver.liveEventPostedHook = { [probe = harness.probe] action, _, _ in
            if case .click = action { probe.ack() }
        }
        harness.driver.readTypingField = { [poster = harness.poster] _, _ in
            .init(value: poster.events.contains("text fresh milk") ? "fresh milk" : "")
        }
        #expect(try await run(harness, "Make me a note that says fresh milk") == .completed)
        #expect(texts(harness) == ["text fresh milk"])
        #expect(statuses(harness).last == "Done")
    }

    @Test("A slow field is read again without typing twice")
    func lateTyping() async throws {
        let harness = try documentHarness()
        let reads = CounterBox()
        harness.driver.readTypingField = { [poster = harness.poster] _, _ in
            if poster.events.contains("text hello") { reads.increment() }
            return .init(value: reads.current < 2 ? "" : "hello")
        }
        #expect(try await run(harness, "type hello") == .completed)
        #expect(reads.current == 2)
        #expect(texts(harness) == ["text hello"])
        #expect(harness.session.snapshot.undoOffer?.kind == .typing)
    }

    @Test("Replacing the selected text with itself can leave the value unchanged")
    func replaceIdenticalTyping() async throws {
        let harness = try documentHarness()
        harness.driver.readTypingField = { [poster = harness.poster] _, selection in
            #expect(selection == "hello")
            return .init(value: "hello", selection: poster.events.contains("text hello") ? "" : "hello")
        }
        #expect(try await run(harness, "type hello") == .completed)
        #expect(texts(harness) == ["text hello"])
    }

    @Test("A field lost after typing differs from one that never offered a value", arguments: [true, false])
    func unreadableTyping(_ readableBefore: Bool) async throws {
        let harness = try documentHarness()
        harness.driver.readTypingField = { [poster = harness.poster] _, _ in
            readableBefore && !poster.events.contains("text hello") ? .init(value: "") : nil
        }
        let status = try await run(harness, "type hello")
        #expect(status == (readableBefore ? .failed : .completed))
        #expect(texts(harness) == ["text hello"])
    }

    @Test("Taking over during a field read never repeats or skips past unchecked typing", arguments: [false, true])
    func interruptTyping(_ afterPost: Bool) async throws {
        let harness = try documentHarness()
        let reads = CounterBox()
        harness.driver.readTypingField = { [tap = harness.tap, poster = harness.poster] _, _ in
            reads.increment()
            if reads.current == (afterPost ? 2 : 1) { tap.firePhysical(type: .scrollWheel) }
            return .init(value: poster.events.contains("text hello") ? "hello" : "")
        }
        harness.driver.submitRequest("type hello")
        try await harness.collector.waitUntil {
            $0.contains { if case .livePaused(.some) = $0 { true } else { false } }
        }
        #expect(texts(harness).count == (afterPost ? 1 : 0))
        harness.session.resumeLiveRequest()
        try await harness.collector.waitUntil { $0.lastResponse() != nil }
        #expect(harness.collector.all.lastResponse() == (afterPost ? .cancelled : .completed))
        #expect(texts(harness) == ["text hello"])
    }

    @Test("A focus change during the first field read stops the keystrokes")
    func focusMovesWhileReading() async throws {
        let harness = try documentHarness()
        let reads = CounterBox()
        harness.driver.focusedFieldProvider = {
            reads.current == 0 ? FocusedField(role: "AXTextArea", label: "Document")
                : FocusedField(role: "AXTextField", label: "Search")
        }
        harness.driver.readTypingField = { _, _ in
            reads.increment()
            return .init(value: "")
        }
        #expect(try await run(harness, "type hello") == .failed)
        #expect(reads.current == 1)
        #expect(texts(harness).isEmpty)
        #expect(harness.session.snapshot.undoOffer == nil)
    }

    // MARK: Planning

    @Test("A French request to point never lets the planner pick a button", arguments: [0, 1, 2])
    func frenchPointDoesNotClick(_ count: Int) async throws {
        let carts = (0..<count).map { control("Panier", "AXButton", y: 300 + Double($0 * 40)) }
        let (harness, model) = try harness(elements: screen + carts)
        _ = try await run(harness, "Montre-moi mon panier")
        #expect(harness.collector.all.lastProposedAction()?.kind == (count == 1 ? .point : .ask))
        #expect(!harness.postedAnything())
        #expect(model.decideCalls == 0)
    }

    @Test("A second action after a French point request still reaches the model")
    func frenchPointWithAnotherAction() async throws {
        let (harness, model) = try harness()
        _ = try await run(harness, "Montre-moi le panier puis clique sur New Note")
        #expect(model.decideCalls > 0)
    }

    @Test("When the two picks disagree the planner must leave the question to the user")
    func disagreedPick() async throws {
        let (harness, model) = try harness(elements: [
            control("Weather", "AXButton", y: 100), control("News", "AXButton", y: 140),
        ])
        model.picker = nil
        model.decideResult = ModelDecision(index: 0, p: 0.97)
        model.shuffledResult = ModelDecision(index: 1, p: 0.97)
        _ = try await run(harness, "Open the weather forecast")
        #expect(isYesNoQuestion(harness.collector.all.lastProposedAction()?.question ?? ""))
        #expect(!harness.postedAnything())
    }

    @Test("When the two picks disagree the planner may still take another first step")
    func disagreedPickOpensAnother() async throws {
        let (harness, model) = try harness(elements: [
            control("New Message", "AXButton", y: 100), control("Flight confirmation", "AXRow", y: 140),
        ])
        model.picker = nil
        model.decideQueue = [ModelDecision(index: 0, p: 0.97)]
        model.shuffledQueue = [ModelDecision(index: 1, p: 0.97)]
        model.decideResult = ModelDecision(index: 1, p: 0.97)
        model.shuffledResult = model.decideResult
        _ = try await run(harness, "Forward the flight confirmation to Dana")
        #expect(harness.poster.events.first { $0.hasPrefix("mouseDown") } == "mouseDown 140,150")
        #expect(!harness.poster.events.contains("mouseDown 140,110"))
    }


    private func askedAboutNewNote() async throws -> LiveHarness {
        let (harness, model) = try harness(payload: "hello")
        model.picker = nil
        model.decideQueue = [ModelDecision(index: 0, p: 0.97)]
        model.shuffledQueue = [ModelDecision(index: 1, p: 0.97)]
        _ = try await run(harness, "Create a note that says hello")
        #expect(harness.collector.all.lastProposedAction()?.question?.hasPrefix("Did you mean New Note?") == true)
        #expect(!harness.postedAnything())
        return harness
    }

    private func accept(_ harness: LiveHarness) async throws {
        try #require(harness.driver.answerQuestion(yes: true))
        try await harness.collector.waitUntil { events in
            events.filter { if case .responseDone = $0 { true } else { false } }.count == 2
        }
    }

    @Test("Yes to New Note after the picks disagree continues the original request")
    func confirmedFirstStep() async throws {
        let harness = try await askedAboutNewNote()
        try await accept(harness)
        #expect(harness.collector.all.lastResponse() == .completed)
        expectNote(harness)
    }

    @Test("Yes cannot pick a missing control or choose between two controls", arguments: [false, true])
    func changedBeforeYes(duplicate: Bool) async throws {
        let harness = try await askedAboutNewNote()
        let tree = duplicate
            ? "AXButton|New Note|100|100|80|20\nAXButton|New Note|100|140|80|20"
            : "AXButton|Share|100|100|80|20"
        try tree.write(to: harness.treeURL, atomically: true, encoding: .utf8)
        try await accept(harness)
        #expect(!harness.postedAnything())
        let action = harness.collector.all.lastProposedAction()
        if duplicate {
            #expect(twinLabel(inQuestion: action?.question ?? "") == "New Note")
        } else {
            #expect(action?.kind == .decline)
        }
    }

    @Test("A second pick cannot replace the question about two controls called Save")
    func ambiguousPick() async throws {
        let (harness, model) = try harness(elements: [
            control("Save", "AXButton", y: 100), control("Save", "AXButton", y: 140),
            control("News", "AXButton", y: 180),
        ])
        model.picker = nil
        model.shuffledResult = ModelDecision(index: 0, p: 0.97)
        model.decideQueue = [model.shuffledResult]
        model.decideResult = ModelDecision(index: 2, p: 0.97)
        _ = try await run(harness, "Click Save")
        #expect(twinLabel(inQuestion: harness.collector.all.lastProposedAction()?.question ?? "") == "Save")
        #expect(!harness.postedAnything())
        #expect(model.decideCalls == 1)
    }

    @Test("An unsure router still lets the planner start a note")
    func unsureRouter() async throws {
        let (harness, model) = try harness(payload: "hello")
        model.routeDecision = RouteDecision(route: .ask, p: 0.99)
        _ = try await run(harness, "Create a note that says hello")
        #expect(harness.poster.events.contains("mouseDown 140,110"))
    }

    @Test("A click can start a note even when it cannot finish the request")
    func unverifiedFirstStep() async throws {
        let (harness, model) = try harness(payload: "hello")
        model.routeDecision = RouteDecision(route: .click, p: 0.3)
        model.verification = VerifyResult(text: "no", pYes: 0.1, firstTokenMs: 0, totalMs: 0)
        #expect(try await run(harness, "Create a note that says hello") == .completed)
        #expect(model.verifiedLabels == ["New Note"])
        expectNote(harness)
    }

    @Test("An uncertain second pick of the same control still lets the planner start a note")
    func weakSecondPick() async throws {
        let (harness, model) = try harness(payload: "hello")
        model.picker = nil
        model.decideQueue = [ModelDecision(index: 0, p: 0.97)]
        model.shuffledQueue = [ModelDecision(index: 0, p: 0.3)]
        #expect(try await run(harness, "Create a note that says hello") == .completed)
        #expect(model.shuffledQueue.isEmpty)
        expectNote(harness)
    }

    private func expectNote(_ harness: LiveHarness) {
        let clicks = harness.poster.events.filter { $0.hasPrefix("mouseDown ") }
        #expect(clicks == ["mouseDown 140,110", "mouseDown 140,150"])
        #expect(texts(harness) == ["text hello"])
    }

    @Test("A planned step types the user's text into a field, then finishes")
    func typesAndFinishes() async throws {
        let (harness, _) = try harness(payload: "Fresh milk")
        #expect(try await run(harness, "Make me a note that says fresh milk") == .completed)
        // The request's own spelling, not the model's.
        #expect(texts(harness) == ["text fresh milk"])
        #expect(harness.poster.events.contains("mouseDown 140,150"))
        #expect(statuses(harness).last == "Done")
    }

    @Test("The planner asks once for the text of a new note")
    func notePayload() async throws {
        let (harness, model) = try harness(payload: "fresh milk")
        model.routeDecision = RouteDecision(route: .ask, p: 0.99)
        let goal = "Create a note that says Fresh Milk"
        #expect(try await run(harness, goal) == .completed)
        let clicks = harness.poster.events.filter { $0.hasPrefix("mouseDown ") }
        #expect(clicks == ["mouseDown 140,110", "mouseDown 140,150"])
        #expect(texts(harness) == ["text Fresh Milk"])
        #expect(model.generatedPrompts == [payloadPrompt(goal)])
    }

    @Test(
        "A spoken stop ends a running request, as the recognizer writes it",
        arguments: ["stop", "Stop.", "Wait.", "Wait,", "Cancel.", "Stop it.", "No, stop!", "Stop, stop, stop.", "Hold on.", "Never mind."]
    )
    func spokenStopEndsRequest(_ spoken: String) async throws {
        let (harness, model) = try harness(payload: "Fresh milk")
        // Still deciding when the stop comes, also on a slow machine: a step
        // that ran before it is none of its business.
        let gate = DispatchSemaphore(value: 0)
        model.gate = gate
        harness.driver.submitRequest("Make me a note that says fresh milk")
        harness.driver.processDecodedFinal(spoken, decodeMs: 0, started: 0)
        for _ in 0..<8 { gate.signal() }
        try await harness.collector.waitUntil(timeout: 15) { $0.lastResponse() != nil }
        #expect(harness.collector.all.lastResponse() == .cancelled)
        try await Task.sleep(nanoseconds: 200_000_000)
        #expect(!harness.postedAnything())
    }

    @Test("After a pause the plan goes on from what the user did")
    func plansOnFromTheUsersStep() async throws {
        let (harness, _) = try harness(payload: "Fresh milk")
        harness.driver.clickedControlProvider = { _ in ("New Note", 4242) }
        let seen = Mutex<[String]>([])
        harness.driver.screenFollowUpProvider = { _, history in
            seen.withLock { $0 = history }
            return .complete
        }
        harness.driver.holdForTyping(true)
        harness.driver.submitRequest("Make me a note that says fresh milk")
        try await harness.collector.waitUntil(timeout: 15) {
            $0.contains { if case .livePaused(.some) = $0 { true } else { false } }
        }
        harness.driver.holdForTyping(false)
        harness.tap.firePhysical(type: .leftMouseDown)
        harness.driver.waitForUserSteps()
        harness.session.resumeLiveRequest()
        try await harness.collector.waitUntil(timeout: 15) { $0.lastResponse() != nil }
        #expect(harness.collector.all.lastResponse() == .completed)
        #expect(seen.withLock { $0 } == ["click New Note"])
        #expect(!harness.postedAnything())
    }

    @Test("A spoken stop between two steps keeps the next one from running")
    func spokenStopBetweenSteps() async throws {
        let (harness, _) = try harness(payload: "Fresh milk")
        // Said right after the first click, before the next step is planned.
        harness.driver.liveEventPostedHook = { [unowned harness] _, _, _ in
            harness.driver.processDecodedFinal("Stop.", decodeMs: 0, started: 0)
        }
        harness.driver.submitRequest("Make me a note that says fresh milk")
        try await harness.collector.waitUntil(timeout: 15) { $0.lastResponse() != nil }
        #expect(harness.collector.all.lastResponse() == .cancelled)
        try await Task.sleep(nanoseconds: 200_000_000)
        #expect(harness.poster.events.contains("mouseDown 140,110"))
        #expect(texts(harness).isEmpty)
    }

    @Test(
        "Words that only contain a stop word do not stop",
        arguments: ["Stop the music.", "Don\u{2019}t stop.", "Cancel the meeting with Dana.", "Wait for the page to load.", "No.", "It.", ""]
    )
    func otherWordsDoNotStop(_ spoken: String) {
        #expect(!RequestGate.isStop(spoken))
    }

    /// A harness whose app has these commands in its closed menus, and the
    /// commands it was told to choose.
    private func menuHarness(_ labels: [String], in menu: [String] = ["File"]) throws -> (LiveHarness, Chosen) {
        let (harness, _) = try harness()
        let chosen = Chosen(labels, in: menu)
        harness.driver.menuCommandsProvider = { _ in chosen.offered }
        harness.driver.menuChooser = { chosen.choose($0); return true }
        return (harness, chosen)
    }

    private final class Chosen: @unchecked Sendable {
        private let lock = NSLock()
        private var labels: [String]
        private let menu: [String]
        private var names: [String] = []
        init(_ labels: [String], in menu: [String]) {
            self.labels = labels
            self.menu = menu
        }
        var all: [String] { lock.withLock { names } }
        func choose(_ command: Element) { lock.withLock { names.append(command.shownName) } }
        func offer(_ labels: [String]) { lock.withLock { self.labels = labels } }
        var offered: [Element] {
            lock.withLock { labels }.map {
                var command = Element(
                    id: "?", role: "AXMenuItem", label: $0, x: 40, y: 0, width: 40, height: 24, enabled: true
                )
                command.menu = menu
                return command
            }
        }
    }

    @Test("A menu command is chosen without the pointer")
    func menuCommandIsChosen() async throws {
        let (harness, chosen) = try menuHarness(["Export as PDF…", "Print…"])
        #expect(try await run(harness, "Export as PDF, please") == .completed)
        #expect(chosen.all == ["File › Export as PDF…"])
        #expect(!harness.postedAnything())
        #expect(statuses(harness).contains("Choosing File › Export as PDF…"))
    }

    @Test("The window is moved once, without the pointer")
    func windowIsMoved() async throws {
        let (harness, chosen) = try menuHarness(["Left", "Right"], in: ["Window", "Move & Resize"])
        #expect(try await run(harness, "Put this window on the left half of the screen") == .completed)
        #expect(chosen.all == ["Window › Move & Resize › Left"])
        #expect(!harness.postedAnything())
    }

    @Test("A menu command that is gone when its turn comes is not chosen")
    func menuCommandGone() async throws {
        let (harness, chosen) = try menuHarness(["Export as PDF…"])
        harness.driver.targetWaitMs = 100
        harness.driver.confirmRoutineActions = true
        harness.driver.submitRequest("Export as PDF")
        try await harness.collector.waitUntil {
            $0.contains { if case .confirmRequest = $0 { true } else { false } }
        }
        chosen.offer(["Print…"])
        harness.driver.processDecodedFinal("Yes.", decodeMs: 0, started: 0)
        try await harness.collector.waitUntil(timeout: 15) { $0.lastResponse() != nil }
        #expect(harness.collector.all.lastResponse() == .cancelled)
        #expect(chosen.all.isEmpty)
        #expect(!harness.postedAnything())
    }

    @Test("A menu command that deletes waits for a confirmation")
    func riskyMenuCommandWaits() async throws {
        let (harness, chosen) = try menuHarness(["Delete Note"])
        harness.driver.submitRequest("Delete note")
        try await harness.collector.waitUntil {
            $0.contains { if case .confirmRequest = $0 { true } else { false } }
        }
        #expect(chosen.all.isEmpty)
    }

    @Test("A planned step can open another app")
    func opensAnApp() async throws {
        let (harness, _) = try harness()
        let opened = FrontAppBox(pid: 0, name: "")
        harness.driver.liveAppOpener = { app in
            opened.set(pid: 1, name: app.name)
            harness.front.set(pid: 5001, name: app.name)
            harness.probe.ack()
            return LiveOpenedApp(ok: true, pid: 5001, message: "opened")
        }
        _ = try await run(harness, "Make me a note and afterwards go to calculator")
        #expect(opened.current.name == "Calculator")
    }

    @Test("Being stuck is reported as stopped, not done")
    func stuckIsNotDone() async throws {
        let (harness, _) = try harness()
        #expect(try await run(harness, "Make me a note that sings") == .cancelled)
        #expect(statuses(harness).last?.hasPrefix("Stopped") == true)
        #expect(harness.collector.all.lastProposedAction()?.kind == .decline)
    }

    @Test("Done after a click nothing answered is not accepted")
    func doneWithoutEffect() async throws {
        let (harness, _) = try harness()
        harness.autoAck = false
        #expect(try await run(harness, "Make me a note") == .cancelled)
        #expect(statuses(harness).last?.contains("did not change") == true)
    }

    @Test("Text the user never said is not typed")
    func inventedTextIsNotTyped() async throws {
        let (harness, _) = try harness(payload: "Dear Dana")
        #expect(try await run(harness, "Make me a note that says something polite") == .cancelled)
        #expect(texts(harness).isEmpty)
    }

    @Test("A planned destructive step the user never named needs the hardware confirmation")
    func destructiveStepIsIrreversible() async throws {
        var elements = screen
        elements[4].label = "Delete"
        let (harness, _) = try harness(picks: ["Delete"], elements: elements)
        harness.driver.submitRequest("Make me a fresh note")
        try await harness.collector.waitUntil(timeout: 15) { events in
            events.contains { if case .confirmRequest = $0 { return true }; return false }
        }
        #expect(!harness.driver.confirmPendingRequestByVoice())
        #expect(harness.poster.events.filter { $0.hasPrefix("mouseDown") }.count == 1)
    }

    // MARK: Settling and verification

    @Test("The next step waits until the notifications pause")
    func settleWaitsForQuiet() async throws {
        let (harness, _) = try harness()
        let lastAck = FrontAppBox(pid: 0, name: "")
        harness.driver.settleTimeoutMs = 1500
        // Far longer than the 40 ms between notifications: on a busy machine
        // those arrive late.
        harness.driver.settleQuietMs = 400
        harness.driver.settleNoisyMs = 5000
        harness.driver.liveEventPostedHook = { _, _, _ in
            harness.probe.ack()
            Task {
                for _ in 0..<4 {
                    try? await Task.sleep(nanoseconds: 40_000_000)
                    harness.probe.ack()
                }
                lastAck.set(pid: 1, name: "finished")
            }
        }
        let walksBefore = CounterBox()
        harness.driver.screenFollowUpProvider = { _, _ in
            if lastAck.current.pid == 1 { walksBefore.increment() }
            return .complete
        }
        #expect(try await run(harness, "Make me a note") == .completed)
        #expect(walksBefore.current == 1)
    }

    @Test("Key presses check the front app without walking its tree")
    func keysSkipTheWalk() async throws {
        let (harness, _) = try harness()
        #expect(try await run(harness, "press 7") == .completed)
        #expect(harness.probe.freshTreeCount == 0)
        #expect(harness.poster.events.contains("keyDown 7"))
    }

    @Test("Keys are not sent to another app that came to the front")
    func keysStillCheckTheApp() async throws {
        let (harness, _) = try harness()
        harness.front.set(pid: 77, name: "Mail")
        #expect(try await run(harness, "press 7") == .cancelled)
        #expect(!harness.postedAnything())
    }

    @Test("A where-question that finds nothing is not turned into a click")
    func whereStaysAQuestion() async throws {
        // The planner would pick Share; the request only asked where it is.
        let (harness, _) = try harness(first: "Share", picks: ["Share"])
        _ = try await run(harness, "where is the sharing")
        #expect(!harness.postedAnything())
    }

    @Test("A where-question that goes on to an action still reaches the planner")
    func whereWithAnActionStillActs() async throws {
        let (harness, _) = try harness(first: "Share", picks: ["Share"])
        _ = try await run(harness, "where is the sharing and click it")
        #expect(harness.postedAnything())
    }

    @Test("A target that appears a moment later is still used")
    func lateTargetIsAwaited() async throws {
        let (harness, _) = try harness()
        harness.probe.setElements([])
        let elements = screen
        Task {
            try? await Task.sleep(nanoseconds: 150_000_000)
            harness.probe.setElements(elements)
        }
        #expect(try await run(harness, "Make me a note") == .completed)
    }

    // MARK: Speculation and loading

    @Test("Instant commands run while no model is available")
    func instantWithoutModel() async throws {
        let (harness, _) = try harness()
        harness.driver.modelOverride = nil
        #expect(try await run(harness, "scroll down") == .completed)
        #expect(harness.poster.events.contains { $0.hasPrefix("scroll down") })
    }

    private func speculate(_ harness: LiveHarness, _ text: String) async throws -> ResponseStatus? {
        harness.driver.speculativeDecide = true
        harness.driver.handleDecodedPartial(text, decodeMs: 1, started: 0)
        harness.driver.handleDecodedPartial(text, decodeMs: 1, started: 1)
        return try await run(harness, text)
    }

    @Test("A speculative decision on a large screen is reused without a false confirmation")
    func speculationOnLargeScreen() async throws {
        let large = (0..<90).map { control("Row \($0)", "AXButton", y: Double($0)) }
        let (harness, model) = try harness(first: "Row 3", elements: large)
        harness.session.setActingPolicy(.showOnly)
        #expect(try await speculate(harness, "Open the weather forecast") == .completed)
        #expect(speculation(harness) == "hit")
        #expect(model.decideCalls == 1)
        #expect(harness.collector.all.lastProposedAction()?.needsConfirmation == false)
    }

    @Test("A request that needs vision is decided again after a speculation")
    func speculationNeverReplacesVision() async throws {
        let (harness, model) = try harness()
        harness.session.setActingPolicy(.showOnly)
        harness.driver.visionImageOverride = SkyfallCore.repoRoot()
            .appendingPathComponent("tests/fixtures/bench-ui.png")
        model.picker = { _, _ in nil }
        #expect(try await speculate(harness, "Open the cat photo") == .completed)
        #expect(speculation(harness) == "miss")
        #expect(harness.collector.all.lastProposedAction()?.stage == .vision)
    }
}
