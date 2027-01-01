import Foundation
import Testing
@testable import SkyfallCore

private func item(
    _ label: String, _ role: String = "AXButton", x: Double = 0, y: Double = 0, width: Double = 100
) -> Element {
    Element(id: "", role: role, label: label, x: x, y: y, width: width, height: 26, enabled: true)
}

/// Answers "none" to every pick and `reply` to every question.
final class SilentModel: Model, @unchecked Sendable {
    var reply = "none"
    private(set) var generations = 0
    var pick: String?
    var name: String { "silent" }
    var loadMs: Double { 0 }
    func ensureReady() throws -> Double { 0 }
    func prepare(_ elements: [ModelElement]) throws -> Double { 0 }
    func decide(_ elements: [ModelElement], task: String, shortlist: Int?) throws -> ModelDecision {
        ModelDecision(index: elements.firstIndex { $0.label == pick }, p: 0.8)
    }
    func ground(image: URL, target: String) throws -> GroundPoint { GroundPoint(y: 0, x: 0) }
    func generate(_ prompt: String, maxTokens: Int) throws -> String {
        generations += 1
        return reply
    }
}

@Suite struct FieldTextTests {
    @Test("A request that names the field gives its text and the field")
    func namedFields() {
        #expect(namedFieldText("Type 12 Oak Road in the street field") == FieldText(text: "12 Oak Road", field: "street"))
        #expect(namedFieldText("Berlin in the city field") == FieldText(text: "Berlin", field: "city"))
        #expect(namedFieldText("fill in the first name field with Marta") == FieldText(text: "Marta", field: "first name"))
        #expect(namedFieldText("write \"now, then\" into the title box") == FieldText(text: "now, then", field: "title"))
        #expect(namedFieldText("type hello") == nil)
        #expect(namedFieldText("write a note about the garden in spring") == nil)
        #expect(namedFieldText("click the search field") == nil)
        #expect(namedFieldText("put the cursor in the address box") == nil)
    }

