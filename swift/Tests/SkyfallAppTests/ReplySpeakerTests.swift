import AVFoundation
import SkyfallL10n
import SkyfallSession
import Synchronization
import Testing
@testable import SkyfallApp

@MainActor @Suite struct ReplySpeakerTests {
    private func settings() throws -> VoiceSettings {
        let defaults = try #require(UserDefaults(suiteName: NSTemporaryDirectory() + UUID().uuidString))
        return VoiceSettings(defaults: defaults)
    }

    @Test(arguments: ["Google Chrome", "T3 Code (Beta)"])
    func phononConfirmsOnlyCompletedActions(_ app: String) throws {
        let preferences = try settings()
        preferences.replyEngine = .phonon
        let player = Player()
        let speaker = ReplySpeaker(settings: preferences, system: { player }, neural: { _ in player })
        var spoken: [String] = []
        speaker.onChange = { if let text = $0 { spoken.append(text) } }
        var snapshot = SessionSnapshot()
        let action = ProposedAction(kind: .open, p: nil, needsConfirmation: false, stage: .rule, app: app)
        snapshot.apply(.proposedAction(action))
        AppDelegate.speakEvent(.responseDone(.cancelled), snapshot: snapshot, replySpeaker: speaker)
        AppDelegate.speakEvent(.responseDone(.failed), snapshot: snapshot, replySpeaker: speaker)
        #expect(spoken.isEmpty)
        AppDelegate.speakEvent(.responseDone(.completed), snapshot: snapshot, replySpeaker: speaker)
        #expect(spoken == ["I opened \(app)."])
        #expect(AppDelegate.spokenDisplay.spokenConfirmation(action, engine: .kokoro) == "Done — opened \(app)")
    }

    @Test func phononOmitsPrivateContent() {
        let display = AppDelegate.spokenDisplay
        let typing = ProposedAction(kind: .type, p: nil, needsConfirmation: false, stage: .rule, text: "private")
        let link = ProposedAction(kind: .openURL, p: nil, needsConfirmation: false, stage: .rule,
                                  text: "https://example.org/private")
        #expect(display.spokenConfirmation(typing, engine: .phonon) == "I typed into the field.")
        #expect(display.spokenConfirmation(link, engine: .phonon) == "I opened the link.")
    }

    @Test func languageAndQuality() {
        #expect(ReplyVoices.language(of: "已打开 Safari。") == "zh")
        #expect(ReplyVoices.language(of: "这是中文。") == "zh")
        #expect(ReplyVoices.language(of: "Done — opened Safari") == "en")
        #expect(ReplyVoices.language(of: "3.14!") == "en")
    }

    private typealias Voice = ReplyVoices.Choice

    @Test func automaticRequiresStrictUpgrade() {
        let eddy = Voice(id: "eddy", title: "Eddy", language: "en-US", quality: .default)
        let sam = Voice(id: "sam", title: "Samantha", language: "en-US", quality: .default)
        let ting = Voice(id: "ting", title: "Tingting", language: "zh-CN", quality: .default)
        let joke = Voice(id: "novelty", title: "", language: "en-US", quality: .premium, novelty: true)
        let enhanced = Voice(id: "english", title: "", language: "en-GB", quality: .enhanced)
        let other = Voice(id: "enhanced", title: "", language: "en-US", quality: .enhanced)
        let premium = Voice(id: "premium", title: "", language: "en-GB", quality: .premium)
        let standard = [eddy, sam, ting, joke]
        #expect(ReplyVoices.automatic(for: "en", systemDefault: sam, choices: standard) == sam)
        #expect(ReplyVoices.automatic(for: "zh", systemDefault: ting, choices: standard + [premium]) == ting)
        #expect(ReplyVoices.automatic(for: "en", systemDefault: sam, choices: standard + [enhanced]) == enhanced)
        #expect(ReplyVoices.automatic(for: "en", systemDefault: enhanced, choices: [other]) == enhanced)
        #expect(ReplyVoices.automatic(for: "en", systemDefault: enhanced, choices: [other, premium]) == premium)
        #expect(ReplyVoices.automatic(for: "zh", systemDefault: nil, choices: [enhanced]) == nil)
    }

