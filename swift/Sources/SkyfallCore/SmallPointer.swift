import Accelerate
import CoreML
import Foundation
import ImageIO

/// A model that only points. `sure` above 0 means that its second look agrees.
public protocol ScreenPointer: AnyObject {
    func look(image: URL, request: String) throws -> (point: GroundPoint, sure: Double)
}

/// A small model that only points: a screenshot and a request in, one point
/// out, and then a second look at two close-ups of that point. It runs next to
/// the main model, through Core ML, and is used only when its files are there:
/// `eyes.mlmodelc`, `words.mlmodelc` and `tokenizer.json`.
public final class SmallPointer: ScreenPointer, @unchecked Sendable {
    /// Where the app looks for it, inside its folder of models.
    public static let folderName = "small-pointer"

    private static let pictureToken: Int32 = 49190
    private static let endToken: Int32 = 49279
    private static let context = 4608, chunk = 512, tile = 512
    fileprivate static let features = 256, width = 576
    private static let maxAnswerTokens = 16

    private struct Parts {
        var eyes: Loading<MLModel>
        var words: Loading<MLModel>
        /// The same weights with a small add-on for the second look.
        var judge: Loading<MLModel>
        var tokenizer: Loading<BytePairs>
    }

    private let folder: URL
    private let lock = NSLock()
    private var loaded: Parts?

