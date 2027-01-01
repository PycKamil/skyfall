import Foundation
import Testing
@testable import SkyfallLips

private let list = PracticeStore.parse("""
# a comment
train\tone
train\ttwo
train\tthree
train\tfour
test\tfive
test\tsix
""")

@MainActor
@Suite(.serialized) final class PracticeTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lips-\(UUID().uuidString)")
    private let camera = FakeCamera()
    private var store: PracticeStore { PracticeStore(folder: folder, sentences: list) }

    deinit { try? FileManager.default.removeItem(at: folder) }

    private func rights(_ url: URL) throws -> Int {
        try #require(FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int)
    }

    private func record(_ practice: PracticeController) async throws {
        practice.press()
        try await until(practice.phase == .recording)
        practice.release()
        try await until(practice.phase == .idle)
        #expect(!camera.isOn)
    }

    @Test func theSentencesInTheApp() {
        let all = PracticeStore.bundledSentences()
        #expect(all.filter { $0.set == "train" }.count == 48 && all.filter { $0.set == "test" }.count == 12)
        #expect(Set(all.map(\.text)).count == 60)
        #expect(all.first?.id == "train-01")
    }

    @Test func savesForTheOwnerOnlyAndReplaces() throws {
        try store.save(.fake(frames: 20), for: list[0])
        try store.save(.fake(frames: 15), for: list[0])
        #expect(try rights(folder) == 0o700)
        for url in [store.mouthURL("train-01"), store.recordURL("train-01")] { #expect(try rights(url) == 0o600) }
        #expect(store.record("train-01")?.frames == 15)
        #expect(try store.clips().map(\.mouth.count) == [15 * 96 * 96])
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 2)
    }

    @Test func aHalfWrittenClipDoesNotCount() throws {
        try store.save(.fake(), for: list[0])
        try Data(count: 10).write(to: store.mouthURL("train-01"))
        #expect(try store.doneIDs().isEmpty && store.clips().isEmpty)
    }

    @Test func testSentencesAreSpreadThroughTheRound() {
        #expect(PracticeController.order(list).map(\.id) == ["train-01", "train-02", "test-01", "train-03", "train-04", "test-02"])
    }

    @Test func aGoodClipIsSavedAndTheNextSentenceComes() async throws {
        let practice = PracticeController(store: store, camera: camera)
        try await record(practice)
        #expect(practice.current?.id == "train-02" && practice.status == .saved)
        #expect(store.record("train-01")?.text == "one")
        // Opened again, it goes on where it was.
        #expect(PracticeController(store: store, camera: camera).current?.id == "train-02")
    }

    @Test func badClipsAreNotSaved() async throws {
        let practice = PracticeController(store: store, camera: camera)
        for (bad, status) in [
            (nil, .problem(.noFace)), (.fake(frames: 11), .problem(.tooShort)), (.fake(faces: 15), .faceLost), (.fake(faces: 0), .problem(.noFace)),
        ] as [(LipClip?, PracticeController.Status)] {
            camera.clip = bad
            try await record(practice)
            #expect(practice.status == status && practice.current?.id == "train-01")
        }
        #expect(store.doneIDs().isEmpty)
    }

    @Test func doubtfulClipsAreSavedAndCanBeRedone() async throws {
        let practice = PracticeController(store: store, camera: camera)
        for (doubtful, status) in [(.fake(brightness: 20), .dark), (.fake(motion: 0), .still)] as [(LipClip, PracticeController.Status)] {
            camera.clip = doubtful
            try await record(practice)
            #expect(practice.status == status && practice.current?.id == "train-01")
        }
        #expect(practice.done == ["train-01"])
        practice.next()
        #expect(practice.current?.id == "train-02")
    }

    @Test func theLastSentenceEndsTheRound() async throws {
        let practice = PracticeController(store: store, camera: camera)
        for _ in practice.sentences { try await record(practice) }
        #expect(practice.current == nil && practice.isComplete)
        practice.press()
        #expect(practice.phase == .idle && camera.starts == practice.sentences.count)
    }

    @Test func lettingGoOrClosingWhileTheCameraStartsTurnsItOff() async throws {
        camera.delay = .milliseconds(60)
        for close in [false, true] {
            let practice = PracticeController(store: store, camera: camera)
            practice.press()
            try await Task.sleep(for: .milliseconds(15))
            if close { practice.cancel() } else { practice.release() }
            #expect(practice.phase == .idle)
            try await Task.sleep(for: .milliseconds(150))
            #expect(practice.phase == .idle && !camera.isOn)
        }
    }

    @Test func closingWhileRecordingSavesNothing() async throws {
        let practice = PracticeController(store: store, camera: camera)
        practice.press()
        try await until(practice.phase == .recording)
        practice.cancel()
        #expect(!camera.isOn && practice.phase == .idle && store.doneIDs().isEmpty)
    }

    @Test func aHoldEndsByItself() async throws {
        let practice = PracticeController(store: store, camera: camera, most: .milliseconds(80))
        practice.press()
        try await until(practice.done == ["train-01"])
        #expect(!camera.isOn)
    }

    @Test func aCameraThatDoesNotStartIsSaid() async throws {
        let practice = PracticeController(store: store, camera: camera)
        camera.error = LipCamError.cameraDenied
        practice.press()
        try await until(practice.phase == .idle)
        #expect(practice.status == .problem(.cameraDenied))
    }
}
