import AppKit
import SkyfallL10n
import SwiftUI

// ---------------------------------------------------------------------------
// Settings › Agents: adding Skyfall to an agent's own settings.
//
// Claude Code and Codex have a command for it, so Skyfall never writes their
// files. Cursor has none: its file gets one entry, and is left alone when the
// result would differ in anything else.
// ---------------------------------------------------------------------------

enum AgentClient: String, CaseIterable, Identifiable, Sendable {
    case claudeCode, codex, cursor

    var id: Self { self }

    var name: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .cursor: "Cursor"
        }
    }

    /// Whether an agent that gives itself this name is this one ("claude-code",
    /// "codex-mcp-client", "cursor-vscode").
    func isNamed(_ client: String) -> Bool {
        let name = client.lowercased()
        return switch self {
        case .claudeCode: name.hasPrefix("claude") && name.contains("code")
        case .codex: name.hasPrefix("codex")
        case .cursor: name.hasPrefix("cursor")
        }
    }

    /// What the person can run in Terminal instead; nil for Cursor.
    func command(executable: String) -> String? {
        switch self {
        case .claudeCode: AgentSetup.claudeCode.text(executable: executable)
        case .codex: AgentSetup.codex.text(executable: executable)
        case .cursor: nil
        }
    }
}

enum AgentConnection: Equatable, Sendable {
    /// Not on this Mac, or somewhere Skyfall does not look.
    case missing
    case found
    case added
    /// Its settings start another program under Skyfall's name.
    case other(String)
}

struct AgentConnectError: Error {}

/// Finds the agents, and adds Skyfall to one or takes it out. Reads files and
/// waits for commands, so it runs off the main thread.
struct AgentInstaller: Sendable {
    var home = FileManager.default.homeDirectoryForCurrentUser
    var environment = ProcessInfo.processInfo.environment
    /// Folders with commands; an app does not get the PATH of the Terminal.
    var folders: [URL]?
    var cursorApp: @Sendable () -> URL? = {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.todesktop.230313mzl4w4u92")
    }
    var timeout: TimeInterval = 30

    func state(of client: AgentClient, executable: String) -> AgentConnection {
        guard client == .cursor ? cursorApp() != nil : tool(client) != nil else { return .missing }
        guard let entry = entry(of: client) else { return .found }
        return entry.command == executable && entry.servesAgents ? .added : .other(entry.command)
    }

    /// Adds this copy of Skyfall, in place of an entry with its name.
    func connect(_ client: AgentClient, executable: String) throws {
        if client == .cursor {
            try editCursor { try MCPFile.adding(command: executable, to: $0) }
        } else {
            if entry(of: client) != nil { try run(client, removal(client)) }
            try run(client, addition(client, executable: executable))
        }
        // The settings count, not what the command says.
        guard state(of: client, executable: executable) == .added else { throw AgentConnectError() }
    }

    func remove(_ client: AgentClient) throws {
        if client == .cursor {
            try editCursor { try $0.map(MCPFile.removing) }
        } else {
            try run(client, removal(client))
        }
        guard entry(of: client) == nil else { throw AgentConnectError() }
    }

    private func addition(_ client: AgentClient, executable: String) -> [String] {
        ["mcp", "add"] + (client == .claudeCode ? ["--scope", "user"] : []) + ["skyfall", "--", executable, "--mcp"]
    }

    private func removal(_ client: AgentClient) -> [String] {
        ["mcp", "remove"] + (client == .claudeCode ? ["--scope", "user"] : []) + ["skyfall"]
    }

    // MARK: Commands

