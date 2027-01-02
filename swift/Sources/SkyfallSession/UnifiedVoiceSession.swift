import AppKit
import AVFoundation
import Foundation
import SkyfallCore
import SkyfallVoice

// ---------------------------------------------------------------------------
// UnifiedVoiceSession — @MainActor voice session that abstracts both
// Parakeet (Sherpa) and Apple (SpeechAnalyzer) engines.
//
// Architecture adapted from AuralKit (github.com/rryam/AuralKit):
//   - @MainActor for simplified concurrency (no locks needed)
//   - AsyncStream-based results
//   - SpeechDetector for native VAD on the Apple path
//
// RealSession feeds 16 kHz mono chunks through `feeder` from the audio
// thread and consumes `events` (activity, partials, endpoints, finals).
// Parakeet keeps the Silero VAD + partial-cadence pipeline; Apple uses
// SpeechDetector and DictationTranscriber's streaming results.
// ---------------------------------------------------------------------------

/// Events the voice session emits for the rest of the pipeline.
public enum VoicePipelineEvent: Sendable {
    /// VAD entered or left speech.
    case activity(speaking: Bool)
    /// A live partial transcript.
    /// `settled`: made after the speaker fell silent, so nothing is missing.
    case partial(text: String, decodeMs: Double, startedAt: Double, settled: Bool = false)
    /// A speech segment closed. Timeline endpoints key off this.
    case endpoint(startSample: Int, endSample: Int)
    /// A completed utterance transcript. `spoken` is when it was said: a decode
    /// waits for the ones before it, and comes later.
    case final(text: String, decodeMs: Double, startedAt: Double, spoken: ClosedRange<Double>? = nil)
}

private struct VoiceChunk: Sendable {
    var generation: Int
    var sound: CleanedSound
}

/// Thread-safe audio intake. The mic tap and WAV replay call `feed` from
/// whatever thread produced the chunk; the session consumes in order.
public final class VoiceAudioFeeder: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: AsyncStream<VoiceChunk>.Continuation?
    private var generation = 0
    private var pending = 0
    private var processed = 0

    public init() {}

    fileprivate func attach(
        _ continuation: AsyncStream<VoiceChunk>.Continuation
    ) {
        lock.lock()
        self.continuation = continuation
        lock.unlock()
    }

    fileprivate func bumpGeneration() -> Int {
        lock.lock()
        generation += 1
        pending = 0
        processed = 0
        let value = generation
        lock.unlock()
        return value
    }

    fileprivate var currentGeneration: Int {
        lock.lock()
        defer { lock.unlock() }
        return generation
    }

    /// Enqueue one 16 kHz mono chunk. Safe to call from the audio thread.
    public func feed(_ samples: [Float]) { feed(CleanedSound(voice: samples, judged: samples)) }

    func feed(_ sound: CleanedSound) {
        guard !sound.voice.isEmpty else { return }
        lock.lock()
        pending += 1
        let generation = self.generation
        let continuation = self.continuation
        lock.unlock()
        continuation?.yield(VoiceChunk(generation: generation, sound: sound))
    }

    fileprivate func noteProcessed(generation consumed: Int) {
        lock.lock()
        if consumed == generation { processed += 1 }
        lock.unlock()
    }

    /// Wait until every chunk fed so far has been consumed.
    public func drain() async {
        while true {
            let done = withLock { processed >= pending }
            if done { return }
            try? await Task.sleep(nanoseconds: 2_000_000)
        }
    }

    private func withLock<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    fileprivate func finish() {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.finish()
    }
}

/// Errors from the unified voice session.
public enum UnifiedVoiceSessionError: Error, CustomStringConvertible {
    case parakeetUnavailable(String)
    case appleUnavailable(String)
    case notStarted

    public var description: String {
        switch self {
        case .parakeetUnavailable(let message): return message
        case .appleUnavailable(let message): return message
        case .notStarted: return "voice session not started"
        }
    }
}

// The synchronous Sherpa recognizer has one native handle. Partials and
// finals run in separate tasks and must never use that handle concurrently.
private actor SherpaDecoder {
    let engine: VoiceEngine

    init(_ engine: VoiceEngine) { self.engine = engine }

    func decode(_ samples: [Float], hotwords: [String] = []) throws -> String {
        try engine.recognizer.transcribe(samples, hotwords: hotwords)
    }
}

// The session owns the segmenter. Only the decode closure crosses tasks.
private struct SegmentedEngine: @unchecked Sendable {
    let segmenter: SpeechSegmenter
    let transcribe: @Sendable ([Float], [String]) async throws -> String
}

