import Foundation

// ---------------------------------------------------------------------------
// LipReading — asking without a sound, as setup and Settings show it: off
// until the person downloads its model, and better once it learnt their lips.
// Practising and learning can be skipped and done later.
// ---------------------------------------------------------------------------

@MainActor
public final class LipReading: ObservableObject {
    public enum Work: Equatable, Sendable { case idle, running(Double), failed(LipProblem) }

    public static let defaultsKey = "skyfall.lipReading"
    /// What the download fetches and what is kept of it.
    public nonisolated static let downloadBytes: Int64 = 1_600_000_000, keptBytes: Int64 = 800_000_000

    /// Nothing chosen yet counts as off.
    @Published public private(set) var isOn: Bool
    @Published public private(set) var hasModel: Bool
    @Published public private(set) var hasLearnt: Bool
    /// Paused, or the app quit during the download.
    @Published public private(set) var hasPart: Bool
    @Published public package(set) var download: Work = .idle
    @Published public package(set) var learning: Work = .idle
    @Published public package(set) var lesson: Lesson?

    /// The shortcut comes and goes with it.
    public var changed: (() -> Void)?

    public private(set) lazy var practice = PracticeController(store: PracticeStore(folder: files.practice))
    public let reader: LipReader

    private let files: LipFiles
    private let defaults: UserDefaults
    private let fetch: WeightsFetch
    private let checksum: String?
    private var task: Task<Void, Never>?

    public convenience init(files: LipFiles = LipFiles(), defaults: UserDefaults = .standard) {
        self.init(files: files, defaults: defaults, fetch: WeightsFetch(source: WebFile(FlareSource.url), size: FlareSource.size),
                  checksum: FlareSource.sha256)
    }

    init(files: LipFiles, defaults: UserDefaults, fetch: WeightsFetch, checksum: String?) {
        (self.files, self.defaults, self.fetch, self.checksum) = (files, defaults, fetch, checksum)
        reader = LipReader(files: files)
        let here = FileManager.default
        let hasModel = here.fileExists(atPath: files.model.path)
        self.hasModel = hasModel
        hasLearnt = here.fileExists(atPath: files.learnt.path)
        hasPart = here.fileExists(atPath: WeightsFetch.part(of: files.model).path)
        // The model can be removed by hand.
        isOn = hasModel && defaults.bool(forKey: Self.defaultsKey)
    }

    public func set(_ on: Bool) {
        guard on != isOn, !on || hasModel else { return }
        isOn = on
        defaults.set(on, forKey: Self.defaultsKey)
        changed?()
        if !on { Task { [reader] in await reader.unload() } }
    }

    // MARK: The model

    /// Starts the download or goes on with it, and turns lip reading on at its end.
    public func fetchModel() {
        guard task == nil, !hasModel else { return }
        download = .running(0)
        let fetch = self.fetch, checksum = self.checksum, files = self.files
        task = Task {
            do {
                try files.prepare()
                try Self.checkSpace(files.folder)
                try await fetch.run(to: files.model, sha256: checksum) { part in
                    Task { @MainActor in if case .running = self.download { self.download = .running(part) } }
                }
                hasModel = true
                download = .idle
                set(true)
            } catch {
                download = Task.isCancelled ? .idle : .failed(LipProblem(error))
            }
            hasPart = FileManager.default.fileExists(atPath: WeightsFetch.part(of: files.model).path)
            task = nil
        }
    }

    private nonisolated static func checkSpace(_ folder: URL) throws {
        let free = try folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
        // Zero is what a volume says that does not know.
        if let free, free > 0, free < keptBytes + keptBytes / 10 { throw LipProblem.noSpace }
    }

    // MARK: Learning

    public var canLearn: Bool { hasModel && practice.isComplete && practice.phase == .idle }

    public func learn() {
        guard task == nil, canLearn else { return }
        learning = .running(0)
        lesson = nil
        let reader = self.reader, store = practice.store
        task = Task {
            do {
                lesson = try await reader.learn(from: store.clips()) { part in
                    Task { @MainActor in if case .running = self.learning { self.learning = .running(part) } }
                }
                hasLearnt = FileManager.default.fileExists(atPath: files.learnt.path)
                learning = .idle
            } catch {
                learning = Task.isCancelled ? .idle : .failed(LipProblem(error))
            }
            task = nil
        }
    }

    /// Pauses the download, which goes on from there later, or stops the learning, which starts again.
    public func stop() { task?.cancel() }

    // MARK: Deleting

    /// The model, the recordings and what was learnt: the whole folder is only for these.
    public func delete() async {
        stop()
        await task?.value
        practice.cancel()
        set(false)
        await reader.unload()
        try? FileManager.default.removeItem(at: files.folder)
        let here = FileManager.default
        hasModel = here.fileExists(atPath: files.model.path)
        hasLearnt = here.fileExists(atPath: files.learnt.path)
        hasPart = here.fileExists(atPath: WeightsFetch.part(of: files.model).path)
        download = .idle
        learning = .idle
        lesson = nil
        practice.look()
    }
}
