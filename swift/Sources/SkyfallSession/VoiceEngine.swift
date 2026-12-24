import Foundation
import SkyfallVoice

// ---------------------------------------------------------------------------
// VoiceEngine — one selected offline sherpa-onnx recognizer with
// Silero VAD at a 300 ms silence threshold, dlopen'd like the bench does.
// ---------------------------------------------------------------------------

public enum VoiceEngineError: Error {
    case sherpaLibraryMissing
    case parakeetDirectoryMissing
    case modelDirectoryMissing(SherpaModel)
    case vadModelMissing
}

/// The Parakeet TDT v3 (int8) directory under `<models root>/voice/`.
public func parakeetDirectory(modelsRoot: URL) -> URL? {
    SherpaModel.parakeet.installedDirectory(modelsRoot: modelsRoot)
}

public func paraformerDirectory(modelsRoot: URL) -> URL? {
    SherpaModel.paraformer.installedDirectory(modelsRoot: modelsRoot)
}

public func senseVoiceDirectory(modelsRoot: URL) -> URL? {
    SherpaModel.senseVoice.installedDirectory(modelsRoot: modelsRoot)
}

package func sileroVADPath(modelsRoot: URL) -> URL? {
    let url = modelsRoot.appendingPathComponent("voice/silero_vad_v5.onnx")
    return nonemptyVoiceFile(url) ? url : nil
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
    public init(modelsRoot: URL, model: SherpaModel = .parakeet, silenceMs: Double = 300) throws {
        guard let libraryPath = sherpaLibraryPath(modelsRoot: modelsRoot) else {
            throw VoiceEngineError.sherpaLibraryMissing
        }
        guard let directory = model.installedDirectory(modelsRoot: modelsRoot) else {
            if model == .parakeet { throw VoiceEngineError.parakeetDirectoryMissing }
            throw VoiceEngineError.modelDirectoryMissing(model)
        }
        guard let vadModel = sileroVADPath(modelsRoot: modelsRoot) else {
            throw VoiceEngineError.vadModelMissing
        }
        // The dylib loads libonnxruntime.dylib through @rpath; set the search
        // path before dlopen, like the voice bench does.
        setenv("DYLD_LIBRARY_PATH", sherpaLibraryDirectory(libraryPath).path, 1)
        library = try SherpaLibrary(path: libraryPath.path)

        recognizer = try SherpaRecognizer(library: library, model: model, paths: SherpaModelPaths(directory: directory))
        // Round 6's recommendation: 300 ms of silence closes a segment.
        let vad = try SherpaVad(
            library: library, vadModel: vadModel,
            settings: VadSettings(minSilenceDuration: Float(silenceMs / 1000))
        )
        segmenter = SpeechSegmenter(detector: vad)
    }
}
