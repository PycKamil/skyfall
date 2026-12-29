import Foundation
import Testing
@testable import SkyfallCore

@Suite struct ControlRequestTests {
    private let safari = FrontAppInfo(name: "Safari", bundleId: "com.apple.Safari")
    private let mail = FrontAppInfo(name: "Mail", bundleId: "com.apple.mail")
    private let address = "Barre d’adresse et de recherche"

    private func item(_ label: String, role: String = "AXTextField", dialog: String? = nil) -> Element {
        var e = Element(id: "A", role: role, label: label, x: 20, y: 30, width: 80, height: 20, enabled: true)
        e.dialog = dialog
        return e
    }

    private func decide(_ task: String, _ elements: [Element], overflow: [Element] = [],
                        app: FrontAppInfo? = nil, focused: Element? = nil) -> Decision? {
        var args = ActArgs(task: task, treeFile: nil, image: nil, threshold: 0.9, noVision: true,
                           shortlist: nil, model: URL(fileURLWithPath: "/none"), litertLib: nil, dispatchDir: nil)
        args.overflow = overflow
        args.focused = { focused }
        var timing = Timings()
        return cascadeRules(args, elements: elements, frontApp: app ?? safari, timings: &timing, totalStarted: .now())
    }

    @Test func dialogButton() throws {
        let dialog = "Supprimer ce fichier ?"
        let ok = item("OK", role: "AXButton", dialog: dialog)
        let decision = try #require(decide("Clique sur le bouton OK.", [ok]))
        guard case .click(let target, _, _)? = decision.actions.first else { Issue.record("Expected OK"); return }
        #expect(target.dialog == dialog)
        #expect(decision.needsConfirmation)
    }

    @Test(arguments: ["Clique sur le bouton Envoyer.", "Clique sur le bouton Envoyer, s’il te plaît.",
                      "Peux-tu cliquer sur le bouton Envoyer s'il te plaît ?"])
    func button(_ request: String) throws {
        let decision = try #require(decide(request, [item("Envoyer", role: "AXButton")]))
        #expect(decision.element?.label == "Envoyer")
        #expect(decision.needsConfirmation)
    }

    @Test(arguments: ["Cherche", "Tape"])
    func pageField(_ verb: String) throws {
        let field = item("Recherche")
        let bars = [item(address), item("Barre d'adresse et de recherche"), item("Smart Search Field"), item("Search with Example or enter address")]
        #expect(searchFieldTarget(bars + [field])?.label == field.label)
        #expect(fieldTarget(bars + [field], task: "")?.label == field.label)
        let decision = try #require(decide(verb + " Café de l’Île.", bars, overflow: [field]))
        guard case .type(let text, let into)? = decision.actions.first else { Issue.record("Expected text"); return }
        #expect(text == "Café de l’Île.")
        #expect(into?.label == field.label)
        #expect(decision.actions.count == 1)
        #expect(!decision.needsConfirmation)
    }

    @Test func ordinaryTextInMail() throws {
        let message = item("Message", role: "AXTextArea")
        let decision = try #require(decide("Tape Bonjour", [message], app: mail, focused: message))
        guard case .type(let text, let field)? = decision.actions.first else { Issue.record("Expected text"); return }
        #expect(field?.label == "Message")
        #expect(text == "Bonjour")
        #expect(decision.actions.count == 1)
    }

    @Test(arguments: [
        "Clique sur le bouton Absent", "Tape entrée", "Tape Entrée.", "Tape sur le bouton OK",
        "Tape Test puis envoie", "Tape ceci dans le champ Nom", "Cherche des chats sur Google",
        "Cherche du café et appuie sur Entrée", "tape a note to Ana", "tape the box shut",
        "Tape  entrée", "Tape echap", "Tape échappement", "Tape effacer", "Tape suppr", "Tape flèche bas", "Tape commande S",
        "Tape cmd S", "Tape majuscule", "Tape contrôle C", "Tape Bonjour, envoie", "Tape Bonjour. Envoie !",
        "Tape Bonjour, appuie sur Entrée", "Tape « Bonjour, envoie » stp",
        "Tape X\nY", "Tape " + String(repeating: "x", count: 257),
    ])
    func leaveForTheModel(_ request: String) {
        #expect(decide(request, [item("Recherche")]) == nil)
    }

    @Test(arguments: [
        ("Tape Bonjour stp", "Bonjour"), ("Tape Bonjour, s’il te plaît.", "Bonjour"), ("Tape Bonjour.", "Bonjour."),
        ("Tape Non merci", "Non merci"), ("Tape \"Bonjour\"", "Bonjour"), ("Tape « Bonjour » stp", "Bonjour"),
        ("Tape \u{201C}Bonjour stp\u{201D}", "Bonjour stp"), ("Cherche café s'il te plaît", "café"),
        ("Tape Bonjour, merci", "Bonjour, merci"), ("Cherche café, merci", "café"), ("Cherche café stp, merci.", "café"),
        ("Cherche « café noir »", "café noir"), ("Tape Bonjour, envoie-moi la liste", "Bonjour, envoie-moi la liste"),
    ])
    func textWithoutWhatIsAroundIt(_ request: String, _ expected: String) throws {
        guard case .type(let text, _)? = decide(request, [item("Recherche")])?.actions.first else {
            Issue.record("Expected text"); return
        }
        #expect(text == expected)
    }

