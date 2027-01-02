import Foundation
import SkyfallSession

/// Hold, talk, let go. Or tap, talk, tap. Or say it, talk, pause. No AppKit and
/// no microphone here: `DictationHost` wires both.
///
///   idle --press--> recording --let go, tap or pause--> writing --> idle
///                       +-- another key while held, Esc, or let go at once --> idle
@MainActor
final class DictationController {
    enum Phase { case idle, recording, writing }

    /// `words` were said along with "dictate".
    var begin: (_ way: DictationWay, _ words: String) throws -> Void = { _, _ in }
    var end: () async throws -> DictatedText = { DictatedText(words: "") }
    var cancel: () -> Void = {}
    var type: (DictatedText) throws -> Void = { _ in }
    var onPhase: (Phase) -> Void = { _ in }
    var onProblem: (String) -> Void = { _ in }
    /// A short press goes on without the key.
    var allowsTap: () -> Bool = { false }

    /// Shorter is a slip of the finger, or a tap.
    private let shortest: Duration
    private let longest: Duration
    private(set) var phase = Phase.idle
    private(set) var way = DictationWay.hold
    /// The key went down while recording without it: let go, that is the end.
    private var tapsAgain = false
    private var began = ContinuousClock.now
    private var timer: Task<Void, Never>?
    private(set) var writing: Task<Void, Never>?

    init(shortest: Duration = .milliseconds(300), longest: Duration = .seconds(300)) {
        self.shortest = shortest
        self.longest = longest
    }

    func note(_ edge: DictationKeyWatcher.Edge) {
        switch edge {
        case .pressed:
            if phase == .recording { tapsAgain = way != .hold } else { start(.hold) }
        case .released: release()
        case .cancelled:
            tapsAgain = false
            if way == .hold { giveUpRecording() }
        }
    }

    /// With `.tap` and `.voice` nobody holds a key.
    func start(_ way: DictationWay, after words: String = "") {
        guard phase == .idle else { return }
        began = .now
        phase = .recording
        self.way = way
        tapsAgain = false
        do { try begin(way, words) } catch {
            phase = .idle
            guard way == .hold else { return onProblem("\(error)") }
            // Not for a slip: the key may be on its way to a shortcut.
            timer = after(shortest) { $0.onProblem("\(error)") }
            return
        }
        guard way == .hold else { return show() }
        timer = after(shortest) { $0.show() }
    }

    private func show() {
        onPhase(.recording)
        // A stuck key must not record for ever. What was said is kept.
        timer = after(longest) { $0.finish() }
    }

    private func release() {
        guard phase == .recording else { timer?.cancel(); return }
        if tapsAgain { return finish() }
        guard way == .hold else { return }
        if began.duration(to: .now) >= shortest {
            finish()
        } else if allowsTap() {
            way = .tap
        } else {
            giveUp()
        }
    }

    /// Type what was said until now.
    func finish() {
        guard phase == .recording else { return }
        timer?.cancel()
        phase = .writing
        onPhase(.writing)
        writing = Task {
            do {
                let text = try await end()
                // Given up: the phase may belong to the next one already.
                if Task.isCancelled { return }
                if text.words.isEmpty { onProblem("\(DictationError.noWords)") } else { try type(text) }
            } catch {
                if Task.isCancelled { return }
                onProblem("\(error)")
            }
            phase = .idle
            onPhase(.idle)
        }
    }

    /// For another key: words that are already being written are still wanted.
    func giveUpRecording() {
        if phase == .recording { giveUp() }
    }

    /// Type nothing, also when the words are being written. False when there
    /// was nothing to give up.
    @discardableResult
    func giveUp() -> Bool {
        timer?.cancel()
        guard phase != .idle else { return false }
        writing?.cancel()
        cancel()
        phase = .idle
        onPhase(.idle)
        return true
    }

    private func after(_ time: Duration, _ body: @escaping @MainActor (DictationController) -> Void) -> Task<Void, Never> {
        timer?.cancel()
        return Task { [weak self] in
            try? await Task.sleep(for: time)
            guard !Task.isCancelled, let self else { return }
            body(self)
        }
    }
}

/// The last dictations, to copy or type again. Only in memory: they are gone
/// when Skyfall quits.
struct RecentDictations {
    static let most = 10
    private(set) var texts: [String] = []

    var last: String? { texts.first }

    mutating func add(_ text: String) {
        texts.removeAll { $0 == text }
        texts.insert(text, at: 0)
        texts = Array(texts.prefix(Self.most))
    }

    mutating func clear() { texts = [] }
}
