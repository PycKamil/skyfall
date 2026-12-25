import CryptoKit
import Foundation
import SkyfallCore

// ---------------------------------------------------------------------------
// ModelFeed — the list of language models that can replace the installed one
//
// A small file next to the models on Hugging Face, so a new model needs no new
// app. It says which file to download and run, so it counts only with the
// signature of the key whose public half is in the app's Info.plist: whoever
// gets into the model repository still cannot hand Skyfall a model.
// scripts/model_feed.swift writes it.
// ---------------------------------------------------------------------------

public struct ModelRelease: Codable, Equatable, Sendable {
    /// Only goes up. To take 1.1 back, offer the file of 1.0 as 1.2.
    public var version: String
    /// `LITERT_MODEL_FILENAME` of the apps it is for. A model is trained on the
    /// app's prompts: when those change so that it no longer fits, the next
    /// model gets a new file name, and older apps pass over it.
    public var file: String
    public var url: String
    public var sha256: String
    public var bytes: Int64
    /// What is better, one sentence for each interface language ("en" at least).
    public var notes: [String: String]
    public var secondOpinionThreshold: Double?

    public init(
        version: String, file: String, url: String, sha256: String, bytes: Int64,
        notes: [String: String], secondOpinionThreshold: Double? = nil
    ) {
        self.version = version
        self.file = file
        self.url = url
        self.sha256 = sha256
        self.bytes = bytes
        self.notes = notes
        self.secondOpinionThreshold = secondOpinionThreshold
    }

    var installed: InstalledModel {
        InstalledModel(
            version: version, url: url, sha256: sha256, bytes: bytes, secondOpinionThreshold: secondOpinionThreshold
        )
    }
}

public struct ModelFeed: Sendable {
    public enum FeedError: Error, Equatable { case unreadable, wrongSignature }

    private struct Envelope: Codable {
        var models: Data
        var signature: Data
    }

    static let maxBytes = 256 * 1024

    var key: Curve25519.Signing.PublicKey
    var load: @Sendable () async throws -> Data

    public init(key: Curve25519.Signing.PublicKey, load: @escaping @Sendable () async throws -> Data) {
        self.key = key
        self.load = load
    }

    /// From the app's Info.plist; nil without a key: then nothing is asked for.
    public init?(bundle: Bundle = .main) {
        guard let address = bundle.object(forInfoDictionaryKey: "SkyfallModelFeed") as? String,
              let url = URL(string: address),
              let text = bundle.object(forInfoDictionaryKey: "SkyfallModelFeedKey") as? String,
              let raw = Data(base64Encoded: text), !raw.isEmpty,
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: raw)
        else { return nil }
        self.init(key: key) {
            let session = URLSession(configuration: .ephemeral)
            defer { session.finishTasksAndInvalidate() }
            let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
            let (data, response) = try await session.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw FeedError.unreadable }
            return data
        }
    }

    /// The newest model this app can run, if it is newer than the installed one.
    func newest(after installed: String, file: String = LITERT_MODEL_FILENAME) async throws -> ModelRelease? {
        try Self.read(await load(), key: key)
            .filter { $0.file == file && InstalledModel.isNewer($0.version, than: installed) }
            .max { InstalledModel.isNewer($1.version, than: $0.version) }
    }

    static func read(_ data: Data, key: Curve25519.Signing.PublicKey) throws -> [ModelRelease] {
        guard data.count <= maxBytes, let envelope = try? JSONDecoder().decode(Envelope.self, from: data)
        else { throw FeedError.unreadable }
        guard key.isValidSignature(envelope.signature, for: envelope.models) else { throw FeedError.wrongSignature }
        guard let models = try? JSONDecoder().decode([ModelRelease].self, from: envelope.models)
        else { throw FeedError.unreadable }
        return models
    }
}
