import Foundation
import Testing
@testable import SkyfallCore

private final class StubProtocol: URLProtocol, @unchecked Sendable {
    static let lock = NSLock()
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    static func set(_ handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?) {
        lock.lock(); self.handler = handler; lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        let handler = Self.handler
        Self.lock.unlock()
        do {
            guard let handler else { throw URLError(.badServerResponse) }
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private func stubbedSession(delegate: URLSessionTaskDelegate? = nil) -> URLSession {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [StubProtocol.self]
    config.timeoutIntervalForRequest = 5
    config.timeoutIntervalForResource = 5
    return URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
}

private func jsonResponse(_ object: Any, status: Int = 200, url: URL = URL(string: "http://127.0.0.1/v1/chat/completions")!) -> (HTTPURLResponse, Data) {
    let data = try! JSONSerialization.data(withJSONObject: object)
    let resp = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
    return (resp, data)
}

private func logprobsResponse(tokens: [(String, Double)], content: String = "x") -> Any {
    return [
        "choices": [[
            "message": ["role": "assistant", "content": content],
            "logprobs": [
                "content": [[
                    "token": content,
                    "logprob": -0.1,
                    "top_logprobs": tokens.map { ["token": $0.0, "logprob": $0.1] }
                ]]
            ]
        ]]
    ]
}

private func decodeBody(_ request: URLRequest) -> [String: Any] {
    let data: Data
    if let body = request.httpBody { data = body }
    else if let stream = request.httpBodyStream {
        stream.open(); defer { stream.close() }
        var buf = Data()
        let tmp = UnsafeMutablePointer<UInt8>.allocate(capacity: 4096)
        defer { tmp.deallocate() }
        while stream.hasBytesAvailable {
            let n = stream.read(tmp, maxLength: 4096)
            if n <= 0 { break }
            buf.append(tmp, count: n)
        }
        data = buf
    } else { return [:] }
    return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
}

private final class CountingBuiltIn: Model, @unchecked Sendable {
    var groundCalls = 0
    var answerCalls = 0
    var ensureReadyCalls = 0
    var prepared: [String] = []
    var router = ""
    let name = "builtin"
    let loadMs = 0.0
    func ensureReady() throws -> Double { ensureReadyCalls += 1; return 0 }
    func prepare(_ elements: [ModelElement]) throws -> Double { prepared = elements.map(\.label); return 0 }
    func decide(_ elements: [ModelElement], task: String, shortlist: Int?) throws -> ModelDecision { ModelDecision(index: 1, p: 0.9) }
    func prepareRouter(appName: String?, summary: String) throws -> Double { router = "\(appName ?? "") \(summary)"; return 0 }
    func route(_ task: String) throws -> RouteDecision { RouteDecision(route: .press, p: 0.9) }
    func verify(label: String, role: String, task: String) throws -> VerifyResult { VerifyResult(text: "built in", pYes: 1, firstTokenMs: 0, totalMs: 0) }
    func judge(instructions: String, question: String, answers: [String]) throws -> [Double] { [0.25, 0.75] }
    func generate(_ prompt: String, maxTokens: Int, progress: ReplyProgress?) throws -> String { "built in" }
    func generate(_ prompt: String, maxTokens: Int) throws -> String { "built in" }
    func ground(image: URL, target: String) throws -> GroundPoint { groundCalls += 1; return GroundPoint(y: 1, x: 2, raw: "ok") }
    func answer(image: URL, question: String) throws -> AnswerResult { answerCalls += 1; return AnswerResult(text: "pic", firstTokenMs: 0, totalMs: 0) }
    func answer(image: URL, question: String, progress: ReplyProgress?) throws -> AnswerResult { answerCalls += 1; progress?("pic"); return AnswerResult(text: "pic", firstTokenMs: 0, totalMs: 0) }
}

/// A server that takes the request and never answers.
private final class SilentProtocol: URLProtocol, @unchecked Sendable {
    static let open = Locked(0)

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { Self.open.with { $0 += 1 } }
    override func stopLoading() { Self.open.with { $0 -= 1 } }
}

private func serverModel(builtIn: CountingBuiltIn) throws -> ServerModel {
    try ServerModel(
        server: ModelServer(address: "http://127.0.0.1:9999", model: "m"), builtIn: { builtIn }, session: stubbedSession()
    )
}

@Suite(.serialized)
struct ServerModelTests {
    @Test("A port is enough for a server on this Mac", arguments: [
        (":11434", "http://127.0.0.1:11434"), ("11434", "http://127.0.0.1:11434"),
        ("localhost:11434 ", "http://localhost:11434"), ("http://127.0.0.1:11434/v1", "http://127.0.0.1:11434"),
    ])
    func shortAddress(_ typed: String, _ url: String) throws {
        #expect(try ModelServer(address: typed, model: "m").url.absoluteString == url)
    }

    @Test("A short address elsewhere is refused like a full one", arguments: ["example.com", "192.168.1.5:11434"])
    func shortAddressElsewhere(_ typed: String) {
        #expect(throws: SkyfallError.self) { try ModelServer(address: typed, model: "m") }
    }

    @Test
    func addressesAcceptedAndNormalized() throws {
        let a = try ModelServer(address: "http://127.0.0.1:11434", model: "m")
        #expect(a.url.absoluteString == "http://127.0.0.1:11434")
        let b = try ModelServer(address: "http://localhost:11434/", model: "m")
        #expect(b.url.absoluteString == "http://localhost:11434")
        let c = try ModelServer(address: "http://127.0.0.1:11434/v1", model: "m")
        #expect(c.url.absoluteString == "http://127.0.0.1:11434")
        let d = try ModelServer(address: "https://localhost:1234/v1/", model: "m")
        #expect(d.url.absoluteString == "https://localhost:1234")
        let e = try ModelServer(address: "http://[::1]:8080", model: "m")
        #expect(e.url.host == "::1")
    }

    @Test
    func addressesRefused() {
        #expect(throws: (any Error).self) { try ModelServer(address: "http://example.com", model: "m") }
        #expect(throws: (any Error).self) { try ModelServer(address: "ftp://127.0.0.1:1", model: "m") }
        #expect(throws: (any Error).self) { try ModelServer(address: "http://user@127.0.0.1:1", model: "m") }
        #expect(throws: (any Error).self) { try ModelServer(address: "http://127.0.0.1:1?q=1", model: "m") }
        #expect(throws: (any Error).self) { try ModelServer(address: "http://127.0.0.1:1#x", model: "m") }
        #expect(throws: (any Error).self) { try ModelServer(address: "http://127.0.0.1:1/other", model: "m") }
        #expect(throws: (any Error).self) { try ModelServer(address: "http://127.0.0.1:1", model: "") }
        #expect(throws: (any Error).self) { try ModelServer(address: "http://127.0.0.1:1", model: "llama-cloud") }
        #expect(throws: (any Error).self) { try ModelServer(address: "http://127.0.0.1:1", model: "foo:cloud") }
    }

    @Test
    func settingsOrder() throws {
        let env = ["SKYFALL_MODEL_SERVER": "http://127.0.0.1:1/v1", "SKYFALL_MODEL_SERVER_NAME": "env-model"]
        let defaults = UserDefaults(suiteName: "ServerModelTests.\(UUID().uuidString)")!
        defaults.set("http://localhost:9", forKey: "skyfall.modelServer")
        defaults.set("def-model", forKey: "skyfall.modelServerName")
        let s = try ModelServer.configured(environment: env, defaults: defaults)
        #expect(s?.url.absoluteString == "http://127.0.0.1:1")
        #expect(s?.model == "env-model")

        let env2: [String: String] = [:]
        let s2 = try ModelServer.configured(environment: env2, defaults: defaults)
        #expect(s2?.url.absoluteString == "http://localhost:9")
        #expect(s2?.model == "def-model")

        let empty = UserDefaults(suiteName: "ServerModelTests.\(UUID().uuidString)")!
        let s3 = try ModelServer.configured(environment: [:], defaults: empty)
        #expect(s3 == nil)
    }

    @Test
    func choiceProbabilitiesCaseSpacesDuplicates() throws {
        // IDs are case-sensitive; spaces trimmed; duplicates add up.
        let listed: [(String, Double)] = [(" A", log(0.5)), ("A", log(0.25)), ("B", log(0.125)), ("b", log(0.125))]
        let probs = try choiceProbabilities(listed, choices: ["A", "B", "C"])
        #expect(abs(probs[0] - 0.75) < 0.001)
        #expect(abs(probs[1] - 0.125) < 0.001) // only "B" matches, not "b"
        #expect(probs[2] == 0)
    }

    @Test("A model that wanted to say something else is unsure, not 98% sure")
    func choicesWithLittleProbability() throws {
        let probs = try choiceProbabilities([("I", -0.01), ("yes", -7), ("no", -11)], choices: ["yes", "no"])
        #expect(probs[0] > probs[1])
        #expect(probs[0] < 0.01)
    }

    @Test("An unclear answer is not a yes")
    func unclearVerification() throws {
        let model = try serverModel(builtIn: CountingBuiltIn())
        StubProtocol.set { _ in jsonResponse(logprobsResponse(tokens: [("I", -0.01), ("yes", -7), ("no", -11)])) }
        defer { StubProtocol.set(nil) }
        _ = try model.prepare([ModelElement(role: "AXButton", label: "OK")])
        let verified = try model.verify(label: "OK", role: "AXButton", task: "press ok")
        #expect(verified.text == "no")
        #expect(verified.pYes < 0.01)
    }

    @Test("The second opinion on an agent's step comes from the built-in model")
    func judgesWithBuiltIn() throws {
        let builtIn = CountingBuiltIn()
        let model = try serverModel(builtIn: builtIn)
        StubProtocol.set { _ in
            Issue.record("the server was asked")
            throw URLError(.badServerResponse)
        }
        defer { StubProtocol.set(nil) }
        #expect(try model.judge(instructions: "You judge.", question: "How?", answers: ["yes", "no"]) == [0.25, 0.75])
    }

    @Test("Without the server the built-in model answers everything, and the server is used again once it is back")
    func builtInInstead() throws {
        let builtIn = CountingBuiltIn()
        let model = try serverModel(builtIn: builtIn)
        let used = Locked<[ModelInUse]>([])
        model.setOnUse { model in used.with { $0.append(model) } }
        StubProtocol.set { _ in throw URLError(.cannotConnectToHost) }
        defer { StubProtocol.set(nil) }

        let elements = [ModelElement(role: "AXButton", label: "OK"), ModelElement(role: "AXButton", label: "Cancel")]
        _ = try model.ensureReady()
        #expect(try model.decide(elements, task: "ok", shortlist: nil).index == 1)
        #expect(try model.verify(label: "OK", role: "AXButton", task: "ok").text == "built in")
        #expect(builtIn.prepared == ["OK", "Cancel"])
        _ = try model.prepareRouter(appName: "Safari", summary: "Go")
        #expect(try model.route("press enter").route == .press)
        #expect(builtIn.router == "Safari Go")
        #expect(try model.generate("Hi", maxTokens: 5) == "built in")
        #expect(used.with { $0 } == [.builtInInstead(address: "http://127.0.0.1:9999")])

        StubProtocol.set { _ in jsonResponse(logprobsResponse(tokens: [("A", -0.01), ("none", -5)])) }
        #expect(try model.decide(elements, task: "ok", shortlist: nil).index == 0)
        #expect(used.with { $0.last } == .server(address: "http://127.0.0.1:9999", model: "m"))
    }

    @Test("A question about a screen may be answered from general knowledge, too")
    func generalKnowledge() throws {
        let sent = Locked("")
        StubProtocol.set { request in
            let messages = decodeBody(request)["messages"] as? [[String: String]]
            sent.with { $0 = messages?.first?["content"] ?? "" }
            return jsonResponse(["choices": [["message": ["content": "Paris."]]]])
        }
        defer { StubProtocol.set(nil) }
        let model = try serverModel(builtIn: CountingBuiltIn())
        let prompt = treeAnswerPrompt([], question: "What is the capital of France?")
        #expect(try model.generate(prompt, maxTokens: 5) == "Paris.")
        #expect(sent.with { $0 }.contains(ServerModel.generalKnowledge))
        #expect(!prompt.contains(ServerModel.generalKnowledge), "the built-in model keeps the prompt it was trained on")
        _ = try model.generate("Hi", maxTokens: 5)
        #expect(sent.with { $0 } == "Hi")
    }

    @Test("A server that answers with an error is not replaced")
    func errorIsNoReasonToSwitch() throws {
        let builtIn = CountingBuiltIn()
        let model = try serverModel(builtIn: builtIn)
        StubProtocol.set { _ in jsonResponse(["error": ["message": "no such model"]], status: 404) }
        defer { StubProtocol.set(nil) }
        #expect(throws: SkyfallError.self) { try model.generate("Hi", maxTokens: 5) }
        #expect(builtIn.ensureReadyCalls == 0)
    }

    @Test("After Stop the built-in model is not loaded for a server that is gone")
    func stopBeforeFallback() throws {
        let builtIn = CountingBuiltIn()
        let model = try serverModel(builtIn: builtIn)
        let stopped = Locked(false)
        StubProtocol.set { _ in
            stopped.with { $0 = true }
            throw URLError(.cannotConnectToHost)
        }
        defer { StubProtocol.set(nil) }
        ModelStop.$isRequested.withValue({ stopped.with { $0 } }) {
            #expect(throws: CancellationError.self) { try model.generate("Hi", maxTokens: 5) }
        }
        #expect(builtIn.ensureReadyCalls == 0)
    }

    @Test("Stop ends the call at once, and the calls after it")
    func stopCancels() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SilentProtocol.self]
        let builtIn = CountingBuiltIn()
        let server = try ModelServer(address: "http://127.0.0.1:9999", model: "m")
        let model = ServerModel(server: server, builtIn: { builtIn }, session: URLSession(configuration: config))
        let stopped = Locked(false)
        let started = ContinuousClock.now
        let asked = Task.detached {
            ModelStop.$isRequested.withValue({ stopped.with { $0 } }) {
                (0..<2).map { _ in Result { try model.generate("Hi", maxTokens: 5) } }
            }
        }
        while SilentProtocol.open.with({ $0 }) == 0 { try await Task.sleep(for: .milliseconds(5)) }
        stopped.with { $0 = true }
        for answer in await asked.value {
            #expect(throws: CancellationError.self) { try answer.get() }
        }
        #expect(ContinuousClock.now - started < .seconds(5))
        while SilentProtocol.open.with({ $0 }) > 0, ContinuousClock.now - started < .seconds(5) {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(SilentProtocol.open.with { $0 } == 0) // the connection is closed too
        #expect(builtIn.ensureReadyCalls == 0)
    }

    @Test
    func choiceProbabilitiesNothingListedThrows() {
        #expect(throws: (any Error).self) {
            try choiceProbabilities([("Z", log(0.9))], choices: ["A", "B"])
        }
    }

    @Test
    func choiceProbabilitiesNoneMatches() throws {
        // "none" against letter ids accept "none", "None", "non", "no"
        let probs1 = try choiceProbabilities([("none", log(1.0))], choices: ["A", "B", "none"])
        #expect(probs1[2] > probs1[0])
        let probs2 = try choiceProbabilities([("None", log(1.0))], choices: ["A", "B", "none"])
        #expect(probs2[2] > probs2[0])
        let probs3 = try choiceProbabilities([("non", log(1.0))], choices: ["A", "B", "none"])
        #expect(probs3[2] > probs3[0])
        let probs4 = try choiceProbabilities([("no", log(1.0))], choices: ["A", "B", "none"])
        #expect(probs4[2] > probs4[0])
    }

    @Test
    func choiceProbabilitiesWordCaseInsensitive() throws {
        let probs = try choiceProbabilities([("YES", log(0.9)), ("No", log(0.1))], choices: ["yes", "no"])
        #expect(probs[0] > probs[1])
    }

    @Test
    func requestBody() throws {
        let server = try ModelServer(address: "http://127.0.0.1:9999/v1", model: "mymodel")
        let session = stubbedSession()
        let model = ServerModel(server: server, builtIn: { CountingBuiltIn() }, session: session)

        var seen: [String: Any] = [:]
        StubProtocol.set { req in
            seen = decodeBody(req)
            return jsonResponse(logprobsResponse(tokens: [("yes", -0.1), ("no", -2.0)]))
        }
        defer { StubProtocol.set(nil) }

        _ = try model.decide([ModelElement(role: "AXButton", label: "OK")], task: "press ok", shortlist: nil)

        #expect(seen["model"] as? String == "mymodel")
        #expect(seen["max_tokens"] as? Int == 1)
        #expect(seen["temperature"] as? Int == 0 || seen["temperature"] as? Double == 0)
        #expect(seen["logprobs"] as? Bool == true)
        #expect(seen["top_logprobs"] as? Int == 10)
        #expect(seen["reasoning_effort"] as? String == "none")
        #expect(seen["stream"] as? Bool == false)
        let messages = seen["messages"] as? [[String: Any]]
        #expect(messages?.count == 2)
        #expect(messages?[0]["role"] as? String == "system")
        #expect(messages?[1]["role"] as? String == "user")
        let system = messages?[0]["content"] as? String ?? ""
        let user = messages?[1]["content"] as? String ?? ""
        // No <|turn> marks in server prompts.
        #expect(!system.contains("<|turn>"))
        #expect(!user.contains("<|turn>"))
        // Wording matches the built-in prompt parts.
        #expect(system.contains("You pick the UI element for the next step of a task."))
        #expect(user == "press ok")
    }

    @Test
    func routeUsesLettersAndDecodes() throws {
        let server = try ModelServer(address: "http://127.0.0.1:9999", model: "m")
        let model = ServerModel(server: server, builtIn: { CountingBuiltIn() }, session: stubbedSession())
        var seen: [String: Any] = [:]
        StubProtocol.set { req in
            seen = decodeBody(req)
            return jsonResponse(logprobsResponse(tokens: [("p", -0.01), ("c", -2.0)]))
        }
        defer { StubProtocol.set(nil) }
        _ = try model.prepareRouter(appName: "Safari", summary: "AXButton \"Go\"")
        let d = try model.route("press enter")
        #expect(d.route == .press)
        let messages = seen["messages"] as? [[String: Any]]
        let system = messages?[0]["content"] as? String ?? ""
        #expect(system.contains("Answer with exactly one of the letters"))
        #expect(system.contains("p = press"))
        #expect(system.contains("Frontmost app: Safari"))
    }

    @Test
    func verify() throws {
        let server = try ModelServer(address: "http://127.0.0.1:9999", model: "m")
        let model = ServerModel(server: server, builtIn: { CountingBuiltIn() }, session: stubbedSession())
        StubProtocol.set { req in
            let body = decodeBody(req)
            let msgs = body["messages"] as? [[String: Any]]
            let user = msgs?.last?["content"] as? String ?? ""
            if user.contains("Does clicking that element perform the request?") {
                return jsonResponse(logprobsResponse(tokens: [("yes", -0.01), ("no", -4.0)]))
            }
            return jsonResponse(logprobsResponse(tokens: [("A", -0.1), ("none", -1.0)]))
        }
        defer { StubProtocol.set(nil) }

        _ = try model.prepare([ModelElement(role: "AXButton", label: "OK")])
        let v = try model.verify(label: "OK", role: "AXButton", task: "press ok")
        #expect(v.text == "yes")
        #expect(v.pYes > 0.9)
    }

    @Test("verify asks about the main screen, not the shuffled or the shortcut one")
    func verifyKeepsTheMainScreen() throws {
        let server = try ModelServer(address: "http://127.0.0.1:9999", model: "m")
        let model = ServerModel(server: server, builtIn: { CountingBuiltIn() }, session: stubbedSession())
        let systems = Locked<[String]>([])
        StubProtocol.set { req in
            let messages = decodeBody(req)["messages"] as? [[String: Any]]
            systems.with { $0.append(messages?.first?["content"] as? String ?? "") }
            return jsonResponse(logprobsResponse(tokens: [("A", -0.1), ("yes", -0.1), ("none", -3.0)]))
        }
        defer { StubProtocol.set(nil) }

        let elements = (0..<6).map { ModelElement(role: "AXButton", label: "Item \($0)") }
        _ = try model.decide(elements, task: "tap", shortlist: nil)
        _ = try model.prepareShuffled(elements)
        _ = try model.decideShuffled(elements, task: "tap", shortlist: nil)
        _ = try model.decideShortcuts([ModelElement(role: "AXMenuItem", label: "Copy")], task: "tap", shortlist: nil)
        _ = try model.verify(label: "Item 0", role: "AXButton", task: "tap")
        let asked = systems.with { $0 }
        #expect(asked.last == asked.first)
        #expect(asked[1] != asked[0])
    }

    @Test
    func shuffledMapping() throws {
        let server = try ModelServer(address: "http://127.0.0.1:9999", model: "m")
        let model = ServerModel(server: server, builtIn: { CountingBuiltIn() }, session: stubbedSession())
        let elements = (0..<6).map { ModelElement(role: "AXButton", label: "Item \($0)") }
        let perm = shufflePermutation(elements)
        // Force the model to always pick "A" (first candidate in the shuffled list).
        StubProtocol.set { _ in jsonResponse(logprobsResponse(tokens: [("A", -0.01), ("none", -5.0)])) }
        defer { StubProtocol.set(nil) }
        let d = try model.decideShuffled(elements, task: "tap", shortlist: nil)
        // "A" maps to the first element in shuffled order = original index perm[0].
        #expect(d.index == perm[0])
        #expect(d.p > 0.9)
    }

    @Test
    func redirectRefused() throws {
        let server = try ModelServer(address: "http://127.0.0.1:9999", model: "m")
        let session = stubbedSession(delegate: RedirectBlocker())
        let model = ServerModel(server: server, builtIn: { CountingBuiltIn() }, session: session)
        StubProtocol.set { req in
            let resp = HTTPURLResponse(url: req.url!, statusCode: 302, httpVersion: nil, headerFields: ["Location": "http://127.0.0.1:9999/other"])!
            return (resp, Data())
        }
        defer { StubProtocol.set(nil) }
        #expect(throws: (any Error).self) {
            try model.decide([ModelElement(role: "AXButton", label: "OK")], task: "x", shortlist: nil)
        }
    }

