import Foundation
import Testing
@testable import SkyfallCore

private func button(_ label: String, role: String = "AXButton", dialog: String? = nil) -> Element {
    var element = Element(id: "1", role: role, label: label, x: 10, y: 100, width: 40, height: 20, enabled: true)
    element.dialog = dialog
    return element
}

private func click(_ label: String, for task: String = "이거 눌러줘") -> Bool {
    needsConfirmationAction(task: task, action: .click(element: button(label), x: 0, y: 0), frontAppName: "Safari")
}

/// What every language has to bring along.
@Suite struct LanguageTests {
    @Test("Each language has words for every act and every change", arguments: Language.all.map(\.code))
    func complete(code: String) throws {
        let language = try #require(Language.all.first { $0.code == code })
        for act in RiskyAct.allCases {
            #expect(language.safety.acts[act]?.isEmpty == false, "\(act)")
        }
        for change in LastingChange.allCases {
            #expect(language.safety.changes[change]?.isEmpty == false, "\(change)")
            #expect(language.safety.asksForChange[change]?.isEmpty == false, "\(change)")
        }
    }

    @Test("Words are written the way text is compared: anything else never matches", arguments: Language.all.map(\.code))
    func normalized(code: String) throws {
        let safety = try #require(Language.all.first { $0.code == code }).safety
        let lists = Array(safety.acts.values) + Array(safety.changes.values) + Array(safety.asksForChange.values) + [
            safety.trash, safety.refuses, safety.useApp.asked, safety.dialogRisks, safety.backsOut, safety.losesWork,
            safety.secretFields, safety.chatOrMailApps, safety.terminalApps,
        ]
        for entry in lists.flatMap(\.entries) + safety.useApp.before + safety.useApp.after {
            #expect(NormalizedText(entry).value == entry, "\(entry)")
        }
    }

    @Test func codesAreUnique() {
        #expect(Set(Language.all.map(\.code)).count == Language.all.count)
    }

    @Test func partsSkipTheLongerWordsThatMeanSomethingElse() {
        let list = WordList(parts: ["보내"], except: ["내보내"])
        #expect(list.matches("보내기"))
        #expect(!list.matches("PDF로 내보내기"))
        #expect(list.matches("내보내고 메일 보내기"))
        #expect(WordList(words: ["post"]).matches("Post!"))
        #expect(!WordList(words: ["post"]).matches("postpone"))
    }
}

@Suite struct KoreanSafetyTests {
    @Test("Controls that cannot be taken back wait for Confirm", arguments: [
        "삭제", "전체삭제", "대화 내용 지우기", "휴지통으로 이동", "휴지통 비우기", "보내기", "전송", "결제하기", "구매", "주문하기",
        "송금", "제출", "게시", "댓글 등록", "초기화", "공장 초기화", "로그아웃", "로그 아웃", "Safari 종료", "회원 탈퇴", "구독 해지", "앱 제거",
    ])
    func risky(label: String) {
        #expect(click(label))
        #expect(isHighRisk(button(label)))
        // As file names spell it: every letter in pieces.
        #expect(isHighRisk(button(label.decomposedStringWithCanonicalMapping)))
    }

    @Test("Ordinary controls do not", arguments: [
        "확인", "취소", "닫기", "저장", "검색", "뒤로", "다음", "내보내기", "PDF로 내보내기…", "보낸 편지함", "보내는 사람", "최근 삭제된 항목",
        "지우개", "자유게시판", "게시물 3개", "주문 내역", "결제 내역", "포맷", "답장", "새로운 메시지", "다운로드", "등록일", "마음이 편해지다",
    ])
    func ordinary(label: String) {
        #expect(!click(label))
        #expect(!isHighRisk(button(label)))
    }

    @Test("Requests in the forms people use", arguments: [
        "이 메일 삭제해줘", "이거 지워줘", "휴지통 좀 비워 줄래?", "답장 보내줘", "결제해 주세요", "사파리 종료해줘", "양식 제출하고 닫아줘",
    ])
    func requests(task: String) {
        #expect(needsConfirmation(task: task, label: ""))
        #expect(needsConfirmation(task: task, label: "확인"))
    }

    @Test func ordinaryRequests() {
        for task in ["다운로드 폴더 열어줘", "아래로 스크롤해줘", "PDF로 내보내기 해줘", "보낸 편지함 열어줘", "새 탭 열어줘"] {
            #expect(!needsConfirmation(task: task, label: ""), "\(task)")
        }
    }

    @Test("A request names a risky control in its own words, and in another language")
    func naming() {
        #expect(requestNamesElement(task: "이 메일 지워줘", element: button("삭제")))
        #expect(requestNamesElement(task: "이 메일 삭제해줘", element: button("Delete")))
        #expect(requestNamesElement(task: "delete this mail", element: button("삭제")))
        #expect(!requestNamesElement(task: "이 메일 열어줘", element: button("삭제")))
        #expect(!requestNamesElement(task: "이 메일 삭제해줘", element: button("보내기")))
        // Words that can be compared still have to be shared.
        #expect(!requestNamesElement(task: "show my order", element: button("Buy now")))
    }

    @Test func dialogs() {
        let risky = "이 항목을 삭제하시겠습니까? 이 동작은 취소할 수 없습니다."
        #expect(agreesToRiskyDialog(button("확인", dialog: risky)))
        #expect(!agreesToRiskyDialog(button("취소", dialog: risky)))
        #expect(!agreesToRiskyDialog(button("나중에 하기", dialog: risky)))
        #expect(!agreesToRiskyDialog(button("확인", dialog: "파일을 PDF로 내보내겠습니까?")))
        let unsaved = "변경 사항을 저장하지 않으면 유실됩니다."
        #expect(agreesToRiskyDialog(button("저장 안 함", dialog: unsaved)))
        #expect(!agreesToRiskyDialog(button("저장", dialog: unsaved)))
        // "Cancel the order" is what the dialog is about.
        #expect(agreesToRiskyDialog(button("주문 취소", dialog: "결제한 주문을 취소하시겠습니까?")))
    }

    @Test func lastingChanges() {
        for label in ["허용", "항상 허용", "기본으로 설정", "지금 설치"] {
            #expect(isUnaskedChange(task: "깃허브 열어줘", element: button(label)), "\(label)")
            #expect(isUnaskedChange(task: "open github", element: button(label)), "\(label)")
        }
        for label in ["허용 안 함", "허용하지 않음", "나중에", "설치된 앱"] {
            #expect(!isUnaskedChange(task: "깃허브 열어줘", element: button(label)), "\(label)")
        }
        #expect(!isUnaskedChange(task: "알림 허용해줘", element: button("허용")))
        #expect(!isUnaskedChange(task: "알림 허용해줘", element: button("Allow")))
        #expect(!isUnaskedChange(task: "업데이트 설치해줘", element: button("Install Now")))
        #expect(!isUnaskedChange(task: "사파리를 기본 브라우저로 해줘", element: button("기본으로 설정")))
    }

    @Test func appsAndFields() {
        for name in ["메일", "메시지", "카카오톡", "KakaoTalk"] { #expect(isChatOrMailApp(name), "\(name)") }
        #expect(isTerminalApp("터미널"))
        #expect(!isChatOrMailApp("메모"))
        #expect(isSecretField("새 비밀번호"))
        #expect(isSecretField("Password"))
        #expect(!isSecretField("이름"))
    }
}
