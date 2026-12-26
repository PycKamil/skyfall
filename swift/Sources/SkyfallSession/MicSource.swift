import AVFoundation
import CoreAudio
import Foundation
import SkyfallVoice

// ---------------------------------------------------------------------------
// MicSource — AVAudioEngine input tap, per-chunk RMS + 16 kHz resample
//
// The tap runs on the audio thread; everything delivered through `onChunk`
// (level for the waveform, samples for the VAD) is a plain copy.
//
// The input can change while listening (headphones connect, another device is
// chosen): the engine stops then, and is started again on the new one.
//
// A microphone chosen in Settings is used while it is connected. Without it
// the system's input is, until it is back.
// ---------------------------------------------------------------------------

public enum MicError: Error {
    case noInputFormat
}

/// What Settings asks of the microphone.
struct MicChoice: Equatable {
    var deviceUID: String?
    var cancelsEcho: Bool

    enum Outcome { case listen, reopen, discard }

    /// What to do with a microphone that was opened with this choice, now that
    /// it runs: the person may have changed something meanwhile.
    func outcome(enabled: Bool, wanted: MicChoice) -> Outcome {
        guard enabled else { return .discard }
        return self == wanted ? .listen : .reopen
    }
}

extension MicChoice {
    init(_ settings: VoiceSettings) {
        self.init(deviceUID: settings.inputDevice, cancelsEcho: settings.cancelsEcho)
    }
}

/// Is it echo cancellation that delivers nothing but zeros, or the microphone?
/// Zeros also come from one that is off, such as the built-in one with the lid
/// closed. So the microphone is listened to without echo cancellation before
/// that is given up.
struct EchoWatch {
    enum Verdict { case leaveOut, tryAgain, notWorking }

    /// 2 s at 16 kHz.
    static let silenceLimit = 32000

    let cancelsEcho: Bool
    /// The microphone itself may have been silent: echo cancellation gets
    /// another try when there is sound.
    private(set) var retries: Bool
    private(set) var decided = false
    private var silentSamples = 0
    private var heard = false

    static func cancelling() -> EchoWatch { EchoWatch(cancelsEcho: true, retries: false) }

    /// For the same microphone without echo cancellation. When that has
    /// delivered sound before, it does work.
    func withoutCancellation() -> EchoWatch { EchoWatch(cancelsEcho: false, retries: heard) }

    private init(cancelsEcho: Bool, retries: Bool) {
        self.cancelsEcho = cancelsEcho
        self.retries = retries
    }

    mutating func restarted() { silentSamples = 0 }

    mutating func add(samples: Int, rms: Double) -> Verdict? {
        guard !decided else { return nil }
        if rms == 0 {
            silentSamples += samples
            guard silentSamples > Self.silenceLimit else { return nil }
            silentSamples = 0
            if cancelsEcho {
                decided = true
                return .leaveOut
            }
            retries = true
            return nil
        }
        silentSamples = 0
        heard = true
        guard !cancelsEcho else { return nil }
        decided = true
        return retries ? .tryAgain : .notWorking
    }
}

final class MicSource: @unchecked Sendable {
    private var engine = AVAudioEngine()
    /// 16 kHz mono, plus the chunk's RMS level.
    var onChunk: ((CleanedSound, Double) -> Void)?
    /// True when echo cancellation is wanted and does not work. Not while the
    /// microphone is silent, which says nothing about it.
    var onEchoCancellation: ((Bool) -> Void)?
    private var observer: NSObjectProtocol?
    private let restarts = DispatchQueue(label: "skyfall.mic.restart")
    private var stopped = false
    /// The UID of the chosen microphone; nil follows the system.
    private let deviceUID: String?
    private var deviceListener: AudioObjectPropertyListenerBlock?
    /// Take the Mac's own sound out of the signal: spoken replies, a video.
    private let cancelsEcho: Bool
    /// The system input it did not work with. Another one gets a new try.
    private var echoFailedOn: AudioDeviceID?
    /// Used on the tap's thread; elsewhere only while there is no tap.
    private var echoWatch: EchoWatch?
    /// Counts the starts: a verdict about an earlier one is out of date.
    private var starts = 0
    /// What `listen` set up. Not read back from the engine: with echo
    /// cancellation that names another device.
    private var setup: Setup?
    /// Skyfall's own echo cancellation, for microphones macOS has none for.
    private var ownCanceller: OwnEchoCancellation?

