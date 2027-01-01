import Foundation
import AVFoundation
import CoreMedia
import CoreVideo
import CoreGraphics

/// Records from the front/default camera, finds face anchors as luma frames arrive, and
/// returns 25 fps 96x96 mouth crops when stopped. Nothing is written to disk.
final class LipRecorder: NSObject, @unchecked Sendable {
    private let lock = NSLock()
    private let captureQueue = DispatchQueue(label: "LipRecorder.capture")
    private var session: AVCaptureSession?
    private var output: AVCaptureVideoDataOutput?
    private var isRecording = false
    /// Goes up with every start and cancel, so a start that was cancelled never keeps the camera on.
    private var attempt = 0
    private var frames: [GrayFrame] = []
    private var anchors: [FaceAnchors?] = []
    private var firstFrameSeen = false
    private var startContinuation: CheckedContinuation<Void, Error>?

    override init() {
        super.init()
    }

    /// Asks for camera permission, starts the capture session, and returns once frames arrive.
    func start() async throws {
        let mine = lock.withLock { attempt += 1; return attempt }
        try await authorizeCamera()

        let session = AVCaptureSession()
        guard let device = Self.camera() else {
            throw LipCamError.noCamera
        }
        let input = try AVCaptureDeviceInput(device: device)

        session.beginConfiguration()
        if session.canSetSessionPreset(.hd1280x720) {
            session.sessionPreset = .hd1280x720
        } else if session.canSetSessionPreset(.vga640x480) {
            session.sessionPreset = .vga640x480
        }
        guard session.canAddInput(input) else {
            session.commitConfiguration()
            throw LipCamError.configurationFailed
        }
        session.addInput(input)

        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String:
                Int(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange)
        ]
        guard session.canAddOutput(output) else {
            session.commitConfiguration()
            throw LipCamError.configurationFailed
        }
        session.addOutput(output)
        session.commitConfiguration()

