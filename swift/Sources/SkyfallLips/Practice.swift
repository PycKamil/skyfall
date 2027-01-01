import Foundation

// ---------------------------------------------------------------------------
// Practice — one sentence at a time: hold, mouth it without sound, let go, and
// the clip is saved to learn from. No AppKit here, and the camera is injected,
// so the tests drive all of it. `turn` counts the holds, as in LipHold.
// ---------------------------------------------------------------------------

public struct PracticeSentence: Equatable, Sendable {
    public let id: String
    let set: String
    public let text: String
}

struct PracticeClip: Sendable {
    let id: String, set: String, text: String
    let frames: Int
    let mouth: [UInt8]
}

/// The clips on this Mac. Each one is two files that only their owner can read:
///   <id>.mouth.u8   the mouth, 96x96 pixels, 25 times a second; nothing else of the picture is kept
///   <id>.json       what was mouthed, and when
/// <id> is the set and the sentence's number in that set, like "train-07".
struct PracticeStore: Sendable {
    struct Record: Codable, Equatable, Sendable {
        let id: String, set: String, text: String
        let frames: Int, faces: Int
        let recorded: String
    }

    let folder: URL
    let sentences: [PracticeSentence]

    init(folder: URL, sentences: [PracticeSentence]? = nil) {
        self.folder = folder
        self.sentences = sentences ?? Self.bundledSentences()
    }

    /// Lines of `set<TAB>text`; `#` starts a comment.
    static func parse(_ text: String) -> [PracticeSentence] {
        var counts: [String: Int] = [:]
        return text.split(whereSeparator: \.isNewline).compactMap { line in
            let parts = line.split(separator: "\t", maxSplits: 1)
            guard !line.hasPrefix("#"), parts.count == 2 else { return nil }
            let set = String(parts[0])
            counts[set, default: 0] += 1
            return PracticeSentence(id: String(format: "%@-%02d", set, counts[set]!), set: set, text: String(parts[1]))
        }
    }

    static func bundledSentences() -> [PracticeSentence] {
        guard let text = try? String(contentsOf: LipFiles.resource("practice.tsv"), encoding: .utf8) else { return [] }
        return parse(text)
    }

    func mouthURL(_ id: String) -> URL { folder.appendingPathComponent("\(id).mouth.u8") }
    func recordURL(_ id: String) -> URL { folder.appendingPathComponent("\(id).json") }

    func save(_ clip: LipClip, for sentence: PracticeSentence) throws {
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        let record = Record(
            id: sentence.id, set: sentence.set, text: sentence.text, frames: clip.count, faces: clip.facesFound,
            recorded: Date().formatted(.iso8601)
        )
        // The record goes last: a clip that was only half written does not match it and does not count.
        try Self.write(Data(clip.frames), to: mouthURL(sentence.id))
        try Self.write(try JSONEncoder().encode(record), to: recordURL(sentence.id))
    }

    private static func write(_ data: Data, to url: URL) throws {
        let part = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).part")
        guard FileManager.default.createFile(atPath: part.path, contents: data, attributes: [.posixPermissions: 0o600]),
              rename(part.path, url.path) == 0 else {
            try? FileManager.default.removeItem(at: part)
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path])
        }
    }

    func record(_ id: String) -> Record? {
        guard let data = try? Data(contentsOf: recordURL(id)), let record = try? JSONDecoder().decode(Record.self, from: data),
              record.id == id, record.frames > 0,
              let size = try? FileManager.default.attributesOfItem(atPath: mouthURL(id).path)[.size] as? Int,
              size == record.frames * 96 * 96 else { return nil }
        return record
    }

    /// Every sentence with a complete recording.
    func doneIDs() -> Set<String> { Set(sentences.map(\.id).filter { record($0) != nil }) }

    func clips() throws -> [PracticeClip] {
        try sentences.compactMap { sentence in
            guard let record = record(sentence.id) else { return nil }
            return PracticeClip(id: record.id, set: record.set, text: record.text, frames: record.frames,
                                mouth: [UInt8](try Data(contentsOf: mouthURL(record.id))))
        }
    }
}

@MainActor
public final class PracticeController: ObservableObject {
    public enum Phase: Equatable, Sendable { case idle, starting, recording, saving }
    public enum Status: Equatable, Sendable {
        case saved, dark, still
        case letGoTooEarly, faceLost
        case problem(LipProblem)
    }

    /// The share of the pictures with a face in them.
    static let minFaces = 0.8
    /// Mean brightness of the mouth, 0 to 255, and how much it changes from picture to picture.
    static let dark = 40.0, still = 1.0

