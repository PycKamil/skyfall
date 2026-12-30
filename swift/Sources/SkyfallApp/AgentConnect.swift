import AppKit
import Darwin
import SkyfallL10n
import SkyfallSession
import SwiftUI

// ---------------------------------------------------------------------------
// Settings › Agents: adding Skyfall to an agent's own settings.
//
// Claude Code and Codex have a command for it, so Skyfall never writes their
// files. Cursor and Antigravity edit one JSON file, and leave it alone when
// the result would differ in anything else.
// ---------------------------------------------------------------------------

enum AgentClient: String, CaseIterable, Identifiable, Sendable {
    case claudeCode, codex, cursor, antigravity

    var id: Self { self }

    var name: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .cursor: "Cursor"
        case .antigravity: "Antigravity"
        }
    }

    var editsFile: Bool {
        switch self {
        case .cursor, .antigravity: true
        case .claudeCode, .codex: false
        }
    }

    /// Whether an agent that gives itself this name is this one ("claude-code",
    /// "codex-mcp-client", "cursor-vscode", "antigravity-client").
    func isNamed(_ client: String) -> Bool {
        let name = client.lowercased()
        return switch self {
        case .claudeCode: name.hasPrefix("claude") && name.contains("code")
        case .codex: name.hasPrefix("codex")
        case .cursor: name.hasPrefix("cursor")
        case .antigravity:
            name == "antigravity"
                || name == "antigravity-client"
                || name == "antigravity-cli"
                || name == "antigravity-ide"
                || name == "antigravity acp server"
        }
    }

    /// What the person can run in Terminal instead; nil for file-based clients.
    func command(executable: String) -> String? {
        switch self {
        case .claudeCode: AgentSetup.claudeCode.text(executable: executable)
        case .codex: AgentSetup.codex.text(executable: executable)
        case .cursor, .antigravity: nil
        }
    }
}

enum AgentConnection: Equatable, Sendable {
    /// Not on this Mac, or somewhere Skyfall does not look.
    case missing
    /// Without Skyfall, or with a path where Skyfall no longer is.
    case found
    case added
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
    var antigravityApp: @Sendable () -> URL? = {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.antigravity")
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.antigravity-ide")
    }
    var timeout: TimeInterval = 30

    func app(for client: AgentClient) -> URL? {
        switch client {
        case .cursor: cursorApp()
        case .antigravity: antigravityApp()
        case .claudeCode, .codex: nil
        }
    }

    func state(of client: AgentClient, executable: String) -> AgentConnection {
        guard isInstalled(client) else { return .missing }
        return entry(of: client) == Entry(command: executable, servesAgents: true) ? .added : .found
    }

    private func isInstalled(_ client: AgentClient) -> Bool {
        switch client {
        case .claudeCode, .codex: tool(client) != nil
        case .cursor: cursorApp() != nil
        case .antigravity: antigravityApp() != nil || tool(.antigravity) != nil || hasAntigravityFiles
        }
    }

    private var hasAntigravityFiles: Bool {
        let files = FileManager.default
        return [
            ".gemini/antigravity",
            ".gemini/antigravity-cli",
            ".gemini/antigravity-ide",
        ].contains { relative in
            let path = home.appending(path: relative).path
            var isDir: ObjCBool = false
            guard files.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else { return false }
            return ((try? files.contentsOfDirectory(atPath: path))?.isEmpty) == false
        }
    }

    /// Adds Skyfall, in place of an old entry.
    func connect(_ client: AgentClient, executable: String) throws {
        if client.editsFile {
            try editJSON(client) {
                try MCPFile.adding(command: executable, to: $0, checksDisabled: client == .antigravity)
            }
        } else {
            if entry(of: client) != nil { try run(client, removal(client)) }
            try run(client, addition(client, executable: executable))
        }
        // The settings count, not what the command says.
        guard state(of: client, executable: executable) == .added else { throw AgentConnectError() }
    }