    private func tool(_ client: AgentClient) -> URL? {
        let name = client == .codex ? "codex" : "claude"
        return (folders ?? usualFolders).lazy.map { $0.appending(path: name) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    private var usualFolders: [URL] {
        let inHome = [
            ".local/bin", ".claude/local", ".bun/bin", ".volta/bin", ".npm-global/bin", "Library/pnpm",
            ".local/share/mise/shims", ".asdf/shims",
        ].map { home.appending(path: $0) }
        let shared = [
            "/opt/homebrew/bin", "/usr/local/bin", "/Applications/Codex.app/Contents/Resources",
        ].map { URL(filePath: $0) }
        let path = (environment["PATH"] ?? "").split(separator: ":").map { URL(filePath: String($0)) }
        return path + inHome + shared + nodeFolders(".nvm/versions/node", "bin")
            + nodeFolders(".local/share/fnm/node-versions", "installation/bin")
    }

    /// The commands of each version of Node, the newest first.
    private func nodeFolders(_ versions: String, _ commands: String) -> [URL] {
        let root = home.appending(path: versions)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return names.sorted { $0.compare($1, options: .numeric) == .orderedDescending }
            .map { root.appending(path: $0).appending(path: commands) }
    }

    private func run(_ client: AgentClient, _ arguments: [String]) throws {
        guard let tool = tool(client) else { throw AgentConnectError() }
        let process = Process()
        process.executableURL = tool
        process.arguments = arguments
        process.currentDirectoryURL = home
        var environment = environment
        // A command installed with npm starts the `node` next to it.
        environment["PATH"] = [tool.deletingLastPathComponent().path, environment["PATH"] ?? "/usr/bin:/bin"]
            .joined(separator: ":")
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let ended = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in ended.signal() }
        try process.run()
        guard ended.wait(timeout: .now() + timeout) == .success else {
            process.terminate()
            throw AgentConnectError()
        }
        guard process.terminationStatus == 0 else { throw AgentConnectError() }
    }

    // MARK: Settings files

    struct Entry: Equatable {
        var command: String
        var servesAgents: Bool
    }

    private func entry(of client: AgentClient) -> Entry? {
        guard let data = try? Data(contentsOf: file(of: client)) else { return nil }
        return client == .codex ? Self.codexEntry(String(decoding: data, as: UTF8.self)) : MCPFile.entry(in: data)
    }

    private func file(of client: AgentClient) -> URL {
        func folder(_ variable: String) -> URL? {
            environment[variable].flatMap { $0.isEmpty ? nil : URL(filePath: $0) }
        }
        return switch client {
        case .claudeCode: (folder("CLAUDE_CONFIG_DIR") ?? home).appending(path: ".claude.json")
        case .codex: (folder("CODEX_HOME") ?? home.appending(path: ".codex")).appending(path: "config.toml")
        case .cursor: home.appending(path: ".cursor/mcp.json")
        }
    }

    /// The table Codex writes for a server; enough of TOML to read that one.
    static func codexEntry(_ toml: String) -> Entry? {
        var inside = false
        var command: String?
        var servesAgents = false
        for line in toml.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.hasPrefix("[") {
                if inside { break }
                inside = line.hasPrefix("[mcp_servers.skyfall]") || line.hasPrefix("[mcp_servers.\"skyfall\"]")
            } else if inside {
                if line.contains("\"--mcp\"") || line.contains("'--mcp'") { servesAgents = true }
                let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                guard parts.count == 2, parts[0] == "command" else { continue }
                command = parts[1].hasPrefix("'")
                    ? String(parts[1].dropFirst().prefix { $0 != "'" })
                    : (try? JSONDecoder().decode(String.self, from: Data(parts[1].utf8))) ?? parts[1]
            }
        }
        return inside ? Entry(command: command ?? "", servesAgents: servesAgents) : nil
    }

    private func editCursor(_ edit: (Data?) throws -> Data?) throws {
        // A link stays a link: what it points to is written.
        let file = file(of: .cursor).resolvingSymlinksInPath()
        let files = FileManager.default
        let old = files.fileExists(atPath: file.path) ? try Data(contentsOf: file) : nil
        guard let new = try edit(old), new != old else { return }
        // The file can hold keys of other servers.
        let mode = try old.map { _ in try files.attributesOfItem(atPath: file.path)[.posixPermissions] } ?? 0o600
        try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try new.write(to: file, options: .atomic)
        try files.setAttributes([.posixPermissions: mode ?? 0o600], ofItemAtPath: file.path)
    }
}

/// Skyfall's entry in a file with "mcpServers". Edits the text, so that the
/// order and the layout of everything else stay as they are.
enum MCPFile {
    static func entry(in data: Data) -> AgentInstaller.Entry? {
        guard let entry = servers(of: try? object(data))["skyfall"] else { return nil }
        let fields = entry as? [String: Any]
        return AgentInstaller.Entry(
            command: fields?["command"] as? String ?? "",
            servesAgents: (fields?["args"] as? [Any])?.contains { $0 as? String == "--mcp" } == true
        )
    }

