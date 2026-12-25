import CoreGraphics
import Foundation
import Testing
@testable import SkyfallCore

@Suite struct VisionCacheTests {
    @Test("Bounded LRU ground cache retains multiple targets, promotes hits, and evicts oldest")
    func groundCacheLRU() {
        let cache = VisionCache(groundCapacity: 2, answerCapacity: 2, ocrCapacity: 2)
        let p1 = GroundPoint(y: 100, x: 200, raw: "p1")
        let p2 = GroundPoint(y: 300, x: 400, raw: "p2")
        let p3 = GroundPoint(y: 500, x: 600, raw: "p3")

        cache.storeGround("k1", p1)
        cache.storeGround("k2", p2)
        // Touch k1 so k2 becomes the least-recently used entry.
        #expect(cache.ground("k1")?.raw == "p1")
        cache.storeGround("k3", p3)

        #expect(cache.ground("k1")?.raw == "p1")
        #expect(cache.ground("k2") == nil)
        #expect(cache.ground("k3")?.raw == "p3")
    }

    @Test("Bounded LRU answer and OCR caches evict oldest entries independently")
    func answerAndOcrCacheLRU() {
        let cache = VisionCache(groundCapacity: 2, answerCapacity: 2, ocrCapacity: 2)
        cache.storeAnswer("a1", AnswerResult(text: "one", firstTokenMs: 1, totalMs: 2))
        cache.storeAnswer("a2", AnswerResult(text: "two", firstTokenMs: 1, totalMs: 2))
        #expect(cache.answer("a1")?.text == "one")
        cache.storeAnswer("a3", AnswerResult(text: "three", firstTokenMs: 1, totalMs: 2))
        #expect(cache.answer("a1")?.text == "one")
        #expect(cache.answer("a2") == nil)
        #expect(cache.answer("a3")?.text == "three")

        let l1 = [ScreenLine(text: "Save", frame: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.05))]
        let l2 = [ScreenLine(text: "Cancel", frame: CGRect(x: 0.4, y: 0.1, width: 0.2, height: 0.05))]
        let l3 = [ScreenLine(text: "Open", frame: CGRect(x: 0.7, y: 0.1, width: 0.2, height: 0.05))]
        cache.storeOcrLines(l1, forImageKey: "img1")
        cache.storeOcrLines(l2, forImageKey: "img2")
        #expect(cache.ocrLines(forImageKey: "img1")?.first?.text == "Save")
        cache.storeOcrLines(l3, forImageKey: "img3")
        #expect(cache.ocrLines(forImageKey: "img1")?.first?.text == "Save")
        #expect(cache.ocrLines(forImageKey: "img2") == nil)
        #expect(cache.ocrLines(forImageKey: "img3")?.first?.text == "Open")
    }

    @Test("ocrKey scopes cached OCR lines by crop region so window movement misses cache")
    func ocrKeyScoping() {
        let full = VisionCache.ocrKey(imageKey: "abc", cropRegion: nil)
        let cropA = VisionCache.ocrKey(imageKey: "abc", cropRegion: CGRect(x: 0.1, y: 0.2, width: 0.5, height: 0.6))
        let cropB = VisionCache.ocrKey(imageKey: "abc", cropRegion: CGRect(x: 0.2, y: 0.2, width: 0.5, height: 0.6))
        #expect(full == "abc")
        #expect(cropA != full)
        #expect(cropA != cropB)
        #expect(VisionCache.ocrKey(imageKey: "abc", cropRegion: .null) == "abc")
    }

    @Test("Fast SHA-256 hex digest matches key(imagePath:target:) and returns nil for missing files")
    func sha256HexKey() throws {
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("vision-cache-test-\(UUID().uuidString).bin")
        defer { try? FileManager.default.removeItem(at: temp) }
        try Data("skyfall".utf8).write(to: temp)

        let imageKey = try #require(VisionCache.imageKey(imagePath: temp))
        #expect(imageKey.count == 64)
        #expect(imageKey.allSatisfy { "0123456789abcdef".contains($0) })
        #expect(try VisionCache.key(imagePath: temp, target: "Save") == "\(imageKey)|Save")
        #expect(VisionCache.imageKey(imagePath: temp.appendingPathComponent("missing")) == nil)
    }

    @Test("readScreenTextResult returns nil for unreadable files so failures are not cached")
    func missingImageReturnsNil() {
        let missing = FileManager.default.temporaryDirectory
            .appendingPathComponent("missing-\(UUID().uuidString).png")
        #expect(readScreenTextResult(missing) == nil)
    }
}
