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
    func speak(_ text: String, isAnswer: Bool)
    func stop()
}

extension ReplySpeaking {
    func speak(_ text: String) { speak(text, isAnswer: false) }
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
    var onChange: ((String?) -> Void)?
    var isSpeaking: Bool { currentID != nil }
    private(set) var isSpeakingAnswer = false

    init(
        settings: VoiceSettings = VoiceSettings(),
        system: @escaping () -> any ReplyPlayback = { SystemReplyPlayback() },
        neural: @escaping (SherpaTtsEngine) -> any ReplyPlayback = { SherpaTtsPlayback(engine: $0) }
    ) {
        self.settings = settings
        self.system = system
        self.neural = neural
    }

    func speak(_ text: String, isAnswer: Bool) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        interrupt()
        // Kept through a fallback to the system voice: it is the same reply.
        isSpeakingAnswer = isAnswer
        if settings.replyEngine == .kokoro {
            let engine = engine ?? SherpaTtsEngine(modelsRoot: SkyfallCore.modelRoot())
            self.engine = engine
            start(neural(engine), text: trimmed)
        } else {
            engine = nil
            start(system(), text: trimmed)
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
                isSpeakingAnswer = false
                onChange?(nil)
            }
        }
    }

    private func interrupt() {
        currentID = nil // stop can itself trigger a completion
        playback?.stop()
        playback = nil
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

    func play(_ text: String, settings: VoiceSettings, completion: @escaping (String?) -> Void) {
        self.completion = completion
        synthesizer.delegate = self
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * Float(settings.replySpeed)
        utterance.voice = ReplyVoices.systemVoice(for: text, settings: settings)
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
