import Foundation
import SkyfallCore
import Testing
@testable import SkyfallApp

@MainActor @Suite struct ModelServerChoiceTests {
    private func defaults() -> UserDefaults { UserDefaults(suiteName: "test-\(UUID())")! }

    @Test("Only a model that passed the test is used; the server is remembered while Skyfall's own model answers")
    func switching() async throws {
        let store = defaults()
        let choice = ModelServerChoice(defaults: store) { _ in }
        var reloads = 0
        choice.onChange = { reloads += 1 }
        func configured() throws -> String? { try ModelServer.configured(environment: [:], defaults: store)?.model }

        // Nothing is set up yet: choosing the server only shows its fields.
        await choice.pick(.server)
        #expect(!choice.canSwitch && choice.side == .server && choice.modelInUse == nil && reloads == 0)
        (choice.address, choice.name) = ("http://127.0.0.1:11434/", "gemma")
        await choice.use()
        #expect(try configured() == "gemma" && choice.modelInUse == "gemma" && reloads == 1)

        await choice.pick(.own)
        #expect(try configured() == nil && choice.modelInUse == nil && choice.canSwitch && reloads == 2)
        // Also after a restart, one choice brings the server back.
        let later = ModelServerChoice(defaults: store) { _ in }
        #expect(later.side == .own && later.canSwitch)
        await later.pick(.server)
        #expect(try configured() == "gemma" && later.modelInUse == "gemma")
        #expect(later.address == "http://127.0.0.1:11434")
    }

    @Test("Going back to a server that is gone keeps Skyfall's own model and says why")
    func serverGone() async throws {
        let store = defaults()
        store.set("http://127.0.0.1:11434", forKey: ModelServerChoice.lastAddressKey)
        store.set("gemma", forKey: ModelServerChoice.nameKey)
        let choice = ModelServerChoice(defaults: store) { _ in throw SkyfallError("not running") }
        await choice.pick(.server)
        #expect(choice.modelInUse == nil && choice.state == .failed("gemma: not running"))
        #expect(try ModelServer.configured(environment: [:], defaults: store) == nil)
    }

    @Test("A model that fails the test leaves the one in use alone")
    func otherModelFails() async throws {
        let store = defaults()
        let choice = ModelServerChoice(defaults: store) { if $0.model != "gemma" { throw SkyfallError("no likelihoods") } }
        choice.name = "gemma"
        await choice.use()
        choice.name = "other"
        await choice.use()
        #expect(choice.modelInUse == "gemma" && choice.state == .failed("other: no likelihoods"))
        #expect(try ModelServer.configured(environment: [:], defaults: store)?.model == "gemma")
    }

    @Test("A real server: its models are found and one is used", .enabled(if: ProcessInfo.processInfo.environment["SKYFALL_TEST_MODEL_SERVER"] != nil))
    func real() async throws {
        let store = defaults()
        let choice = ModelServerChoice(defaults: store)
        choice.address = ProcessInfo.processInfo.environment["SKYFALL_TEST_MODEL_SERVER"] ?? ""
        await choice.findModels()
        #expect(!choice.names.isEmpty && choice.names.contains(choice.name))
        await choice.use()
        #expect(choice.modelInUse == choice.name, "\(choice.state)")
        #expect(try ModelServer.configured(environment: [:], defaults: store)?.model == choice.name)
    }

    @Test("A model that fails the test, or a server elsewhere, changes nothing")
    func refused() async throws {
        let store = defaults()
        let failing = ModelServerChoice(defaults: store) { _ in throw SkyfallError("no likelihoods") }
        failing.name = "gemma"
        await failing.use()
        let elsewhere = ModelServerChoice(defaults: store) { _ in }
        (elsewhere.address, elsewhere.name) = ("http://example.com", "gemma")
        await elsewhere.use()
        for choice in [failing, elsewhere] {
            guard case .failed = choice.state else { Issue.record("not refused"); continue }
        }
        #expect(try ModelServer.configured(environment: [:], defaults: store) == nil)
    }
}