/// @MainActor voice session abstracting both Parakeet and Apple engines.
@MainActor
public final class UnifiedVoiceSession {
    public let kind: VoiceEngineKind
    public let feeder = VoiceAudioFeeder()
    public let events: AsyncStream<VoicePipelineEvent>

    private let eventContinuation: AsyncStream<VoicePipelineEvent>.Continuation
    private var handler: (@MainActor (VoicePipelineEvent) -> Void)?

    // Parakeet state (Sherpa)
    private var parakeetEngine: SegmentedEngine?
    private var pendingSpeech = [Float]()
    private var lastPartialMs: Double = 0
    private var lastSpeakingMs: Double = 0
    private var speechBuffered = false
    private var partialGeneration = 0
    private var partialDecoding = false
    private var audioSamplesProcessed = 0
    private var speaking = false
    private var pauseDetector = PauseDetector()
    /// The speaker paused, and what they said until then is not decoded yet.
    private var pauseToDecode = false

    // Apple state (SpeechAnalyzer)
    private var appleEngine: AppleSpeechEngine?
    private var screenHints: [String] = []
    private var appleSpeaking = false
    private var appleSpeechStart = 0
    private var lastApplePartial = ""
    private var pendingAppleFinal: String?
    private var appleTranscriptEvents = 0
    private var appleFinals: [String] = []

    private var silenceMs: Double = 300
    private var partialIntervalMs: Double = 1000
    private var modelsRoot: URL?
    private var started = false

    private var audioTask: Task<Void, Never>?
    private var consumersTask: Task<Void, Never>?
    private var decodeTail: Task<Void, Never>?

    public init(kind: VoiceEngineKind) {
        self.kind = kind
        var continuation: AsyncStream<VoicePipelineEvent>.Continuation!
        events = AsyncStream(bufferingPolicy: .unbounded) { continuation = $0 }
        eventContinuation = continuation
        let (stream, audioContinuation) = AsyncStream<VoiceChunk>.makeStream(
            bufferingPolicy: .unbounded
        )
        feeder.attach(audioContinuation)
        audioTask = Task { [weak self] in
            for await item in stream {
                guard let self else { return }
                await self.consume(item)
            }
        }
    }

    /// Sherpa path with an injected detector and decoder, for tests.
    convenience init(segmenter: SpeechSegmenter, transcribe: @escaping @Sendable ([Float]) async throws -> String) {
        self.init(kind: .parakeet)
        parakeetEngine = SegmentedEngine(segmenter: segmenter) { samples, _ in try await transcribe(samples) }
        started = true
    }

    /// Deliver pipeline events to the session driver. Called on the main actor
    /// so a flush returns only after the driver has seen the finals.
    public func setHandler(_ handler: @escaping @MainActor (VoicePipelineEvent) -> Void) {
        self.handler = handler
    }

    /// Start the session. For Parakeet, loads the Sherpa models.
    /// For Apple, installs speech assets if needed.
    public func start(
        modelsRoot: URL? = nil,
        silenceMs: Double = 300,
        partialIntervalMs: Double = 1000
    ) async throws {
        self.modelsRoot = modelsRoot
        self.silenceMs = silenceMs
        self.partialIntervalMs = partialIntervalMs
        switch kind {
        case .parakeet, .qwen3ASR, .peelListen:
            guard let modelsRoot else {
                throw UnifiedVoiceSessionError.parakeetUnavailable("modelsRoot required for \(kind.displayName)")
            }
            let sherpaModel: SherpaModel = switch kind {
            case .qwen3ASR: .qwen3ASR
            case .peelListen: .peelListen
            default: .parakeet
            }
            let loaded: VoiceEngine
            do {
                loaded = try await Task.detached(priority: .userInitiated) {
                    try VoiceEngine(modelsRoot: modelsRoot, silenceMs: silenceMs, model: sherpaModel)
                }.value
            } catch {
                throw UnifiedVoiceSessionError.parakeetUnavailable("\(error)")
            }
            let decoder = SherpaDecoder(loaded)
            parakeetEngine = SegmentedEngine(segmenter: loaded.segmenter) { samples, hotwords in
                try await decoder.decode(samples, hotwords: hotwords)
            }

        case .appleSpeechAnalyzer:
            let engine = Self.makeAppleEngine()
            if !screenHints.isEmpty { engine.updateScreenHints(screenHints) }
            appleEngine = engine
            do {
                try await engine.start()
            } catch {
                appleEngine = nil
                throw UnifiedVoiceSessionError.appleUnavailable("\(error)")
            }
            startAppleConsumers(engine: engine)
        }
        started = true
    }

