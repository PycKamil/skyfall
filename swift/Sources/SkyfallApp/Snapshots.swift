import AppKit
import CoreGraphics
import Foundation
import SwiftUI
import SkyfallCore
import SkyfallL10n
import SkyfallLips
import SkyfallOnboarding
import SkyfallSession

// ---------------------------------------------------------------------------
// Snapshot harness — ImageRenderer renders the views (no screen recording
// needed) into bench/gui/. One PNG per state, named by state.
//
// SkyfallApp --snapshots [dir]   (default: <repo>/bench/gui)
// SkyfallApp --onboarding-snapshots [dir]
//                                 (default: <repo>/bench/gui; writes
//                                 onboarding/<step>-<appearance>.png)
// ---------------------------------------------------------------------------

@MainActor
enum Snapshots {
    // Drive the same raw events as the session, including for translated snapshots.
    private static func sessionText(_ key: String) -> String {
        L10n.english.string(key, table: .session)
    }

    static func renderAll(to dir: URL, l10n: L10n = .english) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        func sample(_ key: String) -> String { l10n.string(key, table: .app) }
        func mock(_ elapsed: TimeInterval) -> SessionSnapshot {
            var snapshot = DemoSession.mockSnapshot(elapsed: elapsed)
            snapshot.request?.text = sample("sample.request")
            snapshot.target?.appName = sample("sample.finder")
            snapshot.target?.location = sample("sample.desktop")
            return snapshot
        }
        let demo = mock(28)

        try render(barAndCard(demo), l10n: l10n, to: dir, name: "demo-light")
        try render(barAndCard(demo), l10n: l10n, to: dir, name: "demo-dark", dark: true)

        // Idle: the collapsed orb.
        try render(SkyfallOrbView(state: .micMuted).frame(width: 80, height: 80), l10n: l10n, to: dir, name: "idle-orb")

        // The live mark: the voice meter at rising levels (large and at the
        // bar's size), then the muted and idle states.
        try render(markSheet(), l10n: l10n, to: dir, name: "mark-levels")

        // Listening: the mic is live, the bar is expanded, no request yet.
        var listening = SessionSnapshot()
        listening.state = .listening
        listening.micEnabled = true
        listening.inputLevel = 0.42
        listening.target = demo.target
        try render(SkyfallBarView(snapshot: listening), l10n: l10n, to: dir, name: "listening")

        // Model decision: the local model picked an element.
        let modelAction = ProposedAction(
            kind: .click, label: sample("sample.weather"),
            point: CGPoint(x: 960, y: 540), p: 0.97,
            needsConfirmation: false, stage: .model
        )
        var modelSnapshot = mock(12)
        modelSnapshot.progress = 0.6
        modelSnapshot.steps = [
            Step(title: sessionText("step.understand"), status: .completed),
            Step(title: sessionText("step.target"), status: .current, detail: Stage.model.rawValue),
        ]
        modelSnapshot.proposedAction = modelAction
        try render(barAndCard(modelSnapshot), l10n: l10n, to: dir, name: "model-decision")

        // The pointer preview for that decision: ring + label, on the
        // click-through panel's canvas.
        try render(
            PointerPreviewView(action: modelAction, canvasPoint: CGPoint(x: 320, y: 120))
                .frame(width: 760, height: 240),
            l10n: l10n, to: dir, name: "model-decision-pointer"
        )

        // The cursor: every style over the phases of an action and at the
        // corner of the screen, then its Settings tab.
        try render(cursorSheet(l10n: l10n), l10n: l10n, to: dir, name: "cursor-styles")
        for dark in [false, true] {
            for style in CursorStyle.allCases {
                var look = CursorLook()
                look.style = style
                try renderInWindow(
                    Form { CursorSections(look: .constant(look)) }.formStyle(.grouped),
                    size: NSSize(width: SettingsTab.width, height: SettingsTab.cursor.height), dark: dark,
                    l10n: l10n, to: dir, name: "settings-cursor-\(style.rawValue)-\(dark ? "dark" : "light")"
                )
            }
        }

        for dark in [false, true] {
            try renderInWindow(
                Form { PointingSections(pointing: .constant(PointingSettings(answers: dark))) }.formStyle(.grouped),
                size: NSSize(width: SettingsTab.width, height: SettingsTab.pointing.height), dark: dark,
                l10n: l10n, to: dir, name: "settings-pointing-example-\(dark ? "dark" : "light")"
            )
        }

