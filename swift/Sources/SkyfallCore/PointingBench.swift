import Foundation
import ImageIO
import UniformTypeIdentifiers

// ---------------------------------------------------------------------------
// skyfall bench pointing: does a point on a screenshot land on the control?
//
// Only the model's pointing, the last thing a click tries: no element tree, no
// text recognition, no router. The picture and the words are prepared as in
// the cascade. The screenshots are not in the repository;
// scripts/fetch_pointing.py downloads them.
// ---------------------------------------------------------------------------

public struct PointingCase: Codable, Sendable {
    public var id: String
    /// Where it comes from. Sets are reported apart, never added up.
    public var set: String
    /// nil when the dataset does not say.
    public var app: String?
    public var request: String
    /// Left, top, right, bottom as a share of the picture.
    public var box: [Double]
    /// SHA-256 of the screenshot, also its file name.
    public var image: String

    /// A point of the 0–1000 grid; the edges of the box count.
    func isHit(_ point: GroundPoint) -> Bool {
        let (x, y) = gridToPoints(y: point.y, x: point.x, width: 1, height: 1)
        return x >= box[0] && x <= box[2] && y >= box[1] && y <= box[3]
    }
}

struct PointingCases: Codable {
    struct Image: Codable {
        var url: String
        var sha256: String
    }
    var images: [Image]
    var cases: [PointingCase]
}

/// How large the control is in the picture the model gets: the side of a
/// square with the same area, in pixels.
enum TargetSize: String, CaseIterable {
    case tiny = "under 20 px", small = "20 to 40 px", medium = "40 to 80 px", large = "over 80 px"

    init(box: [Double], width: Double, height: Double) {
        let side = ((box[2] - box[0]) * width * (box[3] - box[1]) * height).squareRoot()
        self = side < 20 ? .tiny : side < 40 ? .small : side <= 80 ? .medium : .large
    }
}

public struct PointingResult: Codable, Sendable {
    public var id: String
    public var set: String
    public var target: String
    public var size: String
    public var hit: Bool
    /// 0–1000 from the left and from the top; nil when the answer held no point.
    public var x: Int64?
    public var y: Int64?
    public var ms: Double
    /// Why there is no point: the model's words, or what went wrong.
    public var error: String?
}

struct PointingReport: Codable {
    struct Score: Codable, Equatable {
        var hits: Int
        var cases: Int
    }
    var label: String
    var machine: String
    var date: String
    var medianMs: Double
    var scores: [String: Score]
    var bySize: [String: [String: Score]]
    var results: [PointingResult]

    init(label: String, results: [PointingResult]) {
        func score(_ some: [PointingResult]) -> Score { Score(hits: some.filter(\.hit).count, cases: some.count) }
        let sets = Dictionary(grouping: results, by: \.set)
        self.label = label
        machine = SkyfallCore.machine()
        date = today()
        // The first answer may wait for the engine to warm up.
        let times = results.dropFirst().map(\.ms).sorted()
        medianMs = times.isEmpty ? results.first?.ms ?? 0 : times[times.count / 2]
        scores = sets.mapValues(score)
        bySize = sets.mapValues { Dictionary(grouping: $0, by: \.size).mapValues(score) }
        self.results = results
    }

    /// One line for each case, so that two runs can be compared with `diff`.
    func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        func line(_ value: some Encodable) throws -> String { String(decoding: try encoder.encode(value), as: UTF8.self) }
        let cases = try results.map { "    " + (try line($0)) }.joined(separator: ",\n")
        return Data("""
            {
              "label": \(try line(label)),
              "machine": \(try line(machine)),
              "date": \(try line(date)),
              "median_ms": \(try line(medianMs)),
              "scores": \(try line(scores)),
              "by_size": \(try line(bySize)),
              "results": [
            \(cases)
              ]
            }

            """.utf8)
    }
}

public struct PointingArgs {
    public var cases: URL
    public var images: URL
    public var model: URL?
    /// The folder of a small pointer, to score it instead of the model.
    public var pointer: URL?
    public var set: String?
    public var label: String
    public var out: URL?
    public var verbose: Bool

    public init(cases: URL, images: URL, model: URL?, pointer: URL? = nil, set: String?, label: String, out: URL?, verbose: Bool) {
        self.cases = cases
        self.images = images
        self.model = model
        self.pointer = pointer
        self.set = set
        self.label = label
        self.out = out
        self.verbose = verbose
    }
}