    @Test
    func notRunningErrorText() throws {
        let server = try ModelServer(address: "http://127.0.0.1:9999", model: "m")
        // Nor is there a built-in model to use instead.
        let model = ServerModel(server: server, builtIn: { throw SkyfallError("not installed") }, session: stubbedSession())
        StubProtocol.set { _ in throw URLError(.cannotConnectToHost) }
        defer { StubProtocol.set(nil) }
        do {
            _ = try model.decide([ModelElement(role: "AXButton", label: "OK")], task: "x", shortlist: nil)
            #expect(Bool(false))
        } catch {
            let msg = "\(error)"
            #expect(msg.contains("not running at http://127.0.0.1:9999"))
            #expect(msg.contains("Start it"))
        }
    }

    @Test
    func errorTexts() throws {
        let server = try ModelServer(address: "http://127.0.0.1:9999", model: "m")
        let model = ServerModel(server: server, builtIn: { CountingBuiltIn() }, session: stubbedSession())

        // Server's own error.
        StubProtocol.set { _ in jsonResponse(["error": ["message": String(repeating: "x", count: 500)]], status: 400) }
        do {
            _ = try model.decide([ModelElement(role: "AXButton", label: "OK")], task: "x", shortlist: nil)
            #expect(Bool(false))
        } catch {
            let msg = "\(error)"
            #expect(msg.contains("Model server error:"))
            #expect(msg.count < 360) // capped
        }

        // No logprobs.
        StubProtocol.set { _ in jsonResponse(["choices": [["message": ["role": "assistant", "content": "yes"]]]]) }
        do {
            _ = try model.decide([ModelElement(role: "AXButton", label: "OK")], task: "x", shortlist: nil)
            #expect(Bool(false))
        } catch {
            #expect("\(error)".contains("no likelihoods (logprobs)"))
        }
        StubProtocol.set(nil)
    }

