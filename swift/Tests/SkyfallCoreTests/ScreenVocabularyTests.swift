import Foundation
import Testing
@testable import SkyfallCore

@Suite struct ScreenVocabularyTests {
    @Test("Extracts clean terms including parenthetical and prefixed AX labels")
    func extractsScreenTerms() {
        let elements = [
            Element(id: "A", role: "AXButton", label: "Lark Lab", x: 0, y: 0, width: 80, height: 24, enabled: true),
            Element(id: "B", role: "AXButton", label: "Threads", x: 0, y: 30, width: 80, height: 24, enabled: true),
            Element(id: "C", role: "AXButton", label: "Switch workspaces… (Proteinbase)", x: 0, y: 60, width: 120, height: 24, enabled: true),
            Element(id: "D", role: "AXButton", label: "Conversation details for Ada Lovelace", x: 0, y: 90, width: 120, height: 24, enabled: true),
        ]
        let vocab = ScreenVocabulary.extract(
            elements: elements,
            appName: "Slack",
            windowTitle: "Slack - Lark Lab",
            installedApps: ["Dia", "Safari"]
        )
        #expect(vocab.contains("Slack"))
        #expect(vocab.contains("Lark Lab"))
        #expect(vocab.contains("Threads"))
        #expect(vocab.contains("Proteinbase"))
        #expect(vocab.contains("Ada Lovelace"))
        #expect(vocab.contains("Dia"))
    }

    @Test("Filters stop words, long sentences, and non-letter labels and deduplicates")
    func filtersNoiseAndDeduplicates() {
        let elements = [
            Element(id: "A", role: "AXButton", label: "Open", x: 0, y: 0, width: 40, height: 20, enabled: true),
            Element(id: "B", role: "AXButton", label: "Close", x: 0, y: 20, width: 40, height: 20, enabled: true),
            Element(id: "C", role: "AXStaticText", label: "12345", x: 0, y: 40, width: 40, height: 20, enabled: true),
            Element(id: "D", role: "AXStaticText", label: "This is a much longer sentence that exceeds four words", x: 0, y: 60, width: 200, height: 20, enabled: true),
            Element(id: "E", role: "AXButton", label: "Lark Lab", x: 0, y: 80, width: 80, height: 20, enabled: true),
            Element(id: "F", role: "AXButton", label: "lark lab", x: 0, y: 100, width: 80, height: 20, enabled: true),
        ]
        let vocab = ScreenVocabulary.extract(elements: elements, maxTerms: 10)
        #expect(vocab == ["Lark Lab"])
    }

    @Test("Respects maxTerms limit with foreground terms prioritized before installed apps")
    func respectsMaxTerms() {
        let elements = [
            Element(id: "A", role: "AXButton", label: "Channels", x: 0, y: 0, width: 80, height: 20, enabled: true),
            Element(id: "B", role: "AXButton", label: "Threads", x: 0, y: 20, width: 80, height: 20, enabled: true),
        ]
        let vocab = ScreenVocabulary.extract(
            elements: elements,
            appName: "Slack",
            installedApps: ["Safari", "Notes"],
            maxTerms: 3
        )
        #expect(vocab == ["Slack", "Channels", "Threads"])
    }
}
