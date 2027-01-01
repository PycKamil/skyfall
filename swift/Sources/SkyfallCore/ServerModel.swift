import Foundation

public struct ModelServer: Equatable, Sendable {
    public let url: URL
    public let model: String

    public init(address: String, model: String) throws {
        let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedModel.isEmpty else {
            throw SkyfallError("Model server name is empty. Set SKYFALL_MODEL_SERVER_NAME (or skyfall.modelServerName) to the model name your server exposes.")
        }
        let lower = trimmedModel.lowercased()
        guard !lower.hasSuffix("-cloud"), !lower.hasSuffix(":cloud") else {
            throw SkyfallError("Model server model '\(trimmedModel)' runs elsewhere (cloud). Use a model that runs on this Mac.")
        }

        let raw = Self.fullAddress(address)
        guard let parsed = URL(string: raw), let scheme = parsed.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            throw SkyfallError("Model server address must start with http:// or https:// (got '\(raw)').")
        }
        guard let host = parsed.host?.lowercased(), host == "127.0.0.1" || host == "::1" || host == "localhost" else {
            throw SkyfallError("Model server must be on this Mac (host 127.0.0.1, ::1, or localhost), not '\(parsed.host ?? raw)'.")
        }
        if parsed.user != nil || parsed.password != nil {
            throw SkyfallError("Model server address must not include a user or password.")
        }
        if parsed.query != nil || parsed.fragment != nil {
            throw SkyfallError("Model server address must not include a query or fragment.")
        }
        var path = parsed.path
        while path.hasSuffix("/") { path.removeLast() }
        if path.lowercased() == "/v1" { path = "" }
        guard path.isEmpty else {
            throw SkyfallError("Model server address has an unsupported path '\(parsed.path)'. Use the server root, for example http://127.0.0.1:11434.")
        }
        guard var components = URLComponents(url: parsed, resolvingAgainstBaseURL: false) else {
            throw SkyfallError("Model server address '\(raw)' is not a valid URL.")
        }
        components.path = ""
        components.query = nil
        components.fragment = nil
        guard let url = components.url else {
            throw SkyfallError("Model server address '\(raw)' is not a valid URL.")
        }
        self.url = url
        self.model = trimmedModel
    }

    /// ":11434", "11434" and "localhost:11434" are enough for a server on this Mac.
    static func fullAddress(_ typed: String) -> String {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty || text.contains("://") { return text }
        let port = text.hasPrefix(":") ? String(text.dropFirst()) : text
        return Int(port) == nil ? "http://\(text)" : "http://127.0.0.1:\(port)"
    }

    public static func configured(environment: [String: String] = ProcessInfo.processInfo.environment, defaults: UserDefaults = .standard) throws -> ModelServer? {
        let envAddress = environment["SKYFALL_MODEL_SERVER"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !envAddress.isEmpty {
            let name = environment["SKYFALL_MODEL_SERVER_NAME"] ?? ""
            return try ModelServer(address: envAddress, model: name)
        }
        let defAddress = (defaults.string(forKey: "skyfall.modelServer") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !defAddress.isEmpty {
            let name = defaults.string(forKey: "skyfall.modelServerName") ?? ""
            return try ModelServer(address: defAddress, model: name)
        }
        return nil
    }
}

/// How likely the model finds each choice; 0 for one it does not list. Not
/// scaled up to 1: a model that wanted to say something else stays unsure.
public func choiceProbabilities(_ listed: [(token: String, logprob: Double)], choices: [String]) throws -> [Double] {
    guard !choices.isEmpty else { throw SkyfallError("no choices to score") }
    var masses = Array(repeating: 0.0, count: choices.count)
    var any = false
    for entry in listed {
        let token = entry.token.trimmingCharacters(in: .whitespaces)
        guard !token.isEmpty else { continue }
        guard let index = matchChoice(token: token, choices: choices) else { continue }
        masses[index] += exp(entry.logprob)
        any = true
    }
    guard any else {
        let said = listed.prefix(3).map { "\"\($0.token)\"" }.joined(separator: ", ")
        throw SkyfallError("the model on the server answered with none of the choices Skyfall gave it (it said \(said))")
    }
    return masses
}

private func isLetterID(_ choice: String) -> Bool {
    choice.count == 1 && choice.first?.unicodeScalars.first.map({ CharacterSet.letters.contains($0) && $0.isASCII }) == true
}

private func matchChoice(token: String, choices: [String]) -> Int? {
    for (i, choice) in choices.enumerated() {
        if isLetterID(choice) {
            if token == choice { return i }
        } else {
            if token.lowercased() == choice.lowercased() { return i }
        }
    }
    // Prefix match for word choices only.
    let tokenLower = token.lowercased()
    guard tokenLower.count >= 2 else { return nil }
    var match: Int?
    for (i, choice) in choices.enumerated() where !isLetterID(choice) {
        if choice.lowercased().hasPrefix(tokenLower) {
            if match != nil { return nil }
            match = i
        }
    }
    return match
}

/// Lets the caller of a model take its question back. A model call blocks its
/// thread, so the call itself has to look.
public enum ModelStop {
    @TaskLocal public static var isRequested: @Sendable () -> Bool = { false }

    static var isSet: Bool { isRequested() || Task.isCancelled }
}

/// The model that answers, for what the app says about it.
public enum ModelInUse: Equatable, Sendable {
    case builtIn
    case server(address: String, model: String)
    /// The server is not running, so the built-in model answers.
    case builtInInstead(address: String)

    public static func configured() -> ModelInUse {
        guard let server = try? ModelServer.configured() else { return .builtIn }
        return .server(address: server.url.absoluteString, model: server.model)
    }
}

/// Thrown when nothing answers at the address.
private struct ServerNotRunning: Error {
    let address: String
    var message: SkyfallError { SkyfallError("The model server is not running at \(address). Start it and try again.") }
}

public final class ServerModel: Model {
    private let server: ModelServer
    private let builtIn: () throws -> any Model
    private let session: URLSession
    private let lock = NSLock()
    private let builtInLock = NSLock()
    private var builtInModel: (any Model)?
    private var ready = false
    private var count = 0
    private var preparedLines: String?
    private var preparedElements: [ModelElement] = []
    private var routerAppName: String?
    private var routerSummary: String = ""
    private var inUse: ModelInUse
    private var onUse: (@Sendable (ModelInUse) -> Void)?

    public init(server: ModelServer, builtIn: @escaping () throws -> any Model, session: URLSession? = nil) {
        self.server = server
        self.builtIn = builtIn
        inUse = .server(address: server.url.absoluteString, model: server.model)
        if let session {
            self.session = session
        } else {
            self.session = URLSession(configuration: Self.configuration(), delegate: RedirectBlocker(), delegateQueue: nil)
        }
    }

    /// The models a server says it has. No redirects and no proxy, as for every request here.
    public static func names(at url: URL) async throws -> [String] {
        struct List: Decodable {
            struct Entry: Decodable { let id: String }
            let data: [Entry]
        }
        let session = URLSession(configuration: configuration(), delegate: RedirectBlocker(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, _) = try await session.data(from: url.appendingPathComponent("v1/models"))
        return try JSONDecoder().decode(List.self, from: data).data.map(\.id).sorted()
    }

    private static func configuration() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.connectionProxyDictionary = [:]
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 120
        return config
    }

    /// Called when the built-in model takes over, and when the server is back.
    public func setOnUse(_ report: @escaping @Sendable (ModelInUse) -> Void) {
        lock.withLock { onUse = report }
    }

    private func answered(by model: ModelInUse) {
        let report = lock.withLock { () -> (@Sendable (ModelInUse) -> Void)? in
            guard inUse != model else { return nil }
            inUse = model
            return onUse
        }
        report?(model)
    }

    /// Asks the server; the built-in model answers when nothing runs there. The
    /// next question goes to the server again.
    private func orBuiltIn<T>(_ ask: () throws -> T, _ instead: (any Model) throws -> T) throws -> T {
        do {
            return try ask()
        } catch let error as ServerNotRunning {
            answered(by: .builtInInstead(address: error.address))
            // Loading it takes seconds, and its answer cannot be stopped.
            if ModelStop.isSet { throw CancellationError() }
            guard let model = try? ensureBuiltIn(), (try? model.ensureReady()) != nil else { throw error.message }
            if ModelStop.isSet { throw CancellationError() }
            return try instead(model)
        }
    }

    public var name: String { "server(\(server.model))" }
    public var loadMs: Double { 0 }

    public var recordedCallCount: Int {
        lock.lock(); defer { lock.unlock() }
        return count
    }

    public func resetRecordedCallCount() {
        lock.lock(); count = 0; lock.unlock()
    }

    private func bumpCount() {
        lock.lock(); count += 1; lock.unlock()
    }

    public func ensureReady() throws -> Double {
        lock.lock()
        if ready { lock.unlock(); return 0 }
        lock.unlock()
        return try orBuiltIn({
            _ = try choiceRequest(system: "Reply with one word.", user: "yes or no?", choices: ["yes", "no"], timeout: 120)
            lock.withLock { ready = true }
            return 0
        }, { try $0.ensureReady() })
    }

    public func prepare(_ elements: [ModelElement]) throws -> Double {
        let lines = prefixLines(selection(elements, task: "", shortlist: nil).candidates)
        lock.withLock { (preparedLines, preparedElements) = (lines, elements) }
        return 0
    }

    public func prepareShuffled(_ elements: [ModelElement]) throws -> Double { 0 }

    public func decide(_ elements: [ModelElement], task: String, shortlist: Int?) throws -> ModelDecision {
        let prepared = preparedSelection(elements, task: task, shortlist: shortlist)
        // What `verify` asks about.
        lock.withLock { (preparedLines, preparedElements) = (prepared.lines, prepared.indices.map { elements[$0] }) }
        return try orBuiltIn(
            { try decide(prepared, task: task, map: { $0 }) },
            { try $0.decide(elements, task: task, shortlist: shortlist) }
        )
    }

    private func decide(
        _ prepared: (key: String, lines: String, indices: [Int], candidates: [(id: String, role: String, label: String)]),
        task: String, map: (Int) -> Int
    ) throws -> ModelDecision {
        let started = DispatchTime.now()
        let probs = try choiceRequest(system: decideSystemText(prepared.lines), user: task, choices: prepared.candidates.map { $0.id } + ["none"], timeout: 60)
        let best = bestIndex(probs)
        return ModelDecision(
            index: best < prepared.indices.count ? map(prepared.indices[best]) : nil,
            p: probs[best], decideMs: elapsedMsPublic(started)
        )
    }

    public func decideShuffled(_ elements: [ModelElement], task: String, shortlist: Int?) throws -> ModelDecision {
        let permutation = shufflePermutation(elements)
        let shuffled = permutation.map { elements[$0] }
        let prepared = preparedSelection(shuffled, task: task, shortlist: shortlist)
        return try orBuiltIn(
            { try decide(prepared, task: task, map: { permutation[$0] }) },
            { try $0.decideShuffled(elements, task: task, shortlist: shortlist) }
        )
    }

    public func decideShortcuts(_ elements: [ModelElement], task: String, shortlist: Int?) throws -> ModelDecision {
        try orBuiltIn(
            { try decide(preparedSelection(elements, task: task, shortlist: shortlist), task: task, map: { $0 }) },
            { try $0.decideShortcuts(elements, task: task, shortlist: shortlist) }
        )
    }

    public func prepareRouter(appName: String?, summary: String) throws -> Double {
        lock.lock(); routerAppName = appName; routerSummary = summary; lock.unlock()
        return 0
    }

    public func route(_ task: String) throws -> RouteDecision {
        lock.lock(); let appName = routerAppName; let summary = routerSummary; lock.unlock()
        let started = DispatchTime.now()
        let targets = routerTargets(useLetters: true)
        return try orBuiltIn({
            let probs = try choiceRequest(system: routerSystemText(appName: appName, summary: summary, useLetters: true), user: task, choices: targets, timeout: 60)
            let best = bestIndex(probs)
            return RouteDecision(
                route: routeFromTarget(targets[best], useLetters: true), p: probs[best], prefillMs: 0, routeMs: elapsedMsPublic(started)
            )
        }, {
            _ = try $0.prepareRouter(appName: appName, summary: summary)
            return try $0.route(task)
        })
    }

    public func verify(label: String, role: String, task: String) throws -> VerifyResult {
        let (lines, elements) = lock.withLock { (preparedLines, preparedElements) }
        guard let lines else { throw SkyfallError("no prepared screen for verification") }
        let started = DispatchTime.now()
        return try orBuiltIn({
            let probs = try choiceRequest(system: decideSystemText(lines), user: verifyUserText(task: task, label: label, role: role), choices: ["yes", "no"], timeout: 60)
            let ms = elapsedMsPublic(started)
            return VerifyResult(text: probs[0] >= 0.5 ? "yes" : "no", pYes: probs[0], firstTokenMs: ms, totalMs: ms)
        }, {
            _ = try $0.prepare(elements)
            return try $0.verify(label: label, role: role, task: task)
        })
    }

    /// Always the built-in model: the threshold for the second opinion on an
    /// agent's step was measured on it, and says nothing about another one.
    public func judge(instructions: String, question: String, answers: [String]) throws -> [Double] {
        try ensureBuiltIn().judge(instructions: instructions, question: question, answers: answers)
    }

    /// The built-in model answers "What is 17 times 4?" with any screen in front
    /// of it. Others take "Answer from the screen" at its word and refuse.
    static let generalKnowledge =
        "If the request is general knowledge or arithmetic and not about the screen, answer it from what you know.\n"

    public func generate(_ prompt: String, maxTokens: Int) throws -> String {
        try generate(prompt, maxTokens: maxTokens, progress: nil)
    }

    public func generate(_ prompt: String, maxTokens: Int, progress: ReplyProgress?) throws -> String {
        try orBuiltIn({
            let prompt = prompt.replacingOccurrences(
                of: TREE_ANSWER_INSTRUCTION, with: TREE_ANSWER_INSTRUCTION + Self.generalKnowledge
            )
            let cleaned = stripThinking(try textRequest(prompt, maxTokens: maxTokens, timeout: 60))
            if let progress { progress(cleaned) }
            return cleaned
        }, { try $0.generate(prompt, maxTokens: maxTokens, progress: progress) })
    }

    public func ground(image: URL, target: String) throws -> GroundPoint {
        try ensureBuiltIn().ground(image: image, target: target)
    }

    public func answer(image: URL, question: String) throws -> AnswerResult {
        try ensureBuiltIn().answer(image: image, question: question)
    }

    public func answer(image: URL, question: String, progress: ReplyProgress?) throws -> AnswerResult {
        try ensureBuiltIn().answer(image: image, question: question, progress: progress)
    }

    private func ensureBuiltIn() throws -> any Model {
        // Held while it is made: two of them would take twice the memory.
        try builtInLock.withLock {
            if let builtInModel { return builtInModel }
            let model = try builtIn()
            builtInModel = model
            return model
        }
    }

    public func setSpeculativeDecoding(_ on: Bool) throws {
        try builtInLock.withLock { builtInModel }?.setSpeculativeDecoding(on)
    }

    private func bestIndex(_ probs: [Double]) -> Int {
        probs.indices.max { probs[$0] < probs[$1] } ?? 0
    }

    private func choiceRequest(system: String, user: String, choices: [String], timeout: TimeInterval) throws -> [Double] {
        let body: [String: Any] = [
            "model": server.model,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": user],
            ],
            "max_tokens": 1,
            "temperature": 0,
            "logprobs": true,
            "top_logprobs": 10, // LM Studio refuses more
            "reasoning_effort": "none",
            "stream": false,
        ]
        let data = try post(body: body, timeout: timeout)
        let listed = try parseTopLogprobs(data)
        return try choiceProbabilities(listed, choices: choices)
    }

    private func textRequest(_ prompt: String, maxTokens: Int, timeout: TimeInterval) throws -> String {
        let body: [String: Any] = [
            "model": server.model,
            "messages": [["role": "user", "content": prompt]],
            "max_tokens": maxTokens,
            "temperature": 0,
            // Thinking would use up the tokens before the answer starts.
            "reasoning_effort": "none",
            "stream": false,
        ]
        let data = try post(body: body, timeout: timeout)
        return try parseContent(data)
    }

    private func post(body: [String: Any], timeout: TimeInterval) throws -> Data {
        bumpCount()
        let url = server.url.appendingPathComponent("v1/chat/completions")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.timeoutInterval = timeout
        return try perform(request)
    }

    private func perform(_ request: URLRequest) throws -> Data {
        if ModelStop.isSet { throw CancellationError() }
        let sem = DispatchSemaphore(value: 0)
        let box = ResultBox()
        let task = session.dataTask(with: request) { data, response, error in
            box.data = data
            box.response = response
            box.error = error
            sem.signal()
        }
        task.resume()
        while sem.wait(timeout: .now() + .milliseconds(20)) == .timedOut {
            guard ModelStop.isSet else { continue }
            task.cancel()
            throw CancellationError()
        }
        if let error = box.error {
            throw mapError(error)
        }
        guard let http = box.response as? HTTPURLResponse, let data = box.data else {
            throw SkyfallError("No response from the model server at \(server.url.absoluteString). Is it running?")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw SkyfallError(serverErrorMessage(data: data, status: http.statusCode))
        }
        answered(by: .server(address: server.url.absoluteString, model: server.model))
        return data
    }

    private func mapError(_ error: Error) -> Error {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain {
            switch ns.code {
            case NSURLErrorCannotConnectToHost, NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed, NSURLErrorNetworkConnectionLost:
                return ServerNotRunning(address: server.url.absoluteString)
            case NSURLErrorTimedOut:
                return SkyfallError("The model server at \(server.url.absoluteString) took too long to answer. Is it loaded and running?")
            case NSURLErrorAppTransportSecurityRequiresSecureConnection:
                return SkyfallError("The model server at \(server.url.absoluteString) needs a secure connection. Use https or a local http address.")
            default:
                break
            }
        }
        if (error as? SkyfallError) != nil { return error }
        let msg = ns.localizedDescription
        if msg.lowercased().contains("connect") {
            return ServerNotRunning(address: server.url.absoluteString)
        }
        return SkyfallError("Could not reach the model server at \(server.url.absoluteString): \(msg)")
    }

    private func serverErrorMessage(data: Data, status: Int) -> String {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let err = obj["error"] as? [String: Any], let message = err["message"] as? String {
                return "Model server error: \(truncate(message, 300))"
            }
            if let message = obj["message"] as? String {
                return "Model server error: \(truncate(message, 300))"
            }
        }
        let text = String(data: data, encoding: .utf8) ?? ""
        if !text.isEmpty { return "Model server error (\(status)): \(truncate(text, 300))" }
        return "Model server error (\(status)) at \(server.url.absoluteString)."
    }

    private func parseTopLogprobs(_ data: Data) throws -> [(token: String, logprob: Double)] {
        let obj = try JSONSerialization.jsonObject(with: data)
        guard let root = obj as? [String: Any],
              let choices = root["choices"] as? [[String: Any]],
              let first = choices.first else {
            throw SkyfallError("The model server returned an unreadable response.")
        }
        guard let logprobs = first["logprobs"] as? [String: Any] else {
            throw SkyfallError("this server or model gives no likelihoods (logprobs), which Skyfall needs")
        }
        guard let content = logprobs["content"] as? [[String: Any]], let tokenInfo = content.first else {
            throw SkyfallError("this server or model gives no likelihoods (logprobs), which Skyfall needs")
        }
        guard let top = tokenInfo["top_logprobs"] as? [[String: Any]] else {
            throw SkyfallError("this server or model gives no likelihoods (logprobs), which Skyfall needs")
        }
        var out: [(token: String, logprob: Double)] = []
        for item in top {
            guard let token = item["token"] as? String else { continue }
            let lp: Double
            if let v = item["logprob"] as? Double { lp = v }
            else if let v = item["logprob"] as? Int { lp = Double(v) }
            else if let v = item["logprob"] as? NSNumber { lp = v.doubleValue }
            else { continue }
            out.append((token: token, logprob: lp))
        }
        if out.isEmpty {
            throw SkyfallError("this server or model gives no likelihoods (logprobs), which Skyfall needs")
        }
        return out
    }

    private func parseContent(_ data: Data) throws -> String {
        let obj = try JSONSerialization.jsonObject(with: data)
        guard let root = obj as? [String: Any],
              let choices = root["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any] else {
            throw SkyfallError("The model server returned an unreadable response.")
        }
        if let content = message["content"] as? String { return content }
        // Some servers return content parts.
        if let parts = message["content"] as? [[String: Any]] {
            return parts.compactMap { $0["text"] as? String }.joined()
        }
        return ""
    }
}

private func truncate(_ s: String, _ max: Int) -> String {
    if s.count <= max { return s }
    return String(s.prefix(max)) + "..."
}

func stripThinking(_ text: String) -> String {
    var s = text
    // Remove <think>...</think> blocks.
    while let start = s.range(of: "<think>") {
        if let end = s.range(of: "</think>", range: start.upperBound..<s.endIndex) {
            s.removeSubrange(start.lowerBound..<end.upperBound)
        } else {
            s.removeSubrange(start.lowerBound..<s.endIndex)
            break
        }
    }
    // Some models emit a "thinking" field separately; content may start with leftover whitespace.
    return s.trimmingCharacters(in: .whitespacesAndNewlines)
}

private final class ResultBox: @unchecked Sendable {
    var data: Data?
    var response: URLResponse?
    var error: Error?
}

final class RedirectBlocker: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
