import Foundation

// ---------------------------------------------------------------------------
// Local loopback-only MLX RSI bridge backend (activated only when
// SKYFALL_MLX_URL=http://127.0.0.1:<port> is explicitly set).
// Rejects non-http(s) schemes, non-loopback hosts, and HTTP redirects to
// preserve Skyfall's local-only invariant.
// ---------------------------------------------------------------------------

/// Rejects every HTTP redirect so a loopback server can never steer requests
/// off-loopback or onto a different scheme.
final class LoopbackRedirectBlocker: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

private func finiteDouble(_ value: Any?, default fallback: Double = 0.0) -> Double {
    guard let number = value as? Double, number.isFinite else { return fallback }
    return number
}

public final class MlxBridgeModel: Model, @unchecked Sendable {
    public let name: String = "mlx-rsi-fused"
    public var loadMs: Double { callLock.withLock { _loadMs } }

    private let baseURL: URL
    private let session: URLSession
    private let redirectBlocker: LoopbackRedirectBlocker
    private let visionModelURL: URL?
    private let visionLitertLib: URL?
    private let visionDispatchDir: URL?
    private var visionBackend: FfiModel?
    private let callLock = NSLock()
    private var _loadMs: Double = 0.0
    private var _callCount = 0

    private static let requestTimeout: TimeInterval = 60
    private static let loopbackHosts: Set<String> = ["127.0.0.1", "localhost", "::1", "[::1]"]

    public var recordedCallCount: Int { callLock.withLock { _callCount } }
    public func resetRecordedCallCount() { callLock.withLock { _callCount = 0 } }
    private func bumpCall() { callLock.withLock { _callCount += 1 } }

    public init(
        urlString: String,
        visionModelURL: URL? = nil,
        litertLib: URL? = nil,
        dispatchDir: URL? = nil
    ) throws {
        guard !urlString.isEmpty,
              let url = URL(string: urlString),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host?.lowercased(),
              Self.loopbackHosts.contains(host),
              url.user == nil,
              url.password == nil
        else {
            throw SkyfallError(
                "SKYFALL_MLX_URL must use http or https with a local loopback host (127.0.0.1, localhost, or ::1)"
            )
        }
        self.baseURL = url
        self.visionModelURL = visionModelURL
        self.visionLitertLib = litertLib
        self.visionDispatchDir = dispatchDir
        self.redirectBlocker = LoopbackRedirectBlocker()
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = Self.requestTimeout
        cfg.timeoutIntervalForResource = Self.requestTimeout
        cfg.httpShouldSetCookies = false
        cfg.urlCache = nil
        self.session = URLSession(configuration: cfg, delegate: redirectBlocker, delegateQueue: nil)
    }

    deinit {
        session.invalidateAndCancel()
    }

    private func lazyVisionBackend() throws -> FfiModel {
        try callLock.withLock {
            if let existing = visionBackend { return existing }
            guard let modelURL = visionModelURL else {
                throw SkyfallError("MLX text bridge has no local vision fallback configured")
            }
            let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            let defaultLibDir = cwd.appendingPathComponent("build/runtime/lib")
            let defaultLib = defaultLibDir.appendingPathComponent("liblitert-lm.dylib")
            let resolvedLib = visionLitertLib ?? (FileManager.default.fileExists(atPath: defaultLib.path) ? defaultLib : nil)
            let resolvedDispatch = visionDispatchDir ?? (FileManager.default.fileExists(atPath: defaultLibDir.appendingPathComponent("libLiteRtDispatch_AppleCoreAI.dylib").path) ? defaultLibDir : nil)
            let backend = try FfiModel(
                model: modelURL,
                libOverride: resolvedLib,
                dispatchOverride: resolvedDispatch
            )
            _ = try backend.ensureReady()
            visionBackend = backend
            return backend
        }
    }

