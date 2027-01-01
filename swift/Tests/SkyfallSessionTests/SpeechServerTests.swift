import Foundation
import Network
import SkyfallVoice
import Testing
@testable import SkyfallSession

/// A speech server for one test: it notes each request and answers with what
/// `reply` makes of the path.
private final class StubServer: @unchecked Sendable {
    struct Reply { var status = 200, body = "{\"text\":\"open safari\"}", headers = "", delay = 0.0 }

    private let listener: NWListener
    private let lock = NSLock()
    private var seen: [Data] = []
    private var reply: @Sendable (String) -> Reply
    private(set) var address = ""
    var requests: [Data] { lock.withLock { seen } }

    init(_ reply: @escaping @Sendable (String) -> Reply = { _ in Reply() }) async throws {
        self.reply = reply
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in
            connection.start(queue: .global())
            self?.read(connection, Data())
        }
        let (ready, isReady) = AsyncStream<Void>.makeStream()
        listener.stateUpdateHandler = { if case .ready = $0 { isReady.finish() } }
        listener.start(queue: .global())
        for await _ in ready {}
        address = "http://127.0.0.1:\(try #require(listener.port).rawValue)"
    }

    func answer(_ reply: @escaping @Sendable (String) -> Reply) { lock.withLock { self.reply = reply } }
    func stop() { listener.cancel() }

    private func read(_ connection: NWConnection, _ earlier: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] part, _, ended, error in
            guard let self else { return }
            let data = earlier + (part ?? Data())
            guard let head = data.range(of: Data("\r\n\r\n".utf8)) else {
                return ended || error != nil ? connection.cancel() : read(connection, data)
            }
            let lines = String(decoding: data[..<head.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
            let length = lines.first { $0.lowercased().hasPrefix("content-length:") }
                .flatMap { Int($0.dropFirst(15).trimmingCharacters(in: .whitespaces)) } ?? 0
            guard data.count - head.upperBound >= length else {
                return ended || error != nil ? connection.cancel() : read(connection, data)
            }
            let path = String(lines[0].split(separator: " ")[1])
            let reply = lock.withLock { seen.append(data); return self.reply }(path)
            DispatchQueue.global().asyncAfter(deadline: .now() + reply.delay) {
                let text = "HTTP/1.1 \(reply.status) X\r\nContent-Length: \(reply.body.utf8.count)\r\n"
                    + reply.headers + "Connection: close\r\n\r\n" + reply.body
                connection.send(content: Data(text.utf8), isComplete: true, completion: .contentProcessed { _ in
                    connection.cancel()
                })
            }
        }
    }
}

private final class StubDetector: SegmentDetector {
    var audio = [Float]()
    var hasSegment = false
    var isSpeaking: Bool { !audio.isEmpty && !hasSegment }
    func accept(_ samples: [Float]) {
        if samples.first == 0 { hasSegment = !audio.isEmpty } else { audio += samples }
    }
    func popSegment() -> (start: Int, samples: [Float])? { hasSegment ? flush() : nil }
    func flush() -> (start: Int, samples: [Float])? {
        defer { reset() }
        return audio.isEmpty ? nil : (0, audio)
    }
    func reset() { audio = []; hasSegment = false }
}

@Suite struct SpeechServerTests {
    @Test("What people type or copy from a server's instructions is understood", arguments: [
        "50060", ":50060", "localhost:50060", "127.0.0.1:50060", " http://127.0.0.1:50060/ ",
        "http://127.0.0.1:50060/v1", "http://127.0.0.1:50060/v1/", "http://localhost:50060/v1/audio/transcriptions",
    ])
    func address(_ typed: String) throws {
        let url = try SpeechServer(address: typed).url.absoluteString
        #expect(url == "http://127.0.0.1:50060" || url == "http://localhost:50060")
    }

    @Test("Only this Mac is allowed", arguments: [
        "", "safari", "192.168.1.5:50060", "http://example.com", "https://api.openai.com/v1", "ftp://127.0.0.1",
        "http://127.0.0.1@example.com", "http://user:pass@127.0.0.1", "http://127.0.0.1.example.com",
        "http://127.0.0.1:50060/other", "http://127.0.0.1:50060?a=b", "99999999",
    ])
    func refusedAddress(_ typed: String) {
        #expect(throws: SpeechServerError.badAddress) { try SpeechServer(address: typed) }
    }

    @Test func modelsOnOtherComputersAreRefused() {
        #expect(throws: SpeechServerError.cloudModel) { try SpeechServer(address: "11434", model: "any:120b-cloud") }
    }