    /// Nothing is loaded before the first request that needs it.
    public init(folder: URL) throws {
        self.folder = folder
        for name in ["eyes.mlmodelc", "words.mlmodelc", "tokenizer.json"]
        where !FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path) {
            throw SkyfallError("the small pointer has no \(name) in \(folder.path)")
        }
    }

    /// The small pointer in the folder of models, if someone put it there.
    public static func installed(in models: URL) -> SmallPointer? {
        try? SmallPointer(folder: models.appendingPathComponent(folderName))
    }

    /// All four load side by side; each is waited for where it is first needed.
    private func parts() -> Parts {
        lock.withLock {
            if let loaded { return loaded }
            let folder = folder
            @Sendable func model(_ name: String, function: String? = nil, on units: MLComputeUnits = .cpuAndGPU) throws -> MLModel {
                let configuration = MLModelConfiguration()
                configuration.computeUnits = units
                if let function { configuration.functionName = function }
                return try MLModel(contentsOf: folder.appendingPathComponent(name), configuration: configuration)
            }
            let parts = Parts(
                eyes: Loading { try model("eyes.mlmodelc", on: .cpuAndNeuralEngine) },
                words: Loading { try model("words.mlmodelc", function: "point") },
                judge: Loading { try model("words.mlmodelc", function: "check") },
                tokenizer: Loading { try BytePairs(file: folder.appendingPathComponent("tokenizer.json")) }
            )
            loaded = parts
            return parts
        }
    }

    /// The point for the request, and how sure the model is of it: the log-probability of its answer, 0 when certain.
    public func point(image: URL, request: String) throws -> (point: GroundPoint, sure: Double) {
        try autoreleasepool { try firstLook(image: image, request: request) }
    }

    private func firstLook(image: URL, request: String) throws -> (point: GroundPoint, sure: Double) {
        let picture = try PictureTiles(file: image, side: Self.tile)
        let parts = parts(), words = try parts.words.value(), tokenizer = try parts.tokenizer.value()
        // Every answer starts with "(" and ends with ")": neither is waited for.
        let ids = tokenizer.prompt(request: request, rows: picture.rows, columns: picture.columns, features: Self.features) + tokenizer.encode("(")
        let close = tokenizer.encode(")")
        guard ids.count + Self.maxAnswerTokens <= Self.context else { throw SkyfallError("the request is too long to point at") }

        let memory = words.makeState()
        var scores = try readAll(ids, seen: Sight(picture.tiles, eyes: parts.eyes.value()), with: words, memory: memory)
        var answer: [Int32] = [], sure = 0.0
        while true {
            let (token, probability) = Self.best(scores)
            sure += probability
            if token == Self.endToken { break }
            answer.append(token)
            guard answer.count < Self.maxAnswerTokens, [token] != close else { break }
            scores = try read(
                [token], start: ids.count + answer.count - 1, last: 0, with: words, memory: memory
            )
        }
        let raw = "(" + tokenizer.text(answer)
        guard let point = Self.gridPoint(raw) else { throw SkyfallError("unparseable ground output: \(raw.prefix(200))") }
        return (GroundPoint(y: point.y, x: point.x, raw: raw), sure)
    }

    /// The point, and whether a second look finds the requested control there.
    public func look(image: URL, request: String) throws -> (point: GroundPoint, sure: Double) {
        let (point, sure) = try point(image: image, request: request)
        let yes = try secondLook(image: image, point: point, request: request)
        return (point, Self.margin(yes: yes, sure: sure))
    }

    /// Fitted, with the line at 0, on screens that no score here is from.
    static func margin(yes: Double, sure: Double) -> Double { 1.01723 * yes + 0.42846 * sure + 0.21596 }

    /// How much likelier "yes" is than "no", as a difference of logarithms.
    func secondLook(image: URL, point: GroundPoint, request: String) throws -> Double {
        try autoreleasepool { try check(image: image, point: point, request: request) }
    }

    private func check(image: URL, point: GroundPoint, request: String) throws -> Double {
        let tiles = try closeUps(file: image, x: Double(point.x) / 1000, y: Double(point.y) / 1000, side: Self.tile)
        let parts = parts(), judge = try parts.judge.value(), tokenizer = try parts.tokenizer.value()
        let ids = tokenizer.question(request: request, features: Self.features)
        guard ids.count <= Self.context, let yes = tokenizer.encode(" yes").first, let no = tokenizer.encode(" no").first else {
            throw SkyfallError("the request is too long to check")
        }
        let scores = try readAll(ids, seen: Sight(tiles, eyes: parts.eyes.value()), with: judge, memory: judge.makeState())
        return Double(scores[Int(yes)] - scores[Int(no)])
    }

    /// Reads a whole prompt, in chunks, and scores what follows it. The eyes
    /// go on with the next tiles meanwhile.
    private func readAll(_ ids: [Int32], seen: Sight, with model: MLModel, memory: MLState) throws -> [Float] {
        var used = 0, scores: [Float] = []
        for start in stride(from: 0, to: ids.count, by: Self.chunk) {
            let part = Array(ids[start..<min(start + Self.chunk, ids.count)])
            let places = part.indices.filter { part[$0] == Self.pictureToken }, first = used
            used += places.count
            try seen.wait(for: used)
            let padded = part + [Int32](repeating: 0, count: Self.chunk - part.count)
            scores = try read(padded, start: start, last: part.count - 1, with: model, memory: memory) { pictures in
                for (index, place) in places.enumerated() {
                    (pictures + place * Self.width).update(from: seen.features + (first + index) * Self.width, count: Self.width)
                }
            }
        }
        return scores
    }

    /// Reads tokens into the memory and scores what follows the one at `last`.
    private func read(
        _ ids: [Int32], start: Int, last: Int, with model: MLModel, memory: MLState, pictures fill: (UnsafeMutablePointer<Float16>) -> Void = { _ in }
    ) throws -> [Float] {
        let pictures = try MLMultiArray(shape: [1, ids.count as NSNumber, Self.width as NSNumber], dataType: .float16)
        pictures.withUnsafeMutableBufferPointer(ofType: Float16.self) { buffer, _ in
            buffer.update(repeating: 0)
            fill(buffer.baseAddress!)
        }
        let input = try MLDictionaryFeatureProvider(dictionary: [
            "ids": Self.numbers(ids, shape: [1, ids.count as NSNumber]), "pics": pictures,
            "start": Self.numbers([Int32(start)], shape: [1]), "last": Self.numbers([Int32(last)], shape: [1]),
        ])
        guard let output = try model.prediction(from: input, using: memory).featureValue(for: "scores")?.multiArrayValue else {
            throw SkyfallError("the small pointer gave no answer")
        }
        guard output.dataType == .float32 else { return MLShapedArray<Float>(converting: output).scalars }
        return output.withUnsafeBufferPointer(ofType: Float.self) { Array($0) }
    }

    private static func numbers(_ values: [Int32], shape: [NSNumber]) throws -> MLMultiArray {
        let array = try MLMultiArray(shape: shape, dataType: .int32)
        array.withUnsafeMutableBufferPointer(ofType: Int32.self) { buffer, _ in _ = buffer.update(fromContentsOf: values) }
        return array
    }

    static func best(_ scores: [Float]) -> (token: Int32, logProbability: Double) {
        guard let top = scores.max(), let index = scores.firstIndex(of: top) else { return (endToken, -.infinity) }
        return (Int32(index), -log(scores.reduce(0.0) { $0 + exp(Double($1 - top)) }))
    }

    /// "(x, y)" in percent, x first, to the 0–1000 grid of `GroundPoint`.
    static func gridPoint(_ raw: String) -> (y: Int64, x: Int64)? {
        guard let pair = raw.matches(of: /(-?\d+(?:\.\d+)?)\s*,\s*(-?\d+(?:\.\d+)?)/).last,
            let x = Double(pair.1), let y = Double(pair.2)
        else { return nil }
        func grid(_ percent: Double) -> Int64 { Int64((min(max(percent, 0), 100) * 10).rounded()) }
        return (grid(y), grid(x))
    }
}