        for dark in [false, true] {
            for mode in ListeningSections.modes {
                try renderInWindow(
                    Form {
                        Section { Toggle(l10n.string("voiceInput", table: .common), isOn: .constant(true)) }
                        ListeningSections(
                            activation: .constant(mode), nameAlone: .constant(dark), staysAwakeSeconds: .constant(0)
                        )
                    }.formStyle(.grouped),
                    size: NSSize(width: SettingsTab.width, height: 520), dark: dark,
                    l10n: l10n, to: dir, name: "settings-listening-\(mode.rawValue)-\(dark ? "dark" : "light")"
                )
            }
        }

        // On for the first time, then in use.
        for dark in [false, true] {
            let agentsModel = AgentsModel(l10n: l10n, connector: AgentConnector(
                installer: nil, executable: "/Applications/Skyfall.app/Contents/MacOS/Skyfall",
                states: dark ? [.claudeCode: .added, .codex: .found, .cursor: .added]
                    : [.claudeCode: .found, .codex: .missing, .cursor: .found]
            ))
            if dark {
                agentsModel.connected = [
                    ConnectedAgent(client: "Claude Code", folder: "skyfall", requests: 9, lastRequest: Date()),
                    ConnectedAgent(client: "Claude Code", folder: "website"),
                    ConnectedAgent(client: "Zed"),
                ]
                agentsModel.activity = [
                    AgentActivity(client: "Claude Code", what: sample("sample.clickFolder"), state: .running),
                    AgentActivity(client: "Claude Code", what: sample("sample.readFinder"), state: .done),
                ]
            }
            let limits = AgentLimits(
                readsOnly: true, apps: ["com.apple.Notes": sample("sample.notes"), "com.apple.Safari": "Safari"],
                until: Date().addingTimeInterval(8 * 3600)
            )
            var agents = AgentSettings(isOn: true)
            if dark { agents.setLimits(limits, for: "Zed") }
            try renderInWindow(
                AgentLimitsSheet(name: "Claude Code", limits: .constant(limits)),
                size: NSSize(width: 440, height: 500), dark: dark,
                l10n: l10n, to: dir, name: "agent-limits-\(dark ? "dark" : "light")"
            )
            try renderInWindow(
                Form {
                    AgentsSections(
                        agents: .constant(agents), model: agentsModel
                    )
                }.formStyle(.grouped),
                size: NSSize(width: SettingsTab.width, height: dark ? 1010 : 830), dark: dark,
                l10n: l10n, to: dir, name: "settings-agents-example-\(dark ? "dark" : "light")"
            )
        }

        try renderInWindow(
            Form { CursorSections(look: .constant(CursorLook(tint: .orange, size: CursorLook.sizes.upperBound))) }
                .formStyle(.grouped),
            size: NSSize(width: SettingsTab.width, height: SettingsTab.cursor.height), dark: true,
            l10n: l10n, to: dir, name: "settings-cursor-large"
        )

        // The tabs with this Mac's own apps, voices and permissions.
        let settings = SettingsController(l10n: l10n)
        settings.models = try? OnboardingController(state: OnboardingState(), l10n: l10n)
        for tab in SettingsTab.allCases {
            for dark in [false, true] {
                try renderInWindow(
                    settings.snapshotView(tab), size: NSSize(width: SettingsTab.width, height: tab.height),
                    dark: dark, l10n: l10n, to: dir, name: "settings-\(tab.snapshotID)-\(dark ? "dark" : "light")"
                )
            }
        }

        for group in ModelGroup.allCases {
            settings.modelGroup = group
            try renderInWindow(
                settings.snapshotView(.models),
                size: NSSize(width: SettingsTab.width, height: SettingsTab.models.height), dark: group == .replies,
                l10n: l10n, to: dir, name: "settings-models-\(group.rawValue)"
            )
        }
        settings.modelGroup = .language

        // An engine that is ready, and one whose model is not on this Mac.
        if let models = settings.models {
            for engine in [VoiceEngineKind.appleSpeechAnalyzer, .parakeet] {
                try renderInWindow(
                    Form {
                        Section(l10n.string("voice.speech", table: .settings)) {
                            SpeechEngineRows(engine: .constant(engine), library: models, state: models.state, showModels: {})
                        }
                    }.formStyle(.grouped),
                    size: NSSize(width: SettingsTab.width, height: 180), dark: false,
                    l10n: l10n, to: dir, name: "settings-voice-engine-\(engine.rawValue)"
                )
            }
        }

