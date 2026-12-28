import AppKit
import CoreGraphics
import Foundation
import Testing
import SkyfallCore
@testable import SkyfallSession

// ---------------------------------------------------------------------------
// VisionSessionTests — optional vision-answering adapter through RealSession
//
// Proves the fail-closed live-capture gate, terminal answer-route refusals
// (no action planning), explicit-image answers, and prompt cancellation with
// the model lock released during external HTTP.
// ---------------------------------------------------------------------------

private func initAppKit() {
    if Thread.isMainThread {
        MainActor.assumeIsolated { _ = NSApplication.shared }
    } else {
        DispatchQueue.main.sync { MainActor.assumeIsolated { _ = NSApplication.shared } }
    }
}

private func makeTinyPNG() throws -> URL {
    initAppKit()
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("skyfall-vision-session-\(UUID().uuidString).png")
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 8, bitsPerPixel: 32
    )!
    let data = rep.representation(using: .png, properties: [:])!
    try data.write(to: url)
    return url
}

private func writeSparseTree() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("skyfall-vision-session-tree-\(UUID().uuidString).txt")
    let text = """
        AXButton|Home|10|10|80|24
        AXButton|About|10|40|80|24
        """
    try text.write(to: url, atomically: true, encoding: .utf8)
    return url
}

private func waitForSignal(_ semaphore: DispatchSemaphore, timeout: TimeInterval = 5) async -> Bool {
    await withCheckedContinuation { continuation in
        DispatchQueue.global().async {
            continuation.resume(returning: semaphore.wait(timeout: .now() + timeout) == .success)
        }
    }
}

private final class SessionVisionAnswerer: VisionAnswerer, @unchecked Sendable {
    let name: String
    let reply: String
    let allowsLiveCapture: Bool
    private let failure: (any Error)?

    private let lock = NSLock()
    private var callCount = 0

    init(
        name: String = "session-spy", reply: String = "session answer",
        allowsLiveCapture: Bool = false, failure: (any Error)? = nil
    ) {
        self.name = name
        self.reply = reply
        self.allowsLiveCapture = allowsLiveCapture
        self.failure = failure
    }

    var cacheIdentity: String { name }

    var calls: Int {
        lock.lock()
        defer { lock.unlock() }
        return callCount
    }

    func answer(
        image: URL, question: String, progress: ReplyProgress?,
        cancellation: VisionCancellationToken?
    ) throws -> AnswerResult {
        lock.lock()
        callCount += 1
        lock.unlock()
        if let failure { throw failure }
        progress?(reply)
        return AnswerResult(text: reply, firstTokenMs: 0.1, totalMs: 0.2)
    }
}

/// Blocks on the first answer until the test releases it, so the second
/// request can prove the model lock was released during the external call.
private final class SlowCancellableAnswerer: VisionAnswerer, @unchecked Sendable {
    let name = "slow-session-adapter"
    var cacheIdentity: String { name }
    var allowsLiveCapture: Bool { false }

    let started = DispatchSemaphore(value: 0)
    let cancelled = DispatchSemaphore(value: 0)
    let release = DispatchSemaphore(value: 0)
    let returned = DispatchSemaphore(value: 0)

    private let lock = NSLock()
    private var callCount = 0

    var calls: Int {
        lock.lock()
        defer { lock.unlock() }
        return callCount
    }

    func answer(
        image: URL, question: String, progress: ReplyProgress?,
        cancellation: VisionCancellationToken?
    ) throws -> AnswerResult {
        lock.lock()
        callCount += 1
        let call = callCount
        lock.unlock()
        if call == 1 {
            started.signal()
            cancellation?.onCancel { [cancelled] in cancelled.signal() }
            _ = release.wait(timeout: .now() + 10)
            returned.signal()
            if cancellation?.isCancelled == true {
                throw VisionAdapterError.cancelled
            }
            return AnswerResult(text: "first answer", firstTokenMs: 0.1, totalMs: 0.2)
        }
        return AnswerResult(text: "second answer", firstTokenMs: 0.1, totalMs: 0.2)
    }
}

/// Routes `.answer` only after the test releases it, so a request can be
/// paused before it reaches the vision HTTP stage.
private final class BlockingRouteModel: Model, @unchecked Sendable {
    var name: String { "blocking-route-model" }
    var loadMs: Double { 0 }

    let started = DispatchSemaphore(value: 0)
    let release = DispatchSemaphore(value: 0)
    var routeDecision = RouteDecision(route: .answer, p: 0.97)

    private let lock = NSLock()
    private var answerCallCount = 0

    var answerCalls: Int {
        lock.lock()
        defer { lock.unlock() }
        return answerCallCount
    }

    func ensureReady() throws -> Double { 0 }
    func prepare(_ elements: [ModelElement]) throws -> Double { 0 }
    func decide(_ elements: [ModelElement], task: String, shortlist: Int?) throws -> ModelDecision {
        ModelDecision(index: nil, p: 0)
    }
    func ground(image: URL, target: String) throws -> GroundPoint {
        GroundPoint(y: 500, x: 500, raw: "500 500")
    }
    func prepareRouter(appName: String?, summary: String) throws -> Double { 0 }
    func route(_ task: String) throws -> RouteDecision {
        started.signal()
        _ = release.wait(timeout: .now() + 10)
        return routeDecision
    }
    func generate(_ prompt: String, maxTokens: Int) throws -> String { "tree answer" }
    func answer(image: URL, question: String) throws -> AnswerResult {
        lock.lock()
        answerCallCount += 1
        lock.unlock()
        return AnswerResult(text: "built-in model answer", firstTokenMs: 0, totalMs: 0)
    }
    func verify(label: String, role: String, task: String) throws -> VerifyResult {
        VerifyResult(text: "yes", pYes: 0.95, firstTokenMs: 0, totalMs: 0)
    }
}

/// Routes a continuation's click request and counts vision grounding calls.
private final class ContinuationVisionModel: Model, @unchecked Sendable {
    var name: String { "continuation-vision-model" }
    var loadMs: Double { 0 }
    var routeDecision = RouteDecision(route: .click, p: 0.97)

    private let lock = NSLock()
    private var groundCount = 0
    private var routeCount = 0

    var groundCalls: Int {
        lock.lock()
        defer { lock.unlock() }
        return groundCount
    }

    var routeCalls: Int {
        lock.lock()
        defer { lock.unlock() }
        return routeCount
    }

    func ensureReady() throws -> Double { 0 }
    func prepare(_ elements: [ModelElement]) throws -> Double { 0 }
    func decide(_ elements: [ModelElement], task: String, shortlist: Int?) throws -> ModelDecision {
        ModelDecision(index: nil, p: 0)
    }
    func ground(image: URL, target: String) throws -> GroundPoint {
        lock.lock()
        groundCount += 1
        lock.unlock()
        return GroundPoint(y: 500, x: 500, raw: "500 500")
    }
    func prepareShuffled(_ elements: [ModelElement]) throws -> Double { 0 }
    func decideShuffled(_ elements: [ModelElement], task: String, shortlist: Int?) throws -> ModelDecision {
        ModelDecision(index: nil, p: 0)
    }
    func prepareRouter(appName: String?, summary: String) throws -> Double { 0 }
    func route(_ task: String) throws -> RouteDecision {
        lock.lock()
        routeCount += 1
        lock.unlock()
        return routeDecision
    }
    func generate(_ prompt: String, maxTokens: Int) throws -> String { "none" }
    func verify(label: String, role: String, task: String) throws -> VerifyResult {
        VerifyResult(text: "yes", pYes: 0.95, firstTokenMs: 0, totalMs: 0)
    }
    func answer(image: URL, question: String) throws -> AnswerResult {
        AnswerResult(text: "built-in model answer", firstTokenMs: 0, totalMs: 0)
    }
}

