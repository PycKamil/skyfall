import AppKit
import Foundation
import SkyfallCore
import SkyfallL10n
import SkyfallOnboarding
import SkyfallSession

// ---------------------------------------------------------------------------
// SkyfallApp — the agent app (mock: GUI.png)
//
//   SkyfallApp                 live (RealSession)
//   SkyfallApp --mcp           relay between a coding agent (stdio) and the app
//   SkyfallApp --demo          scripted timeline (DemoSession)
//   SkyfallApp --snapshots     render bench/gui/*.png and exit
//   SkyfallApp --onboarding-snapshots render each step in both appearances
//   SkyfallApp --snapshot-language <de|en|ko|pl|zh-Hans> for either snapshot set
//   SkyfallApp --readme-frames render the README demo's mock PNG frames
//   SkyfallApp --focus-test    --demo + panel/focus assertions, then exit
//   SkyfallApp --dark          force Dark Mode (design review)
//   SkyfallApp --light         force Light Mode (design review)
//   SkyfallApp --allow-capture debug-only: panels keep the default
//                              sharingType so `screencapture` sees them
//   SkyfallApp --onboarding-autopilot debug-only: the scripted fresh-user
//                              onboarding run (a release assembly needs
//                              SKYFALL_DEBUG=1; the fake model is served
//                              from a loopback test server)
// ---------------------------------------------------------------------------

let arguments = Array(CommandLine.arguments.dropFirst())

// Started by a coding agent: pass its calls on to the running app. No window,
// no Dock icon, and nothing but the protocol on stdout.
if arguments.first == "--mcp" { AgentRelay.run() }

let l10n = L10n.resolved()
var demoMode = false
var focusTest = false
var snapshotsRequested = false
var readmeFramesRequested = false
var onboardingSnapshotsRequested = false
var snapshotLanguage = UILanguage.english
var snapshotsDir: String? = nil
var realCheckWav: String? = nil
var requestText: String? = nil
var logEvents = false
var allowCapture = false
var darkAppearance = false
var lightAppearance = false
var onboardingAutopilot = false
var axDumpPath: String? = nil

var index = 0
while index < arguments.count {
    switch arguments[index] {
    case "--demo":
        demoMode = true
    case "--focus-test":
        focusTest = true
    case "--log-events":
        logEvents = true
    case "--allow-capture":
        allowCapture = true
    case "--dark":
        darkAppearance = true
    case "--light":
        lightAppearance = true
    case "--snapshots", "--readme-frames", "--onboarding-snapshots":
        let flag = arguments[index]
        if flag == "--snapshots" { snapshotsRequested = true }
        if flag == "--readme-frames" { readmeFramesRequested = true }
        if flag == "--onboarding-snapshots" { onboardingSnapshotsRequested = true }
        if index + 1 < arguments.count, !arguments[index + 1].hasPrefix("--") {
            index += 1
            snapshotsDir = arguments[index]
        }
    case "--snapshot-language":
        index += 1
        guard index < arguments.count, let language = UILanguage.parse(arguments[index]) else {
            let list = UILanguage.available.map(\.rawValue).joined(separator: ", ")
            let message = l10n.format("snapshot.languageUsage", table: .app, list)
            FileHandle.standardError.write(Data("\(message)\n".utf8))
            exit(2)
        }
        snapshotLanguage = language
    case "--onboarding-autopilot":
        onboardingAutopilot = true
    case "--ax-dump":
        index += 1
        if index < arguments.count, !arguments[index].hasPrefix("--") {
            axDumpPath = arguments[index]
        }
    case "--real-check":
        index += 1
        if index < arguments.count { realCheckWav = arguments[index] }
    case "--request":
        index += 1
        if index < arguments.count { requestText = arguments[index] }
    default:
        break
    }
    index += 1
}