        if let models = settings.models {
            let example = ModelRelease(
                version: "1.1", file: "", url: "", sha256: "", bytes: 3_193_123_456,
                notes: ["en": "Finds buttons on the screen almost twice as often."]
            )
            let stages: [(String, ModelUpdater.Stage)] = [
                ("offer", .idle), ("waiting", .waiting), ("trying", .switching),
                ("failed", .failed(l10n.string("model.trial.failed", table: .onboarding))),
            ]
            for (name, stage) in stages {
                models.modelUpdater.show(example, stage)
                try renderInWindow(
                    settings.snapshotView(.models),
                    size: NSSize(width: SettingsTab.width, height: 420), dark: name == "trying",
                    l10n: l10n, to: dir, name: "settings-models-update-\(name)"
                )
            }
        }

        for dark in [false, true] {
            let sample = ReplySample()
            sample.isPlaying = dark
            try renderInWindow(
                Form {
                    Section(l10n.string("voice.replies", table: .settings)) {
                        ReplyVoiceRows(speaks: true, sample: sample, playSample: {}, engineChanged: {}, showModels: {})
                    }
                }.formStyle(.grouped),
                size: NSSize(width: SettingsTab.width, height: 270), dark: dark,
                l10n: l10n, to: dir, name: "settings-replies-\(dark ? "dark" : "light")"
            )
        }

        for (name, words) in [("empty", [:]), ("filled", ["get hub": "GitHub", "duck line": "Dockline"])] {
            try renderInWindow(
                Form { SpeechCorrectionsSection(words: words) }.formStyle(.grouped),
                size: NSSize(width: SettingsTab.width, height: 260), dark: false,
                l10n: l10n, to: dir, name: "settings-corrections-\(name)"
            )
        }

        // The question about a new app, and the same action only shown.
        var permissionSnapshot = modelSnapshot
        permissionSnapshot.apply(.confirmDetails(ConfirmationDetails(
            action: sessionText("verb.click"), target: sample("sample.weatherQuoted"), app: "Safari")))
        permissionSnapshot.apply(.permissionRequest(
            AppPermissionRequest(bundleId: "com.apple.Safari", name: "Safari")))
        var agentSnapshot = permissionSnapshot
        agentSnapshot.apply(.requestedBy("Claude Code"))
        try renderInWindow(
            barAndCard(agentSnapshot), size: NSSize(width: 860, height: 400), dark: true, l10n: l10n, to: dir,
            name: "permission-agent"
        )
        var doubtSnapshot = modelSnapshot
        doubtSnapshot.apply(.requestedBy("Claude Code"))
        var doubtful = ConfirmationDetails(action: sessionText("verb.click"), target: sample("sample.proceed"), app: "Safari")
        doubtful.doubt = sessionText("reason.doubt")
        doubtSnapshot.apply(.confirmDetails(doubtful))
        doubtSnapshot.apply(.confirmRequest)
        try renderInWindow(
            barAndCard(doubtSnapshot), size: NSSize(width: 860, height: 400), dark: true, l10n: l10n, to: dir,
            name: "confirm-doubt"
        )
        var shownSnapshot = modelSnapshot
        shownSnapshot.apply(.shownOnly)
        shownSnapshot.apply(.responseDone(.completed))
        for dark in [false, true] {
            let suffix = dark ? "dark" : "light"
            try renderInWindow(barAndCard(permissionSnapshot), size: NSSize(width: 860, height: 380), dark: dark, l10n: l10n, to: dir, name: "permission-\(suffix)")
            try renderInWindow(barAndCard(shownSnapshot), size: NSSize(width: 860, height: 340), dark: dark, l10n: l10n, to: dir, name: "shown-only-\(suffix)")
        }

        // Vision fallback: the model missed, grounding proposed the point.
        let visionAction = ProposedAction(
            kind: .click, label: sample("sample.weatherLower"),
            point: CGPoint(x: 960, y: 540), p: nil,
            needsConfirmation: false, stage: .vision, visionTarget: sample("sample.weatherLower")
        )
        var visionSnapshot = mock(9)
        visionSnapshot.progress = 0.8
        visionSnapshot.steps = [
            Step(title: sessionText("step.understand"), status: .completed),
            Step(title: sessionText("step.target"), status: .current, detail: Stage.vision.rawValue),
        ]
        visionSnapshot.proposedAction = visionAction
        try render(barAndCard(visionSnapshot), l10n: l10n, to: dir, name: "vision-fallback")

