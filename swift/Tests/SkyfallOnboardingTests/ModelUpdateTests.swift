import CryptoKit
import Foundation
import SkyfallCore
import Testing
@testable import SkyfallOnboarding

private struct Space: VolumeSpaceProviding {
    var free: Int64 = .max
    func freeBytes(at url: URL) throws -> Int64 { free }
}

@Suite struct ModelFeedTests {
    private func release(_ version: String, file: String = LITERT_MODEL_FILENAME) -> ModelRelease {
        ModelRelease(version: version, file: file, url: "https://x/\(version)", sha256: "a", bytes: 1, notes: ["en": "n"])
    }

    private func newest(_ data: Data, after installed: String = "1.0") async throws -> String? {
        try await ModelFeed { data }.newest(after: installed)?.version
    }

    @Test("The newest model for this app is offered, and none that is not newer")
    func newest() async throws {
        let data = try JSONEncoder().encode([release("1.9"), release("1.10"), release("1.2"), release("3.0", file: "another.litertlm")])
        #expect(try await newest(data) == "1.10")
        #expect(try await newest(data, after: "1.10") == nil)
    }

    @Test("Anything but a list is refused")
    func unreadable() async throws {
        await #expect(throws: ModelFeed.FeedError.unreadable) { try await newest(Data("<html>".utf8)) }
    }
}

/// Folders as on a Mac: Skyfall/models with the old model, Skyfall/staging with the new.
private final class Home {
    let base = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("skyfall.update.\(UUID().uuidString)")
    var root: URL { base.appendingPathComponent("models") }
    var staged: URL { base.appendingPathComponent("staging/model-1.1") }
    let old = InstalledModel(version: "1.0", url: "u1", sha256: "s1", bytes: 3)
    let new = InstalledModel(version: "1.1", url: "u2", sha256: "s2", bytes: 4, secondOpinionThreshold: -8)

    init() throws {
        try write("old", root.appendingPathComponent(LITERT_MODEL_FILENAME))
        try write("old cache", root.appendingPathComponent("litert-cache/c"))
        try write("voice", root.appendingPathComponent("voice/v"))
        try write("newer", staged)
    }

    deinit { try? FileManager.default.removeItem(at: base) }

    func write(_ text: String, _ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    func read(_ path: String) -> String? { try? String(contentsOf: base.appendingPathComponent(path), encoding: .utf8) }
    var model: String? { read("models/\(LITERT_MODEL_FILENAME)") }
    var version: String? { InstalledModel.load(from: root)?.version }
    /// Nothing but these is left next to the models.
    var folders: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: base.path)) ?? []).sorted() }
}

@Suite struct ModelSwitchTests {
    @Test("A model that passes takes the old one's place, with its own cache")
    func passes() throws {
        let home = try Home()
        try ModelSwitch(modelsRoot: home.root).run(staged: home.staged, as: home.new, replacing: home.old) { file in
            #expect(home.model == "old", "the old model stays until the new one passed")
            #expect(try String(contentsOf: file, encoding: .utf8) == "newer")
            try home.write("new cache", file.deletingLastPathComponent().appendingPathComponent("litert-cache/c"))
        }
        #expect(home.model == "newer")
        #expect(home.read("models/litert-cache/c") == "new cache")
        #expect(home.read("models/voice/v") == "voice")
        #expect(InstalledModel.load(from: home.root) == home.new)
        #expect(home.folders == ["models", "staging"])
    }

    @Test("A model that fails its test is deleted and the old one stays")
    func fails() throws {
        let home = try Home()
        #expect(throws: ModelTrialFailed.self) {
            try ModelSwitch(modelsRoot: home.root).run(staged: home.staged, as: home.new, replacing: home.old) { _ in
                throw ModelTrialFailed()
            }
        }
        #expect(home.model == "old" && home.version == "1.0")
        #expect(home.read("models/litert-cache/c") == "old cache")
        #expect(home.folders == ["models", "staging"] && home.read("staging/model-1.1") == nil)
    }

    @Test("Wherever a crash stops the change, the next launch has the whole old model", arguments: 0...6)
    func crash(after moves: Int) throws {
        let home = try Home()
        try home.old.save(in: home.root)
        let note = InstalledModel.note(in: home.root).lastPathComponent
        try home.write("newer", home.base.appendingPathComponent("model-switch/trial/\(LITERT_MODEL_FILENAME)"))
        try home.write("new cache", home.base.appendingPathComponent("model-switch/trial/litert-cache/c"))
        try home.new.save(in: home.base.appendingPathComponent("model-switch/trial"))
        try FileManager.default.createDirectory(
            at: home.base.appendingPathComponent("model-switch/replaced"), withIntermediateDirectories: true)
        let parts = [LITERT_MODEL_FILENAME, "litert-cache", note]
        #expect(parts == ModelSwitch.parts)
        let steps = parts.map { ("models/\($0)", "model-switch/replaced/\($0)") } + parts.map { ("model-switch/trial/\($0)", "models/\($0)") }
        for (from, to) in steps.prefix(moves) {
            try FileManager.default.moveItem(
                at: home.base.appendingPathComponent(from), to: home.base.appendingPathComponent(to))
        }
        try ModelSwitch(modelsRoot: home.root).recover()
        #expect(home.model == "old" && home.version == "1.0")
        #expect(home.read("models/litert-cache/c") == "old cache")
        #expect(home.folders == ["models", "staging"])
    }
}

