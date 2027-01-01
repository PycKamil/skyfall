import Darwin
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
            == #"{"mcpServers": {"a": {}, "skyfall": { "command": "/a \"b\"", "args": ["--mcp"] }, "b": {}}}"#)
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
        let installer = AgentInstaller(home: home, environment: [:], folders: [], cursorApp: { home })
        #expect(AgentInstaller(home: home, environment: [:], folders: [], cursorApp: { nil })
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
        return AgentInstaller(home: home, environment: [:], folders: [bin], cursorApp: { nil }, timeout: 5)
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

    @Test("Agents are known by the names they give themselves")
    func names() {
        #expect(AgentClient.claudeCode.isNamed("claude-code") && AgentClient.claudeCode.isNamed("Claude Code"))
        #expect(AgentClient.codex.isNamed("codex-mcp-client") && AgentClient.cursor.isNamed("cursor-vscode"))
        #expect(!AgentClient.claudeCode.isNamed("claude-ai") && !AgentClient.codex.isNamed("My Codex"))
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

    @Test("T3 Code round-trip preserves unrelated settings, ordering, and boolean enabled")
    func t3RoundTrip() throws {
        let files = [
            "{\n  \"defaultModelSelection\": {\"provider\": \"codex\", \"ratio\": 1.50},\n  \"disabledAgentMcpServers\": [\"skyfall\"],\n  \"eagerMcpServers\": [\"other\"],\n  \"mcpServers\": {\n    \"b\": { \"enabled\": true, \"transport\": { \"type\": \"stdio\", \"command\": \"x\", \"args\": [], \"env\": [{\"name\": \"K\", \"value\": \"a}\\\"{,\", \"sensitive\": true}] } },\n    \"a\": { \"enabled\": false, \"transport\": { \"type\": \"http\", \"url\": \"https:\\/\\/e.com\", \"headers\": [] } }\n  },\n  \"favorites\": [1, {\"d\": null}]\n}\n",
            "{\"theme\":\"dark\",\"mcpServers\":{\"a\":{}},\"k\":\"ż\"}",
            "{\n\t\"providerInstances\": {},\n\t\"mcpServers\": {\n\t\t\"a\": {}\n\t}\n}",
        ]
        for file in files {
            let added = try MCPFile.addingT3(command: app, to: Data(file.utf8))
            #expect(MCPFile.t3Entry(in: added) == .init(command: app, servesAgents: true, enabled: true))
            let obj = try #require(JSONSerialization.jsonObject(with: added) as? [String: Any])
            let servers = try #require(obj["mcpServers"] as? [String: Any])
            let skyfall = try #require(servers["skyfall"] as? [String: Any])
            let enabledValue = try #require(skyfall["enabled"])
            #expect(CFGetTypeID(enabledValue as CFTypeRef) == CFBooleanGetTypeID())
            #expect(enabledValue as? Bool == true)
            let transport = try #require(skyfall["transport"] as? [String: Any])
            #expect(transport["type"] as? String == "stdio")
            #expect(transport["command"] as? String == app)
            #expect(transport["args"] as? [String] == ["--mcp"])
            #expect((transport["env"] as? [Any])?.isEmpty == true)
            #expect(text(try MCPFile.removingT3(from: added, expectedCommand: app)) == file)
        }
    }

    @Test("T3 Code adds cleanly without a file or mcpServers, and preserves extra fields on reconnect")
    func t3AddingAndReconnecting() throws {
        let whole = """
            {
              "mcpServers": {
                "skyfall": { "enabled": true, "transport": { "type": "stdio", "command": "\(app)", "args": ["--mcp"], "env": [] } }
              }
            }

            """
        for file in [nil, "", " \n", "{}\n", "{\"mcpServers\": {}}\n"] as [String?] {
            let added = try MCPFile.addingT3(command: app, to: file.map { Data($0.utf8) })
            #expect(MCPFile.t3Entry(in: added) == .init(command: app, servesAgents: true, enabled: true))
            if file != "{\"mcpServers\": {}}\n" { #expect(text(added) == whole) }
        }
        let existing = """
            {
              "otherSetting": true,
              "mcpServers": {
                "skyfall": {
                  "enabled": false,
                  "note": "keep",
                  "transport": {
                    "type": "stdio",
                    "command": "/old/Skyfall",
                    "args": ["--legacy"],
                    "env": [{ "name": "SKYFALL_LOG", "value": "debug", "sensitive": false }],
                    "custom": 42
                  }
                }
              }
            }
            """
        #expect(MCPFile.t3Entry(in: Data(existing.utf8))
            == .init(command: "/old/Skyfall", servesAgents: false, enabled: false))
        let updated = try MCPFile.addingT3(command: app, to: Data(existing.utf8))
        #expect(MCPFile.t3Entry(in: updated) == .init(command: app, servesAgents: true, enabled: true))
        let obj = try #require(JSONSerialization.jsonObject(with: updated) as? [String: Any])
        #expect(obj["otherSetting"] as? Bool == true)
        let skyfall = try #require((obj["mcpServers"] as? [String: Any])?["skyfall"] as? [String: Any])
        #expect(skyfall["note"] as? String == "keep")
        let transport = try #require(skyfall["transport"] as? [String: Any])
        #expect(transport["command"] as? String == app)
        #expect(transport["args"] as? [String] == ["--mcp"])
        #expect(transport["custom"] as? Int == 42)
        let env = try #require(transport["env"] as? [[String: Any]])
        #expect(env.count == 1 && env[0]["name"] as? String == "SKYFALL_LOG" && env[0]["value"] as? String == "debug")
    }

    @Test("T3 Code treats omitted enabled as true, false as disabled, and rejects non-booleans")
    func t3EnabledHandling() throws {
        let omitted = #"{"mcpServers":{"skyfall":{"transport":{"type":"stdio","command":"/Skyfall","args":["--mcp"]}}}}"#
        #expect(MCPFile.t3Entry(in: Data(omitted.utf8)) == .init(command: "/Skyfall", servesAgents: true, enabled: true))

        let disabled = #"{"mcpServers":{"skyfall":{"enabled":false,"transport":{"type":"stdio","command":"/Skyfall","args":["--mcp"]}}}}"#
        #expect(MCPFile.t3Entry(in: Data(disabled.utf8)) == .init(command: "/Skyfall", servesAgents: true, enabled: false))

        let intEnabled = #"{"mcpServers":{"skyfall":{"enabled":1,"transport":{"type":"stdio","command":"/Skyfall","args":["--mcp"]}}}}"#
        #expect(MCPFile.t3Entry(in: Data(intEnabled.utf8)) == nil)
        #expect(throws: (any Error).self) { try MCPFile.addingT3(command: app, to: Data(intEnabled.utf8)) }
        #expect(throws: (any Error).self) { try MCPFile.removingT3(from: Data(intEnabled.utf8), expectedCommand: "/Skyfall") }
    }

    @Test("T3 Code refuses remote, non-stdio, flat, malformed, duplicate-key and foreign entries", arguments: [
        #"{"mcpServers":{"skyfall":{"enabled":true,"transport":{"type":"http","url":"https://example.com/mcp"}}}}"#,
        #"{"mcpServers":{"skyfall":{"enabled":true,"transport":{"type":"stdio","command":"/Skyfall","url":"https://example.com/mcp"}}}}"#,
        #"{"mcpServers":{"skyfall":{"url":"https://example.com/mcp","transport":{"type":"stdio","command":"/Skyfall"}}}}"#,
        #"{"mcpServers":{"skyfall":{"command":"/Skyfall","args":["--mcp"]}}}"#,
        #"{"mcpServers":{"skyfall":"nope"}}"#,
        #"{"mcpServers":{"skyfall":{"enabled":true,"transport":{"type":"stdio","command":"/Skyfall","args":["--mcp"],"env":{}}}}}"#,
        #"{"mcpServers":[]}"#,
        #"{"mcpServers":{},"mcpServers":{}}"#,
        #"{"mcpServers":{"skyfall":{"enabled":true,"transport":{"type":"stdio","command":"/a","args":["--mcp"]}},"skyfall":{"enabled":true,"transport":{"type":"stdio","command":"/b","args":["--mcp"]}}}}"#,
        #"{"mcpServers":{"skyfall":{"enabled":true,"transport":{"type":"stdio","command":"/a","command":"/b","args":["--mcp"]}}}}"#,
        #"{"mcpServers":{"skyfall":{"enabled":true,"transport":{"type":"stdio","command":"/a","args":["--mcp"],"env":[{"name":"A","name":"B","value":"1"}]}}}}"#,
        "{ // comment\n \"mcpServers\": {} }",
    ])
    func t3Refused(file: String) {
        #expect(MCPFile.t3Entry(in: Data(file.utf8)) == nil)
        #expect(throws: (any Error).self) { try MCPFile.addingT3(command: app, to: Data(file.utf8)) }
        #expect(throws: (any Error).self) { try MCPFile.removingT3(from: Data(file.utf8), expectedCommand: app) }
    }

    @Test("T3 Code refuses removing an entry owned by a different command")
    func t3RefusesForeignRemoval() {
        let foreign = #"{"mcpServers":{"skyfall":{"enabled":true,"transport":{"type":"stdio","command":"/usr/local/bin/other","args":["--mcp"],"env":[]}}}}"#
        #expect(throws: (any Error).self) { try MCPFile.removingT3(from: Data(foreign.utf8), expectedCommand: app) }
        #expect(throws: (any Error).self) { try MCPFile.removingT3(from: Data(foreign.utf8)) }
        let oldSkyfall = #"{"mcpServers":{"skyfall":{"enabled":true,"transport":{"type":"stdio","command":"/old/Skyfall","args":["--mcp"],"env":[]}}}}"#
        #expect(throws: (any Error).self) { try MCPFile.removingT3(from: Data(oldSkyfall.utf8), expectedCommand: app) }
        #expect(throws: Never.self) { _ = try MCPFile.removingT3(from: Data(oldSkyfall.utf8)) }
    }

    @Test("T3 Code respects app presence, T3CODE_HOME, permissions, symlinks, and non-regular files")
    func t3Filesystem() throws {
        let home = try scratch()
        defer { try? FileManager.default.removeItem(at: home) }
        let files = FileManager.default
        let settings = home.appending(path: ".t3/userdata/settings.json")
        let installer = AgentInstaller(home: home, environment: [:], folders: [], cursorApp: { nil }, t3CodeApp: { home })

        // Missing app bundle even when settings.json exists.
        try files.createDirectory(at: settings.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: settings)
        #expect(AgentInstaller(home: home, environment: [:], folders: [], cursorApp: { nil }, t3CodeApp: { nil })
            .state(of: .t3Code, executable: app) == .missing)
        try files.removeItem(at: home.appending(path: ".t3"))

        // Fresh install creates userdata with 0700 and settings.json with 0600.
        #expect(installer.state(of: .t3Code, executable: app) == .found)
        try installer.connect(.t3Code, executable: app)
        #expect(installer.state(of: .t3Code, executable: app) == .added)
        #expect(installer.state(of: .t3Code, executable: "/new") == .found)
        #expect(try files.attributesOfItem(atPath: settings.deletingLastPathComponent().path)[.posixPermissions] as? Int == 0o700)
        #expect(try files.attributesOfItem(atPath: settings.path)[.posixPermissions] as? Int == 0o600)
        try installer.remove(.t3Code, executable: app)
        #expect(installer.state(of: .t3Code, executable: app) == .found)

        // Empty existing file with 0644 gets tightened to 0600.
        try Data(" \n".utf8).write(to: settings)
        try files.setAttributes([.posixPermissions: 0o644], ofItemAtPath: settings.path)
        try installer.connect(.t3Code, executable: app)
        #expect(try files.attributesOfItem(atPath: settings.path)[.posixPermissions] as? Int == 0o600)

        // Valid symlink preserves link and target permissions (0640).
        let real = home.appending(path: "dotfiles-t3.json")
        let initial = "{\"disabledAgentMcpServers\":[\"skyfall\"],\"mcpServers\":{\"a\":{}}}"
        try files.removeItem(at: settings)
        try Data(initial.utf8).write(to: real)
        try files.setAttributes([.posixPermissions: 0o640], ofItemAtPath: real.path)
        try files.createSymbolicLink(at: settings, withDestinationURL: real)
        try installer.connect(.t3Code, executable: app)
        #expect(try files.destinationOfSymbolicLink(atPath: settings.path) == real.path)
        #expect(try files.attributesOfItem(atPath: real.path)[.posixPermissions] as? Int == 0o640)
        #expect(installer.state(of: .t3Code, executable: app) == .added)
        try installer.remove(.t3Code, executable: app)
        #expect(try String(contentsOf: real, encoding: .utf8) == initial)

        // Relative symlink with `..` inside a symlinked parent directory resolves via parent realpath.
        let realRoot = home.appending(path: "real-root")
        let realUserdata = realRoot.appending(path: "userdata")
        let sharedSettings = realRoot.appending(path: "shared/t3.json")
        let symlinkParentHome = home.appending(path: "sym-home")
        let symlinkUserdata = symlinkParentHome.appending(path: ".t3/userdata")
        try files.createDirectory(at: realUserdata, withIntermediateDirectories: true)
        try files.createDirectory(at: sharedSettings.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.createDirectory(at: symlinkUserdata.deletingLastPathComponent(), withIntermediateDirectories: true)
        let sharedInitial = "{\"keep\":true,\"mcpServers\":{}}"
        try Data(sharedInitial.utf8).write(to: sharedSettings)
        try files.setAttributes([.posixPermissions: 0o640], ofItemAtPath: sharedSettings.path)
        try files.createSymbolicLink(at: symlinkUserdata, withDestinationURL: realUserdata)
        try files.createSymbolicLink(atPath: realUserdata.appending(path: "settings.json").path, withDestinationPath: "../shared/t3.json")
        let symlinkParentInstaller = AgentInstaller(
            home: symlinkParentHome, environment: [:], folders: [], cursorApp: { nil }, t3CodeApp: { home }
        )
        try symlinkParentInstaller.connect(.t3Code, executable: app)
        #expect(symlinkParentInstaller.state(of: .t3Code, executable: app) == .added)
        #expect(try files.attributesOfItem(atPath: sharedSettings.path)[.posixPermissions] as? Int == 0o640)
        try symlinkParentInstaller.remove(.t3Code, executable: app)
        let sharedObj = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: sharedSettings)) as? [String: Any])
        #expect(sharedObj["keep"] as? Bool == true)

        // Dangling symlink is refused and does not create target.
        let missing = home.appending(path: "missing-target.json")
        try files.removeItem(at: settings)
        try files.createSymbolicLink(at: settings, withDestinationURL: missing)
        #expect(throws: (any Error).self) { try installer.connect(.t3Code, executable: app) }
        #expect(throws: (any Error).self) { try installer.remove(.t3Code, executable: app) }
        #expect(!files.fileExists(atPath: missing.path))

        // Symlink loop is refused.
        let loopA = home.appending(path: "loop-a.json")
        let loopB = home.appending(path: "loop-b.json")
        try files.removeItem(at: settings)
        try files.createSymbolicLink(at: loopA, withDestinationURL: loopB)
        try files.createSymbolicLink(at: loopB, withDestinationURL: loopA)
        try files.createSymbolicLink(at: settings, withDestinationURL: loopA)
        #expect(throws: (any Error).self) { try installer.connect(.t3Code, executable: app) }

        // Directory and FIFO are refused.
        try files.removeItem(at: settings)
        try files.createDirectory(at: settings, withIntermediateDirectories: true)
        #expect(throws: (any Error).self) { try installer.connect(.t3Code, executable: app) }
        try files.removeItem(at: settings)
        #expect(mkfifo(settings.path, 0o600) == 0)
        #expect(throws: (any Error).self) { try installer.connect(.t3Code, executable: app) }

        // T3CODE_HOME overrides default ~/.t3 location.
        let custom = home.appending(path: "custom-t3")
        let customSettings = custom.appending(path: "userdata/settings.json")
        let customInstaller = AgentInstaller(
            home: home, environment: ["T3CODE_HOME": custom.path], folders: [], cursorApp: { nil }, t3CodeApp: { home }
        )
        try customInstaller.connect(.t3Code, executable: app)
        #expect(files.fileExists(atPath: customSettings.path))
        #expect(customInstaller.state(of: .t3Code, executable: app) == .added)
    }

    @Test("T3 Code naming and AgentConnector refusal for foreign command")
    @MainActor func t3NamesAndConnector() async throws {
        #expect(AgentClient.t3Code.isNamed("T3 Code") && AgentClient.t3Code.isNamed("T3 Code (Beta)"))
        #expect(AgentClient.t3Code.isNamed("t3-code") && AgentClient.t3Code.isNamed("t3code-peer") && AgentClient.t3Code.isNamed("t3_code"))
        #expect(!AgentClient.t3Code.isNamed("my t3 code") && !AgentClient.t3Code.isNamed("t3") && !AgentClient.t3Code.isNamed("t3codespace"))
        #expect(AgentClient.t3Code.command(executable: app) == nil)
        #expect(AgentClient.t3Code.usesFile)

        let home = try scratch()
        defer { try? FileManager.default.removeItem(at: home) }
        let settings = home.appending(path: ".t3/userdata/settings.json")
        try FileManager.default.createDirectory(at: settings.deletingLastPathComponent(), withIntermediateDirectories: true)
        let foreign = #"{"mcpServers":{"skyfall":{"enabled":true,"transport":{"type":"stdio","command":"/usr/local/bin/other","args":["--mcp"],"env":[]}}}}"#
        try Data(foreign.utf8).write(to: settings)
        let installer = AgentInstaller(home: home, environment: [:], folders: [], cursorApp: { nil }, t3CodeApp: { home })
        let connector = AgentConnector(installer: installer, executable: app)
        await connector.refresh()
        #expect(connector.states[.t3Code] == .found)
        await connector.remove(.t3Code)
        #expect(connector.failed == [.t3Code])
        #expect(try String(contentsOf: settings, encoding: .utf8) == foreign)
    }
}
