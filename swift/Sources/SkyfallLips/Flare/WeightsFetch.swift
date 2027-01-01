import CryptoKit
import Foundation

/// The authors publish FLARE as a 4.8 GB training checkpoint: a zip of uncompressed entries. Only a third of it is the
/// network. This asks the server for just those bytes and writes them as half-precision safetensors (0.8 GB).
/// The checkpoint is a pickle; it is read as data by `Pickle`, and nothing in it is ever run.
enum FlareSource {
    static let url = URL(string: "https://huggingface.co/Anony94/FLARE-checkpoints/resolve/6187ad650dc1786a8efc8b6bfbee37bbf62c4b2e/exp_22_2_large/finetuned/checkpoints/checkpoint_last.pt")!
    static let size = 4_847_720_701
    /// The checksum of the finished file.
    static let sha256 = "ebc080e5ed8530ba4b52c54001f1352ca53f587e4b29f4adcfc875631dc21e48"

    /// The names in the checkpoint and here; everything else in it is left out.
    static let prefixes = [
        ("encoder.w2v_model.feature_extractor_video_face.", "encoder.face."),
        ("encoder.w2v_model.feature_extractor_video_lip.", "encoder.lip."),
        ("encoder.w2v_model.layer_norm.", "encoder.layer_norm."),
        ("encoder.w2v_model.post_extract_proj.", "encoder.post_extract_proj."),
        ("encoder.w2v_model.encoder.layers.", "encoder.layers."),
        ("decoder.embed_tokens.", "decoder.embed_tokens."), ("decoder.layers.", "decoder.layers."),
        ("decoder.layer_norm.", "decoder.layer_norm."),
    ]
    static func name(_ key: String) -> String? {
        prefixes.first { key.hasPrefix($0.0) }.map { $0.1 + key.dropFirst($0.0.count) }
    }
}

/// Some bytes of a file that may be far away.
protocol ByteSource: Sendable {
    func bytes(_ range: Range<Int>) async throws -> Data
}

struct WebFile: ByteSource {
    let url: URL
    private let session: URLSession

    init(_ url: URL) {
        self.url = url
        let how = URLSessionConfiguration.ephemeral
        how.timeoutIntervalForRequest = 60
        session = URLSession(configuration: how)
    }

    /// Tries a dropped connection again; a server that sends something else than the asked bytes is an error at once.
    func bytes(_ range: Range<Int>) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue("bytes=\(range.lowerBound)-\(range.upperBound - 1)", forHTTPHeaderField: "Range")
        for attempt in 0... {
            do {
                let (data, answer) = try await session.data(for: request)
                let status = (answer as? HTTPURLResponse)?.statusCode ?? 0
                if status >= 500, attempt < 4 { throw URLError(.badServerResponse) }
                guard status == 206, data.count == range.count else {
                    throw FlareError("the download server answered \(status) with \(data.count) bytes instead of \(range.count)")
                }
                return data
            } catch let error as URLError where attempt < 4 && error.code != .cancelled {
                try await Task.sleep(for: .seconds(1 << attempt))
            }
        }
        throw URLError(.unknown)
    }
}

/// One tensor to copy: where it is in the checkpoint and how it is called here.
struct Wanted: Sendable, Equatable {
    let name: String, shape: [Int], source: Range<Int>, isFloat: Bool
    var count: Int { shape.reduce(1, *) }
}

struct WeightsFetch: Sendable {
    let source: any ByteSource, size: Int

    init(source: any ByteSource, size: Int) { (self.source, self.size) = (source, size) }

