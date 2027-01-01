extension Language {
    /// Words stand apart, but a verb changes its ending between a request and a
    /// button ("lösche das", "Löschen"), so most are `words`, in each form
    /// people use. `parts` are for what German writes as one long word.
    ///
    /// Buttons are worded as macOS words them ("Sichern" is Save, "Widerrufen"
    /// Undo), and as other apps do. What people type without an umlaut or an
    /// "ß" ("loeschen", "schliessen") counts too.
    static let german = Language(
        code: "de",
        attachesEndings: true,
        // Not "bitte": with a question mark, which is not heard, it is "what?".
        answers: AnswerWords(
            yes: [
                "ja", "jawohl", "jep", "klar", "genau", "gerne", "gern", "natürlich", "natuerlich", "sicher", "richtig", "stimmt",
                "einverstanden", "bestätigt", "bestaetigt",
            ],
            // "Ja, nicht löschen" is no yes.
            no: ["nein", "nee", "nö", "noe", "nicht", "niemals", "abbrechen"],
            stop: germanStops
        ),
        // The verb stands first in an order (`commands`) and last after "kannst
        // du" and "ich möchte": "Safari öffnen".
        apps: AppRequestWords(
            open: [" öffnen", " oeffnen", " starten", " aufmachen"],
            quit: [" beenden", " schließen", " schliessen", " zumachen"],
            endings: [" bitte", " danke", " danke schön", " danke schoen", " dankeschön", " dankeschoen", " jetzt", " für mich", " fuer mich"],
            kinds: ["-app", " programm", "-browser"],
            // macOS knows what its apps are called; this is what people call them.
            // Not "post": these count in English requests too, "open the post".
            nicknames: [
                "einstellungen": "system settings", "systemeinstellung": "system settings",
                "taschenrechner": "calculator", "rechner": "calculator", "e-mail": "mail", "e-mails": "mail", "emails": "mail",
                "mails": "mail", "musik": "music", "wetter": "weather", "fotos": "photos", "bilder": "photos",
                "notizen": "notes", "kalender": "calendar", "nachrichten": "messages", "karten": "maps",
                "erinnerungen": "reminders", "aktien": "stocks", "bücher": "books", "buecher": "books",
                "wörterbuch": "dictionary", "woerterbuch": "dictionary", "aktivitätsanzeige": "activity monitor",
                "aktivitaetsanzeige": "activity monitor", "texteditor": "textedit",
            ]
        ),
        // "Klick auf Sichern", and with the verb last "auf Sichern klicken",
        // "den Link Hilfe anklicken".
        clicks: ClickWords(
            before: CommandWords.each(
                ["klicke bitte", "klick bitte", "klicke mal", "klick mal", "klicke", "klick", "tippe auf", "tipp auf"],
                ["auf den", "auf die", "auf das", "auf", "den", "die", "das", ""]
            ),
            after: ["anklicken", "klicken", "antippen"],
            openings: ["bitte ", "kannst du ", "auf den ", "auf die ", "auf das ", "auf ", "den ", "die ", "das "],
            endings: [" bitte"],
            kinds: ["button", "knopf", "schaltfläche", "schaltflaeche", "taste", "link", "tab", "reiter"]
        ),
        safety: SafetyWords(
            acts: [
                // "Zuletzt gelöscht" is a folder: whole words.
                // A verb can stand around what it is about: `apart`.
                .delete: WordList(words: [
                    "löschen", "lösche", "lösch", "loeschen", "loesche", "loesch", "entfernen", "entferne", "entfern",
                    "verwerfen", "verwirf", "überschreiben", "überschreibe", "ueberschreiben", "ueberschreibe",
                    "papierkorb entleeren", "papierkorb leeren", "in den papierkorb", "entleere den papierkorb", "leere den papierkorb", "leer den papierkorb",
                    "wegwerfen",
                ], apart: ["wirf": ["weg"], "schmeiß": ["weg"], "schmeiss": ["weg"]]),
                .uninstall: WordList(words: ["deinstallieren", "deinstalliere", "deinstallier"]),
                // The menu is "Format".
                .reset: WordList(words: [
                    "zurücksetzen", "zuruecksetzen", "formatieren", "formatiere", "werkseinstellungen",
                ], apart: ["setz": ["zurück", "zurueck"], "setze": ["zurück", "zurueck"]]),
                // "Gesendet" is a mailbox. "Weiterleiten" only opens a draft.
                .send: WordList(words: [
                    "senden", "sende", "absenden", "versenden", "versende", "schicken", "schicke", "schick",
                    "abschicken", "verschicken", "verschicke",
                ]),
                .publish: WordList(words: [
                    "veröffentlichen", "veröffentliche", "veroeffentlichen", "veroeffentliche", "publizieren", "publiziere",
                    "posten", "einreichen",
                ], apart: [
                    "reich": ["ein"], "reiche": ["ein"],
                    // "Poste" alone is a job or a post office in French.
                    "poste": ["das", "den", "die", "es", "ein", "eine", "einen", "diesen", "dieses", "diese", "mein", "meine", "meinen"],
                ]),
                // A shop's last button has to say so: "Zahlungspflichtig
                // bestellen". "Bestellungen" and "Überweisungen" are lists,
                // "Zahlen" may be numbers.
                .pay: WordList(
                    exact: ["zahlen", "überweisung", "ueberweisung", "neue überweisung", "neue ueberweisung"],
                    words: [
                        "bezahlen", "bezahle", "bezahl", "jetzt zahlen", "zahle", "kaufen", "kaufe", "kauf",
                        "bestellen", "bestelle", "bestell", "zahlungspflichtig", "kostenpflichtig", "zur kasse",
                        "buchen", "buche", "überweisen", "überweise", "überweis", "ueberweisen", "ueberweise", "ueberweis",
                    ],
                    // "Bestellung aufgeben", "gib die Bestellung auf".
                    apart: [
                        "bestellung": ["aufgeben", "abschließen", "abschliessen"],
                        "zahlung": ["abschließen", "abschliessen", "ausführen", "ausfuehren", "freigeben"],
                        "überweisung": ["abschließen", "abschliessen", "ausführen", "ausfuehren", "freigeben"],
                        "ueberweisung": ["abschließen", "abschliessen", "ausführen", "ausfuehren", "freigeben"],
                        "gib": ["bestellung auf"], "gebe": ["bestellung auf"],
                        "schließ": ["bestellung ab", "zahlung ab", "überweisung ab"],
                        "schließe": ["bestellung ab", "zahlung ab", "überweisung ab"],
                        "schliess": ["bestellung ab", "zahlung ab", "ueberweisung ab"],
                        "schliesse": ["bestellung ab", "zahlung ab", "ueberweisung ab"],
                        "führ": ["zahlung aus", "überweisung aus"], "führe": ["zahlung aus", "überweisung aus"],
                        "fuehr": ["zahlung aus", "ueberweisung aus"], "fuehre": ["zahlung aus", "ueberweisung aus"],
                    ]
                ),
                // Not "akzeptieren": it is the OK button under a text about cookies.
                .agree: WordList(words: [
                    "bestätigen", "bestätige", "bestätig", "bestaetigen", "bestaetige", "kündigen", "kündige", "kuendigen", "kuendige",
                    "stornieren", "storniere",
                ]),
                // "Beenden" is also the end of a call or of editing.
                .quit: WordList(
                    parts: ["beende"],
                    except: [
                        "beendet", "anruf beenden", "beende den anruf", "gespräch beenden", "beende das gespräch",
                        "vollbild beenden", "vollbildmodus beenden", "beende den vollbildmodus",
                        "bearbeiten beenden", "bearbeitung beenden", "beende die bearbeitung",
                    ]
                ),
                .signOut: WordList(words: [
                    "abmelden", "ausloggen",
                ], apart: ["melde mich": ["ab"], "meld mich": ["ab"], "logge mich": ["aus"], "log mich": ["aus"]]),
            ],
            // "Ausschalten" alone turns off the Mac, "Bluetooth ausschalten" does not.
            controls: WordList(
                exact: ["ausschalten", "neu starten"],
                words: ["neustart", "jetzt neu starten", "herunterfahren", "mac ausschalten", "computer ausschalten"]
            ),
            trash: WordList(parts: ["papierkorb"]),
            changes: [
                // "Standard" alone is a kind of delivery, or a size.
                .defaultApp: WordList(
                    words: ["standard festlegen", "standardmäßig", "standardmaessig"], parts: ["als standard", "standardbrowser", "standard browser"]
                ),
                .permission: WordList(words: [
                    "erlauben", "erlaube", "zulassen", "gestatten", "genehmigen", "gewähren", "gewaehren", "autorisieren",
                ]),
                .install: WordList(words: ["installieren", "installiere"]),
            ],
            asksForChange: [
                // "Standard Notes" is an app, "Standardversand" a kind of delivery.
                .defaultApp: WordList(
                    words: ["als standard", "zum standard", "standard festlegen", "standardmäßig", "standardmaessig"],
                    parts: ["standardbrowser", "standard browser", "standardprogramm", "standard programm", "standardapp", "standard app", "standardanwendung"]
                ),
                .permission: WordList(
                    words: [
                        "erlauben", "erlaube", "erlaub", "zulassen", "gestatten", "gestatte", "genehmigen", "genehmige",
                        "gewähren", "gewähre", "gewaehren", "gewaehre", "autorisieren", "autorisiere",
                        "akzeptieren", "akzeptiere", "zustimmen", "zugriff",
                    ],
                    parts: ["berechtigung"]
                ),
                // Whole words: "deinstalliere" asks for the opposite.
                .install: WordList(words: [
                    "installieren", "installiere", "installier", "aktualisieren", "aktualisiere", "updaten", "update",
                ]),
            ],
            // "Nicht erlauben", "Cookies ablehnen", "Jetzt nicht".
            refuses: WordList(
                first: ["nicht", "nie", "niemals"],
                words: ["ablehnen", "verweigern", "jetzt nicht", "nicht erlauben", "nicht zulassen", "später", "spaeter"]
            ),
            // „Safari“ verwenden.
            useApp: UseApp(
                before: ["verwende", "benutze", "nutze"], after: ["verwenden", "benutzen", "nutzen"],
                asked: WordList(words: ["verwende", "verwenden", "benutze", "benutzen", "nutze", "nutzen"])
            ),
            // Prose has every ending ("wird gelöscht", "das Löschen"): stems.
            dialogRisks: WordList(
                words: [
                    "senden", "sendet", "gesendet", "abgesendet", "versendet", "schicken", "abgeschickt", "verschickt",
                    "kaufen", "kauf", "kaufst", "neu starten", "neu gestartet", "zahlen", "zahlst", "verwirfst",
                    // "Änderungen gehen verloren", "verlierst du".
                    "nicht widerrufen", "nicht mehr widerrufen", "für immer",
                ],
                parts: [
                    "lösch", "entfern", "papierkorb", "deinstall", "verwerfen", "verworfen", "überschr", "ersetz",
                    "zurückgesetzt", "zurücksetz", "endgültig", "dauerhaft", "unwiderruflich", "rückgängig", "verloren", "verlier",
                    "veröffentlich", "bezahl", "zahlung", "kostenpflichtig", "bestell", "überweis", "abgebucht",
                    "abmeld", "abgemeldet", "ausschalten", "ausgeschaltet", "herunterfahren", "neustart",
                ],
                except: ["entfernung", "überschrift"]
            ),
            // Not every "abbrechen": "Abo abbrechen" is what such a dialog is about.
            backsOut: WordList(
                exact: [
                    "abbrechen", "schließen", "schliessen", "zurück", "zurueck", "hilfe", "überspringen", "ueberspringen",
                    "mehr erfahren", "weitere infos", "weitere informationen", "beide behalten", "vielleicht später", "vielleicht spaeter",
                ],
                first: [
                    "nicht", "nein", "nie", "niemals", "behalten", "später", "spaeter", "sichern", "speichern", "anzeigen",
                ]
            ),
            losesWork: WordList(exact: [
                "nicht sichern", "nicht speichern", "nicht behalten", "änderungen nicht sichern", "änderungen nicht speichern",
                "änderungen verwerfen", "aenderungen verwerfen",
            ]),
            secretFields: WordList(
                words: ["zugangscode", "sicherheitscode", "gerätecode", "geraetecode"], parts: ["passwort", "passwört", "kennwort", "kennwört"]
            ),
            chatOrMailApps: WordList(parts: ["nachrichten"]),
            // It is called the same.
            terminalApps: WordList(parts: ["terminal"])
        ),
        commands: germanCommands
    )

    /// "Stopp", "halt an", "nein, warte". A "nein" before one of these is a
    /// comma away from it; the opposite is "nicht anhalten".
    private static let germanStops: Set<String> = {
        let orders = [
            "stopp", "stop", "halt", "halt an", "anhalten", "stoppe", "hör auf", "hoer auf", "aufhören", "aufhoeren",
            "warte", "moment", "abbrechen", "brich ab", "abbruch", "lass das", "lass es", "vergiss es", "genug", "es reicht", "das reicht",
        ]
        let said = ["", "nein "].flatMap { before in
            orders.flatMap { order in ["", " mal", " bitte", " mal bitte", " jetzt", " sofort"].map { before + order + $0 } }
        }
        return Set((said + ["stopp das", "stoppe das", "stop das", "brich das ab", "einen moment", "einen moment bitte", "schon gut"]).map(AppIndex.joined))
    }()

    /// Each phrase, and the ways it is typed without an umlaut or an "ß":
    /// "schließe", "schliesse"; "öffne", "oeffne", "offne".
    private static func typed(_ phrases: [String]) -> [String] {
        let spelled: [Character: String] = ["ä": "ae", "ö": "oe", "ü": "ue", "ß": "ss"]
        let bare: [Character: String] = ["ä": "a", "ö": "o", "ü": "u", "ß": "ss"]
        return phrases.flatMap { phrase in
            // "Drucke" is "print", so "drücke" is not typed that way.
            let ways = phrase.contains("drück") ? [spelled] : [spelled, bare]
            let plain = ways.map { letters in phrase.map { letters[$0] ?? String($0) }.joined() }
            return Set([phrase] + plain).sorted()
        }
    }

    /// Commands as they are said in German, each list under the English that
    /// Grammar.swift reads. What is not here goes to the model as it was said.
    ///
    /// An order puts the verb first ("öffne den Tab") and may leave a piece of
    /// it at the end ("mach den Tab auf"). After "kannst du" it is last ("den
    /// Tab öffnen").
    private static let germanCommands: CommandWords = {
        let each = CommandWords.each
        let make = ["mach", "mache"]
        let open = ["öffne", "starte"]
        let close = ["schließe", "schließ"]
        let quit = ["beende"]
        // Said between the verb and the name. "Das" on its own is no article:
        // "schließe das" names no app.
        let softly = ["", "mal", "bitte", "mir", "mir mal", "mir bitte", "bitte mal", "mal bitte"]
        let articles = ["", "den", "die", "meine", "meinen", "die app", "das programm"]
        let before = softly.flatMap { soft in articles.map { [soft, $0].filter { !$0.isEmpty }.joined(separator: " ") } }
        /// "Öffne den Tab", "mach den Tab auf", "den Tab öffnen".
        func opening(_ things: [String]) -> [String] {
            each(["öffne"], things) + each(make, things.map { $0 + " auf" }) + things.flatMap { [$0 + " öffnen", $0 + " aufmachen"] }
        }
        func closing(_ things: [String]) -> [String] {
            each(close, things) + each(make, things.map { $0 + " zu" }) + things.flatMap { [$0 + " schließen", $0 + " zumachen"] }
        }
        let scroll = ["scroll", "scrolle"]
        let down = ["nach unten", "runter", "herunter", "abwärts"], up = ["nach oben", "hoch", "rauf", "aufwärts"]
        /// "Scroll nach unten", "nach unten scrollen".
        func scrolling(_ ways: [String]) -> [String] { each(scroll, ways) + ways.map { $0 + " scrollen" } }
        func a(_ amounts: [String], _ ways: [String]) -> [String] { amounts.flatMap { amount in ways.map { amount + " " + $0 } } }
        let little = ["ein bisschen", "bisschen", "etwas", "ein wenig", "ein stück"]
        let press = ["drücke", "drück"]
        let type = ["tippe", "tipp", "tippe bitte", "tipp bitte"]
        /// How something is named: "das Passwort", "meinen Namen".
        let things = [
            "das", "den", "die", "etwas", "was", "ein", "eine", "einen", "es", "mir", "mein", "meine", "meinen", "dein", "deine", "deinen",
        ]
        /// "Drücke die Leertaste", "Leertaste drücken".
        func keys(_ names: [String]) -> [String] { each(press, names) + names.map { $0 + " drücken" } }
        let next = ["nächster tab", "nächsten tab", "nächstes tab", "nächste tab", "den nächsten tab"]
        let previous = ["vorheriger tab", "vorherigen tab", "vorheriges tab", "vorherige tab", "den vorherigen tab", "voriger tab", "vorigen tab"]
        let move = ["geh", "gehe", "wechsel", "wechsle", "wechsele", "spring", "springe"]
        let toNext = ["zum nächsten tab"], toPrevious = ["zum vorherigen tab", "zum vorigen tab", "zum letzten tab"]
        let newTab = ["neuer tab", "neuen tab", "neues tab", "einen neuen tab", "ein neues tab", "einen tab", "noch einen tab"]
        let newWindow = ["neues fenster", "ein neues fenster", "noch ein fenster"]
        let tab = ["tab", "den tab", "das tab", "diesen tab", "dieses tab", "den aktuellen tab"]
        let window = ["fenster", "das fenster", "dieses fenster", "das aktuelle fenster"]
        let app = ["app", "die app", "diese app", "das programm", "dieses programm"]
        let search = ["suche nach", "such nach", "suche mal nach", "such mal nach", "suche"]
        let thisPage = ["auf dieser seite", "auf der seite"]
        let google = ["auf google", "bei google", "in google", "mit google", "im internet", "im web", "im netz"]
        let youtube = ["auf youtube", "bei youtube", "in youtube"]
        let wikipedia = ["auf wikipedia", "bei wikipedia", "in wikipedia", "in der wikipedia"]
        let github = ["auf github", "bei github", "in github"]
        /// "Suche auf YouTube nach Katzen".
        func searching(_ places: [String]) -> [String] {
            each(["suche", "such"], places.flatMap { [$0 + " nach", $0] })
        }
        let whole: [String: [String]] = [
            "scroll down": scrolling(down + ["weiter nach unten", "weiter runter"]) + down + ["runterscrollen", "herunterscrollen", "weiter runter"],
            "scroll up": scrolling(up + ["weiter nach oben", "weiter hoch"]) + up + ["hochscrollen", "weiter hoch"],
            "scroll down a bit": scrolling(a(little, down) + ["ein bisschen", "ein wenig", "ein stück"]) + a(little, down),
            "scroll up a bit": scrolling(a(little, up)) + a(little, up),
            "scroll down a lot": scrolling(["ganz nach unten", "bis ganz nach unten", "ganz runter", "bis zum ende", "ans ende", "zum ende"])
                + ["ganz nach unten", "ganz runter"],
            "scroll up a lot": scrolling(["ganz nach oben", "bis ganz nach oben", "ganz hoch", "zum anfang", "an den anfang"])
                + ["ganz nach oben", "ganz hoch"],
            // "Weiter" is what the button to go on is called, so it is not here.
            "more": ["mehr", "noch mehr", "scroll weiter", "scrolle weiter", "weiter scrollen", "weiterscrollen"],
            "again": ["noch mal", "nochmal", "noch einmal", "erneut", "wiederhole", "wiederhole das"],
            "zoom in": ["vergrößern", "vergrößere", "größer", "zoom rein", "zoome rein", "reinzoomen", "heranzoomen"]
                + each(make, ["größer", "das größer", "es größer", "die seite größer"]),
            "zoom out": ["verkleinern", "verkleinere", "kleiner", "zoom raus", "zoome raus", "rauszoomen", "herauszoomen"]
                + each(make, ["kleiner", "das kleiner", "es kleiner", "die seite kleiner"]),
            "actual size": ["originalgröße", "tatsächliche größe", "normale größe"],
            "next tab": next + toNext + each(move, toNext) + toNext.flatMap { [$0 + " wechseln", $0 + " gehen"] },
            "previous tab": previous + toPrevious + each(move, toPrevious) + toPrevious.flatMap { [$0 + " wechseln", $0 + " gehen"] },
            "new tab": newTab.filter { !["einen tab"].contains($0) } + opening(newTab),
            "close tab": closing(tab),
            // "Das Fenster öffnen" is said in a room, too.
            "new window": newWindow + opening(newWindow),
            "close window": closing(window),
            "close the app": closing(app) + each(quit, app) + app.map { $0 + " beenden" },
            "quit": ["beenden"],
            "back": [
                "zurück", "zurückgehen", "geh zurück", "gehe zurück", "geh eine seite zurück", "gehe eine seite zurück", "eine seite zurück",
                "vorherige seite", "zur vorherigen seite", "geh zur vorherigen seite", "gehe zur vorherigen seite",
            ],
            "forward": [
                "vorwärts", "geh vorwärts", "gehe vorwärts", "eine seite vor", "geh eine seite vor", "gehe eine seite vor",
                "nächste seite", "zur nächsten seite", "geh zur nächsten seite", "gehe zur nächsten seite",
            ],
            "reload": [
                "neu laden", "neuladen", "lade neu", "lad neu", "seite neu laden", "die seite neu laden", "diese seite neu laden",
                "lade die seite neu", "lad die seite neu", "lade diese seite neu", "seite aktualisieren", "die seite aktualisieren",
                "aktualisiere die seite", "aktualisiere diese seite",
            ],
            // As macOS calls them in the Edit menu, and as others do.
            "undo": ["widerrufen", "widerrufe", "widerrufe das", "das widerrufen", "rückgängig", "rückgängig machen", "das rückgängig machen"]
                + each(make, ["das rückgängig", "es rückgängig", "rückgängig"]),
            // Not "wiederherstellen", as it is in that menu: elsewhere it is the
            // button that restores something.
            "redo": ["wiederholen"],
            "copy": ["kopieren", "kopiere", "kopier", "kopiere das", "kopier das", "das kopieren", "auswahl kopieren", "kopiere die auswahl"],
            "paste": [
                "einsetzen", "einfügen", "setz ein", "setze ein", "füg ein", "füge ein", "füg das ein", "füge das ein", "setz das ein", "setze das ein",
                "das einfügen", "das einsetzen", "hier einfügen", "hier einsetzen", "füge es ein", "füge das hier ein", "füg das hier ein",
            ],
            "cut": ["ausschneiden", "das ausschneiden", "schneide aus", "schneide das aus", "schneid das aus"],
            "select all": [
                "alles auswählen", "alle auswählen", "alles markieren", "wähle alles aus", "wähl alles aus", "markiere alles", "markier alles",
            ],
            "save": [
                "sichern", "sichere", "sichere das", "das sichern", "speichern", "speichere", "speicher", "speichere das", "speicher das",
                "das speichern", "datei speichern", "die datei speichern", "speichere die datei", "datei sichern", "die datei sichern",
            ],
            "print": [
                "drucken", "ausdrucken", "drucke", "drucke das", "druck das", "druck das aus", "drucke das aus", "das drucken", "das ausdrucken",
                "drucke die seite", "drucke die seite aus", "seite drucken", "die seite drucken", "die seite ausdrucken",
            ],
            "find": ["suchen", "suche", "such"] + each(["suche", "such"], thisPage) + thisPage.map { $0 + " suchen" },
            "press return": keys(["die eingabetaste", "eingabetaste", "die entertaste", "entertaste"]),
            "press space": keys(["die leertaste", "leertaste"]),
            "press tab": keys(["die tabulatortaste", "tabulatortaste", "tabulator", "die tabtaste"]),
            "press escape": keys(["die escapetaste", "die escape-taste", "die esc-taste"]),
            "press down": keys(["pfeil nach unten", "pfeil runter", "die pfeiltaste nach unten"]),
            "press up": keys(["pfeil nach oben", "pfeil hoch", "die pfeiltaste nach oben"]),
            "press left": keys(["pfeil nach links", "pfeil links", "die pfeiltaste nach links"]),
            "press right": keys(["pfeil nach rechts", "pfeil rechts", "die pfeiltaste nach rechts"]),
        ]
        let starts: [String: [String]] = [
            "open": each(open, before + ["das", "mir das", "die seite", "die webseite", "die website"]) + each(["ruf", "rufe"], ["die seite"]),
            "go to": each(["geh", "gehe"], [
                "zu", "zum", "zur", "zu den", "zu der", "zu meinen", "zur app", "auf", "auf die seite", "zur seite", "in den", "in die",
            ]),
            "switch to": each(["wechsel", "wechsle", "wechsele"], ["zu", "zum", "zur", "zu den", "zu der", "zu meinen", "zur app"]),
            "close": each(close, before),
            "quit": each(quit, before),
            "type": type,
            "press": each(press, ["", "auf", "die taste"]),
            "search for": search,
            "search google for": searching(google) + ["google nach", "googel", "googele", "googel nach", "googele nach"],
            "search youtube for": searching(youtube),
            "search wikipedia for": searching(wikipedia),
            "find": ["finde"] + searching(thisPage),
            "where is": each(["wo ist", "wo sind"], ["", "der", "die", "das"]),
            "point at": each(["zeig auf", "zeige auf"], ["", "den", "die", "das"]),
            "underline": ["unterstreiche", "unterstreich"],
        ]
        /// "Suche Katzen auf YouTube", "nach Katzen auf YouTube suchen", "auf
        /// YouTube nach Katzen suchen".
        func finding(
            _ verb: String, _ end: String, at places: [String]
        ) -> [(english: (start: String, end: String), starts: [String], ends: [String])] {
            [
                (english: (start: verb, end: end), starts: search + ["such", "finde"], ends: places),
                (english: (start: verb, end: end), starts: ["nach"], ends: places.map { $0 + " suchen" }),
                (english: (start: verb, end: end), starts: places.map { $0 + " nach" }, ends: ["suchen"]),
            ].map { (english: $0.english, starts: typed($0.starts), ends: typed($0.ends)) }
        }
        // The rest of a verb that came apart, or a verb that stands last after
        // an article: without one, `apps` reads it.
        let named = before.filter { !$0.isEmpty }
        let apart: [(english: (start: String, end: String), starts: [String], ends: [String])] = [
            (english: (start: "open", end: ""), starts: each(make, before + ["das"]), ends: ["auf"]),
            (english: (start: "open", end: ""), starts: each(["ruf", "rufe"], before + ["die seite"]), ends: ["auf"]),
            (english: (start: "open", end: ""), starts: named + ["das"], ends: ["öffnen", "starten", "aufmachen", "aufrufen"]),
            (english: (start: "close", end: ""), starts: each(make, before), ends: ["zu"]),
            (english: (start: "close", end: ""), starts: named, ends: ["schließen", "beenden", "zumachen"]),
            (english: (start: "type", end: ""), starts: each(["gib", "gebe"], ["", "bitte"]), ends: ["ein"]),
            (english: (start: "search for", end: ""), starts: ["nach"], ends: ["suchen"]),
            (english: (start: "highlight", end: ""), starts: each(["heb", "hebe"], ["", "den", "die", "das"]), ends: ["hervor"]),
            (english: (start: "where is", end: ""), starts: each(["zeig mir wo", "zeige mir wo", "zeig mir, wo", "zeige mir, wo"], ["", "der", "die", "das"]),
             ends: ["ist", "sind"]),
        ].map { (english: $0.english, starts: typed($0.starts), ends: typed($0.ends)) }
        return CommandWords(
            openings: typed([
                "bitte", "hey skyfall", "hallo skyfall", "hallo", "kannst du", "kannst du bitte", "kannst du mal", "kannst du mir",
                "könntest du", "könntest du bitte", "könntest du mal", "könntest du mir", "würdest du", "würdest du bitte",
                "ich möchte", "ich würde gerne", "ich würde gern", "ich will", "jetzt", "dann",
            ]),
            endings: typed(["bitte", "danke", "danke schön", "dankeschön", "jetzt", "für mich"]),
            whole: whole.mapValues(typed), starts: starts.mapValues(typed),
            around: finding("find", "on this page", at: thisPage) + finding("search for", "on google", at: google)
                + finding("search for", "on youtube", at: youtube) + finding("search for", "on wikipedia", at: wikipedia)
                + finding("search for", "on github", at: github) + apart,
            // "Tippe auf Senden" is a tap, "gib mein Passwort ein" no words to
            // type, and "schließe alles" quits no app.
            unchanged: typed(each(["gib", "gebe"], ["auf", "in", "ins", "im", "an", "hier", "dort", "da", "passwort", "kennwort"] + things)
                + each(type, [
                    "auf", "in", "ins", "im", "an", "hier auf", "dort auf", "da auf", "passwort", "kennwort",
                    "eine nachricht", "eine mail", "eine e-mail", "eine antwort", "einen text", "mir ein", "mir eine", "mir einen",
                ])
                + each(close + quit, ["das", "es", "alles", "alle"]) + each(make, ["alles", "alle", "es", "mir alles"])
                + ["alles", "alle"]),
            namesThing: typed(each(type, things + ["hier", "dort", "da"])), tapEndings: ["an"],
            // "Ich suche" and "ich leiste" are verbs.
            fields: typed([
                "feld", "textfeld", "suchfeld", "eingabefeld", "adressfeld", "adressleiste", "adresszeile", "suchleiste", "url",
            ] + each(["in", "in die", "in der"], ["leiste", "suche"])),
            joiners: typed(["und", "dann", "danach", "anschließend"]),
            opensThenGoesOn: true
        )
    }()
}