        // The new action vocabulary: the pointer-borne kinds (keycap, type
        // bubble, scroll arrow, open icon) and the card-borne bodies (answer,
        // decline, ask).
        func pointerSnapshot(_ action: ProposedAction, name: String) throws {
            try render(
                PointerPreviewView(action: action, canvasPoint: CGPoint(x: 320, y: 120))
                    .frame(width: 760, height: 240),
                l10n: l10n, to: dir, name: name
            )
        }
        func cardSnapshot(
            _ action: ProposedAction, steps: [Step], name: String
        ) throws {
            var snapshot = mock(10)
            snapshot.progress = 0.75
            snapshot.steps = steps
            snapshot.proposedAction = action
            try render(barAndCard(snapshot), l10n: l10n, to: dir, name: name)
        }

        let pressAction = ProposedAction(
            kind: .key, label: "⌘R", p: nil, needsConfirmation: false,
            stage: .rule, keys: "⌘R"
        )
        try pointerSnapshot(pressAction, name: "press-pointer")

        let typeAction = ProposedAction(
            kind: .type, label: sample("sample.address"), point: CGPoint(x: 320, y: 120), p: nil,
            needsConfirmation: false, stage: .rule, text: sample("sample.pizza")
        )
        try pointerSnapshot(typeAction, name: "type-pointer")

        let scrollAction = ProposedAction(
            kind: .scroll, point: CGPoint(x: 320, y: 120), p: nil,
            needsConfirmation: false, stage: .rule,
            direction: .down, amount: 3
        )
        try pointerSnapshot(scrollAction, name: "scroll-pointer")

        // A plain "scroll down" carries no target element, so it has no
        // screen point and renders as the Skyfall notification banner.
        let scrollNoTargetAction = ProposedAction(
            kind: .scroll, p: nil, needsConfirmation: false, stage: .rule,
            direction: .down, amount: 1
        )
        try pointerSnapshot(scrollNoTargetAction, name: "scroll-banner")

        let openAction = ProposedAction(
            kind: .open, label: sample("sample.calculator"), p: nil,
            needsConfirmation: false, stage: .rule, app: sample("sample.calculator"),
            appBundleId: "com.apple.calculator"
        )
        try pointerSnapshot(openAction, name: "open-pointer")

        try cardSnapshot(
            ProposedAction(
                kind: .answer, p: nil, needsConfirmation: false, stage: .model,
                text: sample("sample.answer")
            ),
            steps: [
                Step(title: sessionText("step.understand"), status: .completed),
                Step(title: sessionText("step.target"), status: .completed, detail: Stage.model.rawValue),
                Step(title: sessionText("step.answer"), status: .current),
            ],
            name: "answer-card"
        )

        try cardSnapshot(
            ProposedAction(
                kind: .decline, p: nil, needsConfirmation: false, stage: .rule,
                text: sample("sample.decline")
            ),
            steps: [
                Step(title: sessionText("step.understand"), status: .completed),
                Step(title: sessionText("step.target"), status: .completed, detail: Stage.rule.rawValue),
                Step(title: sessionText("step.decline"), status: .current),
            ],
            name: "decline-card"
        )

        try cardSnapshot(
            ProposedAction(
                kind: .ask, p: nil, needsConfirmation: false, stage: .model,
                question: L10n.english.format("question.yesNo", table: .session, sample("sample.searchWeb"))
            ),
            steps: [
                Step(title: sessionText("step.understand"), status: .completed),
                Step(title: sessionText("step.target"), status: .completed, detail: Stage.model.rawValue),
                Step(title: sessionText("step.ask"), status: .current),
            ],
            name: "ask-card"
        )

        // Needs confirmation: the proposed action waits for an explicit yes.
        var confirmSnapshot = demo
        var confirmAction = demo.proposedAction!
        confirmAction.needsConfirmation = true
        confirmSnapshot.proposedAction = confirmAction
        confirmSnapshot.confirming = true
        try render(barAndCard(confirmSnapshot), l10n: l10n, to: dir, name: "needs-confirmation")

