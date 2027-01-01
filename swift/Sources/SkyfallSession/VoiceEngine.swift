import Foundation
import SkyfallCore
import SkyfallVoice

// ---------------------------------------------------------------------------
// VoiceEngine — round 6's recommended stack: sherpa-onnx Parakeet TDT v3 with
// Silero VAD at a 300 ms silence threshold, dlopen'd like the bench does.
// ---------------------------------------------------------------------------

public enum VoiceEngineError: Error {
    case sherpaLibraryMissing
    case parakeetDirectoryMissing
    case qwen3ASRDirectoryMissing
    case peelListenDirectoryMissing
    case vadModelMissing
}

/// The Parakeet TDT v3 (int8) directory under `<models root>/voice/`.
public func parakeetDirectory(modelsRoot: URL) -> URL? {
    let root = modelsRoot.appendingPathComponent("voice")
    let preferred = root.appendingPathComponent("sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8")
    if FileManager.default.fileExists(atPath: preferred.appendingPathComponent("encoder.int8.onnx").path) {
        return preferred
    }
    guard let entries = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else {
        return nil
    }
    for entry in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where entry.hasDirectoryPath {
        if !entry.lastPathComponent.contains("qwen3"), !entry.lastPathComponent.contains("peel"),
           FileManager.default.fileExists(atPath: entry.appendingPathComponent("encoder.int8.onnx").path),
           FileManager.default.fileExists(atPath: entry.appendingPathComponent("joiner.int8.onnx").path)
        {
            return entry
        }
    }
    return nil
}

/// The Qwen3-ASR 0.6B (int8) directory under `<models root>/voice/`.
public func qwen3ASRDirectory(modelsRoot: URL) -> URL? {
    let root = modelsRoot.appendingPathComponent("voice")
    let preferred = root.appendingPathComponent("sherpa-onnx-qwen3-asr-0.6B-int8-2026-03-25")
    if FileManager.default.fileExists(atPath: preferred.appendingPathComponent("conv_frontend.onnx").path),
       FileManager.default.fileExists(atPath: preferred.appendingPathComponent("encoder.int8.onnx").path)
    {
        return preferred
    }
    guard let entries = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else {
        return nil
    }
    for entry in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where entry.hasDirectoryPath {
        if entry.lastPathComponent.contains("qwen3-asr"),
           FileManager.default.fileExists(atPath: entry.appendingPathComponent("conv_frontend.onnx").path),
           FileManager.default.fileExists(atPath: entry.appendingPathComponent("encoder.int8.onnx").path)
        {
            return entry
        }
    }
    return nil
}

/// The Peel Listen 1 (71 MB) directory under `<models root>/voice/`.
public func peelListenDirectory(modelsRoot: URL) -> URL? {
    let directory = modelsRoot.appendingPathComponent("voice/peel-listen-1-71mb")
    let files = ["encoder.int8.onnx", "decoder.int8.onnx", "joiner.int8.onnx", "tokens.txt"]
    let complete = files.allSatisfy {
        FileManager.default.fileExists(atPath: directory.appendingPathComponent($0).path)
    }
    return complete ? directory : nil
}

/// The sherpa handles are used from the audio thread (VAD accept/pop), the
/// segment queue (transcribe), and the session thread (reset) — one owner per
/// handle at a time, by construction; the class itself carries no state.
public final class VoiceEngine: @unchecked Sendable {
    public let library: SherpaLibrary
    public let recognizer: SherpaRecognizer
    public let segmenter: SpeechSegmenter

    /// - Parameter silenceMs: the VAD silence threshold that closes a
    ///   segment; 300 is round 6's recommendation, the early-endpoint
    ///   measurement runs 200.
    public init(modelsRoot: URL, silenceMs: Double = 300, model: SherpaModel = .parakeet) throws {
        guard let libraryPath = sherpaLibraryPath(modelsRoot: modelsRoot) else {
            throw VoiceEngineError.sherpaLibraryMissing
        }
        // The dylib loads libonnxruntime.dylib through @rpath; set the search
        // path before dlopen, like the voice bench does.
        setenv("DYLD_LIBRARY_PATH", sherpaLibraryDirectory(libraryPath).path, 1)
        library = try SherpaLibrary(path: libraryPath.path)

        let modelDir: URL
        switch model {
        case .qwen3ASR:
            guard let dir = qwen3ASRDirectory(modelsRoot: modelsRoot) else {
                throw VoiceEngineError.qwen3ASRDirectoryMissing
            }
            modelDir = dir
        case .peelListen:
            guard let dir = peelListenDirectory(modelsRoot: modelsRoot) else {
                throw VoiceEngineError.peelListenDirectoryMissing
            }
            modelDir = dir
        default:
            guard let parakeet = parakeetDirectory(modelsRoot: modelsRoot) else {
                throw VoiceEngineError.parakeetDirectoryMissing
            }
            modelDir = parakeet
        }
        recognizer = try SherpaRecognizer(library: library, model: model, paths: SherpaModelPaths(directory: modelDir))

        let vadModel = modelsRoot.appendingPathComponent("voice/silero_vad_v5.onnx")
        guard FileManager.default.fileExists(atPath: vadModel.path) else {
            throw VoiceEngineError.vadModelMissing
        }
        // Round 6's recommendation: 300 ms of silence closes a segment.
        let vad = try SherpaVad(
            library: library, vadModel: vadModel,
            settings: VadSettings(minSilenceDuration: Float(silenceMs / 1000))
        )
        segmenter = SpeechSegmenter(detector: vad)
    }

    /// Loads only Silero VAD, for an engine that brings its own recognizer.
    public static func vadSegmenter(modelsRoot: URL, silenceMs: Double = 300) throws -> SpeechSegmenter {
        guard let libraryPath = sherpaLibraryPath(modelsRoot: modelsRoot) else {
            throw VoiceEngineError.sherpaLibraryMissing
        }
        setenv("DYLD_LIBRARY_PATH", sherpaLibraryDirectory(libraryPath).path, 1)
        let library = try SherpaLibrary(path: libraryPath.path)
        let vadModel = modelsRoot.appendingPathComponent("voice/silero_vad_v5.onnx")
        guard FileManager.default.fileExists(atPath: vadModel.path) else {
            throw VoiceEngineError.vadModelMissing
        }
        let vad = try SherpaVad(
            library: library, vadModel: vadModel,
            settings: VadSettings(minSilenceDuration: Float(silenceMs / 1000))
        )
        return SpeechSegmenter(detector: vad)
    }
}
