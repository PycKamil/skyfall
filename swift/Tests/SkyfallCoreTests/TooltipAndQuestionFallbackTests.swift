import CoreGraphics
import Foundation
import Testing
@testable import SkyfallCore

@Suite struct TooltipAndQuestionFallbackTests {
    private let safari = FrontAppInfo(name: "Safari", bundleId: "com.apple.Safari")

    private func runLowConfidence(task: String) throws -> Decision {
        try run(task: task, route: RouteDecision(route: .click, p: 0.3))
    }

    private func run(
        task: String, route: RouteDecision, pick: ModelDecision = ModelDecision(index: nil, p: 0)
    ) throws -> Decision {
        let elements = try parseTreeFile(
            SkyfallCore.repoRoot().appendingPathComponent("tests/fixtures/safari_tree.txt")
        )
        let model = RouteTestModel()
        model.routeDecision = route
        model.decideResult = pick
        model.shuffledResult = pick
        model.generateReply = "Safari is showing a page with a Search button."
        let args = ActArgs(
            task: task, treeFile: nil, image: nil, threshold: 0.9, noVision: true,
            shortlist: nil,
            model: URL(fileURLWithPath: "/model.gguf"),
            litertLib: nil, dispatchDir: nil,
            front: safari.bundleId, noSafetyCheck: true, routeThreshold: 0.8
        )
        var modelOpt: (any Model)? = model
        var timings = Timings()
        return try cascadeDecide(
            args, elements: elements, frontApp: safari,
            model: &modelOpt, timings: &timings, totalStarted: DispatchTime.now()
        )
    }

    @Test("Low-confidence router prefers .answer for screen questions")
    func lowConfidenceQuestionRoutesToAnswer() throws {
        let decision = try runLowConfidence(task: "What is on this screen?")
        #expect(decision.route == "answer")
        #expect(decision.actions.count == 1)
        guard case .answer(let text)? = decision.actions.first else {
            Issue.record("expected .answer, got \(decision.actions)")
            return
        }
        #expect(text == "Safari is showing a page with a Search button.")
    }

    @Test("Low-confidence router still asks for non-question commands")
    func lowConfidenceCommandStillAsks() throws {
        let decision = try runLowConfidence(task: "do the thing")
        #expect(decision.route == "click")
        #expect(decision.actions.count == 1)
        guard case .ask(let question)? = decision.actions.first else {
            Issue.record("expected .ask, got \(decision.actions)")
            return
        }
        #expect(question == unsureQuestion("do the thing"))
    }

    @Test("isUsableWindowFrame filters tooltip-sized frames and keeps real windows")
    func windowFrameSizeFilter() {
        #expect(!isUsableWindowFrame(CGRect(x: 0, y: 0, width: 1, height: 1)))
        #expect(!isUsableWindowFrame(CGRect(x: 0, y: 0, width: 99, height: 60)))
        #expect(!isUsableWindowFrame(CGRect(x: 0, y: 0, width: 100, height: 59)))
        #expect(isUsableWindowFrame(CGRect(x: 0, y: 0, width: 100, height: 60)))
        #expect(isUsableWindowFrame(CGRect(x: 10, y: 20, width: 1280, height: 800)))
    }

    @Test("The answer prompt says the screen is the user's own and to answer from it")
    func answerPromptOwnsTheScreen() throws {
        let tree = SkyfallCore.repoRoot().appendingPathComponent("bench/natural/trees/reminders_tree.txt")
        let prompt = treeAnswerPrompt(try parseTreeFile(tree), question: "What reminders do I have?")
        // Without these two lines the model said it had no access to the reminders.
        #expect(prompt.contains("The screen shows the user's own data.\n"))
        #expect(prompt.contains("Answer from the screen in at most 40 words"))
        #expect(prompt.contains("AXStaticText \"Call the plumber\""))
        #expect(prompt.contains("Request: What reminders do I have?\n"))
    }

    @Test("A question the router takes for an app is answered", arguments: [
        "What notes do I have?", "Read me my reminders", "List my reminders",
        "Do I have any messages?", "Can you tell me my reminders?", "What is my bank balance?",
    ])
    func questionOnTheOpenRouteIsAnswered(task: String) throws {
        let decision = try run(task: task, route: RouteDecision(route: .open, p: 0.99))
        guard case .answer? = decision.actions.first else {
            Issue.record("expected .answer, got \(decision.actions)")
            return
        }
    }

    @Test("A request that names no app still asks which one", arguments: [
        "I want to write an email", "What about that one?", "Do the usual",
    ])
    func requestOnTheOpenRouteStillAsks(task: String) throws {
        let decision = try run(task: task, route: RouteDecision(route: .open, p: 0.99))
        guard case .ask("Which app did you mean?")? = decision.actions.first else {
            Issue.record("expected the question, got \(decision.actions)")
            return
        }
    }

    @Test("An unsure router answers a question instead of clicking what it asks about")
    func unsureQuestionNeverClicks() throws {
        let sure = ModelDecision(index: 0, p: 0.99)
        let question = try run(
            task: "What emails do I have?", route: RouteDecision(route: .open, p: 0.58), pick: sure
        )
        guard case .answer? = question.actions.first else {
            Issue.record("expected .answer, got \(question.actions)")
            return
        }
    }

    @Test("Asking to be told is not asking for a click")
    func asksToBeToldWordings() {
        for task in ["do I have any emails", "read me my notes", "please read my notes", "list my reminders", "who emailed me"] {
            #expect(asksToBeTold(task), "\(task)")
        }
        for task in ["do that one", "read more", "read the full article", "list view", "open my notes", "tell Sam I am late"] {
            #expect(!asksToBeTold(task), "\(task)")
        }
    }

    @Test("Only a request for a whole list is reworded for the model")
    func listQuestionWordings() {
        for task in ["Read me my notes", "What notes do I have?", "What are my notes?", "List all my notes", "Can you read my notes out loud, please?"] {
            #expect(listQuestion(task) == "Tell me which notes are on the screen", "\(task)")
        }
        for task in ["Read me my email from Dana", "What is my bank balance?", "What notes do I have about the trip?", "Who emailed me?"] {
            #expect(listQuestion(task) == task)
        }
    }
}
