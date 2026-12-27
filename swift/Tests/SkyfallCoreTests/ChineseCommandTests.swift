import Testing
@testable import SkyfallCore

@Suite struct ChineseCommandTests {
    @Test("Navigation in Simplified and Traditional Chinese", arguments: [
        ("向下滚动", Command.scroll(.down, amount: 1)), ("往上滾動。", .scroll(.up, amount: 1)),
        ("往下滚一点！", .scroll(.down, amount: 1)), ("向上捲動", .scroll(.up, amount: 1)),
        ("新建标签页", .newTab), ("開新分頁。", .newTab),
        ("下一个标签页", .nextTab), ("切換到上一個分頁", .prevTab),
        ("上一个标签页", .prevTab), ("下一個分頁", .nextTab),
    ])
    func navigation(said: String, command: Command) {
        #expect(parseRequest(said) == .single(command))
    }

    @Test("A direction alone, a negation or a longer request is not a navigation shortcut", arguments: [
        "不要向下滚动", "別切換到下一個分頁", "怎么新建标签页", "向下滚动然后点发送",
        "下一个标签页是什么", "新建标签页并打开邮箱", "向下滚动到付款按钮", "上一页", "向下",
    ])
    func leaveAlone(said: String) {
        #expect(Language.inEnglish(said) == said)
        #expect(parseRequest(said) == nil)
    }

    @Test("Every phrase has one meaning, and dictation keeps its punctuation")
    func phrases() {
        let commands = Language.chinese.commands
        #expect(commands.repeated.isEmpty)
        for (said, english) in commands.whole {
            #expect(parseRequest(english) != nil)
            #expect(parseRequest(said + "。") == parseRequest(english))
        }
        #expect(parseRequest("type 向下滚动。") == .single(.type(text: "向下滚动。")))
    }
}