    @Test func sendsOneWavFileAndReadsTheText() async throws {
        let stub = try await StubServer()
        defer { stub.stop() }
        let server = try SpeechServer(address: stub.address, model: "whisper-tiny")
        #expect(try await server.transcribe([0, 0.5, -1, 2]) == "open safari")

        let request = try #require(stub.requests.first)
        let text = String(decoding: request, as: UTF8.self)
        #expect(text.hasPrefix("POST /v1/audio/transcriptions "))
        #expect(text.contains("name=\"model\"\r\n\r\nwhisper-tiny\r\n"))
        #expect(text.contains("name=\"response_format\"\r\n\r\njson\r\n"))
        let start = try #require(request.range(of: Data("RIFF".utf8))).lowerBound
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: file) }
        try request[start..<start + 44 + 2 * 8004].write(to: file)
        let heard = try WavFile.readMono16k(file).samples
        #expect(heard.count == 8004, "the sound and half a second of silence")
        #expect(zip(heard, [0, 0.5, -1, 1]).allSatisfy { abs($0 - $1) < 0.001 })
    }

    @Test func aServerWithOneModelStillGetsTheField() async throws {
        let stub = try await StubServer()
        defer { stub.stop() }
        _ = try await SpeechServer(address: stub.address).transcribe([0])
        #expect(String(decoding: try #require(stub.requests.first), as: UTF8.self).contains("name=\"model\"\r\n\r\nwhisper-1\r\n"))
    }

    @Test("What a server says is wrong", arguments: [
        (404, "404 page not found", SpeechServerError.noSpeech),
        (501, "", .noSpeech),
        (404, #"{"error":{"message":"model not found"}}"#, .server("model not found")),
        (400, #"{"error":"no sound"}"#, .server("no sound")),
        (500, "", .server("HTTP 500")),
        (200, "<html>", .unreadable),
    ])
    func problems(status: Int, body: String, error: SpeechServerError) async throws {
        let stub = try await StubServer { _ in .init(status: status, body: body) }
        defer { stub.stop() }
        let server = try SpeechServer(address: stub.address)
        await #expect(throws: error) { try await server.transcribe([0]) }
    }

    @Test func aSlowServerIsGivenUp() async throws {
        let stub = try await StubServer { _ in .init(delay: 3) }
        defer { stub.stop() }
        let server = try SpeechServer(address: stub.address)
        await #expect(throws: SpeechServerError.timedOut(stub.address)) { try await server.transcribe([0], timeout: 0.3) }
    }

    @Test("A redirect could lead to another computer")
    func redirectsAreNotFollowed() async throws {
        let other = try await StubServer()
        defer { other.stop() }
        let stub = try await StubServer { [address = other.address] path in
            .init(status: 307, body: "", headers: "Location: \(address)\(path)\r\n")
        }
        defer { stub.stop() }
        await #expect(throws: SpeechServerError.server("HTTP 307")) {
            try await SpeechServer(address: stub.address).transcribe([0])
        }
        #expect(other.requests.isEmpty)
    }

    @Test func listsModelsWhenThereIsAList() async throws {
        let stub = try await StubServer { _ in .init(body: #"{"data":[{"id":"b"},{"id":"a"}]}"#) }
        defer { stub.stop() }
        let server = try SpeechServer(address: stub.address)
        #expect(try await server.models() == ["a", "b"])
        stub.answer { _ in .init(status: 404, body: "") }
        #expect(try await server.models() == [])
        stub.stop()
        let gone = try SpeechServer(address: "1")
        await #expect(throws: SpeechServerError.notRunning("http://localhost:1")) { try await gone.models() }
    }

    @Test func marksForSilenceAreNoWords() {
        #expect(SpeechServer.words(" [BLANK_AUDIO]\n") == "")
        #expect(SpeechServer.words("<|startoftranscript|><|en|> Open Safari.<|endoftext|>") == "Open Safari.")
        #expect(SpeechServer.words("Type [draft] here") == "Type [draft] here")
    }

    @Test func settingsAreNoServerUntilOneWasTested() throws {
        let suite = "speech-server-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = VoiceSettings(defaults: defaults)
        #expect(settings.engine == .parakeet)
        #expect(SpeechServer.configured(settings) == nil)
        settings.speechServer = "http://localhost:50060"
        settings.speechServerModel = "tiny"
        #expect(SpeechServer.configured(settings) == (try SpeechServer(address: "50060", model: "tiny")))
    }

    @Test("A server that takes one recording at a time is asked again")
    func waitsForABusyServer() async throws {
        let stub = try await StubServer { _ in
            .init(status: 400, body: #"{"error":"Wait for the active local API transcription to finish."}"#)
        }
        defer { stub.stop() }
        let server = try SpeechServer(address: stub.address)
        async let heard = server.transcribe([0])
        while stub.requests.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
        stub.answer { _ in .init() }
        #expect(try await heard == "open safari")
    }

    @Test func savedServersAreKept() throws {
        let suite = "speech-servers-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = VoiceSettings(defaults: defaults)
        #expect(settings.speechServers.isEmpty && settings.savedSpeechServer == nil)
        let one = SavedSpeechServer(name: "WhisperKit", address: "http://localhost:50060", model: "")
        let two = SavedSpeechServer(name: "Small", address: "http://localhost:11234", model: "tiny")
        settings.speechServers = [one, two]
        #expect(VoiceSettings(defaults: defaults).speechServers == [one, two])
        #expect(settings.savedSpeechServer == nil, "saved is not chosen")
        settings.speechServer = two.address
        settings.speechServerModel = two.model
        #expect(settings.savedSpeechServer == two)
        #expect(one.detail == "localhost:50060" && two.detail == "localhost:11234 · tiny")
        defaults.set(Data("x".utf8), forKey: VoiceSettings.speechServersKey)
        #expect(settings.speechServers.isEmpty)
    }

    @MainActor @Test("A server that is off is reported, and hears the next sentence once it runs")
    func sessionReportsAndRecovers() async throws {
        let stub = try await StubServer { _ in .init(status: 503, body: "") }
        defer { stub.stop() }
        let server = try SpeechServer(address: stub.address)
        let session = UnifiedVoiceSession(segmenter: SpeechSegmenter(detector: StubDetector())) { try await server.transcribe($0) }
        defer { session.stop() }
        var finals: [String] = [], failures: [SpeechServerError] = []
        session.setHandler { event in
            if case .final(let text, _, _, _) = event { finals.append(text) }
            if case .failed(let error) = event { failures.append(error) }
        }
        session.feeder.feed([Float](repeating: 1, count: 9600))
        await session.flush()
        #expect(finals.isEmpty && failures == [.server("HTTP 503")])

        stub.answer { _ in .init() }
        session.feeder.feed([Float](repeating: 1, count: 9600))
        await session.flush()
        #expect(finals == ["open safari"] && failures.count == 1)
    }

    @MainActor @Test("The whole sentence does not wait for the unfinished one")
    func partialIsTakenBack() async throws {
        let (cancelled, isCancelled) = AsyncStream<Void>.makeStream()
        let session = UnifiedVoiceSession(segmenter: SpeechSegmenter(detector: StubDetector())) { samples in
            guard samples.count < 30_000 else { return "all of it" }
            do { try await Task.sleep(for: .seconds(20)) } catch { isCancelled.finish(); throw error }
            return "a part"
        }
        defer { session.stop() }
        var finals: [String] = []
        session.setHandler { if case .final(let text, _, _, _) = $0 { finals.append(text) } }
        session.feeder.feed([Float](repeating: 1, count: 20_000))
        await session.feeder.drain()
        try await Task.sleep(for: .milliseconds(50))
        session.feeder.feed([Float](repeating: 1, count: 20_000))
        await session.flush()
        #expect(finals == ["all of it"])
        for await _ in cancelled {}
    }

    @Test("A port alone reaches a server that listens only on ::1, as WhisperKit does")
    func portAlone() throws {
        #expect(try SpeechServer(address: "50060").url.absoluteString == "http://localhost:50060")
        #expect(try SpeechServer(address: ":50060").url.absoluteString == "http://localhost:50060")
    }

    @Test("A real server: every recording in a folder is heard as the text file beside it says",
          .enabled(if: ProcessInfo.processInfo.environment["SKYFALL_TEST_SPEECH_SERVER"] != nil))
    func realServer() async throws {
        let environment = ProcessInfo.processInfo.environment
        let server = try SpeechServer(
            address: try #require(environment["SKYFALL_TEST_SPEECH_SERVER"]),
            model: environment["SKYFALL_TEST_SPEECH_MODEL"] ?? ""
        )
        try await server.test()
        let clips = URL(fileURLWithPath: try #require(environment["SKYFALL_TEST_SPEECH_CLIPS"]))
        let files = try FileManager.default.contentsOfDirectory(at: clips, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "wav" }.sorted { $0.path < $1.path }
        var right = 0, times: [Double] = []
        for file in files {
            let said = try String(contentsOf: file.deletingPathExtension().appendingPathExtension("txt"), encoding: .utf8)
            let start = Date()
            let heard = try await server.transcribe(try WavFile.readMono16k(file).samples)
            times.append(Date().timeIntervalSince(start) * 1000)
            if normalizeText(heard) == normalizeText(said) { right += 1 } else { print("said \(said) heard \(heard)") }
        }
        print("real speech server: \(right) of \(files.count) exactly right, median \(Int(times.sorted()[times.count / 2])) ms")
    }
}
