import Foundation

/// The camera for one hold, injected for the tests.
protocol LipCamera: Sendable {
    /// Returns when the camera sees.
    func start() async throws
    /// The clip, or nil when no face was seen. The camera is off then.
    func stop() async throws -> LipClip?
    /// Turns it off, also while it is starting.
    func cancel()
}

extension LipRecorder: LipCamera {}

/// Holding ⌃⌥L: the camera records while the key is down, and what it read
/// comes back as text. It is never sent: the person reads it in the request
/// field and presses Return. `turn` counts the holds: what an earlier one left
/// running must not touch a later one, and the camera never stays on.
@MainActor
public final class LipHold {
    public enum Phase: Equatable, Sendable { case idle, starting, recording, reading }

    /// Half a second at 25 pictures a second.
    static let minFrames = 12

    public var onPhase: ((Phase) -> Void)?
    /// The reading, and whether the check finds that it makes sense.
    public var onReading: ((String, _ isSure: Bool) -> Void)?
    /// Skyfall's own model as a second check, and the names of the apps on this Mac.
    public var sense: LipCheck.Sense?
    public var apps: () -> [String] = { [] }
    public var onProblem: ((LipProblem) -> Void)?

    public private(set) var phase = Phase.idle {
        didSet { if phase != oldValue { onPhase?(phase) } }
    }
    private let camera: any LipCamera
    private let most: Duration
    private let warm: @Sendable () async -> Void
    private let read: @Sendable (LipClip) async throws -> [LipGuess]
    private var turn = 0
    private var limit: Task<Void, Never>?

    public convenience init(reader: LipReader) {
        self.init(camera: LipRecorder(), warm: { await reader.warm() }, read: { try await reader.read($0) })
    }

    init(camera: any LipCamera, most: Duration = .seconds(10), warm: @escaping @Sendable () async -> Void = {},
         read: @escaping @Sendable (LipClip) async throws -> [LipGuess]) {
        (self.camera, self.most, self.warm, self.read) = (camera, most, warm, read)
    }

    public func press() {
        guard phase == .idle else { return }
        turn += 1
        phase = .starting
        let mine = turn, warm = self.warm, most = self.most
        Task { await warm() }
        Task { await start(mine) }
        limit = Task { [weak self] in
            do { try await Task.sleep(for: most) } catch { return }
            self?.release()
        }
    }

    /// Before the camera sees there is nothing to read: that is only the end.
    public func release() {
        guard phase == .recording else {
            if phase == .starting { cancel() }
            return
        }
        limit?.cancel()
        phase = .reading
        let mine = turn
        Task { await finish(mine) }
    }

    /// Ends whatever is going on, and the camera is off.
    public func cancel() {
        guard phase != .idle else { return }
        limit?.cancel()
        turn += 1
        phase = .idle
        camera.cancel()
    }

    private func start(_ mine: Int) async {
        guard turn == mine else { return }
        do {
            try await camera.start()
        } catch {
            return end(mine, error)
        }
        guard turn == mine else {
            // Given up while the camera was starting: it must not stay on.
            if phase == .idle { camera.cancel() }
            return
        }
        phase = .recording
    }

    private func finish(_ mine: Int) async {
        do {
            let clip = try await camera.stop()
            guard turn == mine else { return }
            guard let clip, clip.facesFound > 0 else { throw LipProblem.noFace }
            guard clip.count >= Self.minFrames else { throw LipProblem.tooShort }
            let guesses = try await read(clip)
            guard turn == mine else { return }
            guard !guesses.isEmpty else { throw LipProblem.nothingRead }
            let (text, isSure) = await LipCheck.best(of: guesses, apps: apps(), sense: sense)
            guard turn == mine else { return }
            phase = .idle
            onReading?(text, isSure)
        } catch {
            end(mine, error)
        }
    }

    private func end(_ mine: Int, _ error: any Error) {
        guard turn == mine else { return }
        limit?.cancel()
        phase = .idle
        onProblem?(LipProblem(error))
    }
}
