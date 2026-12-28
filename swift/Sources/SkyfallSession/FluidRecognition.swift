import CryptoKit
import FluidAudio
import Foundation
import SkyfallVoice

extension VoiceSettings {
    public static var hintLanguages: [String] { Language.allCases.map(\.rawValue) }

    static var defaultFluidLanguage: String {
        FluidDecoder.hint(for: Locale.preferredLanguages.first ?? "")?.rawValue ?? ""
    }
}

extension VoiceEngineKind {
    var sherpaModel: SherpaModel? {
        switch self {
        case .parakeet: .parakeet
        case .qwen3ASR: .qwen3ASR
        case .peelListen: .peelListen
        case .appleSpeechAnalyzer, .ultra, .redux, .phonon2: nil
        }
    }

    public var isFluid: Bool { fluidModel != nil }

    var fluidModel: FluidModel? {
        switch self {
        case .ultra:
            FluidModel(version: .ultra, repo: "FluidInference/parakeet-ultra-coreml",
                       revision: "95eaa59a39d4394f047a4dc5cce480388a60d1b6",
                       digest: "b5966aeb9f904f4cf0e510bc46593b34c33b5f745c7bf12328f43e8c916759f4")
        case .redux:
            FluidModel(version: .redux, repo: "FluidInference/parakeet-redux-coreml",
                       revision: "8c5ef97a29cd120dc76b354b3f22b7fec3b486f9",
                       digest: "7d26b93ef58c794f377c86361edc998d3246c637469ef0ce6c3f76e581577b31")
        case .phonon2:
            FluidModel(version: .phonon2, repo: "FluidInference/phonon-2-coreml",
                       revision: "1702fc22e76f203d5ca464cd5d3ef130a45ce2c0",
                       digest: "ab5b234d1bdd53910cc6529f7924d0a826b3dc54d73b2a117e938aa1aefa1201")
        default: nil
        }
    }

    public var fluidModelPresent: Bool {
        guard let model = fluidModel else { return false }
        return model.isPresent(at: model.directory)
    }

    /// The runtime and voice detector that FluidAudio engines share with the
    /// sherpa-onnx ones.
    static func sharedFilesPresent(modelsRoot: URL) -> Bool {
        sherpaLibraryPath(modelsRoot: modelsRoot) != nil && FileManager.default.fileExists(
            atPath: modelsRoot.appendingPathComponent("voice/silero_vad_v5.onnx").path)
    }

    /// The FluidAudio engines that would load now. Hashes every installed
    /// model: call it off the main thread.
    public static func usableFluidEngines(modelsRoot: URL) -> Set<VoiceEngineKind> {
        guard sharedFilesPresent(modelsRoot: modelsRoot) else { return [] }
        return Set(allCases.filter { kind in
            kind.fluidModel.map { $0.isUsable(at: $0.directory) } ?? false
        })
    }

    /// The engines to choose from: a FluidAudio one only when it is usable, or
    /// already selected, so that the picker can show the selection.
    public static func offered(usable: Set<VoiceEngineKind>, selected: VoiceEngineKind) -> [VoiceEngineKind] {
        allCases.filter { !$0.isFluid || usable.contains($0) || $0 == selected }
    }

    // Only the explicit setup command may download. Never replace a shared cache.
    public func installFluidModel() async throws {
        guard let model = fluidModel else { throw SkyfallVoiceError("Expected a FluidAudio engine") }
        try await model.install(at: model.directory)
    }
}

struct FluidModel: Sendable {
    let version: AsrModelVersion
    let repo: String
    let revision: String
    let digest: String
    var directory: URL { AsrModels.defaultCacheDirectory(for: version) }

    /// The files are there; their contents are not checked.
    func isPresent(at root: URL) -> Bool {
        AsrModels.modelsExist(at: root, version: version)
    }

    func isUsable(at root: URL) -> Bool {
        isPresent(at: root) && (try? verify(root)) != nil
    }

    // Fetch files without asking Core ML to open unverified weights.
    func install(at target: URL) async throws {
        let fm = FileManager.default
        if (try? fm.destinationOfSymbolicLink(atPath: target.path)) != nil {
            throw SkyfallVoiceError("Unexpected model link: \(target.path)")
        }
        if fm.fileExists(atPath: target.path) {
            // The contents decide. Another app may have written another marker, or none.
            try verify(target)
            return
        }
        let staging = target.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }
        let staged = staging.appendingPathComponent(target.lastPathComponent)
        let base = URL(string: "https://huggingface.co/\(repo)/resolve/\(revision)/")!
        var paths = ["config.json", "parakeet_v3_vocab.json", "parakeet_vocab.json", "Preprocessor.mlmodelc/metadata.json"]
        for name in ["Decoder", "Encoder", "JointDecisionv3", "Preprocessor"] {
            for file in ["analytics/coremldata.bin", "coremldata.bin", "model.mil", "weights/weight.bin"] {
                paths.append("\(name).mlmodelc/\(file)")
            }
        }
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        for path in paths {
            let destination = staged.appendingPathComponent(path)
            try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            let (file, response) = try await session.download(from: base.appendingPathComponent(path))
            defer { try? fm.removeItem(at: file) }
            guard response.url?.scheme == "https", (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            try fm.moveItem(at: file, to: destination)
        }
        try verify(staged)
        try revision.write(to: staged.appendingPathComponent(".fluidaudio-revision"), atomically: true, encoding: .utf8)
        try fm.moveItem(at: staged, to: target)
    }

