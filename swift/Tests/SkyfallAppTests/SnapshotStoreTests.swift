import Combine
import Foundation
import SkyfallCore
import SkyfallSession
import Testing

@testable import SkyfallApp

@MainActor
@Suite struct SnapshotStoreTests {
    /// How often the panels would be laid out again.
    private func changes(of store: SnapshotStore, during work: () -> Void) -> Int {
        var count = 0
        let subscription = store.$snapshot.dropFirst().sink { _ in count += 1 }
        work()
        subscription.cancel()
        return count
    }

    @Test("A microphone level reaches the meter and leaves the panels alone")
    func levelOnlyMovesTheMeter() {
        let store = SnapshotStore()
        store.apply(.state(.listening))
        let health = VoiceHealth()
        let count = changes(of: store) {
            for step in 1...30 {
                let event = SessionEvent.inputLevel(Double(step) / 100)
                store.apply(event)
                store.adjustStatus {
                    health.process(
                        event, snapshot: &$0, modelsRoot: FileManager.default.temporaryDirectory,
                        engine: .appleSpeechAnalyzer
                    )
                }
            }
        }
        #expect(count == 0)
        #expect(store.meter.rms == 0.3)
    }

    @Test("Every other event still updates the panels")
    func otherEventsPublish() {
        let store = SnapshotStore()
        #expect(changes(of: store) { store.apply(.state(.listening)) } == 1)
        #expect(store.snapshot.state == .listening)
    }

    @Test("The warning about a silent microphone still comes, and goes with the first sound")
    func silenceWarning() {
        let store = SnapshotStore()
        let health = VoiceHealth()
        store.apply(.state(.listening))
        let start = Date()
        func hear(_ level: Double, after seconds: Double) {
            store.apply(.inputLevel(level))
            store.adjustStatus {
                health.process(
                    .inputLevel(level), snapshot: &$0, modelsRoot: FileManager.default.temporaryDirectory,
                    engine: .appleSpeechAnalyzer, now: start.addingTimeInterval(seconds)
                )
            }
        }
        #expect(changes(of: store) { hear(0, after: 0) } == 0)
        #expect(changes(of: store) { hear(0, after: 10) } == 1)
        #expect(store.snapshot.statusText?.hasPrefix("No sound") == true)
        #expect(changes(of: store) { hear(0, after: 11) } == 0)
        #expect(changes(of: store) { hear(0.2, after: 12) } == 1)
        #expect(store.snapshot.statusText == nil)
    }
}
