import Foundation
import SkyfallCore
import SkyfallVoice
import Testing
@testable import SkyfallSession

struct FluidRecognitionTests {
    @Test func languageHints() throws {
        #expect(FluidDecoder.hint(for: "en-US")?.rawValue == "en")
        #expect(FluidDecoder.hint(for: "pl-PL")?.rawValue == "pl")
        #expect(FluidDecoder.hint(for: "zh-Hans") == nil)
        let settings = VoiceSettings(defaults: try #require(UserDefaults(suiteName: UUID().uuidString)))
        settings.speechLanguage = "fr-FR"
        settings.fluidLanguage = ""
        #expect(settings.fluidLanguage.isEmpty)
        #expect(settings.speechLanguage == "fr-FR")
    }

    @Test func segmentedEngineRouting() {
        #expect(VoiceEngineKind.peelListen.sherpaModel == .peelListen)
        #expect(VoiceEngineKind.qwen3ASR.sherpaModel == .qwen3ASR)
        #expect(VoiceEngineKind.parakeet.sherpaModel == .parakeet)
        for kind in VoiceEngineKind.allCases where kind.isFluid || kind == .appleSpeechAnalyzer {
            #expect(kind.sherpaModel == nil)
        }
    }

    @Test func selections() throws {
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        let settings = VoiceSettings(defaults: defaults)
        #expect(settings.engine == .parakeet)
        for kind in [VoiceEngineKind.ultra, .redux, .phonon2] {
            settings.engine = kind
            #expect(settings.engine == kind)
            #expect(kind.isFluid)
        }
        #expect(!VoiceEngineKind.appleSpeechAnalyzer.isFluid)
        #expect(!VoiceEngineKind.parakeet.isFluid)
    }

    @Test func pickerOffersOnlyUsableOptionalEngines() {
        #expect(VoiceEngineKind.offered(usable: [], selected: .parakeet) == [.parakeet, .qwen3ASR, .peelListen, .appleSpeechAnalyzer])
        #expect(VoiceEngineKind.offered(usable: [.redux], selected: .parakeet)
            == [.parakeet, .qwen3ASR, .peelListen, .redux, .appleSpeechAnalyzer])
        // The picker has to show what is selected, also when it is gone.
        #expect(VoiceEngineKind.offered(usable: [], selected: .ultra)
            == [.parakeet, .qwen3ASR, .peelListen, .ultra, .appleSpeechAnalyzer])
        // No runtime or voice detector: no FluidAudio engine works, whatever the cache holds.
        let empty = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        #expect(VoiceEngineKind.usableFluidEngines(modelsRoot: empty).isEmpty)
    }

    @Test(arguments: [0, 1, 4799, 4800, 4801])
    func shortAudioIsPaddedToTheMinimum(count: Int) {
        let samples = [Float](repeating: 0.5, count: count)
        let redux = FluidDecoder.padded(samples, redux: true)
        #expect(redux.count == count + 16_000)
        #expect(redux.prefix(8_000).allSatisfy { $0 == 0 })
        #expect(redux.suffix(8_000).allSatisfy { $0 == 0 })
        #expect(Array(redux.dropFirst(8_000).prefix(count)) == samples)
        let padded = FluidDecoder.padded(samples)
        #expect(padded.count == max(4800, count))
        #expect(Array(padded.prefix(count)) == samples)
        #expect(padded.dropFirst(count).allSatisfy { $0 == 0 })
    }

    /// Another app may have written another marker, or none. The files decide.
    @Test(arguments: [nil, "pinned", "another-revision", ""] as [String?])
    func matchingCacheIsAcceptedWhateverItsMarker(marker: String?) async throws {
        let fm = FileManager.default
        let parent = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: parent) }
        let name = try #require(VoiceEngineKind.ultra.fluidModel).directory.lastPathComponent
        let root = parent.appendingPathComponent(name)
        for path in ["Preprocessor", "Encoder", "Decoder", "JointDecisionv3"].map({ "\($0).mlmodelc/coremldata.bin" })
            + ["parakeet_vocab.json"] {
            let file = root.appendingPathComponent(path)
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(path.utf8).write(to: file)
        }
        let markerFile = root.appendingPathComponent(".fluidaudio-revision")
        if let marker { try Data(marker.utf8).write(to: markerFile) }
        let model = FluidModel(
            version: .ultra, repo: "test/none", revision: "pinned", digest: try FluidModel.fingerprint(root)
        )
        let before = try fm.subpathsOfDirectory(atPath: root.path).sorted()
        #expect(model.isUsable(at: root))
        try await model.install(at: root)
        // The cache belongs to other apps too: nothing in it changes.
        #expect(try fm.subpathsOfDirectory(atPath: root.path).sorted() == before)
        #expect((try? String(contentsOf: markerFile, encoding: .utf8)) == marker)

        // Present but altered: refused with the folder, and not touched.
        let weights = root.appendingPathComponent("Encoder.mlmodelc/coremldata.bin")
        try Data("other".utf8).write(to: weights)
        #expect(model.isPresent(at: root) && !model.isUsable(at: root))
        do {
            try await model.install(at: root)
            Issue.record("a mismatched cache was accepted")
        } catch {
            #expect("\(error)".contains(root.path))
        }
        #expect(try Data(contentsOf: weights) == Data("other".utf8))
    }

    @Test func fingerprintRejectsLinkedRoot() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let link = dir.appendingPathComponent("link")
        try fm.createSymbolicLink(at: link, withDestinationURL: dir)
        #expect(throws: (any Error).self) { try FluidModel.fingerprint(link) }
    }

    @Test func fingerprintCoversNamesAndContents() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let file = root.appendingPathComponent("model")
        try Data([1]).write(to: file)
        let initial = try FluidModel.fingerprint(root)
        try Data([2]).write(to: root.appendingPathComponent(".fluidaudio-revision"))
        #expect(try FluidModel.fingerprint(root) == initial)
        try Data([2]).write(to: file)
        #expect(try FluidModel.fingerprint(root) != initial)
        try Data([1]).write(to: file)
        try fm.moveItem(at: file, to: root.appendingPathComponent("other"))
        #expect(try FluidModel.fingerprint(root) != initial)
        #expect(throws: (any Error).self) { try VoiceEngineKind.ultra.fluidModel?.verify(root) }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["SKYFALL_TEST_FLUID_DOWNLOAD"] == "1"),
          arguments: [VoiceEngineKind.ultra, .redux, .phonon2])
    func freshInstall(_ engine: VoiceEngineKind) async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let model = try #require(engine.fluidModel)
        let target = root.appendingPathComponent(model.directory.lastPathComponent)
        try await model.install(at: target)
        try model.verify(target)
        try await model.install(at: target)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["SKYFALL_FLUID_WAV"] != nil))
    func holdToTalkReplay() async throws {
        let env = ProcessInfo.processInfo.environment
        let path = try #require(env["SKYFALL_FLUID_WAV"])
        let kind = try #require(VoiceEngineKind(rawValue: env["SKYFALL_FLUID_ENGINE"] ?? "ultra"))
        let session = RealSession(micEnabled: false, voiceEngine: kind)
        session.voiceSettings = VoiceSettings(defaults: try #require(UserDefaults(suiteName: UUID().uuidString)))
        session.setVoiceActivation(.holdToTalk)
        let url = URL(fileURLWithPath: path)
        let muted = try await session.voiceCheck(wav: url)
        #expect(muted.isEmpty)
        session.setHoldToTalkPressed(true)
        let held = try await session.voiceCheck(wav: url)
        session.setHoldToTalkPressed(false)
        #expect(!held.isEmpty)
    }

    @MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["SKYFALL_FLUID_WAV"] != nil))
    func replay() async throws {
        let env = ProcessInfo.processInfo.environment
        let path = try #require(env["SKYFALL_FLUID_WAV"])
        let kind = try #require(VoiceEngineKind(rawValue: env["SKYFALL_FLUID_ENGINE"] ?? "ultra"))
        let audio = try WavFile.readMono16k(URL(fileURLWithPath: path)).samples
        let session = UnifiedVoiceSession(kind: kind)
        defer { session.stop() }
        var finals: [String] = []
        session.setHandler { event in
            if case .final(let text, let ms, _, _) = event, !text.isEmpty {
                finals.append(text)
                print("\(kind.displayName) final decode: \(Int(ms)) ms")
            }
        }
        try await session.start(modelsRoot: SkyfallCore.modelRoot())
        for i in stride(from: 0, to: audio.count, by: 512) {
            session.feeder.feed(Array(audio[i..<min(i + 512, audio.count)]))
        }
        await session.flush()
        #expect(!finals.isEmpty)
        if let expected = env["SKYFALL_FLUID_EXPECT"] {
            let words = finals.joined(separator: " ").lowercased().split { !$0.isLetter }.joined(separator: " ")
            #expect(words.contains(expected))
        }
    }
}
