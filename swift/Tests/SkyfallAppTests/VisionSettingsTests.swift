import AppKit
import Foundation
import SkyfallCore
import SkyfallL10n
import SwiftUI
import Testing
@testable import SkyfallApp

@MainActor
private func findViews<T: NSView>(of type: T.Type, in root: NSView, into out: inout [T]) {
    if let match = root as? T { out.append(match) }
    for sub in root.subviews {
        findViews(of: type, in: sub, into: &out)
    }
}

@MainActor
private func switches(in root: NSView) -> [NSSwitch] {
    var out: [NSSwitch] = []
    findViews(of: NSSwitch.self, in: root, into: &out)
    return out.sorted { $0.convert($0.bounds, to: nil).midY > $1.convert($1.bounds, to: nil).midY }
}

@MainActor
private func textFields(in root: NSView) -> [NSTextField] {
    var out: [NSTextField] = []
    findViews(of: NSTextField.self, in: root, into: &out)
    return out
        .filter { $0.isEditable }
        .sorted { $0.convert($0.bounds, to: nil).midY > $1.convert($1.bounds, to: nil).midY }
}

@MainActor
private final class VisionSectionHarness {
    let suite: String
    let defaults: UserDefaults
    let store: VisionAnswerSettings
    let window: NSWindow
    private(set) var root: NSView?
    private(set) var mountCount = 0

    init() throws {
        _ = NSApplication.shared
        let suite = NSTemporaryDirectory() + "skyfall-vision-settings-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        self.suite = suite
        self.defaults = defaults
        self.store = VisionAnswerSettings(defaults: defaults)
        let window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: 520, height: 620),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        self.window = window
    }

    func mount() {
        mountCount += 1
        let store = self.store
        let host = NSHostingView(
            rootView: Form {
                VisionAnswerSection(settings: store) {}
            }
            .formStyle(.grouped)
            .skyfallLocalization(.english)
        )
        host.frame = NSRect(x: 0, y: 0, width: 520, height: 620)
        window.contentView = host
        root = host
        settle()
    }

    func settle() {
        root?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.12))
        root?.layoutSubtreeIfNeeded()
    }

    var fields: [NSTextField] {
        guard let root else { return [] }
        return textFields(in: root)
    }

    var switches: [NSSwitch] {
        guard let root else { return [] }
        return SkyfallAppTests.switches(in: root)
    }

    func type(_ value: String, intoFieldAt index: Int) {
        let field = fields[index]
        window.makeKey()
        window.makeFirstResponder(field)
        if let editor = field.currentEditor() as? NSTextView {
            editor.selectAll(nil)
            editor.insertText(value, replacementRange: editor.selectedRange())
        } else {
            field.stringValue = value
            let note = Notification(
                name: Notification.Name(rawValue: "NSControlTextDidChangeNotification"), object: field
            )
            field.textDidChange(note)
            if let action = field.action {
                _ = NSApp.sendAction(action, to: field.target, from: field)
            }
        }
        settle()
        window.makeFirstResponder(nil)
        settle()
    }

    func cleanup() {
        window.contentView = nil
        window.close()
        defaults.removePersistentDomain(forName: suite)
    }
}

@MainActor @Suite(.serialized) struct VisionSettingsTests {
    @Test("Live window resolution defaults to fast, reloads on change and hides when sharing is revoked")
    func windowResolutionControl() throws {
        _ = NSApplication.shared
        let suite = NSTemporaryDirectory() + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = VisionAnswerSettings(defaults: defaults)
        store.enabled = true
        store.server = "http://127.0.0.1:8080"
        store.model = "local"
        store.allowLiveScreen = true
        var changes = 0
        let host = NSHostingView(rootView: Form {
            VisionAnswerSection(settings: store) { changes += 1 }
        }.formStyle(.grouped).skyfallLocalization(.english))
        host.frame = NSRect(x: 0, y: 0, width: 550, height: 700)
        let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = host
        func settle() {
            RunLoop.main.run(until: Date().addingTimeInterval(0.12))
            host.layoutSubtreeIfNeeded()
        }
        settle()
        let controls = switches(in: host)
        try #require(controls.count == 3)
        #expect(controls[2].state == .off)
        controls[2].performClick(nil)
        settle()
        #expect(store.highResolutionWindow)
        #expect(changes == 1)
        controls[1].performClick(nil)
        settle()
        #expect(!store.allowLiveScreen)
        #expect(switches(in: host).count == 2)
        #expect(changes == 2)
    }

