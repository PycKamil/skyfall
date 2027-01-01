import Foundation
import Testing
@testable import SkyfallLips

@Test func splitMix64IsStable() {
    var a = SplitMix64(seed: 0)
    let first = a.next()
    let second = a.next()
    var b = SplitMix64(seed: 0)
    #expect(b.next() == first)
    #expect(b.next() == second)
    #expect(first != second)
    var c = SplitMix64(seed: 1)
    #expect(c.next() != first)
}

@Test func randomRangesAndDeterminism() {
    var rng = SplitMix64(seed: 42)
    let first = Variation(frames: 60, using: &rng)
    #expect((0...8).contains(first.offsetY))
    #expect((0...8).contains(first.offsetX))
    #expect((0.85...1.15).contains(first.gain))
    #expect((-0.3...0.3).contains(first.shift))
    #expect(first.gaps.count == 2)
    for gap in first.gaps {
        #expect((0..<50).contains(gap.start))
        #expect((0...10).contains(gap.length))
    }
    var rngAgain = SplitMix64(seed: 42)
    let second = Variation(frames: 60, using: &rngAgain)
    #expect(first.offsetY == second.offsetY)
    #expect(first.offsetX == second.offsetX)
    #expect(first.mirror == second.mirror)
    #expect(first.gain == second.gain)
    #expect(first.shift == second.shift)
    #expect(first.gaps == second.gaps)

    var shortRng = SplitMix64(seed: 9)
    for _ in 0..<20 {
        let v = Variation(frames: 5, using: &shortRng)
        #expect(v.gaps.allSatisfy { $0.start == 0 && (0...10).contains($0.length) })
    }
}

private func pattern(frames: Int, side: Int = 96) -> [UInt8] {
    (0..<(frames * side * side)).map { UInt8(($0 * 13 + 17) % 256) }
}

private func norm(_ v: UInt8, gain: Double = 1, shift: Double = 0) -> Float {
    let x = (Float(v) / 255.0 - 0.421) / 0.165
    return x * Float(gain) + Float(shift)
}

@Test func streamCropsNormalisesMirrorsAndShifts() {
    let frames = 2
    let pixels = pattern(frames: frames)
    let v = Variation(offsetY: 3, offsetX: 5, mirror: false, gain: 1.1, shift: -0.2, gaps: [])
    let out = v.stream(pixels, frames: frames)
    #expect(out.count == frames * 88 * 88)
    for y in 0..<88 {
        for x in 0..<88 {
            let src = pixels[(3 + y) * 96 + (5 + x)]
            #expect(abs(out[y * 88 + x] - norm(src, gain: 1.1, shift: -0.2)) < 1e-5)
        }
    }
    let mirrored = Variation(offsetY: 3, offsetX: 5, mirror: true, gain: 1.1, shift: -0.2, gaps: [])
    let outMirror = mirrored.stream(pixels, frames: frames)
    for y in 0..<88 {
        for x in 0..<88 {
            #expect(outMirror[y * 88 + x] == out[y * 88 + (87 - x)])
        }
    }
    var rng = SplitMix64(seed: 1)
    let random = Variation(frames: frames, using: &rng)
    #expect(random.stream(pixels, frames: frames).count == frames * 88 * 88)
}

@Test func gapsAreSetToTheMean() {
    let frames = 3
    var pixels = [UInt8](repeating: 0, count: frames * 96 * 96)
    for i in 0..<(96 * 96) {
        pixels[i] = 0
        pixels[96 * 96 + i] = 100
        pixels[2 * 96 * 96 + i] = 255
    }
    let v = Variation(offsetY: 0, offsetX: 0, mirror: false, gain: 1.0, shift: 0.0,
                      gaps: [Variation.Gap(start: 1, length: 1)])
    let out = v.stream(pixels, frames: frames)
    let f0 = norm(0)
    let f1 = norm(100)
    let f2 = norm(255)
    let mean = (f0 + f1 + f2) / 3
    for x in 0..<(88 * 88) {
        #expect(out[x] == f0)
        #expect(abs(out[88 * 88 + x] - mean) < 1e-4)
        #expect(out[2 * 88 * 88 + x] == f2)
    }
}

@Test func plainIsCentreCropAndNormalise() {
    let frames = 2
    let pixels = pattern(frames: frames)
    let out = Variation.plain.stream(pixels, frames: frames)
    #expect(out.count == frames * 88 * 88)
    for y in 0..<88 {
        for x in 0..<88 {
            let src = pixels[(4 + y) * 96 + (4 + x)]
            #expect(abs(out[y * 88 + x] - norm(src)) < 1e-5)
        }
    }
    let constant = [UInt8](repeating: 128, count: 96 * 96)
    let flat = Variation.plain.stream(constant, frames: 1)
    #expect(flat.allSatisfy { abs($0 - norm(128)) < 1e-5 })
}
