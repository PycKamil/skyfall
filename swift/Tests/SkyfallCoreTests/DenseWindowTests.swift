import Foundation
import Testing
@testable import SkyfallCore

private func makeElement(
    _ label: String, role: String = "AXButton", x: Double = 10, y: Double = 10, enabled: Bool = true
) -> Element {
    Element(id: "?", role: role, label: label, x: x, y: y, width: 40, height: 20, enabled: enabled)
}

private final class SpyRouterModel: Model, @unchecked Sendable {
    var routeResult: RouteDecision
    var decideResult = ModelDecision(index: nil, p: 0.1)
    var pickLabel: String?
    var pickP: Double = 0.9
    var verifyPYes: Double = 0.1
    var generateReply = "No app matched."
    var groundPoint = GroundPoint(y: 250, x: 500, raw: "500 250")
    private(set) var lastSummary: String?
    private(set) var generateCalls = 0
    private(set) var groundCalls = 0
    private(set) var decideCalls = 0
    private(set) var decideBatches: [[String]] = []

    init(route: Route?, p: Double) {
        self.routeResult = RouteDecision(route: route, p: p)
    }

    var name: String { "spy-router" }
    var loadMs: Double { 0 }
    func ensureReady() throws -> Double { 0 }
    func prepare(_ elements: [ModelElement]) throws -> Double { 0 }
    private func match(_ elements: [ModelElement]) -> ModelDecision {
        if let pickLabel, let idx = elements.firstIndex(where: { $0.label == pickLabel }) {
            return ModelDecision(index: idx, p: pickP)
        }
        return decideResult
    }
    func decide(_ elements: [ModelElement], task: String, shortlist: Int?) throws -> ModelDecision {
        decideCalls += 1
        decideBatches.append(elements.map(\.label))
        return match(elements)
    }
    func decideShuffled(_ elements: [ModelElement], task: String, shortlist: Int?) throws -> ModelDecision {
        match(elements)
    }
    func decideShortcuts(_ elements: [ModelElement], task: String, shortlist: Int?) throws -> ModelDecision {
        decideResult
    }
    func ground(image: URL, target: String) throws -> GroundPoint {
        groundCalls += 1
        return groundPoint
    }
    func prepareRouter(appName: String?, summary: String) throws -> Double {
        lastSummary = summary
        return 0
    }
    func route(_ task: String) throws -> RouteDecision { routeResult }
    func generate(_ prompt: String, maxTokens: Int) throws -> String {
        generateCalls += 1
        return generateReply
    }
    func answer(image: URL, question: String) throws -> AnswerResult {
        generateCalls += 1
        return AnswerResult(text: generateReply, firstTokenMs: 0, totalMs: 0)
    }
    func verify(label: String, role: String, task: String) throws -> VerifyResult {
        VerifyResult(text: verifyPYes >= 0.5 ? "yes" : "no", pYes: verifyPYes, firstTokenMs: 0, totalMs: 0)
    }
}

private func denseArgs(
    task: String, noVision: Bool = true, routeThreshold: Double = 0.8, overflow: [Element] = []
) -> ActArgs {
    var args = ActArgs(
        task: task,
        treeFile: nil,
        image: repoRoot().appendingPathComponent("tests/fixtures/bench-ui.png"),
        threshold: 0.8,
        noVision: noVision,
        shortlist: nil,
        model: URL(fileURLWithPath: "/none"),
        litertLib: nil,
        dispatchDir: nil,
        routeThreshold: routeThreshold
    )
    args.overflow = overflow
    return args
}

@Suite struct DenseWindowTests {

    @Test("asksForWords covers English screen questions without catching commands")
    func englishQuestionClassification() {
        for question in [
            "there's any release notes video?",
            "there\u{2019}s any release notes video",
            "there is a login button",
            "is there a search bar",
            "are there unread emails",
            "what's on screen",
            "what is the title",
            "who sent this",
            "where is the download button",
            "when does this end",
            "how do I save",
            "do i have mail",
            "does it support pdf",
            "can you tell me the title",
        ] {
            #expect(asksToBeTold(question), "expected question: \(question)")
        }

        for command in [
            "",
            "   ",
            "open FooApp",
            "open NonExistentApp",
            "open nonexistent video?",
            "click Save",
            "can you click Save?",
            "do that one",
            "how about this one?",
            "what about it?",
            "however click Save",
            "press 7",
            "book me a flight to Rome",
        ] {
            #expect(!asksToBeTold(command), "expected non-question: \(command)")
        }
    }

