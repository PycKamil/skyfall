import Foundation
import Testing
import simd
@testable import SkyfallLips

@Suite struct LipCamTests {
    private func patternFrame(width: Int = 256, height: Int = 256, time: Double = 0) -> GrayFrame {
        var pixels = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                pixels[y * width + x] = UInt8((x * 7 + y * 13 + (x * y) % 251) & 255)
            }
        }
        return GrayFrame(width: width, height: height, pixels: pixels, time: time)
    }

    @Test func identityLeavesCentrePatchUnchanged() throws {
        let frame = patternFrame()
        let anchor = FaceAnchors(points: ReferenceFace.points)
        let clip = try #require(MouthCropper.crops(frames: [frame], anchors: [anchor]))

        #expect(clip.count == 1)
        #expect(clip.facesFound == 1)
        #expect(clip.frames.count == 96 * 96)

        let cx = roundHalfToEven(129.31337322587925)
        let cy = roundHalfToEven(157.82299634918854)
        var expected = [UInt8]()
        expected.reserveCapacity(96 * 96)
        for row in (cy - 48)..<(cy + 48) {
            let start = row * 256 + (cx - 48)
            expected.append(contentsOf: frame.pixels[start..<(start + 96)])
        }
        #expect(clip.frames == expected)
    }

    @Test func similarityRecoveredToTolerance() throws {
        let scale = 1.37
        let angle = 0.52
        let a = scale * cos(angle)
        let b = scale * sin(angle)
        let tx = 23.5
        let ty = -11.25
        let known = Affine2D(a: a, b: b, tx: tx, ty: ty)
        let inverse = try #require(known.inverted())

        // Source points that should map back onto the reference points.
        let source = ReferenceFace.points.map { inverse.apply($0) }
        let recovered = try #require(estimateSimilarity(from: source, to: ReferenceFace.points))

        #expect(abs(recovered.a - a) < 1e-6)
        #expect(abs(recovered.b - b) < 1e-6)
        #expect(abs(recovered.tx - tx) < 1e-6)
        #expect(abs(recovered.ty - ty) < 1e-6)
    }

    @Test func interpolationMirrorsPythonReference() throws {
        let a = FaceAnchors(points: [
            SIMD2(0, 10), SIMD2(2, 12), SIMD2(4, 14), SIMD2(6, 16),
        ])
        let b = FaceAnchors(points: [
            SIMD2(30, 40), SIMD2(32, 42), SIMD2(34, 44), SIMD2(36, 46),
        ])

        let anchors: [FaceAnchors?] = [nil, a, nil, b, nil, nil]
        let out = try #require(interpolateAnchors(anchors))
        #expect(out.count == 6)

        // Nearest at the ends.
        #expect(out[0].points == a.points)
        #expect(out[1].points == a.points)
        #expect(out[4].points == b.points)
        #expect(out[5].points == b.points)

        // Linear halfway between indices 1 and 3.
        for j in 0..<4 {
            let expected = (a.points[j] + b.points[j]) * 0.5
            let actual = out[2].points[j]
            #expect(abs(actual.x - expected.x) < 1e-12)
            #expect(abs(actual.y - expected.y) < 1e-12)
        }

        // A gap of two frames uses one-third / two-thirds weights.
        let sparse: [FaceAnchors?] = [a, nil, nil, b]
        let interpolated = try #require(interpolateAnchors(sparse))
        for j in 0..<4 {
            let oneThird = a.points[j] + (b.points[j] - a.points[j]) * (1.0 / 3.0)
            let twoThirds = a.points[j] + (b.points[j] - a.points[j]) * (2.0 / 3.0)
            #expect(abs(interpolated[1].points[j].x - oneThird.x) < 1e-12)
            #expect(abs(interpolated[1].points[j].y - oneThird.y) < 1e-12)
            #expect(abs(interpolated[2].points[j].x - twoThirds.x) < 1e-12)
            #expect(abs(interpolated[2].points[j].y - twoThirds.y) < 1e-12)
        }

        #expect(interpolateAnchors([nil, nil]) == nil)
    }

    @Test func resamples30FPSTo25FPSByNearestTime() {
        let frames = (0..<30).map { i in
            GrayFrame(width: 1, height: 1, pixels: [UInt8(i)], time: Double(i) / 30.0)
        }
        let anchors = [FaceAnchors?](repeating: nil, count: 30)
        let resampled = resampleTo25FPS(frames: frames, anchors: anchors)

        #expect(resampled.frames.count == 25)
        #expect(resampled.anchors.count == 25)
        for k in 0..<25 {
            let target = Double(k) / 25.0
            var expectedIndex = 0
            var best = abs(frames[0].time - target)
            for i in 1..<frames.count {
                let distance = abs(frames[i].time - target)
                if distance < best {
                    best = distance
                    expectedIndex = i
                }
            }
            #expect(resampled.frames[k].pixels[0] == UInt8(expectedIndex))
        }

        // Public path sees the same 25 fps count and counts non-nil anchors.
        let base = patternFrame(width: 1, height: 1)
        let onePixelFrames = (0..<30).map { i in
            GrayFrame(width: 1, height: 1, pixels: base.pixels, time: Double(i) / 30.0)
        }
        let anchor = FaceAnchors(points: ReferenceFace.points)
        let anchors30 = [FaceAnchors?](repeating: anchor, count: 30)
        let clip = MouthCropper.crops(frames: onePixelFrames, anchors: anchors30)
        #expect(clip?.count == 25)
        #expect(clip?.facesFound == 25)
        #expect(clip?.frames.count == 25 * 96 * 96)
    }

    @Test func clampsPatchCentreAtTheEdgeAndRoundsHalfToEven() {
        let frame = patternFrame()
        let warped = frame.pixels

        let low = extractPatch(from: warped, mouth: SIMD2(-500, -500))
        let high = extractPatch(from: warped, mouth: SIMD2(1000, 1000))

        var expectedLow = [UInt8]()
        var expectedHigh = [UInt8]()
        for row in 0..<96 {
            expectedLow.append(contentsOf: warped[(row * 256)..<(row * 256 + 96)])
            let startRow = row + 160
            expectedHigh.append(contentsOf: warped[(startRow * 256 + 160)..<(startRow * 256 + 256)])
        }
        #expect(low == expectedLow)
        #expect(high == expectedHigh)

        #expect(patchCenter(for: SIMD2(48.5, 207.5)) == (48, 208))
        #expect(patchCenter(for: SIMD2(-10, 300)) == (48, 208))
    }

    @Test func warpingPadsOutsideWithZero() {
        let source: [UInt8] = [10, 20, 30, 40]
        let transform = Affine2D(a: 1, b: 0, tx: 50, ty: 50)
        let warped = warpToReference(source: source, width: 2, height: 2, transform: transform)

        #expect(warped.count == 256 * 256)
        #expect(warped[49 * 256 + 49] == 0)
        #expect(warped[50 * 256 + 50] == 10)
        #expect(warped[50 * 256 + 51] == 20)
        #expect(warped[51 * 256 + 50] == 30)
        #expect(warped[51 * 256 + 51] == 40)
        #expect(warped[200 * 256 + 200] == 0)
    }

    @Test func noAnchorsReturnsNil() {
        let frame = patternFrame()
        #expect(MouthCropper.crops(frames: [frame], anchors: [nil]) == nil)
        #expect(MouthCropper.crops(frames: [frame, patternFrame(time: 1.0 / 25.0)],
                                   anchors: [nil, nil]) == nil)
        #expect(MouthCropper.crops(frames: [frame], anchors: []) == nil)
        #expect(MouthCropper.crops(frames: [], anchors: []) == nil)
    }

    /// A face that moves, grows and turns, lost in three frames: cutting around the face must change nothing.
    static func movingFace() -> (frames: [GrayFrame], anchors: [FaceAnchors?]) {
        var frames: [GrayFrame] = [], anchors: [FaceAnchors?] = []
        for i in 0..<20 {
            var pixels = [UInt8](repeating: 0, count: 640 * 480)
            for y in 0..<480 { for x in 0..<640 {
                pixels[y * 640 + x] = UInt8(128 + 60 * sin(Double(x + 3 * i) / 17) + 50 * cos(Double(y - 2 * i) / 13))
            } }
            frames.append(GrayFrame(width: 640, height: 480, pixels: pixels, time: Double(i) / 25))
            let t = Double(i), angle = 0.01 * t, scale = 0.9 + 0.01 * t
            anchors.append((7...9).contains(i) ? nil : FaceAnchors(points: ReferenceFace.points.enumerated().map { j, p in
                let q = (p - SIMD2(128, 128)) * scale
                return SIMD2(300 + 6 * t + q.x * cos(angle) - q.y * sin(angle) + sin(t + Double(j)),
                             220 - 2 * t + q.x * sin(angle) + q.y * cos(angle) + cos(2 * t + Double(j)))
            }))
        }
        return (frames, anchors)
    }

    @Test func cuttingAroundTheFaceChangesNothing() throws {
        let (frames, anchors) = Self.movingFace()
        let recorder = LipRecorder()
        let cut = zip(frames, anchors).map { f, a in a.map { recorder.cropAround(faceAnchor: $0, in: f) } ?? f }
        #expect(cut[0].width < 640 && cut[0].origin != .zero)
        let whole = try #require(MouthCropper.crops(frames: frames, anchors: anchors))
        let small = try #require(MouthCropper.crops(frames: cut, anchors: anchors))
        #expect(whole.facesFound == 17)
        #expect(zip(whole.frames, small.frames).allSatisfy { abs(Int($0) - Int($1)) <= 1 })
        if let path = ProcessInfo.processInfo.environment["LIPCAM_DUMP"] {
            try Data(whole.frames).write(to: URL(fileURLWithPath: path))
        }
    }
}