/// The screenshot as a capture would give it: a JPEG at most
/// `VISION_MAX_WIDTH` pixels wide.
func pictureAsCaptured(_ file: URL, in directory: URL) throws -> (path: URL, width: Double, height: Double) {
    guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else {
        throw SkyfallError("could not read \(file.lastPathComponent)")
    }
    let (width, height) = try imagePixelSize(file)
    let scale = min(1, Double(VISION_MAX_WIDTH) / width)
    let path = directory.appendingPathComponent("screen.jpg")
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceThumbnailMaxPixelSize: max(width, height) * scale,
    ] as CFDictionary),
        let output = CGImageDestinationCreateWithURL(path as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
    else { throw SkyfallError("could not scale \(file.lastPathComponent)") }
    CGImageDestinationAddImage(output, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
    guard CGImageDestinationFinalize(output) else { throw SkyfallError("could not write \(path.lastPathComponent)") }
    return (path, Double(image.width), Double(image.height))
}

/// `point` answers for one picture and one target; a throw is a miss. `words`
/// makes the target from the request, as the app does for that model.
func runPointing(
    _ cases: [PointingCase], images: URL, words: (String) -> String = normalizePhrase, progress: (PointingCase, PointingResult) -> Void = { _, _ in },
    point: (URL, String) throws -> GroundPoint
) throws -> [PointingResult] {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("skyfall-pointing-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    return try cases.map { item in
        let picture = try pictureAsCaptured(images.appendingPathComponent(item.image + ".png"), in: directory)
        let target = words(item.request)
        let started = ContinuousClock.now
        let answer = Result { try point(picture.path, target) }
        let ms = (ContinuousClock.now - started) / .milliseconds(1)
        let place = try? answer.get()
        var problem: String?
        // On one line: the model's words may be on several.
        if case .failure(let error) = answer { problem = "\(error)".split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        let result = PointingResult(
            id: item.id, set: item.set, target: target,
            size: TargetSize(box: item.box, width: picture.width, height: picture.height).rawValue,
            hit: place.map(item.isHit) ?? false, x: place?.x, y: place?.y, ms: ms.rounded(), error: problem
        )
        progress(item, result)
        return result
    }
}

public func benchPointing(_ args: PointingArgs) throws {
    var cases = try JSONDecoder().decode(PointingCases.self, from: Data(contentsOf: args.cases)).cases
    if let set = args.set { cases = cases.filter { $0.set == set } }
    guard !cases.isEmpty else { throw SkyfallError("no cases\(args.set.map { " in the set \($0)" } ?? "")") }
    let missing = Set(cases.map(\.image)).filter {
        !FileManager.default.fileExists(atPath: args.images.appendingPathComponent($0 + ".png").path)
    }
    guard missing.isEmpty else {
        throw SkyfallError("\(missing.count) screenshots are missing: run scripts/fetch_pointing.py first")
    }
    let words: (String) -> String
    let point: (URL, String) throws -> GroundPoint
    if let folder = args.pointer {
        let pointer = try SmallPointer(folder: folder)
        words = { $0 }
        point = { try pointer.point(image: $0, request: $1).point }
    } else {
        let model = try spawnModel(model: resolvedPaths(model: args.model), litertLib: nil, dispatchDir: nil)
        _ = try model.ensureReady()
        words = normalizePhrase
        point = { try model.ground(image: $0, target: $1) }
    }
    let results = try runPointing(cases, images: args.images, words: words, progress: { item, result in
        guard args.verbose else { return }
        let place = result.x.flatMap { x in result.y.map { "at \(x), \($0)" } } ?? result.error ?? "no point"
        print("\(result.hit ? "hit " : "MISS") \(item.id)\(item.app.map { " \($0)" } ?? ""): \(result.target) (\(place))")
    }, point: point)
    let report = PointingReport(label: args.label, results: results)
    for (set, score) in report.scores.sorted(by: { $0.key < $1.key }) {
        print("\(set): \(score.hits)/\(score.cases) on the control")
        for size in TargetSize.allCases {
            guard let part = report.bySize[set]?[size.rawValue] else { continue }
            print("  \(size.rawValue): \(part.hits)/\(part.cases)")
        }
    }
    print(String(format: "median %.0f ms", report.medianMs))
    let silent = results.filter { $0.x == nil }.count
    if silent > 0 { print("\(silent) without a point, counted as misses") }
    guard let out = args.out else { return }
    try report.json().write(to: out)
}