    @Published public private(set) var phase: Phase = .idle
    @Published public private(set) var index = 0
    @Published public private(set) var status: Status?
    @Published public private(set) var done: Set<String>
    /// Its page is on screen, so the space bar is for it.
    public var isShown = false

    /// The test sentences are spread evenly between the ones to learn from, so
    /// that both are mouthed equally fresh and equally tired.
    public let sentences: [PracticeSentence]

    let store: PracticeStore
    private let camera: any LipCamera
    private let most: Duration
    private var turn = 0
    private var limit: Task<Void, Never>?

    init(store: PracticeStore, camera: any LipCamera = LipRecorder(), most: Duration = .seconds(10)) {
        (self.store, self.camera, self.most) = (store, camera, most)
        sentences = Self.order(store.sentences)
        done = store.doneIDs()
        index = firstOpen()
    }

    static func order(_ all: [PracticeSentence]) -> [PracticeSentence] {
        let train = all.filter { $0.set == "train" }, test = all.filter { $0.set == "test" }
        var mixed: [PracticeSentence] = [], used = 0
        for (i, sentence) in train.enumerated() {
            mixed.append(sentence)
            let due = (i + 1) * test.count / train.count
            mixed += test[used..<due]
            used = due
        }
        return mixed + test[used...]
    }

    /// Nil past the last one.
    public var current: PracticeSentence? { sentences.indices.contains(index) ? sentences[index] : nil }
    /// All of them: the test sentences decide whether what was learnt is kept.
    public var isComplete: Bool { !sentences.isEmpty && done.count == sentences.count }

    /// The first sentence without a recording; past the end when all are done.
    private func firstOpen() -> Int { sentences.firstIndex { !done.contains($0.id) } ?? sentences.count }

    public func back() { move(-1) }
    public func next() { move(1) }

    private func move(_ by: Int) {
        guard phase == .idle else { return }
        index = min(max(index + by, 0), sentences.count)
        status = nil
    }

    /// The files are gone, or others are there now.
    func look() {
        cancel()
        done = store.doneIDs()
        index = firstOpen()
        status = nil
    }

    // MARK: Recording

    public func press() {
        guard phase == .idle, current != nil else { return }
        turn += 1
        phase = .starting
        status = nil
        let mine = turn, most = self.most
        limit = Task { [weak self] in
            do { try await Task.sleep(for: most) } catch { return }
            self?.release()
        }
        Task { await start(mine) }
    }

    public func release() {
        switch phase {
        case .idle, .saving: return
        case .starting: end(.letGoTooEarly)
        case .recording:
            guard let sentence = current else { return cancel() }
            limit?.cancel()
            phase = .saving
            let mine = turn
            Task { await finish(mine, sentence) }
        }
    }

    /// Ends whatever is going on, and the camera is off: the window closes, or a hold is given up.
    public func cancel() {
        guard phase != .idle else { return }
        end(nil)
    }

    private func end(_ status: Status?) {
        limit?.cancel()
        turn += 1
        phase = .idle
        self.status = status
        camera.cancel()
    }

    private func start(_ mine: Int) async {
        guard turn == mine else { return }
        do {
            try await camera.start()
        } catch {
            if turn == mine { end(.problem(LipProblem(error))) }
            return
        }
        guard turn == mine else {
            // Let go while the camera was starting: it must not stay on.
            if phase == .idle { camera.cancel() }
            return
        }
        phase = .recording
    }

    private func finish(_ mine: Int, _ sentence: PracticeSentence) async {
        do {
            let clip = try await camera.stop()
            guard turn == mine else { return }
            guard let clip, clip.facesFound > 0 else { return end(.problem(.noFace)) }
            guard clip.count >= LipHold.minFrames else { return end(.problem(.tooShort)) }
            guard Double(clip.facesFound) >= Self.minFaces * Double(clip.count) else { return end(.faceLost) }
            let store = self.store
            let (brightness, motion) = try await Task.detached(priority: .userInitiated) {
                try store.save(clip, for: sentence)
                return (mouthBrightness(of: clip), mouthMotion(of: clip))
            }.value
            done.insert(sentence.id)
            guard turn == mine else { return }
            phase = .idle
            // A doubtful one is saved, and stays in front to be done again.
            status = brightness < Self.dark ? .dark : motion < Self.still ? .still : .saved
            if status == .saved { index += 1 }
        } catch {
            if turn == mine { end(.problem(LipProblem(error))) }
        }
    }
}