    private static func makeAppleEngine() -> AppleSpeechEngine {
        AppleSpeechEngine(
            language: VoiceSettings().speechLanguage,
            hints: AppIndex.shared.spokenNames(limit: AppleSpeechEngine.maxHints)
        )
    }

    /// Update contextual speech recognition hints with visible foreground screen terms.
    public func updateScreenHints(_ terms: [String]) {
        screenHints = terms
        appleEngine?.updateScreenHints(terms)
    }

    /// Compose prioritized per-utterance hotwords for Qwen3-ASR: user custom
    /// words, visible foreground screen terms, running apps, Dock apps, then
    /// other user-installed third-party apps within the token-safe budget.
    nonisolated public static func composeQwen3Hotwords(
        customWords: [String],
        screenHints: [String],
        runningApps: [String],
        dockApps: [String],
        installedApps: [String],
        maxTerms: Int = HotwordEchoGuard.defaultMaxTerms,
        maxChars: Int = HotwordEchoGuard.defaultMaxChars
    ) -> [String] {
        let combined = customWords
            + Array(screenHints.prefix(24))
            + runningApps
            + dockApps
            + installedApps
        return HotwordEchoGuard.sanitize(combined, maxTerms: maxTerms, maxChars: maxChars)
    }

    private func qwen3Hotwords(forPartial: Bool) -> [String] {
        guard kind == .qwen3ASR else { return [] }
        let custom = Array(Set(CustomWords.load().values)).sorted()
        let running = Self.runningThirdPartyAppNames()
        if forPartial {
            return Self.composeQwen3Hotwords(
                customWords: custom,
                screenHints: Array(screenHints.prefix(12)),
                runningApps: running,
                dockApps: [],
                installedApps: [],
                maxTerms: 20,
                maxChars: 240
            )
        }
        return Self.composeQwen3Hotwords(
            customWords: custom,
            screenHints: screenHints,
            runningApps: running,
            dockApps: Self.dockPinnedAppNames(),
            installedApps: AppIndex.shared.userInstalledNames(limit: 80)
        )
    }

    private static func runningThirdPartyAppNames() -> [String] {
        NSWorkspace.shared.runningApplications.compactMap { app -> String? in
            guard app.activationPolicy == .regular,
                  let name = app.localizedName, !name.isEmpty
            else { return nil }
            if let path = app.bundleURL?.path, path.hasPrefix("/System/") { return nil }
            return name
        }
    }

    private static func dockPinnedAppNames() -> [String] {
        guard let entries = UserDefaults(suiteName: "com.apple.dock")?.array(forKey: "persistent-apps")
                as? [[String: Any]]
        else { return [] }
        return entries.compactMap { entry -> String? in
            guard let tileData = entry["tile-data"] as? [String: Any],
                  let label = tileData["file-label"] as? String, !label.isEmpty
            else { return nil }
            if let fileData = tileData["file-data"] as? [String: Any],
               let urlString = fileData["_CFURLString"] as? String,
               urlString.contains("/System/")
            {
                return nil
            }
            return label
        }
    }

    /// Flush buffered audio and emit any remaining utterance.
    public func flush() async {
        await feeder.drain()
        switch kind {
        case .parakeet, .qwen3ASR, .peelListen:
            flushParakeet()
            await decodeTail?.value
        case .appleSpeechAnalyzer:
            await flushApple()
        }
    }

    /// Reset recognizer / VAD state between utterances or replayed files.
    public func reset() async {
        _ = feeder.bumpGeneration()
        partialGeneration += 1
        partialDecoding = false
        pendingSpeech.removeAll()
        lastPartialMs = 0
        lastSpeakingMs = 0
        speechBuffered = false
        audioSamplesProcessed = 0
        speaking = false
        pauseDetector = PauseDetector()
        pauseToDecode = false
        appleSpeaking = false
        appleSpeechStart = 0
        lastApplePartial = ""
        pendingAppleFinal = nil
        appleTranscriptEvents = 0
        appleFinals = []
        decodeTail?.cancel()
        decodeTail = nil

        switch kind {
        case .parakeet, .qwen3ASR, .peelListen:
            parakeetEngine?.segmenter.reset()
        case .appleSpeechAnalyzer:
            consumersTask?.cancel()
            consumersTask = nil
            appleEngine?.stop()
            let engine = Self.makeAppleEngine()
            if !screenHints.isEmpty { engine.updateScreenHints(screenHints) }
            appleEngine = engine
            do {
                try await engine.start()
                startAppleConsumers(engine: engine)
            } catch {
                appleEngine = nil
            }
        }
    }