    static func adding(command: String, to data: Data?) throws -> Data {
        let fields: [String: Any] = ["command": command, "args": ["--mcp"]]
        let quoted = String(decoding: try JSONSerialization.data(
            withJSONObject: command, options: [.fragmentsAllowed, .withoutEscapingSlashes]), as: UTF8.self)
        let entry = "{ \"command\": \(quoted), \"args\": [\"--mcp\"] }"
        let data = data.flatMap { $0.allSatisfy { [9, 10, 13, 32].contains($0) } ? nil : $0 } ?? Data("{}\n".utf8)

        var wanted = try object(data)
        var all = servers(of: wanted)
        guard wanted["mcpServers"] == nil || wanted["mcpServers"] is [String: Any] else { throw AgentConnectError() }
        all["skyfall"] = fields
        wanted["mcpServers"] = all

        var bytes = [UInt8](data)
        let root = try members(bytes, from: 0)
        if let list = root.members.last(where: { $0.key == "mcpServers" }) {
            let inner = try members(bytes, from: list.value.lowerBound)
            if let old = inner.members.last(where: { $0.key == "skyfall" }) {
                bytes.replaceSubrange(old.value, with: Array(entry.utf8))
            } else {
                insert("\"skyfall\": \(entry)", into: &bytes, inner, indent: "    ", closing: "  ")
            }
        } else {
            insert(
                "\"mcpServers\": {\n    \"skyfall\": \(entry)\n  }", into: &bytes, root, indent: "  ", closing: "")
        }
        return try checked(bytes, wanted)
    }

    static func removing(from data: Data) throws -> Data {
        var wanted = try object(data)
        var all = servers(of: wanted)
        guard all.removeValue(forKey: "skyfall") != nil else { return data }
        wanted["mcpServers"] = all

        var bytes = [UInt8](data)
        guard let list = try members(bytes, from: 0).members.last(where: { $0.key == "mcpServers" })
        else { throw AgentConnectError() }
        let inner = try members(bytes, from: list.value.lowerBound).members
        guard let index = inner.firstIndex(where: { $0.key == "skyfall" }) else { throw AgentConnectError() }
        if index + 1 < inner.count {
            bytes.removeSubrange(inner[index].start..<inner[index + 1].start)
        } else if index > 0 {
            bytes.removeSubrange(inner[index - 1].value.upperBound..<inner[index].value.upperBound)
        } else {
            bytes.removeSubrange(inner[index].start..<inner[index].value.upperBound)
        }
        return try checked(bytes, wanted)
    }

    private static func object(_ data: Data) throws -> [String: Any] {
        guard String(data: data, encoding: .utf8) != nil,
            let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { throw AgentConnectError() }
        return object
    }

    private static func servers(of object: [String: Any]?) -> [String: Any] {
        object?["mcpServers"] as? [String: Any] ?? [:]
    }

    /// The edited text, if it says what it should and nothing else changed.
    private static func checked(_ bytes: [UInt8], _ wanted: [String: Any]) throws -> Data {
        let data = Data(bytes)
        guard NSDictionary(dictionary: try object(data)).isEqual(to: wanted) else { throw AgentConnectError() }
        return data
    }

    private struct Member {
        var key: String
        var start: Int
        var value: Range<Int>
    }

    /// Puts a member first, on a line like the one that was first.
    private static func insert(
        _ member: String, into bytes: inout [UInt8], _ object: (open: Int, members: [Member]),
        indent: String, closing: String
    ) {
        let after = object.open + 1
        if let first = object.members.first {
            let space = String(decoding: bytes[after..<first.start], as: UTF8.self)
            bytes.insert(contentsOf: Array("\(space)\(member),".utf8), at: after)
        } else {
            var end = after
            while end < bytes.count, bytes[end] != UInt8(ascii: "}") { end += 1 }
            bytes.replaceSubrange(after..<end, with: Array("\n\(indent)\(member)\n\(closing)".utf8))
        }
    }

