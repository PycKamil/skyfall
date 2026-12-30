import Foundation
import Synchronization
import Testing
import SkyfallCore
@testable import SkyfallSession

@Suite(.serialized) struct ControlActionTests {
    private final class Recorder: Sendable {
        let storage = Mutex<[PlannedAction]>([])
        var actions: [PlannedAction] { storage.withLock { $0 } }
    }

    private let recorder = Recorder()
    private let button = "AXButton|View cart|100|100|80|20"
    private let field = "AXTextField|Recherche|100|150|80|20"
    private let address = "AXTextField|Barre d’adresse et de recherche|100|50|80|20"

    private func fixture(_ rows: [String], model: FakeModel = FakeModel()) throws -> LiveHarness {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".txt")
        try rows.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        let h = LiveHarness(tree: file, elements: try parseTreeFile(file), appName: "Safari", model: model)
        h.driver.frontAppOverride = FrontAppInfo(name: "Safari", bundleId: "com.apple.Safari")
        h.driver.targetWaitMs = 0
        h.driver.performRequiredControl = { [recorder] action, pid in
            guard pid == 4242 else { return false }
            recorder.storage.withLock { $0.append(action) }
            return true
        }
        h.enableLive()
        return h
    }

    private func preview(_ task: String, in h: LiveHarness) async throws {
        h.driver.submitRequest(task)
        try await h.collector.waitUntil { events in
            events.lastResponse() != nil || events.contains { if case .confirmRequest = $0 { true } else { false } }
        }
        let action = try #require(h.collector.all.lastProposedAction())
        #expect(action.stage == .rule)
        try #require(action.needsConfirmation && h.session.snapshot.confirming)
        #expect(recorder.actions.isEmpty)
        #expect(!h.postedAnything())
    }

    private func confirm(_ h: LiveHarness) async throws {
        h.tap.firePhysical(type: .leftMouseDown)
        try #require(h.session.confirmPendingRequest())
        try await h.collector.waitUntil { $0.lastResponse() != nil }
    }

    @Test(arguments: ["Clique sur le bouton View cart.", "Tape essai", "Cherche essai"])
    func ouiConfirmsRoutineActions(_ task: String) async throws {
        let h = try fixture([button, address, field])
        defer { try? FileManager.default.removeItem(at: h.treeURL) }
        try await preview(task, in: h)
        h.driver.processDecodedFinal("Oui.", decodeMs: 0, started: 0)
        try await h.collector.waitUntil { $0.lastResponse() != nil }
        #expect(h.collector.all.lastResponse() == .completed)
        #expect(h.log.entries().map(\.confirmed) == [.yes])
        #expect(recorder.actions.count == 1)
        #expect(!h.postedAnything())
    }

    @Test func nonCancelsTyping() async throws {
        let h = try fixture([field])
        defer { try? FileManager.default.removeItem(at: h.treeURL) }
        try await preview("Tape Bonjour", in: h)
        h.driver.processDecodedFinal("Non.", decodeMs: 0, started: 0)
        try await h.collector.waitUntil { $0.lastResponse() != nil }
        #expect(h.collector.all.lastResponse() != .completed)
        #expect(recorder.actions.isEmpty)
        #expect(!h.postedAnything())
    }

    @Test func sendingStillNeedsAClick() async throws {
        let h = try fixture(["AXButton|Envoyer|100|100|80|20"])
        defer { try? FileManager.default.removeItem(at: h.treeURL) }
        try await preview("Clique sur le bouton Envoyer, s’il te plaît.", in: h)
        #expect(h.driver.consumeAnswer("Oui."))
        #expect(h.session.snapshot.confirming)
        #expect(recorder.actions.isEmpty)
        try await confirm(h)
        #expect(h.log.entries().map(\.confirmed) == [.click])
        #expect(recorder.actions.count == 1)
        #expect(!h.postedAnything())
    }

    @Test(arguments: ["Tape Test puis envoie", "Cherche des chats sur Google", "Clique sur le bouton Absent",
                      "tape a note to Ana", "Tape entrée", "Tape essai"])
    func aMissStillReachesTheModel(_ request: String) async throws {
        let model = FakeModel()
        // Only the planner calls decide after the router answered with a question.
        model.routeDecision = RouteDecision(route: .ask, p: 0.95)
        let h = try fixture([button], model: model)
        defer { try? FileManager.default.removeItem(at: h.treeURL) }
        h.driver.submitRequest(request)
        try await h.collector.waitUntil { $0.lastResponse() != nil }
        #expect(model.decideCalls > 0)
        #expect(recorder.actions.isEmpty)
        #expect(!h.postedAnything())
    }

    @Test func confirmedButton() async throws {
        let h = try fixture([button, field])
        defer { try? FileManager.default.removeItem(at: h.treeURL) }
        try await preview("Clique sur le bouton View cart", in: h)
        try await confirm(h)
        #expect(h.collector.all.lastResponse() == .completed)
        #expect(!h.postedAnything())
        #expect(recorder.actions.count == 1)
        guard case .click(let e, _, _)? = recorder.actions.first else { Issue.record("Expected a click"); return }
        #expect(e.label == "View cart")
        #expect(h.log.entries().map(\.confirmed) == [.click])
    }

    @Test(arguments: ["Tape Café de l’Île.", "Cherche Café de l’Île."])
    func confirmedText(task: String) async throws {
        let h = try fixture([address, field])
        defer { try? FileManager.default.removeItem(at: h.treeURL) }
        try await preview(task, in: h)
        try await confirm(h)
        #expect(h.collector.all.lastResponse() == .completed)
        #expect(!h.postedAnything())
        #expect(recorder.actions.count == 1)
        guard case .type(let text, let field)? = recorder.actions.first else { Issue.record("Expected text"); return }
        #expect(field?.label == "Recherche")
        #expect(text == "Café de l’Île.")
        #expect(h.log.entries().map(\.confirmed) == [.click])
    }

    /// Kamil's two "View cart" buttons, each under the name of its product.
    @Test func theAnswerAboutTwoButtonsPicksOne() async throws {
        let model = FakeModel()
        model.picker = { elements, _ in elements.firstIndex { $0.label == "View cart" } }
        let h = try fixture([
            "AXLink|Owala Travel Cup|100|100|190|40", "AXButton|View cart|100|200|190|24",
            "AXLink|YETI Rambler Tumbler|320|100|190|40", "AXButton|View cart|320|200|190|24",
        ], model: model)
        defer { try? FileManager.default.removeItem(at: h.treeURL) }
        h.driver.screenFollowUpProvider = { _, _ in .complete }
        h.driver.submitRequest("Clique sur le bouton View cart")
        try await h.collector.waitUntil { $0.lastResponse() != nil }
        #expect(twinLabel(inQuestion: h.collector.all.lastProposedAction()?.question ?? "") == "View cart")
        #expect(!h.postedAnything())
        h.driver.submitRequest("le YETI")
        try await h.collector.waitUntil { events in
            events.filter { if case .responseDone = $0 { true } else { false } }.count == 2
        }
        #expect(h.collector.all.lastProposedAction()?.point?.x == 415)
        #expect(h.collector.all.lastResponse() == .completed)
    }

    @Test(arguments: ["cherche du café", "tape du café", "clique sur le bouton View cart"])
    func aSecondStepIsConfirmedToo(_ step: String) async throws {
        let h = try fixture([button, address, field])
        defer { try? FileManager.default.removeItem(at: h.treeURL) }
        h.driver.liveSettings.allowApp(bundleId: "test.fixture", name: "Safari")
        h.driver.confirmRoutineActions = false
        h.driver.liveAppOpener = { _ in LiveOpenedApp(ok: true, pid: 4242, message: "opened") }
        h.driver.screenFollowUpProvider = { _, _ in .complete }
        h.driver.submitRequest("open Safari and " + step)
        try await h.collector.waitUntil { events in
            events.lastResponse() != nil || events.contains { if case .confirmRequest = $0 { true } else { false } }
        }
        try #require(h.session.snapshot.confirming)
        #expect(recorder.actions.isEmpty)
        h.driver.processDecodedFinal("Oui.", decodeMs: 0, started: 0)
        try await h.collector.waitUntil { $0.lastResponse() != nil }
        #expect(h.collector.all.lastResponse() == .completed)
        #expect(recorder.actions.count == 1)
        #expect(!h.postedAnything())
    }

    /// A question of this rule could not be answered, so it asks none.
    @Test(arguments: ["Tape essai", "Cherche essai"])
    func severalFieldsAreLeftToTheModel(task: String) async throws {
        let model = FakeModel()
        model.routeDecision = RouteDecision(route: .ask, p: 0.95)
        let h = try fixture([field, "AXTextField|Recherche|100|250|80|20"], model: model)
        defer { try? FileManager.default.removeItem(at: h.treeURL) }
        h.driver.submitRequest(task)
        try await h.collector.waitUntil { $0.lastResponse() != nil }
        #expect(model.decideCalls > 0)
        #expect(recorder.actions.isEmpty)
        #expect(!h.postedAnything())
    }

    /// The body of a new message: it has the cursor, and no name to list it by.
    private var messageBody: Element {
        var body = Element(
            id: "", role: "AXTextArea", label: "where the cursor is", x: 100, y: 300, width: 400, height: 200, enabled: true
        )
        body.isPointed = true
        return body
    }

    @Test(arguments: ["body", "subject"], ["stays", "moves", "leaves"])
    func textGoesToTheCursor(_ place: String, _ change: String) async throws {
        let h = try fixture(["AXTextField|À|100|100|400|20", "AXTextField|Objet|100|150|400|20"])
        defer { try? FileManager.default.removeItem(at: h.treeURL) }
        h.driver.frontAppOverride = FrontAppInfo(name: "Mail", bundleId: "com.apple.mail")
        let fields = try parseTreeFile(h.treeURL)
        let focus = Mutex<Element?>(place == "body" ? messageBody : fields[1])
        h.driver.focusedControlProvider = { focus.withLock { $0 } }
        try await preview("Tape Bonjour", in: h)
        if change == "moves" { focus.withLock { $0 = fields[0] } }
        if change == "leaves" { focus.withLock { $0 = nil } }
        try await confirm(h)
        #expect(!h.postedAnything())
        guard change == "stays" else {
            #expect(h.collector.all.lastResponse() == .cancelled)
            #expect(recorder.actions.isEmpty)
            return
        }
        #expect(h.collector.all.lastResponse() == .completed)
        #expect(recorder.actions.count == 1)
        guard case .type(let text, let into)? = recorder.actions.first else { Issue.record("Expected text"); return }
        #expect(text == "Bonjour")
        #expect(into?.y == (place == "body" ? 300 : 150))
    }

    @Test(arguments: ["Clique sur le bouton View cart", "Tape essai", "Cherche essai"])
    func missingReferenceNeverPostsMouseOrKeyboardEvents(task: String) async throws {
        let h = try fixture([button, field])
        defer { try? FileManager.default.removeItem(at: h.treeURL) }
        h.driver.performRequiredControl = AXActions.performRequiredControl
        try await preview(task, in: h)
        try await confirm(h)
        #expect(h.collector.all.lastResponse() != .completed)
        #expect(!h.postedAnything())
    }

    @Test(arguments: ["Clique sur le bouton View cart", "Tape essai", "Cherche essai"])
    func previewOnly(task: String) async throws {
        let h = try fixture([button, field])
        defer { try? FileManager.default.removeItem(at: h.treeURL) }
        h.session.setActingPolicy(.showOnly)
        h.driver.submitRequest(task)
        try await h.collector.waitUntil { $0.lastResponse() != nil }
        #expect(h.collector.all.lastProposedAction()?.stage == .rule)
        #expect(recorder.actions.isEmpty)
        #expect(!h.postedAnything())
    }

    @Test(arguments: ["cancel", "front", "duplicate", "missing", "disabled", "changed", "dialog", "blocked"])
    func buttonCannotBeReplaced(change: String) async throws {
        let h = try fixture([button])
        defer { try? FileManager.default.removeItem(at: h.treeURL) }
        try await preview("Clique sur le bouton View cart", in: h)
        var target = try #require(try parseTreeFile(h.treeURL).first)
        switch change {
        case "front": h.front.set(pid: 6789, name: "Other")
        case "duplicate":
            var twin = target
            twin.y += 100
            h.probe.setElements([target, twin])
        case "missing": h.probe.setElements([])
        case "disabled":
            target.enabled = false
            h.probe.setElements([target])
        case "dialog":
            target.dialog = "Continue?"
            h.probe.setElements([target])
        case "changed":
            target.label = "Pay"
            h.probe.setElements([target])
        case "blocked": h.driver.liveSettings.blockApp(bundleId: "test.fixture", name: "Safari")
        case "cancel": break
        default: Issue.record("Unknown change")
        }
        if change == "cancel" {
            h.session.cancelCurrentRequest()
            try await h.collector.waitUntil { $0.lastResponse() != nil }
        } else {
            try await confirm(h)
        }
        #expect(h.collector.all.lastResponse() == .cancelled)
        #expect(recorder.actions.isEmpty)
        #expect(!h.postedAnything())
    }

    @Test(arguments: ["duplicate", "secure", "dialog", "address", "front", "disabled", "secondField"])
    func typingFieldCannotBeReplaced(change: String) async throws {
        let h = try fixture([field])
        defer { try? FileManager.default.removeItem(at: h.treeURL) }
        try await preview("Tape essai", in: h)
        var elements = try parseTreeFile(h.treeURL)
        switch change {
        case "duplicate":
            var twin = elements[0]
            twin.y += 100
            elements.append(twin)
        case "secure": elements[0].role = SECURE_TEXT_ROLE
        case "disabled": elements[0].enabled = false
        case "secondField":
            var other = elements[0]
            other.label = "Title"
            other.y += 60
            elements.append(other)
        case "address": elements[0].label = "Smart Search Field"
        case "dialog": elements[0].dialog = "Sign in"
        default: h.front.set(pid: 6789, name: "Other")
        }
        h.probe.setElements(elements)
        try await confirm(h)
        #expect(h.collector.all.lastResponse() == .cancelled)
        #expect(recorder.actions.isEmpty)
        #expect(!h.postedAnything())
    }
}
