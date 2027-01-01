import Foundation

/// Nearest-in-time resampling to exactly 25 fps, starting at the first frame's time.
/// Frames and their anchors are resampled together; ties keep the earlier frame.
func resampleTo25FPS(frames: [GrayFrame], anchors: [FaceAnchors?]) -> (frames: [GrayFrame], anchors: [FaceAnchors?]) {
    guard let first = frames.first else { return ([], []) }
    let start = first.time
    let lastTime = max(frames.last?.time ?? start, start)
    let epsilon = 1e-9

    var outFrames: [GrayFrame] = []
    var outAnchors: [FaceAnchors?] = []
    outFrames.reserveCapacity(max(1, Int(((lastTime - start) * 25.0).rounded(.up)) + 1))

    var nearestIndex = 0
    var k = 0
    while true {
        let target = start + Double(k) / 25.0
        if target > lastTime + epsilon { break }

        while nearestIndex + 1 < frames.count {
            let currentDistance = abs(frames[nearestIndex].time - target)
            let nextDistance = abs(frames[nearestIndex + 1].time - target)
            if nextDistance < currentDistance {
                nearestIndex += 1
            } else {
                break
            }
        }

        outFrames.append(frames[nearestIndex])
        outAnchors.append(anchors.indices.contains(nearestIndex) ? anchors[nearestIndex] : nil)
        k += 1
    }
    return (outFrames, outAnchors)
}

/// Turns per-frame luma images and (possibly missing) face anchors into 25 fps,
/// aligned 96x96 mouth crops. Mirrors `mouth_rois` in LipFlow.
enum MouthCropper {
    static func crops(frames: [GrayFrame], anchors: [FaceAnchors?]) -> LipClip? {
        guard !frames.isEmpty else { return nil }

        let resampled = resampleTo25FPS(frames: frames, anchors: anchors)
        let resampledFrames = resampled.frames
        let resampledAnchors = resampled.anchors
        guard !resampledFrames.isEmpty else { return nil }

        let facesFound = resampledAnchors.reduce(0) { $0 + ($1 == nil ? 0 : 1) }
        guard let lms = interpolateAnchors(resampledAnchors) else { return nil }

        let crop = 96
        var bytes = [UInt8]()
        bytes.reserveCapacity(resampledFrames.count * crop * crop)
        for i in resampledFrames.indices {
            let patch = mouthPatch(frame: resampledFrames[i], lms: lms, index: i, crop: crop, windowMargin: 12)
            bytes.append(contentsOf: patch)
        }

        return LipClip(frames: bytes, count: resampledFrames.count, facesFound: facesFound)
    }
}
