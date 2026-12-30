import Foundation
import Testing
@testable import SkyfallCore

@Suite struct CorrectionsTests {
    @Test("Only what the speaker settled on is left", arguments: [
        ("Open Safari, actually open Notes.", "open Notes."),
        ("open safari no open calculator", "open calculator"),
        ("click save no wait click share", "click share"),
        ("Click Share, actually click New Note", "click New Note"),
        ("Click Share, no wait, New Note", "Click New Note"),
        ("Click New Note, sorry, Share", "Click Share"),
        ("Switch to Mail, no, Notes", "Switch to Notes"),
        ("Scroll down, actually scroll up", "scroll up"),
        ("Turn Wi-Fi on, no, off", "Turn Wi-Fi off"),
        ("Open Mail, no, make that Notes", "Open Notes"),
        ("Open Mail, no, Notes, actually Calendar", "Open Calendar"),
        ("Open Mail and click Reply, no, Forward", "Open Mail and click Forward"),
        ("Open Mail, I meant Notes instead", "Open Notes"),
        ("Actually, open Notes", "open Notes"),
        ("Open Safari, actually never mind", "never mind"),
    ])
    func corrected(spoken: String, wanted: String) {
        #expect(withoutCorrectedPart(spoken) == wanted)
    }

    @Test("Ordinary words that look like a correction stay", arguments: [
        "Click No",
        "Click No, thanks",
        "Type hello, actually type goodbye",
        "Reply saying sorry, I can't make it",
        "Tell Sam no, wait for me",
        "Write I mean it",
        "Show windows with no tabs",
        "What does it actually cost?",
        "Search for no country for old men",
        "Create a note called wait, no",
        "Open the page that says no results",
        "Open Safari",
        "no",
        "No.",
        "Wait",
        "",
    ])
    func untouched(spoken: String) {
        #expect(withoutCorrectedPart(spoken) == spoken)
    }

    @Test("What follows an opening no", arguments: [
        ("No, click Print instead", "click Print"),
        ("no click print", "click print"),
        ("No wait, open Notes", "open Notes"),
        ("Actually open Notes", "open Notes"),
        ("No", nil),
        ("No thanks", nil),
        ("Open Notes", nil),
    ] as [(String, String?)])
    func leading(spoken: String, rest: String?) {
        #expect(leadingCorrection(spoken) == rest)
    }

    @Test("A sentence that breaks off at the correction is not finished")
    func unfinished() {
        #expect(endsInCorrection("Open Safari, actually"))
        #expect(endsInCorrection("Open Safari no wait"))
        #expect(!endsInCorrection("Click No"))
        #expect(!endsInCorrection("What does it cost, actually"))
        #expect(!endsInCorrection("Type I'm sorry"))
        #expect(!endsInCorrection("no"))
    }
}

@Suite struct ScreenTextTests {
    private func line(_ text: String, x: Double = 0.1, y: Double = 0.1) -> ScreenLine {
        ScreenLine(text: text, frame: CGRect(x: x, y: y, width: 0.1, height: 0.02))
    }

    @Test("Only a single line that says exactly the target counts")
    func exactAndUnique() {
        let lines = [line("Export"), line("Export as PDF", y: 0.3), line("Cancel", y: 0.5), line("Cancel", y: 0.7)]
        #expect(lineSaying("export", in: lines)?.text == "Export")
        #expect(lineSaying("PDF", in: lines) == nil)
        #expect(lineSaying("cancel", in: lines) == nil)
        #expect(lineSaying("", in: lines) == nil)
    }

    private func pick(_ index: Int?, p: Double = 0.99, sure: Double = 0.95, from lines: [ScreenLine]) throws -> String? {
        let model = RouteTestModel()
        model.decideResult = ModelDecision(index: index, p: p)
        model.verifyAnswer = VerifyResult(text: "", pYes: sure, firstTokenMs: 0, totalMs: 0)
        return try pickedLine("click the button to remove it", in: lines, model: model, threshold: 0.9)?.text
    }