    /// What to copy, in the order it lies in the checkpoint.
    func plan() async throws -> [Wanted] {
        let tailStart = max(0, size - 1 << 19), tail = try await source.bytes(tailStart..<size)
        let entries = try FarZip.entries(tail: tail, at: tailStart)
        guard let pickleName = entries.keys.first(where: { $0.hasSuffix("/data.pkl") }) else { throw FlareError("no data.pkl") }
        let pickled = entries[pickleName]!
        var pickle = Pickle(try await source.bytes(pickled.dataStart ..< pickled.dataStart + pickled.size))
        guard case .dict(let top) = try pickle.load(), case .dict(let model)? = top.items["model"] else {
            throw FlareError("no 'model' dictionary")
        }
        let folder = pickleName.dropLast("data.pkl".count) + "data/"
        var found: [(name: String, entry: FarZip.Entry, tensor: Pickle.Tensor)] = []
        for (key, value) in model.items {
            guard let name = FlareSource.name(key), case .tensor(let tensor) = value else { continue }
            guard tensor.storage.type != .half, let entry = entries[folder + tensor.storage.key] else {
                throw FlareError("\(key) is not as expected")
            }
            found.append((name, entry, tensor))
        }
        guard !found.isEmpty else { throw FlareError("no FLARE weights in the checkpoint") }
        found.sort { $0.entry.header < $1.entry.header }
        var wanted: [Wanted] = []
        for item in found {
            let kind = item.tensor.storage.type
            let begin = item.entry.dataStart + item.tensor.offset * kind.size
            let range = begin ..< begin + item.tensor.shape.reduce(1, *) * kind.size
            guard range.upperBound <= item.entry.dataStart + item.entry.size else { throw FlareError("\(item.name) lies outside its storage") }
            wanted.append(Wanted(name: item.name, shape: item.tensor.shape, source: range, isFloat: kind == .float))
        }
        return wanted
    }

    /// What there is of a download that was stopped half way.
    static func part(of out: URL) -> URL { out.appendingPathExtension("part") }

    /// Fetches what is missing and moves the finished file to `out`. Stopped half way it goes on from there.
    /// `progress` gets a fraction from 0 to 1.
    func run(to out: URL, sha256: String?, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        let wanted = try await plan()
        let (header, places) = Safetensors.layout(wanted.map { ($0.name, $0.shape, $0.isFloat) })
        let part = Self.part(of: out), journal = out.appendingPathExtension("part.done")
        let files = FileManager.default
        let total = places.values.map(\.upperBound).max()!
        var done = Int((try? String(contentsOf: journal, encoding: .utf8)) ?? "") ?? 0
        if (try? files.attributesOfItem(atPath: part.path)[.size] as? Int) != total { done = 0 }
        if done == 0 {
            guard files.createFile(atPath: part.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        }
        let file = try FileHandle(forUpdating: part)
        defer { try? file.close() }
        if done == 0 {
            try file.truncate(atOffset: UInt64(total))
            try file.seek(toOffset: 0) // truncate moves to the end
            try file.write(contentsOf: header)
        }
        let runs = Self.runs(wanted), all = runs.reduce(0) { $0 + $1.bytes.count }
        var fetched = runs.prefix(done).reduce(0) { $0 + $1.bytes.count }
        progress(Double(fetched) / Double(all))
        for (i, run) in runs.enumerated().dropFirst(done) {
            try Task.checkCancellation()
            let bytes = try await source.bytes(run.bytes)
            for tensor in run.tensors {
                let from = tensor.source.lowerBound - run.bytes.lowerBound
                let piece = bytes.subdata(in: from ..< from + tensor.source.count)
                try file.seek(toOffset: UInt64(places[tensor.name]!.lowerBound))
                try file.write(contentsOf: tensor.isFloat ? Safetensors.halved(piece) : piece)
            }
            try file.synchronize()
            try "\(i + 1)".write(to: journal, atomically: true, encoding: .utf8)
            fetched += run.bytes.count
            progress(Double(fetched) / Double(all))
        }
        try file.close()
        if let sha256, try Safetensors.sha256(of: part) != sha256 {
            try? files.removeItem(at: part)
            try? files.removeItem(at: journal)
            throw FlareError("the download does not match its checksum; try again")
        }
        _ = try? files.removeItem(at: out)
        try files.moveItem(at: part, to: out)
        try? files.removeItem(at: journal)
    }

    /// Neighbours are fetched together, up to 32 MB at a time.
    static func runs(_ wanted: [Wanted], most: Int = 32 << 20, gap: Int = 1 << 16) -> [(bytes: Range<Int>, tensors: [Wanted])] {
        var runs: [(bytes: Range<Int>, tensors: [Wanted])] = []
        for tensor in wanted {
            if let last = runs.last, tensor.source.lowerBound >= last.bytes.upperBound,
               tensor.source.lowerBound - last.bytes.upperBound <= gap, tensor.source.upperBound - last.bytes.lowerBound <= most {
                runs[runs.count - 1] = (last.bytes.lowerBound ..< tensor.source.upperBound, last.tensors + [tensor])
            } else {
                runs.append((tensor.source, [tensor]))
            }
        }
        return runs
    }
}

/// The directory at the end of a zip file, also of one over 4 GB. Only that end is at hand.
enum FarZip {
    struct Entry { var header: Int, size: Int, dataStart: Int }

