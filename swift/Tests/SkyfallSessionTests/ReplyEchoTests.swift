import Foundation
import SkyfallCore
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
        let longReply = echo("The page is about the history of the Polish railway")
        #expect(
            longReply.judge("the page is about the history of the Polish railway please stop", speechBeganMs: 1200)
                == .stopOverEcho
        )
    }

    @Test("Chinese replies keep Latin words and number folding intact")
    func chineseTokens() {
        #expect(ReplyEcho.tokens("打开Safari，按seven。") == ["打", "开", "safari", "按", "7"])
        #expect(ReplyEcho.tokens("已打开Safari") == ["已", "打", "开", "safari"])
        #expect(ReplyEcho.tokens("已打开 Safari") == ["已", "打", "开", "safari"])
    }

    @Test("RequestGate keeps Chinese answer words whole")
    func chineseAnswersStayWhole() {
        for text in ["可以", "好的"] {
            #expect(RequestGate.tokens(text) == [text])
            #expect(RequestGate.isAnswer(text))
            #expect(!RequestGate.isNegative(text))
        }
        #expect(RequestGate.isAnswer("不可以"))
        #expect(RequestGate.isNegative("不可以"))
        #expect(!RequestGate.isAnswer("不要打开"))
    }

    @Test("Chinese stop words work in RequestGate and parseRequest", arguments: [
        "停一下", "别说了", "別說了",
    ])
    func chineseNewStopWords(_ phrase: String) {
        #expect(RequestGate.isStop(phrase))
        #expect(RequestGate.isStop(phrase + "！"))
        #expect(parseRequest(phrase) == .single(.sessionControl(verb: "stop")))
    }

    @Test("Negated stops and longer commands are not interruptions", arguments: [
        "不要停", "不要停一下", "不要别说了", "停止播放音乐", "取消订阅", "不可以", "不要打开",
    ])
    func chineseNonStops(_ text: String) {
        #expect(!RequestGate.isStop(text))
        #expect(echo("已经打开 Safari").judge(text, speechBeganMs: 1200) == .user)
    }

    @Test("An unspaced Chinese reply can be shortened while a new request still counts")
    func chineseEcho() {
        let reply = echo("已经为你打开了备忘录", ended: 2000)
        for heard in ["已经打开备忘录", "已经为你打开了备忘录。", "备忘录"] {
            #expect(reply.judge(heard, speechBeganMs: 1200) == .echo)
            #expect(reply.judge(heard, speechBeganMs: 2400) == .user)
        }
        for heard in ["打开日历", "别打开备忘录", "关闭备忘录", "备忘录已经打开", "已录", "取消订阅"] {
            #expect(reply.judge(heard, speechBeganMs: 1200) == .user)
        }
        #expect(echo("已打开Safari").judge("已打开 Safari", speechBeganMs: 1200) == .echo)
        #expect(echo("已经暂停下载").judge("已经暂停下载", speechBeganMs: 1200) == .echo)
        #expect(echo("已经暂停下载").judge("已经暂停下载停一下", speechBeganMs: 1200) == .stopOverEcho)
    }

    @Test("Chinese and English stops interrupt mixed echo in both directions", arguments: [
        "停止", "停一下", "别说了", "別說了", "Stop", "Hold on", "Never mind",
    ])
    func mixedStopOverEcho(_ phrase: String) {
        let zhReply = echo("已经打开 Safari")
        #expect(RequestGate.isStop(phrase))
        #expect(zhReply.judge("已经" + phrase + "打开 Safari", speechBeganMs: 1200) == .stopOverEcho)
        #expect(zhReply.judge("已经打开 Safari " + phrase, speechBeganMs: 1200) == .stopOverEcho)
        #expect(zhReply.judge("已经" + phrase + "打开 Mail", speechBeganMs: 1200) == .user)
    }

    @Test("Chinese stop interrupts an English reply and stops stand alone", arguments: [
        "停一下", "别说了", "別說了",
    ])
    func chineseStopOverEnglishAndStandalone(_ phrase: String) {
        #expect(echo("Done — opened Safari").judge("Done opened Safari " + phrase, speechBeganMs: 1200) == .stopOverEcho)
        #expect(echo("已经为你打开了备忘录").judge(phrase, speechBeganMs: 1200) == .user)
    }

    @Test("Negated stops do not fire when the reply itself contains the negation")
    func negatedStopOverMatchingReply() {
        #expect(echo("不要关闭窗口").judge("不要停", speechBeganMs: 1200) == .user)
        #expect(echo("不要关闭窗口").judge("不要停一下", speechBeganMs: 1200) == .user)
        #expect(echo("不要暂存文件").judge("不要暂停", speechBeganMs: 1200) == .user)
        #expect(echo("别关闭窗口").judge("别停", speechBeganMs: 1200) == .user)
        #expect(echo("不要 don't close Safari").judge("don't stop", speechBeganMs: 1200) == .user)
        #expect(echo("不要关闭窗口").judge("不要关闭窗口停一下", speechBeganMs: 1200) == .stopOverEcho)
        #expect(echo("要不要打开窗口").judge("要不要停一下", speechBeganMs: 1200) == .stopOverEcho)
    }

    @Test("Japanese replies with kanji filter echo and preserve new requests")
    func japaneseKanjiRegression() {
        let reply = echo("設定を開きました")
        #expect(reply.judge("設定を開きました", speechBeganMs: 1200) == .echo)
        #expect(reply.judge("開きました", speechBeganMs: 1200) == .echo)
        #expect(reply.judge("設定を閉じました", speechBeganMs: 1200) == .user)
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
