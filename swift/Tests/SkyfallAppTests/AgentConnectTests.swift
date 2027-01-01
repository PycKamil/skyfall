import Foundation
import SkyfallSession
import Testing
@testable import SkyfallApp

@Suite struct AgentConnectTests {
    private let app = "/Applications/Skyfall.app/Contents/MacOS/Skyfall"

    private func text(_ data: Data) -> String { String(decoding: data, as: UTF8.self) }

    private func scratch() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "skyfall-connect-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @Test("Adding keeps the order and layout of the file, and removing gives it back")
    func roundTrip() throws {
        let files = [
            "{\n  \"z\": 1.50,\n  \"mcpServers\": {\n    \"b\": { \"command\": \"x\", \"env\": {\"K\": \"a}\\\"{,\"} },\n    \"a\": {\"url\": \"https:\\/\\/e.com\"}\n  },\n  \"c\": [1, {\"d\": null}]\n}\n",
            "{\"mcpServers\":{\"a\":{}},\"k\":\"ż\"}",
            "{\n\t\"mcpServers\": {\n\t\t\"a\": {}\n\t}\n}",
        ]
        for file in files {
            let added = try MCPFile.adding(command: app, to: Data(file.utf8))
            #expect(MCPFile.entry(in: added) == .init(command: app, servesAgents: true))
            #expect(text(try MCPFile.removing(from: added)) == file)
        }
    }

    @Test("Adding works without a file, a list or a server, and replaces an old entry")
    func adding() throws {
        let whole = """
            {
              "mcpServers": {
                "skyfall": { "command": "\(app)", "args": ["--mcp"] }
              }
            }

            """
        for file in [nil, "", " \n", "{}\n", "{\"mcpServers\": {}}\n"] as [String?] {
            let added = try MCPFile.adding(command: app, to: file.map { Data($0.utf8) })
            #expect(MCPFile.entry(in: added)?.command == app)
            if file != "{\"mcpServers\": {}}\n" { #expect(text(added) == whole) }
        }
        let old = #"{"mcpServers": {"a": {}, "skyfall": {"command": "/old", "args": []}, "b": {}}}"#
        #expect(MCPFile.entry(in: Data(old.utf8)) == .init(command: "/old", servesAgents: false))
        #expect(text(try MCPFile.adding(command: "/a \"b\"", to: Data(old.utf8)))
            == #"{"mcpServers": {"a": {}, "skyfall": {"command": "/a \"b\"", "args": ["--mcp"]}, "b": {}}}"#)
        #expect(text(try MCPFile.removing(from: Data(old.utf8))) == #"{"mcpServers": {"a": {}, "b": {}}}"#)
    }

    @Test("A file that is not plain JSON is refused", arguments: [
        "{ // mine\n \"mcpServers\": {} }", "[]", "{\"mcpServers\": []}", "{\"mcpServers\": {", "\"{\"",
    ])
    func refused(file: String) {
        #expect(throws: (any Error).self) { try MCPFile.adding(command: app, to: Data(file.utf8)) }
    }

    @Test("Codex's own table is read")
    func codex() {
        let toml = """
            [mcp_servers.other]
            command = "x"

            [mcp_servers.skyfall]
            command = "/A \\"b\\"/Skyfall"
            args = ["--mcp"]

            [mcp_servers.skyfall.env]
            command = "no"
            """
        #expect(AgentInstaller.codexEntry(toml) == .init(command: "/A \"b\"/Skyfall", servesAgents: true))
        #expect(AgentInstaller.codexEntry("[mcp_servers.skyfall2]\ncommand = \"x\"") == nil)
    }

    @Test("Cursor's file keeps its permissions and its link; a broken one is not touched")
    func cursor() throws {
        let home = try scratch()
        defer { try? FileManager.default.removeItem(at: home) }
        let files = FileManager.default
        let real = home.appending(path: "dotfiles.json")
        let link = home.appending(path: ".cursor/mcp.json")
        let installer = AgentInstaller(
            home: home, environment: [:], folders: [], cursorApp: { home }, antigravityApp: { nil }
        )
        #expect(AgentInstaller(home: home, environment: [:], folders: [], cursorApp: { nil }, antigravityApp: { nil })
            .state(of: .cursor, executable: app) == .missing)

        #expect(installer.state(of: .cursor, executable: app) == .found)
        try installer.connect(.cursor, executable: app)
        #expect(installer.state(of: .cursor, executable: app) == .added)
        #expect(installer.state(of: .cursor, executable: "/new") == .found)
        #expect(try files.attributesOfItem(atPath: link.path)[.posixPermissions] as? Int == 0o600)

        try files.removeItem(at: link)
        try Data("{\"mcpServers\":{\"a\":{}}}".utf8).write(to: real)
        try files.setAttributes([.posixPermissions: 0o640], ofItemAtPath: real.path)
        try files.createSymbolicLink(at: link, withDestinationURL: real)
        try installer.connect(.cursor, executable: app)
        #expect(try files.destinationOfSymbolicLink(atPath: link.path) == real.path)
        #expect(try files.attributesOfItem(atPath: real.path)[.posixPermissions] as? Int == 0o640)
        try installer.remove(.cursor)
        #expect(try String(contentsOf: real, encoding: .utf8) == "{\"mcpServers\":{\"a\":{}}}")

        try Data("{ broken".utf8).write(to: real)
        #expect(throws: (any Error).self) { try installer.connect(.cursor, executable: app) }
        #expect(try String(contentsOf: real, encoding: .utf8) == "{ broken")
    }

