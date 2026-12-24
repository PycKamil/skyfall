import Foundation
import Testing
import SkyfallCore
@testable import SkyfallSession

// ---------------------------------------------------------------------------
// Voice pipeline — WAV replay through UnifiedVoiceSession for both engines.
// ---------------------------------------------------------------------------

// The voice models and Apple's speech assets are not in the repository, so a
// clean machine such as a CI runner skips these instead of failing.
private let hasParakeet = FileManager.default.fileExists(
    atPath: SkyfallCore.repoRoot().appendingPathComponent("models/voice/sherpa-onnx").path
)
private let onCI = ProcessInfo.processInfo.environment["CI"] != nil

@Suite struct VoicePipelineTests {
    private var repoRoot: URL { SkyfallCore.repoRoot() }
    private var fixtureWav: URL {
        repoRoot.appendingPathComponent("bench/voice/echo-reply.wav")
    }
    private var modelsRoot: URL {
        repoRoot.appendingPathComponent("models")
    }

    @Test("Only missing offline assets trigger the install prompt", arguments: [
        VoiceEngineKind.parakeet, .paraformer, .senseVoice,
    ])
    func voiceLoadFailures(_ kind: VoiceEngineKind) async {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let driver = RealSession(micEnabled: false, modelsRoot: root, voiceEngine: kind)
        let session = await UnifiedVoiceSession(kind: kind)
        var snapshot = SessionSnapshot()
        do {
            try await session.start(modelsRoot: root)
            Issue.record("An empty model root must fail")
        } catch {
            let message = driver.voiceLoadError(error)
            if kind == .parakeet {
                #expect(message == "voice stack unavailable (sherpa-onnx dylib, Parakeet model or Silero VAD missing)")
            } else {
                #expect(message == "voice stack unavailable")
            }
            snapshot.apply(.voiceFailed(message))
            #expect(snapshot.isVoiceMissingError && snapshot.errorIsAboutVoice)
        }
        await session.stop()
        snapshot.apply(.voiceFailed(driver.voiceLoadError(UnifiedVoiceSessionError.notStarted)))
        #expect(snapshot.statusIsError && snapshot.errorIsAboutVoice)
        #expect(!snapshot.isVoiceMissingError)
    }

    @Test(
        "Parakeet replay through the unified voice session returns a transcript",
        .enabled(if: hasParakeet, "needs the voice models in models/voice")
    )
    func parakeetReplay() async throws {
        let driver = RealSession(
            micEnabled: false, modelsRoot: modelsRoot, voiceEngine: .parakeet
        )
        let text = try await driver.voiceCheck(wav: fixtureWav)
        #expect(!text.isEmpty)
    }

    @Test(
        "Apple SpeechAnalyzer replay through the unified voice session returns a transcript",
        .disabled(if: onCI, "CI runners do not have the speech assets")
    )
    func appleReplay() async throws {
        let driver = RealSession(
            micEnabled: false, modelsRoot: modelsRoot, voiceEngine: .appleSpeechAnalyzer
        )
        let text = try await driver.voiceCheck(wav: fixtureWav)
        #expect(!text.isEmpty)
    }
}
