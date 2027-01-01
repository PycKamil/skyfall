import AppKit
import SkyfallL10n
import SkyfallLips
import SwiftUI

// ---------------------------------------------------------------------------
// LipPractice — the window that teaches lip reading one person's lips: sixty
// sentences with the space bar held, then learning from them. Both can be
// skipped, and closing the window turns the camera off.
// ---------------------------------------------------------------------------

@MainActor
final class LipPracticeWindow: NSObject, NSWindowDelegate {
    private let lips: LipReading
    private let l10n: L10n
    private var window: NSWindow?
    private var keys: Any?

    init(lips: LipReading, l10n: L10n) {
        (self.lips, self.l10n) = (lips, l10n)
    }

    func show() {
        if window == nil {
            let new = NSWindow(
                contentRect: NSRect(origin: .zero, size: LipPracticeView.size), styleMask: [.titled, .closable],
                backing: .buffered, defer: false
            )
            new.title = l10n.string("lips.title", table: .onboarding)
            new.isReleasedWhenClosed = false
            new.delegate = self
            new.contentView = NSHostingView(
                rootView: LipPracticeView(lips: lips, l10n: l10n) { [weak self] in self?.window?.close() }.skyfallLocalization(l10n)
            )
            new.center()
            window = new
            keys = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
                MainActor.assumeIsolated { self?.takes(event) == true } ? nil : event
            }
        }
        guard let window else { return }
        WindowPresence.track(window, l10n: l10n)
        window.makeKeyAndOrderFront(nil)
    }

    /// The space bar, while there is a sentence to mouth.
    private func takes(_ event: NSEvent) -> Bool {
        let practice = lips.practice
        guard event.keyCode == 49, let window, event.window === window, window.attachedSheet == nil,
              practice.isShown, practice.current != nil || practice.phase != .idle else { return false }
        if event.type == .keyUp { practice.release() } else if !event.isARepeat { practice.press() }
        return true
    }

    /// The key-up goes to another window then.
    func windowDidResignKey(_ notification: Notification) { lips.practice.release() }

    func windowWillClose(_ notification: Notification) {
        lips.practice.cancel()
        if let keys { NSEvent.removeMonitor(keys) }
        keys = nil
        window = nil
    }
}

public struct LipPracticeView: View {
    public enum Step: Int, CaseIterable, Sendable { case practice, learn, done }

    public static let size = NSSize(width: 600, height: 500)

    @ObservedObject var lips: LipReading
    @ObservedObject var practice: PracticeController
    let l10n: L10n
    let close: () -> Void
    @State private var step: Step

    /// Goes on where it was left.
    public init(lips: LipReading, l10n: L10n, step: Step? = nil, close: @escaping () -> Void) {
        (self.lips, practice, self.l10n, self.close) = (lips, lips.practice, l10n, close)
        let left: Step = !lips.practice.isComplete ? .practice : lips.hasLearnt ? .done : .learn
        _step = State(initialValue: step ?? left)
    }

    private func string(_ key: String) -> String { l10n.string(key, table: .onboarding) }

