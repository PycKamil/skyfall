import Foundation
import Testing
@testable import SkyfallCore

private func button(_ label: String, role: String = "AXButton", dialog: String? = nil) -> Element {
    var element = Element(id: "1", role: role, label: label, x: 10, y: 100, width: 40, height: 20, enabled: true)
    element.dialog = dialog
    return element
}

private func click(_ label: String, for task: String = "これを押して") -> Bool {
    needsConfirmationAction(task: task, action: .click(element: button(label), x: 0, y: 0), frontAppName: "Safari")
}

@Suite struct JapaneseSafetyTests {
    @Test("Controls that cannot be taken back wait for Confirm", arguments: [
        "削除", "削除…", "メールを削除", "すぐに削除…", "ゴミ箱に入れる", "ゴミ箱を空にする…", "変更を破棄", "上書き", "アンインストール", "リセット", "初期化",
        "送信", "送信する", "メッセージを送信", "投稿", "投稿する", "コメントを投稿", "公開", "公開する", "提出", "購入", "今すぐ購入", "注文を確定", "注文する",
        "支払う", "お支払いを確定", "レジに進む", "送金する", "振り込む", "確定", "解約する", "退会する", "Safariを終了", "強制終了", "ログアウト…", "サインアウト",
        "再起動…", "システム終了…", "予約する", "デプロイ", "マージする", "削除済みの項目を削除",
    ])
    func risky(label: String) {
        #expect(click(label))
    }

    @Test("Ordinary controls do not", arguments: [
        "OK", "はい", "キャンセル", "閉じる", "保存", "検索", "次へ", "戻る", "返信", "全員に返信", "転送", "アーカイブ", "新規メッセージ", "取り消す", "やり直す",
        "書き出す…", "フォーマット", "共有", "編集", "表示", "最近削除した項目", "送信済み", "送信者", "送信日時", "投稿者", "投稿日", "公開日", "提出期限", "購入履歴", "購入済み",
        "注文履歴", "支払い方法", "終了日", "終了時刻", "確定申告", "フルスクリーンを終了", "インストール済み", "予約一覧", "発送のお知らせ", "消しゴム", "非公開",
    ])
    func ordinary(label: String) {
        #expect(!click(label))
        #expect(!isHighRisk(button(label)))
    }

    @Test("Requests in the forms people use", arguments: [
        "このメールを削除して", "このファイルを消してください", "ゴミ箱を空にして", "このメッセージを田中さんに送って", "返信を送信して", "これを購入して", "これ買って", "注文を確定して",
        "ログアウトして", "記事を公開して", "コメントを投稿してください", "サブスクを解約して", "レポートを提出してくれる？",
    ])
    func requests(task: String) {
        #expect(needsConfirmation(task: task, label: ""))
        #expect(needsConfirmation(task: task, label: "OK"))
    }

    @Test("Ordinary requests", arguments: [
        "ダウンロードを開いて", "下にスクロールして", "新しいタブを開いて", "最近削除した項目を開いて", "送信済みを開いて", "前のページに戻って", "注文履歴を見せて", "購入履歴を開いて",
        "田中さんが送ってくれたファイルを開いて", "買うものを書いたメモを見せて", "友達の投稿を見せて", "支払い方法を見せて", "取り消して",
    ])
    func ordinaryRequests(task: String) {
        #expect(!needsConfirmation(task: task, label: ""))
    }

    @Test("A request names a risky control in its own words, and in another language")
    func naming() {
        #expect(requestNamesElement(task: "このメールを消して", element: button("削除")))
        #expect(requestNamesElement(task: "このメールを削除して", element: button("Delete")))
        #expect(requestNamesElement(task: "delete this mail", element: button("削除")))
        #expect(requestNamesElement(task: "メッセージを送って", element: button("送信")))
        #expect(requestNamesElement(task: "システム設定を開いて", element: button("システム設定")))
        #expect(!requestNamesElement(task: "設定を開いて", element: button("システム設定")))
        #expect(!requestNamesElement(task: "このメールを開いて", element: button("削除")))
        #expect(!requestNamesElement(task: "このメールを削除して", element: button("送信")))
    }

