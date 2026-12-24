import Foundation
import Synchronization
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

    @Test("CJK without spaces keeps Latin words and number normalization")
    func mixedTokens() {
        #expect(ReplyEcho.tokens("打开Safari，按seven。") == ["打", "开", "safari", "按", "7"])
        #expect(ReplyEcho.tokens("カナ한글") == ["カ", "ナ", "한", "글"])
        #expect(RequestGate.stripPreamble("Okay，打开Safari") == "打开Safari")
    }

    @Test("The gate keeps multilingual answers intact")
    func answers() {
        for text in ["네", "맞아요", "可以", "好的"] {
            #expect(RequestGate.tokens(text) == [text])
            #expect(RequestGate.isAnswer(text))
            #expect(!RequestGate.isNegative(text))
        }
        for text in ["不可以", "아니요"] {
            #expect(RequestGate.isAnswer(text))
            #expect(RequestGate.isNegative(text))
        }
        for text in ["네 메일 열어줘", "不要打开", "Okay，打开Safari"] {
            #expect(!RequestGate.isAnswer(text))
        }
    }

    @Test("Only an interruption mixed with the spoken reply stops playback", arguments: [
        "停止", "停下来", "停一下", "别说了", "別說了", "그만", "멈춰", "그만 해", "잠깐만요", "Stop", "Hold on", "Never mind",
    ])
    func mixedStop(_ phrase: String) {
        let reply = echo("已经打开 Safari")
        #expect(RequestGate.isStop(phrase))
        #expect(reply.judge("已经" + phrase + "打开 Safari", speechBeganMs: 1200) == .stopOverEcho)
        #expect(reply.judge("已经" + phrase + "打开 Mail", speechBeganMs: 1200) == .user)
    }

    @Test("Negations and longer commands are not interruptions", arguments: [
        "停止播放音乐", "取消订阅", "不要停", "不可以", "음악 정지해줘", "주문 취소해줘", "네 메일 열어줘", "不要打开",
        "Stop the music", "Don't stop",
    ])
    func notStop(_ text: String) {
        #expect(!RequestGate.isStop(text))
        #expect(echo("已经打开 Safari").judge(text, speechBeganMs: 1200) == .user)
    }

    @Test("An unspaced reply can be shortened but a new request still counts")
    func chineseEcho() {
        let reply = echo("已经为你打开了备忘录", ended: 2000)
        for heard in ["已经打开备忘录", "已经为你打开了备忘录。", "备忘录"] {
            #expect(reply.judge(heard, speechBeganMs: 1200) == .echo)
            #expect(reply.judge(heard, speechBeganMs: 2400) == .user)
        }
        for heard in ["打开日历", "别打开备忘录", "关闭备忘录", "备忘录已经打开", "取消订阅"] {
            #expect(reply.judge(heard, speechBeganMs: 1200) == .user)
        }
        #expect(echo("已打开Safari").judge("已打开 Safari", speechBeganMs: 1200) == .echo)
        #expect(echo("已取消下载").judge("已取消下载", speechBeganMs: 1200) == .echo)
    }

    @Test("Chinese interruptions work alone and mixed with echo", arguments: [
        "停止", "停一下", "别说了", "停下", "取消",
    ])
    func chineseStop(phrase: String) {
        let reply = echo("已经为你打开了备忘录")
        #expect(RequestGate.isStop(phrase + "！"))
        #expect(!RequestGate.isStop("不要" + phrase))
        #expect(!RequestGate.isStop(phrase + "音乐"))
        #expect(reply.judge(phrase, speechBeganMs: 1200) == .user)
        for text in ["已经打开备忘录" + phrase, phrase + "备忘录", "已经" + phrase + "打开"] {
            #expect(reply.judge(text, speechBeganMs: 1200) == .stopOverEcho)
        }
    }

    @Test("A stop interrupts playback even after the request has finished")
    func stopPlayback() {
        let driver = RealSession(micEnabled: false, voiceEngine: .paraformer)
        let stops = Mutex(0)
        driver.stopReply = { stops.withLock { $0 += 1 } }
        driver.replyStarted("已经为你打开了备忘录")
        driver.processDecodedFinal("已经打开备忘录", decodeMs: 0, started: 0)
        #expect(stops.withLock { $0 } == 0)
        driver.processDecodedFinal("已经打开备忘录别说了", decodeMs: 0, started: 0)
        #expect(stops.withLock { $0 } == 1)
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