    public var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 6) {
                ForEach(Step.allCases, id: \.self) { one in
                    Capsule().fill(one.rawValue <= step.rawValue ? Color.accentColor : Color.primary.opacity(0.12)).frame(height: 4)
                }
            }
            .accessibilityHidden(true)
            Group {
                switch step {
                case .practice: practicePage
                case .learn: learnPage
                case .done: donePage
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(24)
        .frame(width: Self.size.width, height: Self.size.height)
        .onAppear { practice.isShown = step == .practice }
        .onChange(of: step) { practice.isShown = step == .practice }
        .onDisappear { practice.isShown = false }
    }

    private func title(_ key: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(string("lips.\(key).title")).font(.system(size: 22, weight: .semibold)).accessibilityAddTraits(.isHeader)
            Text(string("lips.\(key).detail")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Pages

    private var practicePage: some View {
        VStack(alignment: .leading, spacing: 14) {
            title("practice")
            VStack(spacing: 12) {
                mark.frame(height: 26)
                // The model reads English only, so the sentences stay English.
                Text(practice.current?.text ?? string("lips.practice.all"))
                    .font(.system(size: 28, weight: .semibold)).multilineTextAlignment(.center).minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, minHeight: 80)
                Text(l10n.format(
                    "lips.practice.place", table: .onboarding,
                    min(practice.index + 1, practice.sentences.count), practice.sentences.count, practice.done.count
                ))
                .font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 14)
                .fill(practice.phase == .recording ? Color.red.opacity(0.12) : Color.primary.opacity(0.05)))
            Text(status.text).foregroundStyle(status.color).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 32)
            Spacer(minLength: 0)
            HStack {
                Button(string("lips.practice.previous")) { practice.back() }.disabled(practice.index == 0)
                Button(string("lips.practice.next")) { practice.next() }.disabled(practice.current == nil)
                Spacer()
                Button(string(practice.isComplete ? "action.continue" : "lips.skip")) { step = practice.isComplete ? .learn : .done }
            }
            .focusable(false)
            .disabled(practice.phase != .idle)
        }
    }

    @ViewBuilder private var mark: some View {
        switch practice.phase {
        case .idle: Text(practice.current == nil ? " " : string("lips.practice.hold")).foregroundStyle(.secondary)
        case .starting: Text(string("lips.starting")).foregroundStyle(.orange)
        case .recording:
            Label(string("lips.recording"), systemImage: "record.circle.fill").font(.title2.bold()).foregroundStyle(.red)
        case .saving: Text(string("lips.practice.saving")).foregroundStyle(.secondary)
        }
    }

    private var status: (text: String, color: Color) {
        switch practice.status {
        case nil: (" ", .secondary)
        case .saved: (string("lips.practice.saved"), .green)
        case .dark: (string("lips.practice.dark"), .orange)
        case .still: (string("lips.practice.still"), .orange)
        case .letGoTooEarly: (string("lips.practice.early"), .secondary)
        case .faceLost: (string("lips.practice.faceLost"), .red)
        case .problem(let problem): (problem.text(l10n: l10n), .red)
        }
    }

    private var learnPage: some View {
        VStack(alignment: .leading, spacing: 18) {
            title("learn")
            LipWork(work: lips.learning, label: "lips.learning", l10n: l10n)
            if let lesson = lips.lesson {
                Text(lesson.kept
                    ? l10n.format("lips.learn.better", table: .onboarding, Int(lesson.before.rounded()), Int(lesson.after.rounded()))
                    : string("lips.learn.same"))
                    .foregroundStyle(lesson.kept ? .green : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            HStack {
                Button(string("action.back")) { step = .practice }.disabled(isLearning)
                Spacer()
                if isLearning {
                    Button(string("lips.learn.stop")) { lips.stop() }
                } else if lips.lesson != nil {
                    Button(string("action.continue")) { step = .done }.keyboardShortcut(.defaultAction)
                } else {
                    Button(string("lips.skip")) { step = .done }
                    Button(string("lips.learn.start")) { lips.learn() }.keyboardShortcut(.defaultAction).disabled(!lips.canLearn)
                }
            }
        }
    }

    private var isLearning: Bool { if case .running = lips.learning { true } else { false } }

    private var donePage: some View {
        VStack(alignment: .leading, spacing: 18) {
            title("done")
            if !lips.hasLearnt {
                Text(string("lips.done.new")).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            HStack {
                Button(string("lips.practise")) { step = .practice }
                if lips.canLearn {
                    Button(string("lips.learn.again")) {
                        lips.lesson = nil
                        step = .learn
                    }
                }
                Spacer()
                Button(string("action.finish"), action: close).keyboardShortcut(.defaultAction)
            }
        }
    }
}