    @Test("Settings -> Models tab lays out Vision Answering alongside Performance")
    func modelsTabRendersVisionSection() throws {
        _ = NSApplication.shared
        let settings = SettingsController()
        settings.select(.models)
        let window = try #require(settings.sheetWindow)
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        window.layoutIfNeeded()

        #expect(SettingsTab.models.height == 720)
        #expect(window.frame.height >= 700)
        let contentView = try #require(window.contentView)
        // Performance has "Faster answers" switch, Vision Answering has "Enable local vision answering" switch.
        #expect(switches(in: contentView).count >= 2)
    }

    @Test("VisionAnswerSection real controls enforce opt-in, loopback validation, and separate live consent")
    func visionAnswerSectionLiveControls() throws {
        _ = NSApplication.shared
        let suitePath = NSTemporaryDirectory() + "skyfall-app-vision-ui-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suitePath))
        defaults.removePersistentDomain(forName: suitePath)
        defer { defaults.removePersistentDomain(forName: suitePath) }

        let store = VisionAnswerSettings(defaults: defaults)
        var reloadCount = 0

        let window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: 520, height: 520),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        defer { window.close() }

        func mount() {
            let host = NSHostingView(
                rootView: Form {
                    VisionAnswerSection(settings: store) { reloadCount += 1 }
                }
                .formStyle(.grouped)
                .skyfallLocalization(.english)
            )
            host.frame = NSRect(x: 0, y: 0, width: 520, height: 520)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.12))
            host.layoutSubtreeIfNeeded()
        }

        // 1. Default OFF: only the main Enable switch is rendered, OFF; zero editable text fields.
        mount()
        #expect(!store.enabled)
        #expect(!store.allowLiveScreen)
        #expect(store.status(environment: [:]) == .disabled)
        let initialSwitches = switches(in: window.contentView!)
        #expect(initialSwitches.count == 1)
        #expect(initialSwitches[0].state == .off)
        #expect(initialSwitches[0].isEnabled)
        #expect(textFields(in: window.contentView!).isEmpty)

        // 2. Click the real Enable switch ON: reveals server + model text fields and a DISABLED live switch.
        initialSwitches[0].performClick(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.12))
        window.contentView!.layoutSubtreeIfNeeded()
        #expect(store.enabled)
        #expect(reloadCount == 1)
        let expandedSwitches = switches(in: window.contentView!)
        #expect(expandedSwitches.count == 2)
        #expect(expandedSwitches[0].state == .on)
        #expect(expandedSwitches[1].state == .off)
        #expect(!expandedSwitches[1].isEnabled)
        #expect(textFields(in: window.contentView!).count == 2)

        // 3. Non-loopback cloud URL is rejected and keeps live-window switch disabled.
        store.server = "https://api.openai.com"
        store.model = "gpt-4o"
        mount()
        if case .invalid(let reason) = store.status(environment: [:]) {
            #expect(reason.contains("http://") || reason.contains("loopback"))
        } else {
            Issue.record("expected cloud URL to be invalid")
        }
        let cloudSwitches = switches(in: window.contentView!)
        #expect(cloudSwitches.count == 2)
        #expect(!cloudSwitches[1].isEnabled)

        // 4. Valid loopback server + model displays both values and enables the separate live-window switch.
        store.server = "http://127.0.0.1:8080"
        store.model = "Qwen3-VL-2B-Instruct-4bit"
        mount()
        #expect(store.status(environment: [:]) == .readyExplicitOnly(model: "Qwen3-VL-2B-Instruct-4bit"))
        let fields = textFields(in: window.contentView!)
        #expect(fields.map(\.stringValue) == ["http://127.0.0.1:8080", "Qwen3-VL-2B-Instruct-4bit"])
        let readySwitches = switches(in: window.contentView!)
        #expect(readySwitches.count == 2)
        #expect(readySwitches[1].state == .off)
        #expect(readySwitches[1].isEnabled)

        // 5. Click the real live-window consent switch ON -> readyLiveWindow + reload callback.
        readySwitches[1].performClick(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.12))
        #expect(store.allowLiveScreen)
        #expect(store.status(environment: [:]) == .readyLiveWindow(model: "Qwen3-VL-2B-Instruct-4bit"))
        #expect(reloadCount == 2)

        // 6. Click the real Enable switch OFF -> turns adapter off AND revokes live-window consent.
        readySwitches[0].performClick(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.12))
        #expect(!store.enabled)
        #expect(!store.allowLiveScreen)
        #expect(store.status(environment: [:]) == .disabled)
        #expect(reloadCount == 3)

        // 7. Turn Off & Clear removes all 4 keys cleanly.
        store.disableAndClear()
        mount()
        #expect(switches(in: window.contentView!).count == 1)
        #expect(textFields(in: window.contentView!).isEmpty)
        #expect(store.status(environment: [:]) == .disabled)
    }

    @Test("Vision drafts validate and normalize without accepting unsafe addresses")
    func draftValidationNormalizesAndRejectsUnsafeAddresses() {
        let valid = VisionAnswerDraft(
            enabled: true, server: "  http://127.0.0.1:9090/v1/  ", model: "  Qwen3-VL  ",
            allowLiveScreen: false
        )
        #expect(valid.status == .readyExplicitOnly(model: "Qwen3-VL"))
        #expect(valid.configIsValid)
        let normalized = valid.validated()
        #expect(normalized?.server == "http://127.0.0.1:9090")
        #expect(normalized?.model == "Qwen3-VL")

        let live = VisionAnswerDraft(
            enabled: true, server: "http://127.0.0.1:9090", model: "Qwen3-VL", allowLiveScreen: true
        )
        #expect(live.status == .readyLiveWindow(model: "Qwen3-VL"))

        for server in [
            "https://api.openai.com",
            "http://user:secret@127.0.0.1:8080",
            "http://127.0.0.1:8080/?token=secret#frag",
            "http://127.0.0.1:8080/chat",
            "",
        ] {
            let draft = VisionAnswerDraft(
                enabled: true, server: server, model: "local", allowLiveScreen: true
            )
            guard case .invalid(let reason) = draft.status else {
                Issue.record("expected invalid draft for \(server)")
                continue
            }
            #expect(!reason.isEmpty)
            #expect(!draft.configIsValid)
            #expect(draft.validated()?.server == nil)
        }

        let cloudModel = VisionAnswerDraft(
            enabled: true, server: "http://127.0.0.1:8080", model: "local-cloud", allowLiveScreen: false
        )
        if case .invalid(let reason) = cloudModel.status {
            #expect(reason.contains("cloud"))
        } else {
            Issue.record("expected cloud model to be invalid")
        }
        #expect(cloudModel.validated()?.server == nil)

        let off = VisionAnswerDraft(
            enabled: false, server: "http://127.0.0.1:8080", model: "local", allowLiveScreen: false
        )
        #expect(off.status == .disabled)
        #expect(!off.configIsValid)
    }

    @Test("Rejected server drafts stay in the view, are never stored, revoke live sharing and turn status invalid without a remount")
    func rejectedDraftsNeverStored() throws {
        let harness = try VisionSectionHarness()
        defer { harness.cleanup() }
        harness.store.enabled = true
        harness.store.server = "http://127.0.0.1:8080"
        harness.store.model = "local"
        harness.store.allowLiveScreen = true
        harness.store.highResolutionWindow = true
        harness.mount()
        let root = harness.root
        #expect(harness.switches.count == 3)
        #expect(harness.switches[1].state == .on)
        #expect(harness.fields.map(\.stringValue) == ["http://127.0.0.1:8080", "local"])

        let unsafeDrafts = [
            "https://api.openai.com",
            "http://user:secret@127.0.0.1:8080",
            "http://127.0.0.1:8080/?token=secret#frag",
            "http://127.0.0.1:8080/chat",
        ]
        for draft in unsafeDrafts {
            harness.type(draft, intoFieldAt: 0)
            #expect(harness.store.server == "http://127.0.0.1:8080")
            #expect(harness.store.model == "local")
            #expect(!harness.store.allowLiveScreen)
            #expect(harness.store.status(environment: [:]) == .readyExplicitOnly(model: "local"))
            #expect(harness.fields[0].stringValue == draft)
            #expect(harness.switches.count == 2)
            #expect(harness.switches[1].state == .off)
            #expect(!harness.switches[1].isEnabled)
            #expect(harness.root === root)
            #expect(harness.mountCount == 1)
            let saved = harness.defaults.persistentDomain(forName: harness.suite) ?? [:]
            let server = saved[VisionAnswerSettings.serverKey] as? String
            let model = saved[VisionAnswerSettings.modelKey] as? String
            #expect(server == "http://127.0.0.1:8080")
            #expect(model == "local")
            for value in [server ?? "", model ?? ""] {
                #expect(!value.contains("secret"))
                #expect(!value.contains("token"))
                #expect(!value.contains("frag"))
                #expect(!value.contains("openai.com"))
            }
            let draftStatus = VisionAnswerDraft(
                enabled: true, server: draft, model: "local", allowLiveScreen: false
            ).status
            guard case .invalid = draftStatus else {
                Issue.record("expected invalid status for \(draft)")
                continue
            }
        }
        harness.type("http://127.0.0.1:9090/v1/", intoFieldAt: 0)
        #expect(harness.store.server == "http://127.0.0.1:9090")
        #expect(harness.store.model == "local")
        #expect(harness.switches.count == 2)
        #expect(harness.switches[1].isEnabled)
        #expect(harness.root === root)
        #expect(harness.mountCount == 1)
    }

    @Test("Typing valid drafts saves only normalized values, revokes live sharing and updates validity without a remount")
    func typingValidDraftsNormalizesAndUpdatesValidity() throws {
        let harness = try VisionSectionHarness()
        defer { harness.cleanup() }
        harness.store.enabled = true
        harness.store.server = "http://127.0.0.1:8080"
        harness.store.model = "local"
        harness.store.allowLiveScreen = true
        harness.mount()
        let root = harness.root
        #expect(harness.switches.count == 3)
        #expect(harness.switches[1].state == .on)

        harness.type("http://127.0.0.1:9090/v1/", intoFieldAt: 0)
        #expect(harness.store.server == "http://127.0.0.1:9090")
        #expect(harness.defaults.string(forKey: VisionAnswerSettings.serverKey) == "http://127.0.0.1:9090")
        #expect(harness.store.model == "local")
        #expect(!harness.store.allowLiveScreen)
        #expect(harness.store.status(environment: [:]) == .readyExplicitOnly(model: "local"))
        #expect(harness.switches.count == 2)
        #expect(harness.switches[1].state == .off)
        #expect(harness.switches[1].isEnabled)
        #expect(harness.root === root)

        harness.type("  local-cloud  ", intoFieldAt: 1)
        #expect(harness.store.model == "local")
        #expect(harness.store.server == "http://127.0.0.1:9090")
        #expect(harness.fields[1].stringValue == "  local-cloud  ")
        #expect(!harness.switches[1].isEnabled)
        #expect(harness.root === root)

        harness.type("  Qwen3-VL-2B-Instruct-4bit  ", intoFieldAt: 1)
        #expect(harness.store.model == "Qwen3-VL-2B-Instruct-4bit")
        #expect(harness.store.server == "http://127.0.0.1:9090")
        #expect(harness.defaults.string(forKey: VisionAnswerSettings.modelKey) == "Qwen3-VL-2B-Instruct-4bit")
        #expect(harness.switches[1].isEnabled)
        #expect(harness.root === root)
        #expect(harness.mountCount == 1)

        harness.switches[1].performClick(nil)
        harness.settle()
        #expect(harness.store.allowLiveScreen)
        #expect(harness.store.status(environment: [:]) == .readyLiveWindow(model: "Qwen3-VL-2B-Instruct-4bit"))
        #expect(harness.switches.count == 3)
        #expect(harness.switches[1].state == .on)
        #expect(harness.root === root)
    }

    @Test("An out-of-view defaults change after a UI grant fails closed in the Settings view")
    func outOfViewRecipientChangeFailsClosedInView() throws {
        let harness = try VisionSectionHarness()
        defer { harness.cleanup() }
        harness.store.enabled = true
        harness.store.server = "http://127.0.0.1:8080"
        harness.store.model = "local"
        harness.store.allowLiveScreen = true
        harness.mount()
        #expect(harness.store.allowLiveScreen)
        #expect(harness.store.status(environment: [:]) == .readyLiveWindow(model: "local"))
        #expect(harness.switches.count == 3)
        #expect(harness.switches[1].state == .on)

        harness.defaults.set("http://127.0.0.1:9090", forKey: VisionAnswerSettings.serverKey)
        harness.mount()
        #expect(!harness.store.allowLiveScreen)
        #expect(harness.store.status(environment: [:]) == .readyExplicitOnly(model: "local"))
        #expect(harness.switches.count == 2)
        #expect(harness.switches[1].state == .off)
        #expect(harness.switches[1].isEnabled)
        #expect(harness.mountCount == 2)

        harness.mount()
        #expect(!harness.store.allowLiveScreen)
        #expect(harness.switches.count == 2)
        #expect(harness.switches[1].state == .off)
    }

    @Test("Legacy CLI defaults stay off in Settings and enabling them does not keep stale live sharing")
    func legacyDefaultsStayOffUntilEnabled() throws {
        let harness = try VisionSectionHarness()
        defer { harness.cleanup() }
        harness.defaults.set("http://127.0.0.1:8080", forKey: VisionAnswerSettings.serverKey)
        harness.defaults.set("local", forKey: VisionAnswerSettings.modelKey)
        harness.defaults.set(true, forKey: VisionAnswerSettings.allowLiveScreenKey)
        harness.mount()
        #expect(harness.switches.count == 2)
        #expect(harness.switches[0].state == .off)
        #expect(harness.switches[1].state == .off)
        #expect(!harness.switches[1].isEnabled)
        #expect(harness.fields.map(\.stringValue) == ["http://127.0.0.1:8080", "local"])
        #expect(harness.defaults.object(forKey: VisionAnswerSettings.enabledKey) == nil)
        #expect(harness.defaults.bool(forKey: VisionAnswerSettings.allowLiveScreenKey))
        #expect(harness.defaults.object(forKey: VisionAnswerSettings.allowLiveRecipientKey) == nil)
        #expect(!harness.store.appEnabled)
        #expect(!harness.store.appAllowLiveScreen)

        harness.switches[0].performClick(nil)
        harness.settle()
        #expect(harness.store.appEnabled)
        #expect(!harness.store.allowLiveScreen)
        #expect(!harness.store.appAllowLiveScreen)
        #expect(harness.switches.count == 2)
        #expect(harness.switches[0].state == .on)
        #expect(harness.switches[1].state == .off)
        #expect(harness.switches[1].isEnabled)
        #expect(harness.defaults.object(forKey: VisionAnswerSettings.allowLiveScreenKey) != nil)
        #expect(!harness.defaults.bool(forKey: VisionAnswerSettings.allowLiveScreenKey))
        #expect(harness.defaults.object(forKey: VisionAnswerSettings.allowLiveRecipientKey) == nil)
        #expect(harness.store.status(environment: [:]) == .readyExplicitOnly(model: "local"))

        harness.mount()
        #expect(harness.switches.count == 2)
        #expect(harness.switches[0].state == .on)
        #expect(harness.switches[1].state == .off)
        #expect(harness.store.status(environment: [:]) == .readyExplicitOnly(model: "local"))
    }

    @Test("An app live flag without a recipient record fails closed in Settings")
    func appLiveFlagWithoutRecipientFailsClosed() throws {
        let harness = try VisionSectionHarness()
        defer { harness.cleanup() }
        harness.store.enabled = true
        harness.store.server = "http://127.0.0.1:8080"
        harness.store.model = "local"
        harness.defaults.set(true, forKey: VisionAnswerSettings.allowLiveScreenKey)
        harness.defaults.removeObject(forKey: VisionAnswerSettings.allowLiveRecipientKey)
        harness.mount()
        #expect(harness.store.appEnabled)
        #expect(!harness.store.appAllowLiveScreen)
        #expect(!harness.store.allowLiveScreen)
        #expect(harness.switches.count == 2)
        #expect(harness.switches[0].state == .on)
        #expect(harness.switches[1].state == .off)
        #expect(harness.switches[1].isEnabled)
        #expect(harness.defaults.object(forKey: VisionAnswerSettings.allowLiveScreenKey) != nil)
        #expect(!harness.defaults.bool(forKey: VisionAnswerSettings.allowLiveScreenKey))
        #expect(harness.defaults.object(forKey: VisionAnswerSettings.allowLiveRecipientKey) == nil)
        #expect(harness.store.status(environment: [:]) == .readyExplicitOnly(model: "local"))
    }

    @Test("An observed recipient mismatch in Settings does not revive live sharing when the endpoint returns")
    func outOfViewRecipientMismatchDoesNotReviveInView() throws {
        let harness = try VisionSectionHarness()
        defer { harness.cleanup() }
        harness.store.enabled = true
        harness.store.server = "http://127.0.0.1:8080"
        harness.store.model = "local"
        harness.store.allowLiveScreen = true
        harness.mount()
        #expect(harness.store.allowLiveScreen)
        #expect(harness.store.status(environment: [:]) == .readyLiveWindow(model: "local"))
        #expect(harness.switches.count == 3)
        #expect(harness.switches[1].state == .on)

        harness.defaults.set("http://127.0.0.1:9090", forKey: VisionAnswerSettings.serverKey)
        harness.mount()
        #expect(!harness.store.allowLiveScreen)
        #expect(harness.store.status(environment: [:]) == .readyExplicitOnly(model: "local"))
        #expect(harness.switches.count == 2)
        #expect(harness.switches[1].state == .off)

        harness.defaults.set("http://127.0.0.1:8080", forKey: VisionAnswerSettings.serverKey)
        harness.mount()
        #expect(!harness.store.allowLiveScreen)
        #expect(harness.store.status(environment: [:]) == .readyExplicitOnly(model: "local"))
        #expect(harness.switches.count == 2)
        #expect(harness.switches[1].state == .off)
    }
}
