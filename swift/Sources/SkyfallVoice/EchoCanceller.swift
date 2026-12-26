import Foundation

// ---------------------------------------------------------------------------
// EchoCanceller — the microphone without what the Mac plays
//
// The library gives two sounds. One is the microphone less the echo its filter
// predicts: some echo is left, but the voice is whole. In the other the rest is
// turned down as well, and with it a good part of a voice that speaks at the
// same time. So the recognizer gets the first, and the second decides whether
// anyone speaks. When the first clearly holds more than the filter usually
// leaves, that is a voice, and it decides instead: over music the second would
// have nothing left of it.
//
// Nothing is changed while the Mac is quiet, nor on headphones, where what it
// plays never reaches the microphone.
// ---------------------------------------------------------------------------

/// One canceller, fed block by block. One thread at a time.
private final class EchoFilter {
    /// How much of the room's answer it covers: 120 ms in blocks of 4 ms.
    private static let roomBlocks: UInt32 = 30

    private let library: EchoLibrary
    private let handle: OpaquePointer

    init?(library: EchoLibrary) {
        guard let handle = library.create(Self.roomBlocks) else { return nil }
        self.library = library
        self.handle = handle
    }

    deinit { library.free(handle) }

    /// All four are `EchoLibrary.block` long; the results are one block late.
    func process(_ microphone: [Float], _ played: [Float], subtracted: inout [Float], turnedDown: inout [Float]) {
        library.process(handle, microphone, played, &subtracted, &turnedDown)
    }
}

/// 16 kHz sound that has been through the canceller.
public struct CleanedSound: Sendable, Equatable {
    /// For the recognizer.
    public var voice: [Float]
    /// For whoever decides if someone speaks; as long as `voice`.
    public var judged: [Float]

    public init(voice: [Float] = [], judged: [Float] = []) {
        self.voice = voice
        self.judged = judged
    }
}

/// One thread at a time.
public final class EchoCanceller {
    private static let block = EchoLibrary.block
    /// An echo can come this long after the last sound: 1 s.
    private static let tailBlocks = 250
    /// Below this (-72 dB) nothing is playing.
    private static let audible: Float = 0.00025

    private let filter: EchoFilter
    private var waitingMicrophone = [Float]()
    private var waitingPlayed = [Float]()
    /// The microphone's last block: the filter answers one late.
    private var before = [Float](repeating: 0, count: block)
    private var subtracted = [Float](repeating: 0, count: block)
    private var turnedDown = [Float](repeating: 0, count: block)
    private var quietBlocks = tailBlocks
    private var levels = EchoLevels()
    /// What went out in the last block, to pass from one to the other without a click.
    private var voiceMix: Float = 0
    private var judgedMix = SIMD3<Float>(1, 0, 0)

    public init?(library: EchoLibrary) {
        guard let filter = EchoFilter(library: library) else { return nil }
        self.filter = filter
    }

    /// `played` is what the Mac played over the same time, as long as `microphone`. What does not fill a block waits
    /// for the next call.
    public func clean(_ microphone: [Float], played: [Float]) -> CleanedSound {
        waitingMicrophone += microphone
        waitingPlayed += played
        var out = CleanedSound()
        out.voice.reserveCapacity(waitingMicrophone.count)
        out.judged.reserveCapacity(waitingMicrophone.count)
        var start = 0
        while start + Self.block <= waitingMicrophone.count {
            let end = start + Self.block
            step(Array(waitingMicrophone[start..<end]), Array(waitingPlayed[start..<end]), into: &out)
            start = end
        }
        waitingMicrophone.removeFirst(start)
        waitingPlayed.removeFirst(start)
        return out
    }

    private func step(_ microphone: [Float], _ played: [Float], into out: inout CleanedSound) {
        quietBlocks = played.contains { abs($0) > Self.audible } ? 0 : quietBlocks + 1
        let raw = before
        before = microphone
        var voice: Float = 0
        var judged = SIMD3<Float>(1, 0, 0)
        // Also while nothing plays: with gaps in what it hears, the filter learns the room worse.
        filter.process(microphone, played, subtracted: &subtracted, turnedDown: &turnedDown)
        levels.add(microphone: raw, subtracted: subtracted, turnedDown: turnedDown, played: played)
        if quietBlocks < Self.tailBlocks, levels.reaches != false {
            voice = 1
            judged = levels.speaking ? [0, 1, 0] : [0, 0, 1]
        }
        for i in 0..<Self.block {
            let part = Float(i + 1) / Float(Self.block)
            let voiceNow = voiceMix + (voice - voiceMix) * part
            let judgedNow = judgedMix + (judged - judgedMix) * part
            out.voice.append(voiceNow == 0 ? raw[i] : raw[i] * (1 - voiceNow) + subtracted[i] * voiceNow)
            out.judged.append(
                judgedNow.x == 1 ? raw[i] : judgedNow.x * raw[i] + judgedNow.y * subtracted[i] + judgedNow.z * turnedDown[i]
            )
        }
        voiceMix = voice
        judgedMix = judged
    }
}