    @Test("The model picks a line it is sure of, and never one of two that read the same")
    func picked() throws {
        let lines = [line("Export"), line("Delete Sheet", y: 0.3), line("Cancel", y: 0.5), line("Cancel", y: 0.7)]
        #expect(try pick(1, from: lines) == "Delete Sheet")
        #expect(try pick(nil, from: lines) == nil)
        #expect(try pick(1, p: 0.8, from: lines) == nil)
        #expect(try pick(1, sure: 0.4, from: lines) == nil)
        #expect(try pick(2, from: lines) == nil)
        #expect(try pick(0, from: []) == nil)
        // A sentence and a single letter are not offered at all.
        #expect(try pick(0, from: [line("x"), line(String(repeating: "word ", count: 20))]) == nil)
    }

    @Test("A line read from the front window is placed on the whole screen")
    func placedOnTheScreen() {
        let line = placed(ScreenLine(text: "Save", frame: CGRect(x: 0.5, y: 0.5, width: 0.2, height: 0.1)),
            in: CGRect(x: 0.25, y: 0.5, width: 0.5, height: 0.25))
        #expect(line.text == "Save")
        #expect(abs(line.frame.midX - 0.55) < 1e-9 && abs(line.frame.midY - 0.6375) < 1e-9)
    }

    @Test("The screen is looked at for clicks, and for nothing else")
    func whenToLook() {
        func looks(_ task: String, _ route: Route) -> Bool {
            looksAtScreen(ActArgs(
                task: task, treeFile: nil, image: URL(fileURLWithPath: "/screen.png"), threshold: 0.9, noVision: false,
                shortlist: nil, model: URL(fileURLWithPath: "/model"), litertLib: nil, dispatchDir: nil
            ), route: route)
        }
        #expect(looks("click Reject all", .decline))
        #expect(looks("kliknij Odrzuć", .decline))
        #expect(looks("reject all", .click))
        #expect(!looks("translate this page", .decline))
        #expect(!looks("clickbait articles", .decline))
    }

    @Test("What is to be clicked, in every language", arguments: [
        ("Click on the Save button", "save"), ("tap Reject all.", "reject all"),
        ("kliknij przycisk Zapisz", "zapisz"), ("Kliknij w Ustawienia", "ustawienia"),
        ("haz clic en el botón Guardar", "guardar"), ("pincha en Ajustes", "ajustes"),
        ("clique sur Enregistrer", "enregistrer"), ("cliquez sur le bouton Annuler", "annuler"),
        ("Klick auf Sichern", "sichern"), ("klicke bitte auf den Button Weiter.", "weiter"), ("tippe auf Senden", "senden"),
        ("auf Sichern klicken", "sichern"), ("Kannst du den Link Hilfe anklicken?", "hilfe"), ("klick auf Alle ablehnen bitte", "alle ablehnen"),
        ("저장 버튼을 눌러줘", "저장"), ("설정 클릭해 주세요", "설정"),
        ("请点击保存按钮", "保存"), ("點一下設定", "設定"),
    ])
    func clickTargets(_ request: String, _ target: String) {
        #expect(Language.clickTarget(request) == target)
    }

    @Test("Other requests ask for no click", arguments: [
        "press 7", "open Safari", "click", "kliknij", "naciśnij spację", "abre Notas", "klicken", "tippe Hallo", "drück die Leertaste", "눌러줘", "打开备忘录", "what does click mean",
    ])
    func noClick(_ request: String) {
        #expect(Language.clickTarget(request) == nil)
    }

    /// The decision made without the model, on a page with these buttons.
    private func ruleDecision(_ request: String, buttons: [String]) -> Decision? {
        let elements = buttons.enumerated().map { index, label in
            Element(id: "e\(index)", role: "AXButton", label: label, x: 0, y: Double(index) * 40, width: 80, height: 30, enabled: true)
        }
        var timings = Timings()
        return cascadeRules(
            ActArgs(
                task: request, treeFile: nil, image: nil, threshold: 0.9, noVision: true, shortlist: nil,
                model: URL(fileURLWithPath: "/usr/bin/true"), litertLib: nil, dispatchDir: nil
            ),
            elements: elements, frontApp: nil, timings: &timings, totalStarted: .now()
        )
    }

