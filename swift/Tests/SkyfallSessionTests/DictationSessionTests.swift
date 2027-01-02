import AppKit
import Foundation
import SkyfallCore
import SkyfallVoice
import Testing
@testable import SkyfallSession

/// A whole dictation without a microphone, a speech model or a password field.
@MainActor struct DictationSessionTests {
    /// Hears "one" for the first burst of sound, "one two" for two.
    private final class Ears: @unchecked Sendable {
        private let lock = NSLock()
        private var heard: [Int] = []
        /// How long each recording was that it was asked about.
        var asked: [Int] { lock.withLock { heard } }

        func hear(_ samples: [Float]) -> String {
            // `UnifiedVoiceSession` adds a bit of silence.
            lock.withLock { heard.append(samples.count - 4800) }
            let loud = [false] + stride(from: 0, to: samples.count, by: 1600).map { samples[$0] > 0.05 }
            return ["one", "two", "three"].prefix(zip(loud, loud.dropFirst()).count { !$0 && $1 }).joined(separator: " ")
        }
    }

    private final class NoDetector: SegmentDetector {
        let hasSegment = false, isSpeaking = false
        func accept(_ samples: [Float]) {}
        func popSegment() -> (start: Int, samples: [Float])? { nil }
        func flush() -> (start: Int, samples: [Float])? { nil }
        func reset() {}
    }

