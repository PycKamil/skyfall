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
        XCTAssertEqual(tts.url, "https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/kokoro-multi-lang-v1_1.tar.bz2")
        XCTAssertEqual(tts.bytes, 364_855_331)
        XCTAssertEqual(tts.sha256, "b78e1ac42b852e839cceaafbe88f66806bf5860992d1d7b9a3f2ad1198427aed")
        XCTAssertEqual(tts.license, "Apache-2.0")
        XCTAssertEqual(tts.licenseURL, "https://huggingface.co/hexgrad/Kokoro-82M-v1.1-zh")
        XCTAssertFalse(tts.gated)

        XCTAssertEqual(lock.customVoice.count, 1)
        let custom = try XCTUnwrap(lock.customVoice.first)
        XCTAssertEqual(custom.id, "sherpa-onnx-pocket-tts-int8-2026-01-26")
        XCTAssertEqual(custom.dest, "voice")
        XCTAssertEqual(custom.archive, "sherpa-onnx-pocket-tts-int8-2026-01-26.tar.bz2")
        XCTAssertEqual(custom.bytes, 98_337_865)
        XCTAssertEqual(custom.sha256, "f4da7c7bd465f7b91e89191487fe90504396a51d6f0bcf94d0787633e2657293")
        XCTAssertFalse(custom.gated)

        let suite = NSTemporaryDirectory() + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let controller = try OnboardingController(state: OnboardingState(defaults: defaults), lock: lock)
        XCTAssertEqual(controller.packages.map(\.kind), [.language, .voice, .tts, .customVoice])
        XCTAssertEqual(controller.packages.first { $0.kind == .tts }?.artifacts, lock.tts)
        XCTAssertEqual(controller.packages.first { $0.kind == .customVoice }?.artifacts, lock.customVoice)
        XCTAssertEqual(controller.artifacts(includeVoice: true), lock.model + lock.voice)
        XCTAssertEqual(controller.artifacts(includeVoice: false), lock.model)
        XCTAssertEqual(controller.artifacts(includeVoice: true, engine: .appleSpeechAnalyzer), lock.model)
    }
}
