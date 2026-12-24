import Foundation
import Testing

@testable import SkyfallCore

@Suite
struct MlxBridgeModelTests {
    @Test(arguments: [
        "http://127.0.0.1:8765",
        "http://localhost:8765",
        "http://[::1]:8765",
        "https://127.0.0.1:8765",
    ])
    func acceptsLoopbackHttpUrls(_ urlString: String) throws {
        let model = try MlxBridgeModel(urlString: urlString)
        #expect(model.name == "mlx-rsi-fused")
        #expect(model.loadMs == 0.0)
        #expect(model.recordedCallCount == 0)
    }

    @Test(arguments: [
        "http://example.com",
        "http://127.0.0.1.evil.com",
        "http://0.0.0.0:8765",
        "http://user:pass@localhost:8765",
        "file://localhost/etc/passwd",
        "ftp://localhost:21",
        "",
    ])
    func rejectsNonLoopbackOrNonHttpUrls(_ urlString: String) {
        #expect(throws: SkyfallError.self) {
            _ = try MlxBridgeModel(urlString: urlString)
        }
    }

    @Test
    func redirectBlockerRejectsHttpRedirects() {
        let blocker = LoopbackRedirectBlocker()
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }

        let originURL = URL(string: "http://127.0.0.1:8765/health")!
        let redirectURL = URL(string: "https://example.com/steal")!
        let task = session.dataTask(with: originURL)
        let response = HTTPURLResponse(
            url: originURL,
            statusCode: 302,
            httpVersion: nil,
            headerFields: ["Location": redirectURL.absoluteString]
        )!

        var redirectedRequest: URLRequest? = URLRequest(url: redirectURL)
        var called = false
        blocker.urlSession(
            session,
            task: task,
            willPerformHTTPRedirection: response,
            newRequest: URLRequest(url: redirectURL)
        ) { request in
            redirectedRequest = request
            called = true
        }

        #expect(called)
        #expect(redirectedRequest == nil)
    }
}