    @Test("Recipient and subject come from the words around them")
    func mail() {
        #expect(mailFieldTexts("Write a new email to Dana with the subject Lunch")
            == [FieldText(text: "Dana", field: "to"), FieldText(text: "Lunch", field: "subject")])
        #expect(mailFieldTexts("Forward the shipping confirmation to Sam") == [FieldText(text: "Sam", field: "to")])
        #expect(mailFieldTexts("Reply to the invoice email").isEmpty)
        #expect(mailFieldTexts("Add call mom to my reminders").isEmpty)
    }

    @Test("Text with a connector stays whole when its field follows")
    func connector() {
        #expect(fieldAwareParts("Type salt and pepper in the title field and click Save", payload: nil)
            == ["Type salt and pepper in the title field", "click Save"])
        #expect(fieldAwareParts("Type Oak Road in the street field and Berlin in the city field", payload: nil).count == 2)
    }

    @Test("The word field does not name one, and look-alikes are not guessed")
    func finding() {
        let bar = item("smart search field", "AXTextField"), city = item("City", "AXTextField")
        #expect(fieldNamed("city", in: [bar, city])?.label == "City")
        #expect(fieldNamed("country", in: [bar, city]) == nil)
        #expect(fieldNamed("name", in: [item("First name", "AXTextField"), item("Last name", "AXTextField")]) == nil)
        #expect(fieldTarget([bar, city], task: "enter Berlin in the city field")?.label == "City")
        #expect(fieldTarget([bar, city], task: "type hello")?.label == "City")
        #expect(fieldTarget([bar, city], task: "focus the smart search field")?.label == "smart search field")
    }

    @Test("A channel called search and the message search box are distinct")
    func messageSearch() {
        let search = item("Message search", "AXTextField")
        let channel = item("Message #search", "AXTextField")
        #expect(TypingDestination.message.target(in: [search]) == nil)
        #expect(TypingDestination.text.target(in: [search])?.label == search.label)
        #expect(TypingDestination.message.target(in: [search, channel])?.label == channel.label)
        #expect(TypingDestination.search.target(in: [channel, search])?.label == search.label)
        #expect(TypingDestination.search.target(in: [item("Search", "AXTextArea")]) != nil)
    }

    @Test("The native search subrole works without an English label and outranks a misleading label")
    func nativeSearch() throws {
        var native = item("Filter", "AXTextField")
        native.subrole = "AXSearchField"
        let editor = item("Search for the invoice", "AXTextArea")
        #expect(TypingDestination.search.target(in: [editor, native])?.label == "Filter")
        #expect(TypingDestination.text.target(in: [native, editor])?.label == editor.label)
        let other = item("Search sites", "AXComboBox")
        #expect(fieldNamed("search", in: [native, other]) == nil)
        let chosen = try #require(TypingDestination.search.target(in: [native]))
        #expect(!TypingDestination.stillMatches(chosen, in: [native, other]))
        native.subrole = "AXSecureTextField"
        #expect(TypingDestination.text.target(in: [native]) == nil)
        #expect(!TypingDestination.stillMatches(chosen, in: [native]))
    }

    @Test("A missing or disabled field cannot be replaced by a partial match", arguments: [
        ("Shipping City", "Billing City"), ("First Name", "Last Name"),
        ("Mobile Phone", "Office Phone"), ("Postal Code", "Product Code"),
    ])
    func qualifiedField(wanted: String, other: String) throws {
        let goal = "Type One in the title field and type Cedar in the \(wanted.lowercased()) field"
        let fields = [item("Title", "AXTextField"), item(other, "AXTextField")]
        func step(_ elements: [Element]) throws -> NextStep {
            try planNextStep(
                goal: goal, done: ["type \"One\" into Title"], elements: elements, appName: "Safari", model: SilentModel()
            ).step
        }
        guard case .ask = try step(fields) else { Issue.record("missing \(wanted)"); return }
        var target = item(wanted, "AXTextField")
        target.enabled = false
        guard case .ask = try step(fields + [target]) else { Issue.record("disabled \(wanted)"); return }
        target.enabled = true
        guard case .type("Cedar", let field) = try step(fields + [target]) else { Issue.record("no typing"); return }
        #expect(field?.label == wanted)
    }

    @Test("A label shorter than the name said still answers to it", arguments: [
        ("email address", "Email"), ("phone number", "Phone"), ("zip code", "ZIP"), ("youtube search", "Search"),
    ])
    func shorterLabel(said: String, label: String) {
        #expect(fieldNamed(said, in: [item(label, "AXTextField"), item("Billing City", "AXTextField")])?.label == label)
    }

    @Test("The label with more of the words said wins, and a tie is asked about")
    func shorterLabels() {
        let city = item("City", "AXTextField")
        #expect(fieldNamed("shipping city", in: [city, item("Shipping City", "AXTextField")])?.label == "Shipping City")
        #expect(fieldNamed("shipping city", in: [city, item("Shipping", "AXTextField")]) == nil)
    }

    @Test("A field label may include extra words, and recipient names are alternatives")
    func fieldAliases() {
        #expect(fieldNamed("shipping city", in: [item("Shipping City (required)", "AXTextField")]) != nil)
        for label in ["To", "Recipient", "Recipients"] {
            #expect(fieldNamed("to", in: [item(label, "AXTextField")])?.label == label)
        }
    }

    @Test("ARIA combobox search inputs beat the browser address bar without hijacking plain typing")
    func comboboxSearchField() {
        #expect(isTextField("AXComboBox"))
        #expect(!isTextField("AXPopUpButton"))
        let addressBar = item("Address and search bar", "AXTextField")
        let ytSearch = item("Search", "AXComboBox")
        let comment = item("Add a comment", "AXTextArea")
        #expect(searchFieldTarget([addressBar, ytSearch, comment])?.label == "Search")
        #expect(searchFieldTarget([addressBar, ytSearch, comment])?.role == "AXComboBox")
        #expect(fieldNamed("search", in: [addressBar, ytSearch, comment])?.label == "Search")
        // Plain typing prefers the ordinary text area over the header search combobox.
        #expect(fieldTarget([addressBar, ytSearch, comment], task: "type hello")?.label == "Add a comment")
        // Without an ordinary field, a page combobox still beats the address bar.
        #expect(fieldTarget([addressBar, ytSearch], task: "type hello")?.label == "Search")
        #expect(fieldTarget([addressBar, ytSearch, comment], task: "focus the address bar")?.label == "Address and search bar")

        // A toolbar combobox before a document editor loses plain typing to the document.
        let fontSize = item("Font size", "AXComboBox")
        let document = item("Document", "AXTextArea")
        #expect(fieldTarget([fontSize, document], task: "type hello")?.label == "Document")
        #expect(fieldNamed("font size", in: [fontSize, document])?.label == "Font size")

        // Ties in fieldNamed break in favour of the ordinary text field over a combobox.
        let countryCode = item("Phone country code", "AXComboBox")
        let phoneNumber = item("Phone number", "AXTextField")
        #expect(fieldNamed("phone", in: [countryCode, phoneNumber])?.label == "Phone number")
        #expect(fieldNamed("phone country code", in: [countryCode, phoneNumber])?.label == "Phone country code")
        #expect(fieldNamed("phone", in: [countryCode, item("Phone extension", "AXComboBox")]) == nil)

        // Firefox-style engine address bars are not treated as the page's search box.
        let ffBar = item("Search with DuckDuckGo or enter address", "AXComboBox")
        #expect(searchFieldTarget([ffBar, ytSearch])?.label == "Search")
        #expect(searchFieldTarget([ffBar]) == nil)
        #expect(fieldTarget([ffBar, ytSearch], task: "type hello")?.label == "Search")
        #expect(fieldTarget([ffBar, ytSearch], task: "focus the address bar")?.label == ffBar.label)
    }

    @Test("Two fields are filled in turn, and an unknown one is asked about")
    func twoFields() throws {
        let goal = "Type Oak Road in the street field and Berlin in the city field"
        let fields = [item("Street", "AXTextField"), item("City", "AXTextField")]
        func step(_ done: [String], _ elements: [Element]) throws -> NextStep {
            try planNextStep(goal: goal, done: done, elements: elements, appName: "Safari", model: SilentModel()).step
        }
        let first = "type \"Oak Road\" into Street"
        guard case .type("Berlin", let field) = try step([first], fields) else { Issue.record("no typing"); return }
        #expect(field?.label == "City")
        guard case .complete = try step([first, "type \"Berlin\" into City"], fields)
        else { Issue.record("not finished"); return }
        guard case .ask = try step([first], [fields[0]]) else { Issue.record("typed without the field"); return }
    }

    @Test("A click can change the part that asks for text")
    func changedPayload() throws {
        let model = SilentModel()
        let cache = PlannerPayloadCache()
        let goal = "Add one and then type hello"
        #expect(try goalPayload(goal, model: model, cache: cache) == nil)
        #expect(try goalPayload(goal, done: ["click File"], model: model, cache: cache) == nil)
        #expect(model.generations == 1)
        model.reply = "hello"
        #expect(try goalPayload(goal, done: ["click Add One"], model: model, cache: cache) == "hello")
        #expect(model.generations == 2)
    }

    @Test("An invalid answer is retried and a different model or request starts fresh")
    func payloadScope() throws {
        let model = SilentModel()
        let cache = PlannerPayloadCache()
        let goal = "Write Fresh Milk"
        model.reply = "not in the request"
        #expect(try goalPayload(goal, model: model, cache: cache) == nil)
        model.reply = "fresh milk"
        #expect(try goalPayload(goal, model: model, cache: cache) == "Fresh Milk")
        #expect(try goalPayload(goal, model: model, cache: PlannerPayloadCache()) == "Fresh Milk")
        #expect(model.generations == 3)
        let other = SilentModel()
        #expect(try goalPayload(goal, model: other, cache: cache) == nil)
        other.reply = "tea"
        #expect(try goalPayload("Write Tea", model: other, cache: cache) == "Tea")
        #expect(other.generations == 2)
    }

    @Test("A new folder comes from the File menu, and a menu without it is closed")
    func fileMenu() throws {
        let model = SilentModel()
        let cache = PlannerPayloadCache()
        model.reply = "taxes"
        func step(_ done: [String], _ elements: [Element]) throws -> NextStep {
            try planNextStep(
                goal: "Create a new folder called Taxes", done: done, elements: elements,
                appName: "Finder", model: model, payloadCache: cache
            ).step
        }
        let file = item("File", "AXMenuBarItem")
        guard case .click(let menu) = try step([], [file]) else { Issue.record("no menu"); return }
        #expect(menu.label == "File")
        guard case .click(let new) = try step(["click File"], [file, item("New Folder", "AXMenuItem"), item("New Window", "AXMenuItem")])
        else { Issue.record("no command"); return }
        #expect(new.label == "New Folder")
        guard case .type(let name, _) = try step(["click File", "click New Folder"], [])
        else { Issue.record("the folder was not named"); return }
        #expect(name == "Taxes")
        #expect(model.generations == 1)
        guard case .press(let key) = try step(["click File"], [file, item("New Window", "AXMenuItem")])
        else { Issue.record("menu left open"); return }
        #expect(key.key == "escape")
        guard case .press(let commit) = try step(["click File", "click New Folder", "type \"Taxes\""], [file])
        else { Issue.record("name not committed"); return }
        #expect(commit.key == "return")
    }

    @Test("Nothing new is made, and nothing sent, that was not asked for")
    func unasked() throws {
        let model = SilentModel()
        model.pick = "New issue"
        guard case .stuck = try planNextStep(
            goal: "Open the issue about the crash", done: ["open Safari"], elements: [item("New issue")],
            appName: "Safari", model: model
        ).step else { Issue.record("made a new issue"); return }
        model.pick = "Add dark mode"
        guard case .click = try planNextStep(
            goal: "Open the pull request about dark mode", done: ["click Pull requests"],
            elements: [item("Add dark mode", "AXLink")], appName: "Safari", model: model
        ).step else { Issue.record("a title is not a command"); return }
        model.pick = "Send"
        guard case .stuck = try planNextStep(
            goal: "Look at the draft for Dana", done: ["click Drafts"], elements: [item("Send")],
            appName: "Mail", model: model
        ).step else { Issue.record("sent it"); return }
    }

    @Test("Scheduling something makes it; a schedule that is only named does not", arguments: [
        ("Schedule a meeting", true), ("Please schedule lunch with Priya on Friday", true),
        ("Show my work schedule", false),
    ])
    func scheduling(goal: String, creates: Bool) throws {
        let model = SilentModel()
        model.pick = "Add Event"
        let step = try planNextStep(
            goal: goal, done: [], elements: [item("Inbox"), item("Add Event")], appName: "Calendar", model: model
        ).step
        var clicked = false
        if case .click(let element) = step { clicked = element.label == "Add Event" }
        #expect(clicked == creates)
    }
}