        if let connection = output.connection(with: .video), connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = false
        }
        configureFrameRate30(device)
        output.setSampleBufferDelegate(self, queue: captureQueue)

        let current = lock.withLock { () -> Bool in
            guard attempt == mine else { return false }
            self.session = session
            self.output = output
            self.frames.removeAll()
            self.anchors.removeAll()
            self.firstFrameSeen = false
            self.startContinuation = nil
            self.isRecording = true
            return true
        }
        guard current else { throw LipCamError.cancelled }

        session.startRunning()
        guard lock.withLock({ attempt == mine }) else {
            session.stopRunning()
            throw LipCamError.cancelled
        }
        guard session.isRunning else {
            cancel()
            throw LipCamError.configurationFailed
        }
        let timeout = Task { [weak self] in
            try await Task.sleep(for: .seconds(5))
            self?.giveUp(mine)
        }
        defer { timeout.cancel() }
        try await waitForFirstFrame(mine)
    }

    /// Stops recording and returns the mouth crops, or nil if no face was seen.
    func stop() async throws -> LipClip? {
        guard let collected = try await stopFrames() else { return nil }
        return MouthCropper.crops(frames: collected.0, anchors: collected.1)
    }

    private func stopFrames() async throws -> ([GrayFrame], [FaceAnchors?])? {
        let (activeSession, recording) = lock.withLock { (session, isRecording) }
        guard recording || activeSession != nil else { return nil }

        activeSession?.stopRunning()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            captureQueue.async { continuation.resume() }
        }

        let collected = lock.withLock { () -> ([GrayFrame], [FaceAnchors?], CheckedContinuation<Void, Error>?) in
            let collectedFrames = frames
            let collectedAnchors = anchors
            frames.removeAll()
            anchors.removeAll()
            let pendingStart = startContinuation
            startContinuation = nil
            firstFrameSeen = false
            isRecording = false
            session = nil
            output = nil
            return (collectedFrames, collectedAnchors, pendingStart)
        }

        collected.2?.resume(throwing: LipCamError.cancelled)
        guard !collected.0.isEmpty else { return nil }
        return (collected.0, collected.1)
    }

    /// Stops recording and discards everything.
    func cancel() {
        let (activeSession, pendingStart) = lock.withLock {
            () -> (AVCaptureSession?, CheckedContinuation<Void, Error>?) in
            let activeSession = session
            let pendingStart = startContinuation
            attempt += 1
            startContinuation = nil
            firstFrameSeen = false
            isRecording = false
            frames.removeAll()
            anchors.removeAll()
            session = nil
            output = nil
            return (activeSession, pendingStart)
        }

        if let pendingStart {
            pendingStart.resume(throwing: LipCamError.cancelled)
        }
        activeSession?.stopRunning()
    }

    /// The Mac's own camera, else a real one that is plugged in. The system's default can be a
    /// virtual camera, which shows no face, and a Mac's own camera does not always say it is at the front.
    static func camera() -> AVCaptureDevice? {
        let found = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera], mediaType: .video, position: .unspecified
        ).devices
        let index = preferred(found.map {
            CameraFacts(name: $0.localizedName, builtIn: $0.deviceType == .builtInWideAngleCamera, suspended: $0.isSuspended)
        })
        return index.map { found[$0] } ?? AVCaptureDevice.default(for: .video)
    }

    struct CameraFacts {
        var name: String
        var builtIn: Bool
        var suspended: Bool // The lid is closed.
    }

    static func preferred(_ cameras: [CameraFacts]) -> Int? {
        let usable = cameras.indices.filter {
            !cameras[$0].suspended && !cameras[$0].name.localizedCaseInsensitiveContains("virtual")
        }
        return usable.first { cameras[$0].builtIn } ?? usable.first
    }

    private func authorizeCamera() async throws {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            return
        case .notDetermined:
            let granted = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                AVCaptureDevice.requestAccess(for: .video) { ok in
                    continuation.resume(returning: ok)
                }
            }
            if !granted { throw LipCamError.cameraDenied }
        case .denied, .restricted:
            throw LipCamError.cameraDenied
        @unknown default:
            throw LipCamError.cameraDenied
        }
    }

    private func configureFrameRate30(_ device: AVCaptureDevice) {
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            let supports30 = device.activeFormat.videoSupportedFrameRateRanges.contains {
                $0.minFrameRate <= 30 && $0.maxFrameRate >= 30
            }
            if supports30 {
                let duration = CMTime(value: 1, timescale: 30)
                device.activeVideoMinFrameDuration = duration
                device.activeVideoMaxFrameDuration = duration
            }
        } catch {
            // Keep the format's default frame rate if 30 fps cannot be configured.
        }
    }

    /// No picture came: the camera is closed or used in another way.
    private func giveUp(_ mine: Int) {
        guard lock.withLock({ attempt == mine && !firstFrameSeen }) else { return }
        cancel()
    }

    private func waitForFirstFrame(_ mine: Int) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let known = lock.withLock { () -> Result<Void, Error>? in
                if attempt != mine { return .failure(LipCamError.cancelled) }
                if firstFrameSeen { return .success(()) }
                startContinuation = continuation
                return nil
            }
            if let known { continuation.resume(with: known) }
        }
    }

    func cropAround(faceAnchor anchor: FaceAnchors, in frame: GrayFrame) -> GrayFrame {
        let points = anchor.points
        guard !points.isEmpty else { return frame }
        var minX = points[0].x
        var maxX = points[0].x
        var minY = points[0].y
        var maxY = points[0].y
        for p in points.dropFirst() {
            minX = min(minX, p.x)
            maxX = max(maxX, p.x)
            minY = min(minY, p.y)
            maxY = max(maxY, p.y)
        }

        let pad = max(maxX - minX, maxY - minY, 1) * 1.25
        let x0 = max(0, Int((minX - pad).rounded(.down)))
        let y0 = max(0, Int((minY - pad).rounded(.down)))
        let x1 = min(frame.width, Int((maxX + pad).rounded(.up)))
        let y1 = min(frame.height, Int((maxY + pad).rounded(.up)))
        let cropWidth = x1 - x0
        let cropHeight = y1 - y0
        guard cropWidth > 0, cropHeight > 0,
              cropWidth < frame.width || cropHeight < frame.height else {
            return frame
        }

        var pixels = [UInt8]()
        pixels.reserveCapacity(cropWidth * cropHeight)
        for row in y0..<y1 {
            let start = row * frame.width + x0
            pixels.append(contentsOf: frame.pixels[start..<(start + cropWidth)])
        }
        var cropped = GrayFrame(width: cropWidth, height: cropHeight, pixels: pixels, time: frame.time)
        cropped.origin = SIMD2(Double(x0), Double(y0))
        return cropped
    }
}

extension LipRecorder: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput,
                              didOutput sampleBuffer: CMSampleBuffer,
                              from connection: AVCaptureConnection) {
        let recording = lock.withLock { isRecording }
        guard recording else { return }

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              let luma = copyLuma(from: pixelBuffer) else { return }

        var time = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
        if !time.isFinite {
            let last = lock.withLock { frames.last?.time ?? 0 }
            time = last + 1.0 / 30.0
        }

        let full = GrayFrame(width: luma.width, height: luma.height,
                             pixels: luma.pixels, time: time)
        let found: FaceAnchors?
        do {
            found = try FaceFinder.anchors(in: full)
        } catch {
            found = nil
        }

        let storedFrame = found.map { cropAround(faceAnchor: $0, in: full) } ?? full

        let continuation: CheckedContinuation<Void, Error>? = lock.withLock {
            guard isRecording else { return nil }
            frames.append(storedFrame)
            anchors.append(found)

            // Keep at most the last 12 seconds.
            if let latest = frames.last?.time {
                let cutoff = latest - 12.0 - 1e-9
                var drop = 0
                while drop < frames.count, frames[drop].time < cutoff {
                    drop += 1
                }
                if drop > 0 {
                    frames.removeFirst(drop)
                    anchors.removeFirst(drop)
                }
            }

            let pending = firstFrameSeen ? nil : startContinuation
            if !firstFrameSeen {
                firstFrameSeen = true
                startContinuation = nil
            }
            return pending
        }
        continuation?.resume()
    }
}
