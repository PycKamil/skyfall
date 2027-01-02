import AppKit
import SkyfallL10n
import SkyfallSession
import SwiftUI

/// Dictation in the Voice tab. `cleanup` is the row for tidying the words.
struct DictationSection<Cleanup: View>: View {
    @Environment(\.l10n) private var l10n
    let voiceEngine: VoiceEngineKind
    /// A key changed, or (true) is being recorded.
    let onKeys: (_ recording: Bool) -> Void
    @ViewBuilder let cleanup: Cleanup
    @AppStorage(DictationKey.defaultsKey) private var key = DictationKey.off
    @AppStorage(DictationKey.pasteDefaultsKey) private var pasteKey = DictationKey.off
    @AppStorage(DictationHost.tapsKey) private var taps = false
    @AppStorage(DictationHost.soundsKey) private var sounds = true
    @AppStorage(VoiceSettings.dictationWaitKey) private var wait = DictationWait.normal

    private func text(_ name: String) -> String { l10n.string("dictation." + name, table: .settings) }

    var body: some View {
        Section {
            DictationKeyRow(
                title: text("key"), detail: text(voiceEngine == .appleSpeechAnalyzer ? "key.apple" : "key.detail"),
                allowsModifier: true, key: $key, other: pasteKey, onKeys: onKeys
            )
            Toggle(isOn: $taps) {
                Text(text("taps"))
                Text(text("taps.detail"))
            }
            .disabled(key == .off)
            Picker(selection: $wait) {
                ForEach(DictationWait.allCases, id: \.self) { Text(text("wait." + $0.rawValue)).tag($0) }
            } label: {
                Text(text("wait"))
                Text(text("wait.detail"))
            }
            Toggle(isOn: $sounds) {
                Text(text("sounds"))
                Text(text("sounds.detail"))
            }
            cleanup
            DictationKeyRow(
                title: text("paste"), detail: text("paste.detail"), allowsModifier: false, key: $pasteKey, other: key,
                onKeys: onKeys
            )
        } header: {
            Text(text("title"))
        } footer: {
            Text(text("voice"))
        }
        DictationWordsSection()
    }
}

/// Names and words the speech model gets wrong.
struct DictationWordsSection: View {
    @Environment(\.l10n) private var l10n
    @State private var words = DictationWords.saved()

    private func text(_ name: String) -> String { l10n.string("dictation.words." + name, table: .settings) }

    var body: some View {
        Section {
            ForEach($words.entries) { $entry in
                HStack {
                    TextField(text("heard"), text: $entry.heard, prompt: Text(text("heard")))
                    Image(systemName: "arrow.right").foregroundStyle(.secondary).accessibilityHidden(true)
                    TextField(text("write"), text: $entry.write, prompt: Text(text("write")))
                    Button { words.entries.removeAll { $0.id == entry.id } } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(text("remove"))
                }
                .labelsHidden()
            }
            Button(text("add")) { words.entries.append(.init()) }
        } header: {
            Text(text("title"))
        } footer: {
            Text(text("detail"))
        }
        .onChange(of: words) { words.save() }
    }
}

/// A key and the button that records another one.
struct DictationKeyRow: View {
    @Environment(\.l10n) private var l10n
    let title: String
    let detail: String
    let allowsModifier: Bool
    @Binding var key: DictationKey
    /// Dictation has two keys, and they cannot be the same.
    let other: DictationKey
    let onKeys: (_ recording: Bool) -> Void
    @State private var recorder = DictationKeyRecorder()

    var body: some View {
        LabeledContent {
            HStack(spacing: 6) {
                Button(recorder.isOn ? l10n.string("dictation.record.press", table: .settings) : key.title(l10n: l10n)) {
                    if recorder.isOn { recorder.stop() } else { record() }
                }
                if key != .off, !recorder.isOn {
                    Button { set(.off) } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(l10n.string("dictation.key.off", table: .settings))
                }
            }
        } label: {
            Text(title)
            Text(detail)
            if let problem = recorder.problem {
                Text(l10n.string("dictation.record." + problem.rawValue, table: .settings)).foregroundStyle(.orange)
            }
        }
        .onDisappear { recorder.stop() }
    }

    private func record() {
        recorder.start(allowsModifier: allowsModifier, other: other, onKeys: onKeys) { set($0) }
    }

    private func set(_ new: DictationKey) {
        key = new
        recorder.problem = nil
        onKeys(false)
    }
}

/// Listens for the new key while the button says so.
@MainActor @Observable
final class DictationKeyRecorder {
    enum Problem: String { case refused, taken }

    private(set) var isOn = false
    var problem: Problem?
    @ObservationIgnored private var recording = DictationKeyRecording(allowsModifier: true)
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var resign: NSObjectProtocol?
    @ObservationIgnored private var onKeys: (Bool) -> Void = { _ in }

    func start(
        allowsModifier: Bool, other: DictationKey, onKeys: @escaping (Bool) -> Void,
        done: @escaping (DictationKey) -> Void
    ) {
        recording = DictationKeyRecording(allowsModifier: allowsModifier)
        self.onKeys = onKeys
        problem = nil
        isOn = true
        onKeys(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            MainActor.assumeIsolated { self?.note(event, other: other, done: done) }
            return nil
        }
        // Keys for another window or app are not for this.
        resign = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: NSApp.keyWindow, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.stop() } }
    }

    private func note(_ event: NSEvent, other: DictationKey, done: (DictationKey) -> Void) {
        let isKeyDown = event.type == .keyDown
        guard !isKeyDown || !event.isARepeat else { return }
        switch recording.note(
            isKeyDown: isKeyDown, keyCode: event.keyCode, flags: event.modifierFlags,
            characters: isKeyDown ? event.characters(byApplyingModifiers: []) : nil
        ) {
        case nil: break
        case .cancelled: stop()
        case .refused: problem = .refused
        case .recorded(let key):
            if case .shortcut = key, key == other || key.hotKey(pressed: {}) == nil {
                problem = .taken
            } else {
                stop()
                done(key)
            }
        }
    }

    func stop() {
        guard isOn else { return }
        isOn = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let resign { NotificationCenter.default.removeObserver(resign) }
        (monitor, resign) = (nil, nil)
        onKeys(false)
    }
}