    init(deviceUID: String? = nil, cancelsEcho: Bool = false) {
        self.deviceUID = deviceUID
        self.cancelsEcho = cancelsEcho
    }

    deinit { removeDeviceListener() }

    struct Setup: Equatable {
        /// nil: whatever the engine takes, which is the system's.
        var device: AudioDeviceID?
        var cancelsEcho: Bool

        /// The echo cancellation of macOS always listens to the system's input.
        /// Another microphone gets Skyfall's own (`OwnEchoCancellation`).
        init(
            wanted: AudioDeviceID?, systemDefault: AudioDeviceID?, cancelsEcho: Bool,
            echoFailedOn: AudioDeviceID? = nil
        ) {
            self.cancelsEcho = cancelsEcho && (wanted == nil || wanted == systemDefault)
                && echoFailedOn != (systemDefault ?? AudioDeviceID(kAudioObjectUnknown))
            device = self.cancelsEcho ? nil : wanted
        }
    }

    func start() throws {
        addDeviceListener()
        try restarts.sync {
            observeEngine()
            try listen()
        }
    }

    private func observeEngine() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            // Not on the notifying thread: the engine must not be touched there.
            guard let self else { return }
            restarts.async { self.restart(attemptsLeft: 5) }
        }
    }

    /// The device to listen to; nil leaves the choice to the engine.
    private var wantedDevice: AudioDeviceID? {
        deviceUID.flatMap { AudioInputs.device(uid: $0) ?? AudioInputs.systemDefault() }
    }

    private var currentSetup: Setup { setup(systemDefault: AudioInputs.systemDefault()) }

    private func setup(systemDefault: AudioDeviceID?) -> Setup {
        Setup(
            wanted: wantedDevice, systemDefault: systemDefault, cancelsEcho: cancelsEcho,
            echoFailedOn: echoFailedOn
        )
    }

    /// An engine set to one device no longer follows the system, and does not
    /// notice that its microphone is back.
    private static let watched = [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultInputDevice]

    private func addDeviceListener() {
        guard deviceUID != nil, deviceListener == nil else { return }
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            // Echo cancellation itself changes the list of devices.
            guard let self, !stopped, wantedDevice != nil, currentSetup != setup else { return }
            restart(attemptsLeft: 5)
        }
        deviceListener = listener
        for selector in Self.watched {
            var address = AudioInputs.globalAddress(selector)
            AudioObjectAddPropertyListenerBlock(AudioInputs.system, &address, restarts, listener)
        }
    }

    private func removeDeviceListener() {
        guard let listener = deviceListener else { return }
        deviceListener = nil
        for selector in Self.watched {
            var address = AudioInputs.globalAddress(selector)
            AudioObjectRemovePropertyListenerBlock(AudioInputs.system, &address, restarts, listener)
        }
    }

    private func listen() throws {
        let systemDefault = AudioInputs.systemDefault()
        let setup = setup(systemDefault: systemDefault)
        do {
            try listen(setup, systemDefault: systemDefault)
        } catch where setup.cancelsEcho {
            // Listening without it is better than not at all.
            echoFailedOn = systemDefault ?? AudioDeviceID(kAudioObjectUnknown)
            echoWatch = nil
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            renewEngine()
            do {
                try listen(self.setup(systemDefault: systemDefault), systemDefault: systemDefault)
            } catch {
                // It is the microphone, which may just be connecting.
                echoFailedOn = nil
                throw error
            }
        }
    }

    private func listen(_ setup: Setup, systemDefault: AudioDeviceID?) throws {
        if engine.inputNode.isVoiceProcessingEnabled, !setup.cancelsEcho { renewEngine() }
        if setup.cancelsEcho { try startEchoCancellation() }
        let input = engine.inputNode
        self.setup = setup
        // Before the format is read: it is the device's.
        if let device = setup.device {
            try input.withAUAudioUnit { unit in
                if unit.deviceID != device { try unit.setDeviceID(device) }
            }
        }
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw MicError.noInputFormat }
        // Processed sound is on the first channel; the others are raw.
        let resampler = MicResampler(firstChannelOnly: input.isVoiceProcessingEnabled)
        if setup.cancelsEcho {
            echoWatch = .cancelling()
        } else if echoWatch?.cancelsEcho == true {
            // Another microphone, which is used without.
            echoWatch = nil
        } else {
            echoWatch?.restarted()
        }
        starts += 1
        let start = starts
        let undecided = echoWatch.map { !$0.decided } ?? false
        let own = cancelsEcho && !setup.cancelsEcho ? startOwnCanceller() : nil
        if own == nil { stopOwnCanceller() }
        input.installTap(onBus: 0, bufferSize: 2400, format: nil) { [weak self] buffer, when in
            guard let (samples, rms) = resampler.convert(buffer) else { return }
            if let self, let verdict = echoWatch?.add(samples: samples.count, rms: rms) {
                restarts.async { self.follow(verdict, start: start, device: systemDefault) }
            }
            if let own {
                own.heard(samples, at: AVAudioTime.seconds(forHostTime: when.hostTime) - resampler.heldBack)
            } else {
                self?.onChunk?(CleanedSound(voice: samples, judged: samples), rms)
            }
        }
        engine.prepare()
        try engine.start()
        // Works here: a microphone it failed on before gets a new try.
        if setup.cancelsEcho { echoFailedOn = nil }
        onEchoCancellation?(cancelsEcho && !setup.cancelsEcho && !undecided && own == nil)
    }

    private func follow(_ verdict: EchoWatch.Verdict, start: Int, device: AudioDeviceID?) {
        guard !stopped, start == starts else { return }
        switch verdict {
        case .leaveOut:
            echoFailedOn = device ?? AudioDeviceID(kAudioObjectUnknown)
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            echoWatch = echoWatch?.withoutCancellation()
            restart(attemptsLeft: 5)
        case .tryAgain:
            echoFailedOn = nil
            restart(attemptsLeft: 5)
        case .notWorking:
            onEchoCancellation?(ownCanceller == nil)
        }
    }

    /// An engine that has cancelled echo refuses to change to another device,
    /// also after that is turned off.
    private func renewEngine() {
        engine = AVAudioEngine()
        observeEngine()
    }

    /// nil without the library or Screen Recording.
    private func startOwnCanceller() -> OwnEchoCancellation? {
        if ownCanceller == nil {
            ownCanceller = OwnEchoCancellation { [weak self] sound, rms in self?.onChunk?(sound, rms) }
        }
        return ownCanceller
    }

    private func stopOwnCanceller() {
        ownCanceller?.stop()
        ownCanceller = nil
    }

    private func startEchoCancellation() throws {
        let input = engine.inputNode
        guard !input.isVoiceProcessingEnabled else { return }
        try input.setVoiceProcessingEnabled(true)
        // Skyfall listens all the time: music must not stay turned down.
        input.voiceProcessingOtherAudioDuckingConfiguration = .init(
            enableAdvancedDucking: false, duckingLevel: .min
        )
    }

    private func restart(attemptsLeft: Int) {
        guard !stopped else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        do {
            try listen()
        } catch {
            // A device that is just connecting has no format yet.
            guard attemptsLeft > 0 else { return }
            restarts.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.restart(attemptsLeft: attemptsLeft - 1)
            }
        }
    }

    func stop() {
        removeDeviceListener()
        restarts.sync {
            stopped = true
            stopOwnCanceller()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
    }
}

