import AppKit
import Foundation
import SkyfallCore
import SkyfallVoice
import Testing
@testable import SkyfallSession

struct DictationTests {
    @Test("A held key in a silent room is nothing said")
    func silence() {
        #expect(!DictationAudio.hasSound([]))
        #expect(!DictationAudio.hasSound([Float](repeating: 0.0004, count: 32_000)))
        #expect(DictationAudio.hasSound([Float](repeating: 0, count: 32_000) + [Float](repeating: 0.02, count: 1600)))
    }

    @Test("A long recording is cut where it is quiet, and nothing is lost")
    func pieces() {
        let short = [Float](repeating: 0.1, count: 16_000)
        #expect(DictationAudio.pieces(short) == [short])
        // Two pauses: at 20 s, and at 41 s.
        var long = (0..<(50 * 16_000)).map { Float($0 % 7) / 100 + 0.02 }
        for pause in [20, 41] { for i in pause * 16_000..<pause * 16_000 + 8000 { long[i] = 0 } }
        let pieces = DictationAudio.pieces(long)
        #expect(pieces.flatMap { $0 } == long)
        #expect(pieces.count == 3)
        #expect((320_000...328_000).contains(pieces[0].count))
        #expect((656_000...664_000).contains(pieces[0].count + pieces[1].count))
    }

    @Test("The words get the space they need, and never a line break")
    func spaces() {
        #expect(BeforeCursor.nothing.fit(" See you at noon. ") == "See you at noon.")
        #expect(BeforeCursor.text(".").fit("See you.") == " See you.")
        #expect(BeforeCursor.text(" ").fit("See you.") == "See you.")
        #expect(BeforeCursor.text("\n").fit("See you.") == "See you.")
        #expect(BeforeCursor.text("(").fit("see you") == "see you")
        #expect(BeforeCursor.unknown.fit("one\ntwo\r\n") == "one two ")

        #expect(BeforeCursor.password.fit("open sesame") == "open sesame")
        #expect(BeforeCursor.unknown.fit(" \n") == "")
    }

    @Test("Chinese and Japanese get no spaces, Korean does")
    func noSpaces() {
        #expect(BeforeCursor.text("好").fit("世界") == "世界")
        #expect(BeforeCursor.text("。").fit("你好") == "你好")
        #expect(BeforeCursor.text("，").fit("Anna") == "Anna")
        #expect(BeforeCursor.unknown.fit("你好。") == "你好。")
        #expect(BeforeCursor.unknown.fit("こんにちは") == "こんにちは")
        #expect(BeforeCursor.text("요").fit("네") == " 네")
        #expect(BeforeCursor.nothing.fit("I use 微信 daily") == "I use 微信 daily")
        #expect(DictationSpaces.join(["", "你好。", "世界"]) == "你好。世界")
        #expect(DictationSpaces.join(["Hello", "", "there."]) == "Hello there.")
        #expect(DictationSpaces.join(["안녕", "하세요"]) == "안녕 하세요")
    }

    @Test("Paragraphs are not pasted where every line would run", arguments: [
        ("Terminal", "com.apple.Terminal", false), ("iTerm2", "com.googlecode.iterm2", false),
        ("Code", "com.microsoft.VSCode", false), ("Notes", "com.apple.Notes", true),
    ])
    func terminal(name: String, id: String, pastes: Bool) {
        #expect(DictationPaste.isNeeded(for: "ls\nrm x", name: name, bundleId: id) == pastes)
        #expect(!DictationPaste.isNeeded(for: "ls", name: name, bundleId: id))
        #expect(BeforeCursor.unknown.fit("ls\nrm x") == "ls rm x ")
    }

    @Test("A voice after the words were written down, but not the noise of the room")
    func goesOn() {
        func goesOn(_ levels: [Float], after count: Int) -> Bool {
            let window = DictationAudio.rate / 10
            return DictationAudio.goesOn(after: count * window, in: levels.flatMap { [Float](repeating: $0, count: window) })
        }
        let pause = [Float](repeating: 0.004, count: 15)
        #expect(goesOn([0.1, 0.1] + pause + [0.004, 0.1, 0.1], after: 17))
        #expect(!goesOn([0.1, 0.1] + pause + [0.004, 0.005, 0.004], after: 17))
        #expect(!goesOn([0.1, 0.1] + pause, after: 17))
        #expect(!DictationAudio.goesOn(after: .max, in: [Float](repeating: 0.1, count: 3200)))
    }

