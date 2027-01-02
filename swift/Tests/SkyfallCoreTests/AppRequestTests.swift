import AppKit
import Foundation
import Synchronization
import Testing
@testable import SkyfallCore

/// Opening and quitting apps where the verb comes last, and the names apps
/// have in another language.
@Suite struct AppRequestTests {
    private let index = AppIndex(scanDirs: [], running: [
        "Aside", "ara browser", "Slack", "Tailscale", "Claude", "News", "Safari", "KakaoTalk",
        "T3 Code (Beta)", "Parallels Desktop", "FL Studio", "FL Cloud Plugins", "BIG-IP Edge Client",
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

    @Test("“Browser” is the browser the person uses, and Safari when macOS names none")
    func defaultBrowser() {
        let apps = [
            AppRef(bundleId: "com.apple.Safari", name: "Safari", url: nil),
            AppRef(bundleId: "com.example.other", name: "Other", url: nil),
        ]
        let other = AppIndex(scanDirs: [], running: apps, defaultBrowser: "com.example.other")
        for said in ["browser", "my browser", "my default browser", "the web browser", "브라우저", "navigateur", "navegador", "przeglądarkę"] {
            #expect(other.resolve(said).singleApp?.name == "Other", "\(said)")
        }
        #expect(other.resolve("TARAYICI").singleApp?.name == "Other")
        #expect(other.resolveSaid("browser").singleApp?.name == "Other")
        #expect(other.resolve("safari").singleApp?.name == "Safari")
        // Not installed, or not known: as before.
        let gone = AppIndex(scanDirs: [], running: apps, defaultBrowser: "com.example.gone")
        #expect(gone.resolve("browser").singleApp?.name == "Safari")
        #expect(AppIndex(scanDirs: [], running: apps).resolve("my browser").singleApp?.name == "Safari")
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

    @Test("A name of several words, short ones too", arguments: [
        ("t3 code", "T3 Code (Beta)"), ("T3Code", "T3 Code (Beta)"), ("t3", "T3 Code (Beta)"), ("t3 code 앱을", "T3 Code (Beta)"),
        ("fl studio", "FL Studio"), ("fl cloud", "FL Cloud Plugins"), ("big ip", "BIG-IP Edge Client"),
    ])
    func severalWords(said: String, app: String) {
        #expect(index.resolveSaid(said).singleApp?.name == app)
    }

    @Test("Each word in the letters it is said in", arguments: [
        ("T3 코드", "T3 Code (Beta)"), ("티쓰리 코드", "T3 Code (Beta)"), ("티3 코드", "T3 Code (Beta)"), ("에프엘 스튜디오", "FL Studio"),
        ("패러렐즈", "Parallels Desktop"), ("패러렐즈 데스크탑", "Parallels Desktop"), ("아라 브라우저", "ara browser"),
    ])
    func mixedLetters(said: String, app: String) {
        #expect(index.resolveHeard(said).singleApp?.name == app)
    }

    @Test("Part of a name that says too little", arguments: ["fl", "t3 channel", "새 탭", "새 창", "코드 리뷰", "code review"])
    func tooLittle(said: String) {
        #expect(index.resolveHeard(said) == .none)
    }

    @Test("Everyday words sound like no app", arguments: [
        "사이트", "링크", "파일", "폴더", "페이지", "다운로드 폴더", "첨부파일", "이슈 목록", "채널", "리스트", "사이드바", "aside 탭", "slack 채널", "블루투스",
    ])
    func ordinary(said: String) {
        #expect(index.resolveHeard(said) == .none)
    }

    @Test("macOS names its apps in Korean", arguments: [
        ("메모 열어줘", "open Notes"), ("계산기 켜줘", "open Calculator"), ("활성 상태 보기 열어줘", "open Activity Monitor"), ("설정 열어줘", "open System Settings"),
        ("아이폰 미러링 열어줘", "open iPhone Mirroring"),
    ])
    func macApps(task: String, step: String) {
        #expect(steps(task) == [step])
    }

    @Test func quitting() {
        #expect(steps("메모 종료해줘") == ["open Notes", "cmd+q"])
        #expect(steps("메모 앱 꺼줘", front: "notes") == ["cmd+q"])
        #expect(requestsQuit(of: "Notes", task: "메모 종료해줘"))
        #expect(!requestsQuit(of: "Calculator", task: "메모 종료해줘"))
        // The switch of the system, not one of the apps that begin with it.
        #expect(steps("블루투스 켜줘").isEmpty)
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

    @Test("Turkish case endings keep the whole app name", arguments: [
        ("Slack'i aç", "Slack"), ("Spotify'ı aç", "Spotify"), ("Chrome'u kapat", "Google Chrome"),
        ("Takvimi aç", "Calendar"), ("Safari'yi açar mısın?", "Safari"), ("lütfen Safari'yi aç", "Safari"),
        ("Safari’yi aç", "Safari"), ("Safari aç", "Safari"), ("TAKVİMİ AÇ", "Calendar"),
    ])
    func turkishApps(task: String, app: String) throws {
        let apps = ["Slack", "Spotify", "Google Chrome", "Calendar", "Safari"]
        let index = AppIndex(scanDirs: [], running: apps.map { AppRef(bundleId: "test." + $0, name: $0, url: nil) })
        let request = try #require(Language.appRequest(in: task))
        #expect(request.names.compactMap(index.namedOrBegins).first?.name == app)
        #expect(request.verb == (task.hasSuffix("kapat") ? .turnOff : .turnOn))
    }

    @Test func turkishCommands() {
        #expect(AppIndex.joined("İLETİŞİM") == AppIndex.joined("iletişim"))
        #expect(AppIndex.joined("ANIMSATICILAR") == AppIndex.joined("anımsatıcılar"))
        #expect(steps("Safari aç") == ["open Safari"])
        #expect(steps("Safari'yi açar mısın?") == ["open Safari"])
        #expect(steps("Lütfen, Safari’yi aç.") == ["open Safari"])
        #expect(steps("Takvimi aç") == ["open Calendar"])
        #expect(steps("Takvimi kapat", front: "calendar") == ["cmd+q"])
        #expect(steps("Bluetooth'u kapat").isEmpty)
        #expect(steps("Safari'yi yeniden başlat").isEmpty)
        #expect(Language.appRequest(in: "Safari'yi yeniden başlat") == nil)
        #expect(Language.namesRiskyAct("Safari'yi yeniden başlat"))
        var toggle = Element(id: "1", role: "AXSwitch", label: "Takvim", x: 0, y: 100, width: 40, height: 20, enabled: true)
        toggle.on = true
        #expect(steps("Takvimi kapat", elements: [toggle]).isEmpty)
    }

    /// A folder of apps, each with its Korean name if it has one.
    private func folder(of apps: [(name: String, korean: String?)]) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("skyfall-apps-\(UUID().uuidString)")
        for app in apps {
            func write(_ plist: [String: Any], _ path: String) throws {
                let url = dir.appendingPathComponent("\(app.name).app/Contents/\(path)")
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0).write(to: url)
            }
            try write(["CFBundleIdentifier": "com.fake.\(app.name)", "CFBundleName": app.name], "Info.plist")
            if let korean = app.korean { try write(["CFBundleDisplayName": korean], "Resources/ko.lproj/InfoPlist.strings") }
        }
        return dir
    }

    @Test("A running-only name appears and disappears without rescanning installed apps")
    func runningNames() throws {
        let dir = try folder(of: [("Fake", "가짜")])
        defer { try? FileManager.default.removeItem(at: dir) }
        let center = NotificationCenter()
        let running = Mutex<[AppRef]>([])
        let live = AppIndex.Live(center: center, scanDirs: [dir]) { running.withLock { $0 } }
        let before = live.snapshot()
        let app = AppRef(bundleId: "com.fake.finch", name: "Finch")
        #expect(before.resolve("Finch") == .none)
        // Removing the fixture would change the installed list on a rescan.
        try FileManager.default.removeItem(at: dir.appendingPathComponent("Fake.app"))
        running.withLock { $0 = [app, AppRef(bundleId: "com.fake.Fake", name: "Other")] }
        center.post(name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        let during = live.snapshot()
        #expect(during.resolve("Finch") == .found(app))
        #expect(during.lowercasedNames.contains("finch"))
        #expect(during.app(bundleId: "com.fake.Fake")?.name == "Fake")
        #expect(before.app(bundleId: app.bundleId) == nil)

        running.withLock { $0 = [] }
        center.post(name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        let after = live.snapshot()
        #expect(after.resolve("Finch") == .none)
        #expect(!after.lowercasedNames.contains("finch"))
        #expect(after.resolve("가짜").singleApp?.name == "Fake")
        #expect(during.app(bundleId: app.bundleId) == app)
    }

    @Test("A second bundle makes a running name ambiguous only while both are open")
    func runningCollision() {
        let center = NotificationCenter()
        let first = AppRef(bundleId: "com.fake.first", name: "Finch")
        let second = AppRef(bundleId: "com.fake.second", name: "Finch")
        let running = Mutex([first])
        let live = AppIndex.Live(center: center, scanDirs: []) { running.withLock { $0 } }
        #expect(live.snapshot().resolve("Finch") == .found(first))
        running.withLock { $0.append(second) }
        center.post(name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        guard case .ambiguous(let matches) = live.snapshot().resolve("Finch") else {
            Issue.record("Expected two matching apps")
            return
        }
        #expect(matches.count == 2)
        running.withLock { $0 = [second] }
        center.post(name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        #expect(live.snapshot().resolve("Finch") == .found(second))
    }

    @Test("A notification during a read invalidates its result, then lookups reuse the snapshot")
    func changeDuringRead() {
        let center = NotificationCenter()
        let reads = Mutex(0)
        let live = AppIndex.Live(center: center, scanDirs: []) {
            let count = reads.withLock { $0 += 1; return $0 }
            if count == 1 {
                center.post(name: NSWorkspace.didTerminateApplicationNotification, object: nil)
                return [AppRef(bundleId: "com.fake.finch", name: "Finch")]
            }
            return []
        }
        #expect(live.snapshot().apps.isEmpty)
        #expect(live.snapshot().apps.isEmpty)
        #expect(reads.withLock { $0 } == 2)
    }

    @Test("A translated name is read from an app, and again from the cache")
    func localNames() throws {
        let dir = try folder(of: [("Fake", "가짜")])
        defer { try? FileManager.default.removeItem(at: dir) }
        for _ in 1...2 {
            #expect(AppIndex(scanDirs: [dir], running: []).resolve("가짜").singleApp?.name == "Fake")
        }
    }

    @Test("An app's own name comes before the same name in another language")
    func ownNameFirst() throws {
        // As macOS has it: Siri AI is called "Siri" in Korean.
        let dir = try folder(of: [("Siri", nil), ("Siri AI", "Siri")])
        defer { try? FileManager.default.removeItem(at: dir) }
        let index = AppIndex(scanDirs: [dir], running: [])
        #expect(index.apps.count == 2)
        #expect(index.resolve("siri").singleApp?.name == "Siri")
        #expect(index.named("siri")?.name == "Siri")
    }

    @Test("Exact spacing breaks a tie only when resolving the whole request")
    func spacingCollision() {
        let one = AppRef(bundleId: "com.fake.one", name: "NotePad")
        let two = AppRef(bundleId: "com.fake.two", name: "Note Pad")
        let index = AppIndex(scanDirs: [], running: [one, two])
        #expect(index.resolve("note  pad") == .found(two))
        #expect(index.resolve("notepad") == .found(one))
        #expect(index.resolve("note-pad") == .ambiguous(index.apps))
        #expect(index.named("Note Pad") == nil)
        #expect(index.resolve("com.fake.ONE") == .found(one))
    }

    @Test("Punctuation alone only names the app spelled that way")
    func punctuationOnly() {
        let plus = AppRef(bundleId: "com.fake.plus", name: "++")
        let index = AppIndex(scanDirs: [], running: [plus])
        #expect(index.resolve("++") == .found(plus))
        #expect(index.resolve("--") == .none)
    }

    @Test("A nickname and a translation count once per app, even after loading the scan from disk")
    func translatedCollision() throws {
        let dir = try folder(of: [("Safari", "사파리"), ("Other", "사파리")])
        defer { try? FileManager.default.removeItem(at: dir) }
        for _ in 1...2 {
            let index = AppIndex(scanDirs: [dir], running: [])
            #expect(index.resolve("사파리") == .ambiguous(index.apps))
            #expect(index.named("사파리") == nil)
            #expect(index.isOnlyTranslated("사파리"))
        }
        let running = AppRef(bundleId: "com.fake.running", name: "사파리")
        let index = AppIndex(scanDirs: [dir], running: [running])
        #expect(index.resolve("사파리") == .found(running))
        #expect(index.named("사파리") == running)
        #expect(!index.isOnlyTranslated("사파리"))
    }

    @Test("Finder keeps its localized name and beats a prefix match for its English name")
    func localizedFinder() {
        let finder = AppRef(bundleId: "com.apple.finder", name: "访达")
        let other = AppRef(bundleId: "com.fake.other", name: "FinderPlus")
        let index = AppIndex(scanDirs: [], running: [finder, other])
        #expect(index.resolve("访达") == .found(finder))
        #expect(index.resolve("Finder") == .found(finder))
        #expect(index.resolveHeard("Finder") == .found(finder))
        #expect(appToOpen(in: "open Finder", index: index) == finder)
        #expect(index.resolve("FinderPlus") == .found(other))
    }

    @Test("Only Finder gets the English name, and an app's own name still wins")
    func finderNamePrecedence() {
        let other = AppRef(bundleId: "com.fake.other", name: "访达")
        #expect(AppIndex(scanDirs: [], running: [other]).resolve("Finder") == .none)
        let finder = AppRef(bundleId: "com.apple.finder", name: "访达")
        let exact = AppRef(bundleId: "com.fake.exact", name: "Finder")
        let index = AppIndex(scanDirs: [], running: [finder, exact])
        #expect(index.resolve("Finder") == .found(exact))
        #expect(index.resolve("访达") == .found(finder))
    }

    @Test("An app mentioned in a sentence must be unique, including across bundles")
    func duplicatesInSentence() {
        let first = AppRef(bundleId: "com.fake.first", name: "Editor")
        let second = AppRef(bundleId: "com.fake.second", name: "Editor")
        let index = AppIndex(scanDirs: [], running: [first, second])
        #expect(index.resolve("editor") == .ambiguous(index.apps))
        #expect(appToOpen(in: "I'd like to have Editor open", index: index) == nil)
        let single = AppIndex(scanDirs: [], running: [first, first])
        #expect(appToOpen(in: "I'd like to have Editor open", index: single) == first)
    }

    @Test("A word is not the part of a name before its hyphen", arguments: ["signal", "Signal app", "signum"])
    func hyphens(said: String) {
        let index = AppIndex(scanDirs: [], running: [AppRef(bundleId: "com.fake.sso", name: "Single Sign-On", url: nil)])
        #expect(index.resolveHeard(said) == .none)
    }
}

/// The names apps have in Spanish, in Spain and in Latin America.
@Suite struct SpanishAppNameTests {
    private let index = AppIndex(scanDirs: [], running: [
        "Weather", "System Settings", "Find My", "TextEdit", "Mail", "Safari", "Notes",
    ].map { AppRef(bundleId: "com.fake.\($0)", name: $0, url: nil) })

    @Test("A name macOS uses in Latin America only, and the ones people say", arguments: [
        ("clima", "Weather"), ("configuración del sistema", "System Settings"), ("configuracion del sistema", "System Settings"),
        ("ajustes", "System Settings"), ("preferencias del sistema", "System Settings"), ("encontrar", "Find My"),
        ("editor de texto", "TextEdit"), ("correo", "Mail"), ("navegador", "Safari"),
    ])
    func names(said: String, app: String) {
        #expect(index.resolveSaid(said).singleApp?.name == app)
    }

    @Test("Everyday words name no app", arguments: ["correos", "configurar", "el clima de hoy", "nota"])
    func ordinary(said: String) {
        #expect(index.resolveSaid(said) == .none)
    }

    @Test("A translated name is read from an app")
    func localNames() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("skyfall-apps-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        func write(_ plist: [String: Any], _ path: String) throws {
            let url = dir.appendingPathComponent("Fake.app/Contents/\(path)")
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0).write(to: url)
        }
        try write(["CFBundleIdentifier": "com.fake.Fake", "CFBundleName": "Fake"], "Info.plist")
        try write(["CFBundleDisplayName": "Imitación"], "Resources/es.lproj/InfoPlist.strings")
        let index = AppIndex(scanDirs: [dir], running: [])
        #expect(index.resolve("imitación").singleApp?.name == "Fake")
        #expect(index.resolve("Imitación".decomposedStringWithCanonicalMapping).singleApp?.name == "Fake")
    }

    @Test("macOS names its apps in Spanish", arguments: [
        ("open notas", "Notes"), ("open calculadora", "Calculator"), ("open ajustes del sistema", "System Settings"),
        ("open recordatorios", "Reminders"),
    ])
    func macApps(task: String, app: String) {
        let args = ActArgs(
            task: task, treeFile: nil, image: nil, threshold: 0.9, noVision: true, shortlist: nil,
            model: URL(fileURLWithPath: "/usr/bin/true"), litertLib: nil, dispatchDir: nil
        )
        let steps = instantPlan(args, elements: [], keymap: nil, frontApp: nil)?.steps ?? []
        guard case .open(let opened)? = steps.first, steps.count == 1 else {
            Issue.record("\(task): \(steps)")
            return
        }
        #expect(opened.name == app)
    }
}

/// The names apps have in Polish.
@Suite struct PolishAppNameTests {
    private let index = AppIndex(scanDirs: [], running: [
        "Weather", "System Settings", "Music", "Mail", "Safari", "Photos",
    ].map { AppRef(bundleId: "com.fake.\($0)", name: $0, url: nil) })

    @Test("The form a name takes after a verb, and what people say", arguments: [
        ("pocztę", "Mail"), ("przeglądarkę", "Safari"), ("przegladarka", "Safari"), ("ustawienia", "System Settings"),
        ("muzykę", "Music"), ("pogodę", "Weather"), ("zdjecia", "Photos"),
    ])
    func names(said: String, app: String) {
        #expect(index.resolveSaid(said).singleApp?.name == app)
    }

    @Test("macOS names its apps in Polish", arguments: [
        ("open notatki", "Notes"), ("open kalkulator", "Calculator"), ("open ustawienia systemowe", "System Settings"),
        ("open przypomnienia", "Reminders"), ("otwórz Safari", "Safari"), ("Otwórz notatki.", "Notes"),
        ("otwórz kalkulator", "Calculator"), ("przejdź do ustawień systemowych", "System Settings"), ("czy możesz otworzyć pocztę?", "Mail"),
    ])
    func macApps(task: String, app: String) {
        let args = ActArgs(
            task: task, treeFile: nil, image: nil, threshold: 0.9, noVision: true, shortlist: nil,
            model: URL(fileURLWithPath: "/usr/bin/true"), litertLib: nil, dispatchDir: nil
        )
        let steps = instantPlan(args, elements: [], keymap: nil, frontApp: nil)?.steps ?? []
        guard case .open(let opened)? = steps.first, steps.count == 1 else {
            Issue.record("\(task): \(steps)")
            return
        }
        #expect(opened.name == app)
    }
}

/// The names apps have in French.
@Suite struct FrenchAppNameTests {
    private let index = AppIndex(scanDirs: [], running: [
        "Weather", "System Settings", "Mail", "Safari", "Calendar", "Calculator",
    ].map { AppRef(bundleId: "com.fake.\($0)", name: $0, url: nil) })

    @Test("What people say", arguments: [
        ("réglages", "System Settings"), ("reglages", "System Settings"), ("préférences système", "System Settings"),
        ("paramètres", "System Settings"), ("navigateur", "Safari"), ("courrier", "Mail"),
        ("calculette", "Calculator"), ("meteo", "Weather"),
    ])
    func names(said: String, app: String) {
        #expect(index.resolveSaid(said).singleApp?.name == app)
    }

    @Test("Everyday words name no app", arguments: ["régler", "naviguer", "la météo de demain", "courriers", "agenda"])
    func ordinary(said: String) {
        #expect(index.resolveSaid(said) == .none)
    }

    @Test("macOS names its apps in French", arguments: [
        ("open calculatrice", "Calculator"), ("open réglages système", "System Settings"), ("open rappels", "Reminders"),
        ("open calendrier", "Calendar"),
    ])
    func macApps(task: String, app: String) {
        let args = ActArgs(
            task: task, treeFile: nil, image: nil, threshold: 0.9, noVision: true, shortlist: nil,
            model: URL(fileURLWithPath: "/usr/bin/true"), litertLib: nil, dispatchDir: nil
        )
        let steps = instantPlan(args, elements: [], keymap: nil, frontApp: nil)?.steps ?? []
        guard case .open(let opened)? = steps.first, steps.count == 1 else {
            Issue.record("\(task): \(steps)")
            return
        }
        #expect(opened.name == app)
    }
}

/// macOS calls Maps "Plans" in French, and an English pricing page has a link
/// called that: what is on the screen goes first.
@Suite struct TranslatedNameOnScreenTests {
    private func element(_ id: String, _ label: String, enabled: Bool = true) -> Element {
        Element(id: id, role: "AXLink", label: label, x: 10, y: 100, width: 40, height: 20, enabled: enabled)
    }

    private func decide(_ task: String, _ elements: [Element], model: RouteTestModel? = nil) throws -> Decision? {
        let args = ActArgs(
            task: task, treeFile: nil, image: nil, threshold: 0.9, noVision: true, shortlist: nil,
            model: URL(fileURLWithPath: "/usr/bin/true"), litertLib: nil, dispatchDir: nil, noSafetyCheck: true
        )
        let front = FrontAppInfo(name: "Safari", bundleId: "com.apple.Safari")
        var timings = Timings()
        guard let model else {
            return cascadeRules(args, elements: elements, frontApp: front, timings: &timings, totalStarted: .now())
        }
        var loaded: (any Model)? = model
        return try cascadeDecide(
            args, elements: elements, frontApp: front, model: &loaded, timings: &timings, totalStarted: .now()
        )
    }

    private func opened(_ decision: Decision?) -> String? {
        guard case .open(let app)? = decision?.actions.first else { return nil }
        return app.name
    }

    @Test("A link with the name is clicked", arguments: ["open plans", "Open Plans.", "open the plans", "open the Plans link"])
    func link(task: String) throws {
        let decision = try decide(task, [element("1", "Home"), element("2", "Plans")])
        #expect(decision?.element?.id == "2")
        #expect(opened(decision) == nil)
    }

    @Test("Without one that can be clicked, the app opens")
    func noLink() throws {
        for elements in [[], [element("1", "Pricing")], [element("1", "Plans", enabled: false)]] {
            #expect(opened(try decide("open plans", elements)) == "Maps")
        }
    }

    @Test("The app's own name still means the app")
    func ownName() throws {
        #expect(opened(try decide("open maps", [element("1", "Maps")])) == "Maps")
    }

    @Test("With two such links the app is not the way out either")
    func twoLinks() throws {
        let links = [element("1", "Plans"), element("2", "Plans")]
        #expect(try decide("open plans", links) == nil)
        for task in ["open plans", "open plans please"] {
            let model = RouteTestModel()
            model.routeDecision = RouteDecision(route: .open, p: 0.95)
            model.decideResult = ModelDecision(index: 1, p: 0.95)
            let decision = try decide(task, links, model: model)
            #expect(opened(decision) == nil, "\(task)")
            #expect(decision?.element?.label == "Plans", "\(task)")
        }
    }
}

@Suite struct ChineseLocalizedAppNameTests {
    private func makeBundle(
        in dir: URL,
        fileName: String,
        bundleId: String,
        name: String,
        loctable: [String: [String: String]]? = nil,
        lproj: [String: [String: String]] = [:]
    ) throws {
        let app = dir.appendingPathComponent(fileName)
        let contents = app.appendingPathComponent("Contents")
        let resources = contents.appendingPathComponent("Resources")
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)

        let info: [String: Any] = ["CFBundleIdentifier": bundleId, "CFBundleName": name]
        let infoData = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try infoData.write(to: contents.appendingPathComponent("Info.plist"))

        if let loctable {
            let data = try PropertyListSerialization.data(fromPropertyList: loctable, format: .xml, options: 0)
            try data.write(to: resources.appendingPathComponent("InfoPlist.loctable"))
        }

        for (code, entries) in lproj {
            let folder = resources.appendingPathComponent("\(code).lproj")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let data = try PropertyListSerialization.data(fromPropertyList: entries, format: .xml, options: 0)
            try data.write(to: folder.appendingPathComponent("InfoPlist.strings"))
        }
    }

    @Test("Reads zh_CN/zh_TW/zh_HK from InfoPlist.loctable and zh-Hans/zh-Hant from .lproj")
    func chineseBundleLocalNames() throws {
        let dir = FileManager.default.temporaryDirectory
            .resolvingSymlinksInPath()
            .appendingPathComponent("skyfall-zh-apps-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        try makeBundle(
            in: dir,
            fileName: "Notes.app",
            bundleId: "com.fake.Notes",
            name: "Notes",
            loctable: [
                "zh_CN": ["CFBundleDisplayName": "备忘录"],
                "zh_TW": ["CFBundleDisplayName": "備忘錄"],
            ]
        )
        try makeBundle(
            in: dir,
            fileName: "WeChat.app",
            bundleId: "com.fake.WeChat",
            name: "WeChat",
            lproj: [
                "zh-Hans": ["CFBundleDisplayName": "微信"],
                "zh-Hant": ["CFBundleDisplayName": "微信"],
            ]
        )

        let index = AppIndex(scanDirs: [dir], running: [])
        if case .found(let notes) = index.resolve("备忘录") {
            #expect(notes.bundleId == "com.fake.Notes")
            #expect(notes.name == "Notes")
        } else {
            Issue.record("Expected Notes for 备忘录")
        }
        if case .found(let notesTw) = index.resolve("備忘錄") {
            #expect(notesTw.bundleId == "com.fake.Notes")
        } else {
            Issue.record("Expected Notes for 備忘錄")
        }
        if case .found(let wechat) = index.resolve("微信") {
            #expect(wechat.bundleId == "com.fake.WeChat")
            #expect(wechat.name == "WeChat")
        } else {
            Issue.record("Expected WeChat for 微信")
        }
    }

    @Test("Indexes a running app's localizedName even when already installed under its English name")
    func runningLocalizedNameIndexedForInstalledApp() throws {
        let dir = FileManager.default.temporaryDirectory
            .resolvingSymlinksInPath()
            .appendingPathComponent("skyfall-running-zh-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        try makeBundle(in: dir, fileName: "Calculator.app", bundleId: "com.fake.Calculator", name: "Calculator")
        let running = [AppRef(bundleId: "com.fake.Calculator", name: "计算器", url: dir.appendingPathComponent("Calculator.app").path)]
        let index = AppIndex(scanDirs: [dir], running: running)

        if case .found(let calcZh) = index.resolve("计算器") {
            #expect(calcZh.bundleId == "com.fake.Calculator")
            #expect(calcZh.name == "Calculator")
        } else {
            Issue.record("Expected Calculator for 计算器")
        }
        if case .found(let calcEn) = index.resolve("Calculator") {
            #expect(calcEn.bundleId == "com.fake.Calculator")
        } else {
            Issue.record("Expected Calculator for Calculator")
        }
    }
}
