import Testing
@testable import SkyfallLips

@Suite struct LipTextTests {
    private let apps = ["Safari", "Notes", "Mail", "Calendar", "Google Chrome"]

    @Test func anAppNameOneLetterOffIsWrittenRight() {
        #expect(LipText.best(of: ["open savari search for notes"], apps: apps) == "open Safari and search for notes")
        #expect(LipText.best(of: ["open notes"], apps: apps) == "open Notes")
    }

    @Test func aLaterReadingThatIsARequestWins() {
        #expect(LipText.best(of: ["oh but the mail", "open the mail"], apps: apps) == "open the mail")
        #expect(LipText.best(of: ["open nodes", "open notes"], apps: apps) == "open Notes")
    }

    @Test func otherWordsStayAsRead() {
        #expect(LipText.best(of: ["what time is it", "what time was it"], apps: apps) == "what time is it")
        #expect(LipText.best(of: ["open male"], apps: apps) == "open male")
        #expect(LipText.best(of: [], apps: apps) == "")
    }
}