    private final class Events: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [SessionEvent] = []
        func add(_ event: SessionEvent) { lock.withLock { list.append(event) } }
        func count(_ isIt: (SessionEvent) -> Bool) -> Int { lock.withLock { list.count(where: isIt) } }
        var shown: Int { count { if case .dictated = $0 { true } else { false } } }
        var paused: Int { count { if case .dictationPaused = $0 { true } else { false } } }
        var failed: Int { count { if case .voiceFailed = $0 { true } else { false } } }
        var loads: Int { count { if case .voiceStarting = $0 { true } else { false } } }
    }

    private struct Stage {
        let driver: RealSession, session: SkyfallSession, events: Events, ears: Ears
        func say(_ level: Float = 0.1, seconds: Double = 0.5) {
            driver.dictationMic?.onChunk?(DictationSessionTests.sound(level, seconds), 0.1)
        }
    }

    private nonisolated static func sound(_ level: Float, _ seconds: Double) -> CleanedSound {
        let samples = [Float](repeating: level, count: Int(seconds * Double(DictationAudio.rate)))
        return CleanedSound(voice: samples, judged: samples)
    }

    private func stage() throws -> Stage {
        // Empty: no model is found there.
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("skyfall-dictation-\(UUID().uuidString)")
        let defaults = try #require(UserDefaults(suiteName: "skyfall.dictation.\(UUID().uuidString)"))
        defaults.set(false, forKey: VoiceSettings.dictationCleanupKey)
        let driver = RealSession(micEnabled: false, modelsRoot: root, actionLog: ActionLog(directory: root), voiceEngine: .parakeet)
        let ears = Ears(), events = Events(), session = SkyfallSession(driver: driver)
        driver.voiceSettings = VoiceSettings(defaults: defaults)
        driver.startsDictationMic = { _ in }
        driver.mayUseMicrophone = { true }
        driver.inPasswordField = { _ in false }
        driver.makesVoiceSession = {
            await UnifiedVoiceSession(segmenter: SpeechSegmenter(detector: NoDetector())) { ears.hear($0) }
        }
        Task { for await event in session.events { events.add(event) } }
        return Stage(driver: driver, session: session, events: events, ears: ears)
    }

    private func wait(_ what: Comment, _ done: () -> Bool) async throws {
        for _ in 0..<1000 where !done() { try await Task.sleep(for: .milliseconds(10)) }
        #expect(done(), what)
    }

    @Test("A password field at the start or at the end makes the words a password", arguments: [true, false])
    func password(atStart: Bool) async throws {
        let it = try stage()
        it.driver.inPasswordField = { _ in atStart }
        try it.driver.beginDictation(in: nil, way: .tap, after: "zero")
        it.driver.inPasswordField = { _ in !atStart }
        it.driver.notePasswordField(of: nil)
        it.driver.inPasswordField = { _ in false }
        it.say()
        try await wait("It was written down") { !it.ears.asked.isEmpty }
        #expect(try await it.driver.endDictation() == DictatedText(words: "zero one", isPassword: true))
        #expect(it.events.shown == 0)
        // The next one is ordinary again.
        try it.driver.beginDictation(in: nil, way: .tap)
        it.say()
        #expect(try await it.driver.endDictation() == DictatedText(words: "one"))
    }

    @Test("The microphone turned on meanwhile does not double the sound")
    func twoMicrophones() async throws {
        let it = try stage()
        try it.driver.beginDictation(in: nil)
        it.say(seconds: 1)
        it.driver.handleMic(Self.sound(0.1, 1), rms: 0.1)
        #expect(try await it.driver.endDictation().words == "one")
        #expect(it.ears.asked.last == DictationAudio.rate)
    }

    @Test("A pause ends it, in a noisy room too, and what is said after it is kept", arguments: [0, 0.01] as [Float])
    func pause(noise: Float) async throws {
        let it = try stage()
        try it.driver.beginDictation(in: nil, way: .voice)
        it.say()
        let room = Task {
            while !Task.isCancelled {
                it.say(noise, seconds: 0.1)
                try await Task.sleep(for: .milliseconds(100))
            }
        }
        try await wait("The pause was noticed") { it.events.paused == 1 }
        room.cancel()
        it.say()
        #expect(try await it.driver.endDictation().words == "one two")
    }

    @Test("A cancelled end leaves the next dictation alone")
    func cancelledEnd() async throws {
        let it = try stage()
        try it.driver.beginDictation(in: nil, way: .tap)
        it.say()
        let old = Task { try await it.driver.endDictation() }
        try await Task.sleep(for: .milliseconds(50))
        old.cancel()
        it.driver.cancelDictation()
        try it.driver.beginDictation(in: nil, way: .tap)
        it.say(seconds: 1)
        await #expect(throws: CancellationError.self) { try await old.value }
        #expect(try await it.driver.endDictation().words == "one")
        #expect(it.ears.asked.last == DictationAudio.rate)
        #expect(it.driver.dictationMic == nil)
    }

    @Test("A microphone that does not start ends it and says why")
    func microphoneFails() async throws {
        let it = try stage()
        it.driver.startsDictationMic = { _ in throw SkyfallError("taken") }
        try it.driver.beginDictation(in: nil, way: .tap)
        try await wait("It ended by itself") { it.events.paused == 1 }
        await #expect(throws: DictationError.microphoneFailed("taken")) { try await it.driver.endDictation() }
        #expect(it.driver.dictationMic == nil)
    }

    @Test("A command that was refused leaves no sound for the next dictation")
    func refused() async throws {
        let it = try stage()
        try await it.driver.startVoiceSession()
        it.driver.handleMic(Self.sound(0.1, 1), rms: 0.1)
        it.driver.processDecodedFinal("Dictate.", decodeMs: 0, started: uptimeMs() - 1000)
        it.driver.mayUseMicrophone = { false }
        #expect(throws: DictationError.noMicrophone) { try it.driver.beginDictation(in: nil, way: .voice) }
        it.driver.mayUseMicrophone = { true }
        try it.driver.beginDictation(in: nil, way: .voice)
        #expect(try await it.driver.endDictation().words == "")
    }

    @Test("Two at once load the speech model once, and a failed load is tried again")
    func loadsOnce() async throws {
        let it = try stage(), works = try #require(it.driver.makesVoiceSession)
        it.driver.makesVoiceSession = {
            try await Task.sleep(for: .milliseconds(100))
            throw SkyfallError("no model")
        }
        let both = (0..<2).map { _ in Task { try await it.driver.startVoiceSession() } }
        for one in both { await #expect(throws: SkyfallError.self) { try await one.value } }
        try await wait("One load, one message") { it.events.loads == 1 && it.events.failed == 1 }
        it.driver.makesVoiceSession = {
            try await Task.sleep(for: .milliseconds(100))
            return try await works()
        }
        let gaveUp = Task { try await it.driver.startVoiceSession() }
        try await Task.sleep(for: .milliseconds(20))
        gaveUp.cancel()
        try await it.driver.startVoiceSession()
        try await it.driver.startVoiceSession()
        try await wait("It loaded once more") { it.events.loads == 2 }
        #expect(it.events.failed == 1)
    }
}
