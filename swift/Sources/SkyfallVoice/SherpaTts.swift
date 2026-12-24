import AVFoundation
import CSherpaOnnx
import Darwin
import Foundation
import Synchronization

public let kokoroModelID = "kokoro-multi-lang-v1_1"
public let pocketTtsModelID = "sherpa-onnx-pocket-tts-int8-2026-01-26"

/// Adaptive CPU thread count for neural TTS: uses up to 4 threads on
/// multi-core Apple Silicon Macs while staying light on smaller machines.
private var ttsThreadCount: Int32 {
    Int32(min(4, max(2, ProcessInfo.processInfo.activeProcessorCount / 2)))
}

private func hasRequiredFiles(_ names: [String], in directory: URL) -> Bool {
    for name in names {
        let url = directory.appendingPathComponent(name)
        guard let file = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              file.isRegularFile == true, let size = file.fileSize, size > 0 else { return false }
    }
    return true
}

/// Also used by Settings so an incomplete installation can be downloaded again.
public func kokoroDirectory(modelsRoot: URL) -> URL? {
    let directory = modelsRoot.appendingPathComponent("voice/\(kokoroModelID)")
    let required = ["model.onnx", "voices.bin", "tokens.txt", "lexicon-zh.txt", "lexicon-us-en.txt"]
    return hasRequiredFiles(required, in: directory) ? directory : nil
}

/// Installed Pocket TTS directory for zero-shot custom voice replies.
public func pocketTtsDirectory(modelsRoot: URL) -> URL? {
    let directory = modelsRoot.appendingPathComponent("voice/\(pocketTtsModelID)")
    let required = [
        "lm_flow.int8.onnx", "lm_main.int8.onnx", "encoder.onnx", "decoder.int8.onnx",
        "text_conditioner.onnx", "vocab.json", "token_scores.json",
    ]
    return hasRequiredFiles(required, in: directory) ? directory : nil
}

/// Default reference clip bundled inside the Pocket TTS archive, if any.
public func bundledPocketReferenceAudio(modelsRoot: URL) -> URL? {
    guard let directory = pocketTtsDirectory(modelsRoot: modelsRoot) else { return nil }
    let testWavs = directory.appendingPathComponent("test_wavs")
    let preferred = testWavs.appendingPathComponent("bria.wav")
    if FileManager.default.fileExists(atPath: preferred.path) { return preferred }
    guard let entries = try? FileManager.default.contentsOfDirectory(
        at: testWavs, includingPropertiesForKeys: nil
    ) else { return nil }
    return entries.sorted { $0.lastPathComponent < $1.lastPathComponent }
        .first { $0.pathExtension.lowercased() == "wav" }
}

/// Read a user-provided voice reference clip (WAV, M4A, MP3, AIFF, CAF) into
/// mono Float32 PCM, trimmed to at most `maxSeconds` so zero-shot speaker
/// conditioning stays fast.
public func loadReferenceAudio(from url: URL, maxSeconds: Double = 12.0) throws -> (samples: [Float], sampleRate: Int32) {
    if url.pathExtension.lowercased() == "wav", let wav = try? WavFile.read(url) {
        let rate = Int32(wav.sampleRate.rounded())
        guard rate > 0, !wav.samples.isEmpty else {
            throw SkyfallVoiceError("Reference audio file is empty")
        }
        let maxSamples = max(1, Int((maxSeconds * Double(rate)).rounded()))
        let trimmed = wav.samples.count > maxSamples ? Array(wav.samples.prefix(maxSamples)) : wav.samples
        return (trimmed, rate)
    }

    let file = try AVAudioFile(forReading: url)
    let rate = Int32(file.processingFormat.sampleRate.rounded())
    let channels = Int(file.processingFormat.channelCount)
    guard rate > 0, channels > 0, file.length > 0 else {
        throw SkyfallVoiceError("Reference audio file is empty")
    }
    let maxFrames = min(Int(file.length), max(1, Int((maxSeconds * Double(rate)).rounded())))
    guard let format = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: Double(rate),
        channels: AVAudioChannelCount(channels), interleaved: false
    ), let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(maxFrames)) else {
        throw SkyfallVoiceError("Cannot allocate reference audio buffer")
    }
    try file.read(into: buffer, frameCount: AVAudioFrameCount(maxFrames))
    let frames = Int(buffer.frameLength)
    guard frames > 0, let channelData = buffer.floatChannelData else {
        throw SkyfallVoiceError("Reference audio file has no readable frames")
    }
    if channels == 1 {
        return (Array(UnsafeBufferPointer(start: channelData[0], count: frames)), rate)
    }
    var mono = [Float](repeating: 0, count: frames)
    let inv = 1.0 / Float(channels)
    for ch in 0..<channels {
        let ptr = channelData[ch]
        for i in 0..<frames {
            mono[i] += ptr[i] * inv
        }
    }
    return (mono, rate)
}