/// What the levels of the sounds say: whether the Mac is heard at all, and whether someone speaks over it.
struct EchoLevels {
    /// Levels are compared over 40 ms.
    private static let frameBlocks = 10
    /// 6 s, of which the usual level is found.
    private static let remembered = 150
    /// Sound played before the filter is trusted: 2 s.
    private static let learnFrames = 50
    /// And before the microphone counts as out of reach when nothing could be taken out: 6 s.
    private static let giveUpFrames = 150
    /// An echo this much stronger than the quiet room tells how well it is taken out: 10 dB.
    private static let overQuiet: Float = 10
    /// A room falls silent after a sound: by this much a frame, in dB.
    private static let fade: Float = 1
    /// A voice is this much more than the usual rest of the echo, in dB...
    private static let overRest: Float = 5
    /// ...and, unless what plays is steady, also clear in the turned-down sound: over its usual level, and not much
    /// below the other. What is left of a video comes and goes like a voice.
    private static let overFloor: Float = 8
    private static let mostTurnedDown: Float = -36
    /// Music is steady: over 3 s most of it is within this many dB.
    private static let steadyFrames = 75
    private static let steadySwing: Float = 14
    /// Frames that have to agree, and for how long a voice then counts.
    private static let agreeing = 2
    private static let holdFrames = 10

    /// Whether what the Mac plays gets into the microphone; nil: not known yet.
    private(set) var reaches: Bool?
    private(set) var speaking = false

    // The frame so far.
    private var blocks = 0
    private var sums = SIMD4<Float>.zero
    private var turnedDownSum: Float = 0

    /// Frames in which something played.
    private var frames = 0
    /// Frames in which most of the microphone was echo, and in a row in which it heard only the room.
    private var removed = 0
    private var unheard = 0
    /// The power of the quiet room; rises slowly.
    private var quiet: Float = 1
    /// The echo's power, fading like the room.
    private var echoPeak: Float = 0
    private var rests = RecentLevels(limit: remembered)
    private var turnedDownLevels = RecentLevels(limit: remembered)
    private var playedLevels = RecentLevels(limit: steadyFrames)
    private var agreed = 0
    private var hold = 0

    mutating func add(microphone: [Float], subtracted: [Float], turnedDown: [Float], played: [Float]) {
        for i in microphone.indices {
            let echo = microphone[i] - subtracted[i]
            sums += SIMD4(microphone[i] * microphone[i], subtracted[i] * subtracted[i], echo * echo, played[i] * played[i])
            turnedDownSum += turnedDown[i] * turnedDown[i]
        }
        blocks += 1
        guard blocks == Self.frameBlocks else { return }
        let count = Float(blocks * microphone.count)
        // Never zero: the levels are logarithms.
        let powers = sums / count + 1e-10
        let turnedDownPower = turnedDownSum / count + 1e-10
        blocks = 0
        sums = .zero
        turnedDownSum = 0
        judge(microphone: powers.x, subtracted: powers.y, echo: powers.z, played: powers.w, turnedDown: turnedDownPower)
    }

    private mutating func judge(microphone: Float, subtracted: Float, echo: Float, played: Float, turnedDown: Float) {
        echoPeak = max(echo, echoPeak * pow(10, -Self.fade / 10))
        quiet = min(quiet * 1.003, microphone)
        // Below -50 dB it says nothing about the room.
        guard played > 1e-5 else {
            hold -= 1
            speaking = speaking && hold > 0
            return
        }
        frames += 1
        judgeReach(microphone: microphone, subtracted: subtracted, echo: echo)

        let rest = decibels(subtracted / echoPeak), level = decibels(turnedDown)
        turnedDownLevels.add(level)
        playedLevels.add(decibels(played))
        // Well over the quiet room, however low the microphone is set.
        if echoPeak > Self.overQuiet * quiet { rests.add(rest) }
        guard reaches == true, frames >= Self.learnFrames, rests.count > 20 else {
            speaking = false
            return
        }
        let steady = playedLevels.at(0.9) - playedLevels.at(0.1) < Self.steadySwing
        let clear = level > turnedDownLevels.at(0.3) + Self.overFloor && level - decibels(subtracted) > Self.mostTurnedDown
        if rest > rests.at(0.4) + Self.overRest, steady || clear {
            agreed += 1
            if agreed >= Self.agreeing { hold = Self.holdFrames }
        } else {
            agreed = 0
            hold -= 1
        }
        speaking = hold > 0
    }

    private mutating func judgeReach(microphone: Float, subtracted: Float, echo: Float) {
        if subtracted < 0.5 * microphone, echo > 1e-7 { removed += 1 }
        unheard = microphone < 4 * quiet ? unheard + 1 : max(0, unheard - 1)
        // For a second something played and only the room was heard.
        if unheard >= 25 {
            reaches = false
            removed = 0
            unheard = 25
        } else if removed >= 10 {
            reaches = true
        } else if frames >= Self.giveUpFrames, reaches == nil {
            reaches = false
        }
    }
}

private func decibels(_ power: Float) -> Float { 10 * log10(power) }

/// The last levels, and which of them is higher than a given share of the rest.
private struct RecentLevels {
    private let limit: Int
    private var levels = [Float]()
    private var sorted = [Float]()

    init(limit: Int) {
        self.limit = limit
        levels.reserveCapacity(limit + 1)
    }

    var count: Int { levels.count }

    mutating func add(_ level: Float) {
        levels.append(level)
        if levels.count > limit { levels.removeFirst() }
        sorted = levels.sorted()
    }

    func at(_ share: Float) -> Float { sorted[min(Int(Float(sorted.count) * share), sorted.count - 1)] }
}