    @Test(arguments: ["en", "zh"])
    func upgradeTiesIgnoreOrderAndDisplayNames(code: String) {
        let target = code == "en" ? "en-US" : "zh-CN"
        let other = code == "en" ? "en-GB" : "zh-TW"
        let standard = Voice(id: "standard", title: "", language: target, quality: .default)
        for title in ["Zulu", "阿"] {
            let best = Voice(id: "b", title: title, language: target, quality: .premium)
            let choices = [
                Voice(id: "a", title: "Alpha", language: other, quality: .premium),
                Voice(id: "c", title: "A", language: target, quality: .premium), best,
            ]
            for order in [choices, Array(choices.reversed())] {
                #expect(ReplyVoices.automatic(for: code, systemDefault: standard, choices: order) == best)
            }
        }
    }

    @Test(arguments: ["pl-PL", "ja-JP", "zh-CN"])
    func installedOverridesSurviveLanguageChanges(language: String) throws {
        let settings = try settings()
        let saved = Voice(id: "saved", title: "Real title", language: language, quality: .default)
        let english = Voice(id: "one", title: "One", language: "en-US", quality: .enhanced)
        let chinese = Voice(id: "two", title: "Two", language: "zh-CN", quality: .enhanced)
        let french = Voice(id: "three", title: "Three", language: "fr-FR", quality: .default)
        settings.replyVoice = saved.id
        var installed: Voice? = saved
        func menu(_ languages: [String]) -> [Voice] {
            ReplyVoices.choices(voices: [english, chinese, french],
                saved: [settings.englishReplyVoice, settings.chineseReplyVoice], languages: languages
            ) { $0 == saved.id ? installed : nil }
        }
        func resolve(_ text: String) -> Voice? {
            ReplyVoices.resolve(for: text, settings: settings, lookup: { id in
                if id == saved.id { return installed }
                return id == english.id ? english : nil
            }, automatic: { $0 == "zh" ? chinese : english })
        }
        let en = L10n.english.string("voice.preview", table: .app)
        let zh = L10n.chinese.string("voice.preview", table: .app)
        #expect(Set(menu(["fr"]).map(\.id)) == ["saved", "one", "two", "three"])
        #expect(Set(menu([]).map(\.id)) == ["saved", "one", "two"])
        #expect(menu(["en"]).filter { $0.id == saved.id } == [saved])
        for text in [en, zh, "Opened Figma", "已打开 Figma。"] { #expect(resolve(text) == saved) }
        installed = nil
        #expect(!menu([language]).contains(saved))
        #expect(resolve(zh) == chinese)
        #expect(settings.chineseReplyVoice == saved.id)
        installed = saved
        #expect(menu([]).contains(saved))
        #expect(resolve(zh) == saved)
        settings.chineseReplyVoice = nil
        #expect(resolve(zh) == chinese)
        #expect(resolve(en) == saved)
        settings.chineseReplyVoice = english.id
        #expect(resolve(zh) == english)
        settings.englishReplyVoice = nil
        #expect(resolve(en) == english)
        #expect(settings.replyVoice == saved.id)
    }

    @Test func speakerNamesKeepModelOrder() {
        for id in VoiceSettings.kokoroSpeakers.indices {
            let name = VoiceSettings.kokoroSpeakers[id]
            #expect(ReplyVoices.speakerTitle(id, l10n: .english).contains(name))
            #expect(ReplyVoices.speakerTitle(id, l10n: .chinese).contains(name))
            #expect(ReplyVoices.speakerTitle(id, l10n: .english) != ReplyVoices.speakerTitle(id, l10n: .chinese))
        }
        #expect(ReplyVoices.speakerTitle(102, l10n: .chinese) == "中文 · zm_100")
    }

    private final class Player: ReplyPlayback {
        var text: String?
        var completion: ((String?) -> Void)?
        var stops = 0

        func play(_ text: String, settings: VoiceSettings, completion: @escaping (String?) -> Void) {
            self.text = text
            self.completion = completion
        }

        func stop() {
            stops += 1
            completion?(nil) // Some drivers deliver cancellation synchronously.
        }
    }

    @Test func disablingRepliesWhileIgnoringMacSoundStopsOnlySpeech() throws {
        let prefs = try settings()
        prefs.ignoresMacSound = true
        prefs.speakReplies = true
        let controller = SettingsController(l10n: .chinese, echoSettings: prefs)
        let player = Player()
        let speaker = ReplySpeaker(settings: prefs, system: { player })
        var restarts = 0
        controller.onEchoCancellationChange = { restarts += 1 }
        controller.onRepliesDisabled = { speaker.resetVoice() }
        speaker.speak("Hello")
        controller.speakReplies = false
        #expect(prefs.cancelsEcho && !prefs.speakReplies)
        #expect(restarts == 0)
        #expect(!speaker.isSpeaking && player.stops == 1)
        controller.ignoresMacSound = false
        #expect(restarts == 1)
    }

    @Test(arguments: [
        "I could not read the screen.",
        "I reached the limit of 20 actions for one request. Please make a new request.",
        "The screen changed (moved). Say the request again to retry.",
    ])
    func cancelledExplanationPlaysToCompletion(_ text: String) throws {
        let isDecline = text.hasPrefix("I could")
        let proposal = ProposedAction(kind: isDecline ? .decline : .ask, p: nil,
            needsConfirmation: false, stage: .rule, text: isDecline ? text : nil, question: isDecline ? nil : text)
        var snapshot = SessionSnapshot()
        let player = Player()
        let speaker = ReplySpeaker(settings: try settings(), system: { player })
        var changes: [String?] = []
        speaker.onChange = { changes.append($0) }
        let events: [SessionEvent] = [
            .requestStarted(id: "1", text: "Search"), .proposedAction(proposal),
            .responseDone(.cancelled), .state(.micMuted),
        ]
        for event in events {
            snapshot.apply(event)
            AppDelegate.speakEvent(event, snapshot: snapshot, replySpeaker: speaker)
        }
        #expect(snapshot.response == .cancelled)
        #expect(speaker.isSpeaking && player.stops == 0)
        #expect(changes == [text])
        player.completion?(nil)
        player.completion?(nil)
        #expect(changes == [text, nil])
    }

    @Test func explicitStopAndPreemptionEndEchoExactlyOnce() throws {
        let causes: [SessionEvent] = [
            .replyStopRequested, .state(.stopping), .requestStarted(id: "2", text: "Next"), .responseDone(.failed),
        ]
        for cause in causes {
            let player = Player()
            let speaker = ReplySpeaker(settings: try settings(), system: { player })
            var changes: [String?] = []
            speaker.onChange = { changes.append($0) }
            speaker.speak("Explanation")
            for event in [cause, .replyStopRequested, .responseDone(.cancelled)] {
                AppDelegate.speakEvent(event, snapshot: SessionSnapshot(), replySpeaker: speaker)
                #expect(!speaker.isSpeaking)
            }
            player.completion?("late fallback")
            #expect(changes == ["Explanation", nil])
            #expect(player.stops == 1)
        }
    }

    @Test func stopAndLateCompletion() throws {
        let first = Player(), second = Player()
        var queue = [first, second]
        let speaker: any ReplySpeaking = ReplySpeaker(settings: try settings(), system: { queue.removeFirst() })
        var events: [String?] = []
        speaker.onChange = { events.append($0) }
        speaker.speak(" One ")
        speaker.speak("  ")
        speaker.speak("Two")
        #expect(first.stops == 1)
        first.completion?(nil)
        #expect(speaker.isSpeaking)
        #expect(events == ["One", "Two"])
        speaker.stop()
        speaker.stop()
        second.completion?(nil)
        #expect(second.stops == 1)
        #expect(!speaker.isSpeaking)
        #expect(events == ["One", "Two", nil])
    }

    @Test func onlyOptedInEnglishRepliesReachPhonon() throws {
        let prefs = try settings()
        let system = Player(), kokoro = Player(), phonon = Player()
        var phononCalls = 0
        let speaker = ReplySpeaker(settings: prefs, system: { system }, neural: { engine in
            if engine is PhononSynthesis {
                phononCalls += 1
                return phonon
            }
            return kokoro
        })

        speaker.speak("I opened Google Chrome.")
        #expect(system.text == "I opened Google Chrome.")
        prefs.replyEngine = .kokoro
        speaker.speak("I opened T3 Code (Beta).")
        #expect(kokoro.text == "I opened T3 Code (Beta).")
        prefs.replyEngine = .system
        speaker.speak("I opened Safari.")
        #expect(system.text == "I opened Safari.")
        prefs.replyEngine = .phonon
        speaker.speak("La ventana está abierta.")
        #expect(system.text == "La ventana está abierta.")
        #expect(phononCalls == 0)

        speaker.speak("I opened Google Chrome.")
        #expect(phonon.text == "I opened Google Chrome.")
        speaker.speak("I opened T3 Code (Beta).")
        #expect(phonon.text == "I opened T3 Code (Beta).")
        #expect(phononCalls == 2)
        speaker.stop()
    }

    @Test func phononRoutesEnglishAndFallsBackOnce() throws {
        let prefs = try settings()
        prefs.replyEngine = .phonon
        let system = Player(), local = Player()
        let speaker = ReplySpeaker(settings: prefs, system: { system }, neural: { engine in
            #expect(engine is PhononSynthesis)
            return local
        })
        speaker.speak("你好。")
        #expect(system.text == "你好。")
        speaker.speak("La ventana está abierta.")
        #expect(system.text == "La ventana está abierta.")
        #expect(local.text == nil)
        speaker.speak("Open Notes.")
        #expect(local.text == "Open Notes.")
        local.completion?("Open Notes.")
        #expect(system.text == "Open Notes.")
        system.completion?(nil)
        #expect(!speaker.isSpeaking)
    }

    @Test func neuralFallbackKeepsOneEchoWindow() throws {
        let settings = try settings()
        settings.replyEngine = .kokoro
        let system = Player(), neural = Player()
        let speaker = ReplySpeaker(settings: settings, system: { system }, neural: { _ in neural })
        var events: [String?] = []
        speaker.onChange = { events.append($0) }
        speaker.speak("你好。Hello.")
        neural.completion?("Hello.")
        neural.completion?(nil)
        #expect(system.text == "Hello.")
        #expect(speaker.isSpeaking)
        #expect(events == ["你好。Hello."])
        system.completion?(nil)
        #expect(events == ["你好。Hello.", nil])
    }

    private actor Synthesis: ReplySynthesis {
        enum Failure: Error { case unavailable }
        private(set) var generated: [String] = []
        private let gate: AsyncStream<Void>?

        init(gate: AsyncStream<Void>? = nil) { self.gate = gate }

        func generate(_ text: String, speakerId: Int32, speed: Float) async throws -> (samples: [Float], sampleRate: Int32) {
            generated.append(text)
            if let gate { for await _ in gate { break } }
            if text == "Fail." { throw Failure.unavailable }
            return ([0, 0.25, 0], 24_000)
        }

        nonisolated let cancelled = Atomic(false)
        nonisolated func cancelGeneration() { cancelled.store(true, ordering: .relaxed) }
    }

    private final class Output: ReplyAudioOutput {
        let audio = AVAudioEngine()
        var callbacks: [@MainActor @Sendable () -> Void] = []
        var failOnSchedule = false
        var stops = 0
        var stopped: Bool { stops > 0 }
        func schedule(_ samples: [Float], rate: Int32, played: @escaping @MainActor @Sendable () -> Void) throws {
            #expect(rate == 24_000)
            #expect(samples == [0, 0.25, 0])
            if failOnSchedule { throw Synthesis.Failure.unavailable }
            callbacks.append(played)
        }
        func stop() { stops += 1 }

        func waitForBuffers(_ count: Int) async throws {
            for _ in 0..<200 where callbacks.count < count { try await Task.sleep(for: .milliseconds(5)) }
            try #require(callbacks.count == count)
        }
    }

    @Test func firstSentenceFailureUsesSystemForTheWholeReply() async throws {
        let settings = try settings()
        settings.replyEngine = .kokoro
        let output = Output(), engine = Synthesis(), system = Player()
        let speaker = ReplySpeaker(settings: settings, system: { system }, neural: { _ in
            SherpaTtsPlayback(engine: engine, output: output)
        })
        speaker.speak("Fail. Later.")
        for _ in 0..<200 where system.text == nil { try await Task.sleep(for: .milliseconds(5)) }
        #expect(output.callbacks.isEmpty)
        #expect(system.text == "Fail. Later.")
        #expect(speaker.isSpeaking)
        system.completion?(nil)
        #expect(!speaker.isSpeaking)
    }

    @Test func waitsForLastSpeakerCallback() async throws {
        let engine = Synthesis(), output = Output()
        let playback = SherpaTtsPlayback(engine: engine, output: output)
        var completions: [String?] = []
        playback.play("First. 第二句。Third.", settings: try settings()) { completions.append($0) }
        try await output.waitForBuffers(2)
        #expect(await engine.generated == ["First.", "第二句。"])
        output.callbacks[0]()
        try await output.waitForBuffers(3)
        output.callbacks[1]()
        #expect(completions.isEmpty)
        output.callbacks[2]()
        #expect(completions == [nil])
    }

    @Test func failureSkipsPlayedPrefix() async throws {
        let engine = Synthesis(), output = Output()
        let playback = SherpaTtsPlayback(engine: engine, output: output)
        var completions: [String?] = []
        playback.play("First. Fail. Last.", settings: try settings()) { completions.append($0) }
        try await output.waitForBuffers(1)
        #expect(completions.isEmpty)
        output.callbacks[0]()
        for _ in 0..<200 where completions.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        #expect(completions == ["Fail. Last."])
        #expect(await engine.generated == ["First.", "Fail."])
    }

    @Test func stopDiscardsQueuedSpeech() async throws {
        let engine = Synthesis(), output = Output()
        let playback = SherpaTtsPlayback(engine: engine, output: output)
        playback.play("First. Second. Third.", settings: try settings()) { _ in Issue.record("Stopped reply completed") }
        try await output.waitForBuffers(2)
        playback.stop()
        for played in output.callbacks { played() }
        #expect(output.stopped)
        let wasCancelled = engine.cancelled.load(ordering: .relaxed)
        #expect(wasCancelled)
        #expect(await engine.generated == ["First.", "Second."])
    }

    private final class Center: NotificationCenter, @unchecked Sendable {
        private let active = Mutex(0)
        var count: Int { active.withLock { $0 } }

        override func addObserver(
            forName name: Notification.Name?, object obj: Any?, queue: OperationQueue?,
            using block: @escaping @Sendable (Notification) -> Void
        ) -> NSObjectProtocol {
            #expect(name == .AVAudioEngineConfigurationChange)
            #expect(obj is AVAudioEngine)
            #expect(queue == nil)
            active.withLock { $0 += 1 }
            return super.addObserver(forName: name, object: obj, queue: queue, using: block)
        }

        override func removeObserver(_ observer: Any) {
            active.withLock { $0 -= 1 }
            super.removeObserver(observer)
        }

        @MainActor func interrupt(_ output: Output) {
            post(name: .AVAudioEngineConfigurationChange, object: output.audio)
        }
    }

    private actor ManualClock {
        var delays: [Duration] = []
        var timers: [CheckedContinuation<Void, Never>] = []

        func sleep(_ delay: Duration) async {
            delays.append(delay)
            await withCheckedContinuation { timers.append($0) }
        }

        func fire() {
            for timer in timers { timer.resume() }
            timers.removeAll()
        }
    }

    private func waitFor(_ predicate: () async -> Bool) async throws {
        for _ in 0..<200 {
            if await predicate() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        try #require(await predicate())
    }

    @Test func interruptionDuringFirstSentenceKeepsEchoOpen() async throws {
        let center = Center(), output = Output(), system = Player(), engine = Synthesis()
        let prefs = try settings()
        prefs.replyEngine = .kokoro
        let speaker = ReplySpeaker(settings: prefs, system: { system }, neural: { _ in
            SherpaTtsPlayback(engine: engine, output: output, center: center)
        })
        var changes: [String?] = []
        speaker.onChange = { changes.append($0) }
        speaker.speak("First. Second. Third.")
        try await output.waitForBuffers(2)
        center.interrupt(output)
        #expect(!output.stopped) // no teardown inside the notification
        try await waitFor { system.text != nil }
        #expect(system.text == "First. Second. Third.")
        #expect(output.stopped && center.count == 0)
        let cancelled = engine.cancelled.load(ordering: .relaxed)
        #expect(cancelled)
        #expect(changes == ["First. Second. Third."])
        system.completion?(nil)
        #expect(changes == ["First. Second. Third.", nil])
    }

    @Test func interruptionAfterFirstKeepsSecondAndThird() async throws {
        let center = Center(), output = Output()
        let playback = SherpaTtsPlayback(engine: Synthesis(), output: output, center: center)
        var result: [String?] = []
        playback.play("First. Second. Third.", settings: try settings()) { result.append($0) }
        try await output.waitForBuffers(2)
        output.callbacks[0]()
        try await output.waitForBuffers(3)
        center.interrupt(output)
        try await waitFor { !result.isEmpty }
        #expect(result == ["Second. Third."])
    }

    @Test func interruptionWhileGenerating() async throws {
        let gate = AsyncStream<Void>.makeStream()
        let center = Center(), engine = Synthesis(gate: gate.stream), output = Output()
        let playback = SherpaTtsPlayback(engine: engine, output: output, center: center)
        var result: [String?] = []
        playback.play("First. Second.", settings: try settings()) { result.append($0) }
        try await waitFor { await engine.generated.count == 1 }
        center.interrupt(output)
        try await waitFor { !result.isEmpty }
        gate.continuation.finish()
        let cancelled = engine.cancelled.load(ordering: .relaxed)
        #expect(cancelled)
        #expect(output.callbacks.isEmpty && center.count == 0)
        #expect(result == ["First. Second."])
    }

    @Test func watchdogIncludesQueuedAudioAndResumesAtMissingCallback() async throws {
        let clock = ManualClock(), output = Output(), center = Center()
        let playback = SherpaTtsPlayback(engine: Synthesis(), output: output, center: center, sleep: clock.sleep)
        var result: [String?] = []
        playback.play("First. Second.", settings: try settings()) { result.append($0) }
        try await waitFor { await clock.delays.count == 2 }
        let delays = await clock.delays.sorted()
        #expect(delays == [.seconds(2) + .microseconds(125), .seconds(2) + .microseconds(250)])
        output.callbacks[0]()
        await clock.fire()
        try await waitFor { !result.isEmpty }
        #expect(result == ["Second."])
        #expect(output.stopped && center.count == 0)
        output.callbacks[1]()
        #expect(result.count == 1)
    }

    @Test func configurationChangeWinsOverQueuedBufferCallback() async throws {
        let center = Center(), output = Output()
        let playback = SherpaTtsPlayback(engine: Synthesis(), output: output, center: center)
        var result: [String?] = []
        playback.play("First. Second.", settings: try settings()) { result.append($0) }
        try await output.waitForBuffers(2)
        center.interrupt(output)
        for callback in output.callbacks { callback() }
        #expect(result.isEmpty)
        try await waitFor { !result.isEmpty }
        #expect(result == ["First. Second."])
    }

    @Test func concurrentDeviceChangeAndPlaybackConfirmAtMostOnePrefix() async throws {
        let center = Center(), output = Output()
        let playback = SherpaTtsPlayback(engine: Synthesis(), output: output, center: center)
        var result: [String?] = []
        playback.play("First. Second.", settings: try settings()) { result.append($0) }
        try await output.waitForBuffers(2)
        // AVAudioEngine posts off the main actor. Only the object's identity
        // is used by the posting thread.
        let audio = output.audio
        let change = Task.detached { center.post(name: .AVAudioEngineConfigurationChange, object: audio) }
        output.callbacks[0]()
        await change.value
        output.callbacks[1]()
        try await waitFor { !result.isEmpty }
        #expect(result == ["First. Second."] || result == ["Second."])
        #expect(output.stops == 1 && center.count == 0)
    }

    @Test func duplicateNotificationsAndLateCallbacksCannotFinishTwice() async throws {
        let center = Center(), output = Output()
        let playback = SherpaTtsPlayback(engine: Synthesis(), output: output, center: center)
        var result: [String?] = []
        playback.play("First.", settings: try settings()) { result.append($0) }
        try await output.waitForBuffers(1)
        center.interrupt(output)
        center.interrupt(output)
        try await waitFor { !result.isEmpty }
        output.callbacks[0]()
        center.interrupt(output)
        #expect(output.stops == 1 && center.count == 0)
        #expect(result == ["First."])
    }

    @Test func userStopBeatsPendingInterrupt() async throws {
        let center = Center(), output = Output()
        let playback = SherpaTtsPlayback(engine: Synthesis(), output: output, center: center)
        playback.play("First.", settings: try settings()) { _ in Issue.record("Unexpected fallback") }
        try await output.waitForBuffers(1)
        center.interrupt(output)
        playback.stop()
        playback.stop()
        await Task.yield()
        output.callbacks[0]()
        #expect(center.count == 0 && output.stops == 1)
    }

    @Test func userStopBeatsWatchdog() async throws {
        let clock = ManualClock(), output = Output(), center = Center()
        let playback = SherpaTtsPlayback(engine: Synthesis(), output: output, center: center, sleep: clock.sleep)
        playback.play("First.", settings: try settings()) { _ in Issue.record("Unexpected fallback") }
        try await waitFor { await clock.delays.count == 1 }
        playback.stop()
        await clock.fire()
        await Task.yield()
        #expect(center.count == 0 && output.stops == 1)
    }

    @Test func observerFiltersOtherEnginesAndDetachesOnCompletion() async throws {
        let center = Center(), output = Output()
        let playback = SherpaTtsPlayback(engine: Synthesis(), output: output, center: center)
        var result: [String?] = []
        playback.play("First.", settings: try settings()) { result.append($0) }
        try await output.waitForBuffers(1)
        #expect(center.count == 1)
        center.interrupt(Output())
        await Task.yield()
        #expect(result.isEmpty && !output.stopped)
        output.callbacks[0]()
        #expect(center.count == 0)
        center.interrupt(output)
        await Task.yield()
        #expect(result == [nil])
    }

    @Test func failedAudioStartupDetachesObserver() async throws {
        let center = Center(), output = Output()
        output.failOnSchedule = true
        let playback = SherpaTtsPlayback(engine: Synthesis(), output: output, center: center)
        var result: [String?] = []
        playback.play("First. Second.", settings: try settings()) { result.append($0) }
        try await waitFor { !result.isEmpty }
        #expect(result == ["First. Second."])
        #expect(center.count == 0 && output.stops == 1)
    }

    @Test func deinitDetachesObserver() async throws {
        let center = Center(), output = Output()
        var playback: SherpaTtsPlayback? = SherpaTtsPlayback(engine: Synthesis(), output: output, center: center)
        playback?.play("First.", settings: try settings()) { _ in Issue.record("Unexpected fallback") }
        try await output.waitForBuffers(1)
        #expect(center.count == 1)
        playback = nil
        try await waitFor { center.count == 0 }
        #expect(output.stops == 1)
    }

    @Test func newerReplyPreemptsPendingInterruptAndLateCallbacks() async throws {
        let center = Center(), output = Output()
        let playback = SherpaTtsPlayback(engine: Synthesis(), output: output, center: center)
        var result: [String?] = []
        playback.play("First.", settings: try settings()) { _ in Issue.record("Stale completion") }
        try await output.waitForBuffers(1)
        center.interrupt(output)
        playback.play("Next.", settings: try settings()) { result.append($0) }
        try await output.waitForBuffers(2)
        output.callbacks[0]()
        #expect(result.isEmpty && center.count == 1)
        output.callbacks[1]()
        #expect(result == [nil] && center.count == 0)
    }

    @Test func outOfOrderCallbackCannotSkipUnconfirmedPrefix() async throws {
        let center = Center(), output = Output()
        let playback = SherpaTtsPlayback(engine: Synthesis(), output: output, center: center)
        var result: [String?] = []
        playback.play("First. Second.", settings: try settings()) { result.append($0) }
        try await output.waitForBuffers(2)
        output.callbacks[1]()
        output.callbacks[1]()
        center.interrupt(output)
        try await waitFor { !result.isEmpty }
        #expect(result == ["First. Second."])
    }
}
