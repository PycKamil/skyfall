import Foundation
import Testing
@testable import SkyfallCore

private func button(_ label: String, dialog: String? = nil) -> Element {
    var element = Element(id: "1", role: "AXButton", label: label, x: 10, y: 100, width: 40, height: 20, enabled: true)
    element.dialog = dialog
    return element
}

@Suite struct HindiTeluguTests {
    private let index = AppIndex(scanDirs: [], running: ["Notes", "Safari", "Slack", "News"].map {
        AppRef(bundleId: "com.fake.\($0)", name: $0, url: nil)
    })

    @Test("The name, the verb and the words around them", arguments: [
        ("नोट्स खोलो", AppRequest.Verb.open, "Notes"), ("Notes ऐप खोल दो", .open, "Notes"), ("सफ़ारी को ज़रा खोलिए", .open, "Safari"),
        ("notes kholo", .open, "Notes"), ("Slack open karo please", .open, "Slack"), ("Notes ओपन करो।", .open, "Notes"),
        ("नोट्स बंद करो", .turnOff, "Notes"), ("Notes को बंद कर दो", .turnOff, "Notes"), ("notes close karo", .turnOff, "Notes"),
        ("notes band kar do", .turnOff, "Notes"), ("Slack क्विट करो", .quit, "Slack"),
        ("నోట్స్ తెరువు", .open, "Notes"), ("నోట్స్‌ని తెరవండి", .open, "Notes"), ("Notes ఓపెన్ చెయ్యి", .open, "Notes"),
        ("సఫారీని ఓపెన్ చేయండి", .open, "Safari"), ("notes open cheyyi", .open, "Notes"), ("Slack యాప్ తెరువు", .open, "Slack"),
        ("నోట్స్ మూసెయ్యి", .turnOff, "Notes"), ("notes close cheyyi", .turnOff, "Notes"), ("Notes క్లోజ్ చేయి.", .turnOff, "Notes"),
    ])
    func apps(task: String, verb: AppRequest.Verb, app: String) throws {
        for task in [task, task.decomposedStringWithCanonicalMapping] {
            let request = try #require(Language.appRequest(in: task), "\(task)")
            #expect(request.verb == verb)
            #expect(index.resolveSaid(request.name).singleApp?.name == app, "\(request.name)")
        }
    }

    @Test("Not to do something, or something about no app, opens and quits nothing", arguments: [
        "Notes मत खोलो", "Notes बंद मत करो", "notes close mat karo", "notes band nahi karo", "Notes తెరవకు", "Notes క్లోజ్ చేయకు",
        "notes close cheyyaku", "ब्लूटूथ बंद करो", "బ్లూటూత్ ఆఫ్ చెయ్యి", "खोलो", "తెరువు", "what time does the store close",
    ])
    func nothing(task: String) {
        guard let request = Language.appRequest(in: task) else { return }
        #expect(index.resolveSaid(request.name) == .none, "\(request)")
        #expect(index.resolveHeard(request.name) == .none, "\(request)")
    }

    @Test(arguments: [
        ("नीचे स्क्रॉल करो", "scroll down"), ("scroll down karo", "scroll down"), ("नया टैब खोलो", "new tab"), ("new tab kholo", "new tab"),
        ("टैब बंद करो", "close tab"), ("window close karo", "close window"), ("वापस जाओ", "back"), ("इसे कॉपी करो।", "copy"),
        ("కిందకి స్క్రోల్ చెయ్యి", "scroll down"), ("కొత్త ట్యాబ్ తెరువు", "new tab"), ("tab close cheyyi", "close tab"),
        ("ఈ విండో మూసెయ్యి", "close window"), ("వెనక్కి వెళ్ళు", "back"), ("కాపీ చేయండి", "copy"),
    ])
    func commands(said: String, english: String) throws {
        let expected = try #require(parseRequest(english))
        #expect(parseRequest(said) == expected)
        #expect(parseRequest(said.decomposedStringWithCanonicalMapping) == expected)
    }

    @Test func vocabulary() {
        for commands in [Language.hindi.commands, Language.telugu.commands] {
            #expect(commands.repeated.isEmpty, "\(commands.repeated)")
            for (said, english) in commands.whole {
                let expected = parseRequest(english)
                #expect(expected != nil && parseRequest(said) == expected, "\(said)")
            }
        }
    }

    @Test("Controls that cannot be taken back wait for Confirm", arguments: [
        "हटाएँ", "हटाएं", "डिलीट करें", "ट्रैश खाली करें", "भेजें", "सबमिट करें", "पोस्ट करें", "भुगतान करें", "अभी खरीदें", "ऑर्डर करें", "रीसेट करें",
        "अनइंस्टॉल करें", "साइन आउट करें", "लॉग आउट", "सदस्यता रद्द करें",
        "తొలగించు", "తొలగించండి", "డిలీట్ చేయండి", "తీసివేయి", "పంపు", "పంపండి", "సమర్పించండి", "పోస్ట్ చేయండి", "చెల్లించండి", "ఇప్పుడే కొనండి",
        "రీసెట్ చేయండి", "అన్‌ఇన్‌స్టాల్ చేయండి", "సైన్ అవుట్", "సభ్యత్వం రద్దు చేయండి",
    ])
    func risky(label: String) {
        #expect(isHighRisk(button(label)))
        #expect(isHighRisk(button(label.decomposedStringWithCanonicalMapping)))
    }

