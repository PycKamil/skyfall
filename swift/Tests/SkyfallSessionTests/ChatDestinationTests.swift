import Foundation
import Testing
import SkyfallCore
@testable import SkyfallSession

@Suite struct ChatDestinationTests {
    private let search = "AXTextField|Search messages|10|20|200|30"
    private let picker = "AXTextField|Channel or user name|10|60|200|30"
    private let composer = "AXTextArea|Message to Sam|200|600|400|80"
    private let thread = "AXTextArea|Message to Alex|500|300|200|50"

    private func harness(_ rows: [String], app: String = "Slack") throws -> LiveHarness {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("chat-\(UUID().uuidString).txt")
        try rows.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        let model = FakeModel()
        model.routeDecision = RouteDecision(route: .type, p: 0.99)
        model.picker = { _, _ in 0 }
        let harness = LiveHarness(tree: url, elements: try parseTreeFile(url), appName: app, model: model)
        harness.driver.liveAppOpener = { _ in LiveOpenedApp(ok: false) }
        harness.driver.focusedFieldProvider = { [poster = harness.poster] in
            poster.events.contains("mouseDown 400,640")
                ? FocusedField(role: "AXTextArea", label: "Message to Sam")
                : FocusedField(role: "AXTextField", label: "Search messages")
        }
        harness.enableLive()
        return harness
    }

    private func run(_ harness: LiveHarness, _ text: String) async throws -> [String] {
        defer { try? FileManager.default.removeItem(at: harness.treeURL) }
        harness.driver.submitRequest(text)
        try await harness.collector.waitUntil { $0.lastResponse() != nil }
        return harness.poster.events.filter { !$0.hasPrefix("move ") && !$0.hasPrefix("mouseUp ") }
    }

    @Test("A Slack draft uses the composer in either tree order", arguments: [false, true])
    func draft(_ reversed: Bool) async throws {
        let harness = try harness(reversed ? [composer, picker, search] : [search, picker, composer])
        let events = try await run(harness, "Can you type in the chat “Hi, Sam!”")
        #expect(events == ["mouseDown 400,640", "text Hi, Sam!"])
        #expect(harness.collector.all.lastResponse() == .completed)
    }

    @Test("A draft cannot fall back to a picker or another conversation", arguments: [false, true])
    func unclear(_ multiple: Bool) async throws {
        let harness = try harness(multiple ? [composer, thread] : [picker, search])
        let events = try await run(harness, "type hello")
        #expect(events.isEmpty)
        #expect(harness.collector.all.lastProposedAction()?.kind == .ask)
    }

    @Test("The shortlist cannot hide a composer, a competing draft or a disabled field")
    func beyondShortlist() throws {
        let harness = try harness([search, composer, thread])
        defer { try? FileManager.default.removeItem(at: harness.treeURL) }
        let fields = try parseTreeFile(harness.treeURL)
        func decision(_ overflow: [Element]) -> Decision? {
            var args = ActArgs(
                task: "type hello", treeFile: nil, image: nil, threshold: 0.9, noVision: true,
                shortlist: nil, model: URL(fileURLWithPath: "/dev/null"), litertLib: nil, dispatchDir: nil
            )
            args.overflow = overflow
            var timings = Timings()
            return cascadeRules(
                args, elements: [fields[0]],
                frontApp: FrontAppInfo(name: "Work", bundleId: "com.tinyspeck.slackmacgap"),
                timings: &timings, totalStarted: .now()
            )
        }
        let draft = try #require(decision([fields[1]]))
        #expect(draft.actions.first?.targetElement?.label == "Message to Sam")
        #expect(decision([fields[1], fields[2]])?.requiresAnswer == true)
        var disabled = fields[1]
        disabled.enabled = false
        #expect(decision([disabled])?.requiresAnswer == true)
    }

    @Test("A second composer appearing before the click cancels the draft")
    func changed() async throws {
        let harness = try harness([composer])
        var fields = try parseTreeFile(harness.treeURL)
        fields.append(Element(
            id: "e1", role: "AXTextArea", label: "Message to Alex",
            x: 500, y: 300, width: 200, height: 50, enabled: true
        ))
        harness.probe.setElements(fields)
        let events = try await run(harness, "type hello")
        #expect(events.isEmpty)
        #expect(harness.collector.all.lastResponse() == .cancelled)
    }

    @Test("No draft is posted when Search keeps the focus after a click")
    func focusStayedInSearch() async throws {
        let harness = try harness([composer, search])
        harness.driver.focusedFieldProvider = { FocusedField(role: "AXTextField", label: "Search messages") }
        let events = try await run(harness, "type hello")
        #expect(events == ["mouseDown 400,640"])
        #expect(harness.collector.all.lastResponse() != .completed)
    }

    @Test("Routed typing uses the composer even with Search focused")
    func routedDraft() async throws {
        let harness = try harness([search, composer])
        harness.driver.screenFollowUpProvider = { _, _ in .complete }
        let events = try await run(harness, "write \"hello\"")
        #expect(events == ["mouseDown 400,640", "text hello"])
    }