/// Something that loads in the background from the moment it is made.
private final class Loading<Value>: @unchecked Sendable {
    private let done = DispatchGroup()
    private var result: Result<Value, Error>?

    init(_ load: @escaping @Sendable () throws -> Value) {
        DispatchQueue.global(qos: .userInitiated).async(group: done) { self.result = Result { try load() } }
    }

    /// Waits until it is there.
    func value() throws -> Value {
        done.wait()
        return try result!.get()
    }
}

/// What the eyes see in the tiles. They look in the background, on the Neural
/// Engine, while the words read, on the GPU, what is there so far.
private final class Sight: @unchecked Sendable {
    let features: UnsafeMutablePointer<Float16>
    private let tiles: [MLMultiArray]
    private let eyes: MLModel
    private let news = NSCondition()
    private var ready = 0
    private var failure: Error?

    init(_ tiles: [MLMultiArray], eyes: MLModel) {
        self.tiles = tiles
        self.eyes = eyes
        features = .allocate(capacity: tiles.count * SmallPointer.features * SmallPointer.width)
        DispatchQueue.global(qos: .userInitiated).async { self.lookAtAll() }
    }

    deinit { features.deallocate() }

    private func lookAtAll() {
        for (index, tile) in tiles.enumerated() {
            let target = features + index * SmallPointer.features * SmallPointer.width
            let result = Result { try autoreleasepool { try Self.look(at: tile, with: eyes, into: target) } }
            news.withLock {
                if case .failure(let error) = result { failure = error } else { ready += SmallPointer.features }
                news.broadcast()
            }
            if case .failure = result { return }
        }
    }

    /// Returns when the first `count` features are there.
    func wait(for count: Int) throws {
        news.lock()
        defer { news.unlock() }
        while ready < count {
            if let failure { throw failure }
            news.wait()
        }
    }

    private static func look(at tile: MLMultiArray, with eyes: MLModel, into target: UnsafeMutablePointer<Float16>) throws {
        let input = try MLDictionaryFeatureProvider(dictionary: ["tile": tile])
        guard let output = try eyes.prediction(from: input).featureValue(for: "features")?.multiArrayValue, output.dataType == .float16 else {
            throw SkyfallError("the small pointer saw nothing")
        }
        let line = output.strides[1].intValue
        output.withUnsafeBufferPointer(ofType: Float16.self) { source in
            for row in 0..<SmallPointer.features {
                (target + row * SmallPointer.width).update(from: source.baseAddress! + row * line, count: SmallPointer.width)
            }
        }
    }
}

/// The screenshot cut into square tiles, row by row, and then the whole of it as one more.
struct PictureTiles {
    static let longSide = 2048
    let rows: Int
    let columns: Int
    let tiles: [MLMultiArray]

    init(file: URL, side: Int) throws {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw SkyfallError("could not read \(file.lastPathComponent)")
        }
        let scale = Double(Self.longSide) / Double(max(image.width, image.height))
        let width = (Double(image.width) * scale).rounded(), height = (Double(image.height) * scale).rounded()
        columns = Int((width / Double(side)).rounded(.up))
        rows = Int((height / Double(side)).rounded(.up))
        let full = try Pixels(image).scaled(Int(width), Int(height)).scaled(columns * side, rows * side)
        var tiles: [MLMultiArray] = []
        for row in 0..<rows {
            for column in 0..<columns { tiles.append(try full.tile(x: column * side, y: row * side, side: side)) }
        }
        tiles.append(try full.scaled(side, side).tile(x: 0, y: 0, side: side))
        self.tiles = tiles
    }
}