    /// The members of the object that starts at or after `index`. The text was
    /// parsed before, so this only has to find where things are.
    private static func members(_ bytes: [UInt8], from index: Int) throws -> (open: Int, members: [Member]) {
        guard let open = bytes[index...].firstIndex(of: UInt8(ascii: "{")) else { throw AgentConnectError() }
        var found: [Member] = []
        var at = open + 1
        func skip(_ also: UInt8? = nil) {
            while at < bytes.count, [9, 10, 13, 32].contains(bytes[at]) || bytes[at] == also { at += 1 }
        }
        func string() {
            at += 1
            while at < bytes.count, bytes[at] != UInt8(ascii: "\"") { at += bytes[at] == UInt8(ascii: "\\") ? 2 : 1 }
            at += 1
        }
        while true {
            skip(UInt8(ascii: ","))
            guard at < bytes.count else { throw AgentConnectError() }
            if bytes[at] == UInt8(ascii: "}") { return (open, found) }
            let start = at
            string()
            guard at < bytes.count else { throw AgentConnectError() }
            let key = try JSONDecoder().decode(String.self, from: Data(bytes[start..<at]))
            skip(UInt8(ascii: ":"))
            let value = at
            var end = at
            var depth = 0
            scan: while at < bytes.count {
                switch bytes[at] {
                case UInt8(ascii: "\""): string(); end = at; continue scan
                case UInt8(ascii: "{"), UInt8(ascii: "["): depth += 1
                case UInt8(ascii: "}"), UInt8(ascii: "]"):
                    if depth == 0 { break scan }
                    depth -= 1
                case UInt8(ascii: ",") where depth == 0: break scan
                case 9, 10, 13, 32: at += 1; continue scan
                default: break
                }
                at += 1
                end = at
            }
            guard end <= bytes.count else { throw AgentConnectError() }
            found.append(Member(key: key, start: start, value: value..<end))
        }
    }
}

// MARK: - The rows

@MainActor
final class AgentConnector: ObservableObject {
    @Published private(set) var states: [AgentClient: AgentConnection] = [:]
    @Published private(set) var busy: Set<AgentClient> = []
    @Published private(set) var failed: Set<AgentClient> = []
    let executable: String
    /// On a disk image, or where macOS runs a download from: that path is gone
    /// after the next start.
    let isTemporary: Bool
    /// nil shows what `init` was given, for pictures of the settings.
    private let installer: AgentInstaller?

    init(
        installer: AgentInstaller? = AgentInstaller(), executable: String = Bundle.main.executablePath ?? "Skyfall",
        states: [AgentClient: AgentConnection] = [:]
    ) {
        self.installer = installer
        self.executable = executable
        self.states = states
        isTemporary = installer != nil && (try? URL(filePath: executable).resourceValues(
            forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) == true
    }

    func refresh() async {
        guard let installer else { return }
        let executable = executable
        let found = await Self.offMain {
            Dictionary(uniqueKeysWithValues: AgentClient.allCases.map {
                ($0, installer.state(of: $0, executable: executable))
            })
        }
        // A change under way tells its own result.
        for (client, state) in found where !busy.contains(client) {
            if states[client] != state { failed.remove(client) }
            states[client] = state
        }
    }

    func connect(_ client: AgentClient) async {
        let executable = executable
        await change(client) { try $0.connect(client, executable: executable) }
    }

    func remove(_ client: AgentClient) async {
        await change(client) { try $0.remove(client) }
    }

    private func change(
        _ client: AgentClient, _ body: @escaping @Sendable (AgentInstaller) throws -> Void
    ) async {
        guard let installer, busy.insert(client).inserted else { return }
        failed.remove(client)
        let executable = executable
        let (worked, state) = await Self.offMain {
            let worked = (try? body(installer)) != nil
            return (worked, installer.state(of: client, executable: executable))
        }
        states[client] = state
        busy.remove(client)
        if !worked { failed.insert(client) }
    }

    private static func offMain<T: Sendable>(_ body: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: body()) }
        }
    }
}

struct AgentConnectSection: View {
    @Environment(\.l10n) private var l10n
    @ObservedObject var connector: AgentConnector
    let connected: [ConnectedAgent]

    @State private var replaced: AgentClient?
    @State private var showsOther = false

