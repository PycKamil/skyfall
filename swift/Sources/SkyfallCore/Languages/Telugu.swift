extension Language {
    /// The verb comes last and changes its ending ("మూసెయ్యి", "మూసేయండి").
    /// Borrowed verbs are a noun with "చెయ్యి" (do): "డిలీట్ చెయ్యి". Particles are
    /// attached to a name: "నోట్స్‌ని". Speech recognizers also write Telugu in
    /// Latin letters: "notes close cheyyi".
    static let telugu = Language(
        code: "te",
        attachesEndings: true,
        answers: AnswerWords(
            yes: ["అవును", "ఔను", "సరే", "సరి", "అలాగే", "avunu"],
            no: ["కాదు", "వద్దు", "లేదు", "vaddu"],
            stop: [
                "ఆపు", "ఆపండి", "ఆపెయ్", "ఆపేయ్", "ఆగు", "ఆగండి", "ఆగిపో", "చాలు", "వద్దు", "రద్దుచేయి", "రద్దుచెయ్యి",
                "క్యాన్సిల్చెయ్యి", "క్యాన్సిల్చేయి", "aagu", "aapu",
            ]
        ),
        // Each begins with a space, so that it is a word of its own. "క్లోజ్
        // చెయ్యి" is said of apps, windows and tabs alike: only the whole name
        // of an app is quit.
        apps: AppRequestWords(
            open: [
                " తెరువు", " తెరు", " తెరవండి", " తెరవు", " తెరిచెయ్", " teruvu",
            ] + doing(["ఓపెన్", "లాంచ్", "open", "launch"]).map { " " + $0 },
            quit: doing(["క్విట్", "quit"]).map { " " + $0 },
            turnOn: doing(["ఆన్", "స్టార్ట్"]).map { " " + $0 },
            turnOff: closes.map { " " + $0 } + doing(["ఆఫ్"]).map { " " + $0 },
            endings: [" ప్లీజ్", " please", " దయచేసి"],
            fillers: ["ని", "ను", "కొంచెం", "ఇప్పుడు", "త్వరగా", "ni", "konchem"],
            particles: ["ని", "ను", " ni"],
            kinds: ["యాప్", "అప్లికేషన్", "బ్రౌజర్"],
            nicknames: [
                "సఫారి": "safari", "సఫారీ": "safari", "బ్రౌజర్": "safari", "నోట్స్": "notes", "ఫైండర్": "finder", "మెయిల్": "mail",
                "ఈమెయిల్": "mail", "క్యాలెండర్": "calendar", "క్యాలిక్యులేటర్": "calculator", "కాలిక్యులేటర్": "calculator",
                "మెసేజెస్": "messages", "మెసేజ్": "messages", "సందేశాలు": "messages", "ఫోటోలు": "photos", "ఫోటోస్": "photos",
                "మ్యూజిక్": "music", "మ్యాప్స్": "maps", "రిమైండర్స్": "reminders", "ఫేస్‌టైమ్": "facetime", "ఫేస్టైమ్": "facetime",
                "సెట్టింగ్స్": "system settings", "సెట్టింగులు": "system settings", "సిస్టమ్ సెట్టింగ్స్": "system settings",
                "యాప్ స్టోర్": "app store", "టెర్మినల్": "terminal",
                "క్రోమ్": "google chrome", "గూగుల్ క్రోమ్": "google chrome", "ఫైర్‌ఫాక్స్": "firefox", "వాట్సాప్": "whatsapp",
                "వాట్సప్": "whatsapp", "టెలిగ్రామ్": "telegram", "స్లాక్": "slack", "జూమ్": "zoom.us", "స్పాటిఫై": "spotify",
                "ఎక్సెల్": "microsoft excel", "వర్డ్": "microsoft word",
            ].reduce(into: [:]) { names, entry in
                names[entry.key] = entry.value
                // Before a particle a zero-width non-joiner keeps the last
                // consonant apart: "నోట్స్‌ని".
                if entry.key.unicodeScalars.last == "\u{0C4D}" { names[entry.key + "\u{200C}"] = entry.value }
            }
        ),
        clicks: ClickWords(
            after: doing(["క్లిక్", "ట్యాప్", "click"]) + ["నొక్కు", "నొక్కండి"],
            endings: [" పై", " మీద", "ని", "ను"], kinds: ["బటన్", "లింక్", "ట్యాబ్"]
        ),
        safety: SafetyWords(
            acts: [
                // "తొలగించిన" and "పంపిన" name what is deleted and sent.
                .delete: WordList(
                    words: [
                        "తొలగించు", "తొలగించండి", "తొలగించెయ్", "తొలగించేయి", "తీసెయ్", "తీసెయ్యి", "తీసేయి", "తీసేయ్", "తీసేయండి", "తీసివేయి",
                        "తీసివేయండి", "చెరిపెయ్", "చెరిపేయి", "చెరిపివేయి", "ట్రాష్‌కు తరలించు", "tolaginchu", "teesey", "teeseyi",
                    ] + doing(["డిలీట్", "డిలిట్", "రిమూవ్", "ట్రాష్ ఖాళీ", "ట్రాష్‌ను ఖాళీ", "ఓవర్‌రైట్"])
                ),
                .uninstall: WordList(words: doing(["అన్‌ఇన్‌స్టాల్", "అన్ఇన్స్టాల్", "అన్‌ఇన్స్టాల్"])),
                .reset: WordList(words: doing(["రీసెట్", "ఫార్మాట్"])),
                .send: WordList(words: [
                    "పంపు", "పంపండి", "పంపించు", "పంపించండి", "పంపెయ్", "పంపేయి", "పంపవా", "పంపిస్తావా", "pampu", "pampandi", "pampinchu",
                ] + doing(["సెండ్", "ఫార్వర్డ్"])),
                .publish: WordList(words: ["సమర్పించు", "సమర్పించండి", "ప్రచురించు", "ప్రచురించండి"] + doing(["పోస్ట్", "సబ్మిట్", "సబ్‌మిట్", "పబ్లిష్"])),
                .pay: WordList(words: [
                    "కొను", "కొనండి", "కొనుగోలు చేయండి", "కొనుగోలు చేయి", "చెల్లించు", "చెల్లించండి", "డబ్బు పంపు",
                ] + doing(["పే", "పేమెంట్", "ఆర్డర్", "ట్రాన్స్‌ఫర్", "ట్రాన్స్ఫర్", "చెకౌట్"])),
                .agree: WordList(words: ["నిర్ధారించు", "నిర్ధారించండి"] + doing(["కన్ఫర్మ్", "సభ్యత్వం రద్దు"])),
                .quit: WordList(words: doing(["క్విట్", "షట్ డౌన్", "షట్‌డౌన్", "రీస్టార్ట్"])),
                .signOut: WordList(words: ["సైన్ అవుట్", "లాగ్ అవుట్", "లాగౌట్", "లాగ్అవుట్"]),
            ],
            trash: WordList(words: ["ట్రాష్"]),
            changes: [
                .defaultApp: WordList(words: ["డిఫాల్ట్", "డిఫాల్ట్‌గా"]),
                .permission: WordList(words: ["అనుమతించు", "అనుమతించండి", "అనుమతి ఇవ్వు", "అనుమతి ఇవ్వండి"] + doing(["అలో"])),
                .install: WordList(words: doing(["ఇన్‌స్టాల్", "ఇన్స్టాల్"])),
            ],
            asksForChange: [
                .defaultApp: WordList(words: ["డిఫాల్ట్", "డిఫాల్ట్‌గా"]),
                .permission: WordList(words: ["అనుమతి", "అనుమతించు", "అనుమతించండి", "అలో"]),
                .install: WordList(words: ["ఇన్‌స్టాల్", "ఇన్స్టాల్", "అప్‌డేట్", "అప్డేట్", "అప్‌గ్రేడ్"]),
            ],
            refuses: WordList(words: ["వద్దు", "అనుమతించవద్దు", "తిరస్కరించు", "తిరస్కరించండి", "ఇప్పుడు కాదు", "తర్వాత"]),
            useApp: UseApp(
                after: ["ఉపయోగించు", "ఉపయోగించండి", "వాడు", "వాడండి"],
                asked: WordList(words: ["ఉపయోగించు", "ఉపయోగించండి", "వాడు", "వాడండి"])
            ),
            dialogRisks: WordList(
                words: [
                    "తొలగించు", "తొలగించండి", "తొలగించాలా", "తొలగించాలనుకుంటున్నారా", "తొలగించబడుతుంది", "తొలగించబడతాయి", "తొలగిస్తే", "తీసివేయాలా",
                    "తీసివేయాలనుకుంటున్నారా", "డిలీట్", "ట్రాష్", "రీసెట్", "శాశ్వతంగా", "రద్దు చేయలేరు", "రద్దు చేయబడదు", "తిరిగి పొందలేరు", "కోల్పోతారు",
                    "పోతాయి", "పంపాలా", "పంపు", "పంపాలనుకుంటున్నారా", "చెల్లించాలా", "చెల్లింపు", "కొనుగోలు", "పోస్ట్", "ప్రచురించాలా", "సమర్పించాలా",
                    "సైన్ అవుట్", "లాగ్ అవుట్", "షట్ డౌన్", "రీస్టార్ట్",
                ]
            ),
            // "ఆర్డర్ రద్దు చేయి" is what such a dialog is about.
            backsOut: WordList(
                exact: [
                    "రద్దు", "రద్దు చేయి", "రద్దు చేయండి", "రద్దు చెయ్యి", "క్యాన్సిల్", "మూసివేయి", "మూసివేయండి", "వెనుకకు", "వెనక్కి", "సేవ్ చేయి",
                    "సేవ్ చేయండి", "సహాయం", "మరింత తెలుసుకోండి",
                ],
                words: ["వద్దు", "కాదు", "తర్వాత"]
            ),
            losesWork: WordList(exact: ["సేవ్ చేయవద్దు", "సేవ్ చెయ్యవద్దు", "సేవ్ చేయకు"]),
            secretFields: WordList(parts: ["పాస్‌వర్డ్", "పాస్వర్డ్", "పాస్‌కోడ్"]),
            chatOrMailApps: WordList(words: ["మెయిల్", "ఈమెయిల్", "మెసేజెస్", "సందేశాలు", "వాట్సాప్"]),
            terminalApps: WordList(words: ["టెర్మినల్"])
        ),
        commands: CommandWords(
            openings: ["దయచేసి", "ప్లీజ్"], endings: ["ప్లీజ్", "please"],
            whole: [
                "scroll down": doing(["కిందకి స్క్రోల్", "కిందికి స్క్రోల్", "కిందకు స్క్రోల్", "scroll down", "kindaki scroll"])
                    + ["కిందకి వెళ్ళు", "కిందికి వెళ్ళు", "కిందకి వెళ్లు", "కిందికి వెళ్లు"],
                "scroll up": doing(["పైకి స్క్రోల్", "scroll up", "paiki scroll"]) + ["పైకి వెళ్ళు", "పైకి వెళ్లు"],
                "scroll down a bit": doing(["కొంచెం కిందకి స్క్రోల్", "కొంచెం కిందికి స్క్రోల్"]),
                "scroll up a bit": doing(["కొంచెం పైకి స్క్రోల్"]),
                "new tab": opening(["కొత్త ట్యాబ్", "ఒక కొత్త ట్యాబ్", "new tab", "kotha tab"]) + ["కొత్త ట్యాబ్"],
                "close tab": closing(["ట్యాబ్", "ఈ ట్యాబ్", "tab", "ee tab"]),
                "next tab": ["తర్వాతి ట్యాబ్", "తర్వాత ట్యాబ్", "తదుపరి ట్యాబ్"],
                "previous tab": ["ముందు ట్యాబ్", "మునుపటి ట్యాబ్"],
                "new window": opening(["కొత్త విండో", "new window"]) + ["కొత్త విండో"],
                "close window": closing(["విండో", "ఈ విండో", "window", "ee window"]),
                "back": ["వెనక్కి వెళ్ళు", "వెనక్కి వెళ్లు", "వెనుకకు వెళ్ళు", "వెనుకకు వెళ్లు", "venakki vellu"],
                "forward": ["ముందుకు వెళ్ళు", "ముందుకు వెళ్లు", "munduku vellu"],
                "reload": doing(["రీలోడ్", "రిఫ్రెష్", "పేజీ రీలోడ్", "పేజీ రిఫ్రెష్", "reload", "refresh"]),
                "zoom in": doing(["జూమ్ ఇన్", "zoom in"]),
                "zoom out": doing(["జూమ్ అవుట్", "zoom out"]),
                "undo": doing(["అన్‌డూ", "అన్డూ", "undo"]),
                "redo": doing(["రీడూ", "redo"]),
                "copy": doing(["కాపీ", "ఇది కాపీ", "copy"]),
                "paste": doing(["పేస్ట్", "ఇక్కడ పేస్ట్", "paste"]),
                "cut": doing(["కట్"]),
                "select all": doing(["అన్నీ సెలెక్ట్", "అంతా సెలెక్ట్"]),
                "save": doing(["సేవ్", "save"]),
            ],
            starts: [:]
        )
    )

    /// "డిలీట్" with every way to say "do": "డిలీట్ చెయ్యి", "డిలీట్ చేయండి".
    private static func doing(_ nouns: [String]) -> [String] {
        nouns.flatMap { noun in
            let isLatin = noun.last.map(\.isASCII) == true
            let verbs = ["చెయ్యి", "చేయి", "చెయ్", "చేయ్", "చేయండి", "చెయ్యండి", "చేయు", "చేయవా", "చేస్తావా", "చేసెయ్"]
            return (verbs + (isLatin ? ["cheyyi", "cheyi", "chey", "cheyyandi", "cheyandi"] : [])).map { noun + " " + $0 }
        }
    }

    private static var closes: [String] {
        ["మూసెయ్యి", "మూసెయ్", "మూసేయి", "మూసేయ్", "మూసేయండి", "మూసివేయి", "మూసివేయండి", "museyi"] + doing(["క్లోజ్", "close"])
    }

    private static func opening(_ things: [String]) -> [String] {
        things.flatMap { thing in
            ["తెరువు", "తెరవండి", "teruvu"].map { thing + " " + $0 } + doing([thing + " ఓపెన్", thing + " open"])
        }
    }

    private static func closing(_ things: [String]) -> [String] {
        things.flatMap { thing in closes.map { thing + " " + $0 } }
    }
}