@Suite struct ClickCompletionTests {
    @Test("Two named buttons sharing a word each need their own click", arguments: [
        ("Start Test", "End Test"), ("Show Details", "Hide Details"),
        ("Blue Team", "Red Team"), ("Load Preview", "Export Preview"),
    ])
    func sharedWord(first: String, second: String) throws {
        let model = SilentModel()
        model.pick = second
        func next(_ done: [String]) throws -> NextStep {
            try planNextStep(
                goal: "Click \(first) and then click \(second)", done: done,
                elements: [item(second)], appName: "Fixture", model: model
            ).step
        }
        let history = ["click \(first)"]
        let step = try next(history)
        guard case .click(let button) = step else { Issue.record("Expected \(second), got \(step)"); return }
        #expect(button.label == second)
        guard case .complete = try next(history + ["click \(second) (Row 2)"])
        else { Issue.record("Both buttons have been clicked"); return }
    }

    @Test("A visible button still needs a model pick")
    func noPick() throws {
        let next = try planNextStep(
            goal: "Click Start Test then tap the End Test button", done: ["click Start Test"],
            elements: [item("End Test")], appName: "Fixture", model: SilentModel()
        )
        guard case .stuck = next.step else { Issue.record("Expected no action, got \(next.step)"); return }
    }

