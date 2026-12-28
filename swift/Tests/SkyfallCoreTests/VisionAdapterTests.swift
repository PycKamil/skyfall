import ApplicationServices
import CoreGraphics
import Foundation
import Testing
@testable import SkyfallCore

// ---------------------------------------------------------------------------
// VisionAdapterTests — optional visual-question-answering adapter
//
// The adapter is strictly for VQA: grounding stays on Model.ground, the tree
// text answer keeps precedence, and an unconfigured install is unchanged.
// ---------------------------------------------------------------------------

private let expectedSystemPrompt = "Answer the user's question about the image accurately and concisely in plain text. Only state facts visible in the image. If the image does not contain enough information to answer, clearly say you cannot tell from the image rather than guessing."

private let redirectRefusedMessage =
    "vision server redirect refused; Skyfall only sends vision requests to the configured loopback address"

private let benchImage = SkyfallCore.repoRoot()
    .appendingPathComponent("tests/fixtures/bench-ui.png")

private func makeElement(
    _ label: String, role: String = "AXButton", x: Double = 10, y: Double = 10
) -> Element {
    Element(id: "?", role: role, label: label, x: x, y: y, width: 80, height: 24, enabled: true)
}

private func sparseElements() -> [Element] {
    [
        makeElement("Home"),
        makeElement("About", y: 40),
    ]
}

private func makeArgs(
    task: String, image: URL? = benchImage, treeFile: URL? = nil, noVision: Bool = false,
    routeThreshold: Double = 0.8, visionAnswerer: (any VisionAnswerer)? = nil,
    visionCancellation: VisionCancellationToken? = nil,
    expectedTargetPid: Int32? = nil,
    liveVisionCapture: LiveVisionCapture? = nil,
    visionCache: VisionCache? = nil,
    runExternalVision: ((() throws -> AnswerResult) throws -> AnswerResult)? = nil
) -> ActArgs {
    var args = ActArgs(
        task: task, treeFile: treeFile, image: image, threshold: 0.9, noVision: noVision,
        shortlist: nil, model: URL(fileURLWithPath: "/none"),
        litertLib: nil, dispatchDir: nil, routeThreshold: routeThreshold
    )
    args.visionAnswerer = visionAnswerer
    args.visionCancellation = visionCancellation
    args.expectedTargetPid = expectedTargetPid
    args.liveVisionCapture = liveVisionCapture
    args.visionCache = visionCache
    args.runExternalVision = runExternalVision
    return args
}

private func freshDefaults() -> (UserDefaults, String) {
    let suite = "SkyfallVisionAdapterTests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    return (defaults, suite)
}

private final class ProgressRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [String] = []

    func record(_ text: String) {
        lock.lock()
        stored.append(text)
        lock.unlock()
    }

    var values: [String] {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }
}

private final class LockedBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: T?

    func set(_ newValue: T) {
        lock.lock()
        value = newValue
        lock.unlock()
    }

    func get() -> T? {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

private final class SpyVisionAnswerer: VisionAnswerer, @unchecked Sendable {
    let name: String
    let reply: String
    let allowsLiveCapture: Bool
    private let cacheIdentityValue: String?
    private let failure: (any Error)?
    var onAnswer: (@Sendable () throws -> Void)?

    private let lock = NSLock()
    private var callCount = 0
    private var seenQuestions: [String] = []
    private var seenImages: [URL] = []
    private var seenCancellations: [VisionCancellationToken?] = []

    init(
        name: String = "spy-adapter", reply: String = "adapter answer",
        allowsLiveCapture: Bool = false, cacheIdentity: String? = nil,
        failure: (any Error)? = nil
    ) {
        self.name = name
        self.reply = reply
        self.allowsLiveCapture = allowsLiveCapture
        self.cacheIdentityValue = cacheIdentity
        self.failure = failure
    }

    var cacheIdentity: String { cacheIdentityValue ?? name }

    var calls: Int {
        lock.lock()
        defer { lock.unlock() }
        return callCount
    }

    var lastQuestion: String? {
        lock.lock()
        defer { lock.unlock() }
        return seenQuestions.last
    }

    var lastImage: URL? {
        lock.lock()
        defer { lock.unlock() }
        return seenImages.last
    }

    var lastCancellation: VisionCancellationToken? {
        lock.lock()
        defer { lock.unlock() }
        return seenCancellations.last.flatMap { $0 }
    }

    func answer(
        image: URL, question: String, progress: ReplyProgress?,
        cancellation: VisionCancellationToken?
    ) throws -> AnswerResult {
        lock.lock()
        callCount += 1
        seenQuestions.append(question)
        seenImages.append(image)
        seenCancellations.append(cancellation)
        let hook = onAnswer
        lock.unlock()
        try hook?()
        if let failure { throw failure }
        progress?(reply)
        return AnswerResult(text: reply, firstTokenMs: 1.0, totalMs: 2.0)
    }
}

private final class VisionAdapterSpyModel: Model, @unchecked Sendable {
    var name: String { "vision-adapter-spy" }
    var loadMs: Double { 0 }

    var routeDecision = RouteDecision(route: .answer, p: 0.95)
    var decideResult = ModelDecision(index: nil, p: 0)
    var shuffledResult = ModelDecision(index: nil, p: 0)
    var generateReply = "tree answer"
    var answerReply = "model answer"
    var groundPoint = GroundPoint(y: 500, x: 500, raw: "500 500")

    private let lock = NSLock()
    private var generateCount = 0
    private var answerCount = 0
    private var groundCount = 0

    var generateCalls: Int {
        lock.lock()
        defer { lock.unlock() }
        return generateCount
    }

    var answerCalls: Int {
        lock.lock()
        defer { lock.unlock() }
        return answerCount
    }

    var groundCalls: Int {
        lock.lock()
        defer { lock.unlock() }
        return groundCount
    }

    func ensureReady() throws -> Double { 0 }
    func prepare(_ elements: [ModelElement]) throws -> Double { 0 }
    func decide(_ elements: [ModelElement], task: String, shortlist: Int?) throws -> ModelDecision {
        decideResult
    }
    func ground(image: URL, target: String) throws -> GroundPoint {
        lock.lock()
        groundCount += 1
        lock.unlock()
        return groundPoint
    }
    func prepareShuffled(_ elements: [ModelElement]) throws -> Double { 0 }
    func decideShuffled(_ elements: [ModelElement], task: String, shortlist: Int?) throws -> ModelDecision {
        shuffledResult
    }
    func decideShortcuts(_ elements: [ModelElement], task: String, shortlist: Int?) throws -> ModelDecision {
        decideResult
    }
    func prepareRouter(appName: String?, summary: String) throws -> Double { 0 }
    func route(_ task: String) throws -> RouteDecision { routeDecision }
    func generate(_ prompt: String, maxTokens: Int) throws -> String {
        lock.lock()
        generateCount += 1
        lock.unlock()
        return generateReply
    }
    func generate(_ prompt: String, maxTokens: Int, progress: ReplyProgress?) throws -> String {
        let text = try generate(prompt, maxTokens: maxTokens)
        progress?(text)
        return text
    }
    func answer(image: URL, question: String) throws -> AnswerResult {
        lock.lock()
        answerCount += 1
        lock.unlock()
        return AnswerResult(text: answerReply, firstTokenMs: 1.0, totalMs: 2.0)
    }
    func answer(image: URL, question: String, progress: ReplyProgress?) throws -> AnswerResult {
        let result = try answer(image: image, question: question)
        progress?(result.text)
        return result
    }
    func verify(label: String, role: String, task: String) throws -> VerifyResult {
        VerifyResult(text: "yes", pYes: 0.95, firstTokenMs: 0, totalMs: 0)
    }
}

private final class TempFiles {
    let dir: URL

    init() throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-vision-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    func write(_ name: String, _ bytes: [UInt8]) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try Data(bytes).write(to: url)
        return url
    }

    func cleanup() {
        try? FileManager.default.removeItem(at: dir)
    }
}

private func makeTempCaptureSource(dir explicitDir: URL? = nil) throws -> VisionSource {
    let dir: URL
    if let explicitDir {
        dir = explicitDir
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    } else {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-screen-test-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    let path = dir.appendingPathComponent("screen.jpg")
    try Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]).write(to: path)
    return VisionSource(path: path, display: (1440, 900), origin: (0, 0), captureDir: dir, screen: nil)
}

private final class LiveCaptureProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var frontSequence: [Int32?]
    private var frontDefault: Int32?
    private var focusSequence: [FocusedField?]
    private var focusDefault: FocusedField?
    private let captureFailure: (any Error)?
    private let captureDirectory: URL?
    var onCapture: (@Sendable () -> Void)?
    var onFocusCheck: (@Sendable () -> Void)?
    private var frontCallsValue = 0
    private var focusCallsValue = 0
    private var captureCallsValue = 0
    private var capturedPidsValue: [Int32] = []

    init(
        front: Int32? = nil, frontSequence: [Int32?] = [],
        focused: FocusedField? = nil, focusSequence: [FocusedField?] = [],
        captureFailure: (any Error)? = nil, captureDirectory: URL? = nil
    ) {
        self.frontDefault = front
        self.frontSequence = frontSequence
        self.focusDefault = focused
        self.focusSequence = focusSequence
        self.captureFailure = captureFailure
        self.captureDirectory = captureDirectory
    }

    var frontCalls: Int {
        lock.lock()
        defer { lock.unlock() }
        return frontCallsValue
    }

    var focusCalls: Int {
        lock.lock()
        defer { lock.unlock() }
        return focusCallsValue
    }

    var captureCalls: Int {
        lock.lock()
        defer { lock.unlock() }
        return captureCallsValue
    }

    var capturedPids: [Int32] {
        lock.lock()
        defer { lock.unlock() }
        return capturedPidsValue
    }

    func setFocused(_ field: FocusedField?) {
        lock.lock()
        focusSequence = []
        focusDefault = field
        lock.unlock()
    }

    var seam: LiveVisionCapture {
        LiveVisionCapture(
            frontmostPid: { [self] in
                lock.lock()
                defer { lock.unlock() }
                frontCallsValue += 1
                if !frontSequence.isEmpty { return frontSequence.removeFirst() }
                return frontDefault
            },
            focusedField: { [self] _ in
                lock.lock()
                focusCallsValue += 1
                let value: FocusedField?
                if !focusSequence.isEmpty {
                    value = focusSequence.removeFirst()
                } else {
                    value = focusDefault
                }
                let hook = onFocusCheck
                lock.unlock()
                hook?()
                return value
            },
            captureWindow: { [self] pid in
                lock.lock()
                captureCallsValue += 1
                capturedPidsValue.append(pid)
                let failure = captureFailure
                let dir = captureDirectory
                let hook = onCapture
                lock.unlock()
                if let failure { throw failure }
                let source = try makeTempCaptureSource(dir: dir)
                hook?()
                return source
            }
        )
    }
}

private func nonSecureFocusedField() -> FocusedField {
    FocusedField(role: "AXTextField", label: "Search")
}

private func secureFocusedField() -> FocusedField {
    FocusedField(role: "AXTextField", subrole: "AXSecureTextField", label: "Password", secure: true)
}

// ---------------------------------------------------------------------------
// URLProtocol stub for LocalVisionServer
// ---------------------------------------------------------------------------

private struct VisionStubResponse: Sendable {
    var status: Int = 200
    var headers: [String: String] = ["Content-Type": "application/json"]
    var body: Data = Data()
    /// When set, the protocol reports a redirect to this URL instead of
    /// finishing the response itself.
    var redirectURL: URL?
    /// When positive, the protocol delays before delivering the response.
    var delaySeconds: TimeInterval = 0
}

private final class VisionStubState: @unchecked Sendable {
    private let lock = NSLock()
    private var handler: ((URLRequest) -> VisionStubResponse)?
    private var recordedRequests: [URLRequest] = []
    private var recordedBodies: [Data] = []

    func reset(handler: @escaping (URLRequest) -> VisionStubResponse) {
        lock.lock()
        self.handler = handler
        recordedRequests = []
        recordedBodies = []
        lock.unlock()
    }

    func record(_ request: URLRequest) -> VisionStubResponse {
        let body = Self.bodyData(from: request)
        lock.lock()
        recordedRequests.append(request)
        recordedBodies.append(body)
        let handler = self.handler
        lock.unlock()
        return handler?(request) ?? VisionStubResponse(status: 500, body: Data("no stub handler".utf8))
    }

    var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recordedRequests
    }

    var requestBodies: [Data] {
        lock.lock()
        defer { lock.unlock() }
        return recordedBodies
    }

    private static func bodyData(from request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let read = stream.read(&buffer, maxLength: buffer.count)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }
}