    /// Stop the session and release resources.
    public func stop() {
        started = false
        partialGeneration += 1
        audioTask?.cancel()
        audioTask = nil
        consumersTask?.cancel()
        consumersTask = nil
        decodeTail?.cancel()
        decodeTail = nil
        feeder.finish()
        parakeetEngine = nil
        appleEngine?.stop()
        appleEngine = nil
        eventContinuation.finish()
    }

    // MARK: - Audio intake

    private func consume(_ item: VoiceChunk) async {
        defer { feeder.noteProcessed(generation: item.generation) }
        guard started, item.generation == feeder.currentGeneration else { return }
        switch kind {
        case .parakeet, .qwen3ASR, .peelListen:
            acceptParakeet(item.sound)
        case .appleSpeechAnalyzer:
            // One sound decides and is written down here: the voice alone would bring words of a video along.
            acceptApple(item.sound.judged)
        }
    }

    // MARK: - Parakeet path

    private func acceptParakeet(_ sound: CleanedSound) {
        let samples = sound.voice
        guard let engine = parakeetEngine else { return }
        let now = uptimeMs()
        let segments = engine.segmenter.accept(samples, judged: sound.judged)
        let paused = pauseDetector.accept(sound.judged)
        audioSamplesProcessed += samples.count

        if let last = segments.last {
            closePartialWindow()
            for segment in segments {
                emitEndpoint(start: segment.start, end: segment.end)
                enqueueParakeetFinal(segment.samples)
            }
            // A tap may also contain the beginning of the next utterance.
            let remaining = min(samples.count, max(0, audioSamplesProcessed - last.end))
            pendingSpeech.append(contentsOf: samples.suffix(remaining))
            speechBuffered = engine.segmenter.isSpeaking
            setSpeaking(speechBuffered)
        } else {
            pendingSpeech.append(contentsOf: samples)
            let nowSpeaking = engine.segmenter.isSpeaking
            setSpeaking(nowSpeaking)
            if nowSpeaking {
                speechBuffered = true
                lastSpeakingMs = now
                if paused { pauseToDecode = true }
            }
            let inWindow = nowSpeaking
                || now - lastSpeakingMs < silenceMs + partialIntervalMs
            if !inWindow, !speechBuffered, pendingSpeech.count > 16000 {
                pendingSpeech.removeFirst(pendingSpeech.count - 16000)
            }
            // At a pause the text is most likely complete: decode it now
            // instead of at the next turn of the clock.
            if inWindow, pauseToDecode || now - lastPartialMs > partialIntervalMs,
               pendingSpeech.count > 8000, !partialDecoding
            {
                let settled = pauseToDecode
                pauseToDecode = false
                lastPartialMs = now
                partialGeneration += 1
                let generation = partialGeneration
                let snapshot = pendingSpeech
                partialDecoding = true
                Task { [weak self] in
                    await self?.decodeParakeetPartial(snapshot, generation: generation, settled: settled)
                }
            }
        }
    }

    private func decodeParakeetPartial(_ samples: [Float], generation: Int, settled: Bool) async {
        defer { partialDecoding = false }
        guard generation == partialGeneration, let engine = parakeetEngine else { return }
        let hotwords = qwen3Hotwords(forPartial: true)
        let started = uptimeMs()
        let text: String
        do {
            text = try await Task.detached(priority: .userInitiated) {
                try await engine.transcribe(samples, hotwords)
            }.value
        } catch {
            return
        }
        guard generation == partialGeneration else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        emit(.partial(text: trimmed, decodeMs: uptimeMs() - started, startedAt: started, settled: settled))
    }

    private func enqueueParakeetFinal(_ samples: [Float]) {
        guard !samples.isEmpty, let engine = parakeetEngine else { return }
        let hotwords = qwen3Hotwords(forPartial: false)
        let previous = decodeTail
        let generation = feeder.currentGeneration
        let closed = uptimeMs()
        // The segment starts with audio from before the speech.
        let length = Double(samples.count - SpeechSegmenter.leadInSamples) / 16
        let spoken = (closed - max(length, 0))...closed
        decodeTail = Task { [weak self] in
            await previous?.value
            guard let self, self.started, generation == self.feeder.currentGeneration else { return }
            let started = uptimeMs()
            let text: String
            do {
                text = try await Task.detached(priority: .userInitiated) {
                    try await engine.transcribe(samples, hotwords)
                }.value
            } catch {
                return
            }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard self.started, generation == self.feeder.currentGeneration, !trimmed.isEmpty else { return }
            self.emit(.final(text: trimmed, decodeMs: uptimeMs() - started, startedAt: started, spoken: spoken))
        }
    }

