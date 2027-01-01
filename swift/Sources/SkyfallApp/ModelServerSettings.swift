import SkyfallCore
import SkyfallL10n
import SwiftUI

/// Skyfall's own model or one on a server, for Settings and the badge on the card.
/// A server is used once its model has answered Skyfall's test question, and is
/// remembered while Skyfall's own model is chosen.
@MainActor
final class ModelServerChoice: ObservableObject {
    enum Side { case own, server }
    enum State: Equatable {
        case idle, looking, testing
        case noModels, noAnswer
        /// What the model or the address lacks, in the words of the error.
        case failed(String)
    }

    static let shared = ModelServerChoice()
    static let addressKey = "skyfall.modelServer"
    static let nameKey = "skyfall.modelServerName"
    /// What was used last, kept while Skyfall's own model is chosen.
    static let lastAddressKey = "skyfall.modelServerLast"

    @Published var address: String
    @Published var name: String
    @Published private(set) var names: [String] = []
    @Published private(set) var state = State.idle
    /// What Settings shows; a server is only used once its model passed the test.
    @Published private(set) var side: Side
    /// The server's model that answers now, nil for Skyfall's own.
    @Published private(set) var modelInUse: String?
    /// Skyfall has to load its model again.
    var onChange: () -> Void = {}
    private let defaults: UserDefaults
    private let check: @Sendable (ModelServer) throws -> Void

    init(
        defaults: UserDefaults = .standard,
        check: @escaping @Sendable (ModelServer) throws -> Void = { server in
            _ = try ServerModel(server: server) { throw SkyfallError("The test needs no other model.") }.ensureReady()
        }
    ) {
        self.defaults = defaults
        self.check = check
        let used = defaults.string(forKey: Self.addressKey) ?? ""
        address = used.isEmpty ? defaults.string(forKey: Self.lastAddressKey) ?? "http://127.0.0.1:11434" : used
        name = defaults.string(forKey: Self.nameKey) ?? ""
        side = used.isEmpty ? .own : .server
        modelInUse = used.isEmpty ? nil : name
    }

    var isWorking: Bool { state == .looking || state == .testing }

    /// A server was used before, and the environment does not decide instead.
    var canSwitch: Bool {
        !name.isEmpty && defaults.string(forKey: Self.lastAddressKey) != nil
            && (ProcessInfo.processInfo.environment["SKYFALL_MODEL_SERVER"] ?? "").isEmpty
    }

    /// Changes sides; the server used last is tested and used again.
    func pick(_ side: Side) async {
        guard !isWorking else { return }
        self.side = side
        state = .idle
        switch side {
        case .own:
            guard modelInUse != nil else { return }
            defaults.removeObject(forKey: Self.addressKey)
            modelInUse = nil
            onChange()
        case .server:
            if modelInUse == nil, canSwitch { await use() }
        }
    }

    /// The models the server says it has.
    func findModels() async {
        guard !isWorking else { return }
        state = .looking
        do {
            names = try await ServerModel.names(at: ModelServer(address: address, model: "any").url)
            // Skyfall's own model is made from Gemma, and Gemma gives the likelihoods Skyfall needs.
            if !names.contains(name) { name = names.first { $0.lowercased().contains("gemma") } ?? names.first ?? "" }
            state = names.isEmpty ? .noModels : .idle
        } catch let error as SkyfallError {
            state = .failed(error.description)
        } catch {
            state = .noAnswer
        }
    }

    /// Asks the model a test question; only one that answers it is used.
    func use() async {
        guard !isWorking else { return }
        state = .testing
        do {
            let server = try ModelServer(address: address, model: name)
            try await Task.detached { [check] in try check(server) }.value
            defaults.set(server.model, forKey: Self.nameKey)
            defaults.set(server.url.absoluteString, forKey: Self.addressKey)
            defaults.set(server.url.absoluteString, forKey: Self.lastAddressKey)
            address = server.url.absoluteString
            (state, side, modelInUse) = (.idle, .server, server.model)
            onChange()
        } catch {
            state = .failed("\(name): \(error)")
        }
    }
}

/// What the server is doing, or what is wrong with it.
struct ModelServerStatus: View {
    @Environment(\.l10n) private var l10n
    let state: ModelServerChoice.State

    private func text(_ key: String) -> String { l10n.string("models.server.\(key)", table: .settings) }

    var body: some View {
        switch state {
        case .looking: Text(text("looking")).foregroundStyle(.secondary)
        case .testing: Text(text("testing")).foregroundStyle(.secondary)
        case .noModels: problem(text("noModels"))
        case .noAnswer: problem(text("noAnswer"))
        case .failed(let reason): problem(reason)
        case .idle: EmptyView()
        }
    }

    private func problem(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
    }
}

/// Switches between Skyfall's own model and the server used last, on the card.
struct ModelServerSwitch: View {
    @Environment(\.l10n) private var l10n
    @ObservedObject var choice = ModelServerChoice.shared

    var body: some View {
        if choice.canSwitch {
            Picker(l10n.string("models.server.title", table: .settings), selection: Binding(
                // The side that answers: a server that fails the test does not stay picked.
                get: { choice.modelInUse != nil || choice.state == .testing ? .server : .own },
                set: { side in Task { await choice.pick(side) } }
            )) {
                Text(l10n.string("models.server.own", table: .settings)).tag(ModelServerChoice.Side.own)
                Text(l10n.format("models.server.yours.name", table: .settings, choice.modelInUse ?? choice.name))
                    .tag(ModelServerChoice.Side.server)
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
            .disabled(choice.isWorking)
            ModelServerStatus(state: choice.state).font(.caption).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct ModelServerSection: View {
    @Environment(\.l10n) private var l10n
    @ObservedObject var choice = ModelServerChoice.shared

    private func text(_ key: String) -> String { l10n.string("models.server.\(key)", table: .settings) }

    var body: some View {
        Section {
            Picker(selection: Binding(get: { choice.side }, set: { side in Task { await choice.pick(side) } })) {
                Text(text("own")).tag(ModelServerChoice.Side.own)
                Text(text("yours")).tag(ModelServerChoice.Side.server)
            } label: {
                Text(text("title"))
                Text(choice.modelInUse.map { l10n.format("models.server.inUse", table: .settings, $0) } ?? text("detail"))
            }
            .pickerStyle(.menu)
            .disabled(choice.isWorking)
            if choice.side == .server { setup }
            ModelServerStatus(state: choice.state)
        }
    }

    @ViewBuilder
    private var setup: some View {
        LabeledContent {
            Button(text("find")) { Task { await choice.findModels() } }.disabled(choice.isWorking)
        } label: {
            TextField(text("address"), text: $choice.address)
                .textFieldStyle(.roundedBorder)
                .onSubmit { Task { await choice.findModels() } }
        }
        if !choice.names.isEmpty {
            LabeledContent {
                Button(text("use")) { Task { await choice.use() } }.disabled(choice.isWorking)
            } label: {
                Picker(text("model"), selection: $choice.name) {
                    ForEach(choice.names, id: \.self) { Text($0) }
                }
                Text(text("privacy"))
            }
        }
    }
}
