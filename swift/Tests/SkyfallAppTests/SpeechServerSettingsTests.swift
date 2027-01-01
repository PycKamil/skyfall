import Foundation
import Network
import SkyfallL10n
import SkyfallSession
import Testing
@testable import SkyfallApp

@MainActor @Suite struct SpeechServerSettingsTests {
    /// Answers every request, after `delay`, as a server that heard nothing.
    private func server(delay: Double = 0) async throws -> (NWListener, port: Int) {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { connection in
            connection.start(queue: .global())
            @Sendable func read(_ earlier: Data) {
                connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { part, _, ended, error in
                    let data = earlier + (part ?? Data())
                    let isWhole = data.starts(with: Data("GET".utf8)) || data.suffix(4) == Data("--\r\n".utf8)
                    guard isWhole else { return ended || error != nil ? connection.cancel() : read(data) }
                    let answer = "HTTP/1.1 200 OK\r\nContent-Length: 11\r\nConnection: close\r\n\r\n{\"text\":\"\"}"
                    DispatchQueue.global().asyncAfter(deadline: .now() + delay) {
                        connection.send(content: Data(answer.utf8), isComplete: true, completion: .contentProcessed { _ in
                            connection.cancel()
                        })
                    }
                }
            }
            read(Data())
        }
        let (ready, isReady) = AsyncStream<Void>.makeStream()
        listener.stateUpdateHandler = { if case .ready = $0 { isReady.finish() } }
        listener.start(queue: .global())
        for await _ in ready {}
        return (listener, Int(try #require(listener.port).rawValue))
    }

    private func withSettings(_ body: @MainActor (VoiceSettings) async throws -> Void) async throws {
        let suite = "speech-server-settings-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try await body(VoiceSettings(defaults: defaults))
    }

    @Test("Only a server that passed the test is kept")
    func failedTestKeepsTheOldOne() async throws {
        try await withSettings { settings in
            settings.speechServer = "http://127.0.0.1:50060"
            let choice = SpeechServerChoice(settings: settings)
            choice.add(nil)
            choice.address = "192.168.1.5:50060"
            #expect(await choice.save() == false)
            #expect(choice.state == .failed(.badAddress))
            choice.address = ":1"
            #expect(await choice.save() == false)
            #expect(choice.state == .failed(.notRunning("http://localhost:1")))
            await choice.findModels()
            #expect(choice.state == .failed(.notRunning("http://localhost:1")))
            #expect(choice.isEditing && choice.saved.isEmpty && settings.speechServers.isEmpty)
            #expect(settings.speechServer == "http://127.0.0.1:50060")
        }
    }

    @Test("Servers are saved by name, changed back to, edited and removed")
    func savedServers() async throws {
        let (first, firstPort) = try await server(), (second, secondPort) = try await server()
        defer { first.cancel(); second.cancel() }
        try await withSettings { settings in
            let choice = SpeechServerChoice(settings: settings)
            choice.add(nil)
            (choice.name, choice.address) = (" One ", "\(firstPort)")
            #expect(await choice.save())
            #expect(!choice.isEditing)
            choice.add(nil)
            choice.address = "\(secondPort)"
            #expect(await choice.save())
            #expect(choice.saved.map(\.name) == ["One", "localhost:\(secondPort)"], "without a name it goes by its address")
            #expect(settings.savedSpeechServer == choice.saved[1])

            #expect(await choice.use(choice.saved[0]))
            #expect(settings.speechServer == "http://localhost:\(firstPort)")

            // One that is off is not used, and the message is about it.
            second.cancel()
            let off = choice.saved[1]
            #expect(await choice.use(off) == false)
            #expect(choice.tried == off && settings.savedSpeechServer?.name == "One")

            choice.edit(choice.saved[0])
            choice.name = "Uno"
            #expect(await choice.save())
            #expect(choice.saved.map(\.name) == ["Uno", off.name])
            choice.add(nil)
            (choice.name, choice.address) = ("Again", "localhost:\(firstPort)/v1")
            #expect(await choice.save())
            #expect(choice.saved.map(\.name) == ["Again", off.name], "the same server is not listed twice")
            #expect(SpeechServerChoice(settings: settings).saved == choice.saved)

            choice.remove(choice.saved[0])
            #expect(settings.speechServers == [off] && settings.speechServer == nil)
        }
    }

    @Test("An answer that comes after Cancel changes nothing")
    func cancelledTest() async throws {
        let (slow, port) = try await server(delay: 0.5)
        defer { slow.cancel() }
        try await withSettings { settings in
            let choice = SpeechServerChoice(settings: settings)
            choice.add(nil)
            choice.address = "\(port)"
            async let saved = choice.save()
            while choice.state != .testing { await Task.yield() }
            choice.cancel()
            #expect(await saved == false)
            #expect(choice.state == .idle && settings.speechServers.isEmpty && settings.speechServer == nil)
        }
    }

    @Test("Every suggestion is an address Skyfall accepts, with words for its tip", arguments: SpeechServerSuggestion.all.map(\.name))
    func suggestions(_ name: String) async throws {
        let suggestion = try #require(SpeechServerSuggestion.all.first { $0.name == name })
        try await withSettings { settings in
            let choice = SpeechServerChoice(settings: settings)
            choice.add(suggestion)
            #expect(choice.name == name)
            let accepted = try SpeechServer(address: choice.address).url.absoluteString
            #expect(accepted == choice.address)
            #expect((suggestion.tip == nil) == (suggestion.command == nil))
        }
    }
}