        // Error: inline in the status line, red, never a modal alert.
        var errorSnapshot = mock(6)
        errorSnapshot.steps = [
            Step(title: sessionText("step.understand"), status: .completed),
            Step(title: sessionText("step.target"), status: .current, detail: Stage.vision.rawValue),
        ]
        errorSnapshot.proposedAction = nil
        errorSnapshot.apply(.error(sessionText("status.capture")))
        try render(barAndCard(errorSnapshot), l10n: l10n, to: dir, name: "error")

        // Reduce Transparency: solid window background instead of material.
        try render(
            barAndCard(demo).environment(\.skyfallReduceTransparency, true),
            l10n: l10n, to: dir, name: "reduce-transparency"
        )

        // The 1440-wide composite: card above bar.
        try render(
            barAndCard(demo).frame(width: 1440, alignment: .center),
            l10n: l10n, to: dir, name: "composite-1440"
        )

        try renderLips(to: dir, l10n: l10n)
    }

    @MainActor
    private static func cursorSheet(l10n: L10n) -> some View {
        let click = ProposedAction(
            kind: .click, label: l10n.string("sample.newFolder", table: .app), point: .zero, p: nil, needsConfirmation: false, stage: .rule)
        let scroll = ProposedAction(
            kind: .scroll, point: .zero, p: nil, needsConfirmation: false, stage: .rule, direction: .down)
        let point = ProposedAction(
            kind: .point, label: l10n.string("sample.share", table: .app), point: .zero, p: nil, needsConfirmation: false, stage: .rule)
        let cells: [(ProposedAction, ActionPhase, CGPoint)] = [
            (click, .proposed, CGPoint(x: 60, y: 50)), (click, .performing, CGPoint(x: 60, y: 50)),
            (scroll, .performing, CGPoint(x: 60, y: 50)), (point, .proposed, CGPoint(x: 60, y: 50)),
            (click, .proposed, CGPoint(x: 290, y: 125)),
        ]
        return VStack(spacing: 8) {
            ForEach(CursorStyle.allCases, id: \.self) { style in
                HStack(spacing: 8) {
                    ForEach(cells.indices, id: \.self) { index in
                        PointerPreviewView(
                            action: cells[index].0, phase: cells[index].1, look: CursorLook(style: style),
                            canvasPoint: cells[index].2
                        )
                        .frame(width: 300, height: 140)
                        .border(.separator)
                    }
                }
            }
        }
        .padding(16)
    }

    /// Three deterministic beats from one request, rendered from the live
    /// SwiftUI panels with mock session data for the README animation.
    @MainActor
    private static func markSheet() -> some View {
        let levels = [0.0, 0.35, 0.65, 1.0]
        func frame(_ level: Double) -> MarkFrame {
            MarkFrame(level: level, phase: 0.9 + level * 1.3, amplitude: 0.11 + 0.36 * level)
        }
        return VStack(spacing: 16) {
            HStack(spacing: 16) {
                ForEach(levels, id: \.self) { level in
                    Canvas { context, size in MarkRenderer.draw(frame(level), in: &context, size: size) }
                        .frame(width: 120, height: 120)
                }
            }
            HStack(spacing: 16) {
                ForEach(levels, id: \.self) { level in
                    Canvas { context, size in MarkRenderer.draw(frame(level), in: &context, size: size) }
                        .frame(width: 30, height: 30)
                }
                SkyfallMarkView(activity: .muted).frame(width: 30, height: 30)
                SkyfallMarkView(activity: .idle).frame(width: 30, height: 30)
                SkyfallMarkView(activity: .idle).frame(width: 44, height: 44)
            }
        }
        .padding(24)
    }

    static func renderReadmeFrames(to dir: URL) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        var understanding = DemoSession.mockSnapshot(elapsed: 2)
        understanding.steps = [
            Step(title: sessionText("step.understand"), status: .current),
            Step(title: sessionText("step.findFiles"), status: .upcoming),
            Step(title: sessionText("step.createFolder"), status: .upcoming),
        ]
        understanding.progress = 0.18
        understanding.statusText = sessionText("status.understand")
        understanding.proposedAction = nil

        let finding = DemoSession.mockSnapshot(elapsed: 8)

        var confirm = DemoSession.mockSnapshot(elapsed: 12)
        confirm.steps = [
            Step(title: sessionText("step.understand"), status: .completed),
            Step(title: sessionText("step.findFiles"), status: .completed),
            Step(title: sessionText("step.createFolder"), status: .current),
        ]
        confirm.progress = 1
        confirm.statusText = sessionText("status.review")
        confirm.proposedAction = ProposedAction(
            kind: .click,
            label: L10n.english.string("sample.newFolder", table: .app),
            point: CGPoint(x: 960, y: 540),
            p: 0.98,
            needsConfirmation: true,
            stage: .model
        )
        confirm.confirming = true

        let beats = [understanding, finding, confirm]
        for (index, snapshot) in beats.enumerated() {
            // In a window: ImageRenderer cannot draw the Confirm button.
            try renderInWindow(
                barAndCard(snapshot)
                    .frame(width: 860, height: 360, alignment: .bottom)
                    .padding(.bottom, 28),
                size: NSSize(width: 860, height: 388), dark: false, to: dir,
                name: String(format: "frame-%02d", index + 1)
            )
        }
        try ReadmeDemo.render(to: dir)
    }

    /// Lip reading: its row in each state, then the pages of practice. It
    /// works on a folder of its own, with empty files for the model.
    static func renderLips(to dir: URL, l10n: L10n = .english) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("skyfall.lips.\(UUID().uuidString)")
        // A path, not a name, for the reason in renderOnboardingStep.
        let suite = scratch.appendingPathComponent("defaults").path
        let defaults = UserDefaults(suiteName: suite)!
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: scratch)
        }
        func lips(model: Bool = true, learnt: Bool = false, on: Bool = true) throws -> LipReading {
            let files = LipFiles(folder: scratch.appendingPathComponent(UUID().uuidString))
            try FileManager.default.createDirectory(at: files.folder, withIntermediateDirectories: true)
            if model { try Data().write(to: files.model) }
            if learnt { try Data().write(to: files.learnt) }
            defaults.set(on, forKey: LipReading.defaultsKey)
            return LipReading(files: files, defaults: defaults)
        }
        let running = try lips(model: false), failed = try lips(model: false), learning = try lips(), learnt = try lips(learnt: true)
        running.download = .running(0.43)
        failed.download = .failed(.noSpace)
        learning.learning = .running(0.62)
        learnt.lesson = Lesson(before: 31, after: 59, kept: true)
        let rows = [
            ("offer", try lips(model: false)), ("downloading", running), ("failed", failed),
            ("on", try lips()), ("learned", learnt), ("off", try lips(on: false)),
        ]
        let pages: [(String, LipReading, LipPracticeView.Step)] = [
            ("practice", try lips(), .practice), ("learning", learning, .learn), ("learned", learnt, .learn),
            ("done", learnt, .done), ("done-skipped", try lips(), .done),
        ]
        for dark in [false, true] {
            let look = dark ? "dark" : "light"
            for (name, lips) in rows {
                try renderInWindow(
                    Form { Section { LipReadingRow(lips: lips, l10n: l10n, place: .settings, practise: {}) } }.formStyle(.grouped),
                    size: NSSize(width: SettingsTab.width, height: 170), dark: dark, l10n: l10n, to: dir, name: "lips-\(name)-\(look)"
                )
            }
            for (name, lips, step) in pages {
                try renderInWindow(
                    LipPracticeView(lips: lips, l10n: l10n, step: step, close: {}).background(Color(nsColor: .windowBackgroundColor)),
                    size: LipPracticeView.size, dark: dark,
                    l10n: l10n, to: dir, name: "lips-page-\(name)-\(look)"
                )
            }
        }
    }

    /// Onboarding: every step in Light and Dark, each on its own scratch
    /// defaults suite so the record never touches the real one. The steps
    /// before the rendered one are marked complete (the rail shows them
    /// done). The download step also renders mid-download and at the
    /// window's minimum size, where its button must still be visible.
    @MainActor
    static func renderOnboarding(to dir: URL, l10n: L10n = .english) async throws {
        let onboarding = dir.appendingPathComponent("onboarding")
        try FileManager.default.createDirectory(at: onboarding, withIntermediateDirectories: true)
        // The download step's scan hashes whatever the model root holds;
        // point it at an empty scratch root so the snapshots show the
        // fresh-user state without hashing the real multi-GB model.
        let scratchModels = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("skyfall.snapshot-models")
        try FileManager.default.createDirectory(
            at: scratchModels, withIntermediateDirectories: true)
        setenv("SKYFALL_MODEL_PATH", scratchModels.path, 1)
        let regular = NSSize(width: 720, height: 600)
        let minimum = NSSize(width: 640, height: 500)
        for dark in [false, true] {
            for step in OnboardingStep.allCases {
                let stepName: String
                switch step {
                case .welcome: stepName = "welcome"
                case .download: stepName = "download"
                case .prepare: stepName = "prepare"
                case .permissions: stepName = "permissions"
                case .tryIt: stepName = "try-it"
                case .done: stepName = "done"
                }
                try await renderOnboardingStep(step, name: stepName, size: regular, dark: dark, l10n: l10n, to: onboarding)
            }
            try await renderOnboardingStep(
                .download, name: "download-minimum", size: minimum, dark: dark, parakeet: true, l10n: l10n, to: onboarding)
            try await renderOnboardingStep(
                .permissions, name: "permissions-needed", size: minimum, dark: dark, granted: false, l10n: l10n, to: onboarding)
            try await renderOnboardingStep(
                .download, name: "download-running", size: regular, dark: dark, downloading: true, l10n: l10n, to: onboarding)
        }
    }

    @MainActor
    private static func renderOnboardingStep(
        _ step: OnboardingStep, name: String, size: NSSize, dark: Bool,
        downloading: Bool = false, parakeet: Bool = false, granted: Bool = true, l10n: L10n, to dir: URL
    ) async throws {
        // A path, not a name: a named suite leaves a file in ~/Library/Preferences
        // even after its domain is removed.
        let suite = NSTemporaryDirectory() + "skyfall.onboarding.snapshot.\(name)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let state = OnboardingState(defaults: defaults)
        for prior in OnboardingStep.allCases where prior.rawValue < step.rawValue {
            state.markComplete(prior)
        }
        let controller = try OnboardingController(state: state, l10n: l10n)
        if parakeet {
            state.setAcceptedTerms(true)
            // Not setVoiceEngine: that also writes the app's real setting.
            state.includeVoice = true
            state.voiceEngine = .parakeet
        }
        var seed: [String: DownloadProgress] = [:]
        if downloading, let model = controller.lock.model.first {
            state.setAcceptedTerms(true)
            state.setDownloadStatus(.running(progress: nil), for: model.id)
            seed[model.id] = DownloadProgress(
                artifactID: model.id, received: model.bytes * 43 / 100, total: model.bytes,
                bytesPerSecond: 24_000_000, timeRemaining: nil
            )
        }
        let view = OnboardingRootView(
            state: state, controller: controller, startingStep: step,
            initialPermissions: PermissionSnapshot(
                accessibility: granted, screenRecording: granted, microphone: false),
            seedProgress: seed, l10n: l10n
        )
        // An offscreen window, not ImageRenderer: that one leaves scroll
        // views blank, which hid the download step from these snapshots.
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        let host = NSHostingView(rootView: view.skyfallLocalization(l10n).environment(\.controlActiveState, .key))
        window.contentView = host
        window.setContentSize(size)
        host.layoutSubtreeIfNeeded()
        // Let onAppear's installed-model scan settle.
        try await Task.sleep(nanoseconds: 300_000_000)
        host.layoutSubtreeIfNeeded()
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { throw SnapshotsError.renderFailed(name) }
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        window.close()
        let file = "\(name)-\(dark ? "dark" : "light")"
        guard let image = rep.cgImage,
              let composited = windowBackgroundComposited(under: image, dark: dark),
              let data = NSBitmapImageRep(cgImage: composited).representation(using: .png, properties: [:])
        else { throw SnapshotsError.renderFailed(file) }
        let url = dir.appendingPathComponent("\(file).png")
        try data.write(to: url)
        print(l10n.format("snapshot.wroteSize", table: .app, url.path, String(composited.width), String(composited.height)))
    }

    /// For views holding AppKit controls, which ImageRenderer leaves blank.
    @MainActor
    static func renderInWindow(
        _ view: some View, size: NSSize, dark: Bool, l10n: L10n = .english, to dir: URL, name: String
    ) throws {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: snapshotContent(
            view.skyfallLocalization(l10n).frame(width: size.width, height: size.height), dark: dark))
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        // Two pixels a point, also when the main display has fewer.
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { throw SnapshotsError.renderFailed(name) }
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        window.close()
        guard let image = rep.cgImage, let composited = backdropComposited(under: image),
              let data = NSBitmapImageRep(cgImage: composited).representation(using: .png, properties: [:])
        else { throw SnapshotsError.renderFailed(name) }
        try data.write(to: dir.appendingPathComponent("\(name).png"))
        print(l10n.format("snapshot.wrote", table: .app, name))
    }

    /// Card above bar, the live stacking (the card anchors above the bar).
    private static func barAndCard(_ snapshot: SessionSnapshot) -> some View {
        VStack(spacing: 18) {
            SkyfallCardView(snapshot: snapshot)
            SkyfallBarView(snapshot: snapshot)
        }
    }

    /// What the rendered view composites over: ImageRenderer has no window
    /// and no desktop, so the snapshot would otherwise float on transparency.
    private enum SnapshotBackdrop {
        /// The desktop-like gradient the overlay panels float over.
        case desktop
        /// The standard window background the onboarding window's content
        /// sits on — the real onboarding window is a standard titled window,
        /// not a panel over the desktop.
        case window
    }

    /// The content the renderer sees: the snapshot-surface flag plus the
    /// appearance the Light/Dark snapshots render in.
    @MainActor
    private static func snapshotContent(
        _ view: some View, dark: Bool
    ) -> AnyView {
        AnyView(
            view
                .environment(\.skyfallSnapshotSurface, true)
                .environment(\.colorScheme, dark ? .dark : .light)
        )
    }

    @MainActor
    private static func render(
        _ view: some View, l10n: L10n, to dir: URL, name: String,
        dark: Bool = false, scale: CGFloat = 2,
        backdrop: SnapshotBackdrop = .desktop
    ) throws {
        // Semantic colors resolve against the process appearance and
        // ImageRenderer has no window, so pin the appearance around the
        // render (the environment alone does not reach NSColor bridging).
        let previousAppearance = NSApplication.shared.appearance
        NSApplication.shared.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        defer { NSApplication.shared.appearance = previousAppearance }
        let renderer = ImageRenderer(content: snapshotContent(view.skyfallLocalization(l10n), dark: dark))
        renderer.scale = scale
        renderer.isOpaque = false
        guard let cgImage = renderer.cgImage else {
            throw SnapshotsError.renderFailed(name)
        }
        let composited: CGImage
        switch backdrop {
        case .desktop: composited = backdropComposited(under: cgImage) ?? cgImage
        case .window: composited = windowBackgroundComposited(under: cgImage, dark: dark) ?? cgImage
        }
        let rep = NSBitmapImageRep(cgImage: composited)
        guard let data = rep.representation(using: .png, properties: [:]) else {
            throw SnapshotsError.renderFailed(name)
        }
        let url = dir.appendingPathComponent("\(name).png")
        try data.write(to: url)
        print(l10n.format("snapshot.wroteSize", table: .app, url.path, String(composited.width), String(composited.height)))
    }

    /// A soft desktop-like gradient (grey-blue sky above, hill green below)
    /// composited under the rendered view, so the translucent snapshot fills
    /// read as frosted glass over a desktop, like the running app.
    private static func backdropComposited(under image: CGImage) -> CGImage? {
        let width = image.width, height = image.height
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        let colors = [
            CGColor(colorSpace: space, components: [0.66, 0.70, 0.77, 1])!,
            CGColor(colorSpace: space, components: [0.81, 0.83, 0.86, 1])!,
            CGColor(colorSpace: space, components: [0.47, 0.56, 0.40, 1])!,
        ] as CFArray
        guard let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0, 0.55, 1]) else { return nil }
        // CG origin is bottom-left.
        context.drawLinearGradient(
            gradient,
            start: CGPoint(x: 0, y: CGFloat(height)), end: CGPoint(x: 0, y: 0),
            options: []
        )
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    /// The standard window background, resolved per appearance: the
    /// onboarding window's content view is transparent, so its content reads
    /// over `NSColor.windowBackgroundColor` — the snapshot fills the same
    /// color first and looks like the real standard window.
    private static func windowBackgroundComposited(under image: CGImage, dark: Bool) -> CGImage? {
        let width = image.width, height = image.height
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!
        // Resolve inside the drawing appearance: .cgColor outside it drops
        // back to the catalog default (white) in every appearance.
        var cgColor: CGColor = NSColor.windowBackgroundColor.cgColor
        appearance.performAsCurrentDrawingAppearance {
            cgColor = NSColor.windowBackgroundColor.cgColor
        }
        context.setFillColor(cgColor)
        context.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        return context.makeImage()
    }
}

enum SnapshotsError: Error {
    case renderFailed(String)
}
