import Foundation
import Testing
@testable import SkyfallCore

/// Commands said in German and read as the English ones.
@Suite struct GermanCommandTests {
    private func plan(_ task: String, front: String? = nil) -> InstantPlan? {
        let app = front.flatMap { AppIndex.shared.resolve($0).singleApp }.map { FrontAppInfo(name: $0.name, bundleId: $0.bundleId) }
        return instantPlan(ActArgs(
            task: task, treeFile: nil, image: nil, threshold: 0.9, noVision: true, shortlist: nil,
            model: URL(fileURLWithPath: "/usr/bin/true"), litertLib: nil, dispatchDir: nil
        ), elements: [], keymap: nil, frontApp: app)
    }

    private func steps(_ task: String, front: String? = nil) -> [String] {
        (plan(task, front: front)?.steps ?? []).map { step in
            switch step {
            case .open(let app): "open \(app.name)"
            case .press(let combo): combo.keys
            default: "other"
            }
        }
    }

    @Test("A command in German is the English one", arguments: [
        ("scroll nach unten", Command.scroll(.down, amount: 1)), ("Scrolle ein bisschen nach unten.", .scroll(.down, amount: 1)),
        ("nach unten scrollen", .scroll(.down, amount: 1)), ("runter", .scroll(.down, amount: 1)), ("kannst du runterscrollen", .scroll(.down, amount: 1)),
        ("scroll ganz nach unten", .scroll(.down, amount: 5)), ("scroll hoch", .scroll(.up, amount: 1)),
        ("ganz nach oben scrollen", .scroll(.up, amount: 5)), ("noch einmal", .repeatLast), ("mehr", .repeatLast),
        ("öffne einen neuen Tab", .newTab), ("neuer Tab", .newTab), ("mach einen neuen Tab auf", .newTab),
        ("kannst du bitte einen neuen Tab öffnen?", .newTab), ("schließe den Tab", .closeTab), ("mach den Tab zu", .closeTab),
        ("diesen Tab schließen", .closeTab), ("nächster Tab", .nextTab), ("wechsle zum vorherigen Tab", .prevTab),
        ("neues Fenster", .newWindow), ("Fenster schließen", .closeWindow(name: nil)), ("mach das Fenster zu", .closeWindow(name: nil)),
        ("zurück", .back), ("geh zurück", .back), ("vorwärts", .forward), ("lade die Seite neu", .reload), ("neu laden", .reload),
        ("widerrufen", .undo), ("mach das rückgängig", .undo), ("wiederholen", .redo), ("kopier das", .copy), ("einfügen", .paste),
        ("füge das ein", .paste), ("einsetzen", .paste), ("ausschneiden", .cut), ("wähle alles aus", .selectAll), ("alles markieren", .selectAll),
        ("sichern", .save), ("speichere das", .save), ("drucken", .print), ("vergrößern", .zoomIn), ("zoom raus", .zoomOut),
        ("Originalgröße", .actualSize), ("finde Rechnung", .find(text: "rechnung")), ("suche Rechnung auf dieser Seite", .find(text: "rechnung")),
        ("suche auf dieser Seite nach Rechnung", .find(text: "rechnung")), ("schließe Safari", .quitApp(name: "safari")),
        ("beende Safari", .quitApp(name: "safari")), ("mach Safari zu", .quitApp(name: "safari")), ("schließe die App", .quitApp(name: "")),
        ("die App beenden", .quitApp(name: "")), ("wo ist der Senden-Knopf", .point(target: "senden-knopf")),
        ("zeig mir, wo der Senden-Knopf ist", .point(target: "senden-knopf")), ("Bitte scroll nach unten, danke", .scroll(.down, amount: 1)),
        ("ich möchte die Seite neu laden", .reload), ("stopp", .sessionControl(verb: "stop")), ("abbrechen", .sessionControl(verb: "stop")),
    ])
    func commands(said: String, command: Command) {
        #expect(parseRequest(said) == .single(command))
        #expect(parseRequest(said.decomposedStringWithCanonicalMapping) == .single(command))
    }

    @Test("Typed without an umlaut or an ß", arguments: [
        ("schliesse den Tab", Command.closeTab), ("oeffne einen neuen Tab", .newTab), ("offne einen neuen Tab", .newTab),
        ("zurueck", .back), ("mach das ruckgangig", .undo), ("druecke die Leertaste", .press(KeyCombo(machine: "space")!)),
        // Not "drücke das".
        ("drucke das", .print),
    ])
    func bare(said: String, command: Command) {
        #expect(parseRequest(said) == .single(command))
    }

    @Test("A key by its German name, or its English one", arguments: [
        ("drücke Enter", "return"), ("drück die Eingabetaste", "return"), ("drücke die Taste Escape", "escape"), ("Leertaste drücken", "space"),
        ("drücke Pfeil nach unten", "down"), ("drücke cmd+t", "cmd+t"), ("drücke 7", "7"),
    ])
    func keys(said: String, key: String) throws {
        #expect(parseRequest(said) == .single(.press(try #require(KeyCombo(machine: key)))))
    }

