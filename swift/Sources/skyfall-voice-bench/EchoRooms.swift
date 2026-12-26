import Accelerate
import ArgumentParser
import Foundation
import SkyfallCore
import SkyfallVoice

// ---------------------------------------------------------------------------
// echo-rooms — requests spoken over what the Mac plays, without a microphone
//
// Recorded requests are mixed with other speech or music as it would come out of
// the speakers and back through a room, then heard by the real detector and
// recognizer. The room is made up; the numbers compare ways to clean the
// sound, they do not predict a real room.
// ---------------------------------------------------------------------------

struct EchoRoom {
    var name: String
    enum Sound { case speech, music }
    var sound: Sound
    /// The echo's level next to the request's, in dB; nil: headphones.
    var echo: Double?
    var speaks = true
    /// Seconds the sound plays before the request.
    var lead = 6.0
    /// How much faster the microphone's clock runs, in parts per million.
    var drift = 0.0

    static let all = [
        EchoRoom(name: "video-same", sound: .speech, echo: 0),
        EchoRoom(name: "video-louder", sound: .speech, echo: 8),
        EchoRoom(name: "music-same", sound: .music, echo: 0),
        EchoRoom(name: "music-louder", sound: .music, echo: 8),
        EchoRoom(name: "video-drift", sound: .speech, echo: 0, drift: 100),
        EchoRoom(name: "video-just-began", sound: .speech, echo: 0, lead: 0.5),
        EchoRoom(name: "headphones", sound: .speech, echo: nil),
        EchoRoom(name: "video-only", sound: .speech, echo: 0, speaks: false),
        EchoRoom(name: "music-only", sound: .music, echo: 0, speaks: false),
    ]
}

struct RoomMix {
    var microphone: [Float]
    var played: [Float]
    var speechStart: Int
}

/// The same numbers for the same seed.
struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func gaussian() -> Float {
        let u = Float.random(in: 1e-6...1, using: &self), v = Float.random(in: 0...1, using: &self)
        return (-2 * log(u)).squareRoot() * cos(2 * .pi * v)
    }
}

private func level(_ x: [Float]) -> Float {
    // Of the part with sound in it: pauses would make a slow talker loud.
    let blocks = stride(from: 0, to: x.count - 320, by: 320).map { i in x[i..<i + 320].reduce(0) { $0 + $1 * $1 } / 320 }
    let loud = (blocks.max() ?? 0) * 0.01
    let kept = blocks.filter { $0 > loud }
    return kept.isEmpty ? 0 : (kept.reduce(0, +) / Float(kept.count)).squareRoot()
}

private func scaled(_ x: [Float], to rms: Float) -> [Float] {
    let now = level(x)
    return now > 0 ? x.map { $0 * rms / now } : x
}

/// Chords with a beat: broad, steady and nothing like speech.
private func music(_ count: Int, _ random: inout SplitMix) -> [Float] {
    var out = [Float](repeating: 0, count: count)
    let chords: [[Double]] = [[110, 220, 277.2, 329.6], [146.8, 293.7, 370, 440], [164.8, 329.6, 415.3, 493.9], [123.5, 246.9, 311.1, 370]]
    for i in 0..<count {
        let t = Double(i) / 16000
        let chord = chords[Int(t / 2) % chords.count]
        var v = 0.0
        for f in chord { for h in 1...6 { v += sin(2 * .pi * f * Double(h) * t + Double(h)) / Double(h * h) } }
        let beat = t.truncatingRemainder(dividingBy: 0.5)
        v *= 0.6 + 0.4 * exp(-beat * 5)
        v += Double(random.gaussian()) * exp(-beat * 40) * 1.5
        v += sin(2 * .pi * 60 * t) * exp(-beat * 12) * 2
        out[i] = Float(v)
    }
    return out
}