    private func send(_ request: URLRequest, context: String) throws -> [String: Any] {
        var req = request
        req.timeoutInterval = Self.requestTimeout

        let sema = DispatchSemaphore(value: 0)
        final class Box: @unchecked Sendable {
            var data: Data?
            var error: Error?
            var status: Int = 0
        }
        let box = Box()
        let task = session.dataTask(with: req) { data, resp, err in
            box.data = data
            box.error = err
            box.status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            sema.signal()
        }
        task.resume()
        if sema.wait(timeout: .now() + Self.requestTimeout + 5) == .timedOut {
            task.cancel()
            throw SkyfallError("\(context) timed out")
        }

        if let err = box.error { throw SkyfallError("\(context) error: \(err)") }
        guard box.status == 200, let data = box.data else {
            let msg = box.data.flatMap { String(data: $0, encoding: .utf8) } ?? "status \(box.status)"
            throw SkyfallError("\(context) HTTP \(box.status): \(msg)")
        }
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw SkyfallError("\(context) returned invalid JSON")
        }
        return obj
    }

    private func post(_ path: String, payload: [String: Any]) throws -> [String: Any] {
        var req = URLRequest(url: baseURL.appendingPathComponent(path))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)
        return try send(req, context: "MLX bridge")
    }

    public func ensureReady() throws -> Double {
        let req = URLRequest(url: baseURL.appendingPathComponent("health"))
        let obj = try send(req, context: "MLX bridge health")
        let ms = finiteDouble(obj["load_ms"], default: 0.0)
        return callLock.withLock {
            _loadMs = max(0.0, ms)
            return _loadMs
        }
    }

    private func serializeElements(_ elements: [ModelElement]) -> [[String: String]] {
        elements.map { ["role": $0.role, "label": $0.label] }
    }

    private func boundedIndex(_ raw: Any?, count: Int) -> Int? {
        guard let idx = raw as? Int, idx >= 0, idx < count else { return nil }
        return idx
    }

    public func prepare(_ elements: [ModelElement]) throws -> Double {
        let obj = try post("prepare", payload: ["elements": serializeElements(elements), "slot": "base"])
        return finiteDouble(obj["prefill_ms"])
    }

    public func prepareShuffled(_ elements: [ModelElement]) throws -> Double {
        let shuffled = shuffledModelElements(elements)
        let obj = try post("prepare", payload: ["elements": serializeElements(shuffled), "slot": "shuffled"])
        return finiteDouble(obj["prefill_ms"])
    }

    public func decide(_ elements: [ModelElement], task: String, shortlist: Int?) throws -> ModelDecision {
        let obj = try post("decide", payload: [
            "elements": serializeElements(elements),
            "task": task,
            "slot": "base",
        ])
        let reused = obj["reused_fused"] as? Bool ?? false
        if !reused { bumpCall() }
        return ModelDecision(
            index: boundedIndex(obj["index"], count: elements.count),
            p: finiteDouble(obj["p"]),
            prefillMs: finiteDouble(obj["prefill_ms"]),
            decideMs: finiteDouble(obj["decide_ms"])
        )
    }

    public func decideShuffled(_ elements: [ModelElement], task: String, shortlist: Int?) throws -> ModelDecision {
        bumpCall()
        let permutation = shufflePermutation(elements)
        let shuffled = permutation.map { elements[$0] }
        let obj = try post("decide", payload: [
            "elements": serializeElements(shuffled),
            "task": task,
            "slot": "shuffled",
        ])
        let mapped = boundedIndex(obj["index"], count: permutation.count).map { permutation[$0] }
        return ModelDecision(
            index: mapped,
            p: finiteDouble(obj["p"]),
            prefillMs: finiteDouble(obj["prefill_ms"]),
            decideMs: finiteDouble(obj["decide_ms"])
        )
    }

    public func decideShortcuts(_ elements: [ModelElement], task: String, shortlist: Int?) throws -> ModelDecision {
        bumpCall()
        let obj = try post("decide", payload: [
            "elements": serializeElements(elements),
            "task": task,
            "slot": "shortcut",
        ])
        return ModelDecision(
            index: boundedIndex(obj["index"], count: elements.count),
            p: finiteDouble(obj["p"]),
            prefillMs: finiteDouble(obj["prefill_ms"]),
            decideMs: finiteDouble(obj["decide_ms"])
        )
    }

    public func prepareRouter(appName: String?, summary: String) throws -> Double {
        let obj = try post("prepare_router", payload: [
            "app_name": appName ?? "",
            "summary": summary,
        ])
        return finiteDouble(obj["prefill_ms"])
    }

    public func route(_ task: String) throws -> RouteDecision {
        bumpCall()
        let obj = try post("fused_route", payload: ["task": task])
        let routeStr = obj["route"] as? String ?? ""
        return RouteDecision(
            route: Route(rawValue: routeStr),
            p: finiteDouble(obj["p"]),
            prefillMs: finiteDouble(obj["prefill_ms"]),
            routeMs: finiteDouble(obj["route_ms"])
        )
    }

    public func generate(_ prompt: String, maxTokens: Int) throws -> String {
        try generate(prompt, maxTokens: maxTokens, progress: nil)
    }

    public func generate(_ prompt: String, maxTokens: Int, progress: ReplyProgress?) throws -> String {
        bumpCall()
        let obj = try post("generate", payload: ["prompt": prompt, "max_tokens": maxTokens])
        let text = obj["text"] as? String ?? ""
        if !text.isEmpty { progress?(text) }
        return text
    }

    public func ground(image: URL, target: String) throws -> GroundPoint {
        bumpCall()
        return try lazyVisionBackend().ground(image: image, target: target)
    }

    public func answer(image: URL, question: String) throws -> AnswerResult {
        try answer(image: image, question: question, progress: nil)
    }

    public func answer(image: URL, question: String, progress: ReplyProgress?) throws -> AnswerResult {
        // Fast OCR + MLX GPU path for text-bearing images (invoices, dialogs,
        // documents) — ~300 ms and 0 extra RAM vs ~6.6 s loading the VLM runtime.
        // Falls back cleanly to the ANE VLM backend when OCR text is insufficient
        // or the question asks about non-text visual content.
        let started = DispatchTime.now()
        let ocrLines = readScreenText(image, limitMs: 400)
        let ocrText = ocrLines.map(\.text).joined(separator: "\n")
        if ocrText.count >= 20 {
            let prompt = """
                <|turn>system
                Answer the question concisely in 1 short sentence using only the OCR text from the screen image.
                If the OCR text does not contain the answer (for example, it asks about a photo, color, or image without text), reply with exactly: NEED_VISION
                Screen OCR text:
                \(ocrText)
                Question: \(question)
                <turn|>
                """
            bumpCall()
            if let obj = try? post("generate", payload: ["prompt": prompt, "max_tokens": 64]),
               let text = obj["text"] as? String
            {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty, !trimmed.uppercased().contains("NEED_VISION") {
                    progress?(trimmed)
                    let totalMs = elapsedMsPublic(started)
                    let firstMs = finiteDouble(obj["first_token_ms"], default: totalMs)
                    return AnswerResult(
                        text: trimmed,
                        firstTokenMs: max(0.0, min(firstMs, totalMs)),
                        totalMs: totalMs
                    )
                }
            }
        }
        bumpCall()
        return try lazyVisionBackend().answer(image: image, question: question, progress: progress)
    }

    public func verify(label: String, role: String, task: String) throws -> VerifyResult {
        bumpCall()
        let obj = try post("verify", payload: ["label": label, "role": role, "task": task])
        let text = obj["text"] as? String ?? "no"
        let pYes = finiteDouble(obj["p_yes"])
        let ms = finiteDouble(obj["ms"])
        return VerifyResult(text: text, pYes: pYes, firstTokenMs: ms, totalMs: ms)
    }
}
