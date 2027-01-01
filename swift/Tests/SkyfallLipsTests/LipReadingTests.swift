import Foundation
import Testing
@testable import SkyfallLips

@MainActor
@Suite(.serialized) final class LipReadingTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lips-\(UUID().uuidString)")
    // A path as the name keeps the file out of ~/Library/Preferences.
    private let suite = NSTemporaryDirectory() + "lips-\(UUID().uuidString)"
    private let data = checkpoint()

    deinit {
        UserDefaults().removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(atPath: suite + ".plist")
        try? FileManager.default.removeItem(at: folder)
    }

    private func lips(limit: Int = .max, checksum: String? = nil) throws -> LipReading {
        LipReading(
            files: LipFiles(folder: folder), defaults: try #require(UserDefaults(suiteName: suite)),
            fetch: WeightsFetch(source: FakeWeights(data: data, limit: limit), size: data.count), checksum: checksum
        )
    }

    @Test func isOffAndCannotBeOnWithoutItsModel() throws {
        let lips = try lips()
        #expect(!lips.isOn && !lips.hasModel && !lips.hasPart && !lips.canLearn)
        lips.set(true)
        #expect(!lips.isOn)
    }

    @Test func theDownloadTurnsItOnAndDeletingLeavesNothing() async throws {
        let lips = try lips()
        var changes = 0
        lips.changed = { changes += 1 }
        lips.fetchModel()
        try await until(lips.hasModel)
        #expect(lips.isOn && changes == 1 && lips.download == .idle)
        let rights = try FileManager.default.attributesOfItem(atPath: folder.path)[.posixPermissions] as? Int
        #expect(rights == 0o700)
        #expect(try self.lips().isOn)
        try lips.practice.store.save(.fake(), for: lips.practice.sentences[0])
        await lips.delete()
        #expect(!lips.isOn && !lips.hasModel && changes == 2 && lips.practice.done.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func aBrokenDownloadIsSaidAndGoesOn() async throws {
        let broken = try lips(limit: 2)
        broken.fetchModel()
        try await until(broken.download != .running(0) && broken.hasPart)
        guard case .failed = broken.download else {
            Issue.record("\(broken.download)")
            return
        }
        let again = try lips()
        #expect(again.hasPart && !again.hasModel && !again.isOn)
        again.fetchModel()
        try await until(again.hasModel)
        #expect(!again.hasPart)
    }

    @Test func aModelRemovedByHandTurnsItOff() async throws {
        let first = try lips()
        first.fetchModel()
        try await until(first.hasModel)
        try FileManager.default.removeItem(at: LipFiles(folder: folder).model)
        #expect(try !lips().isOn)
    }
}

/// With the real model and recordings of one person, which are not in the repository:
/// SKYFALL_LIPS=<folder with flare-large.safetensors, learnt.safetensors and practice/>.
/// They print the share of words right without and with what was learnt. Learning takes a minute with -c release and very
/// long without.
@Suite struct RealClipsTests {
    private static let folder = ProcessInfo.processInfo.environment["SKYFALL_LIPS"].map { URL(fileURLWithPath: $0) }

    /// The same model in a folder of its own, where nothing was learnt.
    private func unlearnt() throws -> LipFiles {
        let plain = LipFiles(folder: FileManager.default.temporaryDirectory.appendingPathComponent("lips-\(UUID().uuidString)"))
        try plain.prepare()
        try FileManager.default.createSymbolicLink(at: plain.model, withDestinationURL: LipFiles(folder: Self.folder).model)
        return plain
    }

    @Test(.enabled(if: folder != nil)) func learnsFromRealClips() async throws {
        let plain = try unlearnt()
        defer { try? FileManager.default.removeItem(at: plain.folder) }
        let lesson = try await LipReader(files: plain).learn(from: PracticeStore(folder: LipFiles(folder: Self.folder).practice).clips())
        print("lip reading learnt: \(lesson)")
        #expect(lesson.kept && lesson.after > lesson.before && FileManager.default.fileExists(atPath: plain.learnt.path))
    }

    @Test(.enabled(if: folder != nil)) func readsRealClips() async throws {
        let files = LipFiles(folder: Self.folder)
        let clips = try PracticeStore(folder: files.practice).clips().filter { $0.set == "test" }
        let apps = ["Safari", "Notes", "Mail", "Calendar", "Photos", "Messages", "Music", "Maps"]
        try #require(!clips.isEmpty)
        let plain = try unlearnt()
        defer { try? FileManager.default.removeItem(at: plain.folder) }
        var scores: [Score] = []
        for reader in [LipReader(files: plain), LipReader(files: files)] {
            var pairs: [(String, String)] = [], chosen: [(String, String)] = []
            for clip in clips {
                let guesses = try await reader.read(LipClip(frames: clip.mouth, count: clip.frames, facesFound: clip.frames))
                pairs.append((clip.text, guesses.first?.text ?? ""))
                chosen.append((clip.text, await LipCheck.best(of: guesses, apps: apps, sense: nil).text.lowercased()))
            }
            scores.append(score(pairs))
            print("with the rules: \(score(chosen).right) %, \(score(chosen).exact) exact")
            await reader.unload()
        }
        print("lip reading: \(scores.map { "\($0.right) % of the words, \($0.exact) of \($0.sentences) exact" })")
        #expect(scores[1].errors < scores[0].errors)
    }
}
