import SkyfallL10n
import SkyfallSession
import SwiftUI

/// Programs people may already have, with the address each one uses unless it
/// was changed. A suggestion only fills in the fields.
struct SpeechServerSuggestion: Equatable {
    let name: String
    let port: Int
    /// What to run in Terminal when it does not answer, and the text above it.
    var command: String?
    var tip: String?

    static let all = [
        Self(name: "WhisperKit", port: 50060, command: "whisperkit-cli serve", tip: "tip.run"),
        Self(
            name: "FluidVoice", port: 47733,
            command: "defaults write com.FluidApp.app LocalAPIEnabled -bool true", tip: "tip.fluidVoice"
        ),
        Self(name: "mlx-serve", port: 11234),
        Self(name: "Ollama", port: 11434),
    ]
}

/// The speech servers of Settings › Models. One is kept, and used, once it has
/// turned a second of silence into an answer.
@MainActor
final class SpeechServerChoice: ObservableObject {
    enum State: Equatable {
        case idle, looking, testing
        case failed(SpeechServerError)
    }

    @Published private(set) var saved: [SavedSpeechServer]
    /// The one the voice session gets.
    @Published private(set) var current: SavedSpeechServer?
    @Published private(set) var state = State.idle
    /// The saved one that `state` is about; nil for the one in the fields.
    @Published private(set) var tried: SavedSpeechServer?

    @Published private(set) var isEditing = false
    @Published private(set) var suggestion: SpeechServerSuggestion?
    @Published var name = ""
    @Published var address = ""
    @Published var model = ""
    @Published private(set) var models: [String] = []

    private var edited: SavedSpeechServer?
    /// An answer that comes after Cancel is about nothing on screen.
    private var attempt = 0
    private let settings: VoiceSettings

    init(settings: VoiceSettings = VoiceSettings()) {
        self.settings = settings
        saved = settings.speechServers
        current = settings.savedSpeechServer
    }

    var isWorking: Bool { state == .looking || state == .testing }

    func add(_ suggestion: SpeechServerSuggestion?) {
        open(suggestion.map { .init(name: $0.name, address: "http://localhost:\($0.port)", model: "") })
        self.suggestion = suggestion
    }

    func edit(_ server: SavedSpeechServer) {
        open(server)
        edited = server
        suggestion = SpeechServerSuggestion.all.first { $0.name == server.name }
    }

    func cancel() {
        attempt += 1
        (isEditing, state, tried) = (false, .idle, nil)
    }

    private func open(_ server: SavedSpeechServer?) {
        cancel()
        (name, address, model) = (server?.name ?? "", server?.address ?? "", server?.model ?? "")
        (models, edited, isEditing) = ([], nil, true)
    }

    /// The models the server says it has. Many speech servers have no such list.
    func findModels() async {
        guard !isWorking, let found = await answer(.looking, { [address] in
            try await SpeechServer(address: address).models()
        }) else { return }
        models = found
        if !found.isEmpty, !found.contains(model) { model = found.count == 1 ? found[0] : "" }
    }

    /// Tests what is in the fields. True when it is saved and is the one to use now.
    func save() async -> Bool {
        guard !isWorking, let server = await test(address: address, model: model) else { return false }
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let address = server.url.absoluteString
        let new = SavedSpeechServer(
            name: typed.isEmpty ? address.replacing("http://", with: "") : typed, address: address, model: server.model
        )
        // The same address and model twice would be one server with two names.
        let at = saved.firstIndex { $0 == edited } ?? saved.firstIndex { $0.isSameServer(as: new) } ?? saved.endIndex
        var list = saved
        if at < list.endIndex { list[at] = new } else { list.append(new) }
        saved = list.enumerated().filter { $0.offset == at || !$0.element.isSameServer(as: new) }.map(\.element)
        settings.speechServers = saved
        choose(new)
        isEditing = false
        return true
    }

    /// True when a saved one answers and is the one to use now.
    func use(_ server: SavedSpeechServer) async -> Bool {
        guard !isWorking else { return false }
        cancel()
        tried = server
        guard await test(address: server.address, model: server.model) != nil else { return false }
        tried = nil
        choose(server)
        return true
    }

    func remove(_ server: SavedSpeechServer) {
        cancel()
        saved.removeAll { $0 == server }
        settings.speechServers = saved
        if current == server { choose(nil) }
    }

    private func choose(_ server: SavedSpeechServer?) {
        current = server
        settings.speechServer = server?.address
        settings.speechServerModel = server?.model ?? ""
    }

    private func test(address: String, model: String) async -> SpeechServer? {
        await answer(.testing) {
            let server = try SpeechServer(address: address, model: model)
            try await server.test()
            return server
        }
    }

    private func answer<T: Sendable>(_ working: State, _ ask: @Sendable () async throws -> T) async -> T? {
        attempt += 1
        let mine = attempt
        state = working
        do {
            let result = try await ask()
            guard mine == attempt else { return nil }
            state = .idle
            return result
        } catch {
            if mine == attempt { state = .failed(error as? SpeechServerError ?? .unreadable) }
            return nil
        }
    }
}