/// Takes what the Mac plays out of any microphone's sound.
final class OwnEchoCancellation: @unchecked Sendable {
    /// Both sounds meet here, so the audio thread waits for nothing.
    private let queue = DispatchQueue(label: "skyfall.echo", qos: .userInteractive)
    private var aligner: EchoAligner
    private let system: SystemSound
    private let deliver: (CleanedSound, Double) -> Void

    init?(deliver: @escaping (CleanedSound, Double) -> Void) {
        guard SystemSound.isAllowed, let library = EchoLibrary.shared,
            let canceller = EchoCanceller(library: library)
        else { return nil }
        self.deliver = deliver
        aligner = EchoAligner(canceller: canceller)
        system = SystemSound(queue: queue)
        system.onCapturing = { [weak self] on in
            guard let self else { return }
            send(aligner.setCapturing(on))
        }
        system.onSamples = { [weak self] samples, time in
            guard let self else { return }
            send(aligner.played(samples, at: time))
        }
        system.start()
    }

    /// `time`: of the first sample, in seconds of the host clock.
    func heard(_ samples: [Float], at time: Double) {
        queue.async { self.send(self.aligner.heard(samples, at: time)) }
    }

    func stop() { system.stop() }

    private func send(_ sounds: [CleanedSound]) {
        for sound in sounds where !sound.voice.isEmpty {
            // Of what counts as speech: a video must not move the waveform.
            let power = sound.judged.reduce(0) { $0 + Double($1 * $1) } / Double(sound.judged.count)
            deliver(sound, power.squareRoot())
        }
    }
}

