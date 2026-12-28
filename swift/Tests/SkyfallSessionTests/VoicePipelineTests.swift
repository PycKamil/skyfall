import Foundation
import Testing
import SkyfallCore
import SkyfallVoice
@testable import SkyfallSession

// ---------------------------------------------------------------------------
// Voice pipeline — WAV replay through UnifiedVoiceSession for both engines.
// The clips are made by scripts/make_voice_clips.sh.
// ---------------------------------------------------------------------------

// The voice models and Apple's speech assets are not in the repository, so a
// clean machine such as a CI runner skips these instead of failing.
private let hasParakeet = FileManager.default.fileExists(
    atPath: SkyfallCore.repoRoot().appendingPathComponent("models/voice/sherpa-onnx").path
)
private let hasPeelListen = hasParakeet && peelListenDirectory(
    modelsRoot: SkyfallCore.repoRoot().appendingPathComponent("models")
) != nil
private let onCI = ProcessInfo.processInfo.environment["CI"] != nil

/// What a clip has to be understood as. Not the exact words where others
/// would do the same.
enum HeardAs: Sendable {
    case stop, yes, no
    /// These requests, one by one, in these words.
    case requests([String])

    func matches(_ heard: [String]) -> Bool {
        if case .requests(let wanted) = self {
            return heard.map(normalizeText) == wanted.map(normalizeText)
        }
        guard heard.count == 1, let said = heard.first else { return false }
        let words = RequestGate.tokens(said)
        switch self {
        case .stop: return RequestGate.isStop(said)
        case .no: return RequestGate.isNegative(said)
        case .yes:
            return !words.isEmpty && words.allSatisfy(RequestGate.answerWords.contains)
                && !RequestGate.isNegative(said)
        case .requests: return false
        }
    }
}

private let clips: [(file: String, meaning: HeardAs)] = [
    ("stop", .stop),
    ("yes", .yes),
    ("no", .no),
    ("close-named-window", .requests(["close this activity monitor window"])),
    ("open-and-add", .requests(["open calculator and add two and two"])),
    ("two-requests", .requests(["scroll down", "go back"])),
]

private let reply = """
    Here is the plan. First, we capture a screenshot and build an accessibility tree from the \
    frontmost application. Next, the decision cascade looks for a rule match, and if nothing \
    matches we fall through to the vision model. The proposed action is shown in preview mode, \
    so you can confirm it before anything is injected.
    """

@Suite(.serialized) struct VoicePipelineTests {
    private var voiceDirectory: URL {
        SkyfallCore.repoRoot().appendingPathComponent("bench/voice")
    }

    private func session(_ engine: VoiceEngineKind) -> RealSession {
        RealSession(
            micEnabled: false, modelsRoot: SkyfallCore.repoRoot().appendingPathComponent("models"),
            voiceEngine: engine
        )
    }

    private func checkReply(_ engine: VoiceEngineKind) async throws {
        let text = try await session(engine).voiceCheck(wav: voiceDirectory.appendingPathComponent("echo-reply.wav"))
        #expect(wordErrorRate(reference: reply, hypothesis: text) <= 0.1, "heard: \(text)")
    }

    /// One session for all clips, as in the app: nothing may leak from one
    /// into the next.
    private func checkClips(_ engine: VoiceEngineKind) async throws {
        let driver = session(engine)
        for clip in clips {
            let heard = try await driver.voiceCheckRequests(
                wav: voiceDirectory.appendingPathComponent("clips/\(clip.file).wav")
            )
            #expect(clip.meaning.matches(heard), "\(clip.file), heard: \(heard)")
        }
    }

    /// Three seconds each of silence and of the noise of a room.
    private func checkNoSpeech(_ engine: VoiceEngineKind) async throws {
        let driver = session(engine)
        for (name, level) in [("silence", Float(0)), ("noise", 0.03)] {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("skyfall-\(UUID()).wav")
            defer { try? FileManager.default.removeItem(at: url) }
            try WavFile(sampleRate: 16000, samples: roomNoise(count: 48000, rms: level)).write(to: url)
            let heard = try await driver.voiceCheckRequests(wav: url)
            #expect(heard.isEmpty, "\(name), heard: \(heard)")
        }
    }

    /// Low-pass filtered white noise, the same on every run.
    private func roomNoise(count: Int, rms: Float) -> [Float] {
        var seed: UInt64 = 1
        var level: Float = 0
        let noise = (0..<count).map { _ -> Float in
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            level = 0.97 * level + 0.03 * (Float(seed >> 40) / Float(1 << 23) - 1)
            return level
        }
        let power = (noise.reduce(0) { $0 + $1 * $1 } / Float(count)).squareRoot()
        return noise.map { $0 / power * rms }
    }

    @Test("Parakeet hears a long reply", .enabled(if: hasParakeet, "needs the voice models in models/voice"))
    func parakeetReply() async throws { try await checkReply(.parakeet) }

    @Test("Parakeet understands short requests", .enabled(if: hasParakeet, "needs the voice models in models/voice"))
    func parakeetClips() async throws { try await checkClips(.parakeet) }

    @Test("Parakeet hears nothing in silence and noise", .enabled(if: hasParakeet, "needs the voice models in models/voice"))
    func parakeetNoSpeech() async throws { try await checkNoSpeech(.parakeet) }

    @Test("Peel Listen hears a long reply", .enabled(if: hasPeelListen, "needs the voice models in models/voice"))
    func peelListenReply() async throws { try await checkReply(.peelListen) }

    @Test("Peel Listen understands short requests", .enabled(if: hasPeelListen, "needs the voice models in models/voice"))
    func peelListenClips() async throws { try await checkClips(.peelListen) }

    @Test("Peel Listen hears nothing in silence and noise", .enabled(if: hasPeelListen, "needs the voice models in models/voice"))
    func peelListenNoSpeech() async throws { try await checkNoSpeech(.peelListen) }

    @Test("Apple SpeechAnalyzer hears a long reply", .disabled(if: onCI, "CI runners do not have the speech assets"))
    func appleReply() async throws { try await checkReply(.appleSpeechAnalyzer) }

    @Test("Apple SpeechAnalyzer understands short requests", .disabled(if: onCI, "CI runners do not have the speech assets"))
    func appleClips() async throws { try await checkClips(.appleSpeechAnalyzer) }

    @Test("Apple SpeechAnalyzer hears nothing in silence and noise", .disabled(if: onCI, "CI runners do not have the speech assets"))
    func appleNoSpeech() async throws { try await checkNoSpeech(.appleSpeechAnalyzer) }
}