    @MainActor @Test("Paragraphs are pasted, and the person's clipboard comes back")
    func paste() async throws {
        let board = NSPasteboard(name: .init("skyfall-test-\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setString("mine", forType: .string)
        var pasted: String?
        DictationPaste.paste("Hi Sam,\n\nThanks.", to: board) {
            #expect($0 == KeyCombo(modifiers: ["command"], key: "v"))
            pasted = board.string(forType: .string)
        }
        #expect(pasted == "Hi Sam,\n\nThanks.")
        for _ in 0..<100 where board.string(forType: .string) != "mine" { try await Task.sleep(for: .milliseconds(50)) }
        #expect(board.string(forType: .string) == "mine")
    }

    /// `SKYFALL_TEST_DICTATION_CLIPS`: a folder of recordings with their text;
    /// `SKYFALL_TEST_DICTATION_ENGINE`: which engine writes them down.
    @MainActor @Test("A real engine writes recordings down, also joined to a long one",
        .enabled(if: ProcessInfo.processInfo.environment["SKYFALL_TEST_DICTATION_CLIPS"] != nil))
    func realEngine() async throws {
        let environment = ProcessInfo.processInfo.environment
        let kind = try #require(VoiceEngineKind(rawValue: environment["SKYFALL_TEST_DICTATION_ENGINE"] ?? "peelListen"))
        let session = UnifiedVoiceSession(kind: kind)
        defer { session.stop() }
        try await session.start(modelsRoot: SkyfallCore.modelRoot())
        let folder = URL(fileURLWithPath: try #require(environment["SKYFALL_TEST_DICTATION_CLIPS"]))
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "wav" }.sorted { $0.path < $1.path }
        var right = 0, all: [Float] = [], times: [Double] = []
        for file in files {
            let samples = try WavFile.readMono16k(file).samples
            if all.count < 60 * 16_000 { all += samples + [Float](repeating: 0, count: 6400) }
            let said = try String(contentsOf: file.deletingPathExtension().appendingPathExtension("txt"), encoding: .utf8)
            let start = Date()
            let heard = try await session.transcribe(samples)
            times.append(Date().timeIntervalSince(start) * 1000)
            if normalizeText(heard) == normalizeText(said) { right += 1 }
        }
        print("dictation \(kind.rawValue): \(right) of \(files.count) exactly right, median \(Int(times.sorted()[times.count / 2])) ms")
        let start = Date()
        var long: [String] = []
        for piece in DictationAudio.pieces(all) { long.append(try await session.transcribe(piece)) }
        print("dictation long: \(all.count / 16_000) s in \(Int(Date().timeIntervalSince(start) * 1000)) ms: \(long.joined(separator: " | "))")
    }
}

struct DictationCleanupSettingTests {
    private func cleans(_ values: [String: Any]) throws -> Bool {
        let suite = "skyfall.cleaner.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        for (key, value) in values { defaults.set(value, forKey: key) }
        return VoiceSettings(defaults: defaults).cleansDictation
    }

    @Test("Cleanup is on unless the person turns it off")
    func choice() throws {
        #expect(try cleans([:]))
        #expect(try cleans([VoiceSettings.dictationCleanupKey: true]))
        #expect(try cleans([VoiceSettings.dictationCleanupKey: false]) == false)
    }
}

struct LiveDictationTests {
    private let second = [Float](repeating: 0.1, count: DictationAudio.rate)

    @Test func showsTheWordsAndWaitsForMore() async throws {
        var live = LiveDictation()
        #expect(try await live.words(in: second) { _ in "hello" } == "hello")
        #expect(try await live.words(in: second) { _ in "hello" } == nil)
        #expect(try await live.words(in: second + second) { _ in "hello there" } == "hello there")
    }

    @Test func silenceShowsNothing() async throws {
        var live = LiveDictation()
        #expect(try await live.words(in: [Float](repeating: 0, count: DictationAudio.rate)) { _ in "thank you" } == nil)
    }

    @Test("A long dictation is not written down from the start every time")
    func settles() async throws {
        var live = LiveDictation(longest: 2 * DictationAudio.rate)
        let sound = second + second + second
        var asked: [Int] = []
        let words = try await live.words(in: sound) { asked.append($0.count); return "part\(asked.count)" }
        #expect(words == "part1 part2")
        #expect(live.start == asked[0] && asked.reduce(0, +) == sound.count)
        let start = live.start
        asked = []
        let more = try await live.words(in: Array((sound + second).dropFirst(start))) { asked.append($0.count); return "end" }
        #expect(more?.hasPrefix("part1 ") == true)
        #expect(asked.reduce(0, +) == sound.count + second.count - start)
    }

    @Test func theBarShowsThemOnlyWhileDictating() {
        var snapshot = SessionSnapshot()
        snapshot.apply(.dictated("late"))
        #expect(snapshot.dictating == nil && !snapshot.isAttending(wakes: false))
        snapshot.apply(.dictating(.tap))
        // Also with the microphone off, and however long it takes.
        #expect(snapshot.isAttending(wakes: true, now: Date().addingTimeInterval(60)))
        snapshot.apply(.dictated("hello there"))
        #expect(snapshot.dictating == "hello there")
        snapshot.apply(.dictating(nil))
        #expect(!snapshot.isAttending(wakes: false))
    }
}

struct DictationCommandTests {
    @Test("What starts a dictation, and the words after it", arguments: [
        ("Dictate.", ""), ("Hey Skyfall, dictate.", ""), ("Skyfall dictate", ""), ("Please start dictating", ""), ("Start dictation.", ""),
        ("Take a dictation", ""), ("Dictation.", ""), ("Hey Skyfall, dictate, Dear Anna, thank you.", "Dear Anna, thank you."),
        ("dictate hello there", "Hello there"),
    ])
    func starts(text: String, words: String) { #expect(DictationCommand.words(in: text) == words) }

    @Test("Other requests stay requests", arguments: [
        "Open the dictation settings", "Dictation settings", "Stop dictating", "Dictator movie", "Open Safari", "Hey Skyfall", "",
    ])
    func others(text: String) { #expect(DictationCommand.words(in: text) == nil) }

    @Test func endsWhenTold() {
        #expect(DictationCommand.withoutEnd("See you at two. Stop dictating.") == "See you at two")
        #expect(DictationCommand.withoutEnd("Stop dictation") == "")
        #expect(DictationCommand.withoutEnd("See you at two. Hey Skyfall, stop dictating.") == "See you at two")
        #expect(DictationCommand.withoutEnd("I had to stop dictating because it rained") == nil)
    }

    @Test("A pause is as long as chosen, without the voice or without new words")
    func pause() {
        func steps(_ heard: [(String?, Double)], after words: String = "") -> [DictationPause.Step] {
            var pause = DictationPause(after: words, nowMs: 0)
            return heard.map { pause.step($0.0, nowMs: $0.1) }
        }
        // At 8500 only the punctuation changed, so nobody spoke.
        #expect(steps([
            (nil, 6000), (nil, 7400), ("See you", 7600), ("See you.", 8500), ("See you at two.", 8700), (nil, 9400), (nil, 9600), (nil, 10200),
        ]) == [.talking, .ending, .talking, .ending, .talking, .talking, .ending, .over])
        #expect(steps([(nil, 8000)]) == [.over])
        // All of it was said along with "dictate".
        #expect(steps([(nil, 1500)], after: "Dear Anna, thank you.") == [.over])
        #expect(steps([("Fine, stop dictating.", 0)]) == [.over])
        // The last word is understood before it is over. Noise alone does not go on for ever.
        func spoken(_ wait: DictationWait, _ looks: [(quietMs: Double?, nowMs: Double)]) -> [DictationPause.Step] {
            var pause = DictationPause(after: "See you", wait: wait, nowMs: 0)
            return looks.map { pause.step(nil, quietMs: $0.quietMs, nowMs: $0.nowMs) }
        }
        #expect(spoken(.short, [(0, 400), (400, 1300), (500, 1400)]) == [.talking, .talking, .over])
        #expect(spoken(.short, [(0, 1000), (0, 2400), (0, 2500)]) == [.talking, .talking, .over])
        #expect(spoken(.short, [(nil, 900), (nil, 1000)]) == [.talking, .over])
        #expect(spoken(.normal, [(700, 1000), (800, 1100), (1500, 1800)]) == [.talking, .ending, .over])
        #expect(spoken(.long, [(1500, 1800), (2300, 2600), (3000, 3300)]) == [.talking, .ending, .over])
        // Words that come late do not make it longer.
        var late = DictationPause(wait: .short, nowMs: 0)
        #expect(late.step("See you", quietMs: 300, nowMs: 2000) == .talking)
        #expect(late.step("See you at two", quietMs: 500, nowMs: 2200) == .over)
    }

    @Test("How long the voice has stopped, over the noise of the room")
    func quiet() {
        func quiet(_ levels: [Float]) -> Double? {
            DictationAudio.quietMs(levels.flatMap { [Float](repeating: $0, count: DictationAudio.rate / 10) })
        }
        #expect(quiet([0.1, 0.1, 0.004, 0.004, 0.004]) == 300)
        #expect(quiet([0.1, 0.004, 0.004, 0.05]) == 0)
        #expect(quiet([0.02, 0.02, 0.02, 0.02]) == nil)
        #expect(quiet([0.0001, 0.001, 0.0001]) == nil)
        #expect(quiet([]) == nil)
        // As long as the longest pause.
        #expect(quiet([0.1] + [Float](repeating: 0.004, count: 30)) == DictationWait.long.ms)
    }

    @Test func wordsSaidWithTheCommandComeFirst() async throws {
        var live = LiveDictation(after: "Dear Anna,")
        #expect(try await live.words(in: [Float](repeating: 0.1, count: DictationAudio.rate)) { _ in "thank you." } == "Dear Anna, thank you.")
    }
}

struct DictationWordsTests {
    @Test("Own spellings, whole words only, in any capitals")
    func fixes() {
        let words = DictationWords([
            .init(heard: "angus hardy, Angus  Hardier", write: "Angus Hardier"), .init(heard: "anna", write: "Hanna"),
            .init(heard: "hanna", write: "Wrong"), .init(write: "GitHub"), .init(heard: "nothing"), .init(heard: "c plus plus", write: "C++"),
        ])
        #expect(words.fix("Ask angus hardy and anna's sister. Annabel too.") == "Ask Angus Hardier and Hanna's sister. Annabel too.")
        #expect(words.fix("github has c plus plus, nothing else.") == "GitHub has C++, nothing else.")
        #expect(DictationWords().fix("As it was.") == "As it was.")
        #expect(DictationWords([.init(heard: "\u{5929}\u{7A7A}", write: "Skyfall")]).fix("\u{7528}\u{5929}\u{7A7A}\u{5427}") == "\u{7528}Skyfall\u{5427}")
    }

    @Test func saved() throws {
        let name = "skyfall.words.\(UUID())", defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let words = DictationWords([.init(heard: "a", write: "b")])
        words.save(in: defaults)
        #expect(DictationWords.saved(in: defaults) == words)
    }

    @Test("Without the model only the sounds go", arguments: [
        ("Um, I think, uh, we can go.", "I think we can go."), ("It is, um, late.", "It is late."), ("Her umbrella, hmm.", "Her umbrella"),
        ("um", "um"), ("Er kommt um acht.", "Er kommt um acht."), ("We meet at, no, actually, on Friday.", "We meet at, no, actually, on Friday."),
    ])
    func sounds(said: String, kept: String) { #expect(ModelCleanup.withoutSounds(said) == kept) }
}
