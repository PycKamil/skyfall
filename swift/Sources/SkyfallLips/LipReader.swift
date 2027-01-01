import Foundation
import MLX

// ---------------------------------------------------------------------------
// LipReader — FLARE on this Mac: the mouth crops of one hold in, text out,
// and learning one face from its practice clips. No picture leaves the Mac.
// ---------------------------------------------------------------------------

/// Where lip reading keeps its files.
public struct LipFiles: Sendable {
    public let folder: URL

    /// `~/Library/Application Support/Skyfall/lips` by default.
    public init(folder: URL? = nil) {
        self.folder = folder ?? (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support"))
            .appendingPathComponent("Skyfall/lips", isDirectory: true)
    }

    package var model: URL { folder.appendingPathComponent("flare-large.safetensors") }
    /// What was learnt from this face.
    package var learnt: URL { folder.appendingPathComponent("learnt.safetensors") }
    var practice: URL { folder.appendingPathComponent("practice", isDirectory: true) }

    /// Only its owner can look into the folder.
    func prepare() throws {
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
    }

    static func resource(_ name: String) throws -> URL {
        guard let url = Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Resources") else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: name])
        }
        return url
    }
}

/// Why it could not. The words are in SkyfallL10n.
public enum LipProblem: Error, Equatable, Sendable {
    case noModel, noSpace, noCamera, cameraDenied, noFace, tooShort, nothingRead
    case failed(String)

    init(_ error: any Error) {
        self = switch error {
        case let problem as LipProblem: problem
        case LipCamError.noCamera, LipCamError.configurationFailed, LipCamError.cancelled: .noCamera
        case LipCamError.cameraDenied: .cameraDenied
        case let error as FlareError: .failed(error.description)
        default: .failed(error.localizedDescription)
        }
    }
}

public struct Lesson: Sendable, Equatable {
    /// Share of words right on the test sentences, before and after, in percent.
    public var before: Double, after: Double
    /// False: it read no better than before, so the earlier state stays.
    public var kept: Bool

    public init(before: Double, after: Double, kept: Bool) {
        (self.before, self.after, self.kept) = (before, after, kept)
    }
}

/// It loads for the first clip and is let go after a while without one: it takes about 2 GB.
public actor LipReader {
    private var flare: Flare?
    private var adapters: Adapters?
    private var letGo: Task<Void, Never>?
    private let files: LipFiles
    private let idle: Duration

    public init(files: LipFiles = LipFiles(), idle: Duration = .seconds(300)) {
        (self.files, self.idle) = (files, idle)
    }

    private func loaded() throws -> Flare {
        letGo?.cancel()
        letGo = Task { [idle] in
            do { try await Task.sleep(for: idle) } catch { return }
            self.unload()
        }
        if let flare { return flare }
        guard FileManager.default.fileExists(atPath: files.model.path) else { throw LipProblem.noModel }
        // Without a limit it keeps every buffer it ever used: over 4 GB after a few clips.
        Memory.cacheLimit = 256 << 20
        let new = try Flare(model: files.model)
        if FileManager.default.fileExists(atPath: files.learnt.path) { adapters = try AdapterFile.load(files.learnt, for: new) }
        flare = new
        return new
    }

    func unload() {
        letGo?.cancel()
        flare = nil
        adapters = nil
        Memory.clearCache()
    }

    /// Loads ahead of the first clip, so that it does not wait.
    func warm() { _ = try? loaded() }

    /// What `clip` may say, best first; empty when nothing can be made of it.
    func read(_ clip: LipClip) throws -> [LipGuess] {
        try Self.read(clip.frames, clip.count, try loaded(), adapters)
    }

    private static let vocab = Result { try Vocab(contentsOf: LipFiles.resource("vocab.txt")) }

    private static func picture(_ mouth: [UInt8], _ frames: Int, _ how: Variation) -> MLXArray {
        MLXArray(how.stream(mouth, frames: frames), [frames, 88, 88])
    }

    private static func read(_ mouth: [UInt8], _ frames: Int, _ flare: Flare, _ adapters: Adapters?) throws -> [LipGuess] {
        guard frames > 0, mouth.count == frames * 96 * 96 else { throw FlareError("a clip of the wrong size") }
        let vocab = try vocab.get()
        let encoded = flare.encoderLayers(flare.encoderInput(picture(mouth, frames, .plain)), adapters: adapters)
        let memory = flare.memory(encoded)
        let found = beamSearch(maxLen: frames) { flare.nextLogProbs($0, memory: memory) }
            .map { LipGuess(text: vocab.decode(tokens: $0.tokens), score: Double($0.score)) }
        return Array(found.filter { !$0.text.isEmpty }.prefix(5))
    }

    /// Learns from the "train" clips, then reads the "test" clips. What was learnt is kept only when that got no worse.
    func learn(from clips: [PracticeClip], rounds: Int = 8, seed: UInt64 = 0,
               progress: @Sendable (Double) -> Void = { _ in }) throws -> Lesson {
        let train = clips.filter { $0.set == "train" }, test = clips.filter { $0.set == "test" }
        guard train.count >= 10, !test.isEmpty else { throw FlareError("there are not enough recordings yet") }
        let flare = try loaded()
        func score(_ adapters: Adapters?) throws -> Score {
            SkyfallLips.score(try test.map { ($0.text, try Self.read($0.mouth, $0.frames, flare, adapters).first?.text ?? "") })
        }
        let before = try score(adapters)
        let tokenizer = try Tokenizer(model: LipFiles.resource("spm_unigram1000.model"), dictionary: LipFiles.resource("dict.wrd.txt"))
        let tokens = train.map { tokenizer.encode($0.text) }
        var random = SplitMix64(seed: seed)
        let trainer = Trainer(flare: flare, seed: seed)
        for round in 0..<rounds {
            for (n, i) in train.indices.shuffled(using: &random).enumerated() {
                try Task.checkCancellation()
                let how = Variation(frames: train[i].frames, using: &random)
                let loss = trainer.step(.init(lip: Self.picture(train[i].mouth, train[i].frames, how), tokens: tokens[i]))
                guard loss.isFinite else { throw FlareError("learning went wrong at \(train[i].id)") }
                progress(Double(round * train.count + n + 1) / Double(rounds * train.count))
            }
        }
        let after = try score(trainer.adapters)
        let kept = after.errors <= before.errors
        if kept {
            try files.prepare()
            try AdapterFile.save(trainer.adapters, to: files.learnt)
            adapters = trainer.adapters
        }
        Memory.clearCache()
        return Lesson(before: before.right, after: after.right, kept: kept)
    }
}