    @Test("Apps open and quit, wherever the verb stands", arguments: [
        ("öffne Safari", ["open Safari"]), ("Öffne safari.", ["open Safari"]), ("oeffne Safari", ["open Safari"]),
        ("Bitte öffne die App Notizen", ["open Notes"]), ("öffne mal den Rechner", ["open Calculator"]), ("starte den Taschenrechner, bitte", ["open Calculator"]),
        ("mach Safari auf", ["open Safari"]), ("mach mal bitte die Notizen auf", ["open Notes"]), ("ruf den Kalender auf", ["open Calendar"]),
        ("Safari öffnen", ["open Safari"]), ("kannst du Safari öffnen?", ["open Safari"]), ("kannst du mir bitte den Kalender öffnen", ["open Calendar"]),
        ("könntest du die Notizen aufmachen", ["open Notes"]), ("geh zum Kalender", ["open Calendar"]), ("wechsle zu den Notizen", ["open Notes"]),
        ("schließe die Notizen", ["open Notes", "cmd+q"]), ("beende Notizen", ["open Notes", "cmd+q"]), ("Notizen beenden", ["open Notes", "cmd+q"]),
        ("kannst du die Notizen schließen", ["open Notes", "cmd+q"]), ("mach die Notizen zu", ["open Notes", "cmd+q"]),
        ("öffne die Notizen-App", ["open Notes"]), ("öffne Safari und Notizen", ["open Safari", "open Notes"]),
        ("öffne den Rechner und beende Notizen", ["open Calculator", "open Notes", "cmd+q"]),
        ("Safari öffnen, bitte", ["open Safari"]), ("den Kalender öffnen bitte", ["open Calendar"]), ("Notizen beenden, danke", ["open Notes", "cmd+q"]),
    ])
    func apps(said: String, expected: [String]) {
        #expect(steps(said) == expected)
    }

    @Test("Opening an app goes on with what else was asked", arguments: [
        "öffne Safari und suche nach Katzen", "öffne Safari und dann suche nach Katzen", "Öffne Safari, suche nach Katzen",
    ])
    func goesOn(said: String) throws {
        let plan = try #require(plan(said))
        #expect(plan.steps.count == 1 && plan.continues)
        #expect(plan.note == "continues: search for katzen")
    }

    @Test("What names no app opens and quits none", arguments: [
        "öffne den Ordner Downloads", "öffne den ersten Link", "öffne die letzte Nachricht", "schließe diesen Dialog", "schließe die Nachricht",
        "Nachricht schließen", "schließe alles", "alles schließen", "alle Fenster schließen", "schließe das", "mach alles zu", "mach das zu",
        "beende den Anruf", "Anruf beenden", "starte den Rechner neu", "Rechner neu starten", "schalte Bluetooth ein", "mach die Musik an",
        "mach das Licht aus", "öffne Safari nicht", "kannst du das Fenster öffnen?", "öffne die Datei in Vorschau",
    ])
    func noApp(said: String) {
        #expect(steps(said, front: "safari").isEmpty, "\(steps(said, front: "safari"))")
    }

    @Test("\"Post\" is an English word too, and no name for Mail", arguments: ["open the post", "close the post", "open post", "öffne die Post"])
    func post(said: String) {
        #expect(steps(said, front: "safari").isEmpty, "\(steps(said, front: "safari"))")
    }

    @Test("Whole sentences are typed as they were said", arguments: [
        "Ich lade dich ein", "Das Meeting ist um drei", "ich suche eine Wohnung", "Die Rechnung kommt morgen", "Ein Kollege hat angerufen",
        "Mein Zug hat Verspätung", "Es ist kalt draußen", "Hier ist der Link", "ich bin in Berlin",
    ])
    func sentences(text: String) {
        for said in ["Tippe \(text)", "tipp bitte \(text)"] {
            #expect(parseRequest(said) == .single(.type(text: text)), "\(said)")
            #expect(typingPayload(said) == text, "\(said)")
        }
    }

    @Test("German quotation marks are not typed", arguments: ["Tippe „Hallo Welt“", "Tippe „Hallo Welt”", "gib „Hallo Welt“ ein", "tippe “Hallo Welt”"])
    func quoted(said: String) {
        #expect(quotedString(said) == "Hallo Welt")
        #expect(typingPayload(said) == "Hallo Welt")
        let typed = plan(said)?.steps.compactMap { step -> String? in
            if case .type(let text, _) = step { text } else { nil }
        }
        #expect(typed == ["Hallo Welt"])
    }

