import Foundation
import Testing
@testable import SkyfallCore

@Suite struct RiskyControlsTests {
    private func control(_ label: String, _ role: String = "AXButton") -> Element {
        Element(id: "a", role: role, label: label, x: 500, y: 400, width: 80, height: 20, enabled: true, ref: nil)
    }

    private func asks(_ element: Element, task: String = "go on") -> Bool {
        needsConfirmationAction(
            task: task, action: .click(element: element, x: 540, y: 410), frontAppName: "Safari"
        )
    }

    @Test("Buttons that spend, publish, delete or shut down ask", arguments: [
        "Check Out", "Merge pull request", "Squash and merge", "Deploy", "Deploy to production", "Shut Down\u{2026}",
        "Restart", "Move to Bin", "Empty Bin", "Cancel Subscription", "Close Account", "Clear History\u{2026}",
        "Unsubscribe", "Subscribe now", "Donate", "Upgrade Plan", "Book now", "Block", "Block Contact", "Revoke",
    ])
    func risky(label: String) {
        #expect(asks(control(label)))
        #expect(asks(control(label, "AXMenuItem")))
        #expect(agentStepNeedsConfirmation(
            .click(element: control(label), x: 540, y: 410), frontAppName: "Safari", focused: nil
        ))
    }

    @Test("So do buttons in other languages", arguments: [
        "L\u{F6}schen", "Lo\u{308}schen", "Jetzt kaufen", "Supprimer", "Se d\u{E9}connecter", "Enviar", "Cerrar sesi\u{F3}n",
        "Excluir", "Elimina", "Verwijderen",
    ])
    func otherLanguages(label: String) { #expect(asks(control(label))) }

    @Test("Names that only sound like it do not", arguments: [
        "Merge Cells", "Block Quote", "Bookmarks", "Book Club", "Deployments", "Subscriptions", "Cancel",
        "Clear Formatting", "Restarting your Mac", "Check Spelling", "Reply All", "Share", "Archive", "Wissen", "Abbrechen",
        "How to cancel a subscription and get your money back",
    ])
    func harmless(label: String) { #expect(!asks(control(label))) }

    @Test("Text, rows and links to articles are not such controls")
    func roles() {
        #expect(!asks(control("Unsubscribe", "AXStaticText")))
        #expect(!asks(control("Cancel subscription", "AXRow")))
        #expect(!asks(control("Deploy to Kubernetes", "AXLink")))
        #expect(!asks(control("Check out our blog", "AXLink")))
        #expect(asks(control("Unsubscribe", "AXLink")))
    }

    @Test("A place found by looking is judged by its description")
    func places() {
        #expect(isRiskyTarget("the green Deploy button"))
        #expect(isRiskyTarget("Merge pull request"))
        #expect(!isRiskyTarget("the picture of the truck"))
    }

    @Test("Return on such a button asks an agent's person")
    func focusedButton() {
        let field = FocusedField(role: "AXButton", label: "Deploy")
        #expect(agentStepNeedsConfirmation(
            .press(KeyCombo(modifiers: [], key: "return")), frontAppName: "Safari", focused: field
        ))
    }

    @Test("Only the whole name of a control counts as naming it")
    func spelledOut() {
        #expect(requestSpellsOut(task: "Click Share, please.", element: control("Share")))
        #expect(requestSpellsOut(task: "click reply all", element: control("Reply All")))
        #expect(!requestSpellsOut(task: "click reply", element: control("Reply All")))
        #expect(!requestSpellsOut(task: "show it to Anna", element: control("Share")))
        #expect(!requestSpellsOut(task: "click it", element: control("")))
    }
}