    func remove(_ client: AgentClient, expectedCommand: String? = nil) throws {
        if client.editsFile {
            try editJSON(client) {
                try $0.map { try MCPFile.removing(from: $0, expectedCommand: expectedCommand) }
            }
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
        let names: [String]
        switch client {
        case .claudeCode: names = ["claude"]
        case .codex: names = ["codex"]
        case .antigravity: names = ["agy", "antigravity"]
        case .cursor: return nil
        }
        let search = folders ?? usualFolders
        for name in names {
            if let found = search.lazy.map({ $0.appending(path: name) }).first(where: { url in
                var st = stat()
                return stat(url.path, &st) == 0 && (st.st_mode & S_IFMT) == S_IFREG && access(url.path, X_OK) == 0
            }) {
                return found
            }
        }
        return nil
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
        var disabled = false
    }

    private func entry(of client: AgentClient) -> Entry? {
        let path = file(of: client)
        guard let target = client.editsFile ? (try? Self.resolveJSONTarget(path)) : path else { return nil }
        guard let data = try? Data(contentsOf: target) else { return nil }
        return client == .codex
            ? Self.codexEntry(String(decoding: data, as: UTF8.self))
            : MCPFile.entry(in: data, checksDisabled: client == .antigravity)
    }

    private func file(of client: AgentClient) -> URL {
        func folder(_ variable: String) -> URL? {
            environment[variable].flatMap { $0.isEmpty ? nil : URL(filePath: $0) }
        }
        return switch client {
        case .claudeCode: (folder("CLAUDE_CONFIG_DIR") ?? home).appending(path: ".claude.json")
        case .codex: (folder("CODEX_HOME") ?? home.appending(path: ".codex")).appending(path: "config.toml")
        case .cursor: home.appending(path: ".cursor/mcp.json")
        case .antigravity: home.appending(path: ".gemini/config/mcp_config.json")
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

    /// Resolves `url` without replacing dangling symlinks or non-regular files.
    private static func resolveJSONTarget(_ url: URL) throws -> URL {
        var lst = stat()
        if lstat(url.path, &lst) != 0 {
            if errno == ENOENT { return url }
            throw AgentConnectError()
        }
        let kind = lst.st_mode & S_IFMT
        if kind == S_IFREG { return url }
        if kind == S_IFLNK {
            var targetSt = stat()
            guard stat(url.path, &targetSt) == 0, (targetSt.st_mode & S_IFMT) == S_IFREG else {
                throw AgentConnectError()
            }
            return url.resolvingSymlinksInPath()
        }
        throw AgentConnectError()
    }

    private func editJSON(_ client: AgentClient, _ edit: (Data?) throws -> Data?) throws {
        // A link stays a link: what it points to is written. Dangling links are refused.
        let file = try Self.resolveJSONTarget(file(of: client))
        let files = FileManager.default
        let old = files.fileExists(atPath: file.path) ? try Data(contentsOf: file) : nil
        guard let new = try edit(old), new != old else { return }
        // The file can hold keys of other servers. Use 0600 for new files and empty
        // Antigravity placeholders; preserve permissions on established files.
        let isBlank = old.map(MCPFile.isBlankJSON) ?? true
        let mode = if old != nil, !(client == .antigravity && isBlank) {
            try files.attributesOfItem(atPath: file.path)[.posixPermissions]
        } else {
            0o600
        }
        try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try new.write(to: file, options: .atomic)
        try files.setAttributes([.posixPermissions: mode ?? 0o600], ofItemAtPath: file.path)
    }
}

/// Skyfall's entry in a file with "mcpServers". Edits the text, so that the
/// order and the layout of everything else stay as they are.
enum MCPFile {
    private static let remoteKeyNames: Set<String> = ["url", "serverurl", "httpurl", "sseurl"]

    private static func isStdioEntry(_ fields: [String: Any]) -> Bool {
        if fields.keys.contains(where: { remoteKeyNames.contains($0.lowercased()) }) { return false }
        for key in ["type", "transport"] {
            if let value = fields[key] {
                guard let text = value as? String, text.lowercased() == "stdio" else { return false }
            }
        }
        return true
    }

    static func isBlankJSON(_ data: Data) -> Bool {
        stripBOM(data).allSatisfy { [9, 10, 13, 32].contains($0) }
    }

    private static func isJSONBool(_ value: Any) -> Bool {
        guard let number = value as? NSNumber else { return false }
        return CFGetTypeID(number) == CFBooleanGetTypeID()
    }

    private static func isMCPArgs(_ value: Any?) -> Bool {
        guard let list = value as? [Any], !list.isEmpty, let strings = list as? [String] else { return false }
        return strings.first == "--mcp"
    }

    static func entry(in data: Data, checksDisabled: Bool = true) -> AgentInstaller.Entry? {
        guard let root = try? object(data),
            let entry = servers(of: root)["skyfall"],
            let fields = entry as? [String: Any],
            isStdioEntry(fields),
            let command = fields["command"] as? String
        else { return nil }
        let disabled: Bool
        if checksDisabled, let raw = fields["disabled"] {
            guard isJSONBool(raw) else { return nil }
            disabled = (raw as? Bool) == true
        } else {
            disabled = false
        }
        return AgentInstaller.Entry(
            command: command, servesAgents: isMCPArgs(fields["args"]), disabled: disabled
        )
    }

    static func adding(command: String, to data: Data?, checksDisabled: Bool = true) throws -> Data {
        let quoted = String(decoding: try JSONSerialization.data(
            withJSONObject: command, options: [.fragmentsAllowed, .withoutEscapingSlashes]), as: UTF8.self)
        let freshEntry = "{ \"command\": \(quoted), \"args\": [\"--mcp\"] }"
        let stripped = data.map(stripBOM)
        let isEmpty = data.map(isBlankJSON) ?? true
        let source = isEmpty ? Data("{}\n".utf8) : (stripped ?? Data("{}\n".utf8))
        let bom = isEmpty ? Data() : (data.map { Data($0.prefix($0.count - (stripped?.count ?? $0.count))) } ?? Data())

        var wanted = try object(source)
        var all = servers(of: wanted)
        guard wanted["mcpServers"] == nil || wanted["mcpServers"] is [String: Any] else { throw AgentConnectError() }

        var bytes = [UInt8](source)
        let root = try members(bytes, from: 0)
        if let list = root.members.last(where: { $0.key == "mcpServers" }) {
            let inner = try members(bytes, from: list.value.lowerBound)
            if let old = inner.members.last(where: { $0.key == "skyfall" }) {
                guard var oldFields = all["skyfall"] as? [String: Any], isStdioEntry(oldFields)
                else { throw AgentConnectError() }
                if checksDisabled, let raw = oldFields["disabled"], !isJSONBool(raw) { throw AgentConnectError() }
                let entryObj = try members(bytes, from: old.value.lowerBound)
                var replacements: [(Range<Int>, String)] = []
                var insertions: [String] = []

                oldFields["command"] = command
                if let cmdMember = entryObj.members.first(where: { $0.key == "command" }) {
                    replacements.append((cmdMember.value, quoted))
                } else {
                    insertions.append("\"command\": \(quoted)")
                }
                if !isMCPArgs(oldFields["args"]) {
                    oldFields["args"] = ["--mcp"]
                    if let argsMember = entryObj.members.first(where: { $0.key == "args" }) {
                        replacements.append((argsMember.value, "[\"--mcp\"]"))
                    } else {
                        insertions.append("\"args\": [\"--mcp\"]")
                    }
                }
                if checksDisabled, (oldFields["disabled"] as? Bool) == true {
                    oldFields["disabled"] = false
                    if let disabledMember = entryObj.members.first(where: { $0.key == "disabled" }) {
                        replacements.append((disabledMember.value, "false"))
                    }
                }

                for (range, value) in replacements.sorted(by: { $0.0.lowerBound > $1.0.lowerBound }) {
                    bytes.replaceSubrange(range, with: Array(value.utf8))
                }
                for item in insertions.reversed() {
                    let updatedObj = try members(bytes, from: old.value.lowerBound)
                    insert(item, into: &bytes, updatedObj, indent: "      ", closing: "    ")
                }
                all["skyfall"] = oldFields
            } else {
                all["skyfall"] = ["command": command, "args": ["--mcp"]]
                insert("\"skyfall\": \(freshEntry)", into: &bytes, inner, indent: "    ", closing: "  ")
            }
        } else {
            all["skyfall"] = ["command": command, "args": ["--mcp"]]
            insert(
                "\"mcpServers\": {\n    \"skyfall\": \(freshEntry)\n  }", into: &bytes, root, indent: "  ", closing: "")
        }
        wanted["mcpServers"] = all
        return try checked([UInt8](bom) + bytes, wanted)
    }

    static func removing(from data: Data, expectedCommand: String? = nil) throws -> Data {
        let stripped = stripBOM(data)
        let bom = Data(data.prefix(data.count - stripped.count))
        var wanted = try object(stripped)
        var all = servers(of: wanted)
        guard let existing = all["skyfall"] else { return data }
        guard let fields = existing as? [String: Any],
            isStdioEntry(fields),
            let command = fields["command"] as? String,
            expectedCommand == nil || command == expectedCommand
        else { throw AgentConnectError() }
        all.removeValue(forKey: "skyfall")
        wanted["mcpServers"] = all

        var bytes = [UInt8](stripped)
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
        return try checked([UInt8](bom) + bytes, wanted)
    }

    private static func stripBOM(_ data: Data) -> Data {
        data.starts(with: [0xEF, 0xBB, 0xBF]) ? data.dropFirst(3) : data
    }

    private static func object(_ data: Data) throws -> [String: Any] {
        let body = stripBOM(data)
        guard String(data: body, encoding: .utf8) != nil,
            let object = try JSONSerialization.jsonObject(with: body) as? [String: Any]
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
    @Published private(set) var appURLs: [AgentClient: URL] = [:]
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
        let (found, apps) = await Self.offMain {
            var states: [AgentClient: AgentConnection] = [:]
            var apps: [AgentClient: URL] = [:]
            for client in AgentClient.allCases {
                let state = installer.state(of: client, executable: executable)
                states[client] = state
                if state != .missing, let url = installer.app(for: client) {
                    apps[client] = url
                }
            }
            return (states, apps)
        }
        if appURLs != apps { appURLs = apps }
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
        let executable = executable
        await change(client) { try $0.remove(client, expectedCommand: executable) }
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

/// What the list says about one agent, from its sessions and its limits.
struct AgentPresence {
    /// The names it goes by; mostly one.
    let names: [String]
    let sessions: [ConnectedAgent]
    let limits: [AgentLimits]

    init(names: [String], connected: [ConnectedAgent], limits: [String: AgentLimits]) {
        self.names = names
        sessions = connected.filter { names.contains($0.client) }
        self.limits = names.compactMap { limits[$0] }.filter { !$0.isEmpty }
    }

    var isLive: Bool { !sessions.isEmpty }

    /// Every name there is, now or in the limits.
    static func names(connected: [String], limited: some Sequence<String>) -> [String] {
        Set(connected).union(limited).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// nil when there is nothing to say.
    func detail(l10n: L10n = .english) -> String? {
        var parts: [String] = []
        let folders = sessions.compactMap(\.folder)
        if sessions.count == 1 {
            parts.append(folders.first.map { l10n.format("agents.live.folder", table: .settings, $0) }
                ?? l10n.string("agents.live.detail", table: .settings))
        } else if sessions.count > 1 {
            parts.append(folders.isEmpty
                ? l10n.format("agents.sessions", table: .settings, sessions.count)
                : l10n.format("agents.sessions.folders", table: .settings, sessions.count,
                    folders.joined(separator: l10n.string("limits.listSeparator", table: .settings))))
        }
        parts += limits.map { $0.summary(l10n: l10n) }
        return parts.isEmpty ? nil : parts.joined(separator: l10n.string("separator", table: .settings))
    }

    /// How much each session was used.
    func help(l10n: L10n = .english) -> String {
        sessions.map { session in
            let use = session.use(l10n: l10n)
            return session.folder.map { l10n.format("agents.folder", table: .settings, $0, use) } ?? use
        }.joined(separator: "\n")
    }
}

struct AgentListSection: View {
    @Environment(\.l10n) private var l10n
    @ObservedObject var connector: AgentConnector
    let connected: [ConnectedAgent]
    @Binding var agents: AgentSettings
    var working: String?

    private struct Limited: Identifiable { let id: String }
    @State private var limited: Limited?
    @State private var showsOther = false

    /// Names an agent goes by, now or in the limits.
    private var names: [String] {
        AgentPresence.names(connected: connected.map(\.client), limited: agents.limits.keys)
    }
    /// Agents Skyfall has no Connect button for.
    private var others: [String] { names.filter { name in !AgentClient.allCases.contains { $0.isNamed(name) } } }

    private func presence(_ names: [String]) -> AgentPresence {
        AgentPresence(names: names, connected: connected, limits: agents.limits)
    }

    var body: some View {
        Section {
            ForEach(AgentClient.allCases) { row($0) }
            ForEach(others, id: \.self) { row($0) }
            DisclosureGroup(text("agents.other"), isExpanded: $showsOther) { other }
        } header: {
            Text(text("agents.list"))
                .task { await connector.refresh() }
                // Back from installing an agent, or from Terminal.
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    Task { await connector.refresh() }
                }
        } footer: {
            if connector.isTemporary {
                SettingsFootnote(text("agents.move"), symbol: "exclamationmark.triangle")
            }
        }
        .sheet(item: $limited) { agent in
            AgentLimitsSheet(name: agent.id, limits: Binding(
                get: { agents.limits(for: agent.id) }, set: { agents.setLimits($0, for: agent.id) }
            ))
            .skyfallLocalization(l10n)
        }
    }

    private func badge(_ agent: AgentPresence) -> some View {
        let works = working.map(agent.names.contains) == true
        return HStack(spacing: 5) {
            if works || agent.isLive {
                Circle().fill(works ? .blue : .green).frame(width: 7, height: 7).accessibilityHidden(true)
            } else {
                Image(systemName: "checkmark").font(.caption).accessibilityHidden(true)
            }
            Text(text(works ? "agents.busy" : agent.isLive ? "agents.live" : "agents.added"))
        }
        .font(.callout).foregroundStyle(.secondary)
    }

    /// The menu of a row; `items` come after the limits.
    private func more(
        _ title: String, _ agent: AgentPresence, @ViewBuilder items: () -> some View = { EmptyView() }
    ) -> some View {
        Menu {
            ForEach(agent.names, id: \.self) { name in
                Button(agent.names.count == 1
                    ? text("limits.edit") : l10n.format("limits.label", table: .settings, name)
                ) { limited = Limited(id: name) }
            }
            items()
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(l10n.format("agents.more", table: .settings, title))
    }

    /// An agent that was set up by hand.
    private func row(_ name: String) -> some View {
        let agent = presence([name])
        return HStack(spacing: 8) {
            SettingsRowLabel(
                symbol: "puzzlepiece.extension.fill", tint: .gray, title: name, detail: agent.detail(l10n: l10n) ?? ""
            )
            .help(agent.help(l10n: l10n))
            .accessibilityElement(children: .combine)
            Spacer()
            if agent.isLive { badge(agent) }
            more(name, agent)
        }
    }

    private func text(_ key: String) -> String { l10n.string(key, table: .settings) }

    private func row(_ client: AgentClient) -> some View {
        let state = connector.states[client]
        let agent = presence(names.filter(client.isNamed))
        return HStack(spacing: 8) {
            HStack(spacing: 10) {
                icon(client)
                VStack(alignment: .leading, spacing: 1) {
                    Text(client.name)
                    Text(detail(client, state, agent)).font(.caption)
                        .foregroundStyle(connector.failed.contains(client) ? .red : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .opacity(state == .missing && !agent.isLive ? 0.6 : 1)
            .help(agent.help(l10n: l10n))
            .accessibilityElement(children: .combine)
            Spacer()
            if connector.busy.contains(client) {
                ProgressView().controlSize(.small)
            } else {
                buttons(client, state, agent)
            }
        }
    }

    @ViewBuilder
    private func buttons(_ client: AgentClient, _ state: AgentConnection?, _ agent: AgentPresence) -> some View {
        let command = client.command(executable: connector.executable)
        let failed = connector.failed.contains(client)
        if failed, let command {
            CopyButton(title: text("agents.copyCommand"), text: command).disabled(connector.isTemporary)
        }
        // One set up in another way, such as for one project, is there too.
        let shown = agent.isLive || state == .added
        if shown {
            badge(agent)
        } else if state == .found {
            Button(text("agents.add")) { Task { await connector.connect(client) } }
                .disabled(connector.isTemporary)
                .accessibilityLabel(l10n.format("agents.add.label", table: .settings, client.name))
        }
        let copies = state == .missing && command != nil
        if shown || copies || !agent.names.isEmpty {
            more(client.name, agent) {
                if copies, let command {
                    Button(text("agents.copyCommand")) { copy(command) }.disabled(connector.isTemporary)
                }
                if state == .added {
                    Divider()
                    Button(l10n.format("agents.remove.label", table: .settings, client.name), role: .destructive) {
                        Task { await connector.remove(client) }
                    }
                } else if shown, state == .found {
                    Button(l10n.format("agents.add.label", table: .settings, client.name)) {
                        Task { await connector.connect(client) }
                    }
                    .disabled(connector.isTemporary)
                }
            }
        }
    }

    private func detail(_ client: AgentClient, _ state: AgentConnection?, _ agent: AgentPresence) -> String {
        if connector.busy.contains(client) { return text("agents.changing") }
        if connector.failed.contains(client) {
            return text(client.editsFile ? "agents.failed.file" : "agents.failed.command")
        }
        if let detail = agent.detail(l10n: l10n), agent.isLive || state == .added { return detail }
        switch state {
        case nil: return " "
        case .missing: return text("agents.missing")
        case .found: return text("agents.found")
        case .added: return text("agents.added.detail")
        }
    }

    @ViewBuilder
    private func icon(_ client: AgentClient) -> some View {
        if client.editsFile, connector.states[client] != .missing, let app = connector.appURLs[client] {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
                .resizable().frame(width: 26, height: 26).accessibilityHidden(true)
        } else {
            let (symbol, tint): (String, Color) = switch client {
            case .claudeCode: ("terminal.fill", .orange)
            case .codex: ("chevron.left.forwardslash.chevron.right", .indigo)
            case .cursor: ("cursorarrow", .gray)
            case .antigravity: ("sparkles", .blue)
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

private func copy(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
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
            copy(text)
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(2))
                copied = false
            }
        }
    }
}