    // Picked by the model instead, the app looked for a next step and typed the request.
    @Test("A click on the one button with that name needs no model", arguments: [
        ("Click on the Save button", "Save"), ("Klick auf Sichern", "Sichern"), ("auf Sichern klicken", "Sichern"),
        ("clique sur Enregistrer", "Enregistrer"), ("haz clic en Guardar", "Guardar"), ("kliknij przycisk Zapisz", "Zapisz"),
    ])
    func clickByRule(_ request: String, _ button: String) {
        let decision = ruleDecision(request, buttons: ["Other", button])
        #expect(decision?.stage == .rule)
        #expect(decision?.element?.label == button)
        #expect(decision?.actions.count == 1)
        #expect(decision?.needsConfirmation == false)
        #expect(ruleDecision(request, buttons: [button, button])?.element == nil)
        #expect(ruleDecision(request, buttons: ["Other"])?.element == nil)
    }

    @Test("A risky button still asks", arguments: ["Bestellung aufgeben", "Zahlung abschließen", "Datei löschen"])
    func riskyClickByRule(_ button: String) {
        let decision = ruleDecision("Klick auf \(button)", buttons: ["Weiter", button])
        #expect(decision?.element?.label == button)
        #expect(decision?.needsConfirmation == true)
    }

    @Test("Slow work is given up on, and nothing new starts until it ends")
    func impatient() {
        let runner = ImpatientRunner()
        #expect(runner.run(limitMs: 1000) { 1 } == 1)
        let gate = DispatchSemaphore(value: 0)
        let ended = DispatchSemaphore(value: 0)
        #expect(runner.run(limitMs: 20) { () -> Int in gate.wait(); ended.signal(); return 2 } == nil)
        #expect(runner.run(limitMs: 1000) { 3 } == nil)
        gate.signal()
        ended.wait()
        Thread.sleep(forTimeInterval: 0.05)
        #expect(runner.run(limitMs: 1000) { 4 } == 4)
    }

    @Test("A line outside the front window does not count")
    func onlyInTheArea() {
        let lines = [line("Export", x: 0.8)]
        #expect(lineSaying("export", in: lines, area: CGRect(x: 0, y: 0, width: 0.5, height: 1)) == nil)
        #expect(lineSaying("export", in: lines, area: CGRect(x: 0.5, y: 0, width: 0.5, height: 1)) != nil)
    }

    @Test("A unique line with a leading 1-char OCR icon artifact still matches")
    func iconPrefixedLine() {
        let lines = [line("发消息", y: 0.1), line("品工作台", y: 0.3), line("P 微盘", y: 0.5)]
        #expect(lineSaying("工作台", in: lines)?.text == "品工作台")
        #expect(lineSaying("微盘", in: lines)?.text == "P 微盘")
        #expect(lineSaying("消息", in: lines) == nil)
        #expect(lineSaying("工作", in: lines) == nil)
    }

    @Test("A first character that changes the meaning is no icon", arguments: [
        ("保存更改", "不保存更改"), ("发送邮件", "已发送邮件"), ("保存更改", "不 保存更改"), ("messages", "2 messages"),
    ])
    func firstCharacterWithMeaning(wanted: String, text: String) {
        #expect(lineSaying(wanted, in: [line(text, y: 0.1)]) == nil)
    }

    @Test("Unspaced CJK task ranks matching CJK labels above unrelated ones")
    func cjkLabelRanking() {
        #expect(labelScore("品 工作台", taskWords: Set(words("点击工作台"))) > 0)
        #expect(labelScore("消息", taskWords: Set(words("点击工作台"))) == 0)
    }
}
