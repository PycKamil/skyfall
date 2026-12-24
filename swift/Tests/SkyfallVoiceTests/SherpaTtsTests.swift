import Foundation
import Testing
@testable import SkyfallVoice

@Suite struct SherpaTtsTests {
    @Test func requiredFiles() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent("voice/kokoro-multi-lang-v1_1", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let files = ["model.onnx", "voices.bin", "tokens.txt", "lexicon-zh.txt", "lexicon-us-en.txt"]
        for name in files {
            #expect(kokoroDirectory(modelsRoot: root) == nil)
            try Data([1]).write(to: directory.appendingPathComponent(name))
        }
        #expect(kokoroDirectory(modelsRoot: root)?.path == directory.path)
        for name in files {
            let file = directory.appendingPathComponent(name)
            try FileManager.default.removeItem(at: file)
            #expect(kokoroDirectory(modelsRoot: root) == nil)
            try Data().write(to: file)
            #expect(kokoroDirectory(modelsRoot: root) == nil)
            try Data([1]).write(to: file)
        }
    }

    @Test func sentences() {
        #expect(splitForSpeech(" \n  \r\n ") == [])
        #expect(splitForSpeech("你好。可以吗？“好了！”\n下一行") == ["你好。", "可以吗？", "“好了！”", "下一行"])
        #expect(splitForSpeech("Dr. Lee paid $3.14. Done?!\nNext.") == ["Dr. Lee paid $3.14.", "Done?!", "Next."])
        #expect(splitForSpeech("Try e.g. U.S. English. 然后用 v2.0.4。OK!") ==
                ["Try e.g. U.S. English.", "然后用 v2.0.4。", "OK!"])
    }

    @Test func englishCoverage() {
        let words: Set<String> = ["opened", "safari", "hi", "i'm", "skyfall", "done"]
        for text in ["Opened Safari.", "Hi, I'm Skyfall.", "Hi, I’m SKYFALL.", "你好，我是 Skyfall。",
                     "Done — opened Safari!", "123.45 — 你好！", "…"] {
            #expect(uncoveredKokoroEnglishWords(in: text, lexicon: words).isEmpty)
        }
        for text in ["Opened Figma", "已打开 Figma。", "Done — opened FIGMA"] {
            #expect(uncoveredKokoroEnglishWords(in: text, lexicon: words) == ["figma"])
        }
        #expect(uncoveredKokoroEnglishWords(in: "AppXYZ42 — Foo’s", lexicon: words) == ["appxyz", "foo's"])
    }

    @Test func supplementalLexiconIsScopedToModelLifetime() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let source = "SAFARI\ts a\n   Hi h i\n\nI'm a\n"
        try source.write(to: file, atomically: true, encoding: .utf8)
        let supplement: URL
        do {
            let lexicon = try KokoroLexicon(englishFile: file)
            supplement = lexicon.supplement
            #expect(!supplement.path.contains(","))
            #expect(lexicon.english == ["safari", "hi", "i'm", "opened", "skyfall"])
            try withExtendedLifetime(lexicon) {
                let text = try String(contentsOf: supplement, encoding: .utf8)
                #expect(text == "skyfall s k ˈ I f ˌ ɔ l\nopened ˈ O p ᵊ n d\n")
            }
        }
        #expect(!FileManager.default.fileExists(atPath: supplement.path))
        #expect(try String(contentsOf: file, encoding: .utf8) == source)
    }

    @Test func missingModel() async {
        let engine = SherpaTtsEngine(modelsRoot: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        await #expect(throws: SkyfallVoiceError.self) {
            _ = try await engine.generate("Hello.", speakerId: 3, speed: 1)
        }
        await #expect(throws: SkyfallVoiceError.self) {
            _ = try await engine.generateCustom("Good day.", referenceAudio: nil, speed: 1)
        }
    }

    @Test func pocketTtsRequiredFilesAndReferenceAudio() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent("voice/\(pocketTtsModelID)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let files = [
            "lm_flow.int8.onnx", "lm_main.int8.onnx", "encoder.onnx", "decoder.int8.onnx",
            "text_conditioner.onnx", "vocab.json", "token_scores.json",
        ]
        for name in files {
            #expect(pocketTtsDirectory(modelsRoot: root) == nil)
            try Data([1]).write(to: directory.appendingPathComponent(name))
        }
        #expect(pocketTtsDirectory(modelsRoot: root)?.path == directory.path)

        let wavURL = root.appendingPathComponent("butler.wav")
        let samples = [Float](repeating: 0.25, count: 24_000 * 3)
        try WavFile(sampleRate: 24_000, samples: samples).write(to: wavURL)
        let loaded = try loadReferenceAudio(from: wavURL, maxSeconds: 1.0)
        #expect(loaded.sampleRate == 24_000)
        #expect(loaded.samples.count == 24_000)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["SKYFALL_TEST_KOKORO_ROOT"] != nil))
    func bilingualModel() async throws {
        let root = try #require(ProcessInfo.processInfo.environment["SKYFALL_TEST_KOKORO_ROOT"])
        let engine = SherpaTtsEngine(modelsRoot: URL(fileURLWithPath: root))
        for (id, text) in [
            (3, "你好，今天是星期五。"), (0, "Hello, how are you?"), (102, "打开 Safari。"),
            (0, "Hi, I'm Skyfall."), (3, "你好，我是 Skyfall。"), (3, "Opened Safari."),
        ] {
            let audio = try await engine.generate(text, speakerId: Int32(id), speed: 0.95)
            #expect(audio.sampleRate == 24_000)
            #expect(audio.samples.count > 2_400)
            #expect(audio.samples.allSatisfy { $0.isFinite })
            #expect(audio.samples.contains { abs($0) > 0.01 })
        }
        for text in ["Opened Figma", "已打开 Figma。"] {
            do {
                _ = try await engine.generate(text, speakerId: 3, speed: 1)
                Issue.record("Uncovered word reached the synthesizer")
            } catch let error as SkyfallVoiceError {
                #expect(error.description.contains("missing from the Kokoro lexicon"))
            }
        }
        await #expect(throws: SkyfallVoiceError.self) {
            _ = try await engine.generate("Hello.", speakerId: 103, speed: 1)
        }
    }
}