    @Test func aFrenchAddressBarIsNoSearchField() throws {
        let bar = item("Rechercher avec Google ou saisir une adresse")
        #expect(searchFieldTarget([bar]) == nil)
        guard case .type(_, let into)? = decide("Cherche du café", [bar, item("Recherche")])?.actions.first else {
            Issue.record("Expected text"); return
        }
        #expect(into?.label == "Recherche")
    }

    @Test(arguments: ["com.google.Chrome.beta", "com.apple.Safari.SandboxBroker"])
    func otherChannelsOfABrowser(_ id: String) {
        guard case .type? = decide("Cherche du café", [item("Recherche")], app: FrontAppInfo(name: "Browser", bundleId: id))?
            .actions.first else { Issue.record("Expected text"); return }
    }

    @Test func noMatch() {
        #expect(decide("Tape Test", [item(address)]) == nil)
        #expect(decide("Cherche du café", [item("Titre")]) == nil)
        #expect(decide("Tape Test", [], app: mail) == nil)
        for app in [FrontAppInfo(name: "Terminal", bundleId: "com.apple.Terminal"),
                    FrontAppInfo(name: "Xcode", bundleId: "com.apple.dt.Xcode")] {
            #expect(decide("Tape Test", [item("Console")], app: app) == nil)
        }
    }

    @Test func protectedFields() {
        for field in [item("Mot de passe"), item("Code de vérification"), item("Secret", role: SECURE_TEXT_ROLE)] {
            #expect(decide("Tape Test", [field]) == nil)
            #expect(decide("Tape Test", [field, item("Message")], app: mail, focused: field) == nil)
        }
    }

    /// Only the other rules ask in a way the answer can be used.
    @Test func severalMatchesAreLeftToTheOtherRules() {
        let button = item("OK", role: "AXButton")
        #expect(decide("Clique sur le bouton OK", [button], overflow: [button]) == nil)
        #expect(decide("Cherche du café", [item("Recherche"), item("Rechercher un magasin")]) == nil)
        #expect(decide("Tape Bonjour", [item("À"), item("Objet")], app: mail) == nil)
    }

    @Test func textGoesToTheCursor() throws {
        let subject = item("Objet")
        var body = item("where the cursor is", role: "AXTextArea")
        body.y = 200
        body.isPointed = true
        for (focused, fields) in [(body, [subject]), (body, [item("À"), subject]), (subject, [item("À"), subject])] {
            let decision = try #require(decide("Tape Bonjour", fields, app: mail, focused: focused))
            guard case .type(let text, let into)? = decision.actions.first else { Issue.record("Expected text"); return }
            #expect(text == "Bonjour")
            #expect(into?.label == focused.label)
            #expect(into?.y == focused.y)
        }
        // The body of a message can be a page, which this rule cannot write in.
        #expect(decide("Tape Bonjour", [subject], app: mail, focused: item("", role: "AXWebArea")) == nil)
        #expect(decide("Tape Bonjour", [subject], app: mail) == nil)
        // Nothing to type in has the focus: the one field there is.
        for role in ["AXWebArea", "AXButton"] {
            #expect(decide("Tape Bonjour", [subject], focused: item("", role: role))?.actions.count == 1)
        }
        #expect(decide("Tape Bonjour", [item("Recherche")], focused: item(address)) == nil)
    }

    @Test func theCursorMayNotMove() throws {
        let subject = item("Objet")
        var to = item("À")
        to.y = 100
        let control = try #require(decide("Tape Bonjour", [to, subject], app: mail, focused: subject)?.requiredControl)
        #expect(control.recheck(subject, in: [to, subject], focused: subject) != nil)
        #expect(control.recheck(subject, in: [to, subject], focused: to) == nil)
        #expect(control.recheck(subject, in: [to, subject], focused: nil) == nil)
    }

    @Test func changeOfDialogInvalidatesTheChoice() throws {
        let button = item("OK", role: "AXButton", dialog: "Continuer ?")
        let plan = try #require(decide("Clique sur le bouton OK", [button]))
        let control = try #require(plan.requiredControl)
        #expect(control.recheck(button, in: [button], focused: nil) != nil)
        var changed = button
        changed.dialog = "Supprimer ce fichier ?"
        #expect(control.recheck(button, in: [changed], focused: nil) == nil)
    }
}
