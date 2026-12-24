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
                        app: FrontAppInfo? = nil) -> Decision? {
        var args = ActArgs(task: task, treeFile: nil, image: nil, threshold: 0.9, noVision: true,
                           shortlist: nil, model: URL(fileURLWithPath: "/none"), litertLib: nil, dispatchDir: nil)
        args.overflow = overflow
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
        let bars = [item(address), item("Barre d'adresse et de recherche"), item("Smart Search Field")]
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
        let decision = try #require(decide("Tape Bonjour", [item("Message", role: "AXTextArea")], app: mail))
        guard case .type(let text, let field)? = decision.actions.first else { Issue.record("Expected text"); return }
        #expect(field?.label == "Message")
        #expect(text == "Bonjour")
        #expect(decision.actions.count == 1)
    }

    @Test(arguments: [
        "Clique sur le bouton Absent", "Tape entrée", "Tape Entrée.", "Tape sur le bouton OK",
        "Tape Test puis envoie", "Tape ceci dans le champ Nom", "Cherche des chats sur Google",
        "Cherche du café et appuie sur Entrée", "tape a note to Ana", "tape the box shut",
        "Tape  entrée", "Tape X\nY", "Tape " + String(repeating: "x", count: 257),
    ])
    func leaveForTheModel(_ request: String) {
        #expect(decide(request, [item("Recherche")]) == nil)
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
            guard case .ask? = decide("Tape Test", [field])?.actions.first else { Issue.record("Expected a question"); continue }
        }
    }

    @Test func ambiguousInOverflow() {
        let button = item("OK", role: "AXButton")
        let decision = decide("Clique sur le bouton OK", [button], overflow: [button])
        guard case .ask? = decision?.actions.first else { Issue.record("Expected a question"); return }
        #expect(decision?.questionIsFinal == true)
        #expect(decision?.requiredControl == nil)
    }

    @Test func clarificationBelongsToTheRule() {
        #expect(decide("Openfoobar.com", [])?.questionIsFinal == true)
        #expect(decide("Where is Recents and open it", [])?.questionIsFinal != true)
        #expect(decide("Highlight the title", [])?.questionIsFinal != true)
    }

    @Test func changeOfDialogInvalidatesTheChoice() throws {
        let button = item("OK", role: "AXButton", dialog: "Continuer ?")
        let plan = try #require(decide("Clique sur le bouton OK", [button]))
        let control = try #require(plan.requiredControl)
        #expect(control.recheck(button, in: [button]) != nil)
        var changed = button
        changed.dialog = "Supprimer ce fichier ?"
        #expect(control.recheck(button, in: [changed]) == nil)
    }
}
