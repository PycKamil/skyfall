import Foundation
import Synchronization
import Testing
@testable import SkyfallSession

@Suite struct ScreenWordsTests {
    private final class Screen: Sendable {
        let state = Mutex((pid: pid_t(1), words: ["Lark Lab"], allowed: true, reads: 0, sent: 0))

        func watcher(delayMs: Double = 20) -> ScreenWords {
            ScreenWords(
                delayMs: delayMs, mayRead: { self.state.withLock { $0.allowed } },
                read: {
                    self.state.withLock {
                        $0.reads += 1
                        return ScreenWords.Found(pid: $0.pid, words: $0.words)
                    }
                },
                changed: { self.state.withLock { $0.sent += 1 } }
            )
        }
    }

    /// Time for something that should not happen.
    private func settle() async throws { try await Task.sleep(for: .milliseconds(150)) }

    /// Wait for something that should. A busy runner can start a read long after its delay.
    private func until(_ done: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(15)
        while !done(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
    }

    @Test("Another app in front is read with nothing said")
    func readsOnAppSwitch() async throws {
        let screen = Screen(), words = screen.watcher()
        words.appActivated(1)
        try await until { screen.state.withLock { $0.sent } > 0 }
        #expect(words.current == ["Lark Lab"])
        #expect(screen.state.withLock { $0.sent } == 1)
    }

    @Test("A burst of changes is read once, and the same words are not sent again")
    func readsOnce() async throws {
        let screen = Screen(), words = screen.watcher(delayMs: 50)
        for _ in 0..<10 { words.refresh() }
        try await until { screen.state.withLock { $0.sent } > 0 }
        try await settle()
        #expect(screen.state.withLock { $0.reads } == 1)
        words.refresh()
        try await until { screen.state.withLock { $0.reads } > 1 }
        try await settle()
        #expect(screen.state.withLock { $0.reads } == 2)
        #expect(screen.state.withLock { $0.sent } == 1)
    }

    @Test("Nothing is read when it may not be, but the old names go")
    func clearsWithoutReading() async throws {
        let screen = Screen(), words = screen.watcher()
        words.note(ScreenWords.Found(pid: 1, words: ["Proteinbase"]))
        screen.state.withLock { $0.allowed = false }
        words.appActivated(2)
        #expect(words.current.isEmpty)
        try await settle()
        #expect(screen.state.withLock { $0.reads } == 0)
        #expect(screen.state.withLock { $0.sent } == 2)
    }

    @Test("What comes late from the app before is dropped")
    func dropsLateWords() {
        let screen = Screen(), words = screen.watcher()
        words.appActivated(2)
        words.note(ScreenWords.Found(pid: 1, words: ["Proteinbase"]))
        #expect(words.current.isEmpty)
        words.note(ScreenWords.Found(pid: 2, words: ["Dia"]))
        #expect(words.current == ["Dia"])
    }
}