private final class VisionSessionHarness {
    let session: SkyfallSession
    let driver: RealSession
    let poster: RecordingPoster
    let collector: EventCollector
    let treeURL: URL
    let defaultsSuite: String

    init(
        model: any Model, adapter: VisionAdapterMode, image: URL? = nil,
        treeURL: URL, defaultsSuite: String, logDir: URL,
        visionDefaults: UserDefaults? = nil
    ) {
        initAppKit()
        let defaults = UserDefaults(suiteName: defaultsSuite)!
        defaults.removePersistentDomain(forName: defaultsSuite)
        let settings = LiveSettings(defaults: defaults)
        settings.policy = .always
        poster = RecordingPoster()
        driver = RealSession(
            micEnabled: false,
            liveSettings: settings,
            actionLog: ActionLog(directory: logDir),
            visionAdapter: adapter,
            visionDefaults: visionDefaults ?? defaults
        )
        self.treeURL = treeURL
        self.defaultsSuite = defaultsSuite
        driver.playsAloud = { false }
        driver.treeFileOverride = treeURL
        driver.modelOverride = model
        driver.visionImageOverride = image
        driver.eventPosterOverride = poster
        driver.eventTapOverride = InjectedEventTap()
        driver.targetOverride = TargetInfo(appName: "Safari", pid: 4242)
        driver.frontAppOverride = FrontAppInfo(name: "Safari", bundleId: "com.apple.Safari")
        driver.liveFrontAppProvider = { (pid: 4242, name: "Safari") }
        driver.appIdentifierProvider = { _ in "test.fixture" }
        driver.settleTimeoutMs = 200
        driver.settlePollMs = 4
        driver.confirmationTimeoutMs = 2_000
        session = SkyfallSession(driver: driver)
        collector = startCollecting(session)
    }

    func cleanup() {
        UserDefaults(suiteName: defaultsSuite)?.removePersistentDomain(forName: defaultsSuite)
        try? FileManager.default.removeItem(at: treeURL)
    }
}

private func answeringModel() -> FakeModel {
    let model = FakeModel()
    model.routeDecision = RouteDecision(route: .answer, p: 0.97)
    model.generateReply = "built-in model answer"
    return model
}

import Darwin

private final class LoopbackVisionTestServer: @unchecked Sendable {
    private let listenFD: Int32
    let port: UInt16
    private let lock = NSLock()
    private var _hits = 0
    private var _sawBase64Image = false
    private var stopped = false
    private let replyText: String
    private let holdReply: Bool
    let received = DispatchSemaphore(value: 0)
    let release = DispatchSemaphore(value: 0)

    var hits: Int { lock.withLock { _hits } }
    var sawBase64Image: Bool { lock.withLock { _sawBase64Image } }

    init(replyText: String, holdReply: Bool = false) throws {
        self.replyText = replyText
        self.holdReply = holdReply
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw SkyfallError("socket failed") }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0, listen(fd, 8) == 0 else {
            close(fd)
            throw SkyfallError("bind/listen failed")
        }
        var boundAddr = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &boundAddr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(fd, $0, &len)
            }
        }
        listenFD = fd
        port = UInt16(bigEndian: boundAddr.sin_port)
        Thread.detachNewThread { [weak self] in self?.serveLoop() }
    }

    private func serveLoop() {
        while true {
            var clientAddr = sockaddr_in()
            var clientLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let clientFD = withUnsafeMutablePointer(to: &clientAddr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    accept(listenFD, $0, &clientLen)
                }
            }
            if clientFD < 0 { break }
            handle(clientFD)
            close(clientFD)
            if lock.withLock({ stopped }) { break }
        }
    }

    private func handle(_ fd: Int32) {
        var req = Data()
        var buf = [UInt8](repeating: 0, count: 4096)
        var expectedTotal: Int?
        while true {
            let n = recv(fd, &buf, buf.count, 0)
            if n <= 0 { break }
            req.append(buf, count: n)
            if expectedTotal == nil, let sep = req.range(of: Data("\r\n\r\n".utf8)) {
                let headerText = String(data: req[..<sep.lowerBound], encoding: .utf8) ?? ""
                let cl = headerText.split(separator: "\r\n")
                    .first { $0.lowercased().hasPrefix("content-length:") }
                    .flatMap { Int($0.split(separator: ":", maxSplits: 1).last?.trimmingCharacters(in: .whitespaces) ?? "") } ?? 0
                expectedTotal = sep.upperBound + cl
            }
            if let total = expectedTotal, req.count >= total { break }
        }
        let body = String(data: req, encoding: .utf8) ?? ""
        lock.withLock {
            _hits += 1
            if body.contains("data:image/png;base64,") { _sawBase64Image = true }
        }
        received.signal()
        if holdReply {
            _ = release.wait(timeout: .now() + 10)
            return
        }
        let escaped = replyText.replacingOccurrences(of: "\"", with: "\\\"")
        let json = "{\"choices\":[{\"message\":{\"content\":\"\(escaped)\"}}]}"
        let resp = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(json.utf8.count)\r\nConnection: close\r\n\r\n\(json)"
        _ = resp.withCString { send(fd, $0, strlen($0), 0) }
    }

    func stop() {
        lock.withLock { stopped = true }
        release.signal()
        shutdown(listenFD, SHUT_RDWR)
        close(listenFD)
    }
}

@Suite(.serialized) struct VisionSessionTests {
    // MARK: Terminal refusals never reach the planner

    @Test("A throwing vision adapter declines without planning or built-in answering")
    func throwingAdapterDoesNotPlan() async throws {
        let model = answeringModel()
        let answerer = SessionVisionAnswerer(failure: SkyfallError("local server down"))
        let image = try makeTinyPNG()
        let treeURL = try writeSparseTree()
        let suite = NSTemporaryDirectory() + "skyfall.vision.session.\(UUID().uuidString)"
        let logDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-vision-session-log-\(UUID().uuidString)")
        let harness = VisionSessionHarness(
            model: model, adapter: .custom(answerer), image: image,
            treeURL: treeURL, defaultsSuite: suite, logDir: logDir
        )
        defer {
            harness.cleanup()
            try? FileManager.default.removeItem(at: image)
            try? FileManager.default.removeItem(at: logDir)
        }

        harness.driver.submitRequest("What is on this page?")
        try await harness.collector.waitUntil(timeout: 15) { $0.lastResponse() != nil }

        let events = harness.collector.all
        let proposed = try #require(events.lastProposedAction())
        #expect(proposed.kind == .decline)
        #expect(proposed.text?.contains("couldn't reach the local vision server") == true)
        #expect(events.lastResponse() == .completed)
        #expect(answerer.calls == 1)
        #expect(model.generatedPrompts.isEmpty)
        #expect(model.decideCalls == 0)
        #expect(harness.poster.events.isEmpty)
        #expect(harness.driver.visionAdapterConfigurationError == nil)
    }

    @Test("A privacy refusal for live capture produces no planning and no adapter call")
    func privacyRefusalDoesNotPlan() async throws {
        let model = answeringModel()
        let answerer = SessionVisionAnswerer(allowsLiveCapture: false)
        let treeURL = try writeSparseTree()
        let suite = NSTemporaryDirectory() + "skyfall.vision.session.\(UUID().uuidString)"
        let logDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-vision-session-log-\(UUID().uuidString)")
        let harness = VisionSessionHarness(
            model: model, adapter: .custom(answerer), image: nil,
            treeURL: treeURL, defaultsSuite: suite, logDir: logDir
        )
        defer {
            harness.cleanup()
            try? FileManager.default.removeItem(at: logDir)
        }

        harness.driver.submitRequest("What is on this page?")
        try await harness.collector.waitUntil(timeout: 15) { $0.lastResponse() != nil }

        let events = harness.collector.all
        let proposed = try #require(events.lastProposedAction())
        #expect(proposed.kind == .decline)
        #expect(proposed.text?.contains("Live screen sharing") == true)
        #expect(events.lastResponse() == .completed)
        #expect(answerer.calls == 0)
        #expect(model.generatedPrompts.isEmpty)
        #expect(model.decideCalls == 0)
        #expect(harness.poster.events.isEmpty)
        #expect(harness.driver.visionAdapterConfigurationError == nil)
    }