    static func entries(tail: Data, at base: Int) throws -> [String: Entry] {
        var end = tail.count - 22
        while end >= 0, try tail.little(end, UInt32.self) != 0x0605_4b50 { end -= 1 }
        guard end >= 0 else { throw FlareError("not a zip file, or cut off") }
        var count = Int(try tail.little(end + 10, UInt16.self)), at = Int(try tail.little(end + 16, UInt32.self))
        if count == 0xFFFF || at == 0xFFFF_FFFF {
            let far = Int(try tail.little(end - 20 + 8, UInt64.self)) - base
            guard far >= 0, try tail.little(far, UInt32.self) == 0x0606_4b50 else { throw FlareError("bad zip64 end") }
            count = Int(try tail.little(far + 32, UInt64.self))
            at = Int(try tail.little(far + 48, UInt64.self))
        }
        at -= base
        guard at >= 0 else { throw FlareError("the zip directory is longer than expected") }
        var entries: [String: Entry] = [:]
        for _ in 0..<count {
            guard try tail.little(at, UInt32.self) == 0x0201_4b50, try tail.little(at + 10, UInt16.self) == 0 else {
                throw FlareError("bad zip directory")
            }
            let packed = try tail.little(at + 20, UInt32.self)
            var size = Int(try tail.little(at + 24, UInt32.self)), header = Int(try tail.little(at + 42, UInt32.self))
            let nameLength = Int(try tail.little(at + 28, UInt16.self)), extra = Int(try tail.little(at + 30, UInt16.self))
            let name = String(decoding: tail[tail.startIndex + at + 46 ..< tail.startIndex + at + 46 + nameLength], as: UTF8.self)
            var field = at + 46 + nameLength
            let extraEnd = field + extra
            while field + 4 <= extraEnd {
                let id = try tail.little(field, UInt16.self), length = Int(try tail.little(field + 2, UInt16.self))
                if id == 1 {
                    var value = field + 4
                    if size == 0xFFFF_FFFF { size = Int(try tail.little(value, UInt64.self)); value += 8 }
                    if packed == 0xFFFF_FFFF { value += 8 }
                    if header == 0xFFFF_FFFF { header = Int(try tail.little(value, UInt64.self)) }
                }
                field += 4 + length
            }
            // torch lines every entry's bytes up to 64 and fills the local header for that.
            entries[name] = Entry(header: header, size: size, dataStart: aligned(header + 30 + nameLength))
            at = extraEnd + Int(try tail.little(at + 32, UInt16.self))
        }
        return entries
    }

    /// The padding is an extra field, whose own four bytes always come before the padding.
    static func aligned(_ end: Int) -> Int { (end + 4 + 63) / 64 * 64 }
}

/// The format of the finished file: a length, a JSON header, the bytes.
enum Safetensors {
    /// Sorted by name, so the same weights always give the same file.
    static func layout(_ tensors: [(name: String, shape: [Int], isFloat: Bool)]) -> (header: Data, places: [String: Range<Int>]) {
        var at = 0, parts: [String] = [], places: [String: Range<Int>] = [:]
        for t in tensors.sorted(by: { $0.name < $1.name }) {
            let size = t.shape.reduce(1, *) * (t.isFloat ? 2 : 8)
            parts.append("\"\(t.name)\":{\"dtype\":\"\(t.isFloat ? "F16" : "I64")\",\"shape\":[\(t.shape.map(String.init).joined(separator: ","))],\"data_offsets\":[\(at),\(at + size)]}")
            places[t.name] = at ..< at + size
            at += size
        }
        var json = "{" + parts.joined(separator: ",") + "}"
        while (json.utf8.count + 8) % 64 != 0 { json += " " }
        let length = withUnsafeBytes(of: UInt64(json.utf8.count).littleEndian) { Data($0) }
        let start = 8 + json.utf8.count
        return (length + Data(json.utf8), places.mapValues { $0.lowerBound + start ..< $0.upperBound + start })
    }

    static func halved(_ data: Data) -> Data {
        data.withUnsafeBytes { raw in
            var out = [Float16](repeating: 0, count: raw.count / 4)
            for i in out.indices { out[i] = Float16(raw.loadUnaligned(fromByteOffset: 4 * i, as: Float.self)) }
            return out.withUnsafeBytes { Data($0) }
        }
    }

    static func sha256(of url: URL) throws -> String {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var hash = SHA256()
        while let piece = try file.read(upToCount: 16 << 20), !piece.isEmpty { hash.update(data: piece) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

}

