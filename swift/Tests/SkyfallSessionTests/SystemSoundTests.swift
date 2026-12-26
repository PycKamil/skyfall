import AVFoundation
import CoreAudio
import Testing
@testable import SkyfallSession
@testable import SkyfallVoice

private let hasSpeakers: Bool = {
    var address = AudioInputs.globalAddress(kAudioHardwarePropertyDefaultOutputDevice)
    var device: AudioDeviceID = 0, size = UInt32(MemoryLayout<AudioDeviceID>.size)
    return AudioObjectGetPropertyData(AudioInputs.system, &address, 0, nil, &size, &device) == noErr && device != 0
}()

@Suite struct SystemSoundTests {
    /// macOS does not tell of every change it lets one ask for.
    @Test("An app that starts to play is noticed", .enabled(if: hasSpeakers))
    func noticesPlayback() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).wav")
        defer { try? FileManager.default.removeItem(at: file) }
        try WavFile(sampleRate: 16000, samples: [Float](repeating: 0, count: 48000)).write(to: file)
        let queue = DispatchQueue(label: "test")
        nonisolated(unsafe) var playing = false
        let activity = PlaybackActivity(queue: queue)
        activity.onChange = { playing = $0 }
        activity.start()
        defer { queue.sync { activity.stop() } }
        let player = Process()
        player.executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
        player.arguments = [file.path]
        try player.run()
        defer { player.terminate() }
        for _ in 0..<50 where !queue.sync(execute: { playing }) { try await Task.sleep(for: .milliseconds(50)) }
        #expect(queue.sync { playing })
    }

    @Test("The time of converted sound counts what the converter keeps back")
    func heldBack() throws {
        // A click every 100 ms: it has to come out at its time.
        let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
        let resampler = MicResampler()
        var worst = 0.0, clicks = 0
        for n in 0..<60 {
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4800)!
            buffer.frameLength = 4800
            for i in 0..<4800 { buffer.floatChannelData![0][i] = i == 2400 ? 1 : 0 }
            let samples = try #require(resampler.convert(buffer)).samples
            let start = Double(n) * 0.1 - resampler.heldBack
            for i in samples.indices where samples[i] > 0.2 {
                let time = start + Double(i) / 16000 - 0.05
                worst = max(worst, abs(time - (time * 10).rounded() / 10))
                clicks += 1
            }
        }
        #expect(clicks >= 58)
        #expect(worst < 0.0002)
    }
}
