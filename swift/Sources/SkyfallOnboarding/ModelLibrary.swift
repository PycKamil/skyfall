import Foundation
import SkyfallCore
import SkyfallSession

// ---------------------------------------------------------------------------
// ModelLibrary — what Settings › Models shows and does: one package per
// section of models.lock (language, recognition, optional spoken replies),
// its status read from the disk, and download, pause and remove. Downloads
// go through the controller's own loop, so setup and Settings share one
// state and never run two at once.
// ---------------------------------------------------------------------------

/// Files that are downloaded and removed together.
public struct ModelPackage: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable {
        case language, voice, qwen3ASR, peelListen, tts
        /// What a speech server needs beside it: the runtime and the voice detector.
        case detector

        /// The speech engine that runs on it.
        public var speechEngine: VoiceEngineKind? {
            switch self {
            case .voice: .parakeet
            case .qwen3ASR: .qwen3ASR
            case .peelListen: .peelListen
            case .language, .tts, .detector: nil
            }
        }
    }

    public var kind: Kind
    public var artifacts: [ModelArtifact]

    public var id: String { kind.rawValue }
    public var bytes: Int64 { artifacts.reduce(0) { $0 + $1.bytes } }
}

public enum ModelPackageStatus: Equatable, Sendable {
    case notInstalled
    /// Starts when the running download ends.
    case queued
    case downloading(received: Int64)
    /// Every byte is here; the checksum or the unpacking is running.
    case finishing
    /// Some of it is on disk: paused, or the app quit during the download.
    case partial(received: Int64)
    case failed(String)
    case installed
}

extension OnboardingController {
    public var packages: [ModelPackage] {
        [
            ModelPackage(kind: .language, artifacts: lock.model),
            ModelPackage(kind: .voice, artifacts: lock.voice),
            ModelPackage(kind: .qwen3ASR, artifacts: lock.qwen3ASRStack),
            ModelPackage(kind: .peelListen, artifacts: lock.peelListenStack),
            ModelPackage(kind: .tts, artifacts: lock.tts),
        ].filter { !$0.artifacts.isEmpty }
    }

    /// Part of every speech model, so it is no package of its own to remove.
    public var detector: ModelPackage {
        let shared = sharedArtifactIDs
        return ModelPackage(kind: .detector, artifacts: lock.voice.filter { shared.contains($0.id) })
    }

    /// Artifact IDs shared across more than one package (for example the
    /// sherpa-onnx runtime and Silero VAD shared by the speech models).
    var sharedArtifactIDs: Set<String> {
        var counts: [String: Int] = [:]
        for package in packages {
            for artifact in package.artifacts {
                counts[artifact.id, default: 0] += 1
            }
        }
        return Set(counts.filter { $0.value > 1 }.keys)
    }

    /// Artifacts exclusive to `package`, or all of its artifacts when none are
    /// shared with another package.
    func ownArtifacts(of package: ModelPackage) -> [ModelArtifact] {
        let shared = sharedArtifactIDs
        let exclusive = package.artifacts.filter { !shared.contains($0.id) }
        return exclusive.isEmpty ? package.artifacts : exclusive
    }

    /// True when at least one artifact exclusive to `package` is installed or
    /// has staged bytes on disk. Shared dependencies installed for another
    /// package do not count as progress for an unstarted sibling package.
    func hasOwnFiles(_ package: ModelPackage) -> Bool {
        ownArtifacts(of: package).contains { artifact in
            if manager.isPresent(artifact, modelsRoot: modelsRoot) { return true }
            let staged = manager.stagedURL(for: artifact, modelsRoot: modelsRoot)
            let size = (try? FileManager.default.attributesOfItem(atPath: staged.path)[.size] as? Int64) ?? 0
            return size > 0
        }
    }

    /// The files decide, not the recorded status: they can be removed by hand.
    public func status(of package: ModelPackage) -> ModelPackageStatus {
        let missing = package.artifacts.filter { !manager.isPresent($0, modelsRoot: modelsRoot) }
        // A file shared with another package says nothing about this one: it
        // may be downloading, or have failed, for the other package.
        let own = ownArtifacts(of: package)
        if own.contains(where: { state.downloading.contains($0.id) }) {
            switch state.downloadPhase {
            case .verifying, .installing: return .finishing
            default: return .downloading(received: received(package))
            }
        }
        if missing.isEmpty { return .installed }
        if state.queued.contains(package) { return .queued }
        let ownFailed = own.contains {
            if case .failed = state.downloadStatuses[$0.id] { return true }
            return false
        }
        guard ownFailed || hasOwnFiles(package) else { return .notInstalled }
        for artifact in missing {
            if case .failed(let message) = state.downloadStatuses[artifact.id] { return .failed(message) }
        }
        let received = received(package)
        return received > 0 ? .partial(received: received) : .notInstalled
    }

    private func package(of engine: VoiceEngineKind) -> ModelPackage? {
        packages.first { $0.kind.speechEngine == engine }
    }

    private func hasAllFiles(_ package: ModelPackage) -> Bool {
        package.artifacts.allSatisfy { manager.isPresent($0, modelsRoot: modelsRoot) }
    }

    /// True when the engine can listen now: its files are here, or it is part of macOS.
    public func isReady(_ engine: VoiceEngineKind) -> Bool {
        switch engine {
        case .appleSpeechAnalyzer: true
        case .speechServer: SpeechServer.configured() != nil && hasAllFiles(detector)
        default: package(of: engine).map(hasAllFiles) == true
        }
    }

    /// The speech engine to use when `chosen` has no model on this Mac and
    /// another one has. A download that was begun is still waited for.
    public func usableSpeechEngine(insteadOf chosen: VoiceEngineKind) -> VoiceEngineKind {
        guard let own = package(of: chosen), status(of: own) == .notInstalled else { return chosen }
        return VoiceEngineKind.allCases.first { engine in
            package(of: engine).map(hasAllFiles) == true
        } ?? chosen
    }

    private func received(_ package: ModelPackage) -> Int64 {
        package.artifacts.reduce(0) { sum, artifact in
            if manager.isPresent(artifact, modelsRoot: modelsRoot) { return sum + artifact.bytes }
            let staged = manager.stagedURL(for: artifact, modelsRoot: modelsRoot)
            let size = (try? FileManager.default.attributesOfItem(atPath: staged.path)[.size] as? Int64) ?? nil
            return sum + min(size ?? 0, artifact.bytes)
        }
    }

    /// Download, resume or retry; `state` carries the progress. Waits its
    /// turn while another download runs.
    public func startDownload(_ package: ModelPackage) {
        guard !state.isDownloading else {
            if !state.queued.contains(package) { state.queued.append(package) }
            return
        }
        let token = package.artifacts.contains(where: \.gated) ? HFTokenStore.read() : nil
        Task { await runDownloads(artifacts: package.artifacts, token: token) }
    }

    public func cancelQueued(_ package: ModelPackage) {
        state.queued.removeAll { $0 == package }
    }

    func startNextQueued() {
        guard !state.isDownloading, !state.queued.isEmpty else { return }
        startDownload(state.queued.removeFirst())
    }

    /// A recorded "verified" whose files are gone goes back to pending, so
    /// setup offers the download again instead of saying "Installed".
    public func reconcileStatuses() {
        guard !state.isDownloading else { return }
        for artifact in lock.artifacts where state.downloadStatuses[artifact.id] == .verified {
            if !manager.isPresent(artifact, modelsRoot: modelsRoot) {
                state.setDownloadStatus(.pending, for: artifact.id)
            }
        }
    }
}
