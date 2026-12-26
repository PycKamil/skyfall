import Foundation

// ---------------------------------------------------------------------------
// PlayedSound — what the Mac played, by the time it was played
//
// The microphone and the speakers have clocks of their own: they run a little
// apart, and their sound arrives in pieces of different sizes. The canceller
// has to get both side by side, or the echo wanders away from what it learned.
// Every piece carries the time of the computer's clock, so what was played is
// read back by the time of the microphone's samples, between the samples where
// need be.
// ---------------------------------------------------------------------------

/// Times of pieces that follow each other. The computer's clock is read at uneven moments; the sound itself is even.
struct SteadyClock {
    static let rate = 16000.0
    /// More than this and it is a gap, not unevenness: 30 ms.
    private static let gap = 0.03
    /// Unevenness is averaged over about this long. What little of it is left moves the echo, and the canceller has to
    /// learn it anew.
    private static let memory = 4.0

    private var next: Double?
    /// Seconds a second of samples takes, less one.
    private var drift = 0.0

    /// The time to give a piece that was stamped `time`; `continues` is false after a gap.
    mutating func place(_ time: Double, count: Int) -> (time: Double, continues: Bool) {
        let expected = next ?? time
        let continues = next != nil && abs(time - expected) < Self.gap
        let length = Double(count) / Self.rate, share = min(length / Self.memory, 1)
        let off = time - expected
        let placed = continues ? expected + off * share : time
        if continues { drift += off * share * share / (4 * length) }
        next = placed + length * (1 + drift)
        return (placed, continues)
    }
}

/// One thread at a time.
struct PlayedSound {
    /// 2 s: longer than the microphone is ever behind.
    private static let kept = 2.0

    private struct Piece {
        var start: Double
        var samples: [Float]
        /// Where the next piece begins, which says how long these samples really took.
        var end: Double
    }

    private var pieces = [Piece]()
    private var clock = SteadyClock()

    /// Up to when it is known what played.
    var end: Double { pieces.last?.end ?? -.infinity }

    mutating func add(_ samples: [Float], at time: Double) {
        guard !samples.isEmpty else { return }
        let (start, continues) = clock.place(time, count: samples.count)
        if continues, let last = pieces.indices.last { pieces[last].end = start }
        pieces.append(Piece(start: start, samples: samples, end: start + Double(samples.count) / SteadyClock.rate))
        pieces.removeAll { $0.end < start - Self.kept }
    }

    mutating func removeAll() { self = PlayedSound() }

    /// `count` samples of 16 kHz from `time` on; silence where nothing is known.
    func read(from time: Double, count: Int) -> [Float] {
        var out = [Float](repeating: 0, count: count)
        guard var index = pieces.firstIndex(where: { $0.end > time }) else { return out }
        for i in 0..<count {
            let at = time + Double(i) / SteadyClock.rate
            while pieces[index].end <= at {
                index += 1
                guard index < pieces.count else { return out }
            }
            let piece = pieces[index]
            guard at >= piece.start else { continue }
            let place = (at - piece.start) / (piece.end - piece.start) * Double(piece.samples.count)
            let n = min(Int(place), piece.samples.count - 1), part = Float(place - Double(n))
            // A curve through four samples: a straight line would dull the high tones.
            let a = sample(index, n - 1), b = piece.samples[n], c = sample(index, n + 1), d = sample(index, n + 2)
            out[i] = b + 0.5 * part * (c - a + part * (2 * a - 5 * b + 4 * c - d + part * (3 * (b - c) + d - a)))
        }
        return out
    }

    private func sample(_ index: Int, _ n: Int) -> Float {
        let samples = pieces[index].samples
        if n < 0 {
            let before = index > 0 && pieces[index - 1].end == pieces[index].start ? pieces[index - 1].samples : []
            return before.last ?? samples[0]
        }
        if n < samples.count { return samples[n] }
        let isNext = index + 1 < pieces.count && pieces[index + 1].start == pieces[index].end
        let after = isNext ? pieces[index + 1].samples : []
        let m = n - samples.count
        return m < after.count ? after[m] : samples[samples.count - 1]
    }
}

/// Puts the microphone and what the Mac plays side by side and cleans the one of the other. The microphone waits for
/// what was played at the same time, which comes a few hundredths of a second later. One thread at a time.
public struct EchoAligner {
    /// The longest the microphone waits: 150 ms.
    private static let patience = 0.15

    private let canceller: EchoCanceller
    private var played = PlayedSound()
    private var clock = SteadyClock()
    private var waiting = [(time: Double, samples: [Float])]()
    /// The Mac's sound is being captured: only then is there something to wait for.
    private var capturing = false

    public init(canceller: EchoCanceller) { self.canceller = canceller }

    public mutating func setCapturing(_ on: Bool) -> [CleanedSound] {
        capturing = on
        if on { played.removeAll() }
        return ready()
    }

    /// `time`: when the first sample was played, in seconds of the computer's clock.
    public mutating func played(_ samples: [Float], at time: Double) -> [CleanedSound] {
        played.add(samples, at: time)
        return ready()
    }

    /// `time`: when the first sample was recorded, on the same clock.
    public mutating func heard(_ samples: [Float], at time: Double) -> [CleanedSound] {
        guard !samples.isEmpty else { return [] }
        waiting.append((clock.place(time, count: samples.count).time, samples))
        return ready()
    }

    private mutating func ready() -> [CleanedSound] {
        guard let newest = waiting.last.map(Self.end) else { return [] }
        var out = [CleanedSound]()
        while let first = waiting.first {
            let end = Self.end(first)
            guard !capturing || played.end >= end || newest - end >= Self.patience else { break }
            waiting.removeFirst()
            out.append(canceller.clean(first.samples, played: played.read(from: first.time, count: first.samples.count)))
        }
        return out
    }

    private static func end(_ chunk: (time: Double, samples: [Float])) -> Double {
        chunk.time + Double(chunk.samples.count) / SteadyClock.rate
    }
}