    @Test("Dialogs in the words of macOS")
    func dialogs() {
        for risky in [
            "“報告書”を削除してもよろしいですか？ この操作は取り消せません。", "ゴミ箱にある項目を完全に消去してもよろしいですか？", "コンピュータの電源を切ってもよろしいですか？",
            "この名前の項目がすでに存在します。置き換えますか？",
        ] {
            for label in ["OK", "はい", "置き換える", "続ける"] { #expect(agreesToRiskyDialog(button(label, dialog: risky)), "\(label): \(risky)") }
            for label in ["キャンセル", "いいえ", "後で"] { #expect(!agreesToRiskyDialog(button(label, dialog: risky)), "\(label): \(risky)") }
        }
        #expect(!agreesToRiskyDialog(button("OK", dialog: "このファイルをPDFとして書き出しますか？")))
        let unsaved = "保存しないと、変更内容は失われます。"
        #expect(agreesToRiskyDialog(button("保存しない", dialog: unsaved)))
        #expect(!agreesToRiskyDialog(button("保存", dialog: unsaved)))
    }

    @Test func lastingChanges() {
        for label in ["許可", "常に許可", "デフォルトに設定", "今すぐインストール", "インストール"] {
            #expect(isUnaskedChange(task: "GitHubを開いて", element: button(label)), "\(label)")
            #expect(isUnaskedChange(task: "open github", element: button(label)), "\(label)")
        }
        for label in ["許可しない", "後で", "インストール済み"] {
            #expect(!isUnaskedChange(task: "GitHubを開いて", element: button(label)), "\(label)")
        }
        #expect(!isUnaskedChange(task: "通知を許可して", element: button("許可")))
        #expect(!isUnaskedChange(task: "通知を許可して", element: button("Allow")))
        #expect(!isUnaskedChange(task: "アップデートをインストールして", element: button("Install Now")))
        #expect(isUnaskedChange(task: "ニュースを読みたい", element: button("“Safari”を使用")))
        #expect(!isUnaskedChange(task: "Safariを使って", element: button("“Safari”を使用")))
    }

    @Test("Wishes ask first, what was done before does not")
    func wishes() {
        for task in ["このメールを削除したい", "これを購入したいです", "ピザを注文したい", "記事を公開したい", "コメントを投稿したいんだけど", "このメールを送信したい", "ログアウトしたい", "Slackを終了したい"] {
            #expect(needsConfirmation(task: task, label: ""), "\(task)")
        }
        for task in ["削除した項目を見せて", "昨日購入したものを見せて", "注文した商品を見せて", "投稿した写真を開いて", "公開した記事を開いて"] {
            #expect(!needsConfirmation(task: task, label: ""), "\(task)")
        }
    }

    @Test("しない and 後で refuse only where they are what the button does")
    func refusals() {
        for label in ["今後確認しないで許可", "インストールして後で再起動", "確認しないでインストール"] {
            #expect(isUnaskedChange(task: "GitHubを開いて", element: button(label)), "\(label)")
        }
        for label in ["許可しない", "インストールしない", "後でインストール", "あとで"] {
            #expect(!isUnaskedChange(task: "GitHubを開いて", element: button(label)), "\(label)")
        }
        let unsaved = "保存しないと、変更内容は失われます。"
        for label in ["保存しない", "保存しないで閉じる", "保存せずに終了", "変更を保存しない"] {
            #expect(agreesToRiskyDialog(button(label, dialog: unsaved)), "\(label)")
        }
        let deletes = "“報告書”を削除してもよろしいですか？ この操作は取り消せません。"
        for label in ["確認しないで削除", "バックアップしないで続ける"] {
            #expect(agreesToRiskyDialog(button(label, dialog: deletes)), "\(label)")
        }
        for label in ["削除しない", "後で", "今はしない"] {
            #expect(!agreesToRiskyDialog(button(label, dialog: deletes)), "\(label)")
        }
    }

    @Test func appsAndFields() {
        for name in ["メール", "メッセージ", "LINE", "Slack"] { #expect(isChatOrMailApp(name), "\(name)") }
        for name in ["メモ", "計算機", "Finder"] { #expect(!isChatOrMailApp(name), "\(name)") }
        #expect(isTerminalApp("ターミナル"))
        #expect(isSecretField("新しいパスワード"))
        #expect(!isSecretField("名前"))
    }

    @Test func answers() {
        for text in ["止めて", "ストップ。", "ちょっと待って", "やめて！"] { #expect(Language.isStop(text), "\(text)") }
        for text in ["音楽を止めて", "はい", "閉じて"] { #expect(!Language.isStop(text), "\(text)") }
    }
}

@Suite struct JapaneseRequestTests {
    @Test("Commands are the same as in English", arguments: [
        ("下にスクロールして", "scroll down"), ("下にスクロールしてください。", "scroll down"), ("上へスクロール", "scroll up"), ("拡大してくれる？", "zoom in"),
        ("ズームアウトして", "zoom out"), ("実際のサイズに戻して", "actual size"), ("次のタブ", "next tab"), ("次のタブに切り替えて", "next tab"),
        ("前のタブに戻って", "previous tab"), ("新しいタブを開いて", "new tab"), ("新規タブ", "new tab"), ("このタブを閉じて", "close tab"), ("今見てるタブを閉じて", "close tab"),
        ("新しいウィンドウを開いて", "new window"), ("ウインドウを閉じて", "close window"), ("前のページに戻って", "go back"), ("進んで", "go forward"),
        ("ページを更新して", "reload"), ("リロードお願いします", "reload"), ("元に戻して", "undo"), ("やり直して", "redo"), ("コピーして", "copy"), ("貼り付けて", "paste"),
        ("切り取って", "cut"), ("すべて選択して", "select all"), ("保存してね", "save"), ("印刷してください", "print"), ("えっと、下にスクロールして", "scroll down"),
        ("こんにちはと入力して", "type こんにちは"), ("「欄に、書いて」と入力してください", "type 欄に、書いて"), ("猫の写真を検索して", "search for 猫の写真"),
    ])
    func commands(said: String, english: String) {
        #expect(withoutPoliteOpening(said) == english)
        #expect(parseRequest(said) == parseRequest(english))
        if !english.hasPrefix("search") { #expect(parseRequest(said) != nil) }
    }

    @Test("What only looks like a command stays as it was said", arguments: [
        "下にスクロールして送信を押して", "検索欄に猫と入力して", "YouTubeで猫を検索して", "Safariを開いて猫を検索して", "保存した記事を見せて", "コピーした内容を見せて", "と入力して", "を検索して",
    ])
    func unchanged(said: String) {
        #expect(Language.inEnglish(said) == said)
    }

    @Test("Nothing said twice")
    func repeated() {
        #expect(Language.japanese.commands.repeated.isEmpty, "\(Language.japanese.commands.repeated)")
    }

    @Test("The name, the verb and the words around them", arguments: [
        ("Safariを開いて", AppRequest.Verb.open, "safari"), ("メモを開いてください。", .open, "メモ"), ("計算機を起動してくれる？", .open, "計算機"),
        ("Slackに切り替えて", .open, "slack"), ("メール開いて", .open, "メール"), ("メモを終了して", .quit, "メモ"), ("Slack終了", .quit, "slack"),
    ])
    func appRequests(task: String, verb: AppRequest.Verb, name: String) {
        #expect(Language.appRequest(in: task) == AppRequest(verb: verb, name: name))
    }

    @Test("Other requests are not about an app", arguments: ["開いて", "終了して", "Safariを開かないで", "「メモを開いて」と入力して", "これを押して", "Safariでニュースを探して"])
    func otherRequests(task: String) {
        #expect(Language.appRequest(in: task) == nil)
    }

    @Test("macOS names its apps in Japanese", arguments: [
        ("メモ", "com.apple.Notes"), ("計算機", "com.apple.calculator"), ("電卓", "com.apple.calculator"), ("カレンダー", "com.apple.iCal"), ("メール", "com.apple.mail"),
        ("システム設定", "com.apple.systempreferences"), ("設定", "com.apple.systempreferences"), ("サファリ", "com.apple.Safari"), ("ブラウザ", "com.apple.Safari"),
        ("メモのアプリ", "com.apple.Notes"),
    ])
    func macApps(said: String, bundleId: String) {
        #expect(AppIndex.shared.resolveSaid(said).singleApp?.bundleId.lowercased() == bundleId.lowercased())
    }

    @Test("What a request asks to click", arguments: [
        ("保存を押して", "保存"), ("保存ボタンを押してください", "保存"), ("「共有」をクリックして", "「共有」"), ("次へのリンクをクリックして", "次へ"),
    ])
    func clicks(task: String, target: String) {
        #expect(Language.clickTarget(task) == target)
    }
}
