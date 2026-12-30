import Foundation
import Testing
@testable import SkyfallCore

/// Commands said in Chinese, with words written together, read as the English ones.
@Suite struct ChineseCommandTests {
    @Test("A command in Chinese is the English one", arguments: [
        ("向下滚动", Command.scroll(.down, amount: 1)), ("往下滚一点", .scroll(.down, amount: 1)),
        ("往上滚动", .scroll(.up, amount: 1)), ("往下滚很多", .scroll(.down, amount: 5)),
        ("继续", .repeatLast), ("再来一次", .repeatLast),
        ("放大", .zoomIn), ("缩小", .zoomOut), ("实际大小", .actualSize),
        ("下一个标签页", .nextTab), ("上一个标签页", .prevTab), ("新建标签页", .newTab),
        ("关闭页签", .closeTab), ("关闭当前页面", .closeTab),
        ("新建窗口", .newWindow), ("关闭窗口", .closeWindow(name: nil)),
        ("关闭 Safari 窗口", .closeWindow(name: "safari")), ("关闭Safari窗口", .closeWindow(name: "safari")),
        ("后退", .back), ("前进", .forward), ("刷新", .reload), ("刷新一下", .reload),
        ("撤销", .undo), ("重做", .redo), ("复制", .copy), ("粘贴", .paste), ("剪切", .cut),
        ("全选", .selectAll), ("保存", .save), ("打印", .print),
        ("查找", .find(text: "")), ("查找发票", .find(text: "发票")),
        ("在当前页面查找发票", .find(text: "发票")),
        ("停一下", .sessionControl(verb: "stop")),
        ("指给我看发送按钮", .point(target: "发送按钮")), ("发送按钮在哪里", .point(target: "发送按钮")),
        ("高亮重要内容", .highlight(text: "重要内容")), ("下划线重要内容", .highlight(text: "重要内容")),
        ("退出", .quitApp(name: "")),
    ])
    func commands(said: String, command: Command) {
        #expect(parseRequest(said) == .single(command))
    }

    @Test("A key by the name it has in Chinese, or in English", arguments: [
        ("按回车", "return"), ("按下回车键", "return"), ("按 enter", "enter"), ("按空格", "space"),
        ("按tab", "tab"), ("按删除键", "delete"), ("按esc", "escape"), ("按上箭头", "up"),
        ("按下箭头", "down"), ("按左箭头", "left"), ("按右箭头", "right"), ("按 7 8 9", nil),
    ])
    func keys(said: String, key: String?) throws {
        if let key {
            #expect(parseRequest(said) == .single(.press(try #require(KeyCombo(machine: key)))))
        } else {
            guard case .compound(let keys)? = parseRequest(said) else {
                Issue.record("\(said) is no key list")
                return
            }
            #expect(keys.count == 3)
        }
    }

    @Test("Opening and quitting apps, with the polite words around them")
    func opening() {
        #expect(parseRequest("打开 Safari") == .openList(names: ["safari"]))
        #expect(parseRequest("帮我打开 Safari") == .openList(names: ["safari"]))
        #expect(parseRequest("请打开 Safari 吧") == .openList(names: ["safari"]))
        #expect(parseRequest("关闭 Safari") == .single(.quitApp(name: "safari")))
        #expect(parseRequest("退出 Safari") == .single(.quitApp(name: "safari")))
    }

    @Test("Text to type keeps its letters and its case")
    func typing() {
        #expect(parseRequest("输入 Hola Mundo") == .single(.type(text: "Hola Mundo")))
        #expect(typingPayload("输入 Hola Mundo") == "Hola Mundo")
        for said in ["输入框", "搜索框", "输入到地址栏"] {
            #expect(parseRequest(said) == nil, "\(said)")
            #expect(Language.inEnglish(said) == said, "\(said)")
        }
    }

    @Test("An address, and a search on a site")
    func addresses() {
        func url(_ said: String) -> String? {
            guard case .single(.openURL(let url, _))? = parseRequest(said) else { return nil }
            return url
        }
        #expect(url("打开 amazon.com")?.contains("amazon.com") == true)
        #expect(url("打开 Google 官网") == "https://www.google.com")
        #expect(url("搜索猫") == nil)
        #expect(isSearchRequest("搜索猫"))
        #expect(typingPayload("搜索猫") == "猫")
        #expect(url("在谷歌搜索猫")?.contains("google.com/search?q=") == true)
        #expect(url("用谷歌搜索猫")?.contains("google.com/search?q=") == true)
        #expect(url("在youtube搜索猫")?.contains("youtube.com/results?search_query=") == true)
    }

    @Test("A fullwidth comma may follow a polite opening", arguments: [
        ("请", "打开 Safari。"), ("請", "打開 Safari。"), ("帮我", "复制。"),
        ("幫我", "貼上。"), ("麻烦", "按回车。"), ("请", "向下滚动。"),
        ("请", "复制，然后粘贴。"), ("请", "查找红色，蓝色。"),
    ])
    func openingComma(opening: String, command: String) throws {
        let expected = try #require(parseRequest(command))
        for gap in [",", "，", "， "] {
            #expect(parseRequest(opening + gap + command) == expected)
        }
    }

    @Test("Only the comma after the opening is removed")
    func preserveText() {
        #expect(withoutPoliteOpening("请，") == "请，")
        #expect(withoutPoliteOpening("type 请，保存") == "type 请，保存")
        #expect(withoutPoliteOpening("请， 不要点击保存。") == "不要点击保存。")
    }

    @Test("Two Chinese commands in one stay as they were said and are taken apart at 并")
    func compounds() {
        #expect(Language.inEnglish("打开 Safari 并向下滚动") == "打开 Safari 并向下滚动")
        #expect(parseRequest("打开 Safari 并向下滚动")
            == .compound([.open(names: ["safari"]), .scroll(.down, amount: 1)]))
        #expect(parseRequest("向上滚动并放大")
            == .compound([.scroll(.up, amount: 1), .zoomIn]))
    }

    @Test("What only looks like a command stays as it was said", arguments: [
        "关闭全部", "关闭所有标签页", "关闭", "搜索框",
    ])
    func unchanged(said: String) {
        #expect(Language.inEnglish(said) == said)
    }
}
