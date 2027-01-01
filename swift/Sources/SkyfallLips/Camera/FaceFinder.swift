import Foundation
import CoreGraphics
import Vision
import simd

enum FaceFinder {
    /// Detect the largest face and reduce its Vision landmarks to four anchors.
    static func anchors(in frame: GrayFrame) throws -> FaceAnchors? {
        guard frame.width > 0, frame.height > 0,
              frame.pixels.count >= frame.width * frame.height else {
            throw LipCamError.invalidFrame
        }

        let pixelCount = frame.width * frame.height
        let data = Data(frame.pixels.prefix(pixelCount))
        guard let provider = CGDataProvider(data: data as CFData),
              let image = CGImage(width: frame.width,
                                  height: frame.height,
                                  bitsPerComponent: 8,
                                  bitsPerPixel: 8,
                                  bytesPerRow: frame.width,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                                  provider: provider,
                                  decode: nil,
                                  shouldInterpolate: false,
                                  intent: .defaultIntent) else {
            throw LipCamError.invalidFrame
        }

        let request = VNDetectFaceLandmarksRequest()
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up, options: [:])
        try handler.perform([request])

        guard let observations = request.results, !observations.isEmpty else { return nil }
        let largest = observations.max { lhs, rhs in
            let lhsArea = lhs.boundingBox.width * lhs.boundingBox.height
            let rhsArea = rhs.boundingBox.width * rhs.boundingBox.height
            return lhsArea < rhsArea
        }
        guard let face = largest, let landmarks = face.landmarks else { return nil }
        let box = face.boundingBox

        func regionPoints(_ region: VNFaceLandmarkRegion2D?) -> [SIMD2<Double>] {
            guard let region, region.pointCount > 0 else { return [] }
            let normalized = region.normalizedPoints
            var points: [SIMD2<Double>] = []
            points.reserveCapacity(Int(region.pointCount))
            for i in 0..<min(Int(region.pointCount), normalized.count) {
                let p = normalized[i]
                // Vision landmark points are relative to the face bounding box, y up.
                let nx = Double(box.origin.x + p.x * box.width)
                let ny = Double(box.origin.y + p.y * box.height)
                // Flip to image pixels, y down.
                points.append(SIMD2(nx * Double(frame.width),
                                    (1.0 - ny) * Double(frame.height)))
            }
            return points
        }

        func mean(_ points: [SIMD2<Double>]) -> SIMD2<Double> {
            guard !points.isEmpty else { return .zero }
            var sum = SIMD2<Double>.zero
            for p in points { sum += p }
            return sum / Double(points.count)
        }

        let leftEyePoints = regionPoints(landmarks.leftEye)
        let rightEyePoints = regionPoints(landmarks.rightEye)
        let outerLipPoints = regionPoints(landmarks.outerLips)
        let innerLipPoints = regionPoints(landmarks.innerLips)
        let nosePoints = regionPoints(landmarks.nose)

        guard !leftEyePoints.isEmpty, !rightEyePoints.isEmpty,
              !outerLipPoints.isEmpty, !innerLipPoints.isEmpty,
              !nosePoints.isEmpty else {
            return nil
        }

        let leftEye = mean(leftEyePoints)
        let rightEye = mean(rightEyePoints)
        // Subject's right eye is the one on the image left (unmirrored frame).
        let eyeOnImageLeft: SIMD2<Double>
        let eyeOnImageRight: SIMD2<Double>
        if rightEye.x <= leftEye.x {
            eyeOnImageLeft = rightEye
            eyeOnImageRight = leftEye
        } else {
            eyeOnImageLeft = leftEye
            eyeOnImageRight = rightEye
        }

        let mouth = mean(outerLipPoints + innerLipPoints)
        let betweenEyes = (eyeOnImageLeft + eyeOnImageRight) * 0.5

        // Face's own down direction: from between the eyes towards the mouth.
        let down = mouth - betweenEyes
        let downLength = sqrt(down.x * down.x + down.y * down.y)
        let unitDown = downLength > 1e-9 ? down / downLength : SIMD2<Double>(0, 1)

        // Nose base = mean of the lowest third of the nose region along `unitDown`.
        let rankedNose = nosePoints.sorted { lhs, rhs in
            simd_dot(lhs, unitDown) > simd_dot(rhs, unitDown)
        }
        let noseBaseCount = max(1, rankedNose.count - (2 * rankedNose.count) / 3)
        let noseBase = mean(Array(rankedNose.prefix(noseBaseCount)))

        return FaceAnchors(points: [eyeOnImageLeft, eyeOnImageRight, noseBase, mouth])
    }
}
