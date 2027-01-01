import Foundation
import CoreVideo
import Darwin

/// Copy the luma plane of a planar 4:2:0 / 8-bit pixel buffer, honouring its row stride.
func copyLuma(from pixelBuffer: CVPixelBuffer) -> (width: Int, height: Int, pixels: [UInt8])? {
    CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

    let format = CVPixelBufferGetPixelFormatType(pixelBuffer)
    let isPlanar = CVPixelBufferIsPlanar(pixelBuffer)

    if isPlanar {
        guard CVPixelBufferGetPlaneCount(pixelBuffer) > 0,
              let base = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0) else { return nil }
        let width = CVPixelBufferGetWidthOfPlane(pixelBuffer, 0)
        let height = CVPixelBufferGetHeightOfPlane(pixelBuffer, 0)
        let bytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0)
        guard width > 0, height > 0, bytesPerRow >= width else { return nil }

        var pixels = [UInt8](repeating: 0, count: width * height)
        pixels.withUnsafeMutableBytes { destination in
            guard let destinationBase = destination.baseAddress else { return }
            for y in 0..<height {
                let sourceRow = base.advanced(by: y * bytesPerRow)
                memcpy(destinationBase.advanced(by: y * width), sourceRow, width)
            }
        }
        return (width, height, pixels)
    }

    // Non-planar fallback (e.g. a 32-bit BGRA buffer).
    guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else { return nil }
    let width = CVPixelBufferGetWidth(pixelBuffer)
    let height = CVPixelBufferGetHeight(pixelBuffer)
    let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
    guard width > 0, height > 0 else { return nil }

    if format == kCVPixelFormatType_32BGRA || format == kCVPixelFormatType_32ARGB ||
        format == kCVPixelFormatType_32RGBA || format == kCVPixelFormatType_32ABGR {
        let bytesPerPixel = 4
        guard bytesPerRow >= width * bytesPerPixel else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height)
        let rowBase = base.assumingMemoryBound(to: UInt8.self)
        let bAt = (format == kCVPixelFormatType_32ARGB || format == kCVPixelFormatType_32ABGR) ? 1 : 0
        let rAt = (format == kCVPixelFormatType_32RGBA || format == kCVPixelFormatType_32ABGR) ? 1 : 2
        for y in 0..<height {
            for x in 0..<width {
                let offset = y * bytesPerRow + x * bytesPerPixel
                let b = Int(rowBase[offset + bAt])
                let g = Int(rowBase[offset + 1])
                let r = Int(rowBase[offset + rAt])
                pixels[y * width + x] = UInt8((54 * r + 183 * g + 19 * b) >> 8)
            }
        }
        return (width, height, pixels)
    }

    if format == kCVPixelFormatType_OneComponent8 || format == kCVPixelFormatType_8Indexed {
        guard bytesPerRow >= width else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height)
        let rowBase = base.assumingMemoryBound(to: UInt8.self)
        pixels.withUnsafeMutableBytes { destination in
            guard let destinationBase = destination.baseAddress else { return }
            for y in 0..<height {
                memcpy(destinationBase.advanced(by: y * width),
                       rowBase.advanced(by: y * bytesPerRow), width)
            }
        }
        return (width, height, pixels)
    }

    return nil
}