    /// Stands in for `claude`: notes its arguments and writes the entry.
    private func fakeClaude(in home: URL, does body: String) throws -> AgentInstaller {
        let bin = home.appending(path: "bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let tool = bin.appending(path: "claude")
        try Data("#!/bin/sh\necho \"$@\" >> log\n\(body)\n".utf8).write(to: tool)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        return AgentInstaller(
            home: home, environment: [:], folders: [bin], cursorApp: { nil }, antigravityApp: { nil }, timeout: 5
        )
    }

    @Test("Claude Code is changed with its own command, and an old entry goes first")
    func command() throws {
        let home = try scratch()
        defer { try? FileManager.default.removeItem(at: home) }
        let installer = try fakeClaude(in: home, does: """
            if [ "$2" = remove ]; then echo '{}' > .claude.json
            else echo "{\\"mcpServers\\":{\\"skyfall\\":{\\"command\\":\\"$7\\",\\"args\\":[\\"$8\\"]}}}" > .claude.json; fi
            """)
        #expect(installer.state(of: .codex, executable: app) == .missing)
        #expect(installer.state(of: .claudeCode, executable: app) == .found)
        try installer.connect(.claudeCode, executable: "/old")
        #expect(installer.state(of: .claudeCode, executable: app) == .found)
        try installer.connect(.claudeCode, executable: app)
        #expect(installer.state(of: .claudeCode, executable: app) == .added)
        try installer.remove(.claudeCode)
        #expect(installer.state(of: .claudeCode, executable: app) == .found)
        #expect(try String(contentsOf: home.appending(path: "log"), encoding: .utf8) == """
            mcp add --scope user skyfall -- /old --mcp
            mcp remove --scope user skyfall
            mcp add --scope user skyfall -- \(app) --mcp
            mcp remove --scope user skyfall

            """)
    }

    @Test("A command that fails, does nothing or hangs is not taken for done", arguments: ["exit 1", "exit 0", "exec sleep 20"])
    @MainActor func failure(body: String) async throws {
        let home = try scratch()
        defer { try? FileManager.default.removeItem(at: home) }
        var installer = try fakeClaude(in: home, does: body)
        installer.timeout = 1
        let connector = AgentConnector(installer: installer, executable: app)
        await connector.refresh()
        await connector.connect(.claudeCode)
        #expect(connector.failed == [.claudeCode])
        #expect(connector.busy.isEmpty)
        #expect(connector.states[.claudeCode] == .found)
    }

    @Test("Antigravity is detected via app, CLI, or non-empty data dir")
    func antigravityDiscovery() throws {
        let files = FileManager.default
        let home = try scratch()
        defer { try? files.removeItem(at: home) }
        #expect(AgentInstaller(home: home, environment: [:], folders: [], antigravityApp: { nil })
            .state(of: .antigravity, executable: app) == .missing)

        // Bare config file and empty leftover data dir do not count as installed.
        let config = home.appending(path: ".gemini/config/mcp_config.json")
        try files.createDirectory(at: config.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: config)
        let dataDir = home.appending(path: ".gemini/antigravity-cli")
        try files.createDirectory(at: dataDir, withIntermediateDirectories: true)
        #expect(AgentInstaller(home: home, environment: [:], folders: [], antigravityApp: { nil })
            .state(of: .antigravity, executable: app) == .missing)

        // App bundle present.
        #expect(AgentInstaller(home: home, environment: [:], folders: [], antigravityApp: { home })
            .state(of: .antigravity, executable: app) == .found)

        // Non-empty data dir counts as installed (e.g. ACP Registry install without app/CLI).
        try Data("{}".utf8).write(to: dataDir.appending(path: "settings.json"))
        #expect(AgentInstaller(home: home, environment: [:], folders: [], antigravityApp: { nil })
            .state(of: .antigravity, executable: app) == .found)

        // `agy` and `antigravity` binaries count, directories do not.
        for name in ["agy", "antigravity"] {
            let cliHome = try scratch()
            defer { try? files.removeItem(at: cliHome) }
            let bin = cliHome.appending(path: "bin")
            try files.createDirectory(at: bin.appending(path: name), withIntermediateDirectories: true)
            #expect(AgentInstaller(home: cliHome, environment: [:], folders: [bin], antigravityApp: { nil })
                .state(of: .antigravity, executable: app) == .missing)
            let binary = bin.appending(path: name)
            try files.removeItem(at: binary)
            try Data("#!/bin/sh\nexit 0\n".utf8).write(to: binary)
            try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)
            #expect(AgentInstaller(home: cliHome, environment: [:], folders: [bin], antigravityApp: { nil })
                .state(of: .antigravity, executable: app) == .found)
        }
    }

    @Test("Antigravity preserves fields, respects disabled, protects symlinks, and sets 0600 on new or empty files")
    func antigravity() throws {
        let home = try scratch()
        defer { try? FileManager.default.removeItem(at: home) }
        let files = FileManager.default
        let config = home.appending(path: ".gemini/config/mcp_config.json")
        let installer = AgentInstaller(home: home, environment: [:], folders: [], antigravityApp: { home })

        // New file gets 0600.
        try installer.connect(.antigravity, executable: app)
        #expect(installer.state(of: .antigravity, executable: app) == .added)
        #expect(try files.attributesOfItem(atPath: config.path)[.posixPermissions] as? Int == 0o600)

        // Empty 0-byte placeholder with 0644 is tightened to 0600.
        try Data().write(to: config)
        try files.setAttributes([.posixPermissions: 0o644], ofItemAtPath: config.path)
        try installer.connect(.antigravity, executable: app)
        #expect(try files.attributesOfItem(atPath: config.path)[.posixPermissions] as? Int == 0o600)

        // Updating a disabled entry re-enables it while preserving extra fields.
        let existing = """
            {"mcpServers":{"skyfall":{"command":"/old","args":["--mcp"],"disabled":true,"disabledTools":["screenshot"],"env":{"LANG":"en_US.UTF-8"}}}}
            """
        try Data(existing.utf8).write(to: config)
        #expect(installer.state(of: .antigravity, executable: "/old") == .found)
        try installer.connect(.antigravity, executable: app)
        #expect(installer.state(of: .antigravity, executable: app) == .added)
        let root = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: config)) as? [String: Any])
        let entry = try #require((root["mcpServers"] as? [String: Any])?["skyfall"] as? [String: Any])
        #expect(entry["disabled"] as? Bool == false)
        #expect(entry["disabledTools"] as? [String] == ["screenshot"])
        #expect(entry["env"] as? [String: String] == ["LANG": "en_US.UTF-8"])
        try installer.remove(.antigravity, expectedCommand: app)
        #expect(installer.state(of: .antigravity, executable: app) == .found)

        // Valid symlink preserves link and non-empty target permissions; dangling symlink is refused.
        let real = home.appending(path: "dotfiles.json")
        try files.removeItem(at: config)
        try Data("{\"mcpServers\":{\"other\":{}}}".utf8).write(to: real)
        try files.setAttributes([.posixPermissions: 0o640], ofItemAtPath: real.path)
        try files.createSymbolicLink(at: config, withDestinationURL: real)
        try installer.connect(.antigravity, executable: app)
        #expect(try files.destinationOfSymbolicLink(atPath: config.path) == real.path)
        #expect(try files.attributesOfItem(atPath: real.path)[.posixPermissions] as? Int == 0o640)

        let missingTarget = home.appending(path: "missing.json")
        try files.removeItem(at: config)
        try files.createSymbolicLink(at: config, withDestinationURL: missingTarget)
        #expect(throws: (any Error).self) { try installer.connect(.antigravity, executable: app) }
        #expect(try files.destinationOfSymbolicLink(atPath: config.path) == missingTarget.path)
    }

    @Test("MCPFile validates args order, disabled scoping, remote entries, and expectedCommand")
    func mcpValidation() throws {
        let badArgs = #"{"mcpServers":{"skyfall":{"command":"/app","args":["--demo","--mcp"]}}}"#
        #expect(MCPFile.entry(in: Data(badArgs.utf8))?.servesAgents == false)

        let strDisabled = #"{"mcpServers":{"skyfall":{"command":"/app","args":["--mcp"],"disabled":"true"}}}"#
        #expect(MCPFile.entry(in: Data(strDisabled.utf8), checksDisabled: true) == nil)
        #expect(MCPFile.entry(in: Data(strDisabled.utf8), checksDisabled: false)?.servesAgents == true)
        #expect(throws: (any Error).self) { try MCPFile.adding(command: app, to: Data(strDisabled.utf8)) }
        _ = try MCPFile.adding(command: app, to: Data(strDisabled.utf8), checksDisabled: false)

        for remote in [
            #"{"mcpServers":{"skyfall":{"serverUrl":"https://example.com/mcp"}}}"#,
            #"{"mcpServers":{"skyfall":{"command":"/app","args":["--mcp"],"type":"sse"}}}"#,
        ] {
            #expect(MCPFile.entry(in: Data(remote.utf8)) == nil)
            #expect(throws: (any Error).self) { try MCPFile.adding(command: app, to: Data(remote.utf8)) }
            #expect(throws: (any Error).self) { try MCPFile.removing(from: Data(remote.utf8)) }
        }

        let other = #"{"mcpServers":{"skyfall":{"command":"/other","args":["--mcp"]}}}"#
        #expect(throws: (any Error).self) { try MCPFile.removing(from: Data(other.utf8), expectedCommand: app) }
    }

    @Test("Agents are known by the names they give themselves")
    func names() {
        #expect(AgentClient.claudeCode.isNamed("claude-code") && AgentClient.claudeCode.isNamed("Claude Code"))
        #expect(AgentClient.codex.isNamed("codex-mcp-client") && AgentClient.cursor.isNamed("cursor-vscode"))
        #expect(AgentClient.antigravity.isNamed("antigravity-client") && AgentClient.antigravity.isNamed("Antigravity"))
        #expect(!AgentClient.claudeCode.isNamed("claude-ai") && !AgentClient.codex.isNamed("My Codex"))
        #expect(!AgentClient.antigravity.isNamed("antigravity-proxy") && !AgentClient.antigravity.isNamed("gravity"))
        #expect(AgentClient.antigravity.command(executable: "/a b") == nil)
        #expect(AgentClient.codex.command(executable: "/a b") == "codex mcp add skyfall -- '/a b' --mcp")
    }

    @Test("A row tells of every session and of the limits")
    func presence() {
        let connected = [
            ConnectedAgent(client: "claude-code", folder: "site"), ConnectedAgent(client: "claude-code", folder: "app"),
            ConnectedAgent(client: "Zed"), ConnectedAgent(client: "Codex", folder: "site"),
        ]
        func row(_ name: String) -> AgentPresence {
            AgentPresence(names: [name], connected: connected, limits: ["Zed": AgentLimits(readsOnly: true), "Old": AgentLimits(apps: [:])])
        }
        #expect(row("claude-code").detail() == "2 sessions: site, app")
        #expect(row("claude-code").help() == "Folder “site” · Not used yet\nFolder “app” · Not used yet")
        #expect(row("Zed").detail() == "In use now \u{00B7} Reads only")
        #expect(row("Codex").detail() == "In use in “site”")
        #expect(row("Old").detail() == "No apps" && !row("Old").isLive)
        #expect(row("cursor-vscode").detail() == nil)
    }
}
