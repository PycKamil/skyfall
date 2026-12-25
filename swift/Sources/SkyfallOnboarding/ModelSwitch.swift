import Foundation
import SkyfallCore

/// The new model is wrong in a way its checksum does not show.
struct ModelTrialFailed: Error {}

// ---------------------------------------------------------------------------
// ModelSwitch — a downloaded model takes the place of the installed one
//
//   Skyfall/model-switch/trial/      the new model while it is tried, with what the runtime
//                                    compiles from it
//   Skyfall/model-switch/replaced/   the old one while the two change places
//   Skyfall/model-switch/discarded/  on its way out
//
// `replaced` is there only during the change. Whoever finds it, after a crash
// or an error, puts the old model back. Renaming it ends the change.
// ---------------------------------------------------------------------------

struct ModelSwitch {
    static let parts = [LITERT_MODEL_FILENAME, "litert-cache", InstalledModel.note(in: URL(fileURLWithPath: "/")).lastPathComponent]

    let modelsRoot: URL
    private var files: FileManager { .default }
    private var work: URL { modelsRoot.deletingLastPathComponent().appendingPathComponent("model-switch") }
    private func folder(_ name: String) -> URL { work.appendingPathComponent(name) }
    private var trial: URL { folder("trial") }
    private var replaced: URL { folder("replaced") }
    private var discarded: URL { folder("discarded") }

    /// `test` gets the new model where it lies, and throws when it is no good.
    /// Any error leaves the old model in place and the download deleted.
    func run(staged: URL, as model: InstalledModel, replacing old: InstalledModel, test: (URL) throws -> Void) throws {
        try recover()
        // Models from before there were notes: without one, `recover` could
        // not tell the new model's note from the old one's.
        if InstalledModel.load(from: modelsRoot) == nil { try old.save(in: modelsRoot) }
        try files.createDirectory(at: trial, withIntermediateDirectories: true)
        do {
            try files.moveItem(at: staged, to: trial.appendingPathComponent(LITERT_MODEL_FILENAME))
            try test(trial.appendingPathComponent(LITERT_MODEL_FILENAME))
            try model.save(in: trial)
            try files.createDirectory(at: replaced, withIntermediateDirectories: false)
            try move(from: modelsRoot, to: replaced)
            try move(from: trial, to: modelsRoot)
            try files.moveItem(at: replaced, to: discarded)
        } catch {
            try? recover()
            throw error
        }
        try? files.removeItem(at: work)
    }

    /// Finish or undo what a crash left. Cheap when there is nothing.
    func recover() throws {
        guard files.fileExists(atPath: work.path) else { return }
        if files.fileExists(atPath: replaced.path) {
            // What is not in there was not moved out yet: it is in its place.
            for part in Self.parts where files.fileExists(atPath: replaced.appendingPathComponent(part).path) {
                let place = modelsRoot.appendingPathComponent(part)
                if files.fileExists(atPath: place.path) { try files.removeItem(at: place) }
                try files.moveItem(at: replaced.appendingPathComponent(part), to: place)
            }
            try files.removeItem(at: replaced)
        }
        try files.removeItem(at: work)
    }

    private func move(from: URL, to: URL) throws {
        for part in Self.parts where files.fileExists(atPath: from.appendingPathComponent(part).path) {
            try files.moveItem(at: from.appendingPathComponent(part), to: to.appendingPathComponent(part))
        }
    }
}
