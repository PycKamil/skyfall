import Foundation
import Testing
@testable import SkyfallLips

struct FakeWeights: ByteSource {
    let data: Data
    /// Fails after so many requests, like a connection that drops.
    var limit = Int.max
    let count = Counter()
    final class Counter: @unchecked Sendable { var n = 0 }
    func bytes(_ range: Range<Int>) async throws -> Data {
        count.n += 1
        guard count.n <= limit else { throw URLError(.networkConnectionLost) }
        return data.subdata(in: range)
    }
}

/// A checkpoint as torch writes one, with two tensors that are wanted, one that is not, and an object of the training program.
func checkpoint() -> Data {
    var pickle = Data([0x80, 2, 0x7D, 0x28])
    func text(_ s: String) { pickle += [0x58] + withUnsafeBytes(of: UInt32(s.utf8.count).littleEndian) { Data($0) } + Data(s.utf8) }
    func global(_ a: String, _ b: String) { pickle += Data("c\(a)\n\(b)\n".utf8) }
    text("args"); global("argparse", "Namespace"); pickle += [0x29, 0x81, 0x7D, 0x28]; text("x"); pickle += [0x4B, 1, 0x75, 0x62]
    text("model"); pickle += [0x7D, 0x28]
    for (key, slot) in [("decoder.layer_norm.weight", "0"), ("encoder.w2v_model.layer_norm.bias", "1"), ("encoder.audio.weight", "2")] {
        text(key)
        global("torch._utils", "_rebuild_tensor_v2")
        pickle += [0x28, 0x28]; text("storage"); global("torch", "FloatStorage"); text(slot); text("cpu"); pickle += [0x4B, 2, 0x74, 0x51]
        pickle += [0x4B, 0, 0x4B, 2, 0x85, 0x4B, 1, 0x85, 0x89, 0x7D, 0x74, 0x52]
    }
    pickle += [0x75, 0x75, 0x2E]
    func floats(_ v: [Float]) -> Data { v.withUnsafeBytes { Data($0) } }
    var zip = Data(), directory = Data(), n: UInt16 = 0
    func little<T: FixedWidthInteger>(_ x: T) -> Data { withUnsafeBytes(of: x.littleEndian) { Data($0) } }
    for (name, body) in [("a/data.pkl", pickle), ("a/data/0", floats([1, 2])), ("a/data/1", floats([0.5, -3])), ("a/data/2", floats([9, 9]))] {
        let at = zip.count, end = at + 30 + name.utf8.count, pad = FarZip.aligned(end) - end
        let common = little(UInt16(0)) + little(UInt16(0x808)) + little(UInt16(0)) + little(UInt32(0)) + little(UInt32(0))
            + little(UInt32(body.count)) + little(UInt32(body.count)) + little(UInt16(name.utf8.count))
        zip += little(UInt32(0x0403_4b50)) + common + little(UInt16(pad)) + Data(name.utf8) + Data(count: pad) + body
        directory += little(UInt32(0x0201_4b50)) + little(UInt16(0)) + common + little(UInt16(0)) + Data(count: 10) + little(UInt32(at)) + Data(name.utf8)
        n += 1
    }
    let at = zip.count
    zip += directory + little(UInt32(0x0605_4b50)) + Data(count: 4) + little(n) + little(n) + little(UInt32(directory.count)) + little(UInt32(at)) + little(UInt16(0))
    return zip
}

@Suite final class WeightsFetchTests {
    private let data = checkpoint()
    private let out = FileManager.default.temporaryDirectory.appendingPathComponent("lips-\(UUID().uuidString).safetensors")

    deinit {
        for end in ["", ".part", ".part.done"] { try? FileManager.default.removeItem(atPath: out.path + end) }
    }

    @Test func takesOnlyWhatIsNeeded() async throws {
        let fetch = WeightsFetch(source: FakeWeights(data: data), size: data.count)
        #expect(try await fetch.plan().map(\.name) == ["decoder.layer_norm.weight", "encoder.layer_norm.bias"])
        try await fetch.run(to: out, sha256: nil)
        let file = try Data(contentsOf: out)
        let values = file.suffix(8).withUnsafeBytes { raw in (0..<4).map { raw.loadUnaligned(fromByteOffset: 2 * $0, as: Float16.self) } }
        #expect(values == [1, 2, 0.5, -3])
        #expect(!FileManager.default.fileExists(atPath: out.path + ".part"))
        try await fetch.run(to: out, sha256: try Safetensors.sha256(of: out))
    }

    @Test func aWrongChecksumLeavesNothing() async throws {
        let fetch = WeightsFetch(source: FakeWeights(data: data), size: data.count)
        await #expect(throws: FlareError.self) { try await fetch.run(to: out, sha256: "00") }
        #expect(!FileManager.default.fileExists(atPath: out.path) && !FileManager.default.fileExists(atPath: out.path + ".part"))
    }

    @Test func goesOnAfterAnInterruption() async throws {
        await #expect(throws: URLError.self) {
            try await WeightsFetch(source: FakeWeights(data: data, limit: 2), size: data.count).run(to: out, sha256: nil)
        }
        #expect(!FileManager.default.fileExists(atPath: out.path))
        try await WeightsFetch(source: FakeWeights(data: data), size: data.count).run(to: out, sha256: nil)
        #expect(FileManager.default.fileExists(atPath: out.path))
    }

    @Test func neighboursGoTogether() {
        func wanted(_ r: Range<Int>) -> Wanted { Wanted(name: "\(r)", shape: [r.count / 4], source: r, isFloat: true) }
        let runs = WeightsFetch.runs([wanted(0..<40), wanted(64..<104), wanted(1000..<1040), wanted(1040..<1200)], most: 150, gap: 64)
        #expect(runs.map(\.bytes) == [0..<104, 1000..<1040, 1040..<1200])
    }
}
