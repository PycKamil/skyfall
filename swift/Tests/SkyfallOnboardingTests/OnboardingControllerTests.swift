import CryptoKit
import Foundation
import SkyfallOnboarding
import XCTest

// ---------------------------------------------------------------------------
// OnboardingControllerTests — the controller's own orchestration: the terms
// gate on the download loop, the installed-model scan and its cache, and
// model removal (installed destinations, extracted directories, staged
// files). The terms gate is controller-level on purpose: every path into a
// download — the step's button, the keyboard, the autopilot — goes through
// runDownloads.
// ---------------------------------------------------------------------------

@MainActor
final class OnboardingControllerTests: XCTestCase {
    private var tmp: URL!
    private var modelsRoot: URL!
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("skyfall.controller-tests.\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        modelsRoot = tmp.appendingPathComponent("models")
        try FileManager.default.createDirectory(at: modelsRoot, withIntermediateDirectories: true)
        // A path, not a name: a named suite leaves a file in ~/Library/Preferences
        // even after its domain is removed.
        suiteName = NSTemporaryDirectory() + "skyfall.onboarding.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        // The controller's model root is SkyfallCore.modelRoot(); point it
        // at the sandbox so the scan and removal see the test's files.
        setenv("SKYFALL_MODEL_PATH", modelsRoot.path, 1)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
        unsetenv("SKYFALL_MODEL_PATH")
        try? FileManager.default.removeItem(at: tmp)
    }

    private func controller(
        _ artifacts: [ModelArtifact], manager: DownloadManager = DownloadManager()
    ) throws -> OnboardingController {
        try OnboardingController(
            state: OnboardingState(defaults: defaults),
            lock: try ModelsLock.parse(Self.lockText(artifacts)),
            manager: manager
        )
    }

    /// Serializes the artifacts back into lock text (the parser is the
    /// public way in; the memberwise init is internal).
    private static func lockText(_ artifacts: [ModelArtifact]) -> String {
        var lines: [String] = []
        var group = ""
        for artifact in artifacts {
            if artifact.group != group {
                lines.append("[\(artifact.group)]")
                group = artifact.group
            }
            lines += [
                "id: \(artifact.id)",
                "name: \(artifact.name)",
                "dest: \(artifact.dest)",
                "url: \(artifact.url)",
                "sha256: \(artifact.sha256)",
                "bytes: \(artifact.bytes)",
                "license: \(artifact.license)",
                "license_url: \(artifact.licenseURL)",
                "gated: \(artifact.gated)",
            ]
            if let archive = artifact.archive {
                lines.append("archive: \(archive)")
            }
        }
        return lines.joined(separator: "\n")
    }

    private func artifact(
        id: String = "thing", group: String = "model", dest: String,
        archive: String? = nil, sha256: String = "aa"
    ) -> ModelArtifact {
        ModelArtifact(
            id: id, group: group, name: "Thing", dest: dest, archive: archive,
            url: "http://127.0.0.1:1/none.bin", sha256: sha256, bytes: 1,
            license: "MIT", licenseURL: "https://example.com", gated: false
        )
    }

    // MARK: Terms gate

    func testModelDownloadRefusedWithoutAcceptedTerms() async throws {
        let subject = try controller([artifact(dest: "thing.bin")])
        XCTAssertFalse(subject.state.acceptedTerms)
        let result = await subject.runDownloads(artifacts: subject.artifacts(includeVoice: false))
        XCTAssertEqual(result.error as? DownloadStartError, .termsNotAccepted)
        XCTAssertFalse(result.verified)
        XCTAssertTrue(
            subject.state.downloadStatuses.isEmpty,
            "the gate refuses before any status starts"
        )
        XCTAssertFalse(subject.state.acceptedTerms, "the refusal does not record acceptance")
    }

