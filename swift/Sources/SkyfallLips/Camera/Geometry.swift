import Foundation
import simd

/// The mean-face anchor positions for a 256x256 aligned face, in pixels (y down).
/// Same values as `_stable_reference(256)` in LipFlow.
enum ReferenceFace {
    static let points: [SIMD2<Double>] = [
        SIMD2(102.0739430570659, 94.27230352389712),   // right eye (image left)
        SIMD2(156.3613054162131, 93.57815605186966),   // left eye
        SIMD2(129.00373787023733, 135.90343028603127), // nose base
        SIMD2(129.31337322587925, 157.82299634918854), // mouth centre
    ]
}

/// Similarity transform (rotation, one scale, shift), represented as
///   x' = a*x - b*y + tx
///   y' = b*x + a*y + ty
/// with `a = s*cos(theta)` and `b = s*sin(theta)`.
struct Affine2D: Sendable, Equatable {
    var a: Double
    var b: Double
    var tx: Double
    var ty: Double

    static let identity = Affine2D(a: 1, b: 0, tx: 0, ty: 0)

    func apply(_ point: SIMD2<Double>) -> SIMD2<Double> {
        SIMD2(a * point.x - b * point.y + tx,
              b * point.x + a * point.y + ty)
    }

    func inverted() -> Affine2D? {
        let scaleSquared = a * a + b * b
        guard scaleSquared > 1e-15 else { return nil }
        let ai = a / scaleSquared
        let bi = -b / scaleSquared
        return Affine2D(a: ai,
                        b: bi,
                        tx: -(ai * tx - bi * ty),
                        ty: -(bi * tx + ai * ty))
    }
}

/// Linear interpolation of missing anchors, then nearest-neighbour hold at the ends.
/// Mirrors `_interpolate` in the Python reference.
func interpolateAnchors(_ anchors: [FaceAnchors?]) -> [FaceAnchors]? {
    let valid = anchors.indices.filter { anchors[$0] != nil }
    guard let firstValid = valid.first, let lastValid = valid.last else { return nil }

    var out = anchors.map { $0?.points ?? [] }

    for (a, b) in zip(valid, valid.dropFirst()) {
        let pa = out[a]
        let pb = out[b]
        let count = min(pa.count, pb.count)
        for k in 1..<(b - a) {
            let t = Double(k) / Double(b - a)
            var points = [SIMD2<Double>](repeating: .zero, count: pa.count)
            for j in 0..<count {
                points[j] = pa[j] + (pb[j] - pa[j]) * t
            }
            out[a + k] = points
        }
    }

    for i in 0..<firstValid {
        out[i] = out[firstValid]
    }
    for i in (lastValid + 1)..<out.count {
        out[i] = out[lastValid]
    }
    return out.map { FaceAnchors(points: $0) }
}

/// Temporal smoothing over `±windowMargin/2` frames, recentred on the current frame's mean.
/// Mirrors the smoothing in `_mouth_patch` in the Python reference.
func smoothedAnchors(_ lms: [FaceAnchors], index i: Int, windowMargin: Int = 12) -> FaceAnchors {
    let n = lms.count
    let halfWindow = windowMargin / 2
    let m = min(halfWindow, i, n - 1 - i)
    let count = lms[i].points.count

    var smoothed = [SIMD2<Double>](repeating: .zero, count: count)
    let total = 2 * m + 1
    for k in (i - m)...(i + m) {
        let points = lms[k].points
        for j in 0..<min(count, points.count) {
            smoothed[j] += points[j]
        }
    }
    let invTotal = 1.0 / Double(total)
    for j in 0..<count {
        smoothed[j] *= invTotal
    }

    // Preserve the current frame's centroid.
    let currentCentroid = centroid(of: lms[i].points, count: count)
    let smoothedCentroid = centroid(of: smoothed, count: count)
    let delta = currentCentroid - smoothedCentroid
    for j in 0..<count {
        smoothed[j] += delta
    }
    return FaceAnchors(points: smoothed)
}

private func centroid(of points: [SIMD2<Double>], count: Int) -> SIMD2<Double> {
    guard count > 0 else { return .zero }
    var sum = SIMD2<Double>.zero
    for j in 0..<min(count, points.count) {
        sum += points[j]
    }
    return sum / Double(count)
}

/// Closed-form least-squares similarity fit from `source` to `destination`.
/// Unlike OpenCV's LMEDS estimator used by the Python reference, this uses plain
/// least squares over all four points; with four real anchors it differs a little.
func estimateSimilarity(from source: [SIMD2<Double>], to destination: [SIMD2<Double>]) -> Affine2D? {
    let n = min(source.count, destination.count)
    guard n >= 1 else { return nil }

    var sourceMean = SIMD2<Double>.zero
    var destMean = SIMD2<Double>.zero
    for i in 0..<n {
        sourceMean += source[i]
        destMean += destination[i]
    }
    sourceMean /= Double(n)
    destMean /= Double(n)

    // Complex least squares: w = alpha * z + beta, alpha = a + i*b.
    var numeratorA = 0.0
    var numeratorB = 0.0
    var denominator = 0.0
    for i in 0..<n {
        let dx = source[i].x - sourceMean.x
        let dy = source[i].y - sourceMean.y
        let du = destination[i].x - destMean.x
        let dv = destination[i].y - destMean.y
        numeratorA += dx * du + dy * dv
        numeratorB += dx * dv - dy * du
        denominator += dx * dx + dy * dy
    }

    if denominator < 1e-12 {
        // Degenerate anchors: fall back to a pure translation, like a sanity fallback.
        return Affine2D(a: 1, b: 0,
                        tx: destMean.x - sourceMean.x,
                        ty: destMean.y - sourceMean.y)
    }

    let a = numeratorA / denominator
    let b = numeratorB / denominator
    let tx = destMean.x - (a * sourceMean.x - b * sourceMean.y)
    let ty = destMean.y - (b * sourceMean.x + a * sourceMean.y)
    return Affine2D(a: a, b: b, tx: tx, ty: ty)
}

