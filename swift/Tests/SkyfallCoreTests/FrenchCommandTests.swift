import Foundation
import Testing
@testable import SkyfallCore

@Suite struct FrenchCommandTests {
    @Test(arguments: [
        ("Descends un peu.", Command.scroll(.down, amount: 1)),
        ("Peux-tu faire défiler vers le bas ?", .scroll(.down, amount: 1)),
        ("Défile vers le haut", .scroll(.up, amount: 1)),
        ("Remonte un peu, s’il te plaît.", .scroll(.up, amount: 1)),
        ("Passe à l’onglet suivant", .nextTab), ("Va dans l'onglet d'après", .nextTab),
        ("ONGLET PRÉCÉDENT", .prevTab), ("Créez un nouvel onglet", .newTab),
        ("Ouvre un nouvel onglet", .newTab), ("Reviens à la page précédente", .back),
        ("Va à la page suivante", .forward), ("Actualise la page.", .reload),
        ("Rafraîchis cet onglet, s'il te plaît.", .reload),
        ("Agrandis la page", .zoomIn), ("Réduis la page", .zoomOut),
        ("Zoom arrière", .zoomOut), ("Taille réelle", .actualSize),
        ("Pouvez-vous agrandir la page, merci.", .zoomIn),
        ("Ouvre la recherche dans la page", .find(text: "")),
    ])
    func commands(said: String, command: Command) {
        #expect(parseRequest(said) == .single(command))
        #expect(parseRequest(said.decomposedStringWithCanonicalMapping) == .single(command))
    }

    @Test func vocabulary() {
        let commands = Language.french.commands
        #expect(commands.repeated.isEmpty)
        for (said, english) in commands.whole {
            let expected = parseRequest(english)
            #expect(expected != nil && parseRequest(said) == expected, "\(said)")
        }
        #expect(parseRequest("Type Onglet suivant") == .single(.type(text: "Onglet suivant")))
    }

    @Test func reloadStillNeedsAShortcutInTheFrontApp() {
        let editor = FrontAppInfo(name: "TextEdit", bundleId: "com.apple.TextEdit")
        let args = ActArgs(task: "Recharge la page", treeFile: nil, image: nil, threshold: 0.9, noVision: true,
                           shortlist: nil, model: URL(fileURLWithPath: "/none"), litertLib: nil, dispatchDir: nil)
        var timing = Timings()
        let decision = cascadeRules(args, elements: [], frontApp: editor, timings: &timing, totalStarted: .now())
        guard case .decline? = decision?.actions.first else { Issue.record("Unexpected reload in TextEdit"); return }
    }

    @Test func apps() {
        #expect(parseRequest("Ouvre la calculatrice") == .openList(names: ["calculator"]))
        #expect(parseRequest("Lance Safari, s’il vous plaît.") == .openList(names: ["safari"]))
        #expect(parseRequest("Ouvre Notes") == .openList(names: ["notes"]))
        #expect(parseRequest("Lance TextEdit") == .openList(names: ["textedit"]))
    }

    @Test(arguments: ["Ne recharge pas la page", "Onglet suivant puis ferme la fenêtre",
                      "Ouvre la calculatrice et supprime", "Est-ce que je recharge la page ?", "N'ouvre pas Safari",
                      "Ouvre un nouvel onglet et va sur le site", "Agrandis la page de couverture"])
    func notJustOneCommand(_ said: String) {
        #expect(parseRequest(said) == nil)
    }
}
