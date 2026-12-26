import AppKit

// ---------------------------------------------------------------------------
// ScreenWords: the names on the screen, ready before the user speaks
//
// The recognizer takes hints only before its first audio, so the screen is
// read when another app or window comes to the front, not when speech begins.
// Only while the microphone listens for a request: `mayRead` decides.
// ---------------------------------------------------------------------------

final class ScreenWords: @unchecked Sendable {
    struct Found: Sendable {
        var pid: pid_t
        var words: [String]
    }

    private let delayMs: Double
    private let mayRead: @Sendable () -> Bool
    private let read: @Sendable () async -> Found?
    /// `current` is different now.
    private let changed: @Sendable () -> Void

    private let lock = NSLock()
    private var found: Found?
    private var frontPid: pid_t?
    /// Counts the reasons to read: only the last one of a burst does.
    private var generation = 0
    private var observer: (any NSObjectProtocol)?

    init(
        delayMs: Double = 300, mayRead: @escaping @Sendable () -> Bool,
        read: @escaping @Sendable () async -> Found?, changed: @escaping @Sendable () -> Void
    ) {
        self.delayMs = delayMs
        self.mayRead = mayRead
        self.read = read
        self.changed = changed
    }

    deinit {
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
    }

    private func withLock<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    var current: [String] { withLock { found?.words ?? [] } }

    /// Follow the app in front. Skyfall's own panels do not count.
    func start(ownPid: pid_t) {
        withLock {
            guard observer == nil else { return }
            observer = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: nil
            ) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard let pid = app?.processIdentifier, pid != ownPid else { return }
                self?.appActivated(pid)
            }
        }
    }

    /// The names of the app before are wrong at once, also when the new one
    /// may not be read.
    func appActivated(_ pid: pid_t) {
        let cleared = withLock { () -> Bool in
            frontPid = pid
            guard let old = found, old.pid != pid else { return false }
            found = nil
            return !old.words.isEmpty
        }
        if cleared { changed() }
        refresh()
    }

    /// Read the screen soon, unless another reason to comes first.
    func refresh() {
        let mine = withLock { () -> Int in
            generation += 1
            return generation
        }
        Task.detached(priority: .utility) { [weak self, delayMs] in
            try? await Task.sleep(nanoseconds: UInt64(delayMs * 1_000_000))
            guard let self, withLock({ self.generation }) == mine, mayRead(), let new = await read() else { return }
            note(new)
        }
    }

    /// Take what was read, unless its app has gone to the back meanwhile.
    func note(_ new: Found) {
        let isNew = withLock { () -> Bool in
            guard frontPid == nil || frontPid == new.pid else { return false }
            let before = found?.words ?? []
            found = new
            return before != new.words
        }
        if isNew { changed() }
    }
}
