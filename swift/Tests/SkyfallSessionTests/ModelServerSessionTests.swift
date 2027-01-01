import Foundation
import SkyfallCore
@testable import SkyfallSession
import Testing

/// A server that says nothing while `isSilent`, then answers every question with its first choice.
private final class SlowServer: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var state = (isSilent: true, asked: 0)

    static func with<R>(_ body: (inout (isSilent: Bool, asked: Int)) -> R) -> R { lock.withLock { body(&state) } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let isSilent = Self.with { $0.asked += 1; return $0.isSilent }
        guard !isSilent, let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
        else { return }
        let answer = #"{"choices":[{"message":{"content":"c"},"logprobs":{"content":[{"top_logprobs":[{"token":"c","logprob":0},{"token":"A","logprob":0},{"token":"yes","logprob":0}]}]}}]}"#
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(answer.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@Suite(.serialized)
struct ModelServerSessionTests {
    @Test("Stop ends a request that waits for the model server, and the next one does not wait for it")
    func stopFreesTheModel() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SlowServer.self]
        SlowServer.with { $0 = (true, 0) }
        let model = ServerModel(
            server: try ModelServer(address: "http://127.0.0.1:9999", model: "m"),
            builtIn: { throw SkyfallError("not needed") }, session: URLSession(configuration: config)
        )
        let driver = RealSession(
            micEnabled: false, modelsRoot: FileManager.default.temporaryDirectory,
            actionLog: ActionLog(directory: FileManager.default.temporaryDirectory
                .appendingPathComponent("skyfall-session-log-\(UUID().uuidString)"))
        )
        driver.modelOverride = model
        driver.treeFileOverride = repoRoot().appendingPathComponent("bench/everyday/safari_tree.txt")
        let collector = startCollecting(SkyfallSession(driver: driver))

        driver.submitRequest("Open the weather forecast", previewOnly: true)
        try await collector.waitUntil(timeout: 15) { _ in SlowServer.with { $0.asked } == 1 }
        let stopped = ContinuousClock.now
        driver.cancelCurrentRequest()
        try await collector.waitUntil(timeout: 15) { $0.lastResponse() == .cancelled }
        #expect(ContinuousClock.now - stopped < .seconds(5)) // the server's own limit is 60
        #expect(SlowServer.with { $0.asked } == 1)

        SlowServer.with { $0.isSilent = false }
        let before = collector.all.count
        driver.submitRequest("Open the weather forecast", previewOnly: true)
        try await collector.waitUntil(timeout: 15) { Array($0.dropFirst(before)).lastResponse() != nil }
        #expect(Array(collector.all.dropFirst(before)).lastResponse() == .completed)
    }
}
