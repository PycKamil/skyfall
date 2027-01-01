import SkyfallVoice
import Testing
@testable import SkyfallSession

private final class TestDetector: SegmentDetector {
    var audio = [Float]()
    var hasSegment = false
    var isSpeaking: Bool { !audio.isEmpty && !hasSegment }
    func accept(_ samples: [Float]) {
        if samples.first == 0 { hasSegment = !audio.isEmpty }
        else { audio += samples }
    }
    func popSegment() -> (start: Int, samples: [Float])? { flush() }
    func flush() -> (start: Int, samples: [Float])? {
        defer { reset() }
        return audio.isEmpty ? nil : (0, audio)
    }
    func reset() { audio = []; hasSegment = false }
}

@MainActor struct SegmentBoundaryTests {
    @Test func resetDrainsOnlyCurrentAudio() async {
        let session = UnifiedVoiceSession(segmenter: SpeechSegmenter(detector: TestDetector())) { samples in
            samples.first == 2 ? "new" : "stale"
        }
        defer { session.stop() }
        var finals: [String] = []
        session.setHandler { event in
            if case .final(let text, _, _, _) = event { finals.append(text) }
        }
        session.feeder.feed(Array(repeating: 1, count: 9600))
        await session.reset()
        session.feeder.feed(Array(repeating: 2, count: 9600))
        await session.flush()
        #expect(finals == ["new"])
    }

    @Test func oneTapCanEndOneSentenceAndStartAnother() async throws {
        let session = UnifiedVoiceSession(segmenter: SpeechSegmenter(detector: TestDetector())) { samples in
            samples.contains(2) && samples.contains(3) && !samples.contains(1) ? "second" : "first"
        }
        defer { session.stop() }
        var partials: [String] = []
        session.setHandler {
            if case .partial(let text, _, _, _) = $0 { partials.append(text) }
        }
        // One tap carries speech, one silent detector slice, then a new word.
        let first = [Float](repeating: 1, count: 3200)
        let gap = [Float](repeating: 0, count: SpeechSegmenter.sliceSamples)
        session.feeder.feed(first + gap + [Float](repeating: 2, count: 4800))
        session.feeder.feed([Float](repeating: 3, count: 4800))
        await session.feeder.drain()
        for _ in 0..<100 where partials.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(partials == ["second"])
    }

    @Test(arguments: [true, false])
    func latePartialIsDiscarded(explicitFlush: Bool) async throws {
        let began = AsyncStream<Void>.makeStream()
        let release = AsyncStream<Void>.makeStream()
        let session = UnifiedVoiceSession(segmenter: SpeechSegmenter(detector: TestDetector())) { samples in
            if samples.count == 9600 {
                began.continuation.yield(())
                for await _ in release.stream { break }
                return "stale"
            }
            return "complete"
        }
        defer { session.stop() }
        var events: [String] = []
        session.setHandler {
            switch $0 {
            case .partial(let text, _, _, _), .final(let text, _, _, _): events.append(text)
            case .endpoint: events.append("endpoint")
            case .activity, .failed: break
            }
        }
        session.feeder.feed(Array(repeating: 1, count: 9600))
        for await _ in began.stream { break }
        session.feeder.feed(Array(repeating: 1, count: 320))
        if !explicitFlush { session.feeder.feed(Array(repeating: 0, count: 320)) }
        await session.flush()
        release.continuation.finish()
        try await Task.sleep(for: .milliseconds(40))
        #expect(events == ["endpoint", "complete"])
    }
}
