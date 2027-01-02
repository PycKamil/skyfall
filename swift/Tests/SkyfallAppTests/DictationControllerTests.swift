import AppKit
import SkyfallSession
import Testing
@testable import SkyfallApp

struct DictationKeyTests {
    private let down = NSEvent.ModifierFlags(rawValue: NSEvent.ModifierFlags.option.rawValue | 0x40)
    /// The left Option key.
    private let left = NSEvent.ModifierFlags(rawValue: NSEvent.ModifierFlags.option.rawValue | 0x20)

    @Test func holdAndLetGo() {
        var watcher = DictationKeyWatcher(.modifier(.rightOption))
        #expect(watcher.note(isKeyDown: false, keyCode: 61, flags: down) == .pressed)
        #expect(watcher.note(isKeyDown: false, keyCode: 61, flags: []) == .released)
        #expect(watcher.note(isKeyDown: false, keyCode: 61, flags: []) == nil)
    }

    @Test("The key on the other side is another key")
    func otherSide() {
        var watcher = DictationKeyWatcher(.modifier(.rightOption))
        #expect(watcher.note(isKeyDown: false, keyCode: 58, flags: left) == nil)
        #expect(watcher.note(isKeyDown: false, keyCode: 58, flags: []) == nil)
    }

    @Test("A shortcut or a special character is typing, not dictating")
    func shortcut() {
        var watcher = DictationKeyWatcher(.modifier(.rightOption))
        #expect(watcher.note(isKeyDown: false, keyCode: 61, flags: down) == .pressed)
        #expect(watcher.note(isKeyDown: true, keyCode: 14, flags: down) == .cancelled)
        #expect(watcher.note(isKeyDown: false, keyCode: 61, flags: []) == nil)
        // Another modifier first: ⌘ and then the key.
        #expect(watcher.note(isKeyDown: false, keyCode: 61, flags: down.union(.command)) == nil)
    }

    @Test("A click with the key held is a shortcut too, any other click is nothing")
    func click() {
        var watcher = DictationKeyWatcher(.modifier(.rightOption))
        #expect(watcher.noteClick() == nil)
        #expect(watcher.note(isKeyDown: false, keyCode: 61, flags: down) == .pressed)
        #expect(watcher.noteClick() == .cancelled)
        #expect(watcher.note(isKeyDown: false, keyCode: 61, flags: []) == nil)
        #expect(watcher.noteClick() == nil)
    }

    @Test("Every modifier can be the key, each side on its own")
    func everyModifier() {
        #expect(Set(DictationModifier.allCases.map(\.keyCode)).count == DictationModifier.allCases.count)
        var watcher = DictationKeyWatcher(.modifier(.leftOption))
        #expect(watcher.note(isKeyDown: false, keyCode: 58, flags: left) == .pressed)
        #expect(watcher.note(isKeyDown: false, keyCode: 58, flags: []) == .released)
    }

    @Test("What is saved comes back, also from before there was a choice of any key")
    func saved() throws {
        let f13 = try #require(DictationKey.shortcut(keyCode: 105, flags: .function, characters: nil))
        let d = try #require(DictationKey.shortcut(keyCode: 2, flags: [.control, .option], characters: "d"))
        for key in [.off, .modifier(.rightShift), f13, d] as [DictationKey] { #expect(DictationKey(rawValue: key.rawValue) == key) }
        #expect(DictationKey(rawValue: "rightOption") == .modifier(.rightOption))
        #expect(DictationKey(rawValue: "nonsense") == nil)
        #expect(f13.title(l10n: .english) == "F13" && d.title(l10n: .english) == "\u{2303}\u{2325}D")
    }

    @Test("Copy, quit and letters stay what they are")
    func refused() {
        #expect(DictationKey.shortcut(keyCode: 8, flags: .command, characters: "c") == nil)
        #expect(DictationKey.shortcut(keyCode: 8, flags: .control, characters: "c") == nil)
        #expect(DictationKey.shortcut(keyCode: 0, flags: [], characters: "a") == nil)
        #expect(DictationKey.shortcut(keyCode: 0, flags: .shift, characters: "a") == nil)
    }

    @Test("A modifier is recorded when it comes up alone, else it began a shortcut")
    func recording() {
        var it = DictationKeyRecording(allowsModifier: true)
        #expect(it.note(isKeyDown: false, keyCode: 61, flags: down) == nil)
        #expect(it.note(isKeyDown: false, keyCode: 61, flags: []) == .recorded(.modifier(.rightOption)))
        #expect(it.note(isKeyDown: false, keyCode: 61, flags: down) == nil)
        #expect(it.note(isKeyDown: true, keyCode: 8, flags: down, characters: "c") == .refused)
        #expect(it.note(isKeyDown: false, keyCode: 61, flags: []) == nil)
        #expect(it.note(isKeyDown: true, keyCode: 53, flags: []) == .cancelled)
        var other = DictationKeyRecording(allowsModifier: false)
        #expect(other.note(isKeyDown: false, keyCode: 61, flags: down) == nil)
        #expect(other.note(isKeyDown: false, keyCode: 61, flags: []) == .refused)
    }

    @Test func offHearsNothing() {
        var watcher = DictationKeyWatcher(.off)
        #expect(watcher.note(isKeyDown: false, keyCode: 61, flags: down) == nil)
    }
}

@MainActor struct DictationControllerTests {
    private func controller(_ log: Log, hears text: String = "Hello") -> DictationController {
        let it = DictationController(shortest: .milliseconds(20), longest: .seconds(5))
        it.begin = { way, words in log.lines.append(way == .hold ? "begin" : "begin \(way) \(words)") }
        it.cancel = { log.lines.append("cancel") }
        it.end = { log.lines.append("end"); return DictatedText(words: text) }
        it.type = { log.lines.append("type \($0.words)") }
        it.onProblem = { log.lines.append("problem \($0)") }
        return it
    }

