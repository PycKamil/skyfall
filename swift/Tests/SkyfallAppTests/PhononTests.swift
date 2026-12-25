import Foundation
import Testing
@testable import SkyfallApp

struct PhononTests {
    @Test func localRequestAndAudioContract() throws {
        let request = try PhononSynthesis.request("Open Notes.")
        let url = try #require(request.url)
        #expect(url.host == "127.0.0.1")
        #expect(url.port == 8084)
        #expect(request.httpMethod == "POST")
        let json = try JSONSerialization.jsonObject(with: #require(request.httpBody)) as? [String: Any]
        #expect(json?["input"] as? String == "Open Notes.")
        #expect(json?["allow_fallback"] as? Bool == false)
        func response(_ status: Int, _ rate: String) throws -> HTTPURLResponse {
            try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: [
                "Content-Type": "audio/pcm", "X-Engine": "phonon", "X-Sample-Rate": rate,
                "X-Audio-Format": "pcm_s16le;channels=1"
            ]))
        }
        #expect(try PhononSynthesis.sampleRate(response(200, "24000")) == 24000)
        #expect(throws: (any Error).self) { try PhononSynthesis.sampleRate(response(302, "24000")) }
        #expect(throws: (any Error).self) { try PhononSynthesis.sampleRate(response(200, "0")) }
    }

    private func byteCount(_ length: String?, rate: Int32 = 24000) throws -> Int {
        var headers = ["Content-Type": "audio/pcm"]
        headers["Content-Length"] = length
        let url = try #require(PhononSynthesis.request("Open Notes.").url)
        let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: headers))
        return try PhononSynthesis.byteCount(response, rate: rate)
    }

    private func stream(_ bytes: [UInt8]) -> AsyncStream<UInt8> {
        AsyncStream { continuation in
            for byte in bytes { continuation.yield(byte) }
            continuation.finish()
        }
    }

    @Test func acceptsLengthsUpToTwoMinutes() throws {
        #expect(try byteCount("2") == 2)
        #expect(try byteCount("5760000") == 5_760_000)
        #expect(try byteCount("1920000", rate: 8000) == 1_920_000)
        // The cap follows the response's own rate.
        #expect(try byteCount("1920002") == 1_920_002)
        #expect(throws: (any Error).self) { try byteCount("1920002", rate: 8000) }
    }

    @Test(arguments: [nil, "", "0", "-2", "+4", "3", "4.0", "4, 4", "abc", "5760002", "99999999999999999999"])
    func rejectsBadLengths(_ length: String?) {
        #expect(throws: (any Error).self) { try byteCount(length) }
    }

    @Test func decodesLittleEndianSamples() async throws {
        let samples = try await PhononSynthesis.decode(stream([0x00, 0x80, 0x00, 0x40]), byteCount: 4)
        #expect(samples == [-1, 0.5])
    }

    @Test(arguments: [0, 2, 3, 5, 6])
    func rejectsBodiesThatMissTheirLength(_ size: Int) async {
        await #expect(throws: (any Error).self) {
            try await PhononSynthesis.decode(stream(Array(repeating: 0, count: size)), byteCount: 4)
        }
    }

    @Test func boundedChunkedAudio() async throws {
        let samples = try await PhononSynthesis.decode(stream([0, 64]), byteCount: 4, chunked: true)
        #expect(samples == [0.5])
        for size in [0, 1, 3, 5, 6] {
            await #expect(throws: (any Error).self) {
                try await PhononSynthesis.decode(stream(Array(repeating: 0, count: size)), byteCount: 4, chunked: true)
            }
        }
    }

    @Test func cancellationStopsAnOpenStream() async {
        let (bytes, continuation) = AsyncStream<UInt8>.makeStream()
        continuation.yield(0)
        let task = Task { try await PhononSynthesis.decode(bytes, byteCount: 4) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        continuation.finish()
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["SKYFALL_TEST_PHONON"] == "1"))
    func localService() async throws {
        let audio = try await PhononSynthesis().generate("Open Notes.", speakerId: 0, speed: 1)
        #expect(audio.samples.count > Int(audio.sampleRate) / 10)
        #expect(audio.samples.contains { abs($0) > 0.01 })
    }
}
