import AVFoundation
import Foundation
import SkyfallCore
import SkyfallSession
import SkyfallVoice

@MainActor
protocol ReplySpeaking: AnyObject {
    var onChange: ((String?) -> Void)? { get set }
    var isSpeaking: Bool { get }
    func speak(_ text: String)
    /// Feed partial answer text while the model is still streaming; completed
    /// sentences begin speaking immediately to cut time-to-first-audio.
    func speakStreamed(_ accumulatedText: String)
    /// Deliver the complete answer once generation ends; speaks only any
    /// remaining tail not yet queued by `speakStreamed`.
    func finishStreamed(_ finalText: String)
    func stop()
}

extension ReplySpeaking {
    func speakStreamed(_ accumulatedText: String) {}
    func finishStreamed(_ finalText: String) { speak(finalText) }
}

/// One playback attempt. A failed neural attempt hands its unplayed suffix
/// to the system voice without ending the session's echo window.
@MainActor
protocol ReplyPlayback: AnyObject {
    func play(_ text: String, settings: VoiceSettings, completion: @escaping (_ remaining: String?) -> Void)
    func stop()
}

@MainActor
final class ReplySpeaker: ReplySpeaking {
    private let settings: VoiceSettings
    private let system: () -> any ReplyPlayback
    private let neural: (SherpaTtsEngine) -> any ReplyPlayback
    private var engine: SherpaTtsEngine?
    private var playback: (any ReplyPlayback)?
    private var currentID: UUID?
    private var streamedSentencesCount = 0
    private var streamingActive = false
    private var streamingFallback = false
    private var streamedText = ""
    var onChange: ((String?) -> Void)?
    var isSpeaking: Bool { currentID != nil }

    init(
        settings: VoiceSettings = VoiceSettings(),
        system: @escaping () -> any ReplyPlayback = { SystemReplyPlayback() },
        neural: @escaping (SherpaTtsEngine) -> any ReplyPlayback = { SherpaTtsPlayback(engine: $0) }
    ) {
        self.settings = settings
        self.system = system
        self.neural = neural
    }

    private var usesNeuralEngine: Bool {
        settings.replyEngine == .kokoro || settings.replyEngine == .custom
    }

    func speak(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        interrupt()
        if usesNeuralEngine {
            let engine = engine ?? SherpaTtsEngine(modelsRoot: SkyfallCore.modelRoot())
            self.engine = engine
            start(neural(engine), text: trimmed)
        } else {
            engine = nil
            start(system(), text: trimmed)
        }
    }

    func speakStreamed(_ accumulatedText: String) {
        let trimmed = accumulatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let sentences = splitForSpeech(trimmed)
        // Only sentences followed by another started sentence are finalized;
        // the trailing fragment may still be mid-word.
        let readyCount = max(0, sentences.count - 1)
        guard readyCount > streamedSentencesCount else { return }
        let newlyReady = Array(sentences[streamedSentencesCount..<readyCount])
        streamedSentencesCount = readyCount
        streamedText = trimmed

        if !streamingActive {
            interrupt()
            streamingActive = true
            streamedSentencesCount = readyCount
            streamedText = trimmed
            beginStream(initialSentences: newlyReady)
        } else {
            enqueueStreamed(newlyReady)
        }
    }

    func finishStreamed(_ finalText: String) {
        let trimmed = finalText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            if streamingActive { stop() }
            return
        }
        guard streamingActive else {
            speak(trimmed)
            return
        }
        let sentences = splitForSpeech(trimmed)
        let tail = streamedSentencesCount < sentences.count
            ? Array(sentences[streamedSentencesCount...]) : []
        streamedSentencesCount = sentences.count
        streamedText = trimmed
        streamingActive = false