/// Keep punctuation with its sentence, including runs like “好了？！”.
public func splitForSpeech(_ text: String) -> [String] {
    let abbreviations: Set<String> = [
        "mr", "mrs", "ms", "dr", "prof", "sr", "jr", "st", "vs", "e.g", "i.e", "etc", "no",
    ]
    var sentences: [String] = []
    var sentence = ""
    var boundary = false
    func flush() {
        let trimmed = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { sentences.append(trimmed) }
        sentence = ""
        boundary = false
    }
    for index in text.indices {
        let c = text[index]
        if c.isNewline { flush(); continue }
        if boundary && !"。！？.!?\"'”’」』）)]".contains(c) { flush() }
        if c == "." && !boundary {
            let next = text.index(after: index)
            let insideWord = next < text.endIndex && text[next].isASCII
                && (text[next].isLetter || text[next].isNumber)
            let word = sentence.suffix(16).reversed().prefix { $0.isASCII && ($0.isLetter || $0 == ".") }
            let token = String(word.reversed()).lowercased()
            let initials = !token.isEmpty && token.split(separator: ".").allSatisfy { $0.count == 1 }
            boundary = !insideWord && !initials && !abbreviations.contains(token)
        } else if "。！？!?".contains(c) {
            boundary = true
        }
        sentence.append(c)
    }
    flush()
    return sentences
}

/// Resolved only when loading a reply model. ASR-only builds of the library
/// must still be able to create recognizers and VADs.
private struct SherpaTtsSymbols {
    let create: @convention(c) (UnsafePointer<SherpaOnnxOfflineTtsConfig>?) -> OpaquePointer?
    let destroy: @convention(c) (OpaquePointer?) -> Void
    let sampleRate: @convention(c) (OpaquePointer?) -> Int32
    let numSpeakers: @convention(c) (OpaquePointer?) -> Int32
    let generate: @convention(c) (
        OpaquePointer?, UnsafePointer<CChar>?, UnsafePointer<SherpaOnnxGenerationConfig>?,
        SherpaOnnxGeneratedAudioProgressCallbackWithArg?, UnsafeMutableRawPointer?
    ) -> UnsafePointer<SherpaOnnxGeneratedAudio>?
    let destroyAudio: @convention(c) (UnsafePointer<SherpaOnnxGeneratedAudio>?) -> Void

    init(_ library: SherpaLibrary) throws {
        func symbol<T>(_ name: String) throws -> T {
            guard let address = dlsym(library.handle, name) else {
                throw SkyfallVoiceError("Missing TTS symbol \(name)")
            }
            return unsafeBitCast(address, to: T.self)
        }
        create = try symbol("SherpaOnnxCreateOfflineTts")
        destroy = try symbol("SherpaOnnxDestroyOfflineTts")
        sampleRate = try symbol("SherpaOnnxOfflineTtsSampleRate")
        numSpeakers = try symbol("SherpaOnnxOfflineTtsNumSpeakers")
        generate = try symbol("SherpaOnnxOfflineTtsGenerateWithConfig")
        destroyAudio = try symbol("SherpaOnnxDestroyOfflineTtsGeneratedAudio")
    }
}

