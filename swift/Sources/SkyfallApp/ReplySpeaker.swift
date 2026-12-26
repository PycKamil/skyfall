import AVFoundation
import Foundation
import SkyfallCore
import SkyfallSession
import SkyfallVoice

@MainActor
protocol ReplySpeaking: AnyObject {
    var onChange: ((String?) -> Void)? { get set }
    var isSpeaking: Bool { get }
    /// Whether the reply being spoken is an answer. Set before `onChange`
    /// reports the reply, false again before it reports the end.
    var isSpeakingAnswer: Bool { get }
    /// `language` for a text whose names could be taken for another one.
    func speak(_ text: String, language: String?, isAnswer: Bool)
    func stop()
}

extension ReplySpeaking {
    func speak(_ text: String) { speak(text, language: nil) }
    func speak(_ text: String, language: String?) { speak(text, language: language, isAnswer: false) }
    func speak(_ text: String, isAnswer: Bool) { speak(text, language: nil, isAnswer: isAnswer) }
}

/// What the system voice is told besides the text; nil leaves it to the text.
struct SpokenAs: Equatable {
    var language: String?
    /// This very voice, for a sample of it.
    var voice: String?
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
    private let system: (SpokenAs) -> any ReplyPlayback
    private let neural: (SherpaTtsEngine) -> any ReplyPlayback
    private var engine: SherpaTtsEngine?
    private var playback: (any ReplyPlayback)?
    private var currentID: UUID?
    var onChange: ((String?) -> Void)?
    /// Called once when what was asked for ends, is stopped or gives way.
    private var ended: (() -> Void)?
    var isSpeaking: Bool { currentID != nil }
    private(set) var isSpeakingAnswer = false

    init(
        settings: VoiceSettings = VoiceSettings(),
        system: @escaping (SpokenAs) -> any ReplyPlayback = { SystemReplyPlayback(spoken: $0) },
        neural: @escaping (SherpaTtsEngine) -> any ReplyPlayback = { SherpaTtsPlayback(engine: $0) }
    ) {
        self.settings = settings
        self.system = system
        self.neural = neural
    }

    func speak(_ text: String, language: String?, isAnswer: Bool) {
        speak(text, as: SpokenAs(language: language), isAnswer: isAnswer)
    }

    /// Kokoro reads English and Chinese; the system voices read the rest.
    func speak(_ text: String, as spoken: SpokenAs, isAnswer: Bool = false, ended: (() -> Void)? = nil) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        interrupt()
        self.ended = ended
        // Kept through a fallback to the system voice: it is the same reply.
        isSpeakingAnswer = isAnswer
        if settings.replyEngine != .kokoro { engine = nil }
        if settings.replyEngine == .kokoro,
            ReplyVoices.kokoroLanguages.contains(spoken.language ?? ReplyVoices.language(of: trimmed)) {
            let engine = engine ?? SherpaTtsEngine(modelsRoot: SkyfallCore.modelRoot())
            self.engine = engine
            start(neural(engine), text: trimmed, as: spoken)
        } else {
            start(system(spoken), text: trimmed, as: spoken)
        }
    }

    private func start(_ player: any ReplyPlayback, text: String, as spoken: SpokenAs, fallback: Bool = false) {
        let id = UUID()
        currentID = id
        playback = player
        if !fallback { onChange?(text) }
        guard currentID == id else { return }
        player.play(text, settings: settings) { [weak self] remaining in
            guard let self, currentID == id else { return }
            // The system voice goes on with the same reply.
            let ended = remaining != nil && !fallback ? ended : nil
            if ended != nil { self.ended = nil }
            interrupt()
            self.ended = ended
            if let remaining, !fallback {
                start(system(spoken), text: remaining, as: spoken, fallback: true)
            } else {
                isSpeakingAnswer = false
                onChange?(nil)
            }
        }
    }

    private func interrupt() {
        currentID = nil // stop can itself trigger a completion
        playback?.stop()
        playback = nil
        let done = ended
        ended = nil
        done?()
    }

    func stop() {
        guard isSpeaking else { return }
        interrupt()
        isSpeakingAnswer = false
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
    private let spoken: SpokenAs

    init(spoken: SpokenAs) { self.spoken = spoken }

    func play(_ text: String, settings: VoiceSettings, completion: @escaping (String?) -> Void) {
        self.completion = completion
        synthesizer.delegate = self
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * Float(settings.replySpeed)
        utterance.voice = ReplyVoices.systemVoice(for: text, as: spoken, settings: settings)
        synthesizer.speak(utterance)
    }

    func stop() {
        completion = nil
        synthesizer.stopSpeaking(at: .immediate)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in self?.completion?(nil) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in self?.completion?(nil) }
    }
}