/// Turns the tap's buffers into 16 kHz mono. One owner: the tap's thread.
///
/// The channel is chosen here, not by `AVAudioConverter`: its mixdown of three
/// or more channels is silence, and of two it halves a microphone that is
/// plugged into one of them.
final class MicResampler {
    private static let target = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false
    )!
    private var converter: AVAudioConverter?
    private var channel = 0
    private let firstChannelOnly: Bool
    /// Seconds given to the converter and got from it.
    private var given = 0.0
    private var got = 0.0
    /// How much older than the buffer's the first sample of the last result is: the converter keeps some back, up to
    /// 30 ms and not always the same.
    private(set) var heldBack = 0.0

    init(firstChannelOnly: Bool = false) {
        self.firstChannelOnly = firstChannelOnly
    }

    func convert(_ buffer: AVAudioPCMBuffer) -> (samples: [Float], rms: Double)? {
        guard let data = buffer.floatChannelData, buffer.frameLength > 0, buffer.stride == 1 else { return nil }
        let count = Int(buffer.frameLength)
        func level(_ index: Int) -> Double {
            var sum = 0.0
            for frame in 0..<count { sum += Double(data[index][frame]) * Double(data[index][frame]) }
            return (sum / Double(count)).squareRoot()
        }
        let channels = Int(buffer.format.channelCount)
        if channel >= channels { channel = 0 }
        var rms = level(channel)
        // Change only for a clearly louder one: switching between two
        // microphones that hear the same voice would cut it up.
        for other in 0..<channels where other != channel && !firstChannelOnly {
            let otherLevel = level(other)
            if otherLevel > 0.001, otherLevel > rms * 4 {
                channel = other
                rms = otherLevel
            }
        }
        let rate = buffer.format.sampleRate
        let samples = Array(UnsafeBufferPointer(start: data[channel], count: count))
        guard abs(rate - 16000) > 1 else { return (samples, rms) }
        if converter?.inputFormat.sampleRate != rate {
            guard let mono = AVAudioFormat(
                commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false
            ) else { return nil }
            converter = AVAudioConverter(from: mono, to: Self.target)
            given = 0
            got = 0
        }
        guard let converter,
            let input = AVAudioPCMBuffer(pcmFormat: converter.inputFormat, frameCapacity: buffer.frameLength),
            let output = AVAudioPCMBuffer(
                pcmFormat: Self.target, frameCapacity: AVAudioFrameCount(Double(count) * 16000 / rate) + 16
            )
        else { return nil }
        input.frameLength = buffer.frameLength
        input.floatChannelData![0].update(from: samples, count: count)
        var supplied = false
        converter.convert(to: output, error: nil) { _, status in
            guard !supplied else {
                status.pointee = .noDataNow
                return nil
            }
            supplied = true
            status.pointee = .haveData
            return input
        }
        heldBack = given - got
        given += Double(count) / rate
        got += Double(output.frameLength) / 16000
        return (Array(UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength))), rms)
    }
}
