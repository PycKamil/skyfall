import Foundation
import SkyfallSession
import Testing
@testable import SkyfallApp

@MainActor @Suite struct VoiceHealthTests {
    @Test("Each recognizer needs all its own files, even beside another complete model")
    func offlineModels() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let voice = root.appendingPathComponent("voice")
        let manager = FileManager.default
        defer { try? manager.removeItem(at: root) }
        let parakeet = voice.appendingPathComponent("sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8")
        let paraformer = voice.appendingPathComponent("sherpa-onnx-paraformer-zh-int8-2025-10-07")
        let senseVoice = voice.appendingPathComponent("sherpa-onnx-sense-voice-zh-en-ja-ko-yue-int8-2024-07-17")
        func missing(_ engine: VoiceEngineKind) -> [String] {
            VoiceHealth.missingVoiceParts(modelsRoot: root, engine: engine)
        }
        #expect(missing(.appleSpeechAnalyzer).isEmpty)
        #expect(missing(.paraformer).contains("voice detector"))
        #expect(missing(.senseVoice).contains("voice detector"))
        let lib = voice.appendingPathComponent("sherpa-onnx/test/lib")
        try manager.createDirectory(at: lib, withIntermediateDirectories: true)
        try Data([1]).write(to: lib.appendingPathComponent("libsherpa-onnx-c-api.dylib"))
        try Data([1]).write(to: voice.appendingPathComponent("silero_vad_v5.onnx"))
        for directory in [parakeet, paraformer, senseVoice] {
            try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        try Data([1]).write(to: parakeet.appendingPathComponent("encoder.int8.onnx"))
        try Data([1]).write(to: paraformer.appendingPathComponent("model.int8.onnx"))
        try Data([1]).write(to: senseVoice.appendingPathComponent("tokens.txt"))
        #expect(parakeetDirectory(modelsRoot: root) == nil)
        #expect(paraformerDirectory(modelsRoot: root) == nil)
        #expect(senseVoiceDirectory(modelsRoot: root) == nil)
        #expect(missing(.parakeet) == ["Parakeet speech model"])
        #expect(missing(.paraformer) == ["Paraformer zh-en speech model"])
        #expect(missing(.senseVoice) == ["SenseVoice Small speech model"])
        try Data([1]).write(to: paraformer.appendingPathComponent("tokens.txt"))
        #expect(paraformerDirectory(modelsRoot: root)?.path == paraformer.path)
        #expect(missing(.paraformer).isEmpty)
        #expect(senseVoiceDirectory(modelsRoot: root) == nil)
        try Data([1]).write(to: senseVoice.appendingPathComponent("model.int8.onnx"))
        #expect(senseVoiceDirectory(modelsRoot: root)?.path == senseVoice.path)
        #expect(missing(.senseVoice).isEmpty)
        #expect(parakeetDirectory(modelsRoot: root) == nil)
        for name in ["decoder.int8.onnx", "joiner.int8.onnx", "tokens.txt"] {
            #expect(parakeetDirectory(modelsRoot: root) == nil)
            try Data([1]).write(to: parakeet.appendingPathComponent(name))
        }
        #expect(parakeetDirectory(modelsRoot: root)?.path == parakeet.path)
        #expect(missing(.parakeet).isEmpty)
        try manager.removeItem(at: paraformer.appendingPathComponent("tokens.txt"))
        #expect(missing(.paraformer) == ["Paraformer zh-en speech model"])
        #expect(missing(.senseVoice).isEmpty)
        let legacy = voice.appendingPathComponent("legacy-parakeet")
        try manager.moveItem(at: parakeet, to: legacy)
        let found = try #require(parakeetDirectory(modelsRoot: root))
        #expect(found.resolvingSymlinksInPath().path == legacy.resolvingSymlinksInPath().path)
        #expect(missing(.parakeet).isEmpty)
    }

    @Test("Only the selected model is named and only missing files are cleared")
    func localizedVoiceFailures() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let health = VoiceHealth(l10n: .chinese)
        let display = SessionDisplay(.chinese)
        for (engine, name) in [(VoiceEngineKind.paraformer, "Paraformer zh-en"), (.senseVoice, "SenseVoice Small")] {
            var snapshot = SessionSnapshot()
            let missing = SessionEvent.voiceFailed("voice stack unavailable")
            snapshot.apply(missing)
            #expect(display.status(snapshot) == "语音组件不可用")
            health.process(missing, snapshot: &snapshot, modelsRoot: root, engine: engine)
            #expect(snapshot.statusText?.contains(name + " 语音模型") == true)
            #expect(snapshot.statusText?.contains("Parakeet") == false)
            VoiceHealth.clearMissing(&snapshot)
            #expect(snapshot.statusText == nil && !snapshot.isVoiceMissingError)

            let failed = SessionEvent.voiceFailed("Speech recognition failed to start (dlopen)")
            snapshot.apply(failed)
            health.process(failed, snapshot: &snapshot, modelsRoot: root, engine: engine)
            VoiceHealth.clearMissing(&snapshot)
            #expect(snapshot.statusIsError && !snapshot.isVoiceMissingError)
            #expect(display.status(snapshot) == "语音识别启动失败，dlopen")
        }
    }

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