    var body: some View {
        Section {
            ForEach(AgentClient.allCases) { row($0) }
            DisclosureGroup(text("agents.other"), isExpanded: $showsOther) { other }
        } header: {
            Text(text("agents.connect"))
                .task { await connector.refresh() }
                // Back from installing an agent, or from Terminal.
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    Task { await connector.refresh() }
                }
        } footer: {
            if connector.isTemporary {
                SettingsFootnote(text("agents.move"), symbol: "exclamationmark.triangle")
            } else {
                SettingsFootnote(text("agents.connect.note"), symbol: "lock.shield")
            }
        }
        .confirmationDialog(
            replaced.map { l10n.format("agents.replace.title", table: .settings, $0.name) } ?? "",
            isPresented: Binding(get: { replaced != nil }, set: { if !$0 { replaced = nil } }),
            presenting: replaced
        ) { client in
            Button(text("agents.replace.confirm")) { Task { await connector.connect(client) } }
        } message: { client in
            if case .other(let command) = connector.states[client] {
                Text(l10n.format("agents.replace.detail", table: .settings, command))
            }
        }
    }

    private func text(_ key: String) -> String { l10n.string(key, table: .settings) }

    private func row(_ client: AgentClient) -> some View {
        let state = connector.states[client]
        let live = state == .added ? connected.last { client.isNamed($0.client) } : nil
        return HStack(spacing: 8) {
            HStack(spacing: 10) {
                icon(client)
                VStack(alignment: .leading, spacing: 1) {
                    Text(client.name)
                    Text(detail(client, state, live)).font(.caption)
                        .foregroundStyle(connector.failed.contains(client) ? .red : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .opacity(state == .missing ? 0.6 : 1)
            .accessibilityElement(children: .combine)
            Spacer()
            if connector.busy.contains(client) {
                ProgressView().controlSize(.small)
            } else {
                buttons(client, state, isLive: live != nil)
            }
        }
    }

    @ViewBuilder
    private func buttons(_ client: AgentClient, _ state: AgentConnection?, isLive: Bool) -> some View {
        if state == .missing || connector.failed.contains(client),
            let command = client.command(executable: connector.executable) {
            CopyButton(title: text("agents.copyCommand"), text: command).disabled(connector.isTemporary)
        }
        switch state {
        case .found:
            button("agents.add", client) { Task { await connector.connect(client) } }
                .disabled(connector.isTemporary)
        case .added:
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill").accessibilityHidden(true)
                Text(text(isLive ? "agents.live" : "agents.added"))
            }
            .font(.callout).foregroundStyle(.green)
            button("agents.remove", client) { Task { await connector.remove(client) } }
        case .other:
            button("agents.replace", client) { replaced = client }.disabled(connector.isTemporary)
        case .missing, nil: EmptyView()
        }
    }

    private func button(_ key: String, _ client: AgentClient, action: @escaping () -> Void) -> some View {
        Button(text(key), action: action)
            .accessibilityLabel(l10n.format("\(key).label", table: .settings, client.name))
    }

    private func detail(_ client: AgentClient, _ state: AgentConnection?, _ live: ConnectedAgent?) -> String {
        if connector.busy.contains(client) { return text("agents.changing") }
        if connector.failed.contains(client) {
            return text(client == .cursor ? "agents.failed.file" : "agents.failed.command")
        }
        switch state {
        case nil: return " "
        case .missing: return text("agents.missing")
        case .found: return text("agents.found")
        case .other: return text("agents.conflict")
        case .added:
            guard let live else { return text("agents.added.detail") }
            return live.folder.map { l10n.format("agents.live.folder", table: .settings, $0) } ?? text("agents.live.detail")
        }
    }

    @ViewBuilder
    private func icon(_ client: AgentClient) -> some View {
        if client == .cursor, connector.states[client] != .missing, let app = AgentInstaller().cursorApp() {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
                .resizable().frame(width: 26, height: 26).accessibilityHidden(true)
        } else {
            let (symbol, tint): (String, Color) = switch client {
            case .claudeCode: ("terminal.fill", .orange)
            case .codex: ("chevron.left.forwardslash.chevron.right", .indigo)
            case .cursor: ("cursorarrow", .gray)
            }
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 6).fill(tint.gradient))
                .accessibilityHidden(true)
        }
    }

    private var other: some View {
        VStack(alignment: .leading, spacing: 8) {
            let json = AgentSetup.other.text(executable: connector.executable)
            Text(json)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 7).fill(.quaternary.opacity(0.6)))
            HStack {
                Text(text("agents.mcp")).font(.caption).foregroundStyle(.secondary)
                Spacer()
                CopyButton(title: text("agents.copy"), text: json).controlSize(.small)
            }
        }
    }
}

private struct CopyButton: View {
    @Environment(\.l10n) private var l10n
    let title: String
    let text: String
    @State private var copied = false

    var body: some View {
        Button(
            copied ? l10n.string("agents.copied", table: .settings) : title,
            systemImage: copied ? "checkmark" : "doc.on.doc"
        ) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(2))
                copied = false
            }
        }
    }
}