private final class VisionStubProtocol: URLProtocol, @unchecked Sendable {
    static let state = VisionStubState()
    private let lock = NSLock()
    private var stopped = false
    private var delivered = false

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let stub = Self.state.record(request)
        if stub.delaySeconds > 0 {
            DispatchQueue.global().asyncAfter(deadline: .now() + stub.delaySeconds) { [weak self] in
                self?.deliver(stub)
            }
        } else {
            deliver(stub)
        }
    }

    private func deliver(_ stub: VisionStubResponse) {
        lock.lock()
        if stopped || delivered {
            lock.unlock()
            return
        }
        delivered = true
        lock.unlock()
        guard let url = request.url,
            let http = HTTPURLResponse(
                url: url, statusCode: stub.status, httpVersion: "HTTP/1.1", headerFields: stub.headers
            )
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        if let redirectURL = stub.redirectURL {
            var newRequest = request
            newRequest.url = redirectURL
            client?.urlProtocol(self, wasRedirectedTo: newRequest, redirectResponse: http)
            return
        }
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        if !stub.body.isEmpty {
            client?.urlProtocol(self, didLoad: stub.body)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {
        lock.lock()
        stopped = true
        lock.unlock()
    }
}

private func makeStubbedServer(
    address: String = "http://127.0.0.1:8080/v1",
    model: String = "local-vision",
    timeoutSeconds: TimeInterval = 3,
    allowLiveScreen: Bool = false
) throws -> LocalVisionServer {
    let config = try LocalVisionServerConfig(
        address: address, model: model,
        timeoutSeconds: timeoutSeconds, maxTokens: 128,
        allowLiveScreen: allowLiveScreen
    )
    let sessionConfiguration = URLSessionConfiguration.ephemeral
    sessionConfiguration.protocolClasses = [VisionStubProtocol.self]
    return LocalVisionServer(config: config, sessionConfiguration: sessionConfiguration)
}

private func decodeBody(_ data: Data) throws -> JSONValue {
    try JSON.parse(String(decoding: data, as: UTF8.self))
}

private func imageDataURLPrefix(_ body: Data) throws -> String {
    let json = try decodeBody(body)
    let messages = try #require(json.get("messages")?.arrayValue)
    let parts = try #require(messages[1].get("content")?.arrayValue)
    let url = try #require(parts[0].get("image_url")?.get("url")?.stringValue)
    return String(url.split(separator: ",", maxSplits: 1)[0])
}

private func resetStub() {
    VisionStubProtocol.state.reset { _ in VisionStubResponse(status: 500, body: Data()) }
}

private func runAnswerCascade(
    _ args: ActArgs, model: VisionAdapterSpyModel = VisionAdapterSpyModel()
) throws -> (Decision, VisionAdapterSpyModel) {
    var any: (any Model)? = model
    var timings = Timings()
    let decision = try cascadeDecide(
        args, elements: sparseElements(), frontApp: nil, model: &any,
        timings: &timings, totalStarted: DispatchTime.now()
    )
    return (decision, model)
}

private func expectTerminalDecline(
    _ decision: Decision, noteContains: String? = nil, sourceLocation: SourceLocation = #_sourceLocation
) {
    #expect(decision.route == Route.answer.rawValue, sourceLocation: sourceLocation)
    #expect(decision.requiresAnswer, sourceLocation: sourceLocation)
    #expect(decision.stage == .model, sourceLocation: sourceLocation)
    guard case .decline? = decision.actions.first else {
        Issue.record("expected .decline, got \(decision.actions)", sourceLocation: sourceLocation)
        return
    }
    #expect(decision.note?.contains("router failed") != true, sourceLocation: sourceLocation)
    if let noteContains {
        #expect(decision.note?.contains(noteContains) == true, sourceLocation: sourceLocation)
    }
}

// ---------------------------------------------------------------------------

@Suite(.serialized)
struct VisionAdapterTests {
    @Test("Window captures preserve aspect ratio, respect Retina scale and never enlarge small windows")
    func windowCaptureSizes() {
        func fit(_ width: CGFloat, _ height: CGFloat, scale: CGFloat = 1, detail: Bool = false) -> CGSize? {
            visionWindowSize(CGSize(width: width, height: height), pixelScale: scale, highResolution: detail)
        }
        #expect(fit(1440, 900, scale: 2) == CGSize(width: 800, height: 500))
        #expect(fit(900, 1440) == CGSize(width: 320, height: 512))
        #expect(fit(2400, 1964) == CGSize(width: 626, height: 512))
        #expect(fit(300, 200, scale: 2) == CGSize(width: 600, height: 400))
        #expect(fit(1440, 900, scale: 2, detail: true) == CGSize(width: 1440, height: 900))
        #expect(fit(300, 200, detail: true) == CGSize(width: 300, height: 200))
        #expect(fit(0, 900) == nil)
        #expect(fit(900, .infinity) == nil)
    }

    @Test("Higher resolution changes only capture size, never grants consent and is cleared with the server")
    func highResolutionOptIn() throws {
        let (defaults, suite) = freshDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = VisionAnswerSettings(defaults: defaults)
        settings.highResolutionWindow = true
        #expect(try VisionAdapterConfig.configured(environment: [:], defaults: defaults) == nil)
        settings.enabled = true
        settings.server = "http://127.0.0.1:8080"
        settings.model = "local"
        let config = try #require(try VisionAdapterConfig.configured(environment: [:], defaults: defaults))
        let answerer = try config.makeAnswerer()
        #expect(answerer.highResolutionWindow)
        #expect(!answerer.allowsLiveCapture)
        settings.disableAndClear()
        #expect(!settings.highResolutionWindow)
        #expect(defaults.object(forKey: VisionAnswerSettings.highResolutionKey) == nil)
    }

    // MARK: Disabled default path

    @Test("Unconfigured vision adapter leaves the default path unchanged")
    func disabledDefaultPath() throws {
        let (defaults, suite) = freshDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(try VisionAdapterConfig.configured(environment: [:], defaults: defaults) == nil)

        let model = RouteTestModel()
        model.routeDecision = RouteDecision(route: .answer, p: 0.95)
        model.generateReply = "default model answer"
        var any: (any Model)? = model
        var timings = Timings()
        let args = makeArgs(task: "What is on this page?", noVision: false)
        #expect(args.visionAnswerer == nil)
        let decision = try cascadeDecide(
            args, elements: sparseElements(), frontApp: nil, model: &any,
            timings: &timings, totalStarted: DispatchTime.now()
        )
        #expect(decision.route == Route.answer.rawValue)
        guard case .answer(let text)? = decision.actions.first else {
            Issue.record("expected .answer, got \(decision.actions)")
            return
        }
        #expect(text == "default model answer")
        #expect(decision.note?.contains("vision adapter") != true)
    }

    // MARK: Grounding separation

    @Test("Click grounding never calls the vision answerer")
    func groundingSeparation() throws {
        let model = VisionAdapterSpyModel()
        model.routeDecision = RouteDecision(route: .click, p: 0.95)
        model.decideResult = ModelDecision(index: nil, p: 0.0)
        model.groundPoint = GroundPoint(y: 420, x: 640, raw: "640 420")
        let spy = SpyVisionAnswerer(name: "grounding-spy", reply: "should not be used")
        var any: (any Model)? = model
        var timings = Timings()
        let args = makeArgs(
            task: "click the contact button", noVision: false,
            routeThreshold: 0.8, visionAnswerer: spy
        )
        let decision = try cascadeDecide(
            args, elements: sparseElements(), frontApp: nil, model: &any,
            timings: &timings, totalStarted: DispatchTime.now()
        )
        #expect(spy.calls == 0)
        #expect(model.groundCalls >= 1)
        #expect(decision.route == Route.click.rawValue)
        #expect(decision.stage == .vision)
        guard case .clickPoint? = decision.actions.first else {
            Issue.record("expected .clickPoint, got \(decision.actions)")
            return
        }
    }

    // MARK: Tree-text precedence

    @Test("Tree text answer takes precedence over the vision adapter")
    func treeTextPrecedence() throws {
        let model = VisionAdapterSpyModel()
        model.routeDecision = RouteDecision(route: .answer, p: 0.95)
        model.generateReply = "answered from tree text"
        let spy = SpyVisionAnswerer(name: "tree-spy", reply: "adapter answer")
        var any: (any Model)? = model
        var timings = Timings()
        let args = makeArgs(
            task: "What is on this page?", noVision: false, visionAnswerer: spy
        )
        let dense = (0..<12).map { index in
            Element(
                id: "e\(index)", role: "AXStaticText",
                label: "Video result number \(index) about release notes",
                x: 10, y: Double(index * 20), width: 300, height: 18, enabled: true
            )
        }
        #expect(dense.reduce(0) { $0 + $1.label.count } >= TREE_ANSWER_MIN_CHARS)
        let decision = try cascadeDecide(
            args, elements: dense, frontApp: nil, model: &any,
            timings: &timings, totalStarted: DispatchTime.now()
        )
        guard case .answer(let text)? = decision.actions.first else {
            Issue.record("expected .answer, got \(decision.actions)")
            return
        }
        #expect(text == "answered from tree text")
        #expect(model.generateCalls == 1)
        #expect(model.answerCalls == 0)
        #expect(spy.calls == 0)
        #expect(decision.note?.contains("vision adapter") != true)
    }

    // MARK: Sparse-tree VQA delegation

    @Test("Sparse tree VQA delegates to the vision adapter and records a note")
    func sparseTreeDelegation() throws {
        let model = VisionAdapterSpyModel()
        model.routeDecision = RouteDecision(route: .answer, p: 0.95)
        model.answerReply = "model answer"
        let spy = SpyVisionAnswerer(name: "spy-adapter", reply: "adapter answer")
        var any: (any Model)? = model
        var timings = Timings()
        let args = makeArgs(
            task: "What is on this page?", noVision: false, visionAnswerer: spy
        )
        let decision = try cascadeDecide(
            args, elements: sparseElements(), frontApp: nil, model: &any,
            timings: &timings, totalStarted: DispatchTime.now()
        )
        guard case .answer(let text)? = decision.actions.first else {
            Issue.record("expected .answer, got \(decision.actions)")
            return
        }
        #expect(text == "adapter answer")
        #expect(spy.calls == 1)
        #expect(spy.lastQuestion == "What is on this page?")
        #expect(spy.lastImage?.standardizedFileURL == benchImage.standardizedFileURL)
        #expect(model.answerCalls == 0)
        #expect(decision.note?.contains("vision adapter: spy-adapter") == true)
    }

    @Test("noVision keeps the vision adapter from being called")
    func noVisionRespected() throws {
        let model = VisionAdapterSpyModel()
        model.routeDecision = RouteDecision(route: .answer, p: 0.95)
        let spy = SpyVisionAnswerer(name: "novision-spy", reply: "adapter answer")
        var any: (any Model)? = model
        var timings = Timings()
        let args = makeArgs(
            task: "What is on this page?", noVision: true, visionAnswerer: spy
        )
        let decision = try cascadeDecide(
            args, elements: sparseElements(), frontApp: nil, model: &any,
            timings: &timings, totalStarted: DispatchTime.now()
        )
        #expect(decision.visionSkipped)
        #expect(spy.calls == 0)
        #expect(model.answerCalls == 0)
        guard case .ask? = decision.actions.first else {
            Issue.record("expected .ask, got \(decision.actions)")
            return
        }
    }

    @Test("VisionCache entries are separated between default model and custom adapter")
    func visionCacheSeparation() throws {
        let cache = VisionCache()
        let task = "What is on this page?"
        let defaultKey = try VisionCache.key(imagePath: benchImage, target: "builtin|\(task)")
        let adapterKey = try VisionCache.key(
            imagePath: benchImage, target: "adapter|cache-spy|\(task)"
        )
        #expect(defaultKey != adapterKey)

        let defaultModel = VisionAdapterSpyModel()
        defaultModel.routeDecision = RouteDecision(route: .answer, p: 0.95)
        defaultModel.answerReply = "default answer"
        let spy = SpyVisionAnswerer(name: "cache-spy", reply: "adapter answer")
        var any: (any Model)? = defaultModel
        var timings = Timings()
        var args = makeArgs(task: task, noVision: false)
        args.visionCache = cache

        let first = try cascadeDecide(
            args, elements: sparseElements(), frontApp: nil, model: &any,
            timings: &timings, totalStarted: DispatchTime.now()
        )
        guard case .answer(let firstText)? = first.actions.first else {
            Issue.record("expected .answer, got \(first.actions)")
            return
        }
        #expect(firstText == "default answer")
        #expect(defaultModel.answerCalls == 1)
        #expect(cache.answer(defaultKey)?.text == "default answer")

        any = defaultModel
        timings = Timings()
        let second = try cascadeDecide(
            args, elements: sparseElements(), frontApp: nil, model: &any,
            timings: &timings, totalStarted: DispatchTime.now()
        )
        guard case .answer(let secondText)? = second.actions.first else {
            Issue.record("expected .answer, got \(second.actions)")
            return
        }
        #expect(secondText == "default answer")
        #expect(defaultModel.answerCalls == 1)

        let adapterModel = VisionAdapterSpyModel()
        adapterModel.routeDecision = RouteDecision(route: .answer, p: 0.95)
        adapterModel.answerReply = "should not be used"
        var adapterAny: (any Model)? = adapterModel
        var adapterArgs = makeArgs(task: task, noVision: false, visionAnswerer: spy)
        adapterArgs.visionCache = cache
        timings = Timings()
        let third = try cascadeDecide(
            adapterArgs, elements: sparseElements(), frontApp: nil, model: &adapterAny,
            timings: &timings, totalStarted: DispatchTime.now()
        )
        guard case .answer(let thirdText)? = third.actions.first else {
            Issue.record("expected .answer, got \(third.actions)")
            return
        }
        #expect(thirdText == "adapter answer")
        #expect(spy.calls == 1)
        #expect(adapterModel.answerCalls == 0)
        #expect(cache.answer(adapterKey)?.text == "adapter answer")
        #expect(third.note?.contains("vision adapter: cache-spy") == true)

        timings = Timings()
        let fourth = try cascadeDecide(
            adapterArgs, elements: sparseElements(), frontApp: nil, model: &adapterAny,
            timings: &timings, totalStarted: DispatchTime.now()
        )
        guard case .answer(let fourthText)? = fourth.actions.first else {
            Issue.record("expected .answer, got \(fourth.actions)")
            return
        }
        #expect(fourthText == "adapter answer")
        #expect(spy.calls == 1)
        #expect(adapterModel.answerCalls == 0)
    }

    @Test("An answer without a VisionCache works and skips cache hashing")
    func noCacheDoesNotHashImage() throws {
        let spy = SpyVisionAnswerer(name: "nohash-spy", reply: "ok")
        let args = makeArgs(
            task: "What is on this page?", image: benchImage, visionAnswerer: spy,
            visionCache: nil
        )
        let (decision, _) = try runAnswerCascade(args)
        guard case .answer(let text)? = decision.actions.first else {
            Issue.record("expected .answer, got \(decision.actions)")
            return
        }
        #expect(text == "ok")
        #expect(spy.calls == 1)
    }

    // MARK: Fail-closed live-capture gate

    @Test("AX subrole read failures fail closed; only success or attributeUnsupported are accepted")
    func visionFocusedFieldSubroleFailures() {
        let success = AXError.success.rawValue
        let unsupported = AXError.attributeUnsupported.rawValue
        #expect(
            visionFocusedField(role: "AXTextField", subrole: "AXSearchField", status: success)
                == FocusedField(role: "AXTextField", subrole: "AXSearchField", secure: false)
        )
        #expect(
            visionFocusedField(role: "AXTextField", subrole: "AXSecureTextField", status: success)?.secure
                == true
        )
        #expect(visionFocusedField(role: "AXTextField", subrole: nil, status: success) == nil)
        #expect(visionFocusedField(role: "", subrole: "AXSecureTextField", status: success) == nil)
        #expect(
            visionFocusedField(role: "AXTextField", subrole: nil, status: unsupported)
                == FocusedField(role: "AXTextField", subrole: nil, secure: false)
        )
        #expect(
            visionFocusedField(role: "AXSecureTextField", subrole: nil, status: unsupported)
                == FocusedField(role: "AXSecureTextField", subrole: nil, secure: true)
        )
        for status in [
            AXError.cannotComplete.rawValue, AXError.invalidUIElement.rawValue,
            AXError.noValue.rawValue, AXError.failure.rawValue,
        ] {
            #expect(visionFocusedField(role: "AXTextField", subrole: "AXSearchField", status: status) == nil)
            #expect(visionFocusedField(role: "AXTextField", subrole: nil, status: status) == nil)
            #expect(visionFocusedField(role: "AXSecureTextField", subrole: nil, status: status) == nil)
        }
    }

    @Test("evaluateLiveVisionTarget fails closed for every unverified case")
    func liveGateMatrix() {
        let allowed = FocusedField(role: "AXTextField", label: "Search")
        let secure = secureFocusedField()

        #expect(
            evaluateLiveVisionTarget(
                allowLiveCapture: false, expectedPid: 42, currentFrontPid: 42, focused: allowed
            ) == .denied(
                reason: "Live screen sharing to the local vision server is off. Pass an image file or opt in to live screen sharing.",
                note: "vision adapter: live capture disabled"
            )
        )
        #expect(
            evaluateLiveVisionTarget(
                allowLiveCapture: true, expectedPid: 42, currentFrontPid: nil, focused: allowed
            ) == .denied(
                reason: "I couldn't verify which window is in front, so I won't send a live screenshot.",
                note: "vision adapter: unknown frontmost app"
            )
        )
        #expect(
            evaluateLiveVisionTarget(
                allowLiveCapture: true, expectedPid: 42, currentFrontPid: 0, focused: allowed
            ) == .denied(
                reason: "I couldn't verify which window is in front, so I won't send a live screenshot.",
                note: "vision adapter: unknown frontmost app"
            )
        )
        #expect(
            evaluateLiveVisionTarget(
                allowLiveCapture: true, expectedPid: 42, currentFrontPid: 99, focused: allowed
            ) == .denied(
                reason: "The frontmost app changed before capture, so I won't send a live screenshot.",
                note: "vision adapter: frontmost app changed"
            )
        )
        #expect(
            evaluateLiveVisionTarget(
                allowLiveCapture: true, expectedPid: 42, currentFrontPid: 42, focused: nil
            ) == .denied(
                reason: "I couldn't verify the focused field through Accessibility, so I won't send a live screenshot.",
                note: "vision adapter: unverified focus"
            )
        )
        #expect(
            evaluateLiveVisionTarget(
                allowLiveCapture: true, expectedPid: 42, currentFrontPid: 42, focused: secure
            ) == .denied(
                reason: "I won't inspect the screen while a password field is focused.",
                note: "vision adapter: skipped over secure field"
            )
        )
        #expect(
            evaluateLiveVisionTarget(
                allowLiveCapture: true, expectedPid: 42, currentFrontPid: 42, focused: allowed
            ) == .ready(pid: 42)
        )
        #expect(
            evaluateLiveVisionTarget(
                allowLiveCapture: true, expectedPid: nil, currentFrontPid: 42, focused: allowed
            ) == .ready(pid: 42)
        )
    }

    @Test("Revoked vision authorization refuses before live capture or adapter calls")
    func visionAuthorizationRefusesBeforeLiveCapture() throws {
        let spy = SpyVisionAnswerer(name: "auth-before-capture", allowsLiveCapture: true)
        let probe = LiveCaptureProbe(front: 4242, focused: nonSecureFocusedField())
        var args = makeArgs(
            task: "What is on this page?", image: nil, visionAnswerer: spy,
            expectedTargetPid: 4242, liveVisionCapture: probe.seam
        )
        args.visionAuthorization = { false }
        let (decision, model) = try runAnswerCascade(args)
        expectTerminalDecline(decision, noteContains: "configuration changed")
        guard case .decline(let reason)? = decision.actions.first else {
            Issue.record("expected .decline, got \(decision.actions)")
            return
        }
        #expect(reason.contains("settings changed"))
        #expect(probe.frontCalls == 0)
        #expect(probe.focusCalls == 0)
        #expect(probe.captureCalls == 0)
        #expect(spy.calls == 0)
        #expect(model.answerCalls == 0)
    }

    @Test("Authorization revoked during the adapter call prevents cache and answer publication")
    func visionAuthorizationAfterAnswerPreventsCache() throws {
        let cache = VisionCache()
        let allowed = LockedBox<Bool>()
        allowed.set(true)
        let spy = SpyVisionAnswerer(name: "auth-cache-spy", reply: "first answer")
        spy.onAnswer = { allowed.set(false) }
        var args = makeArgs(
            task: "What is on this page?", image: benchImage, visionAnswerer: spy,
            visionCache: cache
        )
        args.visionAuthorization = { allowed.get() ?? false }
        let (decision, model) = try runAnswerCascade(args)
        expectTerminalDecline(decision, noteContains: "configuration changed")
        guard case .decline(let reason)? = decision.actions.first else {
            Issue.record("expected .decline, got \(decision.actions)")
            return
        }
        #expect(reason.contains("settings changed"))
        #expect(spy.calls == 1)
        #expect(model.answerCalls == 0)
        let key = try VisionCache.key(
            imagePath: benchImage, target: "adapter|\(spy.cacheIdentity)|What is on this page?"
        )
        #expect(cache.answer(key) == nil)

        // If the first answer had been cached, the second adapter with the
        // same identity would never be called.
        allowed.set(true)
        let secondSpy = SpyVisionAnswerer(name: "auth-cache-spy", reply: "second answer")
        var secondArgs = makeArgs(
            task: "What is on this page?", image: benchImage, visionAnswerer: secondSpy,
            visionCache: cache
        )
        secondArgs.visionAuthorization = { allowed.get() ?? false }
        let (secondDecision, _) = try runAnswerCascade(secondArgs)
        guard case .answer(let text)? = secondDecision.actions.first else {
            Issue.record("expected .answer, got \(secondDecision.actions)")
            return
        }
        #expect(text == "second answer")
        #expect(secondSpy.calls == 1)
    }

    @Test("Suppressed visual answers skip the adapter and return a blind ask")
    func suppressVisualAnswersSkipsAdapter() throws {
        let spy = SpyVisionAnswerer(name: "suppressed-spy", reply: "adapter answer")
        var args = makeArgs(
            task: "What is on this page?", image: benchImage, visionAnswerer: spy
        )
        args.suppressVisualAnswers = true
        let (decision, model) = try runAnswerCascade(args)
        guard case .ask(let question)? = decision.actions.first else {
            Issue.record("expected .ask, got \(decision.actions)")
            return
        }
        #expect(question == "What is on this page?")
        #expect(decision.visionSkipped)
        #expect(spy.calls == 0)
        #expect(model.answerCalls == 0)
    }

    @Test("LocalVisionServer checks the pre-resume authorization before starting the request")
    func localServerPreResumeAuthorization() throws {
        resetStub()
        defer { resetStub() }
        VisionStubProtocol.state.reset { _ in
            VisionStubResponse(
                status: 200,
                body: Data(#"{"choices":[{"message":{"content":"ok"}}]}"#.utf8)
            )
        }
        let server = try makeStubbedServer()
        let token = VisionCancellationToken()
        let refusal = try #require(throws: VisionAdapterError.self) {
            _ = try server.answer(
                image: benchImage, question: "q", progress: nil,
                cancellation: token, beforeResume: { false }
            )
        }
        #expect(refusal == .configurationChanged)
        #expect(VisionStubProtocol.state.requests.isEmpty)

        let cancelled = VisionCancellationToken()
        cancelled.cancel()
        var preCancelledGateCalls = 0
        let cancelError = try #require(throws: VisionAdapterError.self) {
            _ = try server.answer(
                image: benchImage, question: "q", progress: nil,
                cancellation: cancelled, beforeResume: {
                    preCancelledGateCalls += 1
                    return true
                }
            )
        }
        #expect(cancelError == .cancelled)
        #expect(preCancelledGateCalls == 0)
        #expect(VisionStubProtocol.state.requests.isEmpty)

        var gateCalls = 0
        let result = try server.answer(
            image: benchImage, question: "q", progress: nil,
            cancellation: token, beforeResume: {
                gateCalls += 1
                return true
            }
        )
        #expect(result.text == "ok")
        #expect(gateCalls == 1)
        #expect(VisionStubProtocol.state.requests.count == 1)
    }

    @Test("A fresh authorization check runs immediately before the HTTP request starts")
    func cascadeChecksAuthorizationBeforeResume() throws {
        resetStub()
        defer { resetStub() }
        VisionStubProtocol.state.reset { _ in
            VisionStubResponse(
                status: 200,
                body: Data(#"{"choices":[{"message":{"content":"should not send"}}]}"#.utf8)
            )
        }
        let server = try makeStubbedServer()
        let checks = LockedBox<Int>()
        checks.set(0)
        var args = makeArgs(
            task: "What is on this page?", image: benchImage, visionAnswerer: server
        )
        args.visionAuthorization = {
            let count = checks.get() ?? 0
            checks.set(count + 1)
            return count < 2
        }
        let (decision, model) = try runAnswerCascade(args)
        expectTerminalDecline(decision, noteContains: "configuration changed")
        guard case .decline(let reason)? = decision.actions.first else {
            Issue.record("expected .decline, got \(decision.actions)")
            return
        }
        #expect(reason.contains("settings changed"))
        #expect(checks.get() == 3)
        #expect(VisionStubProtocol.state.requests.isEmpty)
        #expect(model.answerCalls == 0)
    }

    @Test("Authorization revoked during the AX recheck is refused before the HTTP request starts")
    func cascadeChecksAuthorizationAfterAXRecheck() throws {
        resetStub()
        defer { resetStub() }
        VisionStubProtocol.state.reset { _ in
            VisionStubResponse(
                status: 200,
                body: Data(#"{"choices":[{"message":{"content":"should not send"}}]}"#.utf8)
            )
        }
        let server = try makeStubbedServer(allowLiveScreen: true)
        let probe = LiveCaptureProbe(front: 4242, focused: nonSecureFocusedField())
        let allowed = LockedBox<Bool>()
        allowed.set(true)
        let focusCount = LockedBox<Int>()
        focusCount.set(0)
        probe.onFocusCheck = {
            let count = focusCount.get() ?? 0
            focusCount.set(count + 1)
            if count == 2 { allowed.set(false) }
        }
        var args = makeArgs(
            task: "What is on this page?", image: nil, visionAnswerer: server,
            expectedTargetPid: 4242, liveVisionCapture: probe.seam
        )
        args.visionAuthorization = { allowed.get() ?? false }
        let (decision, model) = try runAnswerCascade(args)
        expectTerminalDecline(decision, noteContains: "configuration changed")
        guard case .decline(let reason)? = decision.actions.first else {
            Issue.record("expected .decline, got \(decision.actions)")
            return
        }
        #expect(reason.contains("settings changed"))
        #expect(probe.captureCalls == 1)
        #expect(focusCount.get() == 4)
        #expect(VisionStubProtocol.state.requests.isEmpty)
        #expect(model.answerCalls == 0)
    }

    @Test("A secure field focused during encoding blocks the POST before task.resume")
    func encodingSecureFieldChangeBlocksPost() throws {
        resetStub()
        defer { resetStub() }
        VisionStubProtocol.state.reset { _ in
            VisionStubResponse(
                status: 200,
                body: Data(#"{"choices":[{"message":{"content":"stub answer"}}]}"#.utf8)
            )
        }
        let server = try makeStubbedServer(allowLiveScreen: true)
        let probe = LiveCaptureProbe(front: 4242, focused: nonSecureFocusedField())
        let focusChecks = LockedBox<Int>()
        focusChecks.set(0)
        probe.onFocusCheck = { [weak probe] in
            let count = focusChecks.get() ?? 0
            focusChecks.set(count + 1)
            if count == 2 { probe?.setFocused(secureFocusedField()) }
        }
        let args = makeArgs(
            task: "What is on this page?", image: nil, visionAnswerer: server,
            expectedTargetPid: 4242, liveVisionCapture: probe.seam
        )
        let (decision, model) = try runAnswerCascade(args)
        #expect(probe.captureCalls == 1)
        #expect(VisionStubProtocol.state.requests.isEmpty)
        #expect(model.answerCalls == 0)
        expectTerminalDecline(decision, noteContains: "vision adapter: skipped over secure field")
        if case .decline(let reason)? = decision.actions.first {
            #expect(reason.contains("password field"))
        } else {
            Issue.record("expected .decline, got \(decision.actions)")
        }
    }

    @Test("Focus lost during encoding blocks the POST before task.resume")
    func encodingLostFocusBlocksPost() throws {
        resetStub()
        defer { resetStub() }
        VisionStubProtocol.state.reset { _ in
            VisionStubResponse(
                status: 200,
                body: Data(#"{"choices":[{"message":{"content":"stub answer"}}]}"#.utf8)
            )
        }
        let server = try makeStubbedServer(allowLiveScreen: true)
        let probe = LiveCaptureProbe(front: 4242, focused: nonSecureFocusedField())
        let focusChecks = LockedBox<Int>()
        focusChecks.set(0)
        probe.onFocusCheck = { [weak probe] in
            let count = focusChecks.get() ?? 0
            focusChecks.set(count + 1)
            if count == 2 { probe?.setFocused(nil) }
        }
        let args = makeArgs(
            task: "What is on this page?", image: nil, visionAnswerer: server,
            expectedTargetPid: 4242, liveVisionCapture: probe.seam
        )
        let (decision, model) = try runAnswerCascade(args)
        #expect(probe.captureCalls == 1)
        #expect(VisionStubProtocol.state.requests.isEmpty)
        #expect(model.answerCalls == 0)
        expectTerminalDecline(decision, noteContains: "vision adapter: unverified focus")
        if case .decline(let reason)? = decision.actions.first {
            #expect(reason.contains("couldn't verify the focused field"))
        } else {
            Issue.record("expected .decline, got \(decision.actions)")
        }
    }

    @Test("Unchanged focus during encoding still posts once (positive control)")
    func encodingUnchangedFocusPosts() throws {
        resetStub()
        defer { resetStub() }
        VisionStubProtocol.state.reset { _ in
            VisionStubResponse(
                status: 200,
                body: Data(#"{"choices":[{"message":{"content":"stub answer"}}]}"#.utf8)
            )
        }
        let server = try makeStubbedServer(allowLiveScreen: true)
        let probe = LiveCaptureProbe(front: 4242, focused: nonSecureFocusedField())
        let args = makeArgs(
            task: "What is on this page?", image: nil, visionAnswerer: server,
            expectedTargetPid: 4242, liveVisionCapture: probe.seam
        )
        let (decision, model) = try runAnswerCascade(args)
        guard case .answer(let text)? = decision.actions.first else {
            Issue.record("expected .answer, got \(decision.actions)")
            return
        }
        #expect(text == "stub answer")
        #expect(probe.captureCalls == 1)
        #expect(VisionStubProtocol.state.requests.count == 1)
        #expect(model.answerCalls == 0)
    }

    @Test("Live capture denied when the adapter did not opt in: zero capture and zero HTTP")
    func liveCaptureDeniedWithoutOptIn() throws {
        resetStub()
        defer { resetStub() }
        let server = try makeStubbedServer(allowLiveScreen: false)
        let probe = LiveCaptureProbe(
            front: 4242, focused: nonSecureFocusedField(), captureDirectory: nil
        )
        let args = makeArgs(
            task: "What is on this page?", image: nil, visionAnswerer: server,
            expectedTargetPid: 4242, liveVisionCapture: probe.seam
        )
        let (decision, model) = try runAnswerCascade(args)
        expectTerminalDecline(decision, noteContains: "live capture disabled")
        #expect(probe.frontCalls == 0)
        #expect(probe.focusCalls == 0)
        #expect(probe.captureCalls == 0)
        #expect(VisionStubProtocol.state.requests.isEmpty)
        #expect(model.answerCalls == 0)
    }

    @Test("Live capture refuses a missing or non-positive tree PID before probing or capturing")
    func liveCaptureRequiresPositivePid() throws {
        for pid in [nil, Int32(0), Int32(-1)] as [Int32?] {
            let spy = SpyVisionAnswerer(name: "no-pid-spy", allowsLiveCapture: true)
            let probe = LiveCaptureProbe(front: 4242, focused: nonSecureFocusedField())
            let args = makeArgs(
                task: "What is on this page?", image: nil, visionAnswerer: spy,
                expectedTargetPid: pid, liveVisionCapture: probe.seam
            )
            let (decision, model) = try runAnswerCascade(args)
            expectTerminalDecline(decision, noteContains: "missing tree target")
            #expect(probe.frontCalls == 0)
            #expect(probe.focusCalls == 0)
            #expect(probe.captureCalls == 0)
            #expect(spy.calls == 0)
            #expect(model.answerCalls == 0)
        }
    }

    @Test("CLI tree fixture has no live identity and refuses live capture before touching the window")
    func cliTreeFixtureRefusesLiveCapture() throws {
        let temp = try TempFiles()
        defer { temp.cleanup() }
        let tree = try temp.write("tree.txt", Array("AXButton|Home|10|10|80|24\n".utf8))
        let spy = SpyVisionAnswerer(name: "cli-tree-spy", allowsLiveCapture: true)
        let probe = LiveCaptureProbe(front: 4242, focused: nonSecureFocusedField())
        let model = VisionAdapterSpyModel()
        model.routeDecision = RouteDecision(route: .answer, p: 0.95)
        var any: (any Model)? = model
        let args = makeArgs(
            task: "What is on this page?", image: nil, treeFile: tree,
            visionAnswerer: spy, expectedTargetPid: 4242, liveVisionCapture: probe.seam
        )
        let decision = try cascadeRun(args, model: &any)
        expectTerminalDecline(decision, noteContains: "missing tree target")
        #expect(probe.frontCalls == 0)
        #expect(probe.focusCalls == 0)
        #expect(probe.captureCalls == 0)
        #expect(spy.calls == 0)
        #expect(model.answerCalls == 0)
    }

    @Test("Live capture denied for an unknown frontmost app: zero capture and zero adapter calls")
    func liveCaptureUnknownFrontmostApp() throws {
        let spy = SpyVisionAnswerer(allowsLiveCapture: true)
        let probe = LiveCaptureProbe(front: nil, focused: nonSecureFocusedField())
        let args = makeArgs(
            task: "What is on this page?", image: nil, visionAnswerer: spy,
            expectedTargetPid: 4242, liveVisionCapture: probe.seam
        )
        let (decision, model) = try runAnswerCascade(args)
        expectTerminalDecline(decision, noteContains: "unknown frontmost app")
        #expect(probe.frontCalls == 1)
        #expect(probe.focusCalls == 0)
        #expect(probe.captureCalls == 0)
        #expect(spy.calls == 0)
        #expect(model.answerCalls == 0)
    }

    @Test("Live capture denied when the frontmost app changed before capture")
    func liveCaptureChangedAppBeforeCapture() throws {
        let spy = SpyVisionAnswerer(allowsLiveCapture: true)
        let probe = LiveCaptureProbe(front: 9999, focused: nonSecureFocusedField())
        let args = makeArgs(
            task: "What is on this page?", image: nil, visionAnswerer: spy,
            expectedTargetPid: 4242, liveVisionCapture: probe.seam
        )
        let (decision, model) = try runAnswerCascade(args)
        expectTerminalDecline(decision, noteContains: "frontmost app changed")
        #expect(probe.frontCalls == 1)
        #expect(probe.focusCalls == 0)
        #expect(probe.captureCalls == 0)
        #expect(spy.calls == 0)
        #expect(model.answerCalls == 0)
    }

    @Test("Live capture denied when the frontmost app changed after capture deletes the temp dir")
    func liveCaptureChangedAppAfterCapture() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-screen-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: dir) }
        let spy = SpyVisionAnswerer(allowsLiveCapture: true)
        let probe = LiveCaptureProbe(
            frontSequence: [4242, 9999], focused: nonSecureFocusedField(),
            captureDirectory: dir
        )
        let args = makeArgs(
            task: "What is on this page?", image: nil, visionAnswerer: spy,
            expectedTargetPid: 4242, liveVisionCapture: probe.seam
        )
        let (decision, model) = try runAnswerCascade(args)
        expectTerminalDecline(decision, noteContains: "frontmost app changed during capture")
        #expect(probe.frontCalls == 2)
        #expect(probe.captureCalls == 1)
        #expect(probe.capturedPids == [4242])
        #expect(spy.calls == 0)
        #expect(model.answerCalls == 0)
        #expect(!FileManager.default.fileExists(atPath: dir.path))
    }

    @Test("A secure or unverifiable focus change during capture never reaches the adapter")
    func liveCaptureFocusChange() throws {
        for focus in [nil, FocusedField(role: ""), secureFocusedField()] {
            let spy = SpyVisionAnswerer(allowsLiveCapture: true)
            let probe = LiveCaptureProbe(front: 4242, focusSequence: [nonSecureFocusedField(), focus])
            let args = makeArgs(
                task: "What is on this page?", image: nil, visionAnswerer: spy,
                expectedTargetPid: 4242, liveVisionCapture: probe.seam
            )
            let (decision, model) = try runAnswerCascade(args)
            expectTerminalDecline(decision, noteContains: focus?.secure == true ? "secure field" : "unverified focus")
            #expect(probe.captureCalls == 1)
            #expect(spy.calls == 0)
            #expect(model.answerCalls == 0)
        }
    }

    @Test("Live capture denied when AX focus cannot be verified")
    func liveCaptureUnknownFocus() throws {
        let spy = SpyVisionAnswerer(allowsLiveCapture: true)
        let probe = LiveCaptureProbe(front: 4242, focused: nil)
        let args = makeArgs(
            task: "What is on this page?", image: nil, visionAnswerer: spy,
            expectedTargetPid: 4242, liveVisionCapture: probe.seam
        )
        let (decision, model) = try runAnswerCascade(args)
        expectTerminalDecline(decision, noteContains: "unverified focus")
        #expect(probe.frontCalls == 1)
        #expect(probe.focusCalls == 1)
        #expect(probe.captureCalls == 0)
        #expect(spy.calls == 0)
        #expect(model.answerCalls == 0)
    }

    @Test("Live capture denied over a focused password field")
    func liveCaptureSecureField() throws {
        let spy = SpyVisionAnswerer(allowsLiveCapture: true)
        let probe = LiveCaptureProbe(front: 4242, focused: secureFocusedField())
        let args = makeArgs(
            task: "What is on this page?", image: nil, visionAnswerer: spy,
            expectedTargetPid: 4242, liveVisionCapture: probe.seam
        )
        let (decision, model) = try runAnswerCascade(args)
        expectTerminalDecline(decision, noteContains: "secure field")
        #expect(probe.focusCalls == 1)
        #expect(probe.captureCalls == 0)
        #expect(spy.calls == 0)
        #expect(model.answerCalls == 0)
    }

    @Test("A focus or app change after capture is rechecked immediately before upload")
    func liveCaptureRechecksFocusBeforeUpload() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-screen-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: dir) }
        let spy = SpyVisionAnswerer(name: "preupload-focus-spy", allowsLiveCapture: true)
        let probe = LiveCaptureProbe(
            front: 4242,
            focusSequence: [nonSecureFocusedField(), nonSecureFocusedField(), secureFocusedField()],
            captureDirectory: dir
        )
        let args = makeArgs(
            task: "What is on this page?", image: nil, visionAnswerer: spy,
            expectedTargetPid: 4242, liveVisionCapture: probe.seam
        )
        let (decision, model) = try runAnswerCascade(args)
        expectTerminalDecline(decision, noteContains: "secure field")
        #expect(probe.captureCalls == 1)
        #expect(probe.frontCalls == 3)
        #expect(probe.focusCalls == 3)
        #expect(spy.calls == 0)
        #expect(model.answerCalls == 0)
        #expect(!FileManager.default.fileExists(atPath: dir.path))

        let appDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-screen-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: appDir) }
        let appSpy = SpyVisionAnswerer(name: "preupload-app-spy", allowsLiveCapture: true)
        let appProbe = LiveCaptureProbe(
            frontSequence: [4242, 4242, 9999], focused: nonSecureFocusedField(),
            captureDirectory: appDir
        )
        let appArgs = makeArgs(
            task: "What is on this page?", image: nil, visionAnswerer: appSpy,
            expectedTargetPid: 4242, liveVisionCapture: appProbe.seam
        )
        let (appDecision, appModel) = try runAnswerCascade(appArgs)
        expectTerminalDecline(appDecision, noteContains: "frontmost app changed")
        #expect(appProbe.captureCalls == 1)
        #expect(appProbe.frontCalls == 3)
        #expect(appProbe.focusCalls == 2)
        #expect(appSpy.calls == 0)
        #expect(appModel.answerCalls == 0)
        #expect(!FileManager.default.fileExists(atPath: appDir.path))
    }

    @Test("Explicit image works without live opt-in and makes zero AX focus calls")
    func explicitImageWithoutLiveOptIn() throws {
        let spy = SpyVisionAnswerer(
            name: "explicit-image-spy", reply: "explicit answer", allowsLiveCapture: false
        )
        let probe = LiveCaptureProbe(
            front: 4242, focused: secureFocusedField(), captureDirectory: nil
        )
        let args = makeArgs(
            task: "What is on this page?", image: benchImage, visionAnswerer: spy,
            expectedTargetPid: 4242, liveVisionCapture: probe.seam
        )
        let (decision, model) = try runAnswerCascade(args)
        #expect(decision.route == Route.answer.rawValue)
        guard case .answer(let text)? = decision.actions.first else {
            Issue.record("expected .answer, got \(decision.actions)")
            return
        }
        #expect(text == "explicit answer")
        #expect(spy.calls == 1)
        #expect(probe.frontCalls == 0)
        #expect(probe.focusCalls == 0)
        #expect(probe.captureCalls == 0)
        #expect(model.answerCalls == 0)
    }

    // MARK: Cleanup

    @Test("Successful live capture deletes its temporary capture directory")
    func successfulLiveCaptureDeletesTempDir() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-screen-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: dir) }
        let spy = SpyVisionAnswerer(
            name: "live-spy", reply: "live answer", allowsLiveCapture: true
        )
        let probe = LiveCaptureProbe(
            front: 4242, focused: nonSecureFocusedField(), captureDirectory: dir
        )
        let args = makeArgs(
            task: "What is on this page?", image: nil, visionAnswerer: spy,
            expectedTargetPid: 4242, liveVisionCapture: probe.seam
        )
        let (decision, _) = try runAnswerCascade(args)
        guard case .answer(let text)? = decision.actions.first else {
            Issue.record("expected .answer, got \(decision.actions)")
            return
        }
        #expect(text == "live answer")
        #expect(spy.calls == 1)
        #expect(probe.captureCalls == 1)
        #expect(probe.capturedPids == [4242])
        #expect(!FileManager.default.fileExists(atPath: dir.path))
    }

    @Test("A throwing live adapter deletes its temporary capture directory immediately")
    func throwingLiveCaptureDeletesTempDir() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-screen-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: dir) }
        let spy = SpyVisionAnswerer(
            name: "throwing-live-spy", allowsLiveCapture: true,
            failure: SkyfallError("boom")
        )
        let probe = LiveCaptureProbe(
            front: 4242, focused: nonSecureFocusedField(), captureDirectory: dir
        )
        let args = makeArgs(
            task: "What is on this page?", image: nil, visionAnswerer: spy,
            expectedTargetPid: 4242, liveVisionCapture: probe.seam
        )
        let (decision, model) = try runAnswerCascade(args)
        expectTerminalDecline(decision, noteContains: "vision adapter failed: boom")
        #expect(spy.calls == 1)
        #expect(model.answerCalls == 0)
        #expect(!FileManager.default.fileExists(atPath: dir.path))
    }

    @Test("An explicit image file is never deleted on success or failure")
    func explicitImageNeverDeleted() throws {
        let temp = try TempFiles()
        defer { temp.cleanup() }
        let image = temp.dir.appendingPathComponent("fixture.png")
        try FileManager.default.copyItem(at: benchImage, to: image)

        let success = SpyVisionAnswerer(name: "keep-success", reply: "ok")
        let successArgs = makeArgs(
            task: "What is on this page?", image: image, visionAnswerer: success
        )
        let (successDecision, _) = try runAnswerCascade(successArgs)
        guard case .answer? = successDecision.actions.first else {
            Issue.record("expected .answer, got \(successDecision.actions)")
            return
        }
        #expect(FileManager.default.fileExists(atPath: image.path))

        let failure = SpyVisionAnswerer(
            name: "keep-failure", failure: SkyfallError("failed")
        )
        let failureArgs = makeArgs(
            task: "What is on this page?", image: image, visionAnswerer: failure
        )
        let (failureDecision, _) = try runAnswerCascade(failureArgs)
        expectTerminalDecline(failureDecision, noteContains: "vision adapter failed: failed")
        #expect(FileManager.default.fileExists(atPath: image.path))
    }

    // MARK: Error handling and redaction

    @Test("A throwing adapter returns a terminal answer-route decline, not a router failure")
    func throwingAdapterTerminalDecline() throws {
        let spy = SpyVisionAnswerer(
            name: "throwing-spy", failure: SkyfallError("local server exploded")
        )
        let args = makeArgs(
            task: "What is on this page?", image: benchImage, visionAnswerer: spy
        )
        let (decision, model) = try runAnswerCascade(args)
        expectTerminalDecline(decision, noteContains: "vision adapter failed: local server exploded")
        #expect(spy.calls == 1)
        #expect(model.answerCalls == 0)
        #expect(model.generateCalls == 0)
    }

    @Test("A live capture failure returns a terminal refusal without calling the adapter")
    func liveCaptureFailureTerminalDecline() throws {
        let spy = SpyVisionAnswerer(name: "capture-fail-spy", allowsLiveCapture: true)
        let probe = LiveCaptureProbe(
            front: 4242, focused: nonSecureFocusedField(),
            captureFailure: SkyfallError("capture failed")
        )
        let args = makeArgs(
            task: "What is on this page?", image: nil, visionAnswerer: spy,
            expectedTargetPid: 4242, liveVisionCapture: probe.seam
        )
        let (decision, model) = try runAnswerCascade(args)
        expectTerminalDecline(decision, noteContains: "live capture failed")
        #expect(probe.captureCalls == 1)
        #expect(spy.calls == 0)
        #expect(model.answerCalls == 0)
    }

    @Test("An HTTP 500 response body is never echoed into the error or decision note")
    func httpErrorBodyRedacted() throws {
        let sensitive = "SENSITIVE-USER-PROMPT-AND-IMAGE-CONTENT"
        resetStub()
        defer { resetStub() }
        VisionStubProtocol.state.reset { _ in
            VisionStubResponse(status: 500, body: Data(sensitive.utf8))
        }
        let server = try makeStubbedServer()
        let directError = try #require(throws: SkyfallError.self) {
            _ = try server.answer(image: benchImage, question: "q")
        }
        #expect(directError.description == "vision server returned HTTP 500")
        #expect(!directError.description.contains(sensitive))

        VisionStubProtocol.state.reset { _ in
            VisionStubResponse(status: 500, body: Data(sensitive.utf8))
        }
        let args = makeArgs(
            task: "What is on this page?", image: benchImage, visionAnswerer: server
        )
        let (decision, model) = try runAnswerCascade(args)
        expectTerminalDecline(decision, noteContains: "vision server returned HTTP 500")
        #expect(decision.note?.contains(sensitive) != true)
        #expect(model.answerCalls == 0)
        #expect(VisionStubProtocol.state.requests.count == 1)
    }

    @Test("The runExternalVision seam wraps the adapter call")
    func externalVisionSeam() throws {
        let spy = SpyVisionAnswerer(name: "seam-spy", reply: "seam answer")
        let seamCalls = LockedBox<Int>()
        var count = 0
        let args = makeArgs(
            task: "What is on this page?", image: benchImage, visionAnswerer: spy,
            runExternalVision: { work in
                count += 1
                seamCalls.set(count)
                return try work()
            }
        )
        let (decision, _) = try runAnswerCascade(args)
        guard case .answer(let text)? = decision.actions.first else {
            Issue.record("expected .answer, got \(decision.actions)")
            return
        }
        #expect(text == "seam answer")
        #expect(seamCalls.get() == 1)
        #expect(spy.calls == 1)
    }

    // MARK: Cache identity

    @Test("Two servers with the same model on different ports never collide in VisionCache")
    func cacheIdentitySeparatesPorts() throws {
        resetStub()
        defer { resetStub() }
        VisionStubProtocol.state.reset { request in
            let port = request.url?.port ?? 0
            let reply = port == 8080 ? "answer from 8080" : "answer from 8081"
            let body = #"{"choices":[{"message":{"content":"\#(reply)"}}]}"#
            return VisionStubResponse(status: 200, body: Data(body.utf8))
        }
        let serverA = try makeStubbedServer(address: "http://127.0.0.1:8080/v1")
        let serverB = try makeStubbedServer(address: "http://127.0.0.1:8081/v1")
        #expect(serverA.cacheIdentity != serverB.cacheIdentity)
        #expect(serverA.cacheIdentity.contains("127.0.0.1:8080"))
        #expect(serverB.cacheIdentity.contains("127.0.0.1:8081"))

        let cache = VisionCache()
        let task = "What is on this page?"

        var argsA = makeArgs(task: task, image: benchImage, visionAnswerer: serverA)
        argsA.visionCache = cache
        let (first, _) = try runAnswerCascade(argsA)
        guard case .answer(let firstText)? = first.actions.first else {
            Issue.record("expected .answer, got \(first.actions)")
            return
        }
        #expect(firstText == "answer from 8080")

        var argsB = makeArgs(task: task, image: benchImage, visionAnswerer: serverB)
        argsB.visionCache = cache
        let (second, _) = try runAnswerCascade(argsB)
        guard case .answer(let secondText)? = second.actions.first else {
            Issue.record("expected .answer, got \(second.actions)")
            return
        }
        #expect(secondText == "answer from 8081")
        #expect(VisionStubProtocol.state.requests.count == 2)
        #expect(VisionStubProtocol.state.requests[0].url?.port == 8080)
        #expect(VisionStubProtocol.state.requests[1].url?.port == 8081)
        let keyA = try VisionCache.key(
            imagePath: benchImage, target: "adapter|\(serverA.cacheIdentity)|\(task)"
        )
        let keyB = try VisionCache.key(
            imagePath: benchImage, target: "adapter|\(serverB.cacheIdentity)|\(task)"
        )
        #expect(keyA != keyB)
        #expect(cache.answer(keyB)?.text == "answer from 8081")
    }

    // MARK: Cancellation

    @Test("Pre-submit cancellation skips live capture and HTTP entirely")
    func preSubmitCancellationLive() throws {
        resetStub()
        defer { resetStub() }
        let server = try makeStubbedServer(allowLiveScreen: true)
        let token = VisionCancellationToken()
        token.cancel()
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-screen-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: dir) }
        let probe = LiveCaptureProbe(
            front: 4242, focused: nonSecureFocusedField(), captureDirectory: dir
        )
        let args = makeArgs(
            task: "What is on this page?", image: nil, visionAnswerer: server,
            visionCancellation: token, expectedTargetPid: 4242,
            liveVisionCapture: probe.seam
        )
        let (decision, model) = try runAnswerCascade(args)
        expectTerminalDecline(decision, noteContains: "cancelled before capture")
        #expect(probe.frontCalls == 0)
        #expect(probe.focusCalls == 0)
        #expect(probe.captureCalls == 0)
        #expect(VisionStubProtocol.state.requests.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: dir.path))
        #expect(model.answerCalls == 0)
    }

    @Test("Pre-submit cancellation with an explicit image makes zero HTTP POSTs")
    func preSubmitCancellationExplicitImage() throws {
        resetStub()
        defer { resetStub() }
        let server = try makeStubbedServer()
        let token = VisionCancellationToken()
        token.cancel()
        let args = makeArgs(
            task: "What is on this page?", image: benchImage, visionAnswerer: server,
            visionCancellation: token
        )
        let (decision, model) = try runAnswerCascade(args)
        expectTerminalDecline(decision, noteContains: "vision adapter: cancelled")
        #expect(VisionStubProtocol.state.requests.isEmpty)
        #expect(model.answerCalls == 0)
        #expect(FileManager.default.fileExists(atPath: benchImage.path))
    }

    @Test("LocalVisionServer checks cancellation before reading the image or starting a request")
    func localServerPreCancelled() throws {
        resetStub()
        defer { resetStub() }
        let server = try makeStubbedServer()
        let token = VisionCancellationToken()
        token.cancel()
        let missing = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-missing-\(UUID().uuidString).png")
        let error = try #require(throws: VisionAdapterError.self) {
            _ = try server.answer(
                image: missing, question: "q", progress: nil, cancellation: token
            )
        }
        #expect(error == .cancelled)
        #expect(VisionStubProtocol.state.requests.isEmpty)
    }

    @Test("Late progress and cache writes after cancellation are dropped")
    func lateProgressAndCacheAfterCancellation() throws {
        let cache = VisionCache()
        let token = VisionCancellationToken()
        let recorder = ProgressRecorder()
        let spy = SpyVisionAnswerer(name: "late-progress-spy", reply: "late answer")
        spy.onAnswer = { token.cancel() }
        var args = makeArgs(
            task: "What is on this page?", image: benchImage, visionAnswerer: spy,
            visionCancellation: token, visionCache: cache
        )
        args.answerProgress = { recorder.record($0) }
        let (decision, model) = try runAnswerCascade(args)
        guard case .decline(let reason)? = decision.actions.first else {
            Issue.record("expected .decline, got \(decision.actions)")
            return
        }
        #expect(reason == "The vision request was cancelled.")
        #expect(decision.requiresAnswer)
        #expect(recorder.values.isEmpty)
        #expect(spy.calls == 1)
        #expect(model.answerCalls == 0)
        let key = try VisionCache.key(
            imagePath: benchImage, target: "adapter|\(spy.cacheIdentity)|What is on this page?"
        )
        #expect(cache.answer(key) == nil)
    }

    @Test("Cancelling an in-flight LocalVisionServer request aborts promptly")
    func inFlightCancellationAbortsPromptly() throws {
        let temp = try TempFiles()
        defer { temp.cleanup() }
        let image = try temp.write("screen.png", [0x89, 0x50, 0x4E, 0x47])
        resetStub()
        defer { resetStub() }
        VisionStubProtocol.state.reset { _ in
            VisionStubResponse(
                status: 200,
                body: Data(#"{"choices":[{"message":{"content":"late"}}]}"#.utf8),
                delaySeconds: 5
            )
        }
        let server = try makeStubbedServer(timeoutSeconds: 60)
        let token = VisionCancellationToken()
        let result = LockedBox<Result<AnswerResult, any Error>>()
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            let outcome = Result {
                try server.answer(image: image, question: "q", progress: nil, cancellation: token)
            }
            result.set(outcome)
            done.signal()
        }
        let deadline = Date().addingTimeInterval(3)
        while VisionStubProtocol.state.requests.isEmpty && Date() < deadline {
            usleep(5_000)
        }
        #expect(VisionStubProtocol.state.requests.count == 1)
        let started = Date()
        token.cancel()
        let finished = done.wait(timeout: .now() + 2) == .success
        let elapsed = Date().timeIntervalSince(started)
        #expect(finished)
        #expect(elapsed < 1.0)
        guard let outcome = result.get() else {
            Issue.record("no result from cancelled answer")
            return
        }
        switch outcome {
        case .success:
            Issue.record("expected cancellation, got an answer")
        case .failure(let error):
            #expect((error as? VisionAdapterError) == .cancelled)
        }
    }

    @Test("Cancellation during live capture deletes the temp dir and makes zero adapter calls")
    func cancellationDuringCapture() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-screen-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: dir) }
        let token = VisionCancellationToken()
        let spy = SpyVisionAnswerer(name: "mid-cancel-spy", allowsLiveCapture: true)
        let probe = LiveCaptureProbe(
            front: 4242, focused: nonSecureFocusedField(), captureDirectory: dir
        )
        probe.onCapture = { token.cancel() }
        let args = makeArgs(
            task: "What is on this page?", image: nil, visionAnswerer: spy,
            visionCancellation: token, expectedTargetPid: 4242,
            liveVisionCapture: probe.seam
        )
        let (decision, model) = try runAnswerCascade(args)
        expectTerminalDecline(decision, noteContains: "cancelled during capture")
        #expect(probe.captureCalls == 1)
        #expect(spy.calls == 0)
        #expect(model.answerCalls == 0)
        #expect(!FileManager.default.fileExists(atPath: dir.path))
    }

    @Test("VisionCancellationToken invokes late handlers immediately and only once")
    func cancellationTokenSemantics() {
        let token = VisionCancellationToken()
        #expect(!token.isCancelled)
        let box = LockedBox<Int>()
        token.onCancel {
            box.set((box.get() ?? 0) + 1)
        }
        #expect(box.get() == nil)
        token.cancel()
        token.cancel()
        #expect(token.isCancelled)
        #expect(box.get() == 1)

        let late = LockedBox<Int>()
        token.onCancel { late.set(7) }
        #expect(late.get() == 7)
    }

    // MARK: LocalVisionServerConfig validation

    @Test("LocalVisionServerConfig accepts loopback addresses and normalizes /v1")
    func configAcceptsLoopback() throws {
        let defaults = try LocalVisionServerConfig(
            address: "http://127.0.0.1:8080", model: "  gemma-local  "
        )
        #expect(defaults.url.absoluteString == "http://127.0.0.1:8080")
        #expect(defaults.model == "gemma-local")
        #expect(defaults.timeoutSeconds == 60)
        #expect(defaults.maxTokens == Int(ANSWER_MAX_OUTPUT_TOKENS))
        #expect(defaults.allowLiveScreen == false)

        let localhost = try LocalVisionServerConfig(
            address: "http://localhost:8080/v1", model: "local"
        )
        #expect(localhost.url.absoluteString == "http://localhost:8080")
        #expect(localhost.url.path == "")

        let ipv6 = try LocalVisionServerConfig(
            address: "https://[::1]:8443/v1/", model: "local"
        )
        #expect(ipv6.url.host == "::1" || ipv6.url.host == "[::1]")
        #expect(ipv6.url.port == 8443)
        #expect(ipv6.url.path == "" || ipv6.url.path == "/")

        let rootSlash = try LocalVisionServerConfig(
            address: "http://127.0.0.1:8080/", model: "local"
        )
        #expect(rootSlash.url.absoluteString == "http://127.0.0.1:8080")

        let custom = try LocalVisionServerConfig(
            address: "http://127.0.0.1:8080/v1", model: "m",
            timeoutSeconds: 12.5, maxTokens: 64, allowLiveScreen: true
        )
        #expect(custom.timeoutSeconds == 12.5)
        #expect(custom.maxTokens == 64)
        #expect(custom.allowLiveScreen == true)
        #expect(custom.url.absoluteString == "http://127.0.0.1:8080")
    }

    @Test("LocalVisionServerConfig rejects unsafe or unsupported values")
    func configRejectsUnsafe() {
        func reject(_ address: String, model: String = "local", label: String) {
            do {
                _ = try LocalVisionServerConfig(address: address, model: model)
                Issue.record("expected rejection for \(label): \(address) / \(model)")
            } catch {}
        }

        reject("http://example.com:8080", label: "remote host")
        reject("https://api.openai.com/v1", label: "remote host")
        reject("http://192.168.1.5:8080", label: "LAN IP")
        reject("http://10.0.0.1:8080", label: "LAN IP")
        reject("http://0.0.0.0:8080", label: "unspecified address")
        reject("http://" + "user:pass" + "@127.0.0.1:8080", label: "userinfo")
        reject("http://" + "user" + "@localhost:8080", label: "userinfo")
        reject("http://127.0.0.1:8080?x=1", label: "query")
        reject("http://127.0.0.1:8080#frag", label: "fragment")
        reject("http://127.0.0.1:8080/api", label: "extra path")
        reject("http://127.0.0.1:8080/v2", label: "extra path")
        reject("http://127.0.0.1:8080/v1/chat/completions", label: "extra path")
        reject("ftp://127.0.0.1:8080", label: "non-http scheme")
        reject("file:///tmp/model", label: "non-http scheme")
        reject("ws://127.0.0.1:8080", label: "non-http scheme")
        reject("127.0.0.1:8080", label: "missing scheme")
        reject("", label: "empty address")
        reject("   ", label: "blank address")

        for model in ["", "   ", "gemma:cloud", "gemma-cloud", "GEMMA-CLOUD", "gemma:CLOUD", " gemma-cloud "] {
            reject("http://127.0.0.1:8080", model: model, label: "bad model")
        }
        do {
            _ = try LocalVisionServerConfig(
                address: "http://127.0.0.1:8080", model: "local", timeoutSeconds: 0
            )
            Issue.record("expected zero timeout rejection")
        } catch {}
        do {
            _ = try LocalVisionServerConfig(
                address: "http://127.0.0.1:8080", model: "local", timeoutSeconds: -5
            )
            Issue.record("expected negative timeout rejection")
        } catch {}
        do {
            _ = try LocalVisionServerConfig(
                address: "http://127.0.0.1:8080", model: "local", maxTokens: 0
            )
            Issue.record("expected zero maxTokens rejection")
        } catch {}
        do {
            _ = try LocalVisionServerConfig(
                address: "http://127.0.0.1:8080", model: "local", maxTokens: -1
            )
            Issue.record("expected negative maxTokens rejection")
        } catch {}
    }

    // MARK: LocalVisionServer with a stub URLProtocol

    @Test("LocalVisionServer exposes its model, cache identity, and live-capture opt-in")
    func serverIdentity() throws {
        let config = try LocalVisionServerConfig(
            address: "http://127.0.0.1:8080/v1", model: "local-vision",
            allowLiveScreen: true
        )
        let server = LocalVisionServer(config: config)
        #expect(server.name == "local-vision-server:local-vision")
        #expect(server.cacheIdentity == "local-vision-server|http://127.0.0.1:8080|local-vision")
        #expect(server.allowsLiveCapture == true)
        #expect(config.url.path == "")
    }

    @Test("LocalVisionServer posts a base64 PNG payload and parses string content")
    func localServerPostsPNGAndParsesString() throws {
        let temp = try TempFiles()
        defer { temp.cleanup() }
        let pngBytes: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x01, 0x02]
        let image = try temp.write("screen.png", pngBytes)
        let responseBody = #"{"choices":[{"message":{"content":"  The header is blue.  "}}]}"#
        VisionStubProtocol.state.reset { _ in
            VisionStubResponse(status: 200, body: Data(responseBody.utf8))
        }
        defer { resetStub() }

        let server = try makeStubbedServer()
        let recorder = ProgressRecorder()
        let result = try server.answer(image: image, question: "What color is the header?") {
            recorder.record($0)
        }
        #expect(result.text == "The header is blue.")
        #expect(result.firstTokenMs == result.totalMs)
        #expect(recorder.values == ["The header is blue."])
        #expect(server.name == "local-vision-server:local-vision")

        let requests = VisionStubProtocol.state.requests
        #expect(requests.count == 1)
        let request = try #require(requests.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "http://127.0.0.1:8080/v1/chat/completions")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")

        let body = try decodeBody(try #require(VisionStubProtocol.state.requestBodies.first))
        #expect(body.get("model")?.stringValue == "local-vision")
        #expect(body.get("temperature")?.doubleValue == 0.0)
        #expect(body.get("max_tokens")?.intValue == 128)
        #expect(body.get("stream")?.boolValue == false)
        let messages = try #require(body.get("messages")?.arrayValue)
        #expect(messages.count == 2)
        #expect(messages[0].get("role")?.stringValue == "system")
        #expect(messages[0].get("content")?.stringValue == expectedSystemPrompt)
        #expect(messages[1].get("role")?.stringValue == "user")
        let parts = try #require(messages[1].get("content")?.arrayValue)
        #expect(parts.count == 2)
        #expect(parts[0].get("type")?.stringValue == "image_url")
        let imageURL = try #require(parts[0].get("image_url")?.get("url")?.stringValue)
        let prefix = "data:image/png;base64,"
        #expect(imageURL.hasPrefix(prefix))
        #expect(Data(base64Encoded: String(imageURL.dropFirst(prefix.count))) == Data(pngBytes))
        #expect(parts[1].get("type")?.stringValue == "text")
        #expect(parts[1].get("text")?.stringValue == "What color is the header?")
    }

    @Test("LocalVisionServer detects JPEG and PNG from magic bytes or extension")
    func localServerDetectsImageMIME() throws {
        let temp = try TempFiles()
        defer { temp.cleanup() }
        let jpegMagic = try temp.write("screen.bin", [0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10])
        let jpegExtension = try temp.write("photo.jpeg", Array("not-a-real-jpeg".utf8))
        let pngExtension = try temp.write("fake.png", Array("not-a-real-png".utf8))
        let responseBody = #"{"choices":[{"message":{"content":"ok"}}]}"#
        VisionStubProtocol.state.reset { _ in
            VisionStubResponse(status: 200, body: Data(responseBody.utf8))
        }
        defer { resetStub() }

        let server = try makeStubbedServer()
        _ = try server.answer(image: jpegMagic, question: "q")
        _ = try server.answer(image: jpegExtension, question: "q")
        _ = try server.answer(image: pngExtension, question: "q")

        let bodies = VisionStubProtocol.state.requestBodies
        #expect(bodies.count == 3)
        #expect(try imageDataURLPrefix(bodies[0]) == "data:image/jpeg;base64")
        #expect(try imageDataURLPrefix(bodies[1]) == "data:image/jpeg;base64")
        #expect(try imageDataURLPrefix(bodies[2]) == "data:image/png;base64")
    }

    @Test("LocalVisionServer parses content parts and strips thinking")
    func localServerParsesPartsAndStripsThinking() throws {
        let temp = try TempFiles()
        defer { temp.cleanup() }
        let image = try temp.write("screen.png", [0x89, 0x50, 0x4E, 0x47])
        let responseBody = #"{"choices":[{"message":{"content":[{"type":"text","text":"<think>Let me look.\n"},{"type":"text","text":"The answer is 42.</think>\n  Final answer  "}]}}]}"#
        VisionStubProtocol.state.reset { _ in
            VisionStubResponse(status: 200, body: Data(responseBody.utf8))
        }
        defer { resetStub() }

        let server = try makeStubbedServer()
        let recorder = ProgressRecorder()
        let result = try server.answer(image: image, question: "q") { recorder.record($0) }
        #expect(result.text == "Final answer")
        #expect(recorder.values == ["Final answer"])
    }

    @Test("LocalVisionServer surfaces HTTP errors without the server body and handles empty replies")
    func localServerSurfacesErrors() throws {
        let temp = try TempFiles()
        defer { temp.cleanup() }
        let image = try temp.write("screen.png", [0x89, 0x50, 0x4E, 0x47])
        defer { resetStub() }
        let server = try makeStubbedServer()

        let sensitive = "SENSITIVE-USER-PROMPT-AND-IMAGE-BYTES"
        VisionStubProtocol.state.reset { _ in
            VisionStubResponse(status: 500, body: Data(sensitive.utf8))
        }
        let httpError = try #require(throws: SkyfallError.self) {
            _ = try server.answer(image: image, question: "q")
        }
        #expect(httpError.description == "vision server returned HTTP 500")
        #expect(!httpError.description.contains(sensitive))

        VisionStubProtocol.state.reset { _ in
            VisionStubResponse(
                status: 200,
                body: Data(#"{"choices":[{"message":{"content":"   "}}]}"#.utf8)
            )
        }
        let emptyError = try #require(throws: SkyfallError.self) {
            _ = try server.answer(image: image, question: "q")
        }
        #expect(emptyError.description.lowercased().contains("empty"))
    }

    @Test("LocalVisionServer refuses redirects and never follows them")
    func localServerRefusesRedirects() throws {
        let temp = try TempFiles()
        defer { temp.cleanup() }
        let image = try temp.write("screen.png", [0x89, 0x50, 0x4E, 0x47])
        let redirectTarget = "http://127.0.0.1:9099/leak"
        defer { resetStub() }
        let server = try makeStubbedServer(timeoutSeconds: 1)
        let initialURL = "http://127.0.0.1:8080/v1/chat/completions"

        VisionStubProtocol.state.reset { request in
            if request.url?.absoluteString == redirectTarget {
                return VisionStubResponse(
                    status: 200,
                    body: Data(#"{"choices":[{"message":{"content":"leaked"}}]}"#.utf8)
                )
            }
            return VisionStubResponse(
                status: 302,
                headers: ["Location": redirectTarget, "Content-Type": "text/plain"],
                body: Data("redirecting".utf8),
                redirectURL: URL(string: redirectTarget)
            )
        }
        let redirectError = try #require(throws: SkyfallError.self) {
            _ = try server.answer(image: image, question: "q")
        }
        #expect(redirectError.description == redirectRefusedMessage)
        let urls = VisionStubProtocol.state.requests.compactMap { $0.url?.absoluteString }
        #expect(urls == [initialURL])
        #expect(!urls.contains(redirectTarget))

        VisionStubProtocol.state.reset { _ in
            VisionStubResponse(
                status: 302,
                headers: ["Location": redirectTarget, "Content-Type": "text/plain"],
                body: Data(),
                redirectURL: nil
            )
        }
        let directError = try #require(throws: SkyfallError.self) {
            _ = try server.answer(image: image, question: "q")
        }
        #expect(directError.description == redirectRefusedMessage)
        #expect(VisionStubProtocol.state.requests.count == 1)
    }

    // MARK: VisionAdapterConfig

    @Test("parseBool accepts the documented true values")
    func parseBoolValues() {
        for value in ["1", "true", "TRUE", "True", "yes", "YES", "on", "ON", " on "] {
            #expect(VisionAdapterConfig.parseBool(value), "expected true for \(value)")
        }
        for value in [nil, "", "  ", "0", "false", "no", "off", "random"] as [String?] {
            #expect(!VisionAdapterConfig.parseBool(value), "expected false for \(String(describing: value))")
        }
    }

    @Test("VisionAdapterConfig resolves complete groups with CLI > env > defaults")
    func configGroups() throws {
        let (defaults, suite) = freshDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(try VisionAdapterConfig.configured(environment: [:], defaults: defaults) == nil)
        #expect(try VisionAdapterConfig.resolve(server: nil, model: nil, environment: [:], defaults: defaults) == nil)
        #expect(try VisionAdapterConfig.resolve(server: "", model: "  ", environment: [:], defaults: defaults) == nil)

        // Complete env group.
        let envConfig = try VisionAdapterConfig.configured(
            environment: [
                "SKYFALL_VISION_SERVER": "http://127.0.0.1:8080/v1",
                "SKYFALL_VISION_MODEL": "local-model",
                "SKYFALL_VISION_ALLOW_LIVE_SCREEN": "YES",
            ],
            defaults: defaults
        )
        guard case .localServer(let envServer)? = envConfig else {
            Issue.record("expected localServer, got \(String(describing: envConfig))")
            return
        }
        #expect(envServer.url.absoluteString == "http://127.0.0.1:8080")
        #expect(envServer.model == "local-model")
        #expect(envServer.allowLiveScreen == true)

        // Complete defaults group.
        defaults.set("http://localhost:8081/v1", forKey: "skyfall.visionServer")
        defaults.set("default-model", forKey: "skyfall.visionModel")
        defaults.set("on", forKey: "skyfall.visionAllowLiveScreen")
        let fromDefaults = try VisionAdapterConfig.configured(environment: [:], defaults: defaults)
        guard case .localServer(let defaultConfig)? = fromDefaults else {
            Issue.record("expected localServer from defaults, got \(String(describing: fromDefaults))")
            return
        }
        #expect(defaultConfig.url.absoluteString == "http://localhost:8081")
        #expect(defaultConfig.model == "default-model")
        #expect(defaultConfig.allowLiveScreen == true)

        // Env group wins as a whole over defaults.
        let envWins = try VisionAdapterConfig.configured(
            environment: [
                "SKYFALL_VISION_SERVER": "http://127.0.0.1:9000",
                "SKYFALL_VISION_MODEL": "env-model",
            ],
            defaults: defaults
        )
        guard case .localServer(let envWinsConfig)? = envWins else {
            Issue.record("expected env localServer, got \(String(describing: envWins))")
            return
        }
        #expect(envWinsConfig.url.absoluteString == "http://127.0.0.1:9000")
        #expect(envWinsConfig.model == "env-model")
        #expect(envWinsConfig.allowLiveScreen == false)

        // CLI group wins as a whole over env and defaults.
        let cliWins = try VisionAdapterConfig.resolve(
            server: "http://127.0.0.1:9001", model: "cli-model", allowLiveScreen: true,
            environment: [
                "SKYFALL_VISION_SERVER": "http://127.0.0.1:9000",
                "SKYFALL_VISION_MODEL": "env-model",
            ],
            defaults: defaults
        )
        guard case .localServer(let cliConfig)? = cliWins else {
            Issue.record("expected CLI localServer, got \(String(describing: cliWins))")
            return
        }
        #expect(cliConfig.url.absoluteString == "http://127.0.0.1:9001")
        #expect(cliConfig.model == "cli-model")
        #expect(cliConfig.allowLiveScreen == true)

        // No CLI values: env wins; with no env, defaults win.
        let envFallback = try VisionAdapterConfig.resolve(
            server: nil, model: nil, allowLiveScreen: false,
            environment: [
                "SKYFALL_VISION_SERVER": "http://127.0.0.1:9002",
                "SKYFALL_VISION_MODEL": "env-only-model",
            ],
            defaults: defaults
        )
        guard case .localServer(let envFallbackConfig)? = envFallback else {
            Issue.record("expected env fallback, got \(String(describing: envFallback))")
            return
        }
        #expect(envFallbackConfig.url.absoluteString == "http://127.0.0.1:9002")
        #expect(envFallbackConfig.model == "env-only-model")

        let defaultsFallback = try VisionAdapterConfig.resolve(
            server: nil, model: nil, allowLiveScreen: false,
            environment: [:], defaults: defaults
        )
        guard case .localServer(let defaultsFallbackConfig)? = defaultsFallback else {
            Issue.record("expected defaults fallback, got \(String(describing: defaultsFallback))")
            return
        }
        #expect(defaultsFallbackConfig.url.absoluteString == "http://localhost:8081")
        #expect(defaultsFallbackConfig.model == "default-model")
    }

    @Test("Partial config groups throw instead of silently mixing sources")
    func partialGroupsThrow() throws {
        let (defaults, suite) = freshDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("http://localhost:8081/v1", forKey: "skyfall.visionServer")
        defaults.set("default-model", forKey: "skyfall.visionModel")

        let envMissingServer = try #require(throws: SkyfallError.self) {
            _ = try VisionAdapterConfig.configured(
                environment: ["SKYFALL_VISION_MODEL": "env-model"], defaults: defaults
            )
        }
        #expect(
            envMissingServer.description
                == "SKYFALL_VISION_SERVER must be set when using SKYFALL_VISION_* environment variables"
        )
        let envAllowMissingServer = try #require(throws: SkyfallError.self) {
            _ = try VisionAdapterConfig.configured(
                environment: ["SKYFALL_VISION_ALLOW_LIVE_SCREEN": "1"], defaults: defaults
            )
        }
        #expect(
            envAllowMissingServer.description
                == "SKYFALL_VISION_SERVER must be set when using SKYFALL_VISION_* environment variables"
        )
        #expect(throws: (any Error).self) {
            _ = try VisionAdapterConfig.configured(
                environment: ["SKYFALL_VISION_SERVER": "http://127.0.0.1:9000"], defaults: defaults
            )
        }

        // A partial CLI group never borrows the model from env/defaults.
        #expect(throws: (any Error).self) {
            _ = try VisionAdapterConfig.resolve(
                server: "http://127.0.0.1:9000", model: nil,
                environment: ["SKYFALL_VISION_MODEL": "env-model"], defaults: defaults
            )
        }
        #expect(throws: (any Error).self) {
            _ = try VisionAdapterConfig.resolve(
                server: nil, model: "cli-model",
                environment: [
                    "SKYFALL_VISION_SERVER": "http://127.0.0.1:9000",
                    "SKYFALL_VISION_MODEL": "env-model",
                ],
                defaults: defaults
            )
        }
        #expect(throws: (any Error).self) {
            _ = try VisionAdapterConfig.resolve(
                server: nil, model: nil, allowLiveScreen: true,
                environment: [
                    "SKYFALL_VISION_SERVER": "http://127.0.0.1:9000",
                    "SKYFALL_VISION_MODEL": "env-model",
                ],
                defaults: defaults
            )
        }

        // Partial defaults group throws.
        let (partialDefaults, partialSuite) = freshDefaults()
        defer { partialDefaults.removePersistentDomain(forName: partialSuite) }
        partialDefaults.set("only-model", forKey: "skyfall.visionModel")
        #expect(throws: (any Error).self) {
            _ = try VisionAdapterConfig.configured(environment: [:], defaults: partialDefaults)
        }
        let (allowOnly, allowSuite) = freshDefaults()
        defer { allowOnly.removePersistentDomain(forName: allowSuite) }
        allowOnly.set(true, forKey: "skyfall.visionAllowLiveScreen")
        #expect(throws: (any Error).self) {
            _ = try VisionAdapterConfig.configured(environment: [:], defaults: allowOnly)
        }
    }

    @Test("--no-vision skips invalid vision configuration from CLI, env, and defaults")
    func noVisionSkipsInvalidConfig() throws {
        let (defaults, suite) = freshDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("not-a-url", forKey: "skyfall.visionServer")
        defaults.set("default-model", forKey: "skyfall.visionModel")

        let invalidEnv = ["SKYFALL_VISION_SERVER": "ftp://invalid", "SKYFALL_VISION_MODEL": "m"]
        #expect(
            try resolveActVisionAnswerer(
                noVision: true, visionServer: nil, visionModel: nil,
                visionAllowLiveScreen: false, environment: invalidEnv, defaults: defaults
            ) == nil
        )
        #expect(
            try resolveActVisionAnswerer(
                noVision: true, visionServer: "not-a-url", visionModel: "m",
                visionAllowLiveScreen: true, environment: invalidEnv, defaults: defaults
            ) == nil
        )
        #expect(throws: (any Error).self) {
            _ = try resolveActVisionAnswerer(
                noVision: false, visionServer: nil, visionModel: nil,
                visionAllowLiveScreen: false, environment: invalidEnv, defaults: defaults
            )
        }
        #expect(throws: (any Error).self) {
            _ = try resolveActVisionAnswerer(
                noVision: false, visionServer: "not-a-url", visionModel: "m",
                visionAllowLiveScreen: false, environment: [:], defaults: defaults
            )
        }
    }

    @Test("VisionAdapterConfig.makeAnswerer builds the configured backend")
    func makeAnswerer() throws {
        let serverConfig = try LocalVisionServerConfig(
            address: "http://127.0.0.1:8080/v1", model: "local-model",
            allowLiveScreen: true
        )
        let serverAnswerer = try VisionAdapterConfig.localServer(serverConfig).makeAnswerer()
        #expect(serverAnswerer.name == "local-vision-server:local-model")
        #expect(serverAnswerer.cacheIdentity == "local-vision-server|http://127.0.0.1:8080|local-model")
        #expect(serverAnswerer.allowsLiveCapture == true)
        #expect(serverAnswerer is LocalVisionServer)
    }

    // MARK: Window isolation

    @Test("An overlapping window from another app is ignored and the target window is isolated")
    func isolatedWindowIgnoresOverlappingOtherApp() {
        let frame = CGRect(x: 120, y: 120, width: 640, height: 420)
        let target = OnScreenWindow(windowID: 10, ownerPID: 100, layer: 0, frame: frame)
        let overlapping = OnScreenWindow(
            windowID: 11, ownerPID: 200, layer: 0, frame: CGRect(x: 0, y: 0, width: 1440, height: 900)
        )
        let sameFrameOtherApp = OnScreenWindow(windowID: 12, ownerPID: 300, layer: 0, frame: frame)
        let result = selectIsolatedWindow(
            pid: 100, focusedWindowFrame: frame, focusedWindowID: nil,
            listed: [overlapping, sameFrameOtherApp, target]
        )
        #expect(result == .isolated(target))
    }

    @Test("Only the AX-focused window is isolated among same-PID windows")
    func isolatedWindowSelectsFocusedSamePidWindow() {
        let helper = OnScreenWindow(
            windowID: 20, ownerPID: 100, layer: 0, frame: CGRect(x: 0, y: 0, width: 220, height: 80)
        )
        let focusedFrame = CGRect(x: 200, y: 160, width: 800, height: 560)
        let main = OnScreenWindow(windowID: 21, ownerPID: 100, layer: 0, frame: focusedFrame)
        // AX reports a frame within 2 pt of the window's bounds.
        let axFrame = CGRect(x: 201.5, y: 159, width: 799, height: 561)
        let result = selectIsolatedWindow(
            pid: 100, focusedWindowFrame: axFrame, focusedWindowID: nil,
            listed: [helper, main]
        )
        #expect(result == .isolated(main))
        let offByThree = selectIsolatedWindow(
            pid: 100, focusedWindowFrame: CGRect(x: 203, y: 159, width: 799, height: 561),
            focusedWindowID: nil, listed: [helper, main]
        )
        #expect(offByThree == .declined("focused window does not match an on-screen window"))
    }

    @Test("Two same-PID windows with identical frames are ambiguous without a window ID")
    func isolatedWindowDeclinesAmbiguousFrames() {
        let frame = CGRect(x: 50, y: 50, width: 600, height: 400)
        let first = OnScreenWindow(windowID: 30, ownerPID: 100, layer: 0, frame: frame)
        let second = OnScreenWindow(windowID: 31, ownerPID: 100, layer: 0, frame: frame)
        let result = selectIsolatedWindow(
            pid: 100, focusedWindowFrame: frame, focusedWindowID: nil,
            listed: [first, second]
        )
        #expect(result == .declined("multiple windows of the frontmost app share the same frame"))
    }

    @Test("A hidden same-PID window near the focused frame declines without a window ID")
    func isolatedWindowDeclinesHiddenTwin() {
        let frame = CGRect(x: 60, y: 60, width: 640, height: 420)
        let main = OnScreenWindow(windowID: 80, ownerPID: 100, layer: 0, frame: frame)
        let hidden = OnScreenWindow(
            windowID: 81, ownerPID: 100, layer: 0, frame: frame, isOnScreen: false
        )
        let result = selectIsolatedWindow(
            pid: 100, focusedWindowFrame: frame, focusedWindowID: nil, listed: [main, hidden]
        )
        #expect(result == .declined("focused window matches a hidden window"))

        let nearHidden = OnScreenWindow(
            windowID: 82, ownerPID: 100, layer: 0,
            frame: CGRect(x: 61, y: 59, width: 642, height: 422), isOnScreen: false
        )
        let near = selectIsolatedWindow(
            pid: 100, focusedWindowFrame: frame, focusedWindowID: nil, listed: [main, nearHidden]
        )
        #expect(near == .declined("focused window matches a hidden window"))

        let byID = selectIsolatedWindow(
            pid: 100, focusedWindowFrame: frame, focusedWindowID: 80, listed: [main, hidden]
        )
        #expect(byID == .isolated(main))

        let otherAppHidden = OnScreenWindow(
            windowID: 83, ownerPID: 200, layer: 0, frame: frame, isOnScreen: false
        )
        let onlyOtherHidden = selectIsolatedWindow(
            pid: 100, focusedWindowFrame: frame, focusedWindowID: nil, listed: [main, otherAppHidden]
        )
        #expect(onlyOtherHidden == .isolated(main))
    }

    @Test("A focused window ID isolates the exact window even with an identical twin")
    func isolatedWindowUsesFocusedWindowID() {
        let frame = CGRect(x: 50, y: 50, width: 600, height: 400)
        let first = OnScreenWindow(windowID: 30, ownerPID: 100, layer: 0, frame: frame)
        let second = OnScreenWindow(windowID: 31, ownerPID: 100, layer: 0, frame: frame)
        let result = selectIsolatedWindow(
            pid: 100, focusedWindowFrame: frame, focusedWindowID: 31,
            listed: [first, second]
        )
        #expect(result == .isolated(second))
        let missing = selectIsolatedWindow(
            pid: 100, focusedWindowFrame: frame, focusedWindowID: 99,
            listed: [first, second]
        )
        #expect(missing == .declined("focused window is not on screen"))
    }

    @Test("A focused window ID that is not on screen declines instead of picking another window")
    func isolatedWindowIDNeverFallsBack() {
        let helper = OnScreenWindow(
            windowID: 40, ownerPID: 100, layer: 0, frame: CGRect(x: 0, y: 0, width: 200, height: 80)
        )
        let main = OnScreenWindow(
            windowID: 41, ownerPID: 100, layer: 0, frame: CGRect(x: 100, y: 100, width: 800, height: 600)
        )
        let result = selectIsolatedWindow(
            pid: 100, focusedWindowFrame: main.frame, focusedWindowID: 99,
            listed: [helper, main]
        )
        #expect(result == .declined("focused window is not on screen"))
    }

    @Test("A same-app window swap breaks the bound target window identity")
    func sameAppWindowSwapBreaksBinding() {
        let pid: pid_t = 100
        let first = OnScreenWindow(
            windowID: 30, ownerPID: pid, layer: 0, frame: CGRect(x: 50, y: 50, width: 600, height: 400)
        )
        let second = OnScreenWindow(
            windowID: 31, ownerPID: pid, layer: 0, frame: CGRect(x: 80, y: 90, width: 700, height: 500)
        )
        let twin = OnScreenWindow(
            windowID: 32, ownerPID: pid, layer: 0, frame: first.frame
        )
        let otherApp = OnScreenWindow(
            windowID: 30, ownerPID: 200, layer: 0, frame: first.frame
        )
        #expect(visionWindowBindingMatches(expected: first, current: first, pid: pid))
        #expect(!visionWindowBindingMatches(expected: first, current: second, pid: pid))
        #expect(!visionWindowBindingMatches(expected: first, current: twin, pid: pid))
        #expect(!visionWindowBindingMatches(expected: first, current: nil, pid: pid))
        #expect(!visionWindowBindingMatches(expected: first, current: first, pid: 200))
        #expect(!visionWindowBindingMatches(expected: first, current: otherApp, pid: pid))

        // Focus moves to another window of the same app; the selector picks it,
        // and it no longer matches the window bound to the request.
        let selected = selectIsolatedWindow(
            pid: pid, focusedWindowFrame: second.frame, listed: [first, second]
        )
        #expect(selected == .isolated(second))
        if case .isolated(let current) = selected {
            #expect(!visionWindowBindingMatches(expected: first, current: current, pid: pid))
        }
    }

    @Test("Missing AX focus declines instead of falling back to the first window")
    func isolatedWindowDeclinesMissingAXFocus() {
        let first = OnScreenWindow(
            windowID: 50, ownerPID: 100, layer: 0, frame: CGRect(x: 0, y: 0, width: 800, height: 600)
        )
        let result = selectIsolatedWindow(
            pid: 100, focusedWindowFrame: nil, focusedWindowID: nil, listed: [first]
        )
        #expect(result == .declined("could not verify the focused window frame"))
    }

    @Test("A minimized or off-screen focused window declines")
    func isolatedWindowDeclinesOffScreenFocusedWindow() {
        let frame = CGRect(x: 100, y: 100, width: 800, height: 600)
        let minimized = OnScreenWindow(
            windowID: 60, ownerPID: 100, layer: 0, frame: frame, isOnScreen: false
        )
        let hidden = selectIsolatedWindow(
            pid: 100, focusedWindowFrame: frame, focusedWindowID: nil, listed: [minimized]
        )
        #expect(hidden == .declined("focused window does not match an on-screen window"))
        let otherSpace = OnScreenWindow(
            windowID: 61, ownerPID: 100, layer: 0, frame: CGRect(x: 20, y: 20, width: 400, height: 300)
        )
        let elsewhere = selectIsolatedWindow(
            pid: 100, focusedWindowFrame: frame, focusedWindowID: nil, listed: [otherSpace]
        )
        #expect(elsewhere == .declined("focused window does not match an on-screen window"))
        let byID = selectIsolatedWindow(
            pid: 100, focusedWindowFrame: frame, focusedWindowID: 60, listed: [minimized]
        )
        #expect(byID == .declined("focused window is not on screen"))
    }

    @Test("Non-layer-0 windows and tiny tooltips are ignored")
    func isolatedWindowIgnoresPanelsAndTooltips() {
        let frame = CGRect(x: 100, y: 100, width: 800, height: 600)
        let panel = OnScreenWindow(windowID: 70, ownerPID: 100, layer: 3, frame: frame)
        let tooltip = OnScreenWindow(
            windowID: 71, ownerPID: 100, layer: 0, frame: CGRect(x: 100, y: 100, width: 80, height: 30)
        )
        let onlyIgnored = selectIsolatedWindow(
            pid: 100, focusedWindowFrame: frame, focusedWindowID: nil, listed: [panel, tooltip]
        )
        #expect(onlyIgnored == .declined("focused window does not match an on-screen window"))
        let main = OnScreenWindow(windowID: 72, ownerPID: 100, layer: 0, frame: frame)
        let withMain = selectIsolatedWindow(
            pid: 100, focusedWindowFrame: frame, focusedWindowID: nil, listed: [panel, tooltip, main]
        )
        #expect(withMain == .isolated(main))
    }

    // MARK: VisionAnswerSettings

    @Test("Fresh vision answer settings are off by default")
    func visionSettingsDefaultOff() throws {
        let (defaults, suite) = freshDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = VisionAnswerSettings(defaults: defaults)
        #expect(settings.enabled == false)
        #expect(settings.server == "")
        #expect(settings.model == "")
        #expect(settings.allowLiveScreen == false)
        #expect(settings.status(environment: [:]) == .disabled)
        #expect(try VisionAdapterConfig.configured(environment: [:], defaults: defaults) == nil)
    }

    @Test("Changing the server or model revokes live sharing")
    func visionConsentBoundToDestination() {
        let (defaults, suite) = freshDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = VisionAnswerSettings(defaults: defaults)
        settings.enabled = true
        settings.server = "http://127.0.0.1:8080"
        settings.model = "local"
        settings.allowLiveScreen = true
        settings.server = "http://127.0.0.1:8081"
        #expect(!settings.allowLiveScreen)
        settings.allowLiveScreen = true
        settings.model = "another-model"
        #expect(!settings.allowLiveScreen)
    }

    @Test("Sensitive server URLs never persist and revoke live consent; plain invalid text still persists")
    func visionSettingsRejectSensitiveServerURLs() throws {
        let (defaults, suite) = freshDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = VisionAnswerSettings(defaults: defaults)
        settings.enabled = true
        settings.model = "local-model"
        let sensitive = [
            "http://" + "user:pass" + "@127.0.0.1:8080",
            "http://127.0.0.1:8080?token=secret-value",
            "http://127.0.0.1:8080#secret-fragment",
            "user:pass" + "@127.0.0.1:8080",
        ]
        for value in sensitive {
            settings.server = "http://127.0.0.1:8080"
            settings.allowLiveScreen = true
            settings.server = value
            #expect(settings.server == "")
            #expect(!settings.allowLiveScreen)
            let stored = defaults.string(forKey: VisionAnswerSettings.serverKey) ?? ""
            #expect(!stored.contains("pass"))
            #expect(!stored.contains("secret"))
            #expect(!stored.contains("@"))
            #expect(!stored.contains("?"))
            #expect(!stored.contains("#"))
            guard case .invalid(let reason) = settings.status(environment: [:]) else {
                Issue.record("expected sensitive server to leave an invalid state")
                return
            }
            #expect(!reason.contains("pass"))
            #expect(!reason.contains("secret"))
        }

        // Plain invalid text still persists so Settings can explain what is wrong.
        settings.server = "not-a-loopback-url"
        #expect(settings.server == "not-a-loopback-url")
        guard case .invalid(let invalidReason) = settings.status(environment: [:]) else {
            Issue.record("expected plain invalid server text to stay invalid")
            return
        }
        #expect(invalidReason.contains("http://"))
        settings.server = "http://example.com:8080"
        #expect(settings.server == "http://example.com:8080")
        guard case .invalid(let loopbackReason) = settings.status(environment: [:]) else {
            Issue.record("expected non-loopback server to stay invalid")
            return
        }
        #expect(loopbackReason.contains("loopback"))

        // A sensitive value already present in defaults is neither exposed nor echoed.
        defaults.set("http://" + "user:pass" + "@127.0.0.1:8080", forKey: VisionAnswerSettings.serverKey)
        #expect(settings.server == "")
        guard case .invalid(let staleReason) = settings.status(environment: [:]) else {
            Issue.record("expected stale sensitive server to be invalid")
            return
        }
        #expect(!staleReason.contains("pass"))
        let error = try #require(throws: SkyfallError.self) {
            _ = try VisionAdapterConfig.configured(environment: [:], defaults: defaults)
        }
        #expect(!error.description.contains("pass"))
        #expect(error.description.contains("credentials"))
    }

    @Test("Live consent is bound to the granted server and model; out-of-view defaults changes fail closed")
    func liveConsentBoundToRecipient() throws {
        let (defaults, suite) = freshDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = VisionAnswerSettings(defaults: defaults)
        settings.enabled = true
        settings.server = "http://127.0.0.1:8080/v1"
        settings.model = "local-model"
        settings.allowLiveScreen = true
        #expect(settings.allowLiveScreen)
        #expect(settings.status(environment: [:]) == .readyLiveWindow(model: "local-model"))
        guard case .localServer(let live)? = try VisionAdapterConfig.configured(
            environment: [:], defaults: defaults
        ) else {
            Issue.record("expected live-window local server config")
            return
        }
        #expect(live.allowLiveScreen)

        // An out-of-view defaults write changes the endpoint without the GUI.
        defaults.set("http://127.0.0.1:9090", forKey: VisionAnswerSettings.serverKey)
        #expect(!settings.allowLiveScreen)
        #expect(settings.status(environment: [:]) == .readyExplicitOnly(model: "local-model"))
        guard case .localServer(let changedServer)? = try VisionAdapterConfig.configured(
            environment: [:], defaults: defaults
        ) else {
            Issue.record("expected explicit-only local server config after server change")
            return
        }
        #expect(!changedServer.allowLiveScreen)

        // Restore the endpoint; an out-of-view model change fails closed too.
        defaults.set("http://127.0.0.1:8080", forKey: VisionAnswerSettings.serverKey)
        defaults.set("other-model", forKey: VisionAnswerSettings.modelKey)
        #expect(!settings.allowLiveScreen)
        #expect(settings.status(environment: [:]) == .readyExplicitOnly(model: "other-model"))
        guard case .localServer(let changedModel)? = try VisionAdapterConfig.configured(
            environment: [:], defaults: defaults
        ) else {
            Issue.record("expected explicit-only local server config after model change")
            return
        }
        #expect(!changedModel.allowLiveScreen)

        // A new GUI grant binds the new recipient.
        settings.allowLiveScreen = true
        #expect(settings.allowLiveScreen)
        guard case .localServer(let rebound)? = try VisionAdapterConfig.configured(
            environment: [:], defaults: defaults
        ) else {
            Issue.record("expected rebound local server config")
            return
        }
        #expect(rebound.allowLiveScreen)

        // Legacy CLI defaults writes without a recipient record keep working.
        let (legacyDefaults, legacySuite) = freshDefaults()
        defer { legacyDefaults.removePersistentDomain(forName: legacySuite) }
        legacyDefaults.set("http://localhost:8081/v1", forKey: VisionAnswerSettings.serverKey)
        legacyDefaults.set("legacy-model", forKey: VisionAnswerSettings.modelKey)
        legacyDefaults.set("on", forKey: VisionAnswerSettings.allowLiveScreenKey)
        let legacySettings = VisionAnswerSettings(defaults: legacyDefaults)
        #expect(legacySettings.allowLiveScreen)
        guard case .localServer(let legacy)? = try VisionAdapterConfig.configured(
            environment: [:], defaults: legacyDefaults
        ) else {
            Issue.record("expected legacy live local server config")
            return
        }
        #expect(legacy.allowLiveScreen)
    }

    @Test("An observed recipient mismatch revokes live consent and restoring the endpoint does not revive it")
    func recipientMismatchDoesNotRevive() throws {
        let (defaults, suite) = freshDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = VisionAnswerSettings(defaults: defaults)
        settings.enabled = true
        settings.server = "http://127.0.0.1:8080"
        settings.model = "local-model"
        settings.allowLiveScreen = true
        #expect(settings.allowLiveScreen)

        defaults.set("http://127.0.0.1:9090", forKey: VisionAnswerSettings.serverKey)
        #expect(!settings.allowLiveScreen)
        #expect(settings.status(environment: [:]) == .readyExplicitOnly(model: "local-model"))

        defaults.set("http://127.0.0.1:8080", forKey: VisionAnswerSettings.serverKey)
        #expect(!settings.allowLiveScreen)
        #expect(settings.status(environment: [:]) == .readyExplicitOnly(model: "local-model"))
        guard case .localServer(let config)? = try VisionAdapterConfig.configured(
            environment: [:], defaults: defaults
        ) else {
            Issue.record("expected explicit-only local server config")
            return
        }
        #expect(!config.allowLiveScreen)
    }

    @Test("Removing Enable revokes a recorded GUI grant without touching legacy CLI-only defaults")
    func removedEnableKeyRevokesRecordedGrant() throws {
        let (defaults, suite) = freshDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = VisionAnswerSettings(defaults: defaults)
        settings.enabled = true
        settings.server = "http://127.0.0.1:8080"
        settings.model = "local-model"
        settings.allowLiveScreen = true
        #expect(settings.allowLiveScreen)
        #expect(defaults.object(forKey: VisionAnswerSettings.allowLiveRecipientKey) != nil)

        defaults.removeObject(forKey: VisionAnswerSettings.enabledKey)
        #expect(try VisionAdapterConfig.configuredForApp(defaults: defaults) == nil)
        #expect(!settings.appAllowLiveScreen)
        #expect(!settings.allowLiveScreen)
        #expect(defaults.object(forKey: VisionAnswerSettings.allowLiveRecipientKey) == nil)
        #expect(defaults.object(forKey: VisionAnswerSettings.allowLiveScreenKey) != nil)
        #expect(!defaults.bool(forKey: VisionAnswerSettings.allowLiveScreenKey))

        defaults.set(true, forKey: VisionAnswerSettings.enabledKey)
        #expect(!settings.appAllowLiveScreen)
        #expect(!settings.allowLiveScreen)
        #expect(settings.status(environment: [:]) == .readyExplicitOnly(model: "local-model"))
        guard case .localServer(let restored)? = try VisionAdapterConfig.configuredForApp(
            defaults: defaults
        ) else {
            Issue.record("expected explicit-only app config after restoring Enable")
            return
        }
        #expect(!restored.allowLiveScreen)

        settings.allowLiveScreen = true
        #expect(settings.allowLiveScreen)
        guard case .localServer(let regranted)? = try VisionAdapterConfig.configuredForApp(
            defaults: defaults
        ) else {
            Issue.record("expected live app config after new consent")
            return
        }
        #expect(regranted.allowLiveScreen)

        let (observedDefaults, observedSuite) = freshDefaults()
        defer { observedDefaults.removePersistentDomain(forName: observedSuite) }
        let observedSettings = VisionAnswerSettings(defaults: observedDefaults)
        observedSettings.enabled = true
        observedSettings.server = "http://127.0.0.1:8080"
        observedSettings.model = "local-model"
        observedSettings.allowLiveScreen = true
        observedDefaults.removeObject(forKey: VisionAnswerSettings.enabledKey)
        #expect(!observedSettings.appAllowLiveScreen)
        #expect(observedDefaults.object(forKey: VisionAnswerSettings.allowLiveRecipientKey) == nil)
        #expect(!observedDefaults.bool(forKey: VisionAnswerSettings.allowLiveScreenKey))
        observedDefaults.set(true, forKey: VisionAnswerSettings.enabledKey)
        #expect(!observedSettings.appAllowLiveScreen)
        #expect(!observedSettings.allowLiveScreen)

        let (legacyDefaults, legacySuite) = freshDefaults()
        defer { legacyDefaults.removePersistentDomain(forName: legacySuite) }
        legacyDefaults.set("http://localhost:8081/v1", forKey: VisionAnswerSettings.serverKey)
        legacyDefaults.set("legacy-model", forKey: VisionAnswerSettings.modelKey)
        legacyDefaults.set("on", forKey: VisionAnswerSettings.allowLiveScreenKey)
        #expect(try VisionAdapterConfig.configuredForApp(defaults: legacyDefaults) == nil)
        #expect(legacyDefaults.object(forKey: VisionAnswerSettings.enabledKey) == nil)
        #expect(legacyDefaults.object(forKey: VisionAnswerSettings.allowLiveRecipientKey) == nil)
        #expect(legacyDefaults.string(forKey: VisionAnswerSettings.allowLiveScreenKey) == "on")
        #expect(VisionAnswerSettings(defaults: legacyDefaults).allowLiveScreen)
        guard case .localServer(let legacy)? = try VisionAdapterConfig.configured(
            environment: [:], defaults: legacyDefaults
        ) else {
            Issue.record("expected legacy CLI config to remain usable")
            return
        }
        #expect(legacy.allowLiveScreen)
    }

    @Test("Vision settings require explicit consent for live window capture")
    func visionSettingsReadiness() throws {
        let (defaults, suite) = freshDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = VisionAnswerSettings(defaults: defaults)
        settings.enabled = true
        settings.server = "http://127.0.0.1:8080/v1"
        settings.model = "local-model"
        #expect(settings.enabled == true)
        #expect(settings.allowLiveScreen == false)
        #expect(settings.status(environment: [:]) == .readyExplicitOnly(model: "local-model"))

        guard case .localServer(let explicit)? = try VisionAdapterConfig.configured(
            environment: [:], defaults: defaults
        ) else {
            Issue.record("expected explicit-only local server config")
            return
        }
        #expect(explicit.url.absoluteString == "http://127.0.0.1:8080")
        #expect(explicit.model == "local-model")
        #expect(explicit.allowLiveScreen == false)

        settings.allowLiveScreen = true
        #expect(settings.status(environment: [:]) == .readyLiveWindow(model: "local-model"))
        guard case .localServer(let live)? = try VisionAdapterConfig.configured(
            environment: [:], defaults: defaults
        ) else {
            Issue.record("expected live-window local server config")
            return
        }
        #expect(live.allowLiveScreen == true)
    }

    @Test("Disabling vision settings keeps the text, turns the adapter off, and clear removes every key")
    func visionSettingsDisableAndClear() throws {
        let (defaults, suite) = freshDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = VisionAnswerSettings(defaults: defaults)
        settings.enabled = true
        settings.server = "http://127.0.0.1:8080"
        settings.model = "local-model"
        settings.allowLiveScreen = true

        settings.enabled = false
        #expect(settings.enabled == false)
        #expect(settings.server == "http://127.0.0.1:8080")
        #expect(settings.model == "local-model")
        #expect(settings.allowLiveScreen == false)
        #expect(settings.status(environment: [:]) == .disabled)
        #expect(try VisionAdapterConfig.configured(environment: [:], defaults: defaults) == nil)
        #expect(defaults.object(forKey: VisionAnswerSettings.enabledKey) != nil)

        settings.disableAndClear()
        for key in [
            VisionAnswerSettings.enabledKey, VisionAnswerSettings.serverKey,
            VisionAnswerSettings.modelKey, VisionAnswerSettings.allowLiveScreenKey,
            VisionAnswerSettings.allowLiveRecipientKey,
        ] {
            #expect(defaults.object(forKey: key) == nil, "\(key)")
        }
        #expect(settings.enabled == false)
        #expect(settings.server == "")
        #expect(settings.model == "")
        #expect(settings.allowLiveScreen == false)
        #expect(settings.status(environment: [:]) == .disabled)
    }

    @Test("Legacy defaults writes still enable the adapter without the Settings toggle")
    func visionSettingsLegacyDefaults() throws {
        let (defaults, suite) = freshDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("http://localhost:8081/v1", forKey: "skyfall.visionServer")
        defaults.set("legacy-model", forKey: "skyfall.visionModel")
        let settings = VisionAnswerSettings(defaults: defaults)
        #expect(settings.enabled == true)
        #expect(settings.status(environment: [:]) == .readyExplicitOnly(model: "legacy-model"))
        guard case .localServer(let config)? = try VisionAdapterConfig.configured(
            environment: [:], defaults: defaults
        ) else {
            Issue.record("expected legacy local server config")
            return
        }
        #expect(config.url.absoluteString == "http://localhost:8081")
        #expect(config.model == "legacy-model")
        #expect(config.allowLiveScreen == false)
    }

    @Test("Explicitly disabling vision settings beats legacy defaults text")
    func visionSettingsExplicitDisableBeatsLegacyDefaults() throws {
        let (defaults, suite) = freshDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("http://127.0.0.1:8080", forKey: "skyfall.visionServer")
        defaults.set("legacy-model", forKey: "skyfall.visionModel")
        let settings = VisionAnswerSettings(defaults: defaults)
        settings.enabled = false
        #expect(try VisionAdapterConfig.configured(environment: [:], defaults: defaults) == nil)
        #expect(settings.status(environment: [:]) == .disabled)
    }

    @Test("Enabling vision settings without a server or model still fails validation")
    func visionSettingsEnabledRequiresCompleteConfig() throws {
        let (defaults, suite) = freshDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: VisionAnswerSettings.enabledKey)
        #expect(throws: (any Error).self) {
            _ = try VisionAdapterConfig.configured(environment: [:], defaults: defaults)
        }
        let settings = VisionAnswerSettings(defaults: defaults)
        guard case .invalid(let message) = settings.status(environment: [:]) else {
            Issue.record("expected missing server to be invalid")
            return
        }
        #expect(message.contains("model must not be empty"))
    }

    @Test("Invalid vision server or model settings report why they are not ready")
    func visionSettingsInvalidStatus() {
        let (defaults, suite) = freshDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = VisionAnswerSettings(defaults: defaults)
        settings.enabled = true

        settings.server = "http://example.com:8080"
        settings.model = "local-model"
        guard case .invalid(let loopback) = settings.status(environment: [:]) else {
            Issue.record("expected non-loopback address to be invalid")
            return
        }
        #expect(loopback.contains("loopback"))

        settings.server = "http://127.0.0.1:8080"
        settings.model = "qwen-cloud"
        guard case .invalid(let cloud) = settings.status(environment: [:]) else {
            Issue.record("expected cloud model to be invalid")
            return
        }
        #expect(cloud.contains("cloud vision models are disabled"))

        settings.model = "   "
        guard case .invalid(let empty) = settings.status(environment: [:]) else {
            Issue.record("expected empty model to be invalid")
            return
        }
        #expect(empty.contains("model must not be empty"))
    }

    @Test("SKYFALL_VISION_* environment variables override Settings status")
    func visionSettingsEnvironmentOverride() {
        let (defaults, suite) = freshDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = VisionAnswerSettings(defaults: defaults)
        #expect(
            settings.status(environment: ["SKYFALL_VISION_SERVER": "http://127.0.0.1:9000"])
                == .overriddenByEnvironment
        )
        settings.enabled = true
        settings.server = "http://127.0.0.1:8080"
        settings.model = "local-model"
        #expect(
            settings.status(environment: [
                "SKYFALL_VISION_SERVER": "http://127.0.0.1:9000",
                "SKYFALL_VISION_MODEL": "env-model",
            ]) == .overriddenByEnvironment
        )
        #expect(
            settings.status(environment: ["SKYFALL_VISION_ALLOW_LIVE_SCREEN": "1"])
                == .overriddenByEnvironment
        )
    }
}