    // MARK: Explicit image

    @Test("An explicit image answers without live screen opt-in and makes no clicks")
    func explicitImageAnswer() async throws {
        let model = answeringModel()
        let answerer = SessionVisionAnswerer(
            reply: "It is a pizza page.", allowsLiveCapture: false
        )
        let image = try makeTinyPNG()
        let treeURL = try writeSparseTree()
        let suite = NSTemporaryDirectory() + "skyfall.vision.session.\(UUID().uuidString)"
        let logDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-vision-session-log-\(UUID().uuidString)")
        let harness = VisionSessionHarness(
            model: model, adapter: .custom(answerer), image: image,
            treeURL: treeURL, defaultsSuite: suite, logDir: logDir
        )
        defer {
            harness.cleanup()
            try? FileManager.default.removeItem(at: image)
            try? FileManager.default.removeItem(at: logDir)
        }

        harness.driver.submitRequest("What is on this page?")
        try await harness.collector.waitUntil(timeout: 15) { $0.lastResponse() != nil }

        let events = harness.collector.all
        let proposed = try #require(events.lastProposedAction())
        #expect(proposed.kind == .answer)
        #expect(proposed.text == "It is a pizza page.")
        #expect(events.lastResponse() == .completed)
        #expect(answerer.calls == 1)
        #expect(model.generatedPrompts.isEmpty)
        #expect(harness.poster.events.isEmpty)
    }

    // MARK: Cancellation and model-lock release

    @Test("A slow adapter is cancelled promptly and does not block the next request")
    func slowAdapterCancellationAndLockRelease() async throws {
        let model = answeringModel()
        let answerer = SlowCancellableAnswerer()
        let image = try makeTinyPNG()
        let treeURL = try writeSparseTree()
        let suite = NSTemporaryDirectory() + "skyfall.vision.session.\(UUID().uuidString)"
        let logDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-vision-session-log-\(UUID().uuidString)")
        let harness = VisionSessionHarness(
            model: model, adapter: .custom(answerer), image: image,
            treeURL: treeURL, defaultsSuite: suite, logDir: logDir
        )
        defer {
            answerer.release.signal()
            harness.cleanup()
            try? FileManager.default.removeItem(at: image)
            try? FileManager.default.removeItem(at: logDir)
        }

        harness.driver.submitRequest("What is on this page?")
        let started = await waitForSignal(answerer.started, timeout: 5)
        #expect(started)

        let cancelStarted = Date()
        harness.driver.cancelCurrentRequest()
        let sawCancellation = await waitForSignal(answerer.cancelled, timeout: 1)
        #expect(sawCancellation)
        #expect(Date().timeIntervalSince(cancelStarted) < 1.0)
        try await harness.collector.waitUntil(timeout: 2) { $0.lastResponse() == .cancelled }
        let firstEventsCount = harness.collector.all.count

        // The first adapter call is still blocked. The second request can
        // only finish if the external vision leg released `modelWork`.
        harness.driver.submitRequest("What is on this page?")
        try await harness.collector.waitUntil(timeout: 3) {
            Array($0.dropFirst(firstEventsCount)).lastResponse() != nil
        }
        let secondEvents = Array(harness.collector.all.dropFirst(firstEventsCount))
        #expect(secondEvents.lastResponse() == .completed)
        let secondProposed = try #require(secondEvents.lastProposedAction())
        #expect(secondProposed.kind == .answer)
        #expect(secondProposed.text == "second answer")
        #expect(answerer.calls == 2)
        #expect(harness.poster.events.isEmpty)

        answerer.release.signal()
        let returned = await waitForSignal(answerer.returned, timeout: 3)
        #expect(returned)
        #expect(harness.collector.all.lastResponse() == .completed)
    }

    @Test("A disabled vision adapter answers through the built-in model path")
    func disabledAdapterKeepsDefaultPath() async throws {
        let model = answeringModel()
        model.generateReply = "built-in model answer"
        let image = try makeTinyPNG()
        let treeURL = try writeSparseTree()
        let suite = NSTemporaryDirectory() + "skyfall.vision.session.\(UUID().uuidString)"
        let logDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-vision-session-log-\(UUID().uuidString)")
        let harness = VisionSessionHarness(
            model: model, adapter: .disabled, image: image,
            treeURL: treeURL, defaultsSuite: suite, logDir: logDir
        )
        defer {
            harness.cleanup()
            try? FileManager.default.removeItem(at: image)
            try? FileManager.default.removeItem(at: logDir)
        }
        #expect(harness.driver.visionAdapterConfigurationError == nil)

        harness.driver.submitRequest("What is on this page?")
        try await harness.collector.waitUntil(timeout: 15) { $0.lastResponse() != nil }

        let events = harness.collector.all
        let proposed = try #require(events.lastProposedAction())
        #expect(proposed.kind == .answer)
        #expect(proposed.text == "built-in model answer")
        #expect(events.lastResponse() == .completed)
        #expect(harness.poster.events.isEmpty)
    }

    // MARK: Settings reload

    @Test("reloadVisionAdapter follows Settings changes for a configured session")
    func reloadVisionAdapterUpdatesConfiguredSession() throws {
        let visionSuite = NSTemporaryDirectory() + "skyfall.vision.defaults.\(UUID().uuidString)"
        let visionDefaults = try #require(UserDefaults(suiteName: visionSuite))
        visionDefaults.removePersistentDomain(forName: visionSuite)
        defer { visionDefaults.removePersistentDomain(forName: visionSuite) }

        let model = answeringModel()
        let treeURL = try writeSparseTree()
        let suite = NSTemporaryDirectory() + "skyfall.vision.session.\(UUID().uuidString)"
        let logDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-vision-session-log-\(UUID().uuidString)")
        let harness = VisionSessionHarness(
            model: model, adapter: .configured, image: nil,
            treeURL: treeURL, defaultsSuite: suite, logDir: logDir,
            visionDefaults: visionDefaults
        )
        defer {
            harness.cleanup()
            try? FileManager.default.removeItem(at: logDir)
        }
        #expect(harness.driver.visionAdapterConfigurationError == nil)

        let settings = VisionAnswerSettings(defaults: visionDefaults)
        settings.enabled = true
        settings.server = "not-a-loopback-url"
        settings.model = "local-model"
        harness.driver.reloadVisionAdapter()
        let invalidError = try #require(harness.driver.visionAdapterConfigurationError)
        #expect(invalidError.contains("http://"))

        settings.server = "http://127.0.0.1:8080"
        harness.driver.reloadVisionAdapter()
        #expect(harness.driver.visionAdapterConfigurationError == nil)

        settings.server = "http://example.com:8080"
        harness.driver.reloadVisionAdapter()
        #expect(harness.driver.visionAdapterConfigurationError != nil)

        settings.enabled = false
        harness.driver.reloadVisionAdapter()
        #expect(harness.driver.visionAdapterConfigurationError == nil)
    }