// --real-check: one fixture WAV through the voice stack (VAD + ASR), under
// scripts/memguard.sh like every model process.
if let realCheckWav {
    do {
        let session = RealSession()
        let transcript = try await session.voiceCheck(wav: URL(fileURLWithPath: realCheckWav))
        print(transcript)
        exit(0)
    } catch {
        let message = l10n.format("cli.checkFailed", table: .app, String(describing: error))
        FileHandle.standardError.write(Data("\(message)\n".utf8))
        exit(1)
    }
}

if snapshotsRequested || readmeFramesRequested || onboardingSnapshotsRequested {
    let l10n = L10n(language: snapshotLanguage)
    do {
        let dir: URL
        if let snapshotsDir {
            dir = URL(fileURLWithPath: snapshotsDir)
        } else {
            dir = SkyfallCore.repoRoot().appendingPathComponent("bench/gui")
        }
        _ = NSApplication.shared // AppKit for ImageRenderer's font/icon path.
        if onboardingSnapshotsRequested {
            try await Snapshots.renderOnboarding(to: dir, l10n: l10n)
        } else if readmeFramesRequested {
            try Snapshots.renderReadmeFrames(to: dir)
        } else {
            try Snapshots.renderAll(to: dir, l10n: l10n)
        }
        exit(0)
    } catch {
        let message = l10n.format("snapshot.failed", table: .app, String(describing: error))
        FileHandle.standardError.write(Data("\(message)\n".utf8))
        exit(1)
    }
}

// --onboarding-autopilot: debug-only (a release assembly needs
// SKYFALL_DEBUG=1). Start the loopback test server and write the fake model
// lock before the onboarding controller reads it.
var autopilotServer: AutopilotModelServer?
if onboardingAutopilot {
    guard OnboardingAutopilot.allowed else {
        let message = l10n.string("cli.debugOnly", table: .app)
        FileHandle.standardError.write(Data("\(message)\n".utf8))
        exit(2)
    }
    // A fresh-user run: the walk starts at Welcome with nothing completed.
    OnboardingState.reset()
    do {
        autopilotServer = try OnboardingAutopilot.installFakeModel()
    } catch {
        let message = l10n.format("cli.autopilotFailed", table: .app, String(describing: error))
        FileHandle.standardError.write(Data("\(message)\n".utf8))
        exit(1)
    }
}

// --ax-dump <path>: debug-only. Write the frontmost app's accessibility
// tree in the tree-file format (role|label|x|y|w|h, one element per line)
// and exit, so a tree can be inspected or replayed through `skyfall act`.
if let axDumpPath {
    do {
        _ = NSApplication.shared // AppKit for NSWorkspace's frontmost app.
        let tree = try liveTree(excludePid: Int32(ProcessInfo.processInfo.processIdentifier))
        var lines = [
            "# ax-dump app=\(tree.app?.name ?? "?") pid=\(tree.app?.pid ?? 0) walkMs=\(Int(tree.walkMs)) elements=\(tree.elements.count)"
        ]
        for element in tree.elements {
            lines.append(
                "\(element.role)|\(element.label)|\(Int(element.x))|\(Int(element.y))|\(Int(element.width))|\(Int(element.height))"
            )
        }
        try lines.joined(separator: "\n").write(
            to: URL(fileURLWithPath: axDumpPath), atomically: true, encoding: .utf8
        )
        print("ax-dump: \(tree.elements.count) elements from \(tree.app?.name ?? "?") -> \(axDumpPath)")
    } catch {
        let message = l10n.format("cli.axFailed", table: .app, String(describing: error))
        FileHandle.standardError.write(Data("\(message)\n".utf8))
        exit(1)
    }
    exit(0)
}

let app = NSApplication.shared
// Agent app: no Dock icon, no menu bar of its own (the menu bar extra lives
// in the status item).
app.setActivationPolicy(.accessory)
let delegate = AppDelegate(
    demo: demoMode, focusTest: focusTest,
    logEvents: logEvents, requestText: requestText,
    allowCapture: allowCapture, darkAppearance: darkAppearance, lightAppearance: lightAppearance,
    autopilot: onboardingAutopilot, l10n: l10n
)
app.delegate = delegate
app.run()
