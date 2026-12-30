import Foundation
import Testing
import SkyfallCore
@testable import SkyfallSession

@Suite(.serialized) struct ConfirmedControlTests {
    private let button = "AXButton|View cart|100|100|80|20"
    private let field = "AXTextField|Recherche|100|150|80|20"

    private func preview(_ task: String, in h: LiveHarness) async throws {
        h.driver.confirmRoutineActions = true
        h.driver.targetWaitMs = 0
        h.enableLive()
        h.driver.submitRequest(task)
        try await h.collector.waitUntil { events in
            events.lastResponse() != nil || events.contains { if case .confirmRequest = $0 { true } else { false } }
        }
        try #require(h.session.snapshot.confirming)
        #expect(!h.postedAnything())
    }

    private func confirm(_ h: LiveHarness) async throws {
        h.tap.firePhysical(type: .leftMouseDown)
        try #require(h.session.confirmPendingRequest())
        try await h.collector.waitUntil { $0.lastResponse() != nil }
    }

    @Test(arguments: ["Click View cart", "Type hello", "Escribe hola", "Wpisz witaj"])
    func anotherMatchAppearsDuringConfirmation(_ task: String) async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".txt")
        defer { try? FileManager.default.removeItem(at: file) }
        try [button, field].joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        let elements = try parseTreeFile(file)
        let h = LiveHarness(tree: file, elements: elements, appName: "Safari", model: FakeModel())
        h.driver.frontAppOverride = FrontAppInfo(name: "Safari", bundleId: "com.apple.Safari")
        try await preview(task, in: h)
        let target = try #require(elements.first { $0.role == (task == "Click View cart" ? "AXButton" : "AXTextField") })
        var twin = target
        twin.y += 140
        h.probe.setElements(elements + [twin])
        try await confirm(h)
        #expect(h.collector.all.lastResponse() == .cancelled)
        #expect(!h.postedAnything())
    }

    @Test func recheckKeepsOnlyTheSameButtonInTheSameDialog() throws {
        var ok = Element(id: "A", role: "AXButton", label: "OK", x: 30, y: 40, width: 60, height: 20, enabled: true)
        ok.dialog = "Continue?"
        let control = try #require(RequiredControl.confirmed(.click(element: ok, x: 60, y: 50)))
        var moved = ok
        moved.x += 5
        #expect(control.recheck(ok, in: [moved])?.x == moved.x)
        var twin = ok
        twin.label = "Ok"
        twin.y += 80
        #expect(control.recheck(ok, in: [ok, twin]) == nil)
        twin.enabled = false
        #expect(control.recheck(ok, in: [ok, twin]) != nil)
        moved.dialog = "Delete the file?"
        #expect(control.recheck(ok, in: [moved]) == nil)
        #expect(control.recheck(ok, in: []) == nil)
    }

    @Test func aMatchThatWasThereBeforeIsNoReasonToCancel() throws {
        let first = Element(id: "A", role: "AXButton", label: "Delete", x: 30, y: 40, width: 60, height: 20, enabled: true)
        let control = try #require(RequiredControl.confirmed(.click(element: first, x: 60, y: 50)))
        var second = first
        second.y += 80
        var third = first
        third.y += 160
        #expect(control.recheck(first, in: [first, second], before: [first, second])?.y == first.y)
        #expect(control.recheck(second, in: [first, second], before: [first, second])?.y == second.y)
        // One went, another came: still a new one.
        #expect(control.recheck(first, in: [first, third], before: [first, second]) == nil)
        #expect(control.recheck(first, in: [first, second, third], before: [first, second]) == nil)
        // The chosen one went.
        #expect(control.recheck(first, in: [second], before: [first, second]) == nil)
    }

    @Test func aNamedFieldMustStillBeUniqueAndSafe() throws {
        let field = Element(id: "A", role: "AXTextField", label: "Search", x: 30, y: 40, width: 60, height: 20, enabled: true)
        let control = try #require(RequiredControl.confirmed(.type(text: "hello", into: field)))
        #expect(control.recheck(field, in: [field]) != nil)
        var other = field
        other.role = "AXTextArea"
        other.y += 60
        #expect(control.recheck(field, in: [field, other]) == nil)
        other.label = "Title"
        #expect(control.recheck(field, in: [field, other]) != nil)
        other.role = SECURE_TEXT_ROLE
        #expect(control.recheck(field, in: [other]) == nil)
    }
}