    @MainActor final class Log { var lines: [String] = [] }

    @Test func typesWhatWasSaid() async throws {
        let log = Log(), it = controller(log)
        it.note(.pressed)
        try await Task.sleep(for: .milliseconds(40))
        it.note(.released)
        await it.writing?.value
        #expect(log.lines == ["begin", "end", "type Hello"])
        #expect(it.phase == .idle)
    }

    @Test("A slip of the finger and another key type nothing")
    func givesUp() async throws {
        let log = Log(), it = controller(log)
        it.note(.pressed)
        it.note(.released)
        it.note(.pressed)
        try await Task.sleep(for: .milliseconds(40))
        it.note(.cancelled)
        it.note(.released)
        #expect(log.lines == ["begin", "cancel", "begin", "cancel"])
        #expect(it.phase == .idle)
    }

    @Test("Esc also stops the writing, another key does not", arguments: [true, false])
    func whileWriting(esc: Bool) async throws {
        let log = Log(), it = controller(log)
        it.end = {
            // A model does not notice that it was cancelled.
            await Task.detached { try? await Task.sleep(for: .milliseconds(50)) }.value
            return DictatedText(words: "old words")
        }
        it.note(.pressed)
        try await Task.sleep(for: .milliseconds(40))
        it.note(.released)
        let old = try #require(it.writing)
        if esc { #expect(it.giveUp()) } else { it.note(.pressed); it.note(.cancelled) }
        if esc { it.start(.tap) }
        await old.value
        #expect(log.lines == (esc ? ["begin", "cancel", "begin tap "] : ["begin", "type old words"]))
        #expect(it.phase == (esc ? .recording : .idle))
        it.giveUp()
    }

    @Test func saysWhenNothingWasHeard() async throws {
        let log = Log(), it = controller(log, hears: "")
        it.note(.pressed)
        try await Task.sleep(for: .milliseconds(40))
        it.note(.released)
        await it.writing?.value
        #expect(log.lines == ["begin", "end", "problem I didn\u{2019}t hear any words."])
    }

    @Test func saysWhyItCannotStart() async throws {
        let log = Log(), it = controller(log)
        it.begin = { _, _ in throw DictationError.busy }
        it.note(.pressed)
        #expect(it.phase == .idle)
        for _ in 0..<200 where log.lines.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(log.lines == ["problem \(DictationError.busy)"])
    }

    @Test("A stuck key ends by itself, and the words are kept")
    func stuckKey() async throws {
        let log = Log()
        let it = DictationController(shortest: .milliseconds(10), longest: .milliseconds(30))
        it.end = { DictatedText(words: "Hello") }
        it.type = { log.lines.append($0.words) }
        it.note(.pressed)
        for _ in 0..<100 where log.lines.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(log.lines == ["Hello"])
    }

    @Test("A tap goes on without the key, other keys do not end it, and the next tap does")
    func tap() async throws {
        let log = Log(), it = controller(log)
        it.allowsTap = { true }
        it.note(.pressed)
        it.note(.released)
        #expect(it.phase == .recording && it.way == .tap)
        // An accent typed with the same key.
        it.note(.pressed)
        it.note(.cancelled)
        it.note(.released)
        #expect(it.phase == .recording)
        it.note(.pressed)
        #expect(it.phase == .recording)
        it.note(.released)
        await it.writing?.value
        #expect(log.lines == ["begin", "end", "type Hello"])
    }

    @Test("Said instead of a key: a pause or a tap ends it, Esc types nothing")
    func voice() async throws {
        let log = Log(), it = controller(log)
        it.start(.voice, after: "Dear Anna")
        it.finish()
        await it.writing?.value
        it.start(.voice)
        #expect(it.giveUp())
        #expect(!it.giveUp())
        #expect(log.lines == ["begin voice Dear Anna", "end", "type Hello", "begin voice ", "cancel"])
    }

    @Test func remembersTheLastTen() {
        var recent = RecentDictations()
        for number in 1...12 { recent.add("\(number)") }
        recent.add("5")
        #expect(recent.last == "5" && recent.texts.count == 10 && recent.texts.filter { $0 == "5" }.count == 1)
        recent.clear()
        #expect(recent.last == nil)
    }
}
