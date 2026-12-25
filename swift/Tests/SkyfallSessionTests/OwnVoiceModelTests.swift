import Foundation
@testable import SkyfallVoice
import Testing
@testable import SkyfallSession

/// Kokoro says a reply, Qwen3-ASR writes down what it heard, and the filter
/// must know it. Needs both models: SKYFALL_TEST_KOKORO_ROOT, as for Kokoro's test.
@Suite struct OwnVoiceModelTests {
    static let root = ProcessInfo.processInfo.environment["SKYFALL_TEST_KOKORO_ROOT"].map { URL(fileURLWithPath: $0) }

    /// 24 kHz to the recognizer's 16 kHz.
    private func resampled(_ samples: [Float]) -> [Float] {
        (0..<(samples.count * 2 / 3)).map { index in
            let at = Double(index) * 1.5
            let low = Int(at)
            let part = Float(at - Double(low))
            return samples[low] * (1 - part) + samples[min(low + 1, samples.count - 1)] * part
        }
    }

    @Test(.enabled(if: root != nil && root.flatMap(qwen3ASRDirectory) != nil))
    func repliesAreKnown() async throws {
        let root = try #require(Self.root)
        let voice = SherpaTtsEngine(modelsRoot: root)
        let ears = try VoiceEngine(modelsRoot: root, model: .qwen3ASR)
        var heardAsUser: [String] = []
        var count = 0
        for reply in [
            "Done — pressed Command T", "Done — pressed Command W", "Done — pressed Command Shift T", "Done — pressed Return", "Done — opened Safari", "Done — opened Notes",
            "Done — clicked Archive", "Done — scrolled down", "Done — typed into the field", "Done — opened the link",
            "Done — clicked Delete Sheet",
        ] {
            for (speaker, speed) in [(Int32(0), Float(0.95)), (2, 1.2), (3, 0.95)] {
                guard let audio = try? await voice.generate(reply, speakerId: speaker, speed: speed) else {
                    continue // A word Kokoro does not know: the system voice says it.
                }
                let samples = resampled(audio.samples)
                // The whole of it, and the first part, as when a pause ends it.
                for part in [1.0, 0.7] {
                    let heard = try ears.recognizer.transcribe(Array(samples.prefix(Int(Double(samples.count) * part))))
                    var echo = ReplyEcho()
                    echo.started(reply, atMs: 0)
                    let verdict = echo.judge("\(heard)", speechBeganMs: 1)
                    count += 1
                    if verdict == .user { heardAsUser.append("\(reply) heard as \(heard)") }
                }
            }
        }
        // Now and then the recognizer writes nonsense, which nothing can match.
        #expect(count > 30 && heardAsUser.count * 20 <= count, "\(heardAsUser)")
    }

    @Test(.enabled(if: root != nil && root.flatMap(qwen3ASRDirectory) != nil))
    func answersAreKnownAndUnderstood() async throws {
        let root = try #require(Self.root)
        let voice = SherpaTtsEngine(modelsRoot: root)
        let ears = try VoiceEngine(modelsRoot: root, model: .qwen3ASR)
        var asUser: [String] = []
        var pieces = 0
        for answer in [
            "You have three emails from GitHub, LinkedIn and Spotify.",
            "The apps on the screen are Figma, WhatsApp, Dropbox and Xcode.",
            "Your reminders are to call Anna and to pay the invoices.",
            "There are two notifications and five screenshots in the folder.",
            "I highlighted the PDFs you wanted. They were downloaded yesterday.",
            "Kowalski's newsletters arrived from Kraków.",
        ] {
            let audio = try await voice.generate(answer, speakerId: 0, speed: 0.95)
            let samples = resampled(audio.samples)
            // The words nobody taught Kokoro can be understood.
            let words = Set(RequestGate.tokens(KokoroWords.plain(try ears.recognizer.transcribe(samples))))
            let said = RequestGate.tokens(KokoroWords.plain(answer)).filter { $0 != "xcode" }
            #expect(said.allSatisfy(words.contains), "\(answer) heard as \(words)")
            // As it comes back in pieces, when a comma is taken for the end.
            for length in [1.0, 1.5, 2.5] {
                for from in stride(from: 0, to: samples.count, by: Int(length * 16000)) {
                    let piece = Array(samples[from..<min(from + Int(length * 16000), samples.count)])
                    guard piece.count > 8000 else { continue }
                    let heard = try ears.recognizer.transcribe(piece)
                    var echo = ReplyEcho()
                    echo.started(answer, atMs: 0)
                    if !heard.isEmpty, echo.judge(heard, speechBeganMs: 1) == .user { asUser.append(heard) }
                    pieces += 1
                }
            }
        }
        // The cuts are in the middle of words, which is worse than a pause.
        print("PIECES", pieces, asUser)
        #expect(pieces > 40 && asUser.count * 8 <= pieces, "\(asUser)")
    }
}