    /// The app starts voice on this: it must come once the files are there,
    /// and not for a download that failed.
    func testInstalledModelsAreAnnounced() async throws {
        let file = modelsRoot.appendingPathComponent("thing.bin")
        try Data([7]).write(to: file)
        let sha = try XCTUnwrap(DownloadManager.sha256OfFile(file))
        let there = artifact(dest: "thing.bin", sha256: sha)
        let failing = artifact(id: "gone", group: "voice", dest: "gone.bin")
        let subject = try controller([there, failing])
        subject.state.setAcceptedTerms(true)
        var statuses: [DownloadArtifactStatus?] = []
        subject.modelsInstalled = { statuses.append(subject.state.downloadStatuses["thing"]) }

        _ = await subject.runDownloads(artifacts: [failing])
        XCTAssertTrue(statuses.isEmpty)
        _ = await subject.runDownloads(artifacts: [there, failing])
        XCTAssertEqual(statuses, [.verified])
    }

    func testAcceptedTermsLetTheModelThrough() async throws {
        // The gate passes; the download itself fails against the dead port
        // (nothing listens there) — a per-artifact failure, not the terms
        // refusal.
        let subject = try controller([artifact(dest: "thing.bin")])
        subject.state.setAcceptedTerms(true)
        let result = await subject.runDownloads(artifacts: subject.artifacts(includeVoice: false))
        XCTAssertFalse(result.error is DownloadStartError)
        XCTAssertFalse(result.verified)
        let status = subject.state.downloadStatuses["thing"]
        guard case .failed = status else {
            XCTFail("expected .failed, got \(String(describing: status))")
            return
        }
    }

    func testPauseStopsTheArtifactsAfterIt() async throws {
        let first = "http://127.0.0.1:1/first.bin", second = "http://127.0.0.1:1/second.bin"
        let body = Data(repeating: 7, count: 1000)
        StubDownloadProtocol.reset()
        StubDownloadProtocol.install(.init(url: first, body: body))
        StubDownloadProtocol.install(.init(url: second, body: body))
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubDownloadProtocol.self]
        let manager = DownloadManager(session: URLSession(configuration: configuration))
        manager.onPhase = { [weak manager] phase in
            if phase == .verifying { manager?.pause() }
        }
        let sha = SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined()
        func item(_ id: String, _ url: String) -> ModelArtifact {
            ModelArtifact(
                id: id, group: "voice", name: id, dest: "\(id).bin", archive: nil, url: url,
                sha256: sha, bytes: 1000, license: "MIT", licenseURL: "https://example.com", gated: false
            )
        }
        let subject = try controller([item("first", first), item("second", second)], manager: manager)
        let result = await subject.runDownloads(artifacts: subject.lock.voice)
        XCTAssertFalse(result.verified)
        XCTAssertNil(result.error)
        XCTAssertEqual(StubDownloadProtocol.requestCount(for: second), 0)

