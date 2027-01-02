import Foundation
import Testing
@testable import SkyfallCore

@Suite struct PointFallbackTests {
    private final class Picker: Model {
        let name = "point-test"
        let loadMs = 0.0
        var result: ModelDecision? = ModelDecision(index: 0, p: 0.95)
        var tasks: [String] = []
        var options: [ModelElement] = []
        func ensureReady() throws -> Double { 0 }
        func prepare(_ elements: [ModelElement]) throws -> Double { 0 }
        func decide(_ elements: [ModelElement], task: String, shortlist: Int?) throws -> ModelDecision {
            tasks.append(task)
            options = elements
            guard let result else { throw SkyfallError("unavailable") }
            return result
        }
        func ground(image: URL, target: String) throws -> GroundPoint {
            Issue.record("Unexpected visual lookup")
            throw SkyfallError("unexpected ground")
        }
    }

    private func button(_ label: String, x: Double = 20, enabled: Bool = true) -> Element {
        Element(id: "A", role: "AXButton", label: label, x: x, y: 40, width: 80, height: 24, enabled: enabled)
    }

    private func run(
        _ picker: Picker, _ elements: [Element], task: String = "Where is the button for ejecting the drive?",
        overflow: [Element] = []
    ) throws -> Decision {
        var model: (any Model)? = picker
        var timings = Timings()
        var args = ActArgs(
            task: task, treeFile: nil, image: nil, threshold: 0.5, noVision: true,
            shortlist: nil, model: URL(fileURLWithPath: "/unused"), litertLib: nil, dispatchDir: nil
        )
        args.overflow = overflow
        return try cascadeDecide(
            args, elements: elements, frontApp: nil, model: &model,
            timings: &timings, totalStarted: .now()
        )
    }

    @Test func onePickCanOnlyPoint() throws {
        let picker = Picker()
        let answer = try run(picker, [button("Eject"), button("Rename", x: 140)])
        #expect(picker.tasks == ["Where is the button for ejecting the drive?"])
        #expect(answer.actions.count == 1)
        guard case .point(let element, let x, let y, let label)? = answer.actions.first else {
            Issue.record("Expected guidance")
            return
        }
        #expect(element?.label == "Eject" && label == "Eject")
        #expect(x == 60 && y == 52)
        #expect(answer.click == nil && !answer.needsConfirmation)
    }

    @Test func pickerUsesDescriptionsWithoutRenamingTheControlOrRetrying() throws {
        let picker = Picker()
        let controls = ControlHints.adding(
            to: [button("Wi-Fi"), button("Network", x: 140)], bundleId: "com.apple.systempreferences"
        )
        picker.result = ModelDecision(index: 0, p: 0.5)
        let answer = try run(picker, controls, task: "Where is the setting for joining a wireless network?")
        #expect(picker.tasks.count == 1)
        #expect(picker.options.map(\.label) == ["Wi-Fi", "Network"])
        #expect(picker.options.map(\.hint) == controls.map(\.hint))
        #expect(picker.options.first?.hint != nil)
        #expect(answer.element?.label == "Wi-Fi")
    }

    @Test(arguments: [
        ("Gdzie jest przycisk do wysunięcia dysku", "Wskaż Wysuń", "Wysuń"),
        ("¿Dónde está el botón para expulsar el disco?", "Señala Expulsar", "Expulsar"),
        ("弹出磁盘的按钮在哪里", "指出弹出", "弹出"),
        ("指給我看卸除磁碟的按鈕", "指出退出", "退出"),
    ])
    func translatedCommandsKeepTheOriginalQuestion(description: String, literal: String, label: String) throws {
        let picker = Picker()
        let controls = [button(label)]
        let answer = try run(picker, controls, task: description)
        guard case .point(_, _, _, let name)? = answer.actions.first else {
            Issue.record("Expected a point for \(description)")
            return
        }
        #expect(name == label && answer.click == nil)
        let exact = try run(picker, controls, task: literal)
        #expect(exact.note == "point")
        let tie = try run(picker, controls + [button(label, x: 140)], task: literal)
        #expect(tie.note == "point ambiguous")
        #expect(picker.tasks == [description])
    }

    @Test func rulesStillFinishWithoutGemma() throws {
        let picker = Picker()
        let controls = [button("Eject")]
        let exact = try run(picker, controls, task: "Where is Eject")
        #expect(exact.note == "point")
        let ambiguous = try run(picker, controls + [button("Eject", x: 140)], task: "Point at Eject")
        #expect(ambiguous.note == "point ambiguous")
        for task in ["Highlight a missing phrase", "How do I save", "Point at Share and click it"] {
            let answer = try run(picker, controls, task: task)
            guard case .ask? = answer.actions.first else {
                Issue.record("Expected the original question for \(task)")
                continue
            }
        }
        _ = try run(picker, [])
        #expect(picker.tasks.isEmpty)
    }

    @Test func missesStayQuestions() throws {
        let picker = Picker()
        for result: ModelDecision? in [
            nil, ModelDecision(index: nil, p: 1), ModelDecision(index: -1, p: 1),
            ModelDecision(index: 1, p: 1), ModelDecision(index: 0, p: 0.49),
        ] {
            picker.result = result
            let answer = try run(picker, [button("Eject")])
            #expect(answer.note == "point miss")
            #expect(answer.click == nil)
            guard case .ask? = answer.actions.first else {
                Issue.record("Expected the original question")
                continue
            }
        }
        #expect(picker.tasks.count == 5)
    }

    @Test func unusableAndDuplicateTargetsAreRejected() throws {
        let picker = Picker()
        let window = Element(id: "W", role: "AXWindow", label: "Files", x: 0, y: 0, width: 240, height: 180, enabled: true)
        for item in [button("Eject", enabled: false), button(" "), button("Eject", x: 400), window] {
            let decision = try run(picker, [item], overflow: [window])
            #expect(decision.note == "point miss")
        }
        let duplicate = try run(picker, [button("Eject")], overflow: [button(" EJECT ", x: 140)])
        #expect(duplicate.note == "point miss")
    }
}
