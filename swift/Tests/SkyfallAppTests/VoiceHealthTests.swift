import Foundation
import SkyfallL10n
import SkyfallSession
import Testing
@testable import SkyfallApp

@MainActor @Suite struct VoiceHealthTests {
    @Test("The message about missing models goes once they are installed; other errors stay")
    func clearMissing() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("none-\(UUID().uuidString)")
        var snapshot = SessionSnapshot()
        snapshot.apply(.error("voice stack unavailable"))
        VoiceHealth().process(.error("voice stack unavailable"), snapshot: &snapshot, modelsRoot: root)
        #expect(snapshot.statusText?.contains("not installed") == true)
        VoiceHealth.clearMissing(&snapshot)
        #expect(snapshot.statusText == nil)
        #expect(!snapshot.statusIsError)

        snapshot.apply(.error("microphone failed to start"))
        VoiceHealth.clearMissing(&snapshot)
        #expect(snapshot.statusIsError)
    }

    @Test("Voice that did not start for want of models says which, and that opens the bar")
    func missingModelsOpenTheBar() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("none-\(UUID().uuidString)")
        let failed = SessionEvent.voiceFailed("voice stack unavailable")
        var snapshot = SessionSnapshot()
        snapshot.apply(failed)
        VoiceHealth().process(failed, snapshot: &snapshot, modelsRoot: root)
        #expect(snapshot.statusText?.contains("not installed") == true)
        #expect(snapshot.isAttending(wakes: true))
        VoiceHealth.clearMissing(&snapshot)
        #expect(!snapshot.isAttending(wakes: true))
    }

    @Test("A missing FluidAudio model names the setup command, in every language", arguments: UILanguage.available.map(L10n.init))
    func missingFluidModel(_ l10n: L10n) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("none-\(UUID().uuidString)")
        let failed = SessionEvent.voiceFailed(
            "voice stack unavailable (sherpa-onnx dylib, FluidAudio model or Silero VAD missing)")
        var snapshot = SessionSnapshot()
        snapshot.apply(failed)
        #expect(snapshot.isVoiceMissingError)
        if l10n.language != .english {
            #expect(SessionDisplay(l10n).status(snapshot) != snapshot.statusText)
        }
        VoiceHealth(l10n: l10n, hasFluidModel: { _ in false })
            .process(failed, snapshot: &snapshot, modelsRoot: root, engine: .ultra)
        #expect(snapshot.statusText?.contains("Parakeet Ultra") == true)
        #expect(snapshot.statusText?.contains("skyfall-setup-voice ultra") == true)
        VoiceHealth.clearMissing(&snapshot)
        #expect(snapshot.statusText == nil && !snapshot.statusIsError)
    }

    @Test("A FluidAudio model that does not load keeps its reason until the next try")
    func fluidLoadFailure() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        // Everything is there, so nothing can be called missing.
        for path in ["voice/sherpa-onnx/runtime/lib/libsherpa-onnx-c-api.dylib", "voice/silero_vad_v5.onnx"] {
            let file = root.appendingPathComponent(path)
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data([1]).write(to: file)
        }
        let present: (VoiceEngineKind) -> Bool = { _ in true }
        try #require(VoiceHealth.missingVoiceParts(modelsRoot: root, engine: .redux, hasFluidModel: present).isEmpty)

        let message = "FluidAudio speech model failed to load (cache does not match: /models/redux)"
        let failed = SessionEvent.voiceFailed(message)
        var snapshot = SessionSnapshot()
        snapshot.apply(failed)
        VoiceHealth(hasFluidModel: present).process(failed, snapshot: &snapshot, modelsRoot: root, engine: .redux)
        #expect(snapshot.statusText == message && snapshot.statusIsError)
        for l10n in UILanguage.available.map(L10n.init) where l10n.language != .english {
            let shown = SessionDisplay(l10n).status(snapshot)
            #expect(shown != message && shown?.contains("/models/redux") == true)
        }
        VoiceHealth.clearMissing(&snapshot)
        #expect(snapshot.statusText == nil && !snapshot.statusIsError)
    }

    @Test("A dead microphone is reported after a failed request, once its card has gone")
    func silenceAfterAFailedRequest() {
        let root = FileManager.default.temporaryDirectory
        let health = VoiceHealth()
        var snapshot = SessionSnapshot()
        func hear(at now: Date) {
            snapshot.apply(.inputLevel(0))
            health.process(
                .inputLevel(0), snapshot: &snapshot, modelsRoot: root, engine: .appleSpeechAnalyzer, now: now
            )
        }
        snapshot.apply(.requestStarted(id: "1", text: "Open Mail"))
        snapshot.apply(.error("Failed"))
        snapshot.apply(.responseDone(.failed))
        snapshot.apply(.state(.listening))
        let start = Date()
        hear(at: start)
        hear(at: start.addingTimeInterval(3.5))
        #expect(snapshot.statusText == "Failed")
        hear(at: start.addingTimeInterval(5))
        #expect(snapshot.statusText?.hasPrefix("No sound") == true)
        #expect(snapshot.isAttending(wakes: true))
    }

    @Test("With hold-to-talk a microphone is silent only while the key is down")
    func silenceWithHoldToTalk() {
        let root = FileManager.default.temporaryDirectory
        let health = VoiceHealth()
        var snapshot = SessionSnapshot()
        snapshot.apply(.state(.listening))
        func hear(at now: Date) {
            health.process(
                .inputLevel(0), snapshot: &snapshot, modelsRoot: root, engine: .appleSpeechAnalyzer,
                holdToTalk: true, now: now
            )
        }
        let start = Date()
        hear(at: start)
        hear(at: start.addingTimeInterval(10))
        #expect(!snapshot.statusIsError)
        snapshot.apply(.holdingToTalk(true))
        hear(at: start.addingTimeInterval(11))
        #expect(!snapshot.statusIsError)
        hear(at: start.addingTimeInterval(15))
        #expect(snapshot.statusIsError)
    }
}
