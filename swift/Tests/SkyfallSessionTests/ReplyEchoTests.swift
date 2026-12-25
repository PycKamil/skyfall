import Foundation
import Testing
@testable import SkyfallSession

@Suite struct ReplyEchoTests {
    private func echo(_ reply: String, ended: Double? = nil) -> ReplyEcho {
        var echo = ReplyEcho()
        echo.started(reply, atMs: 1000)
        if let ended { echo.ended(atMs: ended) }
        return echo
    }

    @Test("Its own words are dropped, also misheard ones", arguments: [
        "Done, opened Safari.", "opened Safari", "Done.",
    ])
    func ownWords(heard: String) {
        #expect(echo("Done — opened Safari").judge(heard, speechBeganMs: 1200) == .echo)
    }

    @Test("A long reply that was partly misheard is still the reply")
    func misheard() {
        let reply = echo("The page is about the history of the Polish railway")
        #expect(reply.judge("the page is about a history of polish railway", speechBeganMs: 1200) == .echo)
    }

    @Test("A confirmation without its endings is no request", arguments: [
        ("Done — pressed Command T", "Done. Press."), ("Done — pressed Return", "Done. Press return."),
        ("Done — opened Safari", "Done. Open Safari."), ("Done — opened Safari", "当Open Safari。"),
        ("Done — scrolled down", "Then scroll."), ("Done — scrolled down", "单手打。"),
        ("Done — pressed Command W", "Downpressed."), ("Done — pressed Command W", "Press command W."),
        ("Done — pressed Command T", "Don't press command T."), ("Done — clicked Archive", "Then click Archive."),
    ])
    func confirmation(reply: String, heard: String) {
        #expect(echo(reply).judge(heard, speechBeganMs: 1200) == .echo)
    }

    @Test("A request during a confirmation counts", arguments: [
        "Open Notes", "Close Safari", "New tab", "Scroll down", "Press return", "No", "Down",
    ])
    func requestOverConfirmation(heard: String) {
        #expect(echo("Done — opened Safari").judge(heard, speechBeganMs: 1200) == .user)
    }

    @Test("Stop after a confirmation stops, but not the button of that name")
    func stopOverConfirmation() {
        #expect(echo("Done — opened Safari").judge("Done. Open Safari. Stop.", speechBeganMs: 1200) == .stopOverEcho)
        #expect(echo("Done — clicked Stop").judge("Done. Click stop.", speechBeganMs: 1200) == .echo)
    }

    @Test("A piece of a long answer is known by its letters", arguments: [
        "E-mails from GitHub.", "Arrived from Krakow.", "Linked in and Spotify", "three emails from git hub",
    ])
    func piece(heard: String) {
        let reply = echo("You have three emails from GitHub, LinkedIn and Spotify. They arrived from Kraków.")
        #expect(reply.judge(heard, speechBeganMs: 1200) == .echo)
    }

    @Test("A request during a long answer counts", arguments: [
        "Open the first one", "Click reply", "Open Spotify settings", "Yes", "Scroll down", "Archive them all", "Close the window",
    ])
    func requestOverAnswer(heard: String) {
        let reply = echo("You have three emails from GitHub, LinkedIn and Spotify. They arrived from Kraków.")
        #expect(reply.judge(heard, speechBeganMs: 1200) == .user)
    }

    @Test("Chinese said over an English question counts")
    func chineseAnswer() {
        #expect(echo("Which one do you mean?").judge("第一个", speechBeganMs: 1200) == .user)
    }

    @Test("The user talking over a reply counts", arguments: [
        "Stop.", "Yes.", "Open Notes", "Click the second one please",
    ])
    func user(heard: String) {
        #expect(echo("Done — opened Safari").judge(heard, speechBeganMs: 1200) == .user)
    }

    @Test("A stop at the end of the echo still stops")
    func stopOverEcho() {
        #expect(echo("The page is about trains").judge("the page is about stop", speechBeganMs: 1200) == .stopOverEcho)
    }

    @Test("The same words count when no reply was playing")
    func afterwards() {
        let reply = echo("Done — opened Safari", ended: 2000)
        #expect(reply.judge("opened Safari", speechBeganMs: 2200) == .echo)
        #expect(reply.judge("opened Safari", speechBeganMs: 2400) == .user)
        #expect(reply.judge("opened Safari", speechBeganMs: 900) == .user)
        #expect(ReplyEcho().judge("opened Safari", speechBeganMs: 900) == .user)
    }
}
