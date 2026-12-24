import Foundation

// ---------------------------------------------------------------------------
// Voice activation: hands-free, after "Hey Skyfall", or hold to talk
// ---------------------------------------------------------------------------

public enum VoiceActivation: String, Sendable {
    /// Everything said is a request.
    case handsFree
    /// Only what follows "Hey Skyfall".
    case wakePhrase
    case holdToTalk
}

/// The speech recognition engine to use.
public enum VoiceEngineKind: String, Sendable, CaseIterable {
    /// Parakeet TDT via sherpa-onnx (the default, recommended).
    case parakeet
    /// Apple's on-device SpeechAnalyzer + DictationTranscriber.
    case appleSpeechAnalyzer

    public var displayName: String {
        switch self {
        case .parakeet: return "Parakeet TDT 0.6B int8"
        case .appleSpeechAnalyzer: return "Apple SpeechAnalyzer"
        }
    }

    public var detail: String {
        switch self {
        case .parakeet: return "Recommended · best at general commands, needs a download"
        case .appleSpeechAnalyzer: return "Best at the names of your apps · on this Mac, no extra model"
        }
    }
}

public enum ReplyVoiceEngine: String, CaseIterable, Sendable {
    case system, kokoro, custom
}

/// Spoken reply persona and automatic voice preference.
public enum ReplyVoiceStyle: String, CaseIterable, Sendable {
    case standard
    /// Refined British butler voice (e.g. macOS Daniel/Arthur/Oliver en-GB)
    /// with concise butler confirmations.
    case britishButler
}

public struct VoiceSettings {
    public static let activationKey = "skyfall.voiceActivation"
    public static let engineKey = "skyfall.voiceEngine"
    public static let speakRepliesKey = "skyfall.speakReplies"
    public static let ignoresMacSoundKey = "skyfall.ignoresMacSound"
    public static let voiceInputKey = "skyfall.voiceInput"
    public static let inputDeviceKey = "skyfall.inputDevice"
    public static let speechLanguageKey = "skyfall.speechLanguage"
    public static let replyEngineKey = "skyfall.replyEngine"
    public static let replyStyleKey = "skyfall.replyStyle"
    public static let kokoroSpeakerIdKey = "skyfall.kokoroSpeakerId"
    public static let customVoiceReferencePathKey = "skyfall.customVoiceReferencePath"
    public static let englishReplyVoiceKey = "skyfall.englishReplyVoice"
    public static let chineseReplyVoiceKey = "skyfall.chineseReplyVoice"
    public static let replyVoiceKey = "skyfall.replyVoice"
    public static let replySpeedKey = "skyfall.replySpeed"

    public static let defaultSpeechLanguage = "en-US"
    /// Times the system's own speaking rate.
    public static let replySpeeds: ClosedRange<Double> = 0.6...1.4
    public static let defaultReplySpeed = 0.95
    static let nameAloneKey = "skyfall.wakeNameAlone"
    static let staysAwakeKey = "skyfall.wakeStaysAwake"
    /// The choices for `staysAwakeSeconds`.
    public static let staysAwakeChoices: [Double] = [0, 10, 30]

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var activation: VoiceActivation {
        get {
            VoiceActivation(rawValue: defaults.string(forKey: Self.activationKey) ?? "") ?? .handsFree
        }
        nonmutating set { defaults.set(newValue.rawValue, forKey: Self.activationKey) }
    }

    public var holdToTalk: Bool { activation == .holdToTalk }

    /// "Skyfall, open Safari" wakes it too, without a "hey".
    public var wakesOnNameAlone: Bool {
        get { defaults.bool(forKey: Self.nameAloneKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.nameAloneKey) }
    }

    /// How long after a request another one needs no phrase.
    public var staysAwakeSeconds: Double {
        get { min(max(defaults.double(forKey: Self.staysAwakeKey), 0), 60) }
        nonmutating set { defaults.set(newValue, forKey: Self.staysAwakeKey) }
    }

    public var engine: VoiceEngineKind {
        get {
            VoiceEngineKind(rawValue: defaults.string(forKey: Self.engineKey) ?? "") ?? .parakeet
        }
        nonmutating set { defaults.set(newValue.rawValue, forKey: Self.engineKey) }
    }

    /// Speak the agent's answers out loud (opt-in).
    public var speakReplies: Bool {
        get { defaults.bool(forKey: Self.speakRepliesKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.speakRepliesKey) }
    }

    /// Take what the Mac plays out of the microphone's signal, so that a video
    /// is no request (opt-in: it changes how the microphone is opened).
    public var ignoresMacSound: Bool {
        get { defaults.bool(forKey: Self.ignoresMacSoundKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.ignoresMacSoundKey) }
    }

    /// Spoken replies need it too, or Skyfall would hear itself.
    public var cancelsEcho: Bool { ignoresMacSound || speakReplies }

