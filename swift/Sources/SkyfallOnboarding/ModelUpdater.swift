import Combine
import Foundation
import SkyfallCore

// ---------------------------------------------------------------------------
// ModelUpdater — a newer language model: looked for once a day, downloaded
// when the person says so, tried, and put in place of the old one. Skyfall
// goes on with the old model until then, and keeps it if anything fails.
// ---------------------------------------------------------------------------

@MainActor
public final class ModelUpdater: ObservableObject {
    public enum Stage: Equatable {
        case idle
        case downloading
        /// Here and checked; waits until Skyfall has nothing to do.
        case waiting
        case switching
        case failed(String)
    }

    @Published public private(set) var offer: ModelRelease?
    @Published public private(set) var stage: Stage = .idle
    /// Whether to draw attention to the offer. It stays in Settings either way.
    @Published public private(set) var isNew = false

    /// Nothing is being asked or done (wired by AppDelegate).
    public var isIdle: () -> Bool = { true }
    /// Runs its argument while no model is in memory (wired by AppDelegate).
    public var exchange: (_ work: @escaping @Sendable () throws -> Void) async throws -> Void = { work in
        try await Task.detached { try work() }.value
    }

    /// What the runtime compiles from a model, before the old one is deleted.
    static let compiledBytes: Int64 = 1_500_000_000

    private unowned let controller: OnboardingController
    private let feed: ModelFeed?
    private let space: any VolumeSpaceProviding
    private let test: @Sendable (URL) throws -> Void
    private var checks: Task<Void, Never>?
    private var isChecking = false

    init(
        controller: OnboardingController, feed: ModelFeed?,
        space: any VolumeSpaceProviding = FilesystemVolumeSpace(),
        test: @escaping @Sendable (URL) throws -> Void = ModelTrial.run
    ) {
        self.controller = controller
        self.feed = feed
        self.space = space
        self.test = test
    }

    /// Before anything loads the model: a crash may have left a switch half done.
    public nonisolated static func recover() {
        try? ModelSwitch(modelsRoot: SkyfallCore.modelRoot()).recover()
    }

    // MARK: Checking

    /// Soon after launch, then once a day, while the setting is on.
    public func startAutomaticChecks(isOn: @escaping @MainActor () -> Bool) {
        guard feed != nil, checks == nil else { return }
        checks = Task { [weak self] in
            var last: Date?
            try? await Task.sleep(for: .seconds(20))
            while !Task.isCancelled {
                if isOn(), last.map({ Date().timeIntervalSince($0) >= 24 * 3600 }) ?? true {
                    last = Date()
                    await self?.check()
                }
                try? await Task.sleep(for: .seconds(900))
            }
        }
    }

    /// Being offline, or a list that is not ours, is nothing to tell anybody.
    public func check() async {
        guard let feed, !isChecking, !isBusy, let model = installed else { return }
        isChecking = true
        defer { isChecking = false }
        let found: ModelRelease?
        do { found = try await feed.newest(after: model.version) } catch { return }
        guard !isBusy else { return }
        if found != offer, case .failed = stage { stage = .idle }
        offer = found
        isNew = found.map { $0.version != controller.state.modelOfferPutOff } ?? false
    }

    /// An offer is for the model it was made for. With that one removed, or a
    /// newer one downloaded, it would be the same 3 GB once more.
    func installedModelChanged() {
        guard let offer, !isBusy else { return }
        if let installed, InstalledModel.isNewer(offer.version, than: installed.version) { return }
        (self.offer, isNew) = (nil, false)
        if case .failed = stage { stage = .idle }
        dropOldDownloads()
    }

    /// "Later": no more hints about this version.
    public func putOff() {
        controller.state.modelOfferPutOff = offer?.version
        isNew = false
    }

    private var isBusy: Bool {
        switch stage {
        case .idle, .failed: false
        case .downloading, .waiting, .switching: true
        }
    }

    /// The language model on this Mac. Without one there is nothing to update.
    private var installed: ModelArtifact? {
        controller.lock.model.first {
            $0.dest == LITERT_MODEL_FILENAME && controller.manager.isPresent($0, modelsRoot: controller.modelsRoot)
        }
    }

    /// For the snapshots.
    public func show(_ release: ModelRelease, _ stage: Stage) { (offer, isNew, self.stage) = (release, true, stage) }

    // MARK: Installing