    @Test("reloadVisionAdapter leaves disabled and custom sessions untouched")
    func reloadVisionAdapterLeavesDisabledAndCustomSessionsUntouched() async throws {
        let visionSuite = NSTemporaryDirectory() + "skyfall.vision.defaults.\(UUID().uuidString)"
        let visionDefaults = try #require(UserDefaults(suiteName: visionSuite))
        visionDefaults.removePersistentDomain(forName: visionSuite)
        defer { visionDefaults.removePersistentDomain(forName: visionSuite) }
        let settings = VisionAnswerSettings(defaults: visionDefaults)
        settings.enabled = true
        settings.server = "not-a-loopback-url"
        settings.model = "local-model"

        let suite = NSTemporaryDirectory() + "skyfall.vision.session.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let live = LiveSettings(defaults: defaults)
        live.policy = .always
        let logDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-vision-session-log-\(UUID().uuidString)")
        let disabledDriver = RealSession(
            micEnabled: false, liveSettings: live,
            actionLog: ActionLog(directory: logDir), visionAdapter: .disabled,
            visionDefaults: visionDefaults
        )
        #expect(disabledDriver.visionAdapterConfigurationError == nil)
        disabledDriver.reloadVisionAdapter()
        #expect(disabledDriver.visionAdapterConfigurationError == nil)
        try? FileManager.default.removeItem(at: logDir)
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)

        let model = answeringModel()
        let answerer = SessionVisionAnswerer(reply: "custom answer", allowsLiveCapture: false)
        let image = try makeTinyPNG()
        let treeURL = try writeSparseTree()
        let harnessSuite = NSTemporaryDirectory() + "skyfall.vision.session.\(UUID().uuidString)"
        let harnessLogDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-vision-session-log-\(UUID().uuidString)")
        let harness = VisionSessionHarness(
            model: model, adapter: .custom(answerer), image: image,
            treeURL: treeURL, defaultsSuite: harnessSuite, logDir: harnessLogDir,
            visionDefaults: visionDefaults
        )
        defer {
            harness.cleanup()
            try? FileManager.default.removeItem(at: image)
            try? FileManager.default.removeItem(at: harnessLogDir)
        }
        #expect(harness.driver.visionAdapterConfigurationError == nil)
        harness.driver.reloadVisionAdapter()
        #expect(harness.driver.visionAdapterConfigurationError == nil)

