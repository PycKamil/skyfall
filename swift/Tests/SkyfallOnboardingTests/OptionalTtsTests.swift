import Foundation
import SkyfallOnboarding
import XCTest

@MainActor
final class OptionalTtsTests: XCTestCase {
    func testOptionalPackageNeverJoinsSetup() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent("config/models.lock"), encoding: .utf8)
        let original = try ModelsLock.parse(text.components(separatedBy: "[tts]")[0])
        let lock = try ModelsLock.parse(text)
        XCTAssertTrue(original.tts.isEmpty)
        XCTAssertEqual(original.model, lock.model)
        XCTAssertEqual(original.voice, lock.voice)
        XCTAssertEqual(lock.voice.map(\.id), ["sherpa-onnx-runtime", "parakeet-tdt-0.6b-v3-int8", "silero-vad-v5"])
        XCTAssertEqual(lock.tts.count, 1)
        let tts = try XCTUnwrap(lock.tts.first)
        XCTAssertEqual(tts.id, "kokoro-multi-lang-v1_1")
        XCTAssertEqual(tts.dest, "voice")
        XCTAssertEqual(tts.archive, "kokoro-multi-lang-v1_1.tar.bz2")
        XCTAssertEqual(tts.url, "https://github.com/PycKamil/skyfall-models/releases/download/speech-1/kokoro-multi-lang-v1_1.tar.bz2")
        XCTAssertEqual(tts.bytes, 364_855_331)
        XCTAssertEqual(tts.sha256, "b78e1ac42b852e839cceaafbe88f66806bf5860992d1d7b9a3f2ad1198427aed")
        XCTAssertEqual(tts.license, "Apache-2.0")
        XCTAssertEqual(tts.licenseURL, "https://huggingface.co/hexgrad/Kokoro-82M-v1.1-zh")
        XCTAssertFalse(tts.gated)

        let suite = NSTemporaryDirectory() + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        // Setup should see the bundled version, independent of any older
        // language model installed on the developer's Mac.
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let models = home.appendingPathComponent("models")
        try FileManager.default.createDirectory(at: models, withIntermediateDirectories: true)
        let previous = ProcessInfo.processInfo.environment["SKYFALL_MODEL_PATH"]
        setenv("SKYFALL_MODEL_PATH", models.path, 1)
        defer {
            if let previous { setenv("SKYFALL_MODEL_PATH", previous, 1) }
            else { unsetenv("SKYFALL_MODEL_PATH") }
            try? FileManager.default.removeItem(at: home)
        }
        let controller = try OnboardingController(state: OnboardingState(defaults: defaults), lock: lock)
        XCTAssertEqual(controller.packages.map(\.kind), [.language, .voice, .qwen3ASR, .peelListen, .tts])
        XCTAssertEqual(controller.packages.last?.artifacts, lock.tts)
        XCTAssertEqual(controller.artifacts(includeVoice: true), lock.model + lock.voice)
        XCTAssertEqual(controller.artifacts(includeVoice: true, engine: .qwen3ASR), lock.model + lock.qwen3ASRStack)
        XCTAssertEqual(lock.voiceRuntime.count, 2)
        XCTAssertEqual(controller.artifacts(includeVoice: true, engine: .ultra), lock.model + lock.voiceRuntime)
        XCTAssertEqual(controller.artifacts(includeVoice: true, engine: .peelListen), lock.model + lock.peelListenStack)
        XCTAssertEqual(controller.artifacts(includeVoice: false), lock.model)
        XCTAssertEqual(controller.artifacts(includeVoice: true, engine: .appleSpeechAnalyzer), lock.model)
    }
}
