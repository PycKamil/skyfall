import Foundation
import Testing
@testable import SkyfallCore

/// Opening and quitting apps where the verb comes last, and the names apps
/// have in another language.
@Suite struct AppRequestTests {
    private let index = AppIndex(scanDirs: [], running: [
        "Aside", "ara browser", "Slack", "Tailscale", "Claude", "News", "Safari", "KakaoTalk", "Bluetooth File Exchange",
    ].map { AppRef(bundleId: "com.fake.\($0)", name: $0, url: nil) })

    private func steps(_ task: String, elements: [Element] = [], front: String? = nil) -> [String] {
        let args = ActArgs(
            task: task, treeFile: nil, image: nil, threshold: 0.9, noVision: true, shortlist: nil,
            model: URL(fileURLWithPath: "/usr/bin/true"), litertLib: nil, dispatchDir: nil
        )
        let app = front.flatMap { AppIndex.shared.resolve($0).singleApp }.map { FrontAppInfo(name: $0.name, bundleId: $0.bundleId) }
        return (instantPlan(args, elements: elements, keymap: nil, frontApp: app)?.steps ?? []).map { step in
            switch step {
            case .open(let app): "open \(app.name)"
            case .press(let combo): combo.keys
            default: "other"
            }
        }
    }

    @Test("The name, the verb and the words around them", arguments: [
        ("슬랙 열어줘", AppRequest.Verb.open, "슬랙"), ("aside 브라우저 좀 열어줄래?", .open, "aside 브라우저"), ("사파리열어줘", .open, "사파리"),
        ("메모 실행해 주세요.", .open, "메모"), ("Slack 종료해줘", .quit, "slack"), ("계산기 켜줘", .turnOn, "계산기"), ("음악 꺼 줘", .turnOff, "음악"),
        ("메모 열어줘".decomposedStringWithCanonicalMapping, .open, "메모"),
    ])
    func parts(task: String, verb: AppRequest.Verb, name: String) {
        #expect(Language.appRequest(in: task) == AppRequest(verb: verb, name: name))
    }

    @Test("Other requests are not about an app", arguments: [
        "열어줘", "종료해줘", "사파리 열지 마", "“메모 열어줘”라고 입력해줘", "이거 눌러줘", "open safari", "사파리에서 뉴스 검색해줘",
    ])
    func others(task: String) {
        #expect(Language.appRequest(in: task) == nil)
    }

    @Test("A particle or the word for what it is does not hide the name", arguments: [
        ("aside browser", "Aside"), ("aside 브라우저", "Aside"), ("Slack 앱을", "Slack"), ("슬랙으로", "Slack"), ("카톡", "KakaoTalk"),
        ("ara browser", "ara browser"), ("browser", "Safari"), ("브라우저", "Safari"),
    ])
    func names(said: String, app: String) {
        #expect(index.resolveSaid(said).singleApp?.name == app)
    }

    @Test("A word before “browser” that is no app opens none", arguments: ["new browser", "other browser", "새 브라우저"])
    func noName(said: String) {
        #expect(index.resolveHeard(said) == .none)
    }

    @Test("A name written as it sounds", arguments: [("어사이드", "Aside"), ("어사이드 브라우저", "Aside"), ("테일스케일을", "Tailscale"), ("클로드", "Claude")])
    func sounds(said: String, app: String) {
        #expect(index.resolveHeard(said).singleApp?.name == app)
        // Good enough to open, not to quit.
        #expect(index.resolveSaid(said) == .none)
    }

    @Test("Everyday words sound like no app", arguments: [
        "사이트", "링크", "파일", "폴더", "페이지", "다운로드 폴더", "첨부파일", "이슈 목록", "채널", "리스트", "사이드바", "aside 탭", "slack 채널", "블루투스",
    ])
    func ordinary(said: String) {
        #expect(index.resolveHeard(said) == .none)
    }

    @Test("macOS names its apps in Korean", arguments: [
        ("메모 열어줘", "open Notes"), ("계산기 켜줘", "open Calculator"), ("활성 상태 보기 열어줘", "open Activity Monitor"), ("설정 열어줘", "open System Settings"),
    ])
    func macApps(task: String, step: String) {
        #expect(steps(task) == [step])
    }

    @Test func quitting() {
        #expect(steps("메모 종료해줘") == ["open Notes", "cmd+q"])
        #expect(steps("메모 앱 꺼줘", front: "notes") == ["cmd+q"])
        #expect(requestsQuit(of: "Notes", task: "메모 종료해줘"))
        #expect(!requestsQuit(of: "Calculator", task: "메모 종료해줘"))
        // Not the app in front, whatever it is.
        for task in ["창 닫아줘", "팝업 닫아줘", "컴퓨터 꺼줘", "시스템 종료해줘", "블루투스 꺼줘"] { #expect(steps(task, front: "notes").isEmpty, "\(task)") }
    }

    @Test("A switch with the name of an app is the switch")
    func switches() {
        var element = Element(id: "1", role: "AXCheckBox", label: "캘린더", x: 0, y: 100, width: 40, height: 20, enabled: true)
        element.on = true
        #expect(steps("캘린더 꺼줘", elements: [element]).isEmpty)
        #expect(steps("캘린더 꺼줘") == ["open Calendar", "cmd+q"])
    }

    @Test("A translated name is read from an app, and again from the cache")
    func localNames() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("skyfall-apps-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let contents = dir.appendingPathComponent("Fake.app/Contents")
        func write(_ plist: [String: Any], _ path: String) throws {
            let url = contents.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0).write(to: url)
        }
        try write(["CFBundleIdentifier": "com.fake.notes", "CFBundleName": "Fake"], "Info.plist")
        try write(["CFBundleDisplayName": "가짜"], "Resources/ko.lproj/InfoPlist.strings")
        for _ in 1...2 {
            #expect(AppIndex(scanDirs: [dir], running: []).resolve("가짜").singleApp?.name == "Fake")
        }
    }
}
