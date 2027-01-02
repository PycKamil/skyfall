import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import SkyfallCore

@Suite struct PointingBenchTests {
    private func item(_ id: String = "a", set: String = "s", request: String = "Click the Save button", box: [Double] = [0.1, 0.2, 0.3, 0.4], image: String = "p", kind: String? = nil) -> PointingCase {
        PointingCase(id: id, set: set, app: "App", request: request, kind: kind, box: box, image: image)
    }

    @Test("A point counts on the control and on its edge, with x and y the right way round")
    func hits() {
        #expect(item().isHit(GroundPoint(y: 300, x: 200)))
        #expect(item().isHit(GroundPoint(y: 200, x: 100)))
        #expect(!item().isHit(GroundPoint(y: 200, x: 350)))
        #expect(!item(box: [0.6, 0.1, 0.8, 0.2]).isHit(GroundPoint(y: 700, x: 150)))
    }

    @Test("The size is that in the picture the model gets")
    func sizes() {
        #expect(TargetSize(box: [0, 0, 0.01, 0.01], width: 1440, height: 900) == .tiny)
        #expect(TargetSize(box: [0, 0, 0.02, 0.03], width: 1440, height: 900) == .small)
        #expect(TargetSize(box: [0, 0, 0.04, 0.05], width: 1440, height: 900) == .medium)
        #expect(TargetSize(box: [0, 0, 0.5, 0.1], width: 1440, height: 900) == .large)
    }

    @Test("The picture is scaled like a capture, the words are the cascade's, and an answer without a point is a miss")
    func run() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for (name, width, height) in [("wide", 2880, 1800), ("narrow", 700, 900)] {
            let context = try #require(CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ))
            let file = folder.appendingPathComponent(name + ".png")
            let output = try #require(CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(output, try #require(context.makeImage()), nil)
            #expect(CGImageDestinationFinalize(output))
        }
        var seen: [(Double, String)] = []
        let results = try runPointing([item("a", image: "wide", kind: "icon"), item("b", image: "narrow", kind: "text"), item("c", set: "plain", image: "wide")], images: folder) { picture, target in
            seen.append((try imagePixelSize(picture).0, target))
            if seen.count == 2 { throw SkyfallError("unparseable ground output: \n[]") }
            return GroundPoint(y: 300, x: 200)
        }
        #expect(seen.map(\.0) == [1440, 700, 1440])
        #expect(seen.allSatisfy { $0.1 == normalizePhrase("Click the Save button") })
        #expect(results.map(\.hit) == [true, false, true])
        #expect(results[1].x == nil && results[1].error == "unparseable ground output: []" && results[0].error == nil)
        let report = PointingReport(label: "test", results: results)
        #expect(report.scores == ["s": .init(hits: 1, cases: 2), "plain": .init(hits: 1, cases: 1)])
        // A set without labels is left out.
        #expect(report.byKind == ["s": ["icon": .init(hits: 1, cases: 1), "text": .init(hits: 0, cases: 1)]])
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let saved = try decoder.decode(PointingReport.self, from: report.json())
        #expect(saved.scores == report.scores && saved.bySize == report.bySize && saved.byKind == report.byKind)
        #expect(saved.results.map(\.id) == ["a", "b", "c"])
    }

    @Test("Every case has a box inside its picture, a target to name and a pinned download")
    func file() throws {
        let file = repoRoot().appendingPathComponent("bench/pointing/cases.json")
        let all = try JSONDecoder().decode(PointingCases.self, from: Data(contentsOf: file))
        #expect(Set(all.cases.map(\.id)).count == all.cases.count)
        #expect(Set(all.cases.map(\.image)) == Set(all.images.map(\.sha256)))
        for item in all.cases {
            #expect(item.box.count == 4 && item.box[0] < item.box[2] && item.box[1] < item.box[3], "\(item.id)")
            #expect(item.box.allSatisfy { $0 >= 0 && $0 <= 1.01 }, "\(item.id)")
            #expect(!normalizePhrase(item.request).isEmpty, "\(item.id)")
            #expect([nil, "icon", "text"].contains(item.kind), "\(item.id)")
        }
        for image in all.images { #expect(image.url.contains(/\/[0-9a-f]{40}\//), "\(image.url)") }
    }
}