/// Sample a source luma image at `(u, v)` with bilinear weights, treating out-of-bounds
/// taps as zero (OpenCV's `BORDER_CONSTANT` with value 0).
@inline(__always)
private func bilinearSample(_ pixels: [UInt8], width: Int, height: Int, u: Double, v: Double) -> UInt8 {
    let x0 = Int(u.rounded(.down))
    let y0 = Int(v.rounded(.down))
    let fx = u - Double(x0)
    let fy = v - Double(y0)

    @inline(__always)
    func pixel(_ x: Int, _ y: Int) -> Double {
        guard x >= 0, x < width, y >= 0, y < height else { return 0 }
        return Double(pixels[y * width + x])
    }

    let topLeft = pixel(x0, y0)
    let topRight = pixel(x0 + 1, y0)
    let bottomLeft = pixel(x0, y0 + 1)
    let bottomRight = pixel(x0 + 1, y0 + 1)

    let top = topLeft * (1 - fx) + topRight * fx
    let bottom = bottomLeft * (1 - fx) + bottomRight * fx
    let value = top * (1 - fy) + bottom * fy
    return UInt8(max(0, min(255, Int(value.rounded(.toNearestOrEven)))))
}

/// Warp a luma frame into the 256x256 reference face space.
/// Like `cv2.warpAffine(..., flags=INTER_LINEAR, borderMode=BORDER_CONSTANT, borderValue=0)`,
/// the transform maps source -> output and we sample the source using its inverse.
func warpToReference(source: [UInt8], width: Int, height: Int, transform: Affine2D) -> [UInt8] {
    let side = 256
    var out = [UInt8](repeating: 0, count: side * side)
    guard let inverse = transform.inverted() else { return out }

    for y in 0..<side {
        for x in 0..<side {
            let p = inverse.apply(SIMD2(Double(x), Double(y)))
            out[y * side + x] = bilinearSample(source, width: width, height: height, u: p.x, v: p.y)
        }
    }
    return out
}

/// Round half to even (numpy/Python `round`) after clamping, as in the reference.
func roundHalfToEven(_ value: Double) -> Int {
    Int(value.rounded(.toNearestOrEven))
}

func patchCenter(for mouth: SIMD2<Double>, crop: Int = 96, domain: Int = 256) -> (x: Int, y: Int) {
    let half = Double(crop / 2)
    let upper = Double(domain) - half
    let x = min(max(mouth.x, half), upper)
    let y = min(max(mouth.y, half), upper)
    return (roundHalfToEven(x), roundHalfToEven(y))
}

/// Cut the `crop x crop` patch around the clamped, rounded mouth position.
func extractPatch(from warped: [UInt8], mouth: SIMD2<Double>, domain: Int = 256, crop: Int = 96) -> [UInt8] {
    let half = crop / 2
    let center = patchCenter(for: mouth, crop: crop, domain: domain)
    let x0 = center.x - half
    let y0 = center.y - half

    var patch = [UInt8]()
    patch.reserveCapacity(crop * crop)
    for row in y0..<(y0 + crop) {
        let start = row * domain + x0
        patch.append(contentsOf: warped[start..<(start + crop)])
    }
    return patch
}

/// The aligned `crop x crop` mouth patch for frame `i`, given interpolated anchors.
/// Port of `_mouth_patch` in the Python reference.
func mouthPatch(frame: GrayFrame, lms: [FaceAnchors], index i: Int,
                crop: Int = 96, windowMargin: Int = 12) -> [UInt8] {
    let smoothed = smoothedAnchors(lms, index: i, windowMargin: windowMargin).points
    let transform = estimateSimilarity(from: smoothed, to: ReferenceFace.points) ?? .identity

    let mouth = transform.apply(smoothed.count > 3 ? smoothed[3] : .zero)
    var fromCut = transform
    let start = transform.apply(frame.origin)
    fromCut.tx = start.x
    fromCut.ty = start.y
    let warped = warpToReference(source: frame.pixels, width: frame.width, height: frame.height, transform: fromCut)
    return extractPatch(from: warped, mouth: mouth, domain: 256, crop: crop)
}

/// Mean of the mouth crops, 0...255.
func mouthBrightness(of clip: LipClip) -> Double {
    guard !clip.frames.isEmpty else { return 0 }
    var total = 0.0
    for value in clip.frames {
        total += Double(value)
    }
    return total / Double(clip.frames.count)
}

/// Mean absolute difference of consecutive mouth crops after removing each
/// crop's own mean.
func mouthMotion(of clip: LipClip) -> Double {
    let frameSize = 96 * 96
    guard clip.count > 1, clip.frames.count >= clip.count * frameSize else { return 0 }
    var means = [Double](repeating: 0, count: clip.count)
    for f in 0..<clip.count {
        let start = f * frameSize
        var total = 0.0
        for p in 0..<frameSize {
            total += Double(clip.frames[start + p])
        }
        means[f] = total / Double(frameSize)
    }
    var motion = 0.0
    for f in 1..<clip.count {
        let aStart = (f - 1) * frameSize
        let bStart = f * frameSize
        let ma = means[f - 1]
        let mb = means[f]
        var difference = 0.0
        for p in 0..<frameSize {
            let a = Double(clip.frames[aStart + p]) - ma
            let b = Double(clip.frames[bStart + p]) - mb
            difference += abs(a - b)
        }
        motion += difference / Double(frameSize)
    }
    return motion / Double(clip.count - 1)
}
