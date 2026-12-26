import AVFoundation
import CoreAudio
import CoreMedia
@preconcurrency import ScreenCaptureKit
import SkyfallVoice

// ---------------------------------------------------------------------------
// SystemSound — what the Mac plays, all apps together, Skyfall's voice included
//
// ScreenCaptureKit records it under the Screen Recording permission Skyfall
// has anyway. macOS shows that something is being recorded, so it runs only
// while an app plays sound and for a moment after.
// ---------------------------------------------------------------------------

final class SystemSound: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    /// It goes on for this long after the last sound: the next one often follows, and its start would be missed.
    private static let linger = 10.0
    private static let retry = 5.0

    /// 16 kHz samples and when the first was played (host clock); called on `queue`.
    var onSamples: (([Float], Double) -> Void)?
    /// Whether samples are coming; called on `queue`.
    var onCapturing: ((Bool) -> Void)?

    let queue: DispatchQueue
    private let activity: PlaybackActivity
    private var stream: SCStream?
    private var starting = false
    private var stopped = false
    private var playing = false
    /// Counts the times playback began: a stop planned before is out of date.
    private var plays = 0
    private var resampler = MicResampler(firstChannelOnly: true)

    static var isAllowed: Bool { CGPreflightScreenCaptureAccess() }

    init(queue: DispatchQueue) {
        self.queue = queue
        activity = PlaybackActivity(queue: queue)
    }

    func start() {
        activity.onChange = { [weak self] playing in self?.playbackChanged(playing) }
        activity.start()
    }

    func stop() {
        queue.async { [self] in
            stopped = true
            activity.stop()
            endCapture()
        }
    }

    private func playbackChanged(_ now: Bool) {
        playing = now
        plays += 1
        guard !now else { return beginCapture() }
        let planned = plays
        queue.asyncAfter(deadline: .now() + Self.linger) { [weak self] in
            guard let self, plays == planned else { return }
            endCapture()
        }
    }

    private func beginCapture() {
        guard !stopped, playing, stream == nil, !starting, Self.isAllowed else { return }
        starting = true
        // Holds on to `self` until it is known what came of it: a stream nobody stops would go on.
        Task { @Sendable [self] in
            let made = Handed(stream: await makeStream())
            queue.async { self.began(made.stream) }
        }
    }

    private func began(_ made: SCStream?) {
        starting = false
        guard let made else {
            queue.asyncAfter(deadline: .now() + Self.retry) { [weak self] in self?.beginCapture() }
            return
        }
        guard !stopped else {
            Self.end(made)
            return
        }
        stream = made
        onCapturing?(true)
    }

    private func endCapture() {
        guard let ending = stream else { return }
        stream = nil
        onCapturing?(false)
        Self.end(ending)
    }

    private struct Handed: @unchecked Sendable { let stream: SCStream? }

    private static func end(_ stream: SCStream) {
        let ending = Handed(stream: stream)
        Task { @Sendable in try? await ending.stream?.stopCapture() }
    }

    private func makeStream() async -> SCStream? {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
            let display = content.displays.first
        else { return nil }
        let configuration = SCStreamConfiguration()
        configuration.capturesAudio = true
        // Spoken replies are to be taken out too.
        configuration.excludesCurrentProcessAudio = false
        configuration.sampleRate = 16000
        configuration.channelCount = 1
        // There is no stream without pictures: the smallest and fewest, which nobody reads.
        configuration.width = 2
        configuration.height = 2
        configuration.minimumFrameInterval = CMTime(value: 10, timescale: 1)
        let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
        let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
        do {
            try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
            try await stream.startCapture()
        } catch { return nil }
        return stream
    }

    func stream(_ from: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, from === stream, buffer.isValid,
            var description = buffer.formatDescription?.audioStreamBasicDescription,
            let format = AVAudioFormat(streamDescription: &description)
        else { return }
        let time = buffer.presentationTimeStamp.seconds
        try? buffer.withAudioBufferList { list, _ in
            guard let pcm = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: list.unsafePointer),
                let (samples, _) = resampler.convert(pcm)
            else { return }
            onSamples?(samples, time - resampler.heldBack)
        }
    }

    func stream(_ ended: SCStream, didStopWithError error: any Error) {
        let ended = ObjectIdentifier(ended)
        queue.async { [self] in
            guard let stream, ObjectIdentifier(stream) == ended else { return }
            self.stream = nil
            onCapturing?(false)
            queue.asyncAfter(deadline: .now() + Self.retry) { [weak self] in self?.beginCapture() }
        }
    }
}

/// Whether any app plays sound. Asked of the apps, not of the output device: that also runs while a headset's
/// microphone is in use.
final class PlaybackActivity: @unchecked Sendable {
    /// Called on `queue` with every change, and once at the start when something plays.
    var onChange: ((Bool) -> Void)?

    private let queue: DispatchQueue
    private var watched = Set<AudioObjectID>()
    private var listener: AudioObjectPropertyListenerBlock?
    private var playing = false

    private static let list = AudioInputs.globalAddress(kAudioHardwarePropertyProcessObjectList)
    private static let output = AudioInputs.globalAddress(kAudioProcessPropertyIsRunningOutput)
    /// macOS (27) sends nothing when `output` changes. It tells when an app starts to use sound at all, and when one
    /// that already does, such as Skyfall while it listens, takes a device to play on.
    private static let signs = [
        AudioInputs.globalAddress(kAudioProcessPropertyIsRunning),
        AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyDevices, mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain),
    ]

    init(queue: DispatchQueue) { self.queue = queue }

    func start() {
        queue.async { [self] in
            guard listener == nil else { return }
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.update() }
            listener = block
            var address = Self.list
            AudioObjectAddPropertyListenerBlock(AudioInputs.system, &address, queue, block)
            update()
        }
    }

    /// On `queue`.
    func stop() {
        guard let block = listener else { return }
        listener = nil
        var address = Self.list
        AudioObjectRemovePropertyListenerBlock(AudioInputs.system, &address, queue, block)
        for process in watched {
            for var sign in Self.signs { AudioObjectRemovePropertyListenerBlock(process, &sign, queue, block) }
        }
        watched = []
    }

    private func update() {
        guard let listener else { return }
        let processes = Set(Self.processes())
        for process in processes.subtracting(watched) {
            for var sign in Self.signs { AudioObjectAddPropertyListenerBlock(process, &sign, queue, listener) }
        }
        // One that is gone took its listener with it.
        watched = processes
        let now = processes.contains(where: Self.plays)
        guard now != playing else { return }
        playing = now
        onChange?(now)
    }

    private static func processes() -> [AudioObjectID] {
        var address = list, size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioInputs.system, &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioInputs.system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    private static func plays(_ process: AudioObjectID) -> Bool {
        var address = output, running: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(process, &address, 0, nil, &size, &running) == noErr && running != 0
    }
}
