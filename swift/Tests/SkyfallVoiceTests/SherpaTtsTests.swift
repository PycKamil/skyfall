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

    private static let lexicon = """
        safari s ə f ˈ ɑ ɹ i
        hi h ˈ I
        email ˈ i m ˌ A l
        invoice ˈ ɪ n v Y s
        box b ˈ ɑ k s
        want w ˈ ɑ n t
        walk w ˈ ɔ k
        reply ɹ ə p l ˈ I
        drop d ɹ ˈ ɑ p
        git ɡ ˈ ɪ t
        hub h ˈ ʌ b
        link l ˈ ɪ ŋ k
        in ɪ n
        p p ˈ i
        d d ˈ i
        f ˈ ɛ f
        """

    @Test("A word that is not in the lexicon is said from what is", arguments: [
        ("emails", "ˈ i m ˌ A l z"), ("Anna's", "ˈ æ n ə z"), ("invoices", "ˈ ɪ n v Y s ᵻ z"), ("boxes", "b ˈ ɑ k s ᵻ z"),
        ("wanted", "w ˈ ɑ n t ᵻ d"), ("walked", "w ˈ ɔ k t"), ("replies", "ɹ ə p l ˈ I z"), ("walking", "w ˈ ɔ k ɪ ŋ"),
        ("dropped", "d ɹ ˈ ɑ p t"), ("GitHub", "ɡ ˈ ɪ t h ˌ ʌ b"), ("github", "ɡ ˈ ɪ t h ˌ ʌ b"),
        ("LinkedIn", "l ˈ ɪ ŋ k t ɪ n"), ("Dropbox", "d ɹ ˈ ɑ p b ˌ ɑ k s"),
        ("PDF", "p ˌ i d ˌ i ˈ ɛ f"), ("PDFs", "p ˌ i d ˌ i ˈ ɛ f s"),
    ])
    func derived(word: String, sounds: String) {
        #expect(KokoroWords(lexicon: Self.lexicon).sounds(of: word).joined(separator: " ") == sounds)
    }

    @Test("Every word gets a pronunciation Kokoro has the signs for")
    func neverSilent() {
        let words = KokoroWords(lexicon: Self.lexicon)
        let signs = Set("ʤIOWYAbdfhijklmnpstuvwzɑæɔəɛɜɡɪŋɹɾʃʌʒʧθᵊᵻðʊˈˌ".map { Substring(String($0)) })
        for word in ["Kowalski", "Zabka", "Bzzt", "x", "Nguyen", "Szczecin", "rhythm", "AppXYZ", "o'clock", "qwertyuiop", "e"] {
            let sounds = words.sounds(of: word)
            #expect(!sounds.isEmpty && signs.isSuperset(of: sounds), "\(word): \(sounds)")
        }
    }

    @Test func marksAreTakenOff() {
        #expect(KokoroWords.plain("Żabka, Kraków i Łódź — café, Straße") == "Zabka, Krakow i Lodz — cafe, Strasse")
        #expect(KokoroWords.plain("你好，I’m Skyfall。") == "你好，I'm Skyfall。")
    }

    @Test func supplementalLexiconIsScopedToModelLifetime() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try Self.lexicon.write(to: file, atomically: true, encoding: .utf8)
        let supplement: URL
        do {
            let lexicon = try KokoroLexicon(englishFile: file)
            supplement = lexicon.supplement
            func lines() throws -> Set<Substring> { Set(try String(contentsOf: supplement, encoding: .utf8).split(separator: "\n")) }
            #expect(!supplement.path.contains(","))
            #expect(try lines().isSuperset(of: ["skyfall s k ˈ I f ˌ ɔ l", "emails ˈ i m ˌ A l z"]))
            #expect(try !lines().contains { $0.hasPrefix("safari ") })
            #expect(try !lexicon.learn("Hi, emails. 你好"))
            #expect(try lexicon.learn("Opened GitHub"))
            #expect(try !lexicon.learn("github"))
            #expect(try lines().contains("github ɡ ˈ ɪ t h ˌ ʌ b"))
            #expect(try FileManager.default.attributesOfItem(atPath: supplement.path)[.posixPermissions] as? Int == 0o600)
        }
        #expect(!FileManager.default.fileExists(atPath: supplement.path))
        #expect(try String(contentsOf: file, encoding: .utf8) == Self.lexicon)
    }

    @Test func missingModel() async {
        let engine = SherpaTtsEngine(modelsRoot: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        await #expect(throws: SkyfallVoiceError.self) {
            _ = try await engine.generate("Hello.", speakerId: 3, speed: 1)
        }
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
        for text in ["Opened Figma", "已打开 Figma。", "Your emails and reminders: GitHub, Żabka."] {
            #expect(try await engine.generate(text, speakerId: 3, speed: 1).samples.count > 2_400)
        }
        await #expect(throws: SkyfallVoiceError.self) {
            _ = try await engine.generate("Hello.", speakerId: 103, speed: 1)
        }
    }
}
