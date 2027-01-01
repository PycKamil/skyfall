import Foundation

struct SplitMix64: RandomNumberGenerator, Sendable {
    private(set) var state: UInt64

    init(seed: UInt64 = 0) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

struct Variation: Sendable {
    struct Gap: Sendable, Equatable {
        var start: Int
        var length: Int

        init(start: Int, length: Int) {
            self.start = start
            self.length = length
        }
    }

    var offsetY: Int
    var offsetX: Int
    var mirror: Bool
    var gain: Double
    var shift: Double
    var gaps: [Gap]

    init(offsetY: Int, offsetX: Int, mirror: Bool, gain: Double, shift: Double, gaps: [Gap]) {
        self.offsetY = offsetY
        self.offsetX = offsetX
        self.mirror = mirror
        self.gain = gain
        self.shift = shift
        self.gaps = gaps
    }

    init(frames: Int, using rng: inout some RandomNumberGenerator) {
        let oy = Int.random(in: 0...8, using: &rng)
        let ox = Int.random(in: 0...8, using: &rng)
        let flip = Bool.random(using: &rng)
        let g = Double.random(in: 0.85...1.15, using: &rng)
        let b = Double.random(in: -0.3...0.3, using: &rng)
        let starts = max(1, frames - 10)
        var made: [Gap] = []
        made.reserveCapacity(2)
        for _ in 0..<2 {
            let start = Int.random(in: 0..<starts, using: &rng)
            let length = Int.random(in: 0...10, using: &rng)
            made.append(Gap(start: start, length: length))
        }
        offsetY = oy
        offsetX = ox
        mirror = flip
        gain = g
        shift = b
        gaps = made
    }

    func stream(_ pixels: [UInt8], frames: Int, side: Int = 96) -> [Float] {
        let crop = 88
        precondition(side >= crop)
        precondition(offsetX >= 0 && offsetX <= side - crop)
        precondition(offsetY >= 0 && offsetY <= side - crop)
        precondition(pixels.count == frames * side * side)
        guard frames > 0 else { return [] }
        var output = [Float](repeating: 0, count: frames * crop * crop)
        let gain32 = Float(gain)
        let shift32 = Float(shift)
        let sourceFrameStride = side * side
        let outputFrameStride = crop * crop
        for frame in 0..<frames {
            let sourceFrame = frame * sourceFrameStride
            let outputFrame = frame * outputFrameStride
            for y in 0..<crop {
                let sourceRow = sourceFrame + (offsetY + y) * side
                let outputRow = outputFrame + y * crop
                for x in 0..<crop {
                    let sourceX = mirror ? offsetX + (crop - 1 - x) : offsetX + x
                    let value = (Float(pixels[sourceRow + sourceX]) / 255.0 - 0.421) / 0.165
                    output[outputRow + x] = value * gain32 + shift32
                }
            }
        }
        for gap in gaps {
            let start = max(0, min(frames, gap.start))
            let end = max(start, min(frames, gap.start + max(0, gap.length)))
            guard end > start else { continue }
            var total = 0.0
            for value in output { total += Double(value) }
            let mean = Float(total / Double(output.count))
            let from = start * outputFrameStride
            let to = end * outputFrameStride
            for i in from..<to { output[i] = mean }
        }
        return output
    }

    static let plain = Variation(offsetY: 4, offsetX: 4, mirror: false, gain: 1, shift: 0, gaps: [])
}