    private func closePartialWindow() {
        // An already running partial must not arrive after its endpoint.
        partialGeneration += 1
        lastSpeakingMs = 0
        lastPartialMs = 0
        pendingSpeech.removeAll(keepingCapacity: true)
        pauseDetector.sentenceEnded()
        pauseToDecode = false
    }

    private func flushParakeet() {
        guard let engine = parakeetEngine else { return }
        closePartialWindow()
        if let segment = engine.segmenter.flush(), segment.end > segment.start {
            emitEndpoint(start: segment.start, end: segment.end)
            enqueueParakeetFinal(segment.samples)
        }
        speechBuffered = false
        setSpeaking(false)
    }

    // MARK: - Apple path

    private func acceptApple(_ samples: [Float]) {
        appleEngine?.analyze(samples: samples)
        audioSamplesProcessed += samples.count
    }

    private func startAppleConsumers(engine: AppleSpeechEngine) {
        consumersTask?.cancel()
        consumersTask = Task { [weak self] in
            guard let self else { return }
            async let vadDone: Void = self.consumeAppleVAD(engine: engine)
            async let transcriptDone: Void = self.consumeAppleTranscripts(engine: engine)
            _ = await (vadDone, transcriptDone)
        }
    }

    private func consumeAppleVAD(engine: AppleSpeechEngine) async {
        do {
            for try await activity in engine.voiceActivity {
                switch activity {
                case .speech:
                    if !appleSpeaking {
                        appleSpeaking = true
                        appleSpeechStart = audioSamplesProcessed
                    }
                    setSpeaking(true)
                case .nonSpeech:
                    if appleSpeaking {
                        appleSpeaking = false
                        emitEndpoint(start: appleSpeechStart, end: audioSamplesProcessed)
                        if let pending = pendingAppleFinal {
                            pendingAppleFinal = nil
                            emitAppleFinal(pending)
                        }
                    }
                    setSpeaking(false)
                }
            }
        } catch {
            // VAD stream ended.
        }
    }

    private func consumeAppleTranscripts(engine: AppleSpeechEngine) async {
        do {
            for try await result in engine.results {
                appleTranscriptEvents += 1
                if result.isFinal {
                    lastApplePartial = ""
                    if appleSpeaking {
                        // Hold the settled text until the detector closes
                        // the segment so the endpoint lands first.
                        pendingAppleFinal = result.text
                    } else {
                        emitAppleFinal(result.text)
                    }
                } else if result.text != lastApplePartial {
                    lastApplePartial = result.text
                    let started = uptimeMs()
                    emit(.partial(text: result.text, decodeMs: 0, startedAt: started))
                }
            }
        } catch {
            // Transcript stream ended.
        }
    }

    private func emitAppleFinal(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        appleFinals.append(trimmed)
        let started = uptimeMs()
        emit(.final(text: trimmed, decodeMs: 0, startedAt: started))
    }

    private func flushApple() async {
        // Trailing silence lets SpeechDetector close and DictationTranscriber
        // settle the current utterance, without tearing the analyzer down.
        let silence = [Float](repeating: 0, count: Int(16000 * max(silenceMs, 300) / 1000) + 3200)
        appleEngine?.analyze(samples: silence)
        // The analyzer settles after the audio arrives: wait until transcript
        // events stop changing, not just until the detector looks idle.
        let started = uptimeMs()
        let deadline = started + 3000
        var lastCount = appleTranscriptEvents
        var stableSince = started
        while uptimeMs() < deadline {
            if appleTranscriptEvents != lastCount {
                lastCount = appleTranscriptEvents
                stableSince = uptimeMs()
            } else if uptimeMs() - stableSince >= 700,
                      appleTranscriptEvents > 0 || uptimeMs() - started >= 1000
            {
                break
            }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        if appleSpeaking {
            appleSpeaking = false
            emitEndpoint(start: appleSpeechStart, end: audioSamplesProcessed)
            setSpeaking(false)
        }
        if let pending = pendingAppleFinal {
            pendingAppleFinal = nil
            emitAppleFinal(pending)
        } else if appleFinals.isEmpty, !lastApplePartial.isEmpty {
            // No settled final arrived: promote the last partial so a
            // replay that ends mid-utterance still produces a transcript.
            emitAppleFinal(lastApplePartial)
        }
    }

    // MARK: - Shared helpers

    private func setSpeaking(_ value: Bool) {
        guard speaking != value else { return }
        speaking = value
        emit(.activity(speaking: value))
    }

    private func emitEndpoint(start: Int, end: Int) {
        emit(.endpoint(startSample: start, endSample: end))
    }

    private func emit(_ event: VoicePipelineEvent) {
        handler?(event)
        eventContinuation.yield(event)
    }
}