    // Hash the sorted manifest of relative paths and individual SHA-256s.
    // Only the SDK's revision marker is outside the upstream model tree.
    static func fingerprint(_ root: URL) throws -> String {
        func hex(_ hash: SHA256.Digest) -> String {
            hash.map { String(format: "%02x", $0) }.joined()
        }
        let fm = FileManager.default
        guard try root.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
            throw SkyfallVoiceError("Unexpected model link: \(root.path)")
        }
        var lines: [String] = []
        for path in try fm.subpathsOfDirectory(atPath: root.path).sorted() {
            let url = root.appendingPathComponent(path)
            let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey])
            guard values.isSymbolicLink != true else { throw SkyfallVoiceError("Unexpected model link: \(url.path)") }
            if values.isDirectory == true || path == ".fluidaudio-revision" { continue }
            guard values.isRegularFile == true else { throw SkyfallVoiceError("Unexpected model file: \(url.path)") }
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            lines.append("\(path):\(hex(SHA256.hash(data: data)))\n")
        }
        return hex(SHA256.hash(data: Data(lines.joined().utf8)))
    }

    func verify(_ root: URL) throws {
        guard try Self.fingerprint(root) == digest else {
            throw SkyfallVoiceError("FluidAudio cache does not match the pinned model revision: \(root.path)")
        }
    }

    func load() async throws -> FluidDecoder {
        try verify(directory)
        // `AsrModels.load` refuses a cache with another revision marker, or none.
        // The contents were verified, so load exactly these files. Never downloads.
        let models = try AsrModels.loadLocal(from: directory, version: version,
                                             encoderComputeUnits: .cpuAndNeuralEngine)
        let manager = AsrManager(config: .default)
        try await manager.loadModels(models)
        let hint = version == .phonon2 ? Language.english : Language(rawValue: VoiceSettings().fluidLanguage)
        return FluidDecoder(manager, language: hint, redux: version == .redux)
    }
}

// Actor reentrancy alone does not serialize asynchronous partial and final decodes.
actor FluidDecoder {
    private let manager: AsrManager
    private var tail: Task<Void, Never>?

    private let language: Language?
    private let redux: Bool

    /// FluidAudio refuses less than 300 ms, and a short "yes" or "stop" is less.
    static let minimumSamples = 4800

    static func padded(_ samples: [Float], redux: Bool = false) -> [Float] {
        // On the voice bench only Redux benefited from a 500 ms margin at both ends.
        if redux {
            let margin = [Float](repeating: 0, count: 8_000)
            return margin + samples + margin
        }
        guard samples.count < minimumSamples else { return samples }
        return samples + [Float](repeating: 0, count: minimumSamples - samples.count)
    }

    static func hint(for locale: String) -> Language? {
        guard let code = Locale(identifier: locale).language.languageCode?.identifier else { return nil }
        return Language(rawValue: code)
    }

    init(_ manager: AsrManager, language: Language?, redux: Bool) {
        self.redux = redux
        self.manager = manager
        self.language = language
    }

    func transcribe(_ samples: [Float]) async throws -> String {
        let previous = tail
        let task = Task { [manager, language, redux] in
            await previous?.value
            var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
            return try await manager.transcribe(Self.padded(samples, redux: redux), decoderState: &state, language: language).text
        }
        tail = Task { _ = await task.result }
        return try await task.value
    }
}

// The synchronous Sherpa recognizer has one native handle. Partials and
// finals run in separate tasks and must never use that handle concurrently.
private actor SherpaDecoder {
    let engine: VoiceEngine

    init(_ engine: VoiceEngine) { self.engine = engine }

    func decode(_ samples: [Float]) throws -> String {
        try engine.recognizer.transcribe(samples)
    }
}

// The session owns the segmenter. Only the decode closure crosses queues.
final class SegmentedEngine: @unchecked Sendable {
    let segmenter: SpeechSegmenter
    let transcribe: @Sendable ([Float]) async throws -> String

    init(segmenter: SpeechSegmenter, transcribe: @escaping @Sendable ([Float]) async throws -> String) {
        self.segmenter = segmenter
        self.transcribe = transcribe
    }

    init(kind: VoiceEngineKind, root: URL, silenceMs: Double) async throws {
        if let model = kind.fluidModel {
            let library = try VoiceEngine.loadLibrary(root)
            segmenter = try VoiceEngine.makeSegmenter(library, root, silenceMs)
            let decoder = try await model.load()
            transcribe = { try await decoder.transcribe($0) }
        } else {
            guard let model = kind.sherpaModel else {
                throw SkyfallVoiceError("Expected a segmented speech engine")
            }
            let engine = try VoiceEngine(modelsRoot: root, silenceMs: silenceMs, model: model)
            segmenter = engine.segmenter
            let decoder = SherpaDecoder(engine)
            transcribe = { try await decoder.decode($0) }
        }
    }
}
