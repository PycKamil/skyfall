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
    /// Qwen3-ASR 0.6B int8 via sherpa-onnx (Mandarin, English and mixed speech).
    case qwen3ASR
    /// Peel Listen 1 (71 MB) via sherpa-onnx, English only.
    case peelListen
    /// Apple's on-device SpeechAnalyzer + DictationTranscriber.
    case appleSpeechAnalyzer
    /// A server on this Mac that turns speech into text.
    case speechServer

    public var displayName: String {
        switch self {
        case .parakeet: return "Parakeet TDT 0.6B int8"
        case .qwen3ASR: return "Qwen3-ASR 0.6B int8"
        case .peelListen: return "Peel Listen 1 int8"
        case .appleSpeechAnalyzer: return "Apple SpeechAnalyzer"
        case .speechServer: return "Your speech server"
        }
    }

    public var detail: String {
        switch self {
        case .parakeet: return "Recommended · 25 European languages, needs a download"
        case .qwen3ASR: return "Mandarin, English and mixed speech · needs a download"
        case .peelListen: return "English only · small and fast, needs a download"
        case .appleSpeechAnalyzer: return "Best at the names of your apps · on this Mac, no extra model"
        case .speechServer: return "Any OpenAI-compatible speech address on this Mac"
        }
    }
}

public enum ReplyVoiceEngine: String, CaseIterable, Sendable {
    case system, kokoro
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
    public static let kokoroSpeakerIdKey = "skyfall.kokoroSpeakerId"
    public static let replyVoiceKey = "skyfall.replyVoice"
    public static let replySpeedKey = "skyfall.replySpeed"
    public static let speechServerKey = "skyfall.speechServer"
    public static let speechServerModelKey = "skyfall.speechServerModel"
    public static let speechServersKey = "skyfall.speechServers"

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

    /// The system voice for replies in its own language; nil picks one for
    /// each language, as it does for all the others.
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

    /// The address of the speech server that passed the test.
    public var speechServer: String? {
        get { defaults.string(forKey: Self.speechServerKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.speechServerKey) }
    }

    /// All that were set up, so that changing back needs no typing.
    public var speechServers: [SavedSpeechServer] {
        get {
            defaults.data(forKey: Self.speechServersKey)
                .flatMap { try? JSONDecoder().decode([SavedSpeechServer].self, from: $0) } ?? []
        }
        nonmutating set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.speechServersKey) }
    }

    /// The saved one that is in use.
    public var savedSpeechServer: SavedSpeechServer? {
        speechServers.first { $0.address == speechServer && $0.model == speechServerModel }
    }

    /// Its model; empty when the server has only one.
    public var speechServerModel: String {
        get { defaults.string(forKey: Self.speechServerModelKey) ?? "" }
        nonmutating set { defaults.set(newValue, forKey: Self.speechServerModelKey) }
    }
}
