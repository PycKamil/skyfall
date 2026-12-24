import Foundation
import SkyfallSession

// ---------------------------------------------------------------------------
// ModelLibrary — what Settings › Models shows and does: one package per
// section of models.lock (the language model and each offline recognizer),
// its status read from the disk, and download, pause and remove. Downloads
// go through the controller's own loop, so setup and Settings share one
// state and never run two at once.
// ---------------------------------------------------------------------------

/// A model and any shared files it needs.
public struct ModelPackage: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable { case language, voice, paraformer, senseVoice }

    public var kind: Kind
    public var artifacts: [ModelArtifact]

    var ownArtifacts: [ModelArtifact] { artifacts.filter { !$0.sharedVoiceAsset } }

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
            ModelPackage(kind: .voice, artifacts: lock.voiceArtifacts(for: .parakeet)),
            ModelPackage(kind: .paraformer, artifacts: lock.voiceArtifacts(for: .paraformer)),
            ModelPackage(kind: .senseVoice, artifacts: lock.voiceArtifacts(for: .senseVoice)),
        ].filter { !$0.artifacts.isEmpty }
    }

    private func hasFiles(_ artifact: ModelArtifact) -> Bool {
        let installed = manager.installedURL(artifact, modelsRoot: modelsRoot)
        let staged = manager.stagedURL(for: artifact, modelsRoot: modelsRoot)
        return FileManager.default.fileExists(atPath: installed.path)
            || FileManager.default.fileExists(atPath: staged.path)
    }

    /// Keep dependencies until the last installed or paused voice pack goes.
    func removableArtifacts(of package: ModelPackage) -> [ModelArtifact] {
        guard package.kind != .language else { return package.artifacts }
        // A legacy Parakeet directory can be in use outside the managed archive.
        if package.kind != .voice, parakeetDirectory(modelsRoot: modelsRoot) != nil {
            return package.ownArtifacts
        }
        let otherVoice = packages.contains { other in
            other.kind != .language && other.kind != package.kind && other.ownArtifacts.contains(where: hasFiles)
        }
        return otherVoice ? package.ownArtifacts : package.artifacts
    }

    /// Count a dependency once across the rows. Prefer a complete pack over
    /// an active download, and an active download over a paused one.
    private var sharedOwner: ModelPackage.Kind? {
        let voice = packages.filter { $0.kind != .language }
        let installed = voice.first { pack in
            pack.artifacts.allSatisfy { manager.isPresent($0, modelsRoot: modelsRoot) }
        }
        let active = voice.first { pack in pack.ownArtifacts.contains { state.downloading.contains($0.id) } }
        return installed?.kind ?? active?.kind ?? voice.first { $0.ownArtifacts.contains(where: hasFiles) }?.kind
    }

    /// The size of the download shown in this row, including any dependencies
    /// still needed, without crediting files already counted in another row.
    public func totalBytes(for package: ModelPackage) -> Int64 {
        guard package.kind != .language, let owner = sharedOwner, owner != package.kind else { return package.bytes }
        return package.bytes - package.artifacts.filter(\.sharedVoiceAsset).reduce(0) { $0 + received($1) }
    }

    /// Remaining transfer for a download, or the cost of reinstalling after removal.
    public func downloadBytes(for package: ModelPackage) -> Int64 {
        if package.artifacts.allSatisfy({ manager.isPresent($0, modelsRoot: modelsRoot) }) {
            return removableArtifacts(of: package).reduce(0) { $0 + $1.bytes }
        }
        return remainingBytes(for: package)
    }

    func remainingBytes(for package: ModelPackage) -> Int64 {
        package.artifacts.reduce(0) { $0 + $1.bytes - received($1) }
    }

    private func received(_ artifact: ModelArtifact) -> Int64 {
        if manager.isPresent(artifact, modelsRoot: modelsRoot) { return artifact.bytes }
        return manager.stagedBytes(for: artifact, modelsRoot: modelsRoot)
    }

    /// The files decide, not the recorded status: they can be removed by hand.
    public func status(of package: ModelPackage) -> ModelPackageStatus {
        let missing = package.artifacts.filter { !manager.isPresent($0, modelsRoot: modelsRoot) }
        if package.ownArtifacts.contains(where: { state.downloading.contains($0.id) }) {
            switch state.downloadPhase {
            case .verifying, .installing: return .finishing
            default: return .downloading(received: totalBytes(for: package) - remainingBytes(for: package))
            }
        }
        if missing.isEmpty { return .installed }
        if state.queued.contains(package) { return .queued }
        // A shared VAD or runtime alone belongs to no particular pack.
        // It must not turn every other model into a paused or failed download.
        let started = package.ownArtifacts.contains(where: hasFiles)
        for artifact in missing where started || !artifact.sharedVoiceAsset {
            if case .failed(let message) = state.downloadStatuses[artifact.id] { return .failed(message) }
        }
        guard started else { return .notInstalled }
        return .partial(received: totalBytes(for: package) - remainingBytes(for: package))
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