/// Sherpa v2 silently omits English words it cannot find. Check the full
/// sentence before synthesis so the system voice can read it intact.
func uncoveredKokoroEnglishWords(in text: String, lexicon: Set<String>) -> [String] {
    text.replacingOccurrences(of: "’", with: "'")
        .matches(of: /[A-Za-z]+(?:'[A-Za-z]+)*/)
        .map { $0.output.lowercased() }
        .filter { !lexicon.contains($0) }
}

/// Own the temporary file independently so failed model initialization also
/// removes it. The downloaded lexicons are never modified.
final class KokoroLexicon {
    private static let additions = "skyfall s k ˈ I f ˌ ɔ l\nopened ˈ O p ᵊ n d\n"
    let supplement: URL
    let english: Set<String>

    init(englishFile: URL) throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("skyfall-\(UUID()).txt")
        guard !url.path.contains(",") else { throw SkyfallVoiceError("Invalid Kokoro lexicon path") }
        var words = Set<String>()
        let source = try String(contentsOf: englishFile, encoding: .utf8)
        for lexicon in [source, Self.additions] {
            lexicon.enumerateLines { line, _ in
                if let key = line.split(maxSplits: 1, whereSeparator: \.isWhitespace).first {
                    words.insert(key.lowercased())
                }
            }
        }
        english = words
        supplement = url
        try Self.additions.write(to: url, atomically: true, encoding: .utf8)
    }

    deinit { try? FileManager.default.removeItem(at: supplement) }
}

/// Confined to the synthesis actor. The library outlives both the engine and
/// every generated waveform.
private final class KokoroModel {
    let library: SherpaLibrary
    let tts: SherpaTtsSymbols
    let lexicon: KokoroLexicon
    let handle: OpaquePointer

    init(root: URL, directory: URL) throws {
        guard let path = sherpaLibraryPath(modelsRoot: root), !directory.path.contains(",") else {
            throw SkyfallVoiceError("Kokoro runtime or model path unavailable")
        }
        library = try SherpaLibrary(path: path.path)
        tts = try SherpaTtsSymbols(library)
        lexicon = try KokoroLexicon(englishFile: directory.appendingPathComponent("lexicon-us-en.txt"))

        var strings: [UnsafeMutablePointer<CChar>] = []
        defer { for pointer in strings { free(pointer) } }
        func keep(_ value: String) throws -> UnsafePointer<CChar> {
            guard let pointer = strdup(value) else { throw SkyfallVoiceError("TTS allocation failed") }
            strings.append(pointer)
            return UnsafePointer(pointer)
        }
        func file(_ name: String) -> String { directory.appendingPathComponent(name).path }

        var config = SherpaOnnxOfflineTtsConfig()
        config.model.num_threads = ttsThreadCount
        config.model.provider = try keep("cpu")
        config.model.kokoro.model = try keep(file("model.onnx"))
        config.model.kokoro.voices = try keep(file("voices.bin"))
        config.model.kokoro.tokens = try keep(file("tokens.txt"))
        config.model.kokoro.length_scale = 1
        // v2 ignores data_dir. Use the bilingual lexicons for raw text.
        config.model.kokoro.lexicon = try keep([
            file("lexicon-zh.txt"), file("lexicon-us-en.txt"), lexicon.supplement.path,
        ].joined(separator: ","))
        if FileManager.default.fileExists(atPath: file("dict")) {
            config.model.kokoro.dict_dir = try keep(file("dict"))
        }
        let rules = ["date-zh.fst", "number-zh.fst", "phone-zh.fst"].map(file)
            .filter { FileManager.default.fileExists(atPath: $0) }
        if !rules.isEmpty { config.rule_fsts = try keep(rules.joined(separator: ",")) }
        config.max_num_sentences = 1
        config.silence_scale = 1
        guard let handle = tts.create(&config) else { throw SkyfallVoiceError("Kokoro load failed") }
        self.handle = handle
    }

    deinit { tts.destroy(handle) }
}

/// Zero-shot custom voice model (Kyutai Pocket TTS int8 via sherpa-onnx).
/// Caches speaker embeddings internally so repeated sentences with the same
/// reference clip skip re-encoding the reference audio.
private final class PocketTtsModel {
    let library: SherpaLibrary
    let tts: SherpaTtsSymbols
    let handle: OpaquePointer

    init(root: URL, directory: URL) throws {
        guard let path = sherpaLibraryPath(modelsRoot: root) else {
            throw SkyfallVoiceError("Pocket TTS runtime unavailable")
        }
        library = try SherpaLibrary(path: path.path)
        tts = try SherpaTtsSymbols(library)

        var strings: [UnsafeMutablePointer<CChar>] = []
        defer { for pointer in strings { free(pointer) } }
        func keep(_ value: String) throws -> UnsafePointer<CChar> {
            guard let pointer = strdup(value) else { throw SkyfallVoiceError("TTS allocation failed") }
            strings.append(pointer)
            return UnsafePointer(pointer)
        }
        func file(_ name: String) -> String { directory.appendingPathComponent(name).path }

        var config = SherpaOnnxOfflineTtsConfig()
        config.model.num_threads = ttsThreadCount
        config.model.provider = try keep("cpu")
        config.model.pocket.lm_flow = try keep(file("lm_flow.int8.onnx"))
        config.model.pocket.lm_main = try keep(file("lm_main.int8.onnx"))
        config.model.pocket.encoder = try keep(file("encoder.onnx"))
        config.model.pocket.decoder = try keep(file("decoder.int8.onnx"))
        config.model.pocket.text_conditioner = try keep(file("text_conditioner.onnx"))
        config.model.pocket.vocab_json = try keep(file("vocab.json"))
        config.model.pocket.token_scores_json = try keep(file("token_scores.json"))
        config.model.pocket.voice_embedding_cache_capacity = 8
        config.max_num_sentences = 1
        config.silence_scale = 1
        guard let handle = tts.create(&config) else { throw SkyfallVoiceError("Pocket TTS load failed") }
        self.handle = handle
    }

    deinit { tts.destroy(handle) }
}

/// Serializes all native operations, including cold model loading, off the UI
/// actor. Cancellation must not wait behind the synchronous generation call.
public actor SherpaTtsEngine {
    private let modelsRoot: URL
    private var model: KokoroModel?
    private var pocketModel: PocketTtsModel?
    private var cachedReference: (url: URL, mtime: Date?, samples: [Float], sampleRate: Int32)?
    private nonisolated let cancelled = Atomic<Bool>(false)

    public init(modelsRoot: URL) { self.modelsRoot = modelsRoot }

    public nonisolated func cancelGeneration() {
        cancelled.store(true, ordering: .relaxed)
    }

    /// Render one sentence with Kokoro. The caller can enqueue it while rendering the next.
    public func generate(_ text: String, speakerId: Int32, speed: Float) throws -> (samples: [Float], sampleRate: Int32) {
        cancelled.store(false, ordering: .relaxed)
        try Task.checkCancellation()
        if model == nil {
            pocketModel = nil
            guard let directory = kokoroDirectory(modelsRoot: modelsRoot) else {
                throw SkyfallVoiceError("Kokoro is not installed")
            }
            model = try KokoroModel(root: modelsRoot, directory: directory)
        }
        guard let model, speakerId >= 0, speakerId < model.tts.numSpeakers(model.handle),
              speed.isFinite, speed > 0, !text.isEmpty, !text.utf8.contains(0)
        else { throw SkyfallVoiceError("Invalid Kokoro synthesis parameters") }
        guard !cancelled.load(ordering: .relaxed) else { throw CancellationError() }
        try Task.checkCancellation()

        guard uncoveredKokoroEnglishWords(in: text, lexicon: model.lexicon.english).isEmpty else {
            throw SkyfallVoiceError("English word missing from the Kokoro lexicon")
        }

        var options = SherpaOnnxGenerationConfig()
        options.sid = speakerId
        options.speed = speed
        options.silence_scale = 1
        // The callback only polls cancellation. Read the waveform once, from
        // the returned audio, never retaining a borrowed callback pointer.
        let result = text.withCString {
            model.tts.generate(model.handle, $0, &options, { _, _, _, context in
                guard let context else { return 0 }
                let engine = Unmanaged<SherpaTtsEngine>.fromOpaque(context).takeUnretainedValue()
                return engine.cancelled.load(ordering: .relaxed) ? 0 : 1
            }, Unmanaged.passUnretained(self).toOpaque())
        }
        defer { if let result { model.tts.destroyAudio(result) } }
        guard !cancelled.load(ordering: .relaxed) else { throw CancellationError() }
        try Task.checkCancellation()
        guard let audio = result?.pointee, let samples = audio.samples, audio.n > 0,
              audio.sample_rate > 0, audio.sample_rate == model.tts.sampleRate(model.handle)
        else { throw SkyfallVoiceError("Kokoro returned no playable audio") }
        return (Array(UnsafeBufferPointer(start: samples, count: Int(audio.n))), audio.sample_rate)
    }

    /// Render one sentence in a custom voice cloned zero-shot from `referenceAudio`
    /// (any WAV/M4A/MP3/AIFF clip, e.g., a 5–10 s British butler sample).
    public func generateCustom(
        _ text: String, referenceAudio: URL?, speed: Float
    ) throws -> (samples: [Float], sampleRate: Int32) {
        cancelled.store(false, ordering: .relaxed)
        try Task.checkCancellation()
        if pocketModel == nil {
            model = nil
            guard let directory = pocketTtsDirectory(modelsRoot: modelsRoot) else {
                throw SkyfallVoiceError("Pocket TTS is not installed")
            }
            pocketModel = try PocketTtsModel(root: modelsRoot, directory: directory)
        }
        guard let pocketModel, speed.isFinite, speed > 0, !text.isEmpty, !text.utf8.contains(0) else {
            throw SkyfallVoiceError("Invalid Pocket TTS synthesis parameters")
        }
        guard let resolvedURL = referenceAudio ?? bundledPocketReferenceAudio(modelsRoot: modelsRoot) else {
            throw SkyfallVoiceError("No voice sample selected for custom voice")
        }
        let reference = try referenceSamples(for: resolvedURL)
        guard !cancelled.load(ordering: .relaxed) else { throw CancellationError() }
        try Task.checkCancellation()

        let extraJSON = "{\"max_reference_audio_len\": 10.0}"
        let result: UnsafePointer<SherpaOnnxGeneratedAudio>? = reference.samples.withUnsafeBufferPointer { refBuf in
            extraJSON.withCString { extraPtr in
                text.withCString { textPtr in
                    var options = SherpaOnnxGenerationConfig()
                    options.speed = speed
                    options.silence_scale = 1
                    options.reference_audio = refBuf.baseAddress
                    options.reference_audio_len = Int32(refBuf.count)
                    options.reference_sample_rate = reference.sampleRate
                    options.extra = extraPtr
                    return pocketModel.tts.generate(pocketModel.handle, textPtr, &options, { _, _, _, context in
                        guard let context else { return 0 }
                        let engine = Unmanaged<SherpaTtsEngine>.fromOpaque(context).takeUnretainedValue()
                        return engine.cancelled.load(ordering: .relaxed) ? 0 : 1
                    }, Unmanaged.passUnretained(self).toOpaque())
                }
            }
        }
        defer { if let result { pocketModel.tts.destroyAudio(result) } }
        guard !cancelled.load(ordering: .relaxed) else { throw CancellationError() }
        try Task.checkCancellation()
        guard let audio = result?.pointee, let samples = audio.samples, audio.n > 0,
              audio.sample_rate > 0, audio.sample_rate == pocketModel.tts.sampleRate(pocketModel.handle)
        else { throw SkyfallVoiceError("Pocket TTS returned no playable audio") }
        return (Array(UnsafeBufferPointer(start: samples, count: Int(audio.n))), audio.sample_rate)
    }

    private func referenceSamples(for url: URL) throws -> (samples: [Float], sampleRate: Int32) {
        let mtime = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        if let cached = cachedReference, cached.url == url, cached.mtime == mtime {
            return (cached.samples, cached.sampleRate)
        }
        let loaded = try loadReferenceAudio(from: url)
        cachedReference = (url, mtime, loaded.samples, loaded.sampleRate)
        return loaded
    }
}