    /// Whether Skyfall listens when it starts: the person's last choice.
    /// Typing a request mutes the microphone too, but is no such choice.
    public var voiceInput: Bool {
        get { defaults.object(forKey: Self.voiceInputKey) as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: Self.voiceInputKey) }
    }

    /// The UID of the microphone to use; nil follows the Sound settings.
    public var inputDevice: String? {
        get { defaults.string(forKey: Self.inputDeviceKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.inputDeviceKey) }
    }

    /// The language Apple SpeechAnalyzer listens for (BCP 47).
    public var speechLanguage: String {
        get { defaults.string(forKey: Self.speechLanguageKey) ?? Self.defaultSpeechLanguage }
        nonmutating set { defaults.set(newValue, forKey: Self.speechLanguageKey) }
    }

    public var replyEngine: ReplyVoiceEngine {
        get { ReplyVoiceEngine(rawValue: defaults.string(forKey: Self.replyEngineKey) ?? "") ?? .system }
        nonmutating set { defaults.set(newValue.rawValue, forKey: Self.replyEngineKey) }
    }

    public var replyStyle: ReplyVoiceStyle {
        get { ReplyVoiceStyle(rawValue: defaults.string(forKey: Self.replyStyleKey) ?? "") ?? .standard }
        nonmutating set { defaults.set(newValue.rawValue, forKey: Self.replyStyleKey) }
    }

    /// Path to a local 5–10 s audio clip (WAV/M4A/MP3/AIFF) used for zero-shot
    /// custom voice cloning with Pocket TTS.
    public var customVoiceReferencePath: String? {
        get {
            guard let path = defaults.string(forKey: Self.customVoiceReferencePathKey), !path.isEmpty else {
                return nil
            }
            return path
        }
        nonmutating set {
            if let newValue, !newValue.isEmpty {
                defaults.set(newValue, forKey: Self.customVoiceReferencePathKey)
            } else {
                defaults.removeObject(forKey: Self.customVoiceReferencePathKey)
            }
        }
    }

    public var customVoiceReferenceURL: URL? {
        guard let path = customVoiceReferencePath, FileManager.default.fileExists(atPath: path) else {
            return nil
        }
        return URL(fileURLWithPath: path)
    }

    /// The pinned v1.1-zh speaker table starts with three English voices.
    public static let defaultKokoroSpeaker: Int32 = 3 // zf_001
    /// In model.onnx speaker_names order. Chinese names are not sequential.
    public static let kokoroSpeakers = [
        "Maple", "Sol", "Vale",
        "zf_001", "zf_002", "zf_003", "zf_004", "zf_005", "zf_006", "zf_007", "zf_008", "zf_017", "zf_018",
        "zf_019", "zf_021", "zf_022", "zf_023", "zf_024", "zf_026", "zf_027", "zf_028", "zf_032", "zf_036",
        "zf_038", "zf_039", "zf_040", "zf_042", "zf_043", "zf_044", "zf_046", "zf_047", "zf_048", "zf_049",
        "zf_051", "zf_059", "zf_060", "zf_067", "zf_070", "zf_071", "zf_072", "zf_073", "zf_074", "zf_075",
        "zf_076", "zf_077", "zf_078", "zf_079", "zf_083", "zf_084", "zf_085", "zf_086", "zf_087", "zf_088",
        "zf_090", "zf_092", "zf_093", "zf_094", "zf_099", "zm_009", "zm_010", "zm_011", "zm_012", "zm_013",
        "zm_014", "zm_015", "zm_016", "zm_020", "zm_025", "zm_029", "zm_030", "zm_031", "zm_033", "zm_034",
        "zm_035", "zm_037", "zm_041", "zm_045", "zm_050", "zm_052", "zm_053", "zm_054", "zm_055", "zm_056",
        "zm_057", "zm_058", "zm_061", "zm_062", "zm_063", "zm_064", "zm_065", "zm_066", "zm_068", "zm_069",
        "zm_080", "zm_081", "zm_082", "zm_089", "zm_091", "zm_095", "zm_096", "zm_097", "zm_098", "zm_100",
    ]

    public var kokoroSpeakerId: Int32 {
        get {
            guard let value = defaults.object(forKey: Self.kokoroSpeakerIdKey) as? Int,
                  Self.kokoroSpeakers.indices.contains(value)
            else { return Self.defaultKokoroSpeaker }
            return Int32(value)
        }
        nonmutating set { defaults.set(Int(newValue), forKey: Self.kokoroSpeakerIdKey) }
    }

    // Absent inherits the original, language-independent preference. An
    // empty override is an explicit Automatic, even after a relaunch.
    private func voice(forKey key: String) -> String? {
        guard let value = defaults.string(forKey: key) else { return replyVoice }
        return value.isEmpty ? nil : value
    }

    public var englishReplyVoice: String? {
        get { voice(forKey: Self.englishReplyVoiceKey) }
        nonmutating set { defaults.set(newValue ?? "", forKey: Self.englishReplyVoiceKey) }
    }

    public var chineseReplyVoice: String? {
        get { voice(forKey: Self.chineseReplyVoiceKey) }
        nonmutating set { defaults.set(newValue ?? "", forKey: Self.chineseReplyVoiceKey) }
    }

    /// The original preference stays intact when either picker changes.
    public var replyVoice: String? {
        get { defaults.string(forKey: Self.replyVoiceKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.replyVoiceKey) }
    }

    public var replySpeed: Double {
        get {
            let speed = defaults.object(forKey: Self.replySpeedKey) as? Double ?? Self.defaultReplySpeed
            return min(max(speed, Self.replySpeeds.lowerBound), Self.replySpeeds.upperBound)
        }
        nonmutating set { defaults.set(newValue, forKey: Self.replySpeedKey) }
    }
}
