import Foundation
import MLX

/// What was learnt for one face, as one small safetensors file (about 8 MB) that only its owner can read.
enum AdapterFile {
    static func save(_ adapters: Adapters, to url: URL) throws {
        var arrays: [String: MLXArray] = [:]
        for (name, pair) in adapters {
            arrays[name + ".a"] = pair.a.asType(.float16)
            arrays[name + ".b"] = pair.b.asType(.float16)
        }
        let data = try saveToData(arrays: arrays)
        let part = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).part")
        guard FileManager.default.createFile(atPath: part.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: part.path])
        }
        guard rename(part.path, url.path) == 0 else {
            try? FileManager.default.removeItem(at: part)
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path])
        }
    }

    static func load(_ url: URL, for flare: Flare) throws -> Adapters {
        let arrays = try loadArrays(data: try Data(contentsOf: url))
        var adapters: Adapters = [:]
        for name in Flare.adapterNames {
            let (inputs, outputs) = flare.size(of: name)
            guard let a = arrays[name + ".a"], let b = arrays[name + ".b"],
                  a.shape == [a.dim(0), inputs], b.shape == [outputs, a.dim(0)] else {
                throw FlareError("\(url.lastPathComponent) does not fit this model at \(name)")
            }
            adapters[name] = (a.asType(.float32), b.asType(.float32))
        }
        guard arrays.count == 2 * adapters.count else { throw FlareError("\(url.lastPathComponent) has unknown parts") }
        return adapters
    }
}