func roomMix(_ room: EchoRoom, request: [Float], other: [Float], seed: UInt64) -> RoomMix {
    var random = SplitMix(state: seed)
    let start = Int(room.lead * 16000)
    let count = start + request.count + 24000
    var played: [Float]
    switch room.sound {
    case .speech: played = (0..<count).map { other[$0 % other.count] }
    case .music: played = music(count, &random)
    }
    played = scaled(played, to: 0.08)
    var microphone = [Float](repeating: 0, count: count)
    if let echo = room.echo {
        // Output and air: 60 to 180 ms; then a room that fades over 0.35 s.
        let delay = Int.random(in: 960...2880, using: &random)
        var answer = [Float](repeating: 0, count: 5600)
        answer[0] = 1
        for i in 1..<answer.count where i > 20 { answer[i] = random.gaussian() * 0.12 * exp(-6.9 * Float(i) / 5600) }
        // Small speakers bend loud sound a little.
        let bent = played.map { tanh($0 * 2.5) / 2.5 }
        var back = [Float](repeating: 0, count: count)
        bent.withUnsafeBufferPointer { x in
            for i in 0..<count {
                let source = Double(i - delay) * (1 + room.drift * 1e-6)
                guard source >= 0 else { continue }
                let n = Int(source), part = Float(source - Double(n))
                guard n + 1 < count else { continue }
                back[i] = x[n] * (1 - part) + x[n + 1] * part
            }
        }
        // vDSP correlates: the answer goes in backwards, the sound after as much silence.
        let padded = [Float](repeating: 0, count: answer.count - 1) + back
        let backwards = Array(answer.reversed())
        var wet = [Float](repeating: 0, count: count)
        vDSP_conv(padded, 1, backwards, 1, &wet, 1, vDSP_Length(count), vDSP_Length(answer.count))
        microphone = scaled(wet, to: 0.05 * Float(pow(10, echo / 20)))
    }
    if room.speaks { for (i, v) in scaled(request, to: 0.05).enumerated() { microphone[start + i] += v } }
    for i in 0..<count { microphone[i] = max(-1, min(1, microphone[i] + random.gaussian() * 0.0004)) }
    return RoomMix(microphone: microphone, played: played, speechStart: room.speaks ? start : count)
}