    /// The download as the manager knows it: a staging file of its own, so a
    /// paused one goes on later.
    static func artifact(_ release: ModelRelease, like old: ModelArtifact) -> ModelArtifact {
        var new = old
        new.id = "model-\(release.version)"
        new.version = release.version
        new.url = release.url
        new.sha256 = release.sha256
        new.bytes = release.bytes
        new.gated = false
        return new
    }

    /// Bytes on disk of a download that was paused.
    public var received: Int64 {
        guard let offer, let model = installed else { return 0 }
        if let live = controller.state.downloadProgress[Self.artifact(offer, like: model).id], stage == .downloading {
            return live.received
        }
        return size(of: controller.manager.stagedURL(
            for: Self.artifact(offer, like: model), modelsRoot: controller.modelsRoot
        ))
    }

    public var progress: DownloadProgress? { offer.flatMap { controller.state.downloadProgress["model-\($0.version)"] } }

    public func pause() { controller.manager.pause() }

    public func install() async {
        guard let release = offer, let old = installed, !isBusy else { return }
        let (manager, root, state) = (controller.manager, controller.modelsRoot, controller.state)
        guard !state.isDownloading else { return }
        isNew = false
        let artifact = Self.artifact(release, like: old)
        let staged = manager.stagedURL(for: artifact, modelsRoot: root)
        do {
            stage = .downloading
            try await download(artifact, staged: staged)
        } catch is CancellationError {
            stage = .idle // paused
            return
        } catch {
            stage = .failed(OnboardingController.describe(error, l10n: controller.l10n))
            return
        }

        stage = .waiting
        while !isIdle() || state.isDownloading { try? await Task.sleep(for: .seconds(1)) }
        stage = .switching
        do {
            let (test, new, before) = (test, release.installed, InstalledModel(
                version: old.version, url: old.url, sha256: old.sha256, bytes: old.bytes
            ))
            try await exchange {
                // The very file that is installed, as a new version: nothing came.
                guard new.sha256 != before.sha256 else { return try new.save(in: root) }
                try ModelSwitch(modelsRoot: root).run(staged: staged, as: new, replacing: before, test: test)
            }
            controller.readInstalledModel()
            (offer, isNew) = (nil, false)
            stage = .idle
        } catch {
            stage = .failed(error is ModelTrialFailed
                ? controller.l10n.string("model.trial.failed", table: .onboarding)
                : OnboardingController.describe(error, l10n: controller.l10n))
        }
    }

    private func download(_ artifact: ModelArtifact, staged: URL) async throws {
        let (manager, root, state) = (controller.manager, controller.modelsRoot, controller.state)
        dropOldDownloads(but: staged.lastPathComponent)
        let required = artifact.bytes - size(of: staged) + Self.compiledBytes
        let free = try space.freeBytes(at: root)
        guard free >= required else {
            throw DownloadManager.ManagerError.insufficientSpace(free: free, required: required)
        }
        state.downloadProgress[artifact.id] = nil
        state.downloading = [artifact.id]
        defer {
            state.downloading = []
            controller.startNextQueued()
        }
        try await manager.fetch(artifact, modelsRoot: root, space: space, l10n: controller.l10n)
    }

    /// Paused downloads of models that were never installed.
    private func dropOldDownloads(but kept: String? = nil) {
        let staging = controller.modelsRoot.deletingLastPathComponent().appendingPathComponent("staging")
        let files = (try? FileManager.default.contentsOfDirectory(at: staging, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent.hasPrefix("model-") && file.lastPathComponent != kept {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private func size(of file: URL) -> Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int64) ?? nil) ?? 0
    }
}

/// A few requests any model for this app gets right. A file can pass its
/// checksum and still not run on this Mac.
enum ModelTrial {
    private static var controls: [ModelElement] { [
        ModelElement(role: "button", label: "Save"),
        ModelElement(role: "button", label: "Cancel"),
        ModelElement(role: "link", label: "Privacy Policy"),
        ModelElement(role: "checkbox", label: "Remember me"),
    ] }

    @Sendable static func run(_ file: URL) throws {
        do { try answer(file) } catch {
            FileHandle.standardError.write(Data("model trial: \(error)\n".utf8))
            throw ModelTrialFailed()
        }
    }

    private static func answer(_ file: URL) throws {
        let model = try FfiModel(model: file, libOverride: nil, dispatchOverride: nil)
        _ = try model.ensureReady()
        for (request, answer) in [("click save", 0), ("open the privacy policy", 2)] {
            guard try model.decide(controls, task: request, shortlist: nil).index == answer
            else { throw ModelTrialFailed() }
        }
    }
}