    @Test("The planner cannot type at the cursor in Search", arguments: ["hello Sam", "find Sam"])
    func plannedDraft(_ payload: String) async throws {
        let harness = try harness([search, composer])
        let model = try #require(harness.driver.modelOverride as? FakeModel)
        model.routeDecision = RouteDecision(route: .ask, p: 0.99)
        model.generateReply = payload
        let events = try await run(harness, "Write a reply saying \(payload)")
        #expect(events == ["mouseDown 400,640", "text \(payload)"])
    }

    @Test("A later click on Search does not change the destination of a draft")
    func separateSearchStep() async throws {
        let harness = try harness([search, composer])
        let model = try #require(harness.driver.modelOverride as? FakeModel)
        model.routeDecision = RouteDecision(route: .ask, p: 0.99)
        model.generateReply = "hello"
        harness.driver.screenFollowUpProvider = { _, _ in .complete }
        let events = try await run(harness, "Write a reply saying hello and click Search")
        #expect(events == ["mouseDown 400,640", "text hello"])
    }

    @Test("A draft in Slack does not imply opening Messages")
    func draftInCurrentChat() async throws {
        let harness = try harness([search, composer])
        let events = try await run(harness, "Draft a message saying hello Sam")
        #expect(events == ["mouseDown 400,640", "text hello Sam"])
    }

    @Test("A search without a search box cannot type and submit to the conversation")
    func missingSearch() async throws {
        let harness = try harness([composer])
        let events = try await run(harness, "search for red shoes")
        #expect(events.isEmpty)
        #expect(harness.collector.all.lastProposedAction()?.kind == .ask)
    }

    @Test("No query or Return is posted if the composer kept focus")
    func searchDidNotFocus() async throws {
        let harness = try harness([search, composer])
        harness.driver.focusedFieldProvider = { FocusedField(role: "AXTextArea", label: "Message to Sam") }
        let events = try await run(harness, "search for red shoes")
        #expect(events == ["mouseDown 110,35"])
    }

    @Test("Return cannot follow a query if focus moved to the conversation")
    func focusMovedBeforeReturn() async throws {
        let harness = try harness([search, composer])
        harness.driver.focusedFieldProvider = { [poster = harness.poster] in
            poster.events.contains("text red shoes")
                ? FocusedField(role: "AXTextArea", label: "Message to Sam")
                : FocusedField(role: "AXTextField", label: "Search messages")
        }
        let events = try await run(harness, "search for red shoes")
        #expect(events == ["mouseDown 110,35", "text red shoes"])
        #expect(harness.collector.all.lastResponse() == .cancelled)
        #expect(!harness.collector.all.contains { if case .confirmRequest = $0 { true } else { false } })
    }

    @Test("A plain draft cannot guess between a composer and a title editor")
    func editor() async throws {
        let harness = try harness([composer, "AXTextField|Title|100|120|200|40"])
        let events = try await run(harness, "type hello")
        #expect(events.isEmpty)
        #expect(harness.collector.all.lastProposedAction()?.kind == .ask)
    }

    @Test("A quoted chat prefix stays literal")
    func quotedText() async throws {
        let harness = try harness([picker, composer])
        let events = try await run(harness, "type \"in the chat tomorrow\"")
        #expect(events == ["mouseDown 400,640", "text in the chat tomorrow"])
    }

    @Test("A second search box makes a search ambiguous")
    func ambiguousSearch() async throws {
        let harness = try harness([composer, search, "AXSearchField|Filter|100|120|200|40"])
        let events = try await run(harness, "search for red shoes")
        #expect(events.isEmpty)
        #expect(harness.collector.all.lastProposedAction()?.kind == .ask)
    }

    @Test("A chat field mention is not a draft")
    func noPayload() async throws {
        let harness = try harness([composer, search])
        let events = try await run(harness, "type in the chat box")
        #expect(events.isEmpty)
        #expect(harness.collector.all.lastProposedAction()?.kind == .ask)
    }

    @Test("An explicitly named field still wins")
    func namedEditor() async throws {
        let harness = try harness([composer, search, "AXTextField|Title|100|120|200|40"])
        harness.driver.focusedFieldProvider = { FocusedField(role: "AXTextField", label: "Title") }
        harness.driver.screenFollowUpProvider = { _, _ in .complete }
        let events = try await run(harness, "enter Oslo into the title field")
        #expect(events == ["mouseDown 200,140", "text Oslo"])
    }

    @Test("A search still submits to Search")
    func explicitSearch() async throws {
        let harness = try harness([composer, search])
        let events = try await run(harness, "search for red shoes")
        #expect(events == ["mouseDown 110,35", "text red shoes", "keyDown return", "keyUp return"])
    }

    @Test("Other apps keep the original text and field choice")
    func otherApp() async throws {
        let harness = try harness([picker, composer], app: "Notes")
        let events = try await run(harness, "type in the chat hello")
        #expect(events == ["mouseDown 110,75", "text in the chat hello"])
    }
}
