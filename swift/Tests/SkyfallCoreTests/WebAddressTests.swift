import Foundation
import Testing
@testable import SkyfallCore

/// Addresses and searches, as a person writes or says them.
@Suite struct WebAddressTests {
    @Test("A path keeps its case, a host has none", arguments: [
        ("open https://youtu.be/dQw4w9WgXcQ", "https://youtu.be/dQw4w9WgXcQ"),
        ("Open GitHub.com/PycKamil/Skyfall", "https://github.com/PycKamil/Skyfall"),
        ("go to Example.com?Token=AbC", "https://example.com?Token=AbC"),
        ("Open Amazon Dot Com", "https://amazon.com"),
    ])
    func paths(text: String, url: String) { #expect(parseOpenURL(text)?.url == url) }

    @Test("A file is no website", arguments: [
        "open report.pdf", "open notes.txt", "open budget.xlsx", "open main.swift", "report.pdf", "go to 2.10",
        "open 1.2.3.400",
    ])
    func files(text: String) { #expect(parseOpenURL(text) == nil) }

    @Test("Endings that are both a file and a domain stay addresses", arguments: [
        ("open obsidian.md", "https://obsidian.md"), ("open bun.sh", "https://bun.sh"),
        ("open example.com/report.pdf", "https://example.com/report.pdf"),
    ])
    func bothKinds(text: String, url: String) { #expect(parseOpenURL(text)?.url == url) }

    @Test("Addresses on this Mac and its network", arguments: [
        ("open localhost:3000", "http://localhost:3000"), ("open localhost", "http://localhost"),
        ("open 192.168.1.1", "http://192.168.1.1"), ("open 192.168.1.1:8080/Admin", "http://192.168.1.1:8080/Admin"),
        ("open https://192.168.1.1", "https://192.168.1.1"),
    ])
    func local(text: String, url: String) { #expect(parseOpenURL(text)?.url == url) }

    @Test("A search keeps every character", arguments: [
        ("search for AT&T on google", "https://www.google.com/search?q=AT%26T"),
        ("search for c++ on github", "https://github.com/search?q=c%2B%2B"),
        ("search google for a=b", "https://www.google.com/search?q=a%3Db"),
        ("search for dot product on google", "https://www.google.com/search?q=dot%20product"),
    ])
    func searches(text: String, url: String) { #expect(parseOpenURL(text)?.url == url) }

    @Test("The browser is what the request ends in")
    func browser() {
        let parsed = parseOpenURL("search for hotels in berlin on google in Safari")
        #expect(parsed?.browser == "safari")
        #expect(parsed?.url == "https://www.google.com/search?q=hotels%20in%20berlin")
        #expect(parseOpenURL("open example.com in Google Chrome")?.browser == "chrome")
        #expect(parseOpenURL("search for hotels in berlin on google")?.browser == nil)
    }
}