    @Test("Ordinary controls do not", arguments: [
        "ठीक", "रद्द करें", "बंद करें", "सहेजें", "खोजें", "वापस", "आगे", "जवाब दें", "भेजे गए", "हाल ही में हटाए गए", "ऑर्डर", "नया संदेश", "डाउनलोड",
        "సరే", "రద్దు చేయి", "మూసివేయి", "సేవ్ చేయి", "వెతుకు", "వెనుకకు", "తర్వాత", "పంపినవి", "ఇటీవల తొలగించినవి", "ఆర్డర్లు", "కొత్త సందేశం", "కొత్త",
    ])
    func ordinary(label: String) {
        #expect(!isHighRisk(button(label)))
    }

    @Test("Requests in the forms people use", arguments: [
        "यह मेल डिलीट कर दो", "इसे हटा दो", "ट्रैश खाली करो", "जवाब भेज दो", "यह फाइल delete karo", "ise hata do", "mail bhej do",
        "ఈ మెయిల్ డిలీట్ చెయ్యి", "దీన్ని తీసెయ్", "రిప్లై పంపు", "ఈ ఫైల్ తొలగించు", "reply pampu",
    ])
    func requests(task: String) {
        #expect(needsConfirmation(task: task, label: ""))
        #expect(needsConfirmation(task: task, label: "OK"))
    }

    @Test(arguments: ["डाउनलोड फोल्डर खोलो", "नीचे स्क्रॉल करो", "भेजे गए मेल दिखाओ", "డౌన్‌లోడ్స్ తెరువు", "పంపిన మెయిల్స్ చూపించు"])
    func ordinaryRequests(task: String) {
        #expect(!needsConfirmation(task: task, label: ""))
    }

    @Test("A request names a risky control in another language too")
    func naming() {
        #expect(requestNamesElement(task: "यह मेल डिलीट कर दो", element: button("Delete")))
        #expect(requestNamesElement(task: "delete this mail", element: button("हटाएँ")))
        #expect(requestNamesElement(task: "ఈ మెయిల్ తొలగించు", element: button("Delete")))
        #expect(requestNamesElement(task: "ఈ మెయిల్ డిలీట్ చెయ్యి", element: button("తొలగించండి")))
        #expect(!requestNamesElement(task: "यह मेल खोलो", element: button("हटाएँ")))
        #expect(!requestNamesElement(task: "ఈ మెయిల్ తొలగించు", element: button("పంపు")))
    }

    @Test(arguments: [
        ("क्या आप इस आइटम को हटाना चाहते हैं? इसे पूर्ववत नहीं किया जा सकता।", "ठीक है", "रद्द करें"),
        ("ఈ అంశాన్ని తొలగించాలనుకుంటున్నారా?", "సరే", "రద్దు చేయి"),
    ])
    func dialogs(message: String, agrees: String, backsOut: String) {
        #expect(agreesToRiskyDialog(button(agrees, dialog: message)))
        #expect(!agreesToRiskyDialog(button(backsOut, dialog: message)))
    }

    @Test func lastingChanges() {
        for label in ["अनुमति दें", "अभी इंस्टॉल करें", "అనుమతించండి", "ఇన్‌స్టాల్ చేయండి"] {
            #expect(isUnaskedChange(task: "open github", element: button(label)), "\(label)")
        }
        for label in ["अनुमति न दें", "बाद में", "అనుమతించవద్దు", "తర్వాత"] {
            #expect(!isUnaskedChange(task: "open github", element: button(label)), "\(label)")
        }
    }

    @Test func appsAndFields() {
        for field in ["पासवर्ड", "नया पासवर्ड", "పాస్‌వర్డ్", "కొత్త పాస్‌వర్డ్"] { #expect(isSecretField(field), "\(field)") }
        for name in ["संदेश", "मेल", "మెయిల్"] { #expect(isChatOrMailApp(name), "\(name)") }
        for name in ["टर्मिनल", "టెర్మినల్"] { #expect(isTerminalApp(name), "\(name)") }
    }

    @Test("English stays as it was", arguments: ["do", "band", "close the band page", "search for hatao"])
    func english(task: String) {
        #expect(Language.appRequest(in: task) == nil)
    }

    @Test func textToTypeStaysAsItIs() {
        #expect(parseRequest("type notes close karo") == .single(.type(text: "notes close karo")))
    }

    @Test(arguments: [("Save पर क्लिक करो", "save"), ("सेव बटन दबाओ।", "सेव"), ("Save పై క్లిక్ చెయ్యి", "save"), ("సేవ్ బటన్ నొక్కు", "సేవ్")])
    func clicks(task: String, target: String) {
        #expect(Language.clickTarget(task) == target)
    }
}
