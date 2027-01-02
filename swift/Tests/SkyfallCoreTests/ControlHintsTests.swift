import Foundation
import Testing
@testable import SkyfallCore

private let settings = "com.apple.systempreferences"

private func item(_ label: String, role: String = "AXButton") -> Element {
    Element(id: "?", role: role, label: label, x: 10, y: 10, width: 40, height: 20, enabled: true)
}

/// Answers one way while the rows have hints and another way without them.
private final class HintedModel: Model, @unchecked Sendable {
    let hinted: ModelDecision, plain: ModelDecision
    private(set) var calls = 0
    init(hinted: ModelDecision, plain: ModelDecision) { (self.hinted, self.plain) = (hinted, plain) }

    var name: String { "hinted" }
    var loadMs: Double { 0 }
    func ensureReady() throws -> Double { 0 }
    func prepare(_ elements: [ModelElement]) throws -> Double { 0 }
    func decide(_ elements: [ModelElement], task: String, shortlist: Int?) throws -> ModelDecision {
        calls += 1
        return elements.contains { $0.hint != nil } ? hinted : plain
    }
    func ground(image: URL, target: String) throws -> GroundPoint { throw SkyfallError("no picture") }
}

@Suite struct ControlHintsTests {
    @Test("an unsure pick without a hint is as sure as by names alone, and only when both agree")
    func secondLook() throws {
        let screen = [ModelElement(role: "AXButton", label: "Share", hint: "send files"), ModelElement(role: "AXRow", label: "Budget")]
        func ask(_ hinted: (Int?, Double), _ plain: (Int?, Double)) throws -> (Int?, Double, Int) {
            let model = HintedModel(
                hinted: ModelDecision(index: hinted.0, p: hinted.1), plain: ModelDecision(index: plain.0, p: plain.1)
            )
            let decision = try decideClick(model, screen, task: "rename the budget", threshold: 0.9)
            return (decision.index, decision.p, model.calls)
        }
        #expect(try ask((1, 0.64), (1, 0.92)) == (1, 0.92, 2))
        #expect(try ask((1, 0.64), (0, 0.99)) == (1, 0.64, 2))
        #expect(try ask((1, 0.95), (0, 0.99)) == (1, 0.95, 1))
        #expect(try ask((0, 0.64), (1, 0.99)) == (0, 0.64, 1))
        #expect(try ask((nil, 0.64), (1, 0.99)) == (nil, 0.64, 1))
    }

    @Test("a control is known by its app and its name")
    func lookup() {
        #expect(ControlHints.hint(role: "AXRow", label: "Displays", bundleId: settings)?.contains("resolution") == true)
        #expect(ControlHints.hint(role: "AXRow", label: "Wi\u{2011}Fi", bundleId: settings) != nil)
        #expect(ControlHints.hint(role: "AXButton", label: "Displays", bundleId: "com.apple.Notes") == nil)
        #expect(ControlHints.hint(role: "AXButton", label: "Displays", bundleId: "com.example.app") == nil)
    }

    @Test("what someone wrote and the menu bar get no hint")
    func contentIsLeftAlone() {
        #expect(ControlHints.hint(role: "AXButton", label: "Table", bundleId: "com.apple.Notes") != nil)
        for role in ["AXRow", "AXStaticText", "AXTextArea", "AXMenuBarItem"] {
            #expect(ControlHints.hint(role: role, label: "Table", bundleId: "com.apple.Notes") == nil)
        }
        #expect(ControlHints.hint(role: "AXMenuBarItem", label: "General", bundleId: settings) == nil)
    }

    @Test("the prompt says it after the name, and other rows stay as they were")
    func prompt() {
        let elements = [
            ModelElement(role: "AXRow", label: "Displays", hint: "screen resolution"),
            ModelElement(role: "AXButton", label: "Back"),
        ]
        let prepared = preparedSelection(elements, task: "", shortlist: nil)
        #expect(prepared.lines == "A AXRow \"Displays\" (screen resolution)\nB AXButton \"Back\"")
        #expect(prepared.candidates.map(\.label) == ["Displays", "Back"])
        let plain = preparedSelection(elements.map { ModelElement(role: $0.role, label: $0.label) }, task: "", shortlist: nil)
        #expect(plain.lines == "A AXRow \"Displays\"\nB AXButton \"Back\"")
        #expect(plain.key != prepared.key)
    }

    @Test("the shuffled check asks with the same hints")
    func shuffled() {
        let elements = ControlHints.adding(
            to: ["Displays", "Battery", "General"].map { item($0, role: "AXRow") }, bundleId: settings
        ).map { ModelElement($0) }
        let lines = preparedSelection(shuffledModelElements(elements), task: "", shortlist: nil).lines
        for element in elements { #expect(lines.contains("\"\(element.label)\" (\(element.hint!))")) }
    }

    @Test("a large screen keeps the control whose hint answers, after one whose name does")
    func ranking() {
        let filler = (0..<80).map { item("Filler \($0)") }
        let screen = ControlHints.adding(
            to: filler + [item("Displays", role: "AXRow"), item("Resolution")], bundleId: settings
        )
        #expect(screenCandidates(screen, task: "change the resolution").top.prefix(2).map(\.label) == ["Resolution", "Displays"])
    }

    @Test("names, ids and the screen's fingerprint do not change")
    func elementsKeepTheirNames() {
        let before = [item("Displays", role: "AXRow"), item("Unknown")]
        let after = ControlHints.adding(to: before, bundleId: settings)
        #expect(after.map(\.label) == before.map(\.label))
        #expect(treeFingerprint(after) == treeFingerprint(before))
        #expect(after[1].hint == nil)
    }

    @Test("hints are short and keyed in lower case")
    func table() {
        for (_, controls) in ControlHints.byApp {
            for (name, hint) in controls {
                #expect(name == name.lowercased())
                #expect(!hint.isEmpty && hint.count <= 100 && !hint.contains("\n"))
            }
        }
    }
}