@MainActor @Suite(.serialized) struct ModelUpdaterTests {
    /// The updater belongs to the controller, which lives as long as the app.
    private static var alive: [OnboardingController] = []

    private func controller(_ home: Home) throws -> OnboardingController {
        setenv("SKYFALL_MODEL_PATH", home.root.path, 1)
        let defaults = try #require(UserDefaults(suiteName: home.base.appendingPathComponent("defaults").path))
        let controller = try OnboardingController(state: OnboardingState(defaults: defaults), lock: ModelsLock.parse("""
        [model]
        id: gemma
        name: Gemma
        dest: \(LITERT_MODEL_FILENAME)
        url: https://x/1
        sha256: s1
        bytes: 3
        license: Apache-2.0
        license_url: https://x
        """))
        Self.alive.append(controller)
        return controller
    }

    private func updater(
        _ controller: OnboardingController, bytes: String = "newer", free: Int64 = .max,
        test: @escaping @Sendable (URL) throws -> Void = { _ in }
    ) throws -> ModelUpdater {
        let digest = SHA256.hash(data: Data(bytes.utf8)).map { String(format: "%02x", $0) }.joined()
        let list = try JSONEncoder().encode([ModelRelease(
            version: "1.1", file: LITERT_MODEL_FILENAME, url: "https://x/2", sha256: digest, bytes: 5, notes: ["en": "Better"]
        )])
        return ModelUpdater(
            controller: controller, feed: ModelFeed { list }, space: Space(free: free), test: test)
    }

    @Test("Checking downloads nothing; Update tries the model and Settings then describes the new one")
    func update() async throws {
        let home = try Home()
        defer { unsetenv("SKYFALL_MODEL_PATH") }
        let controller = try controller(home)
        let updater = try updater(controller)
        await updater.check()
        #expect(updater.offer?.version == "1.1" && updater.isNew && home.model == "old")
        // Settings draws the version again when the state says it changes.
        var redraws = 0
        let settings = controller.state.objectWillChange.sink { if updater.stage == .switching { redraws += 1 } }
        // The whole file is staged already, so the manager only checks it.
        await updater.install()
        settings.cancel()
        #expect(redraws > 0)
        #expect(updater.stage == .idle && updater.offer == nil && !updater.isNew)
        #expect(home.model == "newer" && home.version == "1.1")
        #expect(controller.lock.model.first?.bytes == 5 && controller.launchStep() != .download)
        await updater.check()
        #expect(updater.offer == nil)
        // The next launch knows it too.
        #expect(try self.controller(home).lock.model.first?.version == "1.1")
    }

    @Test("An offer goes with the model it was made for")
    func offerForAnotherModel() async throws {
        let home = try Home()
        defer { unsetenv("SKYFALL_MODEL_PATH") }
        let controller = try controller(home)
        let updater = try updater(controller)
        let partial = home.base.appendingPathComponent("staging/model-1.1")
        await updater.check()
        updater.installedModelChanged()
        #expect(updater.offer != nil && FileManager.default.fileExists(atPath: partial.path))
        // Removed in Settings; what setup downloads next can be 1.1 itself.
        try FileManager.default.removeItem(at: home.root.appendingPathComponent(LITERT_MODEL_FILENAME))
        updater.installedModelChanged()
        #expect(updater.offer == nil && !updater.isNew && updater.stage == .idle)
        #expect(!FileManager.default.fileExists(atPath: partial.path))
    }

    @Test("The note of a model that was deleted in the Finder does not count")
    func noteWithoutModel() throws {
        let home = try Home()
        defer { unsetenv("SKYFALL_MODEL_PATH") }
        try InstalledModel(version: "0.9", url: "https://x/0", sha256: "s0", bytes: 3).save(in: home.root)
        #expect(try controller(home).lock.model.first?.url == "https://x/0")
        try FileManager.default.removeItem(at: home.root.appendingPathComponent(LITERT_MODEL_FILENAME))
        #expect(try controller(home).lock.model.first?.url == "https://x/1")
    }