        manager.onPhase = nil
        let resumed = await subject.runDownloads(artifacts: subject.lock.voice)
        XCTAssertTrue(resumed.verified)
        XCTAssertEqual(StubDownloadProtocol.requestCount(for: first), 1, "resumed without downloading again")
    }

    func testVoiceOnlySelectionNeedsNoTerms() async throws {
        // The gate belongs to the model license: a model artifact requires
        // it, a voice-only selection does not.
        let subject = try controller([
            artifact(dest: "thing.bin"),
            artifact(id: "voice", group: "voice", dest: "voice/sherpa", archive: "sherpa.tar.bz2"),
        ])
        XCTAssertFalse(subject.state.acceptedTerms)
        let result = await subject.runDownloads(
            artifacts: subject.artifacts(includeVoice: true).filter { $0.group == "voice" }
        )
        XCTAssertFalse(result.error is DownloadStartError)
    }

    // MARK: Launch

    func testFinishedSetupReopensWhenTheModelIsMissing() throws {
        // The fixture artifact declares this size; presence is checked by size.
        let body = Data(count: 1)
        let subject = try controller([artifact(dest: "thing.bin")])
        XCTAssertNotNil(subject.launchStep())
        subject.state.markCompleted(OnboardingStep.allCases)
        XCTAssertEqual(subject.launchStep(), OnboardingStep.download)
        try body.write(to: modelsRoot.appendingPathComponent("thing.bin"))
        XCTAssertNil(subject.launchStep())
    }

    // MARK: Installed scan

    func testCheckInstalledHashesAndCaches() async throws {
        let body = Data("verify me".utf8)
        let dest = modelsRoot.appendingPathComponent("thing.bin")
        try body.write(to: dest)
        let sha = SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined()
        let subject = try controller([artifact(dest: "thing.bin", sha256: sha)])

        // A local box so the @Sendable progress callback can report.
        final class Box: @unchecked Sendable { var fractions: [Double] = [] }
        let box = Box()

        let first = await subject.checkInstalled(
            subject.artifacts(includeVoice: false)
        ) { _, fraction in box.fractions.append(fraction) }
        XCTAssertEqual(first["thing"], true)
        XCTAssertFalse(box.fractions.isEmpty, "the first scan hashes and reports progress")
        let afterFirst = box.fractions.count

        // The stat has not moved: the second scan is served from the cache —
        // no re-hash, no progress callbacks.
        let second = await subject.checkInstalled(
            subject.artifacts(includeVoice: false)
        ) { _, _ in }
        XCTAssertEqual(second["thing"], true)
        XCTAssertEqual(box.fractions.count, afterFirst, "the cached scan never re-hashes")

        // The file changed (size moved): the cache is invalidated and the
        // new content no longer matches the checksum.
        try (try Data(contentsOf: dest) + Data("!".utf8)).write(to: dest)
        let third = await subject.checkInstalled(
            subject.artifacts(includeVoice: false)
        ) { _, _ in }
        XCTAssertEqual(third["thing"], false, "a changed file invalidates the cache")
    }

    func testArchiveInstalledWhenDirectoryHoldsFiles() async throws {
        // The archive's single top-level directory, named after the archive.
        let voice = modelsRoot.appendingPathComponent("voice/sherpa/sherpa")
        let subject = try controller([
            artifact(id: "voice", group: "voice", dest: "voice/sherpa", archive: "sherpa.tar.bz2")
        ])
        // An extracted archive is installed when its extracted directory
        // holds files — no hashing needed.
        try FileManager.default.createDirectory(at: voice, withIntermediateDirectories: true)
        try Data("dylib".utf8).write(to: voice.appendingPathComponent("libsherpa.dylib"))
        let full = await subject.checkInstalled(
            subject.artifacts(includeVoice: true)
        ) { _, _ in }
        XCTAssertEqual(full["voice"], true)
        // An empty directory is not installed.
        try FileManager.default.removeItem(at: voice)
        try FileManager.default.createDirectory(at: voice, withIntermediateDirectories: true)
        let empty = await subject.checkInstalled(
            subject.artifacts(includeVoice: true)
        ) { _, _ in }
        XCTAssertEqual(empty["voice"], false)
    }

    func testArchiveInSharedFolderNotInstalledBySiblings() async throws {
        // Parakeet's dest is the shared voice/ folder. Other artifacts' files
        // there (the VAD model, the runtime) must not count as Parakeet.
        let voice = modelsRoot.appendingPathComponent("voice")
        try FileManager.default.createDirectory(
            at: voice.appendingPathComponent("sherpa-onnx"), withIntermediateDirectories: true)
        try Data("vad".utf8).write(to: voice.appendingPathComponent("silero_vad_v5.onnx"))
        let parakeet = artifact(
            id: "parakeet", group: "voice", dest: "voice", archive: "parakeet-int8.tar.bz2")
        let subject = try controller([parakeet])

        let before = await subject.checkInstalled(subject.artifacts(includeVoice: true)) { _, _ in }
        XCTAssertEqual(before["parakeet"], false, "sibling files are not the extracted model")
        XCTAssertFalse(subject.manager.isPresent(parakeet, modelsRoot: modelsRoot))

        let extracted = voice.appendingPathComponent("parakeet-int8")
        try FileManager.default.createDirectory(at: extracted, withIntermediateDirectories: true)
        try Data("encoder".utf8).write(to: extracted.appendingPathComponent("encoder.int8.onnx"))
        let after = await subject.checkInstalled(subject.artifacts(includeVoice: true)) { _, _ in }
        XCTAssertEqual(after["parakeet"], true)
        XCTAssertTrue(subject.manager.isPresent(parakeet, modelsRoot: modelsRoot))
    }

    func testRemovingSharedFolderArchiveKeepsSiblings() throws {
        let voice = modelsRoot.appendingPathComponent("voice")
        let parakeet = artifact(
            id: "parakeet", group: "voice", dest: "voice", archive: "parakeet-int8.tar.bz2")
        let subject = try controller([parakeet])
        let extracted = voice.appendingPathComponent("parakeet-int8")
        try FileManager.default.createDirectory(at: extracted, withIntermediateDirectories: true)
        try Data("encoder".utf8).write(to: extracted.appendingPathComponent("encoder.int8.onnx"))
        // A file in voice/ that is not part of this lock (e.g. a user's own).
        try Data("keep".utf8).write(to: voice.appendingPathComponent("notes.txt"))

        _ = subject.removeDownloadedModels()

        let fm = FileManager.default
        XCTAssertFalse(fm.fileExists(atPath: extracted.path), "the extracted model is removed")
        XCTAssertTrue(
            fm.fileExists(atPath: voice.appendingPathComponent("notes.txt").path),
            "the shared folder's other contents survive"
        )
    }

    // MARK: Removal

    func testRemoveDownloadedModelsRemovesDestinationsAndStagedFiles() throws {
        let model = artifact(dest: "thing.bin")
        let voice = artifact(id: "voice", group: "voice", dest: "voice/sherpa", archive: "sherpa.tar.bz2")
        let subject = try controller([model, voice])

        // An installed model and its staged copy (staging lives beside the
        // model root, one directory per artifact).
        try Data(repeating: 7, count: 1500).write(
            to: modelsRoot.appendingPathComponent("thing.bin"))
        let modelStaging = subject.manager.stagedURL(for: model, modelsRoot: modelsRoot)
        try FileManager.default.createDirectory(
            at: modelStaging.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try Data(repeating: 7, count: 500).write(to: modelStaging)
        // The extracted archive directory and the archive's staged file.
        let sherpa = modelsRoot
            .appendingPathComponent("voice/sherpa/sherpa")
        try FileManager.default.createDirectory(at: sherpa, withIntermediateDirectories: true)
        try Data("dylib bytes".utf8).write(
            to: sherpa.appendingPathComponent("libsherpa.dylib"))
        let voiceStaging = subject.manager.stagedURL(for: voice, modelsRoot: modelsRoot)
        try Data("archive bytes".utf8).write(to: voiceStaging)

        let label = subject.removeDownloadedModels()

        let fm = FileManager.default
        XCTAssertFalse(fm.fileExists(atPath: modelsRoot.appendingPathComponent("thing.bin").path))
        XCTAssertFalse(fm.fileExists(atPath: modelStaging.path))
        XCTAssertFalse(
            fm.fileExists(atPath: modelsRoot.appendingPathComponent(voice.dest).path),
            "the extracted directory is gone"
        )
        XCTAssertFalse(fm.fileExists(atPath: voiceStaging.path))
        XCTAssertTrue(label.contains("freed"), "got \(label)")
    }

    // MARK: Packages (Settings › Models)

    /// The bug: removed files kept their recorded "verified", so setup said
    /// "Installed" and offered no download.
    func testRemovedPackageCanBeDownloadedAgain() async throws {
        let body = Data([7])
        let file = modelsRoot.appendingPathComponent("thing.bin")
        try body.write(to: file)
        let sha = try XCTUnwrap(DownloadManager.sha256OfFile(file))
        let other = modelsRoot.appendingPathComponent("voice.bin")
        try body.write(to: other)
        let cache = modelsRoot.appendingPathComponent("litert-cache")
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        try body.write(to: cache.appendingPathComponent("compiled"))
        let subject = try controller([
            artifact(dest: "thing.bin", sha256: sha),
            artifact(id: "voice", group: "voice", dest: "voice.bin", sha256: sha),
        ])
        subject.state.setAcceptedTerms(true)
        _ = await subject.runDownloads(artifacts: subject.lock.artifacts)
        let language = try XCTUnwrap(subject.packages.first { $0.kind == .language })
        let voice = try XCTUnwrap(subject.packages.first { $0.kind == .voice })
        XCTAssertEqual(subject.status(of: language), .installed)
        var announced = 0
        subject.modelsRemoved = { announced += 1 }

        XCTAssertEqual(subject.remove(language), 2, "the model and what was compiled from it")
        XCTAssertEqual(announced, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: cache.path))
        XCTAssertEqual(subject.status(of: language), .notInstalled)
        XCTAssertEqual(subject.state.downloadStatuses["thing"], .pending)
        XCTAssertEqual(subject.status(of: voice), .installed, "the other package stays")
        XCTAssertEqual(subject.state.downloadStatuses["voice"], .verified)
    }

    func testLegacyVoiceLockDoesNotOfferSharedFilesAsOptionalPacks() throws {
        let subject = try controller([
            artifact(id: "parakeet", group: "voice", dest: "english.bin"),
            artifact(id: "silero-vad-v5", group: "voice", dest: "vad.bin"),
        ])
        XCTAssertEqual(subject.packages.map(\.kind), [.voice])
        XCTAssertTrue(subject.artifacts(includeVoice: true, engine: .paraformer).isEmpty)
        XCTAssertTrue(subject.artifacts(includeVoice: true, engine: .senseVoice).isEmpty)
    }

    func testStagedPackKeepsSharedDownloadsUntilDiscarded() throws {
        let runtime = artifact(id: "sherpa-onnx-runtime", group: "voice", dest: "runtime")
        let vad = artifact(id: "silero-vad-v5", group: "voice", dest: "vad")
        let english = artifact(id: "parakeet", group: "voice", dest: "english")
        var optional = artifact(id: "paraformer", group: "voice-paraformer", dest: "optional")
        optional.bytes = 10
        let subject = try controller([runtime, english, vad, optional])
        let parakeet = try XCTUnwrap(subject.packages.first { $0.kind == .voice })
        let paraformer = try XCTUnwrap(subject.packages.first { $0.kind == .paraformer })
        for file in [runtime, vad, english] {
            try Data([1]).write(to: subject.manager.installedURL(file, modelsRoot: modelsRoot))
        }
        let partial = subject.manager.stagedURL(for: optional, modelsRoot: modelsRoot)
        try FileManager.default.createDirectory(at: partial.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([1, 2, 3]).write(to: partial)
        XCTAssertEqual(subject.status(of: paraformer), .partial(received: 3))
        XCTAssertEqual(subject.totalBytes(for: paraformer), 10)
        XCTAssertEqual(subject.downloadBytes(for: paraformer), 7)
        XCTAssertEqual(subject.downloadBytes(for: parakeet), 1)
        XCTAssertEqual(subject.remove(parakeet), 1)
        XCTAssertEqual(subject.status(of: parakeet), .notInstalled)
        XCTAssertEqual(subject.status(of: paraformer), .partial(received: 5))
        XCTAssertEqual(subject.totalBytes(for: paraformer), 12)
        XCTAssertEqual(subject.downloadBytes(for: paraformer), 7)
        XCTAssertEqual(subject.remove(paraformer), 5)
        XCTAssertEqual(subject.downloadBytes(for: paraformer), 12)
    }

    func testOptionalPackCanBeFirstAndReusesInstalledDependency() async throws {
        StubDownloadProtocol.reset()
        let body = Data([7])
        let sha = SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined()
        func file(_ id: String, group: String = "voice") -> ModelArtifact {
            var item = artifact(id: id, group: group, dest: id, sha256: sha)
            item.url = "http://127.0.0.1:1/\(id)"
            StubDownloadProtocol.install(.init(url: item.url, body: body))
            return item
        }
        let vad = file("silero-vad-v5")
        let runtime = file("sherpa-onnx-runtime")
        let parakeet = file("parakeet")
        let paraformer = file("paraformer", group: "voice-paraformer")
        let senseVoice = file("sensevoice", group: "voice-sensevoice")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubDownloadProtocol.self]
        let subject = try controller(
            [runtime, parakeet, vad, paraformer, senseVoice],
            manager: DownloadManager(session: URLSession(configuration: configuration)))
        let installed = subject.manager.installedURL(vad, modelsRoot: modelsRoot)
        let stale = subject.manager.stagedURL(for: vad, modelsRoot: modelsRoot)
        try FileManager.default.createDirectory(at: stale.deletingLastPathComponent(), withIntermediateDirectories: true)
        try body.write(to: installed)
        try Data([0]).write(to: stale)
        let pack = try XCTUnwrap(subject.packages.first { $0.kind == .senseVoice })
        XCTAssertEqual(subject.downloadBytes(for: pack), 2)
        let result = await subject.runDownloads(artifacts: pack.artifacts)
        XCTAssertTrue(result.verified)
        XCTAssertEqual(try Data(contentsOf: installed), body)
        XCTAssertEqual(subject.status(of: pack), .installed)
        for item in [parakeet, paraformer, vad] {
            XCTAssertEqual(StubDownloadProtocol.requestCount(for: item.url), 0)
        }
        for item in [senseVoice, runtime] {
            XCTAssertEqual(StubDownloadProtocol.requestCount(for: item.url), 1)
        }
    }

    func testOptionalArchivesRequireNonemptyRegularFilesEvenAfterScan() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let lock = try ModelsLock.load(url: root.appendingPathComponent("config/models.lock"))
        let archives = lock.voiceParaformer + lock.voiceSenseVoice
        let subject = try controller(archives)
        for artifact in archives {
            let directory = subject.manager.installedURL(artifact, modelsRoot: modelsRoot)
            let tokens = directory.appendingPathComponent("tokens.txt")
            let weights = directory.appendingPathComponent("model.int8.onnx")
            try FileManager.default.createDirectory(at: tokens, withIntermediateDirectories: true)
            try Data([1]).write(to: weights)
            XCTAssertFalse(subject.manager.isPresent(artifact, modelsRoot: modelsRoot))
            try FileManager.default.removeItem(at: tokens)
            try Data().write(to: tokens)
            XCTAssertFalse(subject.manager.isPresent(artifact, modelsRoot: modelsRoot))
            try Data([2]).write(to: tokens)
            let complete = await subject.checkInstalled([artifact]) { _, _ in }
            XCTAssertEqual(complete[artifact.id], true)
            try Data().write(to: weights)
            let truncated = await subject.checkInstalled([artifact]) { _, _ in }
            XCTAssertEqual(truncated[artifact.id], false)
        }
    }

    func testDiscardIncompleteArchiveLeavesEnglishVoiceInstalled() throws {
        let english = artifact(id: "parakeet", group: "voice", dest: "voice/english.bin")
        let vad = artifact(id: "silero-vad-v5", group: "voice", dest: "voice/silero_vad_v5.onnx")
        let optional = artifact(
            id: "paraformer-zh-en-int8", group: "voice-paraformer", dest: "voice",
            archive: "sherpa-onnx-paraformer-zh-int8-2025-10-07.tar.bz2")
        let subject = try controller([english, vad, optional])
        let pack = try XCTUnwrap(subject.packages.first { $0.kind == .paraformer })
        let folder = subject.manager.installedURL(optional, modelsRoot: modelsRoot)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for file in [english, vad] {
            try Data([1]).write(to: subject.manager.installedURL(file, modelsRoot: modelsRoot))
        }
        try Data([1]).write(to: folder.appendingPathComponent("tokens.txt"))
        XCTAssertFalse(subject.manager.isInstalled(optional, modelsRoot: modelsRoot))
        XCTAssertNotEqual(subject.status(of: pack), .installed)
        subject.remove(pack)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        XCTAssertEqual(subject.status(of: try XCTUnwrap(subject.packages.first { $0.kind == .voice })), .installed)
    }

    func testOnlyTheChosenVoicePackDownloadsAndSharedFilesSurviveRemoval() async throws {
        StubDownloadProtocol.reset()
        let body = Data(repeating: 7, count: 1000)
        let sha = SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined()
        func item(_ id: String, _ group: String) -> ModelArtifact {
            var file = artifact(id: id, group: group, dest: "voice/\(id)", sha256: sha)
            file.url = "http://127.0.0.1:1/\(id)"
            file.bytes = Int64(body.count)
            StubDownloadProtocol.install(.init(url: file.url, body: body))
            return file
        }
        let runtime = item("sherpa-onnx-runtime", "voice")
        let vad = item("silero-vad-v5", "voice")
        let english = item("parakeet", "voice")
        let bilingual = item("paraformer", "voice-paraformer")
        let multilingual = item("sensevoice", "voice-sensevoice")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubDownloadProtocol.self]
        let subject = try controller(
            [runtime, english, vad, bilingual, multilingual],
            manager: DownloadManager(session: URLSession(configuration: configuration)))
        XCTAssertEqual(subject.artifacts(includeVoice: true), subject.lock.voice)
        XCTAssertEqual(subject.artifacts(includeVoice: false, engine: .paraformer), [])
        XCTAssertEqual(subject.artifacts(includeVoice: true, engine: .appleSpeechAnalyzer), [])
        let parakeet = try XCTUnwrap(subject.packages.first { $0.kind == .voice })
        let paraformer = try XCTUnwrap(subject.packages.first { $0.kind == .paraformer })
        let senseVoice = try XCTUnwrap(subject.packages.first { $0.kind == .senseVoice })
        XCTAssertEqual(subject.artifacts(includeVoice: true, engine: .paraformer), paraformer.artifacts)
        XCTAssertEqual(subject.artifacts(includeVoice: true, engine: .senseVoice), senseVoice.artifacts)

        let first = await subject.runDownloads(artifacts: subject.artifacts(includeVoice: true))
        XCTAssertTrue(first.verified)
        XCTAssertEqual(StubDownloadProtocol.requestCount(for: bilingual.url), 0)
        XCTAssertEqual(StubDownloadProtocol.requestCount(for: multilingual.url), 0)
        XCTAssertEqual(subject.status(of: paraformer), .notInstalled)
        XCTAssertEqual(subject.status(of: senseVoice), .notInstalled)
        XCTAssertEqual(subject.downloadBytes(for: paraformer), bilingual.bytes)

        let staged = subject.manager.stagedURL(for: bilingual, modelsRoot: modelsRoot)
        try body.prefix(100).write(to: staged)
        async let download = subject.runDownloads(artifacts: paraformer.artifacts)
        for _ in 0..<500 where !subject.state.isDownloading { await Task.yield() }
        XCTAssertTrue(subject.state.isDownloading)
        XCTAssertEqual(subject.status(of: parakeet), .installed)
        XCTAssertEqual(subject.status(of: senseVoice), .notInstalled)
        subject.startDownload(senseVoice)
        XCTAssertEqual(subject.status(of: senseVoice), .queued)
        let resumed = await download
        XCTAssertTrue(resumed.verified)
        XCTAssertEqual(StubDownloadProtocol.recordedRangeHeaders(for: bilingual.url), ["bytes=100-"])
        for _ in 0..<500 where subject.status(of: senseVoice) != .installed {
            try await Task.sleep(for: .milliseconds(10))
        }
        for file in [runtime, vad, english, bilingual, multilingual] {
            XCTAssertEqual(StubDownloadProtocol.requestCount(for: file.url), 1)
        }
        XCTAssertEqual(subject.packages.reduce(0) { $0 + subject.totalBytes(for: $1) }, 5_000)
        XCTAssertEqual(subject.downloadBytes(for: paraformer), bilingual.bytes)
        XCTAssertEqual(subject.remove(parakeet), english.bytes)
        XCTAssertEqual(subject.status(of: paraformer), .installed)
        XCTAssertEqual(subject.remove(paraformer), bilingual.bytes)
        XCTAssertEqual(subject.status(of: senseVoice), .installed)
        XCTAssertEqual(subject.status(of: parakeet), .notInstalled)
        XCTAssertEqual(subject.downloadBytes(for: senseVoice), multilingual.bytes + vad.bytes + runtime.bytes)
        XCTAssertEqual(subject.remove(senseVoice), multilingual.bytes + vad.bytes + runtime.bytes)
        XCTAssertEqual(subject.status(of: senseVoice), .notInstalled)
    }

    func testFilesRemovedByHandAreOfferedAgain() throws {
        let subject = try controller([artifact(dest: "thing.bin")])
        subject.state.setDownloadStatus(.verified, for: "thing")
        subject.reconcileStatuses()
        XCTAssertEqual(subject.state.downloadStatuses["thing"], .pending)
    }

    func testPackageStatusFollowsTheFilesAndTheFailure() async throws {
        let subject = try controller([
            ModelArtifact(
                id: "v", group: "voice", name: "v", dest: "v.bin", archive: nil,
                url: "http://127.0.0.1:1/none.bin", sha256: "aa", bytes: 1000,
                license: "MIT", licenseURL: "https://example.com", gated: false
            ),
        ])
        let voice = try XCTUnwrap(subject.packages.first)
        XCTAssertEqual(subject.status(of: voice), .notInstalled)
        let staged = subject.manager.stagedURL(for: voice.artifacts[0], modelsRoot: modelsRoot)
        try FileManager.default.createDirectory(
            at: staged.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 7, count: 400).write(to: staged)
        XCTAssertEqual(subject.status(of: voice), .partial(received: 400))

        _ = await subject.runDownloads(artifacts: voice.artifacts)
        guard case .failed = subject.status(of: voice) else {
            return XCTFail("got \(subject.status(of: voice))")
        }
        subject.remove(voice)
        XCTAssertEqual(subject.status(of: voice), .notInstalled)
    }

    func testSecondDownloadAndRemovalWaitForTheFirst() async throws {
        let url = "http://127.0.0.1:1/one.bin"
        let body = Data(repeating: 7, count: 1000)
        StubDownloadProtocol.reset()
        StubDownloadProtocol.install(.init(url: url, body: body))
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubDownloadProtocol.self]
        let manager = DownloadManager(session: URLSession(configuration: configuration))
        let sha = SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined()
        let subject = try controller([
            ModelArtifact(
                id: "one", group: "voice", name: "one", dest: "one.bin", archive: nil, url: url,
                sha256: sha, bytes: 1000, license: "MIT", licenseURL: "https://example.com", gated: false
            ),
        ], manager: manager)
        let voice = try XCTUnwrap(subject.packages.first)
        async let first = subject.runDownloads(artifacts: voice.artifacts)
        while !subject.state.isDownloading { await Task.yield() }
        let second = await subject.runDownloads(artifacts: voice.artifacts)
        XCTAssertEqual(second.error as? DownloadStartError, .alreadyRunning)
        let result = await first
        XCTAssertTrue(result.verified)
        XCTAssertFalse(subject.state.isDownloading)
        XCTAssertEqual(StubDownloadProtocol.requestCount(for: url), 1)
        XCTAssertEqual(subject.status(of: voice), .installed)
    }

    func testDownloadDuringAnotherWaitsAndThenRuns() async throws {
        let body = Data(repeating: 7, count: 1000)
        let sha = SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined()
        StubDownloadProtocol.reset()
        func item(_ id: String, _ group: String) -> ModelArtifact {
            let url = "http://127.0.0.1:1/\(id).bin"
            StubDownloadProtocol.install(.init(url: url, body: body))
            return ModelArtifact(
                id: id, group: group, name: id, dest: "\(id).bin", archive: nil, url: url,
                sha256: sha, bytes: 1000, license: "MIT", licenseURL: "https://example.com", gated: false
            )
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubDownloadProtocol.self]
        let subject = try controller(
            [item("lang", "model"), item("speech", "voice")],
            manager: DownloadManager(session: URLSession(configuration: configuration)))
        subject.state.setAcceptedTerms(true)
        let language = subject.packages[0], voice = subject.packages[1]
        async let first = subject.runDownloads(artifacts: language.artifacts)
        while !subject.state.isDownloading { await Task.yield() }
        subject.startDownload(voice)
        XCTAssertEqual(subject.status(of: voice), .queued)
        subject.cancelQueued(voice)
        XCTAssertEqual(subject.status(of: voice), .notInstalled)
        subject.startDownload(voice)
        _ = await first
        for _ in 0..<500 where subject.status(of: voice) != .installed {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(subject.status(of: language), .installed)
        XCTAssertEqual(subject.status(of: voice), .installed)
        XCTAssertTrue(subject.state.queued.isEmpty)
    }
}
