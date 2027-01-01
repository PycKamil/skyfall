import SkyfallL10n
import SkyfallLips
import SwiftUI

extension LipProblem {
    public func text(l10n: L10n) -> String {
        let key = switch self {
        case .noModel: "lips.error.noModel"
        case .noSpace: "lips.error.noSpace"
        case .noCamera: "lips.error.noCamera"
        case .cameraDenied: "lips.error.cameraDenied"
        case .noFace: "lips.error.noFace"
        case .tooShort: "lips.error.tooShort"
        case .nothingRead: "lips.error.nothingRead"
        case .failed: "lips.error.failed"
        }
        if case .failed(let why) = self { return l10n.format(key, table: .onboarding, why) }
        return l10n.string(key, table: .onboarding)
    }
}

/// Lip reading, in setup and in Settings: the offer, its download, and then
/// what it can do. Setup offers to skip it, Settings to delete it.
public struct LipReadingRow: View {
    public enum Place { case setup(skip: () -> Void), settings }

    @ObservedObject var lips: LipReading
    let l10n: L10n
    let place: Place
    let practise: () -> Void
    @State private var asksToDelete = false

    public init(lips: LipReading, l10n: L10n, place: Place, practise: @escaping () -> Void) {
        (self.lips, self.l10n, self.place, self.practise) = (lips, l10n, place, practise)
    }

    private func string(_ key: String) -> String { l10n.string(key, table: .onboarding) }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(string("lips.title")).font(.system(size: 13, weight: .medium))
            Text(string(detail))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            LipWork(work: lips.download, label: "lips.downloading", l10n: l10n)
            HStack {
                Spacer(minLength: 0)
                buttons
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .controlSize(.small)
        .confirmationDialog(string("lips.delete.title"), isPresented: $asksToDelete) {
            Button(string("lips.delete.confirm"), role: .destructive) { Task { await lips.delete() } }
        } message: {
            Text(string("lips.delete.detail"))
        }
    }

    private var detail: String {
        if !lips.hasModel { return "lips.detail" }
        if !lips.isOn { return "lips.ready" }
        return lips.hasLearnt ? "lips.on" : "lips.on.new"
    }

    @ViewBuilder private var buttons: some View {
        if case .settings = place, lips.hasModel || lips.hasPart {
            Button(string("lips.delete")) { asksToDelete = true }
        }
        if lips.hasModel {
            Button(string(lips.isOn ? "lips.off" : "lips.turnOn")) { lips.set(!lips.isOn) }
            Button(string("lips.practise"), action: practise)
        } else if case .running = lips.download {
            Button(string("action.pause")) { lips.stop() }
        } else {
            if case .setup(let skip) = place { Button(string("lips.skip"), action: skip) }
            Button(string(lips.download != .idle ? "action.retry" : lips.hasPart ? "action.resume" : "action.download")) {
                lips.fetchModel()
            }
        }
    }
}

/// How far the download or the learning is, or why it stopped.
struct LipWork: View {
    let work: LipReading.Work
    let label: String
    let l10n: L10n

    var body: some View {
        switch work {
        case .idle: EmptyView()
        case .running(let part):
            ProgressView(value: min(max(part, 0), 1)) {
                Text(l10n.format(label, table: .onboarding, Int(part * 100))).font(.system(size: 12)).monospacedDigit()
            }
        case .failed(let problem):
            Text(problem.text(l10n: l10n)).font(.system(size: 12)).foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
