import AppKit
import SkyfallCore
import SkyfallL10n
import Testing
@testable import SkyfallApp
@testable import SkyfallSession

/// Nothing is typed here: the other app is always in front by then.
@MainActor struct DictationHostTests {
    @MainActor private final class Stage {
        var session: RealSession, front: NSRunningApplication? = .current
        var copied: [String] = [], said: [String] = []
        private(set) var host: DictationHost!

        init() throws {
            // No sounds on this Mac. Only for this process.
            UserDefaults.standard.register(defaults: [DictationHost.soundsKey: false])
            session = try DictationHostTests.session()
            host = DictationHost(l10n: .english, session: { [unowned self] in session }, apply: { [unowned self] in
                if case .statusText(let text) = $0 { said.append(text) }
            }, button: { nil })
            host.frontmost = { [unowned self] in front }
            host.copy = { [unowned self] in copied.append($0) }
        }
    }

    private static func session() throws -> RealSession {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("skyfall-host-\(UUID().uuidString)")
        let defaults = try #require(UserDefaults(suiteName: "skyfall.host.\(UUID().uuidString)"))
        defaults.set(false, forKey: VoiceSettings.dictationCleanupKey)
        let it = RealSession(micEnabled: false, modelsRoot: root, actionLog: ActionLog(directory: root), voiceEngine: .parakeet)
        it.voiceSettings = VoiceSettings(defaults: defaults)
        it.startsDictationMic = { _ in }
        it.mayUseMicrophone = { true }
        it.inPasswordField = { _ in false }
        return it
    }

    @Test("Another app in front: words are copied and kept, a password is not", arguments: [false, true])
    func otherApp(isPassword: Bool) async throws {
        let it = try Stage(), other = NSWorkspace.shared.runningApplications.first { $0 != .current }
        it.session.inPasswordField = { _ in isPassword }
        // All of it was said along with "dictate", so no speech model is needed.
        it.host.controller.start(.tap, after: "open sesame")
        it.host.controller.finish()
        // The field is left while the words are being written.
        try await Task.sleep(for: .milliseconds(50))
        it.session.inPasswordField = { _ in false }
        it.front = other
        await it.host.controller.writing?.value
        #expect(it.copied == (isPassword ? [] : ["open sesame"]))
        #expect(it.host.recent.texts == it.copied)
        #expect(it.said == ["\(isPassword ? DictationError.passwordField : .otherApp)"])
    }

    @Test("In the same app a password is not typed into another field")
    func otherField() async throws {
        let it = try Stage()
        it.session.inPasswordField = { _ in true }
        it.host.controller.start(.tap, after: "open sesame")
        it.session.inPasswordField = { _ in false }
        it.host.controller.finish()
        await it.host.controller.writing?.value
        #expect(it.copied.isEmpty && it.host.recent.texts.isEmpty)
        #expect(it.said == ["\(DictationError.passwordField)"])
    }

    @Test("Given up, the session that has the microphone lets it go, also when there is a new one", arguments: [DictationWay.hold, .tap])
    func sessionSwap(way: DictationWay) throws {
        let it = try Stage(), old = it.session
        it.host.controller.start(way)
        #expect(old.dictationMic != nil)
        it.session = try Self.session()
        #expect(it.host.controller.giveUp())
        #expect(old.dictationMic == nil && it.host.dictating == nil)
        it.host.controller.start(way)
        #expect(it.session.dictationMic != nil && old.dictationMic == nil)
        it.host.controller.giveUp()
        #expect(it.session.dictationMic == nil)
    }

    @Test("Esc while the words are written: nothing is typed, and the next dictation goes on")
    func escWhileWriting() async throws {
        let it = try Stage()
        it.host.controller.start(.tap, after: "open sesame")
        it.host.controller.finish()
        let old = it.host.controller.writing
        #expect(it.host.controller.giveUp())
        it.host.controller.start(.tap)
        await old?.value
        #expect(it.host.controller.phase == .recording && it.session.dictationMic != nil)
        #expect(it.said.isEmpty && it.copied.isEmpty && it.host.recent.texts.isEmpty)
        it.host.controller.giveUp()
    }
}