/// The saved servers and the way to add one, below the engines Skyfall has itself.
struct SpeechServerRows<Detector: View>: View {
    @Environment(\.l10n) private var l10n
    @Binding var engine: VoiceEngineKind
    /// The download a server needs beside it, when it is not there.
    @ViewBuilder let detector: Detector
    @StateObject var choice = SpeechServerChoice()

    private func text(_ key: String) -> String { l10n.string("speechServer.\(key)", table: .settings) }

    var body: some View {
        ForEach(choice.saved, id: \.self) { server in
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 10) {
                    title(server.name, detail: server.detail)
                    Spacer()
                    use(server)
                    more(server)
                }
                if choice.tried == server { status.font(.caption) }
            }
        }
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                title(text("title"), detail: text("detail"))
                Spacer()
                if !choice.isEditing { add }
            }
            if choice.isEditing { fields }
        }
        if engine == .speechServer || choice.isEditing || !choice.saved.isEmpty { detector }
    }

    private func title(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var add: some View {
        Menu(text("add")) {
            ForEach(SpeechServerSuggestion.all, id: \.name) { suggestion in
                Button(suggestion.name) {
                    choice.add(suggestion)
                    find()
                }
            }
            Divider()
            Button(text("other")) { choice.add(nil) }
        }
        .fixedSize()
        .disabled(choice.isWorking)
        .accessibilityLabel(text("add.label"))
    }

    @ViewBuilder
    private func use(_ server: SavedSpeechServer) -> some View {
        if engine == .speechServer, choice.current == server {
            Label(l10n.string("models.inUse", table: .settings), systemImage: "checkmark")
                .foregroundStyle(.secondary)
        } else {
            Button(l10n.string("models.use", table: .settings)) {
                Task { if await choice.use(server) { engine = .speechServer } }
            }
            .disabled(choice.isWorking)
            .accessibilityLabel(l10n.format("models.use.label", table: .settings, server.name))
        }
    }

    private func more(_ server: SavedSpeechServer) -> some View {
        Menu {
            Button(text("edit")) { choice.edit(server) }
            // Without it Skyfall would hear nothing: another engine has to be chosen first.
            Button(l10n.string("remove", table: .settings), role: .destructive) { choice.remove(server) }
                .disabled(engine == .speechServer && choice.current == server)
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(choice.isWorking)
        .accessibilityLabel(l10n.format("models.more.label", table: .settings, server.name))
    }

    @ViewBuilder
    private var fields: some View {
        TextField(text("name"), text: $choice.name, prompt: Text(verbatim: "WhisperKit"))
            .textFieldStyle(.roundedBorder)
        HStack {
            TextField(text("address"), text: $choice.address, prompt: Text(verbatim: "http://localhost:50060"))
                .textFieldStyle(.roundedBorder)
                .onSubmit(find)
            Button(text("find"), action: find).disabled(choice.isWorking || choice.address.isEmpty)
        }
        if choice.models.count > 1 {
            Picker(text("model"), selection: $choice.model) {
                Text(text("model.choose")).tag("")
                ForEach(choice.models, id: \.self) { Text($0).tag($0) }
            }
        } else {
            TextField(text("model"), text: $choice.model, prompt: Text(text("model.optional")))
                .textFieldStyle(.roundedBorder)
        }
        if choice.tried == nil { status.font(.caption) }
        if case .failed(.notRunning) = choice.state, let suggestion = choice.suggestion,
           let tip = suggestion.tip, let command = suggestion.command {
            Text(text(tip)).font(.caption).foregroundStyle(.secondary)
            Text(verbatim: command).font(.caption.monospaced()).textSelection(.enabled)
        }
        Text(text("privacy")).font(.caption).foregroundStyle(.secondary)
        HStack {
            Spacer()
            Button(l10n.string("cancel", table: .settings)) { choice.cancel() }
            Button(text("use")) { Task { if await choice.save() { engine = .speechServer } } }
                .disabled(choice.isWorking || choice.address.isEmpty)
        }
    }

    @ViewBuilder
    private var status: some View {
        switch choice.state {
        case .idle: EmptyView()
        case .looking: Text(text("looking")).foregroundStyle(.secondary)
        case .testing: Text(text("testing")).foregroundStyle(.secondary)
        case .failed(let error):
            Label(message(error), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
    }

    private func message(_ error: SpeechServerError) -> String {
        switch error {
        case .badAddress: text("badAddress")
        case .cloudModel: text("cloudModel")
        case .notRunning: text("noAnswer")
        case .timedOut: text("timedOut")
        case .noSpeech: text("noSpeech")
        case .unreadable: text("unreadable")
        case .server(let words): l10n.format("speechServer.says", table: .settings, words)
        }
    }

    private func find() { Task { await choice.findModels() } }
}