/// The spot close and from further away, marked with a red ring; black outside
/// the screenshot.
func closeUps(file: URL, x: Double, y: Double, side: Int) throws -> [MLMultiArray] {
    guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        throw SkyfallError("could not read \(file.lastPathComponent)")
    }
    let whole = try Pixels(image)
    return try [200, 640].map { size in
        let left = (x * Double(whole.width) - Double(size) / 2).rounded(.toNearestOrEven), top = (y * Double(whole.height) - Double(size) / 2).rounded(.toNearestOrEven)
        var view = try whole.cut(x: Int(left), y: Int(top), side: size).scaled(side, side)
        view.ring(radius: 10 * Double(side) / Double(size), line: 3)
        return try view.tile(x: 0, y: 0, side: side)
    }
}

/// Four bytes for each pixel: red, green, blue, unused.
private struct Pixels {
    var width: Int
    var height: Int
    var bytes: [UInt8]

    init(width: Int, height: Int) {
        self.width = width
        self.height = height
        bytes = [UInt8](repeating: 255, count: width * height * 4)
    }

    init(_ image: CGImage) throws {
        self.init(width: image.width, height: image.height)
        // In the picture's own colours: the model was trained on them unconverted.
        let own = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpaceCreateDeviceRGB()
        let (width, height) = (width, height)
        let drawn = bytes.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: own, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { throw SkyfallError("could not draw the screenshot") }
    }

    func scaled(_ newWidth: Int, _ newHeight: Int) throws -> Pixels {
        if newWidth == width, newHeight == height { return self }
        var result = Pixels(width: newWidth, height: newHeight)
        var from = bytes
        let error = from.withUnsafeMutableBytes { input in
            result.bytes.withUnsafeMutableBytes { output in
                var source = vImage_Buffer(data: input.baseAddress, height: UInt(height), width: UInt(width), rowBytes: width * 4)
                var target = vImage_Buffer(data: output.baseAddress, height: UInt(newHeight), width: UInt(newWidth), rowBytes: newWidth * 4)
                return vImageScale_ARGB8888(&source, &target, nil, vImage_Flags(kvImageHighQualityResampling))
            }
        }
        guard error == kvImageNoError else { throw SkyfallError("could not scale the screenshot") }
        return result
    }

    func cut(x: Int, y: Int, side: Int) -> Pixels {
        var result = Pixels(width: side, height: side)
        for row in 0..<side {
            for column in 0..<side {
                let inside = (0..<width).contains(x + column) && (0..<height).contains(y + row)
                for colour in 0..<3 {
                    result.bytes[(row * side + column) * 4 + colour] = inside ? bytes[((y + row) * width + x + column) * 4 + colour] : 0
                }
            }
        }
        return result
    }

    /// A red ring around the middle, drawn inwards from `radius`.
    mutating func ring(radius: Double, line: Double) {
        for row in 0..<height {
            for column in 0..<width {
                let away = hypot(Double(column) - Double(width) / 2, Double(row) - Double(height) / 2)
                guard away <= radius + 0.5, away > radius + 0.5 - line else { continue }
                bytes.replaceSubrange((row * width + column) * 4..<(row * width + column) * 4 + 3, with: [255, 0, 0])
            }
        }
    }

    /// Red, then green, then blue, from -1 to 1.
    func tile(x: Int, y: Int, side: Int) throws -> MLMultiArray {
        let tile = try MLMultiArray(shape: [1, 3, side as NSNumber, side as NSNumber], dataType: .float16)
        var row32 = [Float](repeating: 0, count: side), scale: Float = 1 / 127.5, shift: Float = -1
        tile.withUnsafeMutableBufferPointer(ofType: Float16.self) { target, _ in
            bytes.withUnsafeBufferPointer { source in
                for colour in 0..<3 {
                    for row in 0..<side {
                        vDSP_vfltu8(source.baseAddress! + ((y + row) * width + x) * 4 + colour, 4, &row32, 1, vDSP_Length(side))
                        vDSP_vsmsa(row32, 1, &scale, &shift, &row32, 1, vDSP_Length(side))
                        let to = target.baseAddress! + (colour * side + row) * side
                        for column in 0..<side { to[column] = Float16(row32[column]) }
                    }
                }
            }
        }
        return tile
    }
}

