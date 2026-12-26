import Foundation
import Testing
@testable import SkyfallVoice

@Suite struct PlayedSoundTests {
    private func tone(_ time: Double) -> Float { Float(sin(2 * .pi * 440 * time)) }

    @Test("What was played is read back by time, though pieces come unevenly and the clock runs fast")
    func readsByTime() {
        // The speaker's clock is 200 ppm fast: 16000 samples take a little less than a second.
        let second = 1 / (1 + 200e-6)
        var played = PlayedSound()
        for n in 0..<500 {
            let start = Double(n * 320) / 16000 * second
            let samples = (0..<320).map { tone(start + Double($0) / 16000 * second) }
            played.add(samples, at: start + (n % 2 == 0 ? 0.001 : -0.001))
        }
        /// How many samples what is read is off, and how like the tone it is.
        func off(at time: Double) -> (shift: Int, likeness: Float) {
            let read = played.read(from: time, count: 1600)
            let likeness = (-16...16).map { shift in
                read.enumerated().reduce(Float(0)) { $0 + $1.element * tone(time + Double($1.offset + shift) / 16000) } / 800
            }
            let best = likeness.indices.max { likeness[$0] < likeness[$1] }!
            return (best - 16, likeness[best])
        }
        // Being off does no harm, the canceller finds the delay. It must not move: read as it came, the clock alone
        // would move it by 5 samples.
        let early = off(at: 8.1), late = off(at: 9.8)
        #expect(abs(early.shift) < 16 && abs(early.shift - late.shift) <= 2)
        #expect(early.likeness > 0.98 && late.likeness > 0.98)
    }

    @Test("Silence where nothing is known, also after a gap")
    func gaps() {
        var played = PlayedSound()
        played.add([Float](repeating: 1, count: 1600), at: 1)
        played.add([Float](repeating: 1, count: 1600), at: 1.5)
        let read = played.read(from: 0.9, count: 16000)
        #expect(read[800] == 0 && read[2400] == 1 && read[4800] == 0 && read[10400] == 1 && read[12000] == 0)
        #expect(played.read(from: 5, count: 10) == [Float](repeating: 0, count: 10))
    }
}

/// These need libskyfall_echo.dylib (scripts/build_echo.sh).
@Suite(.enabled(if: EchoLibrary.shared != nil)) struct EchoCancellerTests {
    private func noise(_ count: Int, seed: UInt64) -> [Float] {
        var state = seed
        return (0..<count).map { _ in
            state = state &* 6_364_136_223_846_793_005 &+ 1
            return Float(Int32(truncatingIfNeeded: state >> 32)) / Float(Int32.max) * 0.1
        }
    }
    private func power(_ x: some Collection<Float>) -> Float { x.reduce(0) { $0 + $1 * $1 } / Float(x.count) }
    private func canceller() -> EchoCanceller { EchoCanceller(library: EchoLibrary.shared!)! }

    @Test("Nothing changes while the Mac is quiet")
    func quiet() {
        let microphone = noise(16000, seed: 1)
        let out = canceller().clean(microphone, played: [Float](repeating: 0, count: 16000))
        // One block late.
        #expect(out.voice[64...] == microphone[..<(16000 - 64)])
        #expect(out.judged == out.voice)
    }

    @Test("Nothing changes on headphones, once that is known")
    func headphones() {
        let room = noise(160_000, seed: 2).map { $0 * 0.003 }
        var microphone = room
        let voice = noise(16000, seed: 3)
        for i in voice.indices { microphone[128_000 + i] += voice[i] }
        let out = canceller().clean(microphone, played: noise(160_000, seed: 4))
        #expect(out.voice[128_064..<144_064] == microphone[128_000..<144_000])
        #expect(out.judged[128_064..<144_064] == microphone[128_000..<144_000])
    }

    @Test("An echo is taken out, and pieces of any size give the same")
    func echo() {
        let played = noise(160_000, seed: 5)
        let microphone = (0..<160_000).map { $0 >= 1600 ? played[$0 - 1600] * 0.5 : 0 }
        let out = canceller().clean(microphone, played: played)
        #expect(power(out.voice[128_000...]) < 0.01 * power(microphone[128_000...]))
        #expect(power(out.judged[128_000...]) < 0.01 * power(microphone[128_000...]))
        let other = canceller()
        var pieces = CleanedSound()
        for start in stride(from: 0, to: 160_000, by: 777) {
            let range = start..<min(start + 777, 160_000)
            let part = other.clean(Array(microphone[range]), played: Array(played[range]))
            #expect(part.voice.count == part.judged.count)
            pieces.voice += part.voice
            pieces.judged += part.judged
        }
        #expect(pieces == out)
    }

    @Test("A voice over an echo is noticed, however low the microphone is set", arguments: [Float(1), 0.03])
    func level(_ gain: Float) {
        let played = noise(192_000, seed: 6), room = noise(192_000, seed: 7), voice = noise(16000, seed: 8)
        var microphone = (0..<192_000).map { ($0 >= 1600 ? played[$0 - 1600] * 0.5 : 0) + room[$0] * 0.003 }
        for i in voice.indices { microphone[160_000 + i] += voice[i] * 0.5 }
        let out = canceller().clean(microphone.map { $0 * gain }, played: played)
        // Whole, not turned down with the echo.
        let spoken = 164_000..<174_000
        #expect(power(out.judged[spoken]) > 0.8 * power(out.voice[spoken]))
        #expect(power(out.judged[spoken]) > 100 * power(out.judged[140_000..<150_000]))
    }

    @Test("The microphone waits for what was played, but not for ever")
    func waits() {
        var aligner = EchoAligner(canceller: canceller())
        let chunk = [Float](repeating: 0.01, count: 1600)
        // Nothing is captured: it goes straight through.
        #expect(aligner.heard(chunk, at: 0).count == 1)
        #expect(aligner.setCapturing(true).isEmpty)
        #expect(aligner.heard(chunk, at: 0.1).isEmpty)
        #expect(aligner.played(chunk, at: 0.1).count == 1)
        // The capture hangs.
        #expect(aligner.heard(chunk, at: 0.2).isEmpty)
        #expect(aligner.heard(chunk, at: 0.3).isEmpty)
        #expect(aligner.heard(chunk, at: 0.4).count == 1)
        // It ends: what waits comes out, nothing is lost.
        #expect(aligner.setCapturing(false).count == 2)
    }
}
