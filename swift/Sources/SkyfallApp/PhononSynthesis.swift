import Foundation
import SkyfallVoice

/// Never follow a redirect carrying reply text off the machine.
private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

actor PhononSynthesis: ReplySynthesis {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:]
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 15
        return URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }()

    static func request(_ text: String) throws -> URLRequest {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:8084/v1/audio/speech/stream")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": "phonon-31m", "input": text, "response_format": "pcm", "allow_fallback": false
        ])
        return request
    }

    static func sampleRate(_ response: URLResponse) throws -> Int32 {
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.mimeType == "audio/pcm",
              http.value(forHTTPHeaderField: "X-Engine") == "phonon",
              http.value(forHTTPHeaderField: "X-Audio-Format") == "pcm_s16le;channels=1",
              let rate = Int32(http.value(forHTTPHeaderField: "X-Sample-Rate") ?? ""),
              (8000...48000).contains(rate) else { throw SkyfallVoiceError("Invalid Phonon response") }
        return rate
    }

    /// The bundled helper always declares its length. Allow 120 seconds of 16-bit mono at most.
    static func byteCount(_ response: URLResponse, rate: Int32) throws -> Int {
        guard let raw = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Length"),
              raw.utf8.allSatisfy({ (48...57).contains($0) }), let count = Int(raw),
              count > 0, count.isMultiple(of: 2), count <= Int(rate) * 2 * 120
        else { throw SkyfallVoiceError("Invalid Phonon PCM length") }
        return count
    }

    /// The bundled helper declares a length. Chunked services use the same cap.
    static func decode<Bytes: AsyncSequence & Sendable>(_ bytes: Bytes, byteCount: Int, chunked: Bool = false) async throws -> [Float]
    where Bytes.Element == UInt8 {
        let count = byteCount / 2
        var samples: [Float] = []
        samples.reserveCapacity(chunked ? min(count, 48000) : count)
        var iterator = bytes.makeAsyncIterator()
        while samples.count < count {
            // Buffered bytes arrive without suspending, so cancellation needs its own check.
            if samples.count.isMultiple(of: 4096) { try Task.checkCancellation() }
            guard let low = try await iterator.next() else {
                try Task.checkCancellation()
                if chunked && !samples.isEmpty { return samples }
                throw SkyfallVoiceError("Truncated Phonon audio")
            }
            guard let high = try await iterator.next() else {
                try Task.checkCancellation() // a cancelled stream can also just end
                throw SkyfallVoiceError("Truncated Phonon audio")
            }
            let value = Int16(bitPattern: UInt16(low) | (UInt16(high) << 8))
            samples.append(Float(value) / 32768)
        }
        let extra = try await iterator.next()
        try Task.checkCancellation()
        guard extra == nil else { throw SkyfallVoiceError("Overlong Phonon audio") }
        return samples
    }

    // The playback queue owns cancellation and schedules one sentence ahead.
    nonisolated func cancelGeneration() {}

    func generate(_ text: String, speakerId: Int32, speed: Float) async throws -> (samples: [Float], sampleRate: Int32) {
        let (bytes, response) = try await Self.session.bytes(for: Self.request(text))
        defer { bytes.task.cancel() } // stop the transfer when the response is rejected
        let rate = try Self.sampleRate(response)
        if let http = response as? HTTPURLResponse,
           http.expectedContentLength == NSURLSessionTransferSizeUnknown,
           http.value(forHTTPHeaderField: "Content-Length") == nil {
            return (try await Self.decode(bytes, byteCount: Int(rate) * 240, chunked: true), rate)
        }
        let byteCount = try Self.byteCount(response, rate: rate)
        return (try await Self.decode(bytes, byteCount: byteCount), rate)
    }
}
