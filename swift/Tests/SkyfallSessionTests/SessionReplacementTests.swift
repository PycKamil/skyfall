import Foundation
import Testing
@testable import SkyfallSession

// ---------------------------------------------------------------------------
// Turning the microphone off, or replacing the session, at each point of a
// start. Every point is reached on purpose: nothing here depends on timing.
// ---------------------------------------------------------------------------

/// Notes the steps of a start in order, and holds it where a test wants to act.
private final class Rig: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [String] = []
    let loading = AsyncStream<Void>.makeStream()
    let release = AsyncStream<Void>.makeStream()
    /// Run in the middle of these steps.
    var whileWarming: (() -> Void)?
    var whileOpening: (() -> Void)?

    var log: [String] {
        lock.lock()
        defer { lock.unlock() }
        return events
    }

    func note(_ event: String) {
        lock.lock()
        defer { lock.unlock() }
        events.append(event)
    }

    func untilLoading() async {
        for await _ in loading.stream { break }
    }

    /// A load that cannot be interrupted, like the one of sherpa-onnx. It ends
    /// when the test says so.
    func load() async {
        note("load")
        loading.continuation.yield()
        await Task { [release] in for await _ in release.stream { break } }.value
        if Task.isCancelled { note("load cancelled") }
    }
}

private final class FakeMic: MicSource, @unchecked Sendable {
    private let rig: Rig

    init(_ rig: Rig) {
        self.rig = rig
        super.init()
    }

    override func start() throws {
        rig.note("mic opens")
        rig.whileOpening?()
        rig.note("mic on")
    }

    override func stop() { rig.note("mic off") }
}

@Suite struct SessionReplacementTests {
    enum Ending: CaseIterable, Sendable {
        case mute, replace

        func apply(to driver: RealSession) {
            switch self {
            case .mute: driver.setMicEnabled(false)
            case .replace: driver.retire()
            }
        }
    }

    private func makeDriver(_ rig: Rig, _ activation: VoiceActivation = .handsFree) -> RealSession {
        // A path, not a name: see RealSessionTests.
        let defaults = UserDefaults(
            suiteName: NSTemporaryDirectory() + "skyfall.replacement.tests.\(UUID().uuidString)"
        )!
        let settings = LiveSettings(defaults: defaults)
        settings.policy = .showOnly
        let driver = RealSession(
            micEnabled: true, liveSettings: settings,
            actionLog: ActionLog(directory: FileManager.default.temporaryDirectory
                .appendingPathComponent("skyfall-session-log-\(UUID().uuidString)")),
            voiceEngine: .parakeet
        )
        driver.voiceSettings = VoiceSettings(defaults: defaults)
        driver.voiceSettings.activation = activation
        driver.listeningOverride = .init(
            loadVoice: { await rig.load() },
            warmModel: {
                rig.note("warm")
                rig.whileWarming?()
            },
            makeMic: { FakeMic(rig) }
        )
        return driver
    }

    @Test("A session replaced while its voice model loads never warms or listens",
          arguments: [VoiceActivation.handsFree, .holdToTalk])
    func replacedWhileLoading(activation: VoiceActivation) async {
        let rig = Rig()
        let driver = makeDriver(rig, activation)
        let start = Task { await driver.start() }
        await rig.untilLoading()
        driver.setHoldToTalkPressed(true)

        driver.retire()
        // Neither the switch nor the key brings it back.
        driver.setMicEnabled(true)
        driver.setHoldToTalkPressed(true)
        rig.release.continuation.yield()
        await start.value
        await driver.start()
        driver.warmModel()

        #expect(rig.log == ["load", "load cancelled"])
    }

    @Test("Muted while the voice model loads: nothing starts until it is on again",
          arguments: [VoiceActivation.handsFree, .holdToTalk])
    func mutedWhileLoading(activation: VoiceActivation) async {
        let rig = Rig()
        let driver = makeDriver(rig, activation)
        let start = Task { await driver.start() }
        await rig.untilLoading()

        driver.setMicEnabled(false)
        driver.setHoldToTalkPressed(true)
        rig.release.continuation.yield()
        await start.value
        #expect(rig.log == ["load"])

        // The load was kept, and the language model is still warmed.
        let opened = AsyncStream<Void>.makeStream()
        rig.whileOpening = { opened.continuation.yield() }
        driver.setMicEnabled(true)
        for await _ in opened.stream { break }
        driver.retire()
        #expect(rig.log == ["load", "warm", "mic opens", "mic on", "mic off"])
    }

    @Test("Ended right before the microphone opens: it does not open", arguments: Ending.allCases)
    func endedBeforeOpening(ending: Ending) async {
        let rig = Rig()
        let driver = makeDriver(rig)
        rig.whileWarming = { ending.apply(to: driver) }
        rig.release.continuation.yield()
        await driver.start()
        #expect(rig.log == ["load", "warm"])
    }

    @Test("Replaced while the microphone opens: it is closed when retire returns")
    func replacedWhileOpening() async {
        let rig = Rig()
        let driver = makeDriver(rig)
        let returned = AsyncStream<[String]>.makeStream()
        rig.whileOpening = {
            Thread.detachNewThread {
                driver.retire()
                returned.continuation.yield(rig.log)
            }
            // Go on only when the other thread is inside `retire`.
            while !driver.isRetired { usleep(1000) }
        }
        rig.release.continuation.yield()
        await driver.start()
        for await log in returned.stream {
            #expect(log == ["load", "warm", "mic opens", "mic on", "mic off"])
            break
        }
    }

    @Test("Replaced while listening: the microphone is closed when retire returns")
    func replacedWhileListening() async {
        let rig = Rig()
        let driver = makeDriver(rig)
        rig.release.continuation.yield()
        await driver.start()
        #expect(rig.log.last == "mic on")
        driver.retire()
        #expect(rig.log == ["load", "warm", "mic opens", "mic on", "mic off"])
    }
}