    @Test("A pending click still asks which of two matching buttons was meant")
    func ambiguousSecondClick() throws {
        let model = SilentModel()
        model.pick = "End Test"
        let next = try planNextStep(
            goal: "Click Start Test then click end test", done: ["click Start Test"],
            elements: [item("End Test"), item("End Test", y: 60)], appName: "Fixture", model: model
        )
        guard case .ask = next.step else { Issue.record("Expected a question, got \(next.step)"); return }
    }
}

@Suite struct TwinTests {
    private let shop = ["Red shoes", "Blue sandals", "Green boots"].enumerated().flatMap { index, name in
        [item(name, "AXLink", x: 60, y: 160 + Double(index) * 32, width: 500),
         item("Add to Cart", x: 620, y: 160 + Double(index) * 32)]
    }

    private func settled(_ task: String, _ elements: [Element], _ picked: Element) -> Element? {
        if case .settled(let element) = settleTwin(picked, in: elements, task: task) { return element }
        return nil
    }

    @Test("The row the request names decides between controls of one name")
    func row() {
        let choice = settled("Add the blue sandals to the cart", shop, shop[1])
        #expect(choice?.y == 192)
        #expect(choice?.context == "Blue sandals")
    }

    /// A results page of cards: the name on top, the button further down,
    /// closer to the name of the next card than to its own.
    @Test("In a list of cards the button below the name is meant, not the closer one above")
    func cards() {
        let page = [("Over-Ear Headphones, Black", 318.0, 474.0), ("Over-Ear Headphones - White", 576, 709), ("Travel Headphones, Blue", 804, 960)]
            .flatMap { name, title, button in
                [Element(id: name, role: "AXLink", label: name, x: 834, y: title - 12, width: 466, height: 24, enabled: true),
                 Element(id: "add " + name, role: "AXLink", label: "Add to cart", x: 834, y: button - 16, width: 266, height: 32, enabled: true)]
            }
        #expect(settled("Add the white headphones to the cart", page, page[1])?.id == "add Over-Ear Headphones - White")
        #expect(settled("Add the black headphones to the cart", page, page[1])?.id == "add Over-Ear Headphones, Black")
        #expect(settled("Add the blue headphones to the cart", page, page[1])?.id == "add Travel Headphones, Blue")
        #expect(settled("Add the headphones to the cart", page, page[1]) == nil)
    }

