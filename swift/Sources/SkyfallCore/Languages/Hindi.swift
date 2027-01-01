extension Language {
    /// The verb comes last and words stand apart. Many verbs are an English
    /// or Hindi noun with "करो" (do): "डिलीट करो". Speech recognizers also write
    /// Hindi in Latin letters: "notes band karo".
    static let hindi = Language(
        code: "hi",
        attachesEndings: false,
        answers: AnswerWords(
            yes: ["हाँ", "हां", "जी", "ठीक", "बिल्कुल", "सही", "haan"],
            no: ["नहीं", "नही", "ना", "मत", "nahi", "nahin"],
            stop: [
                "रुको", "रुकिए", "रुकें", "रुकजाओ", "रोको", "रोकदो", "बस", "बसकरो", "ठहरो", "रद्दकरो", "रद्दकरें", "कैंसलकरो",
                "ruko", "rukjao", "baskaro",
            ]
        ),
        // Each begins with a space, so that it is a word of its own. "बंद करो"
        // is said of apps, windows, tabs and Bluetooth alike: only the whole
        // name of an app is quit.
        apps: AppRequestWords(
            open: [
                " खोलो", " खोल", " खोलिए", " खोलें", " खोलना", " kholo", " khol", " kholiye",
            ] + doing(["ओपन", "लॉन्च", "open", "launch"]).map { " " + $0 },
            quit: doing(["क्विट", "quit"]).map { " " + $0 },
            turnOn: doing(["चालू", "शुरू", "ऑन", "स्टार्ट", "chalu", "shuru"]).map { " " + $0 },
            turnOff: doing(["बंद", "बन्द", "क्लोज", "क्लोज़", "ऑफ", "ऑफ़", "band", "bandh", "close"]).map { " " + $0 },
            endings: [" दो", " दीजिए", " दें", " देना", " do", " dijiye", " प्लीज", " प्लीज़", " please"],
            fillers: ["को", "ज़रा", "जरा", "अभी", "जल्दी", "फिर से", "ko", "zara", "jara", "abhi"],
            particles: ["को", "ko"],
            kinds: ["ऐप", "एप", "ऐप्लिकेशन", "एप्लिकेशन", "ब्राउज़र", "ब्राउजर"],
            nicknames: [
                "सफारी": "safari", "सफ़ारी": "safari", "ब्राउज़र": "safari", "ब्राउजर": "safari", "नोट्स": "notes", "फाइंडर": "finder",
                "फ़ाइंडर": "finder", "मेल": "mail", "ईमेल": "mail", "कैलेंडर": "calendar", "कैलकुलेटर": "calculator", "मैसेज": "messages",
                "मैसेजेस": "messages", "संदेश": "messages", "फोटोज": "photos", "फ़ोटोज़": "photos", "म्यूजिक": "music", "म्यूज़िक": "music",
                "मैप्स": "maps", "रिमाइंडर": "reminders", "रिमाइंडर्स": "reminders", "फेसटाइम": "facetime", "फ़ेसटाइम": "facetime",
                "सेटिंग्स": "system settings", "सेटिंग": "system settings", "सिस्टम सेटिंग्स": "system settings", "ऐप स्टोर": "app store",
                "टर्मिनल": "terminal", "क्रोम": "google chrome", "गूगल क्रोम": "google chrome", "फायरफॉक्स": "firefox",
                "व्हाट्सएप": "whatsapp", "व्हाट्सऐप": "whatsapp", "वॉट्सऐप": "whatsapp", "टेलीग्राम": "telegram", "स्लैक": "slack",
                "ज़ूम": "zoom.us", "जूम": "zoom.us", "स्पॉटिफाई": "spotify", "एक्सेल": "microsoft excel", "वर्ड": "microsoft word",
            ]
        ),
        clicks: ClickWords(
            after: doing(["पर क्लिक", "क्लिक", "पर टैप", "टैप", "par click", "pe click"]) + ["को दबाओ", "को दबाएं", "को दबाएँ", "दबाओ", "दबाएं", "दबाएँ"],
            kinds: ["बटन", "लिंक", "टैब"]
        ),
        safety: SafetyWords(
            acts: [
                // "हटाए गए" and "भेजे गए" are folders.
                .delete: WordList(words: [
                    "हटाओ", "हटाएँ", "हटाएं", "हटाइए", "हटाना", "हटा दो", "हटा दें", "हटा दीजिए", "मिटाओ", "मिटाएँ", "मिटाएं", "मिटाना",
                    "मिटा दो", "मिटा दें", "ट्रैश में डालें", "ट्रैश में डालो", "hatao", "hata do", "mitao", "mita do",
                ] + doing(["डिलीट", "डिलिट", "रिमूव", "ट्रैश खाली", "रद्दी खाली", "ओवरराइट", "trash khali"])),
                .uninstall: WordList(words: doing(["अनइंस्टॉल", "अनइंस्टाल"])),
                .reset: WordList(words: doing(["रीसेट", "फ़ॉर्मैट", "फॉर्मेट", "फ़ॉर्मेट"])),
                .send: WordList(words: ["भेजो", "भेजें", "भेजिए", "भेजना", "भेज दो", "भेज दें", "भेज दीजिए", "bhejo", "bhej do"]
                    + doing(["सेंड", "फ़ॉरवर्ड", "फॉरवर्ड"])),
                .publish: WordList(words: doing(["पोस्ट", "सबमिट", "जमा", "प्रकाशित", "पब्लिश"])),
                .pay: WordList(
                    exact: ["भुगतान"],
                    words: ["खरीदो", "खरीदें", "ख़रीदें", "खरीदिए", "खरीद लो", "पैसे भेजो", "kharido", "kharid lo"]
                        + doing(["भुगतान", "पेमेंट", "पे", "ऑर्डर", "ट्रांसफर", "ट्रांसफ़र", "चेकआउट"])
                ),
                .agree: WordList(words: ["सदस्यता रद्द"] + doing(["पुष्टि", "कन्फर्म", "कन्फ़र्म"])),
                .quit: WordList(words: doing(["क्विट", "शट डाउन", "रीस्टार्ट"])),
                .signOut: WordList(words: doing(["साइन आउट", "लॉग आउट", "लॉगआउट", "लॉग ऑफ"]) + ["साइन आउट", "लॉग आउट", "लॉगआउट"]),
            ],
            trash: WordList(words: ["ट्रैश", "रद्दी"]),
            changes: [
                .defaultApp: WordList(words: ["डिफ़ॉल्ट", "डिफॉल्ट"]),
                .permission: WordList(words: ["अनुमति दें", "अनुमति दो", "इजाज़त दें", "मंज़ूरी दें"] + doing(["अलाउ", "स्वीकार"])),
                .install: WordList(words: doing(["इंस्टॉल", "इंस्टाल"])),
            ],
            asksForChange: [
                .defaultApp: WordList(words: ["डिफ़ॉल्ट", "डिफॉल्ट"]),
                .permission: WordList(words: ["अनुमति", "इजाज़त", "इजाजत", "मंज़ूरी", "अलाउ", "स्वीकार"]),
                .install: WordList(words: ["इंस्टॉल", "इंस्टाल", "अपडेट", "अपग्रेड"]),
            ],
            refuses: WordList(words: ["न दें", "ना दें", "नहीं", "मत", "अस्वीकार", "अभी नहीं", "बाद में"]),
            useApp: UseApp(
                after: ["का उपयोग करें", "का इस्तेमाल करें", "उपयोग करें", "इस्तेमाल करें"],
                asked: WordList(words: ["उपयोग", "इस्तेमाल", "यूज़", "यूज"])
            ),
            dialogRisks: WordList(
                words: [
                    "मिट", "रद्दी", "ट्रैश", "डिलीट", "डिलिट", "रिमूव", "अनइंस्टॉल", "रीसेट", "बदल दिया", "हमेशा के लिए", "स्थायी रूप से",
                    "पूर्ववत नहीं", "वापस नहीं", "खो", "भेज", "भेजना", "भेजें", "भुगतान", "पेमेंट", "खरीद", "खरीदना", "ट्रांसफ़र", "ट्रांसफर",
                    "प्रकाशित", "पोस्ट", "सबमिट", "साइन आउट", "लॉग आउट", "शट डाउन", "रीस्टार्ट", "हटा", "हटाना", "हटाएँ", "हटाएं", "हटाने",
                    "हटाया", "हटाई", "हटाए", "मिटाना", "मिटाएँ", "मिटाएं", "मिटाने", "मिटाया", "मिटाई", "मिटा",
                ]
            ),
            // "ऑर्डर रद्द करें" is what such a dialog is about.
            backsOut: WordList(
                exact: ["रद्द करें", "रद्द करो", "कैंसल", "कैंसिल", "बंद करें", "वापस", "वापस जाएँ", "वापस जाएं", "सहेजें", "सेव करें", "मदद", "सहायता", "और जानें"],
                words: ["नहीं", "न हटाएँ", "न हटाएं", "रहने दें", "बाद में"]
            ),
            losesWork: WordList(exact: ["न सहेजें", "सहेजें नहीं", "सेव न करें", "सेव नहीं करें"]),
            secretFields: WordList(words: ["पासवर्ड", "पासकोड", "कूटशब्द"]),
            chatOrMailApps: WordList(words: ["मेल", "ईमेल", "संदेश", "मैसेज", "मैसेजेस", "व्हाट्सएप", "व्हाट्सऐप"]),
            terminalApps: WordList(words: ["टर्मिनल"])
        ),
        commands: CommandWords(
            openings: ["कृपया", "प्लीज", "प्लीज़"], endings: ["प्लीज", "प्लीज़", "please"],
            whole: [
                "scroll down": doing(["नीचे स्क्रॉल", "स्क्रॉल नीचे", "scroll down", "neeche scroll", "niche scroll"]) + ["नीचे जाओ", "नीचे जाएं", "नीचे जाएँ"],
                "scroll up": doing(["ऊपर स्क्रॉल", "स्क्रॉल ऊपर", "scroll up", "upar scroll"]) + ["ऊपर जाओ", "ऊपर जाएं", "ऊपर जाएँ"],
                "scroll down a bit": doing(["थोड़ा नीचे", "थोड़ा नीचे स्क्रॉल"]),
                "scroll up a bit": doing(["थोड़ा ऊपर", "थोड़ा ऊपर स्क्रॉल"]),
                "new tab": opening(["नया टैब", "नई टैब", "एक नया टैब", "new tab", "naya tab"]) + ["नया टैब", "नई टैब"],
                "close tab": closing(["टैब", "यह टैब", "ये टैब", "tab", "yeh tab"]),
                "next tab": ["अगला टैब", "अगली टैब", "अगले टैब पर जाओ"],
                "previous tab": ["पिछला टैब", "पिछली टैब", "पिछले टैब पर जाओ"],
                "new window": opening(["नई विंडो", "नया विंडो", "new window"]) + ["नई विंडो"],
                "close window": closing(["विंडो", "यह विंडो", "ये विंडो", "window", "yeh window"]),
                "back": ["वापस जाओ", "वापस जाएं", "वापस जाएँ", "पीछे जाओ", "पिछला पेज", "wapas jao", "peeche jao"],
                "forward": ["आगे जाओ", "आगे जाएं", "आगे जाएँ", "अगला पेज", "aage jao"],
                "reload": doing(["रीलोड", "रिफ्रेश", "रिफ़्रेश", "पेज रीलोड", "पेज रिफ्रेश", "reload", "refresh"]),
                "zoom in": doing(["ज़ूम इन", "जूम इन", "zoom in"]),
                "zoom out": doing(["ज़ूम आउट", "जूम आउट", "zoom out"]),
                "undo": doing(["अनडू", "undo"]),
                "redo": doing(["रीडू", "redo"]),
                "copy": doing(["कॉपी", "इसे कॉपी", "copy"]),
                "paste": doing(["पेस्ट", "यहाँ पेस्ट", "यहां पेस्ट", "paste"]),
                "cut": doing(["कट", "इसे कट"]),
                "select all": doing(["सब सेलेक्ट", "सब कुछ सेलेक्ट", "सब चुनो", "sab select"]),
                "save": doing(["सेव", "इसे सेव", "save"]),
            ],
            starts: [:]
        )
    )

    /// "डिलीट" with every way to say "do": "डिलीट करो", "डिलीट कर दो".
    private static func doing(_ nouns: [String]) -> [String] {
        nouns.flatMap { noun in
            let isLatin = noun.last.map(\.isASCII) == true
            let verbs = isLatin
                ? ["karo", "kar", "kar do", "kardo", "karna", "करो", "कर", "कर दो", "करें"]
                : ["करो", "कर", "कर दो", "कर दें", "कर दीजिए", "करें", "करिए", "कीजिए", "करना"]
            return verbs.map { noun + " " + $0 }
        }
    }

    private static func opening(_ things: [String]) -> [String] {
        things.flatMap { thing in ["खोलो", "खोलें", "खोल दो", "kholo", "khol do"].map { thing + " " + $0 } + doing([thing + " ओपन", thing + " open"]) }
    }

    private static func closing(_ things: [String]) -> [String] {
        things.flatMap { doing([$0 + " बंद", $0 + " क्लोज", $0 + " band", $0 + " close"]) }
    }
}
