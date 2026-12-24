import CryptoKit
import Foundation
// ---------------------------------------------------------------------------
// Round 10 phase 3: the vision cache. A screenshot whose hash matches the
// cached one needs no new grounding work while the screen region is
// unchanged: the ground point (and the vision answer) are reused instead of
// paying capture + prefill + generate again.
// ---------------------------------------------------------------------------
public final class VisionCache: @unchecked Sendable {
    private let lock = NSLock()
    private let capacity: Int
    private var groundOrder: [String] = []
    private var groundEntries: [String: GroundPoint] = [:]
    private var answerOrder: [String] = []
    private var answerEntries: [String: AnswerResult] = [:]

    public init(capacity: Int = 32) {
        self.capacity = max(1, capacity)
    }

    /// The cache key of one screenshot and target: the SHA-256 of the image
    /// bytes (a live frame hashes its downscaled JPEG) plus the target.
    public static func key(imagePath: URL, target: String) throws -> String {
        key(imageData: try Data(contentsOf: imagePath), target: target)
    }

    /// The same key directly from in-memory JPEG bytes, avoiding a disk read.
    public static func key(imageData: Data, target: String) -> String {
        let digest = SHA256.hash(data: imageData)
        let hash = digest.map { String(format: "%02x", $0) }.joined()
        return "\(hash)|\(target)"
    }

    /// The ground point cached for `key`, nil on a miss.
    public func ground(_ key: String) -> GroundPoint? {
        lock.lock(); defer { lock.unlock() }
        guard let value = groundEntries[key] else { return nil }
        touch(key, order: &groundOrder)
        return value
    }

    /// Cache the ground point of `key`.
    public func storeGround(_ key: String, _ point: GroundPoint) {
        lock.lock(); defer { lock.unlock() }
        store(key, value: point, order: &groundOrder, entries: &groundEntries)
    }

    /// The vision answer cached for `key`, nil on a miss.
    public func answer(_ key: String) -> AnswerResult? {
        lock.lock(); defer { lock.unlock() }
        guard let value = answerEntries[key] else { return nil }
        touch(key, order: &answerOrder)
        return value
    }

    /// Cache the vision answer of `key`.
    public func storeAnswer(_ key: String, _ value: AnswerResult) {
        lock.lock(); defer { lock.unlock() }
        store(key, value: value, order: &answerOrder, entries: &answerEntries)
    }

    private func touch(_ key: String, order: inout [String]) {
        if let index = order.firstIndex(of: key) {
            order.remove(at: index)
        }
        order.append(key)
    }

    private func store<V>(_ key: String, value: V, order: inout [String], entries: inout [String: V]) {
        entries[key] = value
        touch(key, order: &order)
        while order.count > capacity {
            let evicted = order.removeFirst()
            entries.removeValue(forKey: evicted)
        }
    }
}