    /// A grid like a shop's results: the next card's button is a few points
    /// further from a name than its own.
    @Test("In a grid of cards the button in the name's column is meant")
    func grid() {
        let page = (0..<3).flatMap { row in
            ["Red", "Blue", "Green"].enumerated().flatMap { index, color in
                [Element(id: "\(color) \(row)", role: "AXLink", label: "\(color) mug \(row)", x: 100 + Double(index) * 213, y: 100 + Double(row) * 520, width: 195, height: 50, enabled: true),
                 Element(id: "add \(color) \(row)", role: "AXButton", label: "Add to cart", x: 100 + Double(index) * 213, y: 320 + Double(row) * 520, width: 195, height: 24, enabled: true)]
            }
        }
        for color in ["Red", "Blue", "Green"] {
            for row in 0..<3 {
                #expect(settled("Add the \(color) mug \(row) to the cart", page, page[1])?.id == "add \(color) \(row)")
            }
        }
        #expect(settled("Add the blue mug to the cart", page, page[1]) == nil)
    }

    @Test("A caption right under its button keeps that button")
    func captions() {
        let page = ["Red", "Blue", "Green"].enumerated().flatMap { index, name in
            [item("Add to Cart", x: 60, y: 100 + Double(index) * 200), item(name, "AXStaticText", x: 60, y: 126 + Double(index) * 200)]
        }
        #expect(settled("Add the blue one to the cart", page, page[0])?.y == 300)
    }

    @Test("Without a row to go by it is ambiguous, not the first one")
    func ambiguous() {
        #expect(settled("Click Add to Cart", shop, shop[1]) == nil)
        #expect(settled("Add the yellow hat to the cart", shop, shop[1]) == nil)
        let two = shop + [item("Blue sandals, wide", "AXLink", x: 60, y: 256, width: 500), item("Add to Cart", x: 620, y: 256)]
        #expect(settled("Add the blue sandals to the cart", two, shop[1]) == nil)
    }

    @Test("A single control is left alone, and a command beats a place of that name")
    func others() {
        #expect(settled("Click Save", [item("Save")], item("Save"))?.context == nil)
        let place = item("Archive", "AXRow", y: 100), command = item("Archive", y: 60)
        #expect(settled("Archive the invoice", [place, command], place)?.role == "AXButton")
        #expect(settled("Open the archive", [place, command], place)?.role == "AXRow")
    }

    @Test("The chosen row is remembered when the control is found again")
    func remembered() {
        var target = shop[3]
        target.context = "Blue sandals"
        guard case .found(let current) = relocate(target, in: shop) else { Issue.record("lost"); return }
        #expect(current.context == "Blue sandals")
    }
}
