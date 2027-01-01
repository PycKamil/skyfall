import Foundation
import simd

/// Four facial anchor points in image pixels, y down:
/// subject's right eye (image left), subject's left eye, nose base, mouth centre.
struct FaceAnchors: Sendable {
    var points: [SIMD2<Double>]

    init(points: [SIMD2<Double>]) {
        self.points = points
    }
}

/// A single luma frame, row-major, with its presentation time in seconds.
struct GrayFrame: Sendable {
    let width, height: Int
    let pixels: [UInt8]
    let time: Double
    /// Where this cut starts in the full picture. Anchors are always in full-picture pixels.
    var origin = SIMD2<Double>.zero

    init(width: Int, height: Int, pixels: [UInt8], time: Double) {
        self.width = width
        self.height = height
        self.pixels = pixels
        self.time = time
    }
}

/// 25 fps aligned 96x96 mouth crops: `count * 96 * 96` bytes, row-major.
struct LipClip: Sendable {
    let frames: [UInt8]
    let count: Int
    let facesFound: Int

    init(frames: [UInt8], count: Int, facesFound: Int) {
        self.frames = frames
        self.count = count
        self.facesFound = facesFound
    }
}

enum LipCamError: Error {
    case invalidFrame
    case noCamera
    case cameraDenied
    case configurationFailed
    case cancelled
}