/// The model's tokenizer: byte-level pairs, as in GPT-2.
struct BytePairs {
    private let ids: [String: Int32]
    private let words: [Int32: String]
    private let ranks: [String: Int]
    private static let pieces = try! NSRegularExpression(
        pattern: #"'(?:s|t|re|ve|m|ll|d)| ?\p{L}+| ?\p{N}+| ?[^\s\p{L}\p{N}]+|\s+(?!\S)|\s+"#
    )
    /// Every byte as a character that can be seen.
    private static let letters: [Character] = {
        var next: UInt32 = 256
        return (0...255).map { (byte: UInt32) in
            if (33...126).contains(byte) || (161...172).contains(byte) || (174...255).contains(byte) { return Character(Unicode.Scalar(byte)!) }
            defer { next += 1 }
            return Character(Unicode.Scalar(next)!)
        }
    }()

    private struct File: Decodable {
        struct Model: Decodable { var vocab: [String: Int32]; var merges: [[String]] }
        struct Added: Decodable { var id: Int32; var content: String }
        var model: Model
        var added_tokens: [Added]
    }

    init(file: URL) throws {
        let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: file))
        ids = file.model.vocab.merging(file.added_tokens.map { ($0.content, $0.id) }) { $1 }
        words = Dictionary(ids.map { ($1, $0) }) { first, _ in first }
        ranks = Dictionary(file.model.merges.enumerated().map { ($1.joined(separator: " "), $0) }) { first, _ in first }
    }

    func encode(_ text: String) -> [Int32] {
        let whole = text as NSString
        return Self.pieces.matches(in: text, range: NSRange(location: 0, length: whole.length)).flatMap { match in
            var parts = whole.substring(with: match.range).utf8.map { String(Self.letters[Int($0)]) }
            while parts.count > 1 {
                let pairs = (0..<parts.count - 1).compactMap { index in ranks[parts[index] + " " + parts[index + 1]].map { (rank: $0, index: index) } }
                guard let best = pairs.min(by: { $0 < $1 }) else { break }
                parts[best.index] += parts.remove(at: best.index + 1)
            }
            return parts.compactMap { ids[$0] }
        }
    }

    func text(_ tokens: [Int32]) -> String {
        let bytes = tokens.compactMap { words[$0] }.joined().compactMap { letter in Self.letters.firstIndex(of: letter).map(UInt8.init) }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// The words of the second look, around its two views.
    func question(request: String, features: Int) -> [Int32] {
        func special(_ name: String) -> Int32 { ids[name] ?? 0 }
        let frame = special("<fake_token_around_image>")
        let view = [frame, special("<global-img>")] + [Int32](repeating: special("<image>"), count: features) + [frame]
        return [special("<|im_start|>")] + encode("User:") + view + view + encode(
            "Request: \(request)\nThe two pictures show, close and from further away, the spot marked with a red ring. Is it exactly the control this request asks for? Answer yes or no."
        ) + [special("<end_of_utterance>")] + encode("\nAssistant:")
    }

    /// The words the model was trained with, around the tiles and the request.
    func prompt(request: String, rows: Int, columns: Int, features: Int) -> [Int32] {
        func special(_ name: String) -> Int32 { ids[name] ?? 0 }
        let frame = special("<fake_token_around_image>"), picture = [Int32](repeating: special("<image>"), count: features)
        var all = [special("<|im_start|>")] + encode(
            "System: You are a GUI grounding agent. You are given a screenshot and an instruction describing a single UI element to interact with. Identify the location of that element."
        ) + [special("<end_of_utterance>")] + encode("\nUser:")
        for row in 1...rows {
            for column in 1...columns { all += [frame, special("<row_\(row)_col_\(column)>")] + picture }
            all += encode(row == rows ? "\n\n" : "\n")
        }
        all += [frame, special("<global-img>")] + picture + [frame]
        all += encode(
            "Instruction: \(request)\n\nRespond with ONLY the click location as coordinates in the format (x, y), where x and y are integers from 0 to 100 giving the horizontal and vertical position as a fraction of the image width and height times 100. Do not output anything else."
        )
        return all + [special("<end_of_utterance>")] + encode("\nAssistant:")
    }
}
