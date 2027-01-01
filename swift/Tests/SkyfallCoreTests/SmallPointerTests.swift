import Foundation
import Testing
@testable import SkyfallCore

private final class StandInPointer: ScreenPointer {
    var sure = 1.0
    var asked: [String] = []
    func look(image: URL, request: String) throws -> (point: GroundPoint, sure: Double) {
        asked.append(request)
        return (GroundPoint(y: 250, x: 750, raw: "(75, 25)"), sure)
    }
}

@Suite struct SmallPointerTests {
    private let image = SkyfallCore.repoRoot().appendingPathComponent("docs/images/how-it-works.png")

    private func decide(_ task: String, route: Route, routeP: Double = 0.99, pointer: StandInPointer?, noVision: Bool = false) throws -> Decision {
        let elements = try parseTreeFile(SkyfallCore.repoRoot().appendingPathComponent("tests/fixtures/safari_tree.txt"))
        let model = RouteTestModel()
        model.routeDecision = RouteDecision(route: route, p: routeP)
        var args = ActArgs(
            task: task, treeFile: nil, image: image, threshold: 0.9, noVision: noVision, shortlist: nil,
            model: URL(fileURLWithPath: "/model"), litertLib: nil, dispatchDir: nil, front: "com.apple.Safari", noSafetyCheck: true
        )
        args.pointer = pointer
        var modelOpt: (any Model)? = model
        var timings = Timings()
        let decision = try cascadeDecide(
            args, elements: elements, frontApp: FrontAppInfo(name: "Safari", bundleId: "com.apple.Safari"),
            model: &modelOpt, timings: &timings, totalStarted: DispatchTime.now()
        )
        return pointInstead(of: decision, args: args, timings: &timings) ?? decision
    }

    @Test("Instead of a refusal it offers its point, and waits for a yes")
    func stepsIn() throws {
        let without = try decide("Frobnicate the gizmo", route: .decline, pointer: nil)
        guard case .decline? = without.actions.first else { Issue.record("expected a refusal, got \(without.actions)"); return }
        let pointer = StandInPointer()
        let with = try decide("Frobnicate the gizmo", route: .decline, pointer: pointer)
        let (width, height) = try imagePixelSize(image)
        guard case .clickPoint(let x, let y, _)? = with.actions.first else { Issue.record("expected a point, got \(with.actions)"); return }
        #expect(abs(x - width * 0.75) < 1 && abs(y - height * 0.25) < 1)
        #expect(with.needsConfirmation && with.stage == .vision)
        // The whole request: the model was trained on those.
        #expect(pointer.asked == ["Frobnicate the gizmo"])
    }

    @Test("When its second look disagrees, everything is as without it")
    func notSure() throws {
        let pointer = StandInPointer()
        pointer.sure = -0.1
        let decision = try decide("Frobnicate the gizmo", route: .decline, pointer: pointer)
        guard case .decline? = decision.actions.first else { Issue.record("expected a refusal, got \(decision.actions)"); return }
        #expect(pointer.asked.count == 1)
    }

    @Test("In the pointing step it answers instead of the model, and looks only once")
    func pointingStep() throws {
        let pointer = StandInPointer()
        let sure = try decide("click the frobnicate button", route: .click, pointer: pointer)
        guard case .clickPoint? = sure.actions.first else { Issue.record("expected a point, got \(sure.actions)"); return }
        #expect(sure.vision?.x == 750 && sure.needsConfirmation && pointer.asked.count == 1)
        pointer.sure = -0.1
        let unsure = try decide("click the frobnicate button", route: .click, pointer: pointer)
        #expect(unsure.click == nil && pointer.asked.count == 2)
    }

    @Test("It does not look without the screenshot or in place of another question")
    func staysOut() throws {
        let pointer = StandInPointer()
        let blind = try decide("Frobnicate the gizmo", route: .decline, pointer: pointer, noVision: true)
        guard case .decline? = blind.actions.first else { Issue.record("expected a refusal, got \(blind.actions)"); return }
        let which = try decide("I want to write an email", route: .open, pointer: pointer)
        guard case .ask("Which app did you mean?")? = which.actions.first else { Issue.record("expected the question, got \(which.actions)"); return }
        #expect(pointer.asked.isEmpty)
    }

    @Test("Its answer is x first, in percent")
    func answer() {
        #expect(SmallPointer.gridPoint("(75, 25)").map { [$0.x, $0.y] } == [750, 250])
        #expect(SmallPointer.gridPoint("(120, -3)").map { [$0.x, $0.y] } == [1000, 0])
        #expect(SmallPointer.gridPoint("Save") == nil)
    }

    @Test("Without its files there is no small pointer")
    func missing() {
        #expect(SmallPointer.installed(in: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)) == nil)
    }

    @Test("The screenshot becomes at most four by four tiles, and the whole of it")
    func tiles() throws {
        let picture = try PictureTiles(file: image, side: 512)
        #expect(picture.tiles.count == picture.rows * picture.columns + 1)
        #expect(max(picture.rows, picture.columns) == 4)
        #expect(picture.tiles.allSatisfy { $0.shape == [1, 3, 512, 512] && $0.dataType == .float16 })
    }
}
