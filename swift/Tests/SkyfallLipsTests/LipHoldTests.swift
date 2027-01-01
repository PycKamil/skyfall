import Foundation
import Testing
@testable import SkyfallLips

/// A camera that only remembers whether it is on.
final class FakeCamera: LipCamera, @unchecked Sendable {
    private let lock = NSLock()
    private var on = false, starting = 0
    private var held: LipClip?, wait: Duration = .zero, fault: (any Error)?
    var isOn: Bool { lock.withLock { on } }
    var starts: Int { lock.withLock { starting } }
    var clip: LipClip? {
        get { lock.withLock { held } }
        set { lock.withLock { held = newValue } }
    }
    var delay: Duration {
        get { lock.withLock { wait } }
        set { lock.withLock { wait = newValue } }
    }
    var error: (any Error)? {
        get { lock.withLock { fault } }
        set { lock.withLock { fault = newValue } }
    }

    init(clip: LipClip? = .fake()) { held = clip }

    func start() async throws {
        lock.withLock { starting += 1 }
        try? await Task.sleep(for: delay)
        if let error { throw error }
        lock.withLock { on = true }
    }
    func stop() async throws -> LipClip? { lock.withLock { on = false; return held } }
    func cancel() { lock.withLock { on = false } }
}

extension LipClip {
    /// Stripes of the given brightness that swap from picture to picture.
    static func fake(frames: Int = 20, faces: Int? = nil, brightness: Int = 120, motion: Int = 4) -> LipClip {
        let pixels = (0..<frames * 96 * 96).map { UInt8(brightness + (($0 / (96 * 96) + $0) % 2) * motion) }
        return LipClip(frames: pixels, count: frames, facesFound: faces ?? frames)
    }
}

@MainActor
func until(_ what: @autoclosure () -> Bool, _ place: SourceLocation = #_sourceLocation) async throws {
    for _ in 0..<600 where !what() { try await Task.sleep(for: .milliseconds(5)) }
    #expect(what(), sourceLocation: place)
}

@MainActor
@Suite(.serialized) struct LipHoldTests {
    private let camera = FakeCamera()

    private func hold(most: Duration = .seconds(10), read: @escaping @Sendable (LipClip) async throws -> [LipGuess] = { [LipGuess(text: "read \($0.count)", score: -0.1)] }) -> LipHold {
        LipHold(camera: camera, most: most, read: read)
    }

    @Test func aHoldGivesTheTextAndTurnsTheCameraOff() async throws {
        let hold = hold()
        var read: [String] = [], phases: [LipHold.Phase] = []
        hold.onReading = { text, _ in read.append(text) }
        hold.onPhase = { phases.append($0) }
        hold.press()
        hold.press()
        try await until(hold.phase == .recording)
        #expect(camera.isOn)
        hold.release()
        try await until(hold.phase == .idle)
        #expect(read == ["read 20"] && !camera.isOn && camera.starts == 1)
        #expect(phases == [.starting, .recording, .reading, .idle])
    }

    @Test func lettingGoWhileTheCameraStartsIsOnlyTheEnd() async throws {
        camera.delay = .milliseconds(60)
        let hold = hold()
        var problems = 0
        hold.onProblem = { _ in problems += 1 }
        hold.press()
        try await until(camera.starts == 1)
        hold.release()
        #expect(hold.phase == .idle)
        try await Task.sleep(for: .milliseconds(150))
        #expect(!camera.isOn && problems == 0 && hold.phase == .idle)
    }

    @Test func escTurnsTheCameraOffAndReadsNothing() async throws {
        let hold = hold()
        var read = 0
        hold.onReading = { _, _ in read += 1 }
        hold.press()
        try await until(hold.phase == .recording)
        hold.cancel()
        #expect(!camera.isOn && hold.phase == .idle)
        hold.release()
        #expect(hold.phase == .idle && read == 0)
    }

    @Test func givenUpWhileReadingSaysNothing() async throws {
        let hold = hold { _ in
            try? await Task.sleep(for: .milliseconds(60))
            return [LipGuess(text: "late", score: -0.1)]
        }
        var read = 0
        hold.onReading = { _, _ in read += 1 }
        hold.press()
        try await until(hold.phase == .recording)
        hold.release()
        hold.cancel()
        try await Task.sleep(for: .milliseconds(150))
        #expect(read == 0 && hold.phase == .idle)
    }

    @Test func aHoldEndsByItself() async throws {
        let hold = hold(most: .milliseconds(80))
        var read: [String] = []
        hold.onReading = { text, _ in read.append(text) }
        hold.press()
        try await until(!read.isEmpty)
        #expect(!camera.isOn && hold.phase == .idle)
    }

    @Test func saysWhyItCannot() async throws {
        for (clip, error, problem) in [
            (nil, nil, .noFace), (.fake(faces: 0), nil, .noFace), (.fake(frames: 5), nil, .tooShort),
            (.fake(), LipCamError.cameraDenied, .cameraDenied), (.fake(), LipCamError.noCamera, .noCamera),
        ] as [(LipClip?, (any Error)?, LipProblem)] {
            camera.clip = clip
            camera.error = error
            let hold = hold()
            var problems: [LipProblem] = []
            hold.onProblem = { problems.append($0) }
            hold.press()
            try await until(hold.phase != .starting)
            hold.release()
            try await until(hold.phase == .idle)
            #expect(problems == [problem] && !camera.isOn)
        }
    }

    @Test func withoutTheModelItSaysSo() async throws {
        let reader = LipReader(files: LipFiles(folder: FileManager.default.temporaryDirectory.appendingPathComponent("lips-none")))
        let hold = hold { try await reader.read($0) }
        var problems: [LipProblem] = []
        hold.onProblem = { problems.append($0) }
        hold.press()
        try await until(hold.phase == .recording)
        hold.release()
        try await until(!problems.isEmpty)
        #expect(problems == [.noModel])
    }
}