    @Test("Unresolved .open route redirects English questions to .answer")
    func openQuestionRedirectsToAnswer() throws {
        let screenText = (0..<12).map {
            makeElement("Video result number \($0) about release notes", role: "AXStaticText")
        }

        for task in [
            "there's any release notes video?",
            "is there a login button",
            "do i have unread notifications",
        ] {
            let model = SpyRouterModel(route: .open, p: 0.95)
            model.generateReply = "Yes, there is a release notes video."
            var any: (any Model)? = model
            var timings = Timings()
            let decision = try cascadeDecide(
                denseArgs(task: task, noVision: true),
                elements: screenText, frontApp: nil, model: &any,
                timings: &timings, totalStarted: DispatchTime.now()
            )
            #expect(decision.route == Route.answer.rawValue, "task=\(task)")
            guard case .answer(let text)? = decision.actions.first else {
                Issue.record("expected .answer for \(task), got \(decision.actions)")
                continue
            }
            #expect(text == "Yes, there is a release notes video.")
        }

        for task in ["open StillNoSuchAppXYZ", "open nonexistent video?"] {
            let model = SpyRouterModel(route: .open, p: 0.95)
            model.generateReply = "StillNoSuchAppXYZ"
            var any: (any Model)? = model
            var timings = Timings()
            let openMiss = try cascadeDecide(
                denseArgs(task: task, noVision: true),
                elements: screenText, frontApp: nil, model: &any,
                timings: &timings, totalStarted: DispatchTime.now()
            )
            #expect(openMiss.route == Route.open.rawValue, "task=\(task)")
            guard case .ask(let question)? = openMiss.actions.first else {
                Issue.record("expected .ask for unresolved open '\(task)', got \(openMiss.actions)")
                continue
            }
            #expect(question == unsureQuestion(task))
        }
    }

    @Test("Low-confidence router fallback routes visible targets to vision without duplicating decide")
    func lowConfidenceVisibleTargetFallsThroughToVision() throws {
        let task = "click the contact button"
        let model = SpyRouterModel(route: .ask, p: 0.3)
        var any: (any Model)? = model
        var timings = Timings()
        let decision = try cascadeDecide(
            denseArgs(task: task, noVision: false, routeThreshold: 0.8),
            elements: [makeElement("Home"), makeElement("About")],
            frontApp: nil, model: &any,
            timings: &timings, totalStarted: DispatchTime.now()
        )
        #expect(decision.route == Route.click.rawValue)
        #expect(decision.stage == .vision)
        #expect(decision.needsConfirmation)
        #expect(model.decideBatches.filter { $0 == ["Home", "About"] }.count == 1)
        #expect(model.groundCalls >= 1)
        guard case .clickPoint? = decision.actions.first else {
            Issue.record("expected .clickPoint, got \(decision.actions)")
            return
        }

        let blindModel = SpyRouterModel(route: .ask, p: 0.3)
        var blindAny: (any Model)? = blindModel
        var blindTimings = Timings()
        let blind = try cascadeDecide(
            denseArgs(task: task, noVision: true, routeThreshold: 0.8),
            elements: [makeElement("Home"), makeElement("About")],
            frontApp: nil, model: &blindAny,
            timings: &blindTimings, totalStarted: DispatchTime.now()
        )
        #expect(blindModel.groundCalls == 0)
        guard case .ask? = blind.actions.first else {
            Issue.record("expected .ask when noVision is true, got \(blind.actions)")
            return
        }
    }

    @Test("Low-confidence question naming a control still answers instead of falling back to vision")
    func lowConfidenceQuestionBeatsVisionFallback() throws {
        let task = "Is there a login button?"
        #expect(asksForWords(task))
        #expect(namesVisibleTarget(task))
        let model = SpyRouterModel(route: .ask, p: 0.3)
        model.generateReply = "No login button is visible."
        var any: (any Model)? = model
        var timings = Timings()
        let decision = try cascadeDecide(
            denseArgs(task: task, noVision: false, routeThreshold: 0.8),
            elements: [makeElement("Home"), makeElement("About")],
            frontApp: nil, model: &any,
            timings: &timings, totalStarted: DispatchTime.now()
        )
        #expect(decision.route == Route.answer.rawValue)
        #expect(model.groundCalls == 0)
        guard case .answer(let text)? = decision.actions.first else {
            Issue.record("expected .answer for '\(task)', got \(decision.actions)")
            return
        }
        #expect(text == "No login button is visible.")
    }

    @Test("Low-confidence fallback searches overflow elements before using vision")
    func lowConfidenceFallbackChecksOverflowBeforeVision() throws {
        let task = "click the contact button"
        let top = (0..<maxModelIds).map { makeElement("Toolbar \($0)") }
        let overflowTarget = makeElement("Contact", x: 120, y: 240)
        let model = SpyRouterModel(route: .ask, p: 0.3)
        model.pickLabel = "Contact"
        model.pickP = 0.92
        model.verifyPYes = 0.9
        var any: (any Model)? = model
        var timings = Timings()
        let decision = try cascadeDecide(
            denseArgs(task: task, noVision: false, routeThreshold: 0.8, overflow: [overflowTarget]),
            elements: top, frontApp: nil, model: &any,
            timings: &timings, totalStarted: DispatchTime.now()
        )
        #expect(decision.route == Route.click.rawValue)
        #expect(decision.stage == .model)
        #expect(model.groundCalls == 0)
        #expect(model.decideCalls == 2)
        guard case .click(let element, _, _)? = decision.actions.first else {
            Issue.record("expected .click from overflow, got \(decision.actions)")
            return
        }
        #expect(element.label == "Contact")
    }
}