    @Test("It waits until nothing is being done")
    func waits() async throws {
        let home = try Home()
        defer { unsetenv("SKYFALL_MODEL_PATH") }
        let controller = try controller(home)
        let updater = try updater(controller)
        var isIdle = false
        updater.isIdle = { isIdle }
        await updater.check()
        let install = Task { await updater.install() }
        while updater.stage != .waiting { await Task.yield() }
        #expect(home.model == "old")
        isIdle = true
        await install.value
        #expect(home.model == "newer")
    }

    @Test("A wrong checksum, a failed test and a full disk each leave the old model")
    func failures() async throws {
        defer { unsetenv("SKYFALL_MODEL_PATH") }
        for (bytes, free, passes) in [("other", Int64.max, true), ("newer", 100, true), ("newer", .max, false)] {
            let home = try Home()
            let controller = try controller(home)
            let updater = try updater(controller, bytes: bytes, free: free) { _ in
                if !passes { throw ModelTrialFailed() }
            }
            await updater.check()
            await updater.install()
            let failed = if case .failed = updater.stage { true } else { false }
            #expect(failed)
            #expect(home.model == "old" && controller.lock.model.first?.version == "1.0")
            #expect(updater.offer != nil && !controller.state.isDownloading)
        }
    }

    @Test("Later turns the dot off for this version, not the offer")
    func later() async throws {
        let home = try Home()
        defer { unsetenv("SKYFALL_MODEL_PATH") }
        let controller = try controller(home)
        let updater = try updater(controller)
        await updater.check()
        updater.putOff()
        await updater.check()
        #expect(!updater.isNew && updater.offer != nil)
    }

    @Test("An app that comes with a newer model still knows the first one, which has no note")
    func firstModel() throws {
        let home = try Home()
        let file = home.root.appendingPathComponent(LITERT_MODEL_FILENAME)
        var lock = ModelsLock(artifacts: [])
        lock.artifacts = [ModelArtifact(
            id: "m", group: "model", name: "", dest: LITERT_MODEL_FILENAME, archive: nil, url: "u2", sha256: "s2",
            bytes: 4, license: "", licenseURL: "", gated: false
        )]
        lock.artifacts[0].version = "1.1"
        #expect(InstalledModel.onDisk(in: home.root) == nil, "of another size")
        let handle = try FileHandle(forWritingTo: file)
        try handle.truncate(atOffset: UInt64(InstalledModel.first.bytes))
        try handle.close()
        let known = lock.describing(InstalledModel.onDisk(in: home.root)).artifacts[0]
        #expect(known.version == "1.0" && known.sha256 == InstalledModel.first.sha256)
    }

    /// With real models: a server on this Mac offers the new one, and the real
    /// trial runs it. UPDATE_MODELS is a copy of the models folder that may be
    /// changed; UPDATE_URL, UPDATE_SHA and UPDATE_BYTES describe the new model.
    @Test("A real model is downloaded, tried and put in place",
          .enabled(if: ProcessInfo.processInfo.environment["UPDATE_MODELS"] != nil))
    func realModel() async throws {
        let environment = ProcessInfo.processInfo.environment
        let root = URL(fileURLWithPath: try #require(environment["UPDATE_MODELS"]))
        setenv("SKYFALL_MODEL_PATH", root.path, 1)
        defer { unsetenv("SKYFALL_MODEL_PATH") }
        let defaults = try #require(UserDefaults(suiteName: "skyfall.update.\(UUID().uuidString)"))
        let controller = try OnboardingController(state: OnboardingState(defaults: defaults))
        Self.alive.append(controller)
        let release = ModelRelease(
            version: "1.1", file: LITERT_MODEL_FILENAME, url: try #require(environment["UPDATE_URL"]),
            sha256: try #require(environment["UPDATE_SHA"]),
            bytes: try #require(environment["UPDATE_BYTES"].flatMap { Int64($0) }), notes: ["en": "n"]
        )
        let list = try JSONEncoder().encode([release])
        let updater = ModelUpdater(controller: controller, feed: ModelFeed { list })
        await updater.check()
        await updater.install()
        print("ended as \(updater.stage), version \(InstalledModel.load(from: root)?.version ?? "none")")
        #expect((updater.stage == .idle) == (environment["UPDATE_FAILS"] == nil))
        #expect((InstalledModel.load(from: root)?.version == "1.1") == (environment["UPDATE_FAILS"] == nil))
    }

    @Test("Without a model there is nothing to update")
    func noModel() async throws {
        let home = try Home()
        defer { unsetenv("SKYFALL_MODEL_PATH") }
        try FileManager.default.removeItem(at: home.root)
        let updater = try updater(controller(home))
        await updater.check()
        #expect(updater.offer == nil)
    }
}