    @Test
    func builtInOnlyForPictures() throws {
        let server = try ModelServer(address: "http://127.0.0.1:9999", model: "m")
        let builtIn = CountingBuiltIn()
        let model = ServerModel(server: server, builtIn: { builtIn }, session: stubbedSession())
        StubProtocol.set { _ in jsonResponse(logprobsResponse(tokens: [("A", -0.1), ("none", -2.0)])) }
        defer { StubProtocol.set(nil) }

        _ = try model.prepare([ModelElement(role: "AXButton", label: "OK")])
        _ = try model.decide([ModelElement(role: "AXButton", label: "OK")], task: "ok", shortlist: nil)
        #expect(builtIn.groundCalls == 0)
        #expect(builtIn.answerCalls == 0)
        #expect(builtIn.ensureReadyCalls == 0)

        _ = try model.ground(image: URL(fileURLWithPath: "/tmp/x.png"), target: "button")
        #expect(builtIn.groundCalls == 1)
        _ = try model.answer(image: URL(fileURLWithPath: "/tmp/x.png"), question: "what?")
        #expect(builtIn.answerCalls == 1)
        _ = try model.answer(image: URL(fileURLWithPath: "/tmp/x.png"), question: "what?", progress: nil)
        #expect(builtIn.answerCalls == 2)
    }
}

private final class Locked<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: T
    init(_ value: T) { self.value = value }
    func with<R>(_ body: (inout T) -> R) -> R { lock.lock(); defer { lock.unlock() }; return body(&value) }
}