struct EchoRooms: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "echo-rooms", abstract: "Requests over what the Mac plays: how well they are heard, cleaned in different ways."
    )
    @Option(help: "dev or test.") var split = "dev"
    @Option(help: "Use every n-th request.") var every = 1
    @Option(help: "Write the mixes here, for another canceller.") var write: String?
    @Option(help: "Score the .out.wav files another canceller wrote there.") var compare: String?
    @Option(help: "Only these rooms.") var rooms: String?
    @Option(help: "Score recordings from a real room instead: a folder with manifest.json, .mic.wav and .ref.wav.") var recorded: String?
    @Flag(help: "Only the cleaned sound.") var quick = false

    private struct Recording: Decodable { var room: String, name: String, command: String, speechStart: Int }

    func run() async throws {
        let paths = BenchPaths()
        let wavs = paths.repoRoot.appendingPathComponent("bench/natural/wavs")
        let all = try NaturalManifest.load(paths.repoRoot.appendingPathComponent("bench/natural/manifest.json")).entries
        let entries = all.filter { $0.split == split }.enumerated().filter { $0.offset % every == 0 }.map(\.element)
        let clips = try all.map { try WavFile.readMono16k(wavs.appendingPathComponent($0.wavFileName(noise: "clean"))).samples }
        let library = try openSherpaLibrary(paths)
        let recognizer = try makeAnalyzerRecognizer(library: library, paths: paths, stt: "parakeet").recognizer
        guard let echo = EchoLibrary.shared else { throw SkyfallVoiceError("run scripts/build_echo.sh first") }
        let wanted = rooms?.split(separator: ",").map(String.init)
        if let recorded {
            let dir = URL(fileURLWithPath: recorded)
            let takes = try JSONDecoder().decode([Recording].self, from: Data(contentsOf: dir.appendingPathComponent("manifest.json")))
            var names = [String]()
            for take in takes where !names.contains(take.room) && (wanted?.contains(take.room) ?? true) { names.append(take.room) }
            for name in names {
                let mine = takes.filter { $0.room == name }
                var line = name.padding(toLength: 18, withPad: " ", startingAt: 0)
                var totals = [[Double]](repeating: [0, 0], count: 3)
                for take in mine {
                    func read(_ what: String) throws -> [Float] { try WavFile.readMono16k(dir.appendingPathComponent("\(take.name).\(what).wav")).samples }
                    let mix = RoomMix(microphone: try read("mic"), played: try read("ref"), speechStart: take.speechStart)
                    let out = clean(mix, drift: 0, library: echo, seed: 1)
                    for (i, (judged, voice)) in [(mix.microphone, mix.microphone), (out.judged, out.voice), (out.judged, out.judged)].enumerated() {
                        let heard = try hear(judged, voice, library: library, recognizer: recognizer, paths: paths)
                        totals[i][1] += Double(heard.filter { $0.end < mix.speechStart && !$0.text.isEmpty }.count)
                        guard !take.command.isEmpty else { continue }
                        // What was heard before is counted apart; it does not make the request itself worse.
                        let text = heard.filter { $0.end >= mix.speechStart }.map(\.text).joined(separator: " ")
                        totals[i][0] += wordErrorRate(reference: take.command, hypothesis: text) / Double(mine.count)
                    }
                }
                for (way, t) in zip(["raw", "cleaned", "one"], totals) { line += "  " + way + String(format: " %4.0f%%/%2.0f", 100 * t[0], t[1]) }
                print(line)
            }
            return
        }
        for (r, room) in EchoRoom.all.enumerated() where wanted?.contains(room.name) ?? true {
            var totals = [(String, Double, Int)]()
            func add(_ way: String, _ wer: Double, _ early: Int) {
                if let i = totals.firstIndex(where: { $0.0 == way }) { totals[i].1 += wer; totals[i].2 += early }
                else { totals.append((way, wer, early)) }
            }
            for (n, entry) in entries.enumerated() {
                let at = all.firstIndex { $0.id == entry.id }!
                // Three other requests by other voices make the video.
                let others = (1...20).map { clips[(at + $0 * 7) % clips.count] }.enumerated()
                    .filter { all[(at + ($0.offset + 1) * 7) % clips.count].voice != entry.voice }.prefix(5).flatMap(\.element)
                let mix = roomMix(room, request: clips[at], other: others, seed: UInt64(r * 1000 + n))
                func score(_ way: String, _ judged: [Float], _ voice: [Float]) throws {
                    let heard = try hear(judged, voice, library: library, recognizer: recognizer, paths: paths)
                    let text = heard.map(\.text).joined(separator: " ")
                    let early = heard.filter { $0.end < mix.speechStart && !$0.text.isEmpty }.count
                    add(way, room.speaks ? wordErrorRate(reference: entry.command, hypothesis: text) : 0, early)
                }
                let name = "\(room.name)-\(entry.id)"
                if let write {
                    let dir = URL(fileURLWithPath: write)
                    try WavFile(sampleRate: 16000, samples: mix.microphone).write(to: dir.appendingPathComponent(name + ".mic.wav"))
                    try WavFile(sampleRate: 16000, samples: mix.played).write(to: dir.appendingPathComponent(name + ".ref.wav"))
                    continue
                }
                if !quick { try score("raw", mix.microphone, mix.microphone) }
                let out = clean(mix, drift: room.drift, library: echo, seed: UInt64(n))
                try score("cleaned", out.judged, out.voice)
                // What Apple's recognizer gets, which listens and decides on one sound.
                try score("cleaned, one", out.judged, out.judged)
                if let compare {
                    let other = try WavFile.readMono16k(URL(fileURLWithPath: compare).appendingPathComponent(name + ".out.wav")).samples
                    try score("other", other, other)
                    let judged = URL(fileURLWithPath: compare).appendingPathComponent(name + ".judged.wav")
                    if let judged = try? WavFile.readMono16k(judged).samples { try score("other-split", judged, other) }
                }
            }
            print("\(room.name) (\(entries.count) requests)")
            for (way, wer, early) in totals {
                print("  " + way.padding(toLength: 18, withPad: " ", startingAt: 0)
                    + String(format: "word errors %5.1f%%   heard without you %d", 100 * wer / Double(entries.count), early))
            }
        }
    }

    /// As in the app: in pieces, with uneven times, and what was played comes a little late.
    private func clean(_ mix: RoomMix, drift: Double, library: EchoLibrary, seed: UInt64) -> CleanedSound {
        var random = SplitMix(state: seed)
        var aligner = EchoAligner(canceller: EchoCanceller(library: library)!)
        _ = aligner.setCapturing(true)
        var out = CleanedSound(), next = 0
        func take(_ sounds: [CleanedSound]) {
            for sound in sounds {
                out.voice += sound.voice
                out.judged += sound.judged
            }
        }
        for i in stride(from: 0, to: mix.microphone.count, by: 1600) {
            let end = min(i + 1600, mix.microphone.count)
            let time = Double(i) / 16000 * (1 + drift * 1e-6)
            while next + 320 <= mix.played.count, Double(next + 320) / 16000 + 0.04 < time + 0.1 {
                take(aligner.played(Array(mix.played[next..<next + 320]), at: Double(next) / 16000 + .random(in: -0.0001...0.0001, using: &random)))
                next += 320
            }
            take(aligner.heard(Array(mix.microphone[i..<end]), at: time + .random(in: -0.0001...0.0001, using: &random)))
        }
        take(aligner.setCapturing(false))
        return out
    }

    private func hear(
        _ judged: [Float], _ voice: [Float], library: SherpaLibrary, recognizer: SherpaRecognizer, paths: BenchPaths
    ) throws -> [(text: String, end: Int)] {
        let vad = try SherpaVad(library: library, vadModel: paths.repoRoot.appendingPathComponent("models/voice/silero_vad_v5.onnx"),
                                settings: VadSettings(minSilenceDuration: 0.3))
        let segmenter = SpeechSegmenter(detector: vad)
        var segments = [SpeechSegment]()
        for i in stride(from: 0, to: judged.count, by: 1600) {
            segments += segmenter.accept(Array(voice[i..<min(i + 1600, voice.count)]), judged: Array(judged[i..<min(i + 1600, judged.count)]))
        }
        if let last = segmenter.flush() { segments.append(last) }
        return try segments.filter { $0.samples.count > 1600 }.map {
            (try recognizer.transcribe($0.samples).trimmingCharacters(in: .whitespacesAndNewlines), $0.end)
        }
    }
}