    @Test("A search keeps the place it is about")
    func searchesWithAPlace() {
        #expect(typingPayload("Suche nach Hotels in Berlin") == "Hotels in Berlin")
        // "Bar" is a field in English only.
        #expect(typingPayload("such nach einer Bar in Hamburg") == "einer Bar in Hamburg")
        #expect(typingPayload("tippe wir treffen uns in der Bar") == "wir treffen uns in der Bar")
    }

    @Test("Text to type keeps its letters and its case")
    func typing() {
        #expect(parseRequest("tippe Schöne Grüße, Anna!") == .single(.type(text: "Schöne Grüße, Anna!")))
        #expect(parseRequest("gib Guten Morgen ein") == .single(.type(text: "Guten Morgen")))
        #expect(parseRequest("tippe bitte ich bin in Berlin") == .single(.type(text: "ich bin in Berlin")))
        #expect(typingPayload("tippe Guten Morgen") == "Guten Morgen")
        #expect(typingPayload("gib Guten Morgen ein") == "Guten Morgen")
        for said in [
            "tippe auf Senden", "tippe in die Adressleiste", "gib mein Passwort ein", "tippe meinen Namen", "gib Katzen in das Suchfeld ein",
            "gib mir ein Beispiel", "schreib Anna eine Nachricht", "tippe das Passwort", "tippe das", "tippe etwas", "tippe hier",
            "tippe hier auf Senden", "tippe den blauen Knopf an", "tippe Katzen in die Suche", "tippe eine Nachricht an Anna",
        ] {
            #expect(parseRequest(said) == nil, "\(said)")
            #expect(typingPayload(said) == nil, "\(said)")
        }
    }

    @Test("An address, and a search")
    func addresses() {
        func url(_ said: String) -> String? {
            guard case .single(.openURL(let url, _))? = parseRequest(said) else { return nil }
            return url
        }
        #expect(url("öffne die Seite youtube.com")?.contains("youtube.com") == true)
        #expect(url("geh auf amazon.de")?.contains("amazon.de") == true)
        #expect(url("ruf wikipedia.org auf")?.contains("wikipedia.org") == true)
        for said in ["suche Katzen auf YouTube", "suche auf YouTube nach Katzen", "kannst du auf YouTube nach Katzen suchen", "such nach Katzen bei YouTube"] {
            #expect(url(said)?.contains("youtube.com/results?search_query=katzen") == true, "\(said)")
        }
        #expect(url("suche im Internet nach Brot backen")?.contains("google.com/search?q=brot") == true)
        for said in ["suche nach Salz und Pfeffer", "kannst du nach Salz und Pfeffer suchen"] {
            #expect(isSearchRequest(withoutPoliteOpening(said)) && typingPayload(withoutPoliteOpening(said)) == "Salz und Pfeffer", "\(said)")
        }
    }

    @Test("What only looks like a command stays as it was said", arguments: [
        "weiter", "wiederherstellen", "sichern als PDF", "kopiere den Link", "senden widerrufen", "öffne", "füge das Bild darunter ein",
        "tippe hallo und drücke Enter", "suche nach Katzen und öffne das erste Ergebnis", "die Datei löschen",
    ])
    func unchanged(said: String) {
        #expect(Language.inEnglish(said) == said)
        #expect(parseRequest(said) == nil)
    }

    @Test("English, Spanish and Polish requests are not read as German ones")
    func others() throws {
        func requests(_ file: String, _ list: String, _ key: String) throws -> [String] {
            let data = try Data(contentsOf: repoRoot().appendingPathComponent(file))
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            return (json?[list] as? [[String: Any]] ?? []).compactMap { $0[key] as? String }
        }
        let translated = [Language.spanish, .polish].map(\.commands).flatMap { commands in
            Array(commands.whole.keys) + commands.starts.map { $0.said + "Safari" }
        }
        let said = try requests("bench/natural/manifest.json", "entries", "command")
            + requests("bench/everyday/cases.json", "cases", "text") + requests("bench/voice/manifest.json", "entries", "command") + translated
        #expect(said.count >= 300)
        let german = Language.german.commands
        for text in said {
            #expect(german.english(for: text) == nil, "\(text)")
            let lowered = text.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".,!? "))
            #expect(!german.openings.contains { lowered.hasPrefix($0 + " ") || lowered.hasPrefix($0 + ",") }, "\(text)")
            #expect(!german.endings.contains { lowered.hasSuffix(" " + $0) }, "\(text)")
        }
    }

    @Test("The lists are written the way a request is compared, and say each thing once")
    func lists() {
        let commands = Language.german.commands
        #expect(commands.repeated.isEmpty, "\(commands.repeated)")
        for phrase in Array(commands.whole.keys) + commands.starts.map(\.said) + commands.openings + commands.endings {
            #expect(phrase == phrase.lowercased().precomposedStringWithCanonicalMapping && !phrase.contains("  "), "\(phrase)")
        }
        for english in Set(commands.whole.values) { #expect(parseRequest(english) != nil, "\(english)") }
    }
}
