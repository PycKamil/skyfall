import Testing
@testable import SkyfallCore

@Suite struct AnswerScreenTests {
    private func element(
        _ label: String, _ x: Double, _ y: Double, width: Double = 240, role: String = "AXStaticText"
    ) -> Element {
        Element(id: "", role: role, label: label, x: x, y: y, width: width, height: 22, enabled: true)
    }

    private var reminders: [Element] {
        [
            element("Today", 0, 100, width: 90), element("Scheduled", 0, 128, width: 90),
            element("Call the dentist", 100, 100), element("10:00", 360, 100),
            element("Buy milk and eggs", 100, 128), element("No date", 360, 128),
        ]
    }

    @Test("The texts of one row are one item, and the sidebar beside it is not in it")
    func rowsAreJoined() {
        #expect(answerSummary(reminders) == """
            AXStaticText "Today"; AXStaticText "Scheduled"; \
            AXStaticText "Call the dentist, 10:00"; AXStaticText "Buy milk and eggs, No date"
            """)
    }

    @Test("Buttons on a line, and a cell with its own text, stay apart")
    func otherElementsStayApart() {
        let screen = [
            element("Reply", 0, 0, width: 40, role: "AXButton"), element("Forward", 50, 0, width: 40, role: "AXButton"),
            element("Inbox", 0, 50, role: "AXCell"), element("Inbox", 8, 50, width: 60),
        ]
        #expect(screenRows(screen).map(\.count) == [1, 1, 1, 1])
    }

    @Test("A large screen's rows survive the ranking, the best row first")
    func rankedRowsStayTogether() throws {
        let screen = (0..<40).flatMap { row in
            [element("Customer \(row)", 100, Double(row) * 28), element(row == 30 ? "Unpaid" : "Paid \(row)", 360, Double(row) * 28)]
        }
        let ranked = screenCandidates(screen, task: "Is customer 30 unpaid?")
        #expect(!ranked.overflow.isEmpty)
        let rows = screenRows(ranked.top + ranked.overflow)
        #expect(rows.count == 40)
        #expect(rows.allSatisfy { $0.count == 2 })
        #expect(rows.first?.map(\.label) == ["Customer 30", "Unpaid"])
    }

    @Test("A request for a whole list is put the way the model answers best", arguments: [
        ("Read me my notes", "Tell me which notes are on the screen"),
        ("What notes do I have?", "Tell me which notes are on the screen"),
        ("What are my notes?", "Tell me which notes are on the screen"),
        ("List all my notes", "Tell me which notes are on the screen"),
        ("Can you read my notes out loud, please?", "Tell me which notes are on the screen"),
        ("Jakie mam przypomnienia?", "Powiedz mi, jakie przypomnienia są na ekranie"),
        ("Przeczytaj moje notatki", "Powiedz mi, jakie notatki są na ekranie"),
        ("¿Qué recordatorios tengo?", "Dime qué recordatorios hay en la pantalla"),
        ("Lee mis notas, por favor", "Dime qué notas hay en la pantalla"),
        ("Welche Erinnerungen habe ich?", "Sag mir, welche erinnerungen auf dem Bildschirm sind"),
    ])
    func listWordings(task: String, asked: String) {
        #expect(listQuestion(task) == asked)
        #expect(asksToBeTold(task))
    }

    @Test("Anything more specific keeps its words", arguments: [
        "Read me my email from Dana", "What is my bank balance?", "What notes do I have about the trip?",
        "Who emailed me?", "What time do I have?", "¿Qué hora tengo?", "Jakie mam saldo?", "read more",
    ])
    func specificRequestsStay(task: String) { #expect(listQuestion(task) == nil) }

    @Test("Things the screen does not name may be missing")
    func missingThings() {
        let screen = [element("Reminders", 0, 0), element("Call the plumber", 0, 30)]
        #expect(listQuestion("What notes do I have?", on: screen) == "Tell me which notes are on the screen, if any")
        #expect(listQuestion("What reminders do I have?", on: screen) == "Tell me which reminders are on the screen")
    }
}