        if let sherpa = playback as? SherpaTtsPlayback {
            sherpa.finishStream(remainingSentences: tail)
        } else if let sys = playback as? SystemReplyPlayback {
            sys.finishStream(remainingSentences: tail, settings: settings)
        } else if !tail.isEmpty {
            speak(tail.joined(separator: " "))
        }
    }

    private func beginStream(initialSentences: [String]) {
        let id = UUID()
        currentID = id
        let joined = initialSentences.joined(separator: " ")
        onChange?(joined)
        guard currentID == id else { return }

        if usesNeuralEngine {
            let engine = engine ?? SherpaTtsEngine(modelsRoot: SkyfallCore.modelRoot())
            self.engine = engine
            let player = neural(engine)
            playback = player
            if let sherpa = player as? SherpaTtsPlayback {
                sherpa.startStream(settings: settings) { [weak self] remaining in
                    guard let self, currentID == id else { return }
                    let wasStreaming = streamingActive
                    interrupt()
                    if let remaining, !streamingFallback {
                        streamingFallback = true
                        start(system(), text: remaining, fallback: true)
                    } else if !wasStreaming {
                        onChange?(nil)
                    } else {
                        onChange?(nil)
                    }
                }
                sherpa.appendStreamed(initialSentences)
                return
            }
        } else {
            engine = nil
        }

        let player = system()
        playback = player
        if let sys = player as? SystemReplyPlayback {
            sys.startStream(settings: settings) { [weak self] _ in
                guard let self, currentID == id else { return }
                interrupt()
                onChange?(nil)
            }
            sys.appendStreamed(initialSentences, settings: settings)
        } else {
            player.play(joined, settings: settings) { [weak self] _ in
                guard let self, currentID == id else { return }
                interrupt()
                onChange?(nil)
            }
        }
    }

    private func enqueueStreamed(_ newSentences: [String]) {
        if let sherpa = playback as? SherpaTtsPlayback {
            sherpa.appendStreamed(newSentences)
        } else if let sys = playback as? SystemReplyPlayback {
            sys.appendStreamed(newSentences, settings: settings)
        }
    }

    private func start(_ player: any ReplyPlayback, text: String, fallback: Bool = false) {
        let id = UUID()
        currentID = id
        playback = player
        if !fallback { onChange?(text) }
        guard currentID == id else { return }
        player.play(text, settings: settings) { [weak self] remaining in
            guard let self, currentID == id else { return }
            interrupt()
            if let remaining, !fallback {
                start(system(), text: remaining, fallback: true)
            } else {
                onChange?(nil)
            }
        }
    }

    private func interrupt() {
        currentID = nil // stop can itself trigger a completion
        streamingActive = false
        streamingFallback = false
        streamedSentencesCount = 0
        streamedText = ""
        playback?.stop()
        playback = nil
    }

    func stop() {
        guard isSpeaking else { return }
        interrupt()
        onChange?(nil)
    }

    func resetVoice() {
        stop()
        engine = nil
    }
}

@MainActor
private final class SystemReplyPlayback: NSObject, ReplyPlayback, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var completion: ((String?) -> Void)?
    private var pendingUtterances = 0
    private var streamingOpen = false

    func play(_ text: String, settings: VoiceSettings, completion: @escaping (String?) -> Void) {
        self.completion = completion
        pendingUtterances = 1
        streamingOpen = false
        synthesizer.delegate = self
        speakOne(text, settings: settings)
    }

    func startStream(settings: VoiceSettings, completion: @escaping (String?) -> Void) {
        self.completion = completion
        pendingUtterances = 0
        streamingOpen = true
        synthesizer.delegate = self
    }

    func appendStreamed(_ sentences: [String], settings: VoiceSettings) {
        for sentence in sentences {
            pendingUtterances += 1
            speakOne(sentence, settings: settings)
        }
    }

    func finishStream(remainingSentences: [String], settings: VoiceSettings) {
        appendStreamed(remainingSentences, settings: settings)
        streamingOpen = false
        if pendingUtterances == 0 {
            let done = completion
            completion = nil
            done?(nil)
        }
    }

    private func speakOne(_ text: String, settings: VoiceSettings) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * Float(settings.replySpeed)
        utterance.voice = ReplyVoices.systemVoice(for: text, settings: settings)
        synthesizer.speak(utterance)
    }

    func stop() {
        completion = nil
        pendingUtterances = 0
        streamingOpen = false
        synthesizer.stopSpeaking(at: .immediate)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.pendingUtterances = max(0, self.pendingUtterances - 1)
            if self.pendingUtterances == 0 && !self.streamingOpen {
                let done = self.completion
                self.completion = nil
                done?(nil)
            }
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.pendingUtterances = 0
            self.streamingOpen = false
            let done = self.completion
            self.completion = nil
            done?(nil)
        }
    }
}