        harness.driver.submitRequest("What is on this page?")
        try await harness.collector.waitUntil(timeout: 15) { $0.lastResponse() != nil }
        let proposed = try #require(harness.collector.all.lastProposedAction())
        #expect(proposed.kind == .answer)
        #expect(proposed.text == "custom answer")
        #expect(answerer.calls == 1)
    }

    @Test("Clearing the adapter cancels the pending HTTP answer before the server replies")
    func clearWhileWaiting() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let defaults = try #require(UserDefaults(suiteName: dir.path))
        let settings = VisionAnswerSettings(defaults: defaults)
        let server = try LoopbackVisionTestServer(replyText: "", holdReply: true)
        defer {
            server.stop()
            defaults.removePersistentDomain(forName: dir.path)
            try? FileManager.default.removeItem(at: dir)
        }
        settings.enabled = true
        settings.server = "http://127.0.0.1:\(server.port)"
        settings.model = "local"
        let image = try makeTinyPNG()
        defer { try? FileManager.default.removeItem(at: image) }
        let harness = VisionSessionHarness(
            model: answeringModel(), adapter: .configured, image: image, treeURL: try writeSparseTree(),
            defaultsSuite: dir.path + "-session", logDir: dir, visionDefaults: defaults
        )
        defer { harness.cleanup() }
        harness.driver.submitRequest("What is on this page?")
        let received = await waitForSignal(server.received)
        try #require(received)
        settings.disableAndClear()
        harness.driver.reloadVisionAdapter()
        try await harness.collector.waitUntil(timeout: 2) { $0.lastResponse() != nil }
        #expect(harness.collector.all.lastProposedAction()?.kind == .decline)
        #expect(server.hits == 1)
        #expect(harness.poster.events.isEmpty)
    }

    @Test("Settings opt-in routes RealSession through a real loopback HTTP vision server and disables cleanly")
    func settingsOptInRoutesThroughRealLoopbackHTTPAndDisablesCleanly() async throws {
        let visionSuite = NSTemporaryDirectory() + "skyfall.vision.defaults.\(UUID().uuidString)"
        let visionDefaults = try #require(UserDefaults(suiteName: visionSuite))
        visionDefaults.removePersistentDomain(forName: visionSuite)
        defer { visionDefaults.removePersistentDomain(forName: visionSuite) }

        let server = try LoopbackVisionTestServer(replyText: "Invoice total is $42.50")
        defer { server.stop() }

        let model = answeringModel()
        model.generateReply = "built-in model answer"
        let image = try makeTinyPNG()
        let treeURL = try writeSparseTree()
        let suite = NSTemporaryDirectory() + "skyfall.vision.session.\(UUID().uuidString)"
        let logDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-vision-session-log-\(UUID().uuidString)")
        let harness = VisionSessionHarness(
            model: model, adapter: .configured, image: image,
            treeURL: treeURL, defaultsSuite: suite, logDir: logDir,
            visionDefaults: visionDefaults
        )
        defer {
            harness.cleanup()
            try? FileManager.default.removeItem(at: image)
            try? FileManager.default.removeItem(at: logDir)
        }

        // 1. Default OFF: uses built-in model, 0 HTTP hits to loopback server.
        harness.driver.submitRequest("What is the invoice total?")
        try await harness.collector.waitUntil(timeout: 15) { $0.lastResponse() != nil }
        let firstAction = try #require(harness.collector.all.lastProposedAction())
        #expect(firstAction.kind == .answer)
        #expect(firstAction.text == "built-in model answer")
        #expect(server.hits == 0)
        #expect(harness.poster.events.isEmpty)

        // 2. Opt in via VisionAnswerSettings + reloadVisionAdapter: hits real loopback HTTP server.
        let settings = VisionAnswerSettings(defaults: visionDefaults)
        settings.enabled = true
        settings.server = "http://127.0.0.1:\(server.port)"
        settings.model = "local-vqa-test"
        settings.allowLiveScreen = false
        harness.driver.reloadVisionAdapter()
        #expect(harness.driver.visionAdapterConfigurationError == nil)

        let beforeSecond = harness.collector.all.count
        harness.driver.submitRequest("Read the invoice total")
        try await harness.collector.waitUntil(timeout: 15) {
            Array($0.dropFirst(beforeSecond)).lastResponse() != nil
        }
        let secondEvents = Array(harness.collector.all.dropFirst(beforeSecond))
        let secondAction = try #require(secondEvents.lastProposedAction())
        #expect(secondAction.kind == .answer)
        #expect(secondAction.text == "Invoice total is $42.50")
        #expect(server.hits == 1)
        #expect(server.sawBase64Image)
        #expect(harness.poster.events.isEmpty)

        // 3. Turn Off & Clear + reloadVisionAdapter: returns to built-in model with 0 further HTTP hits.
        settings.disableAndClear()
        harness.driver.reloadVisionAdapter()
        #expect(harness.driver.visionAdapterConfigurationError == nil)

        let beforeThird = harness.collector.all.count
        harness.driver.submitRequest("What else is on this page?")
        try await harness.collector.waitUntil(timeout: 15) {
            Array($0.dropFirst(beforeThird)).lastResponse() != nil
        }
        let thirdEvents = Array(harness.collector.all.dropFirst(beforeThird))
        let thirdAction = try #require(thirdEvents.lastProposedAction())
        #expect(thirdAction.kind == .answer)
        #expect(thirdAction.text == "built-in model answer")
        #expect(server.hits == 1)
        #expect(harness.poster.events.isEmpty)
    }

    // MARK: Request-bound live identity

    @Test("A fixture tree in RealSession has no live identity and refuses live capture")
    func treeFixtureRefusesLiveCapture() async throws {
        let model = answeringModel()
        let answerer = SessionVisionAnswerer(allowsLiveCapture: true)
        let treeURL = try writeSparseTree()
        let suite = NSTemporaryDirectory() + "skyfall.vision.session.\(UUID().uuidString)"
        let logDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-vision-session-log-\(UUID().uuidString)")
        let harness = VisionSessionHarness(
            model: model, adapter: .custom(answerer), image: nil,
            treeURL: treeURL, defaultsSuite: suite, logDir: logDir
        )
        defer {
            harness.cleanup()
            try? FileManager.default.removeItem(at: logDir)
        }

        harness.driver.submitRequest("What is on this page?")
        try await harness.collector.waitUntil(timeout: 15) { $0.lastResponse() != nil }

        let proposed = try #require(harness.collector.all.lastProposedAction())
        #expect(proposed.kind == .decline)
        #expect(proposed.text?.contains("couldn't verify a live target") == true)
        #expect(answerer.calls == 0)
        #expect(model.decideCalls == 0)
        #expect(model.generatedPrompts.isEmpty)
        #expect(harness.poster.events.isEmpty)
    }

    @Test("A GUI tree without a positive PID refuses live capture before any probe or upload")
    func guiTreeWithoutPidRefusesLiveCapture() async throws {
        let model = answeringModel()
        let answerer = SessionVisionAnswerer(allowsLiveCapture: true)
        let treeURL = try writeSparseTree()
        let suite = NSTemporaryDirectory() + "skyfall.vision.session.\(UUID().uuidString)"
        let logDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-vision-session-log-\(UUID().uuidString)")
        let harness = VisionSessionHarness(
            model: model, adapter: .custom(answerer), image: nil,
            treeURL: treeURL, defaultsSuite: suite, logDir: logDir
        )
        defer {
            harness.cleanup()
            try? FileManager.default.removeItem(at: logDir)
        }
        harness.driver.treeFileOverride = nil
        harness.driver.screenProbeOverride = ScriptedLiveProbe(elements: [
            Element(id: "1", role: "AXButton", label: "Home", x: 10, y: 10, width: 80, height: 24, enabled: true),
            Element(id: "2", role: "AXButton", label: "About", x: 10, y: 40, width: 80, height: 24, enabled: true),
        ])
        harness.driver.targetOverride = TargetInfo(appName: "Safari", pid: 0)

        harness.driver.submitRequest("What is on this page?")
        try await harness.collector.waitUntil(timeout: 15) { $0.lastResponse() != nil }

        let proposed = try #require(harness.collector.all.lastProposedAction())
        #expect(proposed.kind == .decline)
        #expect(proposed.text?.contains("couldn't verify a live target") == true)
        #expect(answerer.calls == 0)
        #expect(harness.poster.events.isEmpty)
    }

    // MARK: Settings revocation, cancellation, and cache

    @Test("Changing settings while a request is pending revokes it before any HTTP upload")
    func preSubmitSettingsRevocationPreventsUpload() async throws {
        let serverA = try LoopbackVisionTestServer(replyText: "server A answer")
        let serverB = try LoopbackVisionTestServer(replyText: "server B answer")
        defer {
            serverA.stop()
            serverB.stop()
        }
        let visionSuite = NSTemporaryDirectory() + "skyfall.vision.defaults.\(UUID().uuidString)"
        let visionDefaults = try #require(UserDefaults(suiteName: visionSuite))
        visionDefaults.removePersistentDomain(forName: visionSuite)
        defer { visionDefaults.removePersistentDomain(forName: visionSuite) }
        let settings = VisionAnswerSettings(defaults: visionDefaults)
        settings.enabled = true
        settings.server = "http://127.0.0.1:\(serverA.port)"
        settings.model = "local"
        settings.allowLiveScreen = true

        let model = BlockingRouteModel()
        let image = try makeTinyPNG()
        let treeURL = try writeSparseTree()
        let suite = NSTemporaryDirectory() + "skyfall.vision.session.\(UUID().uuidString)"
        let logDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-vision-session-log-\(UUID().uuidString)")
        let harness = VisionSessionHarness(
            model: model, adapter: .configured, image: image,
            treeURL: treeURL, defaultsSuite: suite, logDir: logDir,
            visionDefaults: visionDefaults
        )
        defer {
            model.release.signal()
            harness.cleanup()
            try? FileManager.default.removeItem(at: image)
            try? FileManager.default.removeItem(at: logDir)
        }

        harness.driver.submitRequest("What is on this page?")
        let reachedRoute = await waitForSignal(model.started, timeout: 5)
        try #require(reachedRoute)
        // Change the destination and reload before the request reaches HTTP.
        settings.server = "http://127.0.0.1:\(serverB.port)"
        #expect(!settings.allowLiveScreen)
        harness.driver.reloadVisionAdapter()
        model.release.signal()

        try await harness.collector.waitUntil(timeout: 5) { $0.lastResponse() != nil }
        let events = harness.collector.all
        let proposed = try #require(events.lastProposedAction())
        #expect(proposed.kind == .decline)
        #expect(proposed.text?.contains("cancelled") == true)
        #expect(serverA.hits == 0)
        #expect(serverB.hits == 0)
        #expect(!serverA.sawBase64Image)
        #expect(!serverB.sawBase64Image)
        #expect(model.answerCalls == 0)
        #expect(!events.contains {
            if case .answerProgress = $0 { return true }
            return false
        })
        #expect(harness.poster.events.isEmpty)
    }

    @Test("Cancelling a pending HTTP vision request drops the late reply and publishes no answer")
    func pendingCancellationDropsLateReply() async throws {
        let server = try LoopbackVisionTestServer(replyText: "late answer", holdReply: true)
        defer {
            server.release.signal()
            server.stop()
        }
        let visionSuite = NSTemporaryDirectory() + "skyfall.vision.defaults.\(UUID().uuidString)"
        let visionDefaults = try #require(UserDefaults(suiteName: visionSuite))
        visionDefaults.removePersistentDomain(forName: visionSuite)
        defer { visionDefaults.removePersistentDomain(forName: visionSuite) }
        let settings = VisionAnswerSettings(defaults: visionDefaults)
        settings.enabled = true
        settings.server = "http://127.0.0.1:\(server.port)"
        settings.model = "local"
        let image = try makeTinyPNG()
        let treeURL = try writeSparseTree()
        let suite = NSTemporaryDirectory() + "skyfall.vision.session.\(UUID().uuidString)"
        let logDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-vision-session-log-\(UUID().uuidString)")
        let harness = VisionSessionHarness(
            model: answeringModel(), adapter: .configured, image: image,
            treeURL: treeURL, defaultsSuite: suite, logDir: logDir,
            visionDefaults: visionDefaults
        )
        defer {
            harness.cleanup()
            try? FileManager.default.removeItem(at: image)
            try? FileManager.default.removeItem(at: logDir)
        }

        harness.driver.submitRequest("What is on this page?")
        let received = await waitForSignal(server.received, timeout: 5)
        try #require(received)

        let cancelStarted = Date()
        harness.driver.cancelCurrentRequest()
        try await harness.collector.waitUntil(timeout: 2) { $0.lastResponse() == .cancelled }
        #expect(Date().timeIntervalSince(cancelStarted) < 1.0)

        server.release.signal()
        try await Task.sleep(for: .milliseconds(250))
        let events = harness.collector.all
        #expect(events.lastResponse() == .cancelled)
        #expect(events.lastProposedAction() == nil)
        #expect(!events.contains {
            if case .answerProgress(_, let text) = $0 { return text.contains("late answer") }
            return false
        })
        #expect(server.hits == 1)
        #expect(harness.poster.events.isEmpty)
    }

    @Test("An out-of-view endpoint change without reload invalidates the adapter before the next request")
    func outOfViewEndpointChangeWithoutReload() async throws {
        let serverA = try LoopbackVisionTestServer(replyText: "server A answer")
        let serverB = try LoopbackVisionTestServer(replyText: "server B answer")
        defer {
            serverA.stop()
            serverB.stop()
        }
        let visionSuite = NSTemporaryDirectory() + "skyfall.vision.defaults.\(UUID().uuidString)"
        let visionDefaults = try #require(UserDefaults(suiteName: visionSuite))
        visionDefaults.removePersistentDomain(forName: visionSuite)
        defer { visionDefaults.removePersistentDomain(forName: visionSuite) }
        let settings = VisionAnswerSettings(defaults: visionDefaults)
        settings.enabled = true
        settings.server = "http://127.0.0.1:\(serverA.port)"
        settings.model = "local"
        let model = answeringModel()
        let image = try makeTinyPNG()
        let treeURL = try writeSparseTree()
        let suite = NSTemporaryDirectory() + "skyfall.vision.session.\(UUID().uuidString)"
        let logDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-vision-session-log-\(UUID().uuidString)")
        let harness = VisionSessionHarness(
            model: model, adapter: .configured, image: image,
            treeURL: treeURL, defaultsSuite: suite, logDir: logDir,
            visionDefaults: visionDefaults
        )
        defer {
            harness.cleanup()
            try? FileManager.default.removeItem(at: image)
            try? FileManager.default.removeItem(at: logDir)
        }

        harness.driver.submitRequest("What is on this page?")
        try await harness.collector.waitUntil(timeout: 15) { $0.lastResponse() != nil }
        #expect(harness.collector.all.lastProposedAction()?.text == "server A answer")
        #expect(serverA.hits == 1)
        #expect(serverB.hits == 0)

        // Out-of-view defaults write: no reloadVisionAdapter.
        visionDefaults.set("http://127.0.0.1:\(serverB.port)", forKey: VisionAnswerSettings.serverKey)
        let before = harness.collector.all.count
        harness.driver.submitRequest("What is on this page?")
        try await harness.collector.waitUntil(timeout: 15) {
            Array($0.dropFirst(before)).lastResponse() != nil
        }
        let second = Array(harness.collector.all.dropFirst(before))
        let proposed = try #require(second.lastProposedAction())
        #expect(proposed.kind == .answer)
        #expect(proposed.text == "built-in model answer")
        #expect(second.lastResponse() == .completed)
        #expect(serverA.hits == 1)
        #expect(serverB.hits == 0)
        #expect(harness.poster.events.isEmpty)
    }

    @Test("An out-of-view consent revocation without reload invalidates the adapter before the next request")
    func outOfViewConsentChangeWithoutReload() async throws {
        let server = try LoopbackVisionTestServer(replyText: "live server answer")
        defer { server.stop() }
        let visionSuite = NSTemporaryDirectory() + "skyfall.vision.defaults.\(UUID().uuidString)"
        let visionDefaults = try #require(UserDefaults(suiteName: visionSuite))
        visionDefaults.removePersistentDomain(forName: visionSuite)
        defer { visionDefaults.removePersistentDomain(forName: visionSuite) }
        let settings = VisionAnswerSettings(defaults: visionDefaults)
        settings.enabled = true
        settings.server = "http://127.0.0.1:\(server.port)"
        settings.model = "local"
        settings.allowLiveScreen = true
        #expect(settings.allowLiveScreen)
        let model = answeringModel()
        let image = try makeTinyPNG()
        let treeURL = try writeSparseTree()
        let suite = NSTemporaryDirectory() + "skyfall.vision.session.\(UUID().uuidString)"
        let logDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-vision-session-log-\(UUID().uuidString)")
        let harness = VisionSessionHarness(
            model: model, adapter: .configured, image: image,
            treeURL: treeURL, defaultsSuite: suite, logDir: logDir,
            visionDefaults: visionDefaults
        )
        defer {
            harness.cleanup()
            try? FileManager.default.removeItem(at: image)
            try? FileManager.default.removeItem(at: logDir)
        }

        harness.driver.submitRequest("What is on this page?")
        try await harness.collector.waitUntil(timeout: 15) { $0.lastResponse() != nil }
        #expect(harness.collector.all.lastProposedAction()?.text == "live server answer")
        #expect(server.hits == 1)

        // Revoke the grant in defaults behind Settings' back: no reload.
        visionDefaults.set(false, forKey: VisionAnswerSettings.allowLiveScreenKey)
        let before = harness.collector.all.count
        harness.driver.submitRequest("What is on this page?")
        try await harness.collector.waitUntil(timeout: 15) {
            Array($0.dropFirst(before)).lastResponse() != nil
        }
        let second = Array(harness.collector.all.dropFirst(before))
        let proposed = try #require(second.lastProposedAction())
        #expect(proposed.kind == .answer)
        #expect(proposed.text == "built-in model answer")
        #expect(second.lastResponse() == .completed)
        #expect(server.hits == 1)
        #expect(harness.poster.events.isEmpty)
    }

    @Test("An out-of-view defaults change while the route is blocked declines before any upload")
    func outOfViewChangeInFlightDeclinesBeforeUpload() async throws {
        let serverA = try LoopbackVisionTestServer(replyText: "server A answer")
        let serverB = try LoopbackVisionTestServer(replyText: "server B answer")
        defer {
            serverA.stop()
            serverB.stop()
        }
        let visionSuite = NSTemporaryDirectory() + "skyfall.vision.defaults.\(UUID().uuidString)"
        let visionDefaults = try #require(UserDefaults(suiteName: visionSuite))
        visionDefaults.removePersistentDomain(forName: visionSuite)
        defer { visionDefaults.removePersistentDomain(forName: visionSuite) }
        let settings = VisionAnswerSettings(defaults: visionDefaults)
        settings.enabled = true
        settings.server = "http://127.0.0.1:\(serverA.port)"
        settings.model = "local"
        let model = BlockingRouteModel()
        let image = try makeTinyPNG()
        let treeURL = try writeSparseTree()
        let suite = NSTemporaryDirectory() + "skyfall.vision.session.\(UUID().uuidString)"
        let logDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-vision-session-log-\(UUID().uuidString)")
        let harness = VisionSessionHarness(
            model: model, adapter: .configured, image: image,
            treeURL: treeURL, defaultsSuite: suite, logDir: logDir,
            visionDefaults: visionDefaults
        )
        defer {
            model.release.signal()
            harness.cleanup()
            try? FileManager.default.removeItem(at: image)
            try? FileManager.default.removeItem(at: logDir)
        }

        harness.driver.submitRequest("What is on this page?")
        let reachedRoute = await waitForSignal(model.started, timeout: 5)
        try #require(reachedRoute)
        visionDefaults.set("http://127.0.0.1:\(serverB.port)", forKey: VisionAnswerSettings.serverKey)
        model.release.signal()

        try await harness.collector.waitUntil(timeout: 5) { $0.lastResponse() != nil }
        let proposed = try #require(harness.collector.all.lastProposedAction())
        #expect(proposed.kind == .decline)
        #expect(proposed.text?.contains("settings changed") == true)
        #expect(serverA.hits == 0)
        #expect(serverB.hits == 0)
        #expect(model.answerCalls == 0)
        #expect(harness.poster.events.isEmpty)
    }

    @Test("A file-only vision adapter leaves click grounding intact on a continuation")
    func continuationClickGroundingWithFileOnlyAdapter() async throws {
        let model = ContinuationVisionModel()
        let answerer = SessionVisionAnswerer(allowsLiveCapture: false)
        let image = try makeTinyPNG()
        let treeURL = try writeSparseTree()
        let suite = NSTemporaryDirectory() + "skyfall.vision.session.\(UUID().uuidString)"
        let logDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-vision-session-log-\(UUID().uuidString)")
        let harness = VisionSessionHarness(
            model: model, adapter: .custom(answerer), image: image,
            treeURL: treeURL, defaultsSuite: suite, logDir: logDir
        )
        defer {
            harness.cleanup()
            try? FileManager.default.removeItem(at: image)
            try? FileManager.default.removeItem(at: logDir)
        }

        let sparse = [
            Element(
                id: "e-home", role: "AXButton", label: "Home",
                x: 10, y: 10, width: 80, height: 24, enabled: true
            ),
            Element(
                id: "e-about", role: "AXButton", label: "About",
                x: 10, y: 40, width: 80, height: 24, enabled: true
            ),
        ]
        let probe = ScriptedLiveProbe(elements: sparse)
        let front = FrontAppBox(pid: 4242, name: "Safari")
        harness.driver.treeFileOverride = nil
        harness.driver.screenProbeOverride = probe
        harness.driver.liveFrontAppProvider = { front.current }
        harness.driver.liveAppOpener = { app in
            front.set(pid: 5000, name: app.name)
            probe.ack()
            return LiveOpenedApp(ok: true, pid: 5000, message: "opened")
        }
        harness.driver.liveEventPostedHook = { _, _, _ in probe.ack() }
        harness.driver.screenFollowUpProvider = { _, _ in .complete }
        harness.driver.targetOverride = TargetInfo(appName: "Safari", pid: 4242)
        harness.driver.frontAppOverride = FrontAppInfo(name: "Safari", bundleId: "com.apple.Safari")

        harness.driver.submitRequest("open calculator and click the frobnicate button")
        try await harness.collector.waitUntil(timeout: 15) { $0.lastResponse() != nil }
        #expect(harness.collector.all.lastResponse() == .completed)
        #expect(model.routeCalls >= 1)
        #expect(model.groundCalls >= 1)
        #expect(answerer.calls == 0)
        #expect(harness.poster.events.contains { $0.hasPrefix("mouseDown ") })
    }

    @Test("Reloading settings clears the cached vision answer and explicit image answers still work")
    func settingsReloadClearsVisionCache() async throws {
        let server = try LoopbackVisionTestServer(replyText: "cached answer")
        defer { server.stop() }
        let visionSuite = NSTemporaryDirectory() + "skyfall.vision.defaults.\(UUID().uuidString)"
        let visionDefaults = try #require(UserDefaults(suiteName: visionSuite))
        visionDefaults.removePersistentDomain(forName: visionSuite)
        defer { visionDefaults.removePersistentDomain(forName: visionSuite) }
        let settings = VisionAnswerSettings(defaults: visionDefaults)
        settings.enabled = true
        settings.server = "http://127.0.0.1:\(server.port)"
        settings.model = "local"
        let image = try makeTinyPNG()
        let treeURL = try writeSparseTree()
        let suite = NSTemporaryDirectory() + "skyfall.vision.session.\(UUID().uuidString)"
        let logDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-vision-session-log-\(UUID().uuidString)")
        let harness = VisionSessionHarness(
            model: answeringModel(), adapter: .configured, image: image,
            treeURL: treeURL, defaultsSuite: suite, logDir: logDir,
            visionDefaults: visionDefaults
        )
        defer {
            harness.cleanup()
            try? FileManager.default.removeItem(at: image)
            try? FileManager.default.removeItem(at: logDir)
        }

        harness.driver.submitRequest("What is on this page?")
        try await harness.collector.waitUntil(timeout: 15) { $0.lastResponse() != nil }
        let first = try #require(harness.collector.all.lastProposedAction())
        #expect(first.kind == .answer)
        #expect(first.text == "cached answer")
        #expect(server.hits == 1)

        let beforeSecond = harness.collector.all.count
        harness.driver.submitRequest("What is on this page?")
        try await harness.collector.waitUntil(timeout: 15) {
            Array($0.dropFirst(beforeSecond)).lastResponse() != nil
        }
        #expect(harness.collector.all.lastProposedAction()?.text == "cached answer")
        #expect(server.hits == 1)

        harness.driver.reloadVisionAdapter()
        let beforeThird = harness.collector.all.count
        harness.driver.submitRequest("What is on this page?")
        try await harness.collector.waitUntil(timeout: 15) {
            Array($0.dropFirst(beforeThird)).lastResponse() != nil
        }
        let third = Array(harness.collector.all.dropFirst(beforeThird))
        let thirdAction = try #require(third.lastProposedAction())
        #expect(thirdAction.kind == .answer)
        #expect(thirdAction.text == "cached answer")
        #expect(server.hits == 2)
        #expect(harness.poster.events.isEmpty)
    }

    // MARK: GUI configured-session defaults

    @Test("GUI configured session ignores legacy defaults without explicit Enable")
    func guiConfiguredSessionIgnoresLegacyDefaultsWithoutEnable() async throws {
        let server = try LoopbackVisionTestServer(replyText: "legacy adapter answer")
        defer { server.stop() }
        let visionSuite = NSTemporaryDirectory() + "skyfall.vision.defaults.\(UUID().uuidString)"
        let visionDefaults = try #require(UserDefaults(suiteName: visionSuite))
        visionDefaults.removePersistentDomain(forName: visionSuite)
        defer { visionDefaults.removePersistentDomain(forName: visionSuite) }
        visionDefaults.set("http://127.0.0.1:\(server.port)", forKey: VisionAnswerSettings.serverKey)
        visionDefaults.set("local", forKey: VisionAnswerSettings.modelKey)
        let model = answeringModel()
        let image = try makeTinyPNG()
        let treeURL = try writeSparseTree()
        let suite = NSTemporaryDirectory() + "skyfall.vision.session.\(UUID().uuidString)"
        let logDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-vision-session-log-\(UUID().uuidString)")
        let harness = VisionSessionHarness(
            model: model, adapter: .configured, image: image,
            treeURL: treeURL, defaultsSuite: suite, logDir: logDir,
            visionDefaults: visionDefaults
        )
        defer {
            harness.cleanup()
            try? FileManager.default.removeItem(at: image)
            try? FileManager.default.removeItem(at: logDir)
        }

        harness.driver.submitRequest("What is on this page?")
        try await harness.collector.waitUntil(timeout: 15) { $0.lastResponse() != nil }
        let proposed = try #require(harness.collector.all.lastProposedAction())
        #expect(proposed.kind == .answer)
        #expect(proposed.text == "built-in model answer")
        #expect(harness.collector.all.lastResponse() == .completed)
        #expect(server.hits == 0)
        #expect(harness.poster.events.isEmpty)
    }

    @Test("GUI configured session ignores legacy live defaults without explicit Enable or recipient")
    func guiConfiguredSessionIgnoresLegacyLiveDefaults() async throws {
        let server = try LoopbackVisionTestServer(replyText: "legacy live adapter answer")
        defer { server.stop() }
        let visionSuite = NSTemporaryDirectory() + "skyfall.vision.defaults.\(UUID().uuidString)"
        let visionDefaults = try #require(UserDefaults(suiteName: visionSuite))
        visionDefaults.removePersistentDomain(forName: visionSuite)
        defer { visionDefaults.removePersistentDomain(forName: visionSuite) }
        visionDefaults.set("http://127.0.0.1:\(server.port)", forKey: VisionAnswerSettings.serverKey)
        visionDefaults.set("local", forKey: VisionAnswerSettings.modelKey)
        visionDefaults.set(true, forKey: VisionAnswerSettings.allowLiveScreenKey)
        let model = answeringModel()
        let image = try makeTinyPNG()
        let treeURL = try writeSparseTree()
        let suite = NSTemporaryDirectory() + "skyfall.vision.session.\(UUID().uuidString)"
        let logDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-vision-session-log-\(UUID().uuidString)")
        let harness = VisionSessionHarness(
            model: model, adapter: .configured, image: image,
            treeURL: treeURL, defaultsSuite: suite, logDir: logDir,
            visionDefaults: visionDefaults
        )
        defer {
            harness.cleanup()
            try? FileManager.default.removeItem(at: image)
            try? FileManager.default.removeItem(at: logDir)
        }

        harness.driver.submitRequest("What is on this page?")
        try await harness.collector.waitUntil(timeout: 15) { $0.lastResponse() != nil }
        let proposed = try #require(harness.collector.all.lastProposedAction())
        #expect(proposed.kind == .answer)
        #expect(proposed.text == "built-in model answer")
        #expect(harness.collector.all.lastResponse() == .completed)
        #expect(server.hits == 0)
        #expect(harness.poster.events.isEmpty)
    }

    @Test("GUI configured session rejects a missing live recipient even when enabled")
    func guiConfiguredSessionRejectsMissingRecipientLive() async throws {
        let server = try LoopbackVisionTestServer(replyText: "explicit adapter answer")
        defer { server.stop() }
        let visionSuite = NSTemporaryDirectory() + "skyfall.vision.defaults.\(UUID().uuidString)"
        let visionDefaults = try #require(UserDefaults(suiteName: visionSuite))
        visionDefaults.removePersistentDomain(forName: visionSuite)
        defer { visionDefaults.removePersistentDomain(forName: visionSuite) }
        let settings = VisionAnswerSettings(defaults: visionDefaults)
        settings.enabled = true
        settings.server = "http://127.0.0.1:\(server.port)"
        settings.model = "local"
        visionDefaults.set(true, forKey: VisionAnswerSettings.allowLiveScreenKey)
        #expect(visionDefaults.object(forKey: VisionAnswerSettings.allowLiveRecipientKey) == nil)
        let model = answeringModel()
        let image = try makeTinyPNG()
        let treeURL = try writeSparseTree()
        let suite = NSTemporaryDirectory() + "skyfall.vision.session.\(UUID().uuidString)"
        let logDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-vision-session-log-\(UUID().uuidString)")
        let harness = VisionSessionHarness(
            model: model, adapter: .configured, image: image,
            treeURL: treeURL, defaultsSuite: suite, logDir: logDir,
            visionDefaults: visionDefaults
        )
        defer {
            harness.cleanup()
            try? FileManager.default.removeItem(at: image)
            try? FileManager.default.removeItem(at: logDir)
        }

        // Preflight the explicit-only adapter so the live check cannot fall
        // through to a real capture if the configured answerer is missing.
        harness.driver.submitRequest("What is on this page?")
        try await harness.collector.waitUntil(timeout: 15) { $0.lastResponse() != nil }
        let first = try #require(harness.collector.all.lastProposedAction())
        #expect(first.kind == .answer)
        #expect(first.text == "explicit adapter answer")
        guard first.kind == .answer, first.text == "explicit adapter answer" else {
            Issue.record("expected configured explicit-only adapter before the live check")
            return
        }
        #expect(server.hits == 1)

        let before = harness.collector.all.count
        harness.driver.visionImageOverride = nil
        harness.driver.submitRequest("What is on this page?")
        try await harness.collector.waitUntil(timeout: 15) {
            Array($0.dropFirst(before)).lastResponse() != nil
        }
        let second = Array(harness.collector.all.dropFirst(before))
        let proposed = try #require(second.lastProposedAction())
        #expect(proposed.kind == .decline)
        #expect(proposed.text?.contains("Live screen sharing") == true)
        #expect(second.lastResponse() == .completed)
        #expect(server.hits == 1)
        #expect(harness.poster.events.isEmpty)
    }

    @Test("GUI configured session keeps live capture for a matching recorded recipient")
    func guiConfiguredSessionAllowsMatchingRecipientLive() async throws {
        let server = try LoopbackVisionTestServer(replyText: "explicit adapter answer")
        defer { server.stop() }
        let visionSuite = NSTemporaryDirectory() + "skyfall.vision.defaults.\(UUID().uuidString)"
        let visionDefaults = try #require(UserDefaults(suiteName: visionSuite))
        visionDefaults.removePersistentDomain(forName: visionSuite)
        defer { visionDefaults.removePersistentDomain(forName: visionSuite) }
        let settings = VisionAnswerSettings(defaults: visionDefaults)
        settings.enabled = true
        settings.server = "http://127.0.0.1:\(server.port)"
        settings.model = "local"
        settings.allowLiveScreen = true
        #expect(settings.allowLiveScreen)
        #expect(visionDefaults.object(forKey: VisionAnswerSettings.allowLiveRecipientKey) != nil)
        let model = answeringModel()
        let image = try makeTinyPNG()
        let treeURL = try writeSparseTree()
        let suite = NSTemporaryDirectory() + "skyfall.vision.session.\(UUID().uuidString)"
        let logDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-vision-session-log-\(UUID().uuidString)")
        let harness = VisionSessionHarness(
            model: model, adapter: .configured, image: image,
            treeURL: treeURL, defaultsSuite: suite, logDir: logDir,
            visionDefaults: visionDefaults
        )
        defer {
            harness.cleanup()
            try? FileManager.default.removeItem(at: image)
            try? FileManager.default.removeItem(at: logDir)
        }

        harness.driver.submitRequest("What is on this page?")
        try await harness.collector.waitUntil(timeout: 15) { $0.lastResponse() != nil }
        let first = try #require(harness.collector.all.lastProposedAction())
        #expect(first.kind == .answer)
        #expect(first.text == "explicit adapter answer")
        guard first.kind == .answer, first.text == "explicit adapter answer" else {
            Issue.record("expected configured adapter before the live check")
            return
        }
        #expect(server.hits == 1)

        let before = harness.collector.all.count
        harness.driver.visionImageOverride = nil
        harness.driver.submitRequest("What is on this page?")
        try await harness.collector.waitUntil(timeout: 15) {
            Array($0.dropFirst(before)).lastResponse() != nil
        }
        let second = Array(harness.collector.all.dropFirst(before))
        let proposed = try #require(second.lastProposedAction())
        #expect(proposed.kind == .decline)
        #expect(proposed.text?.contains("couldn't verify a live target") == true)
        #expect(second.lastResponse() == .completed)
        #expect(server.hits == 1)
        #expect(harness.poster.events.isEmpty)
    }

    @Test("Observing an out-of-view recipient mismatch in a configured session does not revive live consent")
    func configuredSessionRecipientMismatchDoesNotRevive() throws {
        let visionSuite = NSTemporaryDirectory() + "skyfall.vision.defaults.\(UUID().uuidString)"
        let visionDefaults = try #require(UserDefaults(suiteName: visionSuite))
        visionDefaults.removePersistentDomain(forName: visionSuite)
        defer { visionDefaults.removePersistentDomain(forName: visionSuite) }
        let settings = VisionAnswerSettings(defaults: visionDefaults)
        settings.enabled = true
        settings.server = "http://127.0.0.1:8080"
        settings.model = "local"
        settings.allowLiveScreen = true
        #expect(settings.allowLiveScreen)
        let treeURL = try writeSparseTree()
        let suite = NSTemporaryDirectory() + "skyfall.vision.session.\(UUID().uuidString)"
        let logDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("skyfall-vision-session-log-\(UUID().uuidString)")
        let harness = VisionSessionHarness(
            model: answeringModel(), adapter: .configured, image: nil,
            treeURL: treeURL, defaultsSuite: suite, logDir: logDir,
            visionDefaults: visionDefaults
        )
        defer {
            harness.cleanup()
            try? FileManager.default.removeItem(at: logDir)
        }

        visionDefaults.set("http://127.0.0.1:9090", forKey: VisionAnswerSettings.serverKey)
        harness.driver.reloadVisionAdapter()
        #expect(!settings.allowLiveScreen)
        #expect(settings.status(environment: [:]) == .readyExplicitOnly(model: "local"))

        visionDefaults.set("http://127.0.0.1:8080", forKey: VisionAnswerSettings.serverKey)
        #expect(!settings.allowLiveScreen)
        #expect(settings.status(environment: [:]) == .readyExplicitOnly(model: "local"))
        harness.driver.reloadVisionAdapter()
        #expect(!settings.allowLiveScreen)
        #expect(settings.status(environment: [:]) == .readyExplicitOnly(model: "local"))
    }
}
