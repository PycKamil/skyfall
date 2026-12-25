/// How a request goes on after the verb: "開いてください", "開いてくれる？".
private let politeForms = [
    "ください", "下さい", "くださいませんか", "くれる", "くれない", "くれますか", "くれませんか", "もらえる", "もらえない", "もらえますか",
    "もらえませんか", "ほしい", "欲しい", "ほしいです", "欲しいです", "お願い", "お願いします", "おねがい", "おねがいします", "ね", "よ",
]

/// "再読み込み", "再読み込みして", "再読み込みする".
private func asked(_ nouns: String...) -> [String] {
    nouns.flatMap { [$0, $0 + "して", $0 + "する"] }
}

/// Every object before every verb: "タブ" and "を閉じて", "を閉じる".
private func each(_ objects: [String], _ verbs: [String]) -> [String] {
    objects.flatMap { object in verbs.map { object + $0 } }
}

private let windows = ["ウインドウ", "ウィンドウ"]

extension Language {
    /// Nothing separates words and the verb comes last with its ending attached
    /// ("削除してください"), so most are `parts`: the stem without its ending.
    static let japanese = Language(
        code: "ja",
        attachesEndings: true,
        // Not "いいです" or "大丈夫": they are as often a no.
        answers: AnswerWords(
            yes: ["はい", "うん", "ええ", "そう", "そうです", "そうして", "いいよ", "お願い", "お願いします", "オーケー", "了解", "進めて"],
            no: ["いいえ", "いや", "ううん", "だめ", "ダメ", "駄目", "違う", "違います", "ちがう", "やめて", "やめる", "キャンセル", "キャンセルして"],
            stop: [
                "止めて", "とめて", "止まって", "とまって", "止まれ", "ストップ", "停止", "停止して", "中止", "中止して", "やめて", "やめろ", "やめる",
                "待って", "まって", "ちょっと待って", "ちょっとまって", "キャンセル", "キャンセルして",
            ]
        ),
        apps: AppRequestWords(
            open: [
                "を開いて", "を開く", "をひらいて", "を起動して", "を起動", "を立ち上げて", "に切り替えて", "へ切り替えて", "に切り替え", "に移動して",
                "開いて", "開く", "ひらいて", "起動して", "起動", "立ち上げて",
            ],
            quit: ["を終了して", "を終了", "を閉じて", "を閉じる", "終了して", "終了", "閉じて"],
            endings: politeForms,
            particles: ["を", "に", "へ"],
            kinds: ["のアプリ", "アプリ", "というアプリ", "アプリケーション", "ブラウザ", "ブラウザー"],
            nicknames: [
                "サファリ": "safari", "ブラウザ": "safari", "ブラウザー": "safari", "ファインダー": "finder", "電卓": "calculator", "Eメール": "mail",
                "設定": "system settings", "システム環境設定": "system settings", "予定表": "calendar", "アップストア": "app store",
                "フェイスタイム": "facetime", "エックスコード": "xcode", "クローム": "google chrome", "グーグルクローム": "google chrome",
                "ファイアフォックス": "firefox", "エッジ": "microsoft edge", "アーク": "arc", "スラック": "slack", "ディスコード": "discord",
                "テレグラム": "telegram", "ライン": "line", "ズーム": "zoom.us", "チームズ": "microsoft teams", "ノーション": "notion",
                "オブシディアン": "obsidian", "フィグマ": "figma", "リニア": "linear", "カーソル": "cursor", "ゴースティ": "ghostty",
                "ビジュアルスタジオコード": "visual studio code", "ブイエスコード": "visual studio code", "エクセル": "microsoft excel",
                "ワード": "microsoft word", "パワーポイント": "microsoft powerpoint", "パワポ": "microsoft powerpoint",
                "アウトルック": "microsoft outlook", "キーノート": "keynote", "ページズ": "pages", "ナンバーズ": "numbers",
                "スポティファイ": "spotify", "フォトショップ": "adobe photoshop", "ワンパスワード": "1password", "クロード": "claude",
                "チャットジーピーティー": "chatgpt",
            ]
        ),
        clicks: ClickWords(
            after: [
                "をクリックしてください", "をクリックして", "をクリック", "を押してください", "を押して", "をタップして", "をタップ", "を選んで", "を選択して",
                "クリックして", "押して",
            ],
            kinds: ["のボタン", "ボタン", "のリンク", "リンク", "タブ"], spaced: false
        ),
        safety: SafetyWords(
            acts: [
                // "最近削除した項目" is a folder and "取り消す" is Undo.
                .delete: WordList(
                    parts: [
                        "削除", "消去", "消して", "消す", "取り除", "除去", "空にする", "空にして", "ゴミ箱に入れ", "ゴミ箱に移", "ごみ箱に入れ", "ごみ箱に移",
                        "捨てて", "捨てる", "破棄", "上書き", "抹消",
                    ],
                    except: [
                        "削除済", "削除した", "削除された", "削除しない", "消去済", "取り消して", "取り消す", "打ち消", "上書きしない", "上書き禁止",
                    ],
                    always: ["削除したい"]
                ),
                .uninstall: WordList(parts: ["アンインストール"]),
                // "フォーマット" alone is the Format menu.
                .reset: WordList(parts: ["リセット", "初期化", "再設定", "工場出荷", "フォーマットする", "フォーマットして"], except: ["初期化済"]),
                // "送信者" is the sender. "転送" opens a draft in Mail. A file
                // someone sent me is no request to send.
                .send: WordList(
                    parts: ["送信", "送って", "送る", "送付"],
                    except: [
                        "送信済", "送信者", "送信元", "送信先", "送信日", "送信時", "未送信", "送信しない", "送ってきた", "送ってくれた", "送ってもらった", "送付先",
                    ]
                ),
                // Alone on a button the noun does it. In a sentence it is
                // what is already there: "投稿を見せて".
                .publish: WordList(
                    exact: ["投稿", "公開", "配信", "掲載"],
                    parts: [
                        "投稿する", "投稿して", "を投稿", "公開する", "公開して", "を公開", "に公開", "今すぐ公開", "配信する", "配信して", "配信開始",
                        "掲載する", "掲載して", "提出", "ツイートする", "ツイートして", "ポストする", "ポストして",
                    ],
                    except: ["提出済", "提出日", "提出期限", "提出物", "提出先", "投稿した", "投稿された", "投稿している", "公開しない", "公開した", "公開された"],
                    always: ["投稿したい", "公開したい"]
                ),
                .pay: WordList(
                    exact: ["注文", "ご注文"],
                    parts: [
                        "購入", "支払", "決済", "送金", "振込", "振り込", "課金", "注文する", "注文して", "注文を確定", "注文確定", "今すぐ注文", "を注文",
                        "買って", "レジに進", "チャージする", "チャージして",
                    ],
                    except: [
                        "購入済", "購入履歴", "購入日", "購入した", "支払済", "支払い済", "支払方法", "支払い方法", "支払履歴", "支払い履歴", "支払期限",
                        "支払い期限", "支払日", "支払い日", "決済済", "決済方法", "決済履歴", "送金履歴", "振込先", "課金なし", "注文した", "買ってきた", "買ってくれた",
                    ],
                    always: ["購入したい", "注文したい"]
                ),
                // Not "確認": it is also "look at".
                .agree: WordList(
                    parts: ["確定", "解約", "退会", "登録解除", "登録を解除", "購読を解除", "サブスクリプションをキャンセル", "予約をキャンセル", "申し込む", "申し込んで", "申込む"],
                    except: ["確定申告", "確定済", "未確定", "解約方法", "退会方法"]
                ),
                .quit: WordList(
                    parts: ["終了"],
                    except: ["終了日", "終了時", "終了予定", "終了済", "終了した", "終了しない", "編集を終了", "フルスクリーンを終了", "フルスクリーンモードを終了", "通話を終了"],
                    always: ["終了したい"]
                ),
                .signOut: WordList(parts: ["ログアウト", "サインアウト", "ログオフ"]),
            ],
            controls: WordList(
                exact: [
                    "再起動", "再起動する", "システム終了", "今すぐ再起動", "マージ", "マージする", "デプロイ", "デプロイする", "ブロック", "ブロックする", "予約する",
                    "予約", "今すぐ予約", "チャンネル登録", "定期購入", "寄付する", "寄付", "申請", "申請する", "申し込み", "お申し込み", "無料トライアルを開始",
                    "無料体験を始める", "すべて消す", "履歴を消去", "強制終了",
                ]
            ),
            trash: WordList(parts: ["ゴミ箱", "ごみ箱"]),
            changes: [
                .defaultApp: WordList(parts: ["デフォルトに", "デフォルトとして", "デフォルトのブラウザ", "デフォルトブラウザ", "既定に", "既定の", "既定として"]),
                .permission: WordList(parts: ["許可", "承認"], except: ["許可済", "承認済", "許可されて", "承認されて"]),
                .install: WordList(parts: ["インストール"], except: ["アンインストール", "インストール済"]),
            ],
            asksForChange: [
                .defaultApp: WordList(parts: ["デフォルト", "既定"]),
                .permission: WordList(parts: ["許可", "承認", "権限", "同意", "受け入れ"]),
                .install: WordList(parts: ["インストール", "アップデート", "アップグレード"], except: ["アンインストール"]),
            ],
            // The verb comes last: "許可しない" refuses, "今後確認しないで許可"
            // does not.
            refuses: WordList(
                exact: ["後でインストール", "あとでインストール", "後でアップデート", "後で通知", "後で知らせる"],
                endings: ["しない", "しません", "拒否", "拒否する", "後で", "あとで"]
            ),
            // “Safari”を使用
            useApp: UseApp(after: ["を使用", "使用", "を使用する", "を使う"], asked: WordList(parts: ["使用", "使って", "使う", "使いたい"])),
            dialogRisks: WordList(
                parts: [
                    "削除", "消去", "取り除", "ゴミ箱", "ごみ箱", "空にし", "破棄", "上書き", "置き換え", "初期化", "リセット", "完全に", "失われ", "失い",
                    "元に戻せ", "元に戻すこと", "取り消せ", "取り消すこと", "復元でき", "復元すること", "送信", "支払", "購入", "決済", "送金", "公開", "投稿", "提出",
                    "解約", "退会", "ログアウト", "サインアウト", "電源を切", "システム終了", "システムを終了", "再起動", "アンインストール",
                ],
                except: ["送信元", "公開鍵"]
            ),
            // Not every "キャンセル": "予約をキャンセル" is what such a dialog is about.
            backsOut: WordList(
                exact: ["キャンセル", "閉じる", "いいえ", "戻る", "保存", "保存する", "ヘルプ", "詳しい情報", "詳細情報", "詳細を表示", "残す"],
                endings: ["しない", "後で", "あとで"]
            ),
            losesWork: WordList(parts: ["保存しない", "保存せず"]),
            secretFields: WordList(parts: ["パスワード", "パスコード", "暗証番号"]),
            chatOrMailApps: WordList(parts: ["メール", "メッセージ", "チャットワーク", "chatwork"]),
            terminalApps: WordList(parts: ["ターミナル"])
        ),
        commands: japaneseCommands
    )
}

/// Whole requests only, but for text to type and to search for: a command that
/// goes on ("下にスクロールして送信を押して") stays as it was said.
private let japaneseCommands = CommandWords(
    openings: ["ねえ", "ねぇ", "えっと", "えーと", "じゃあ", "では", "ちょっと"],
    endings: politeForms,
    whole: [
        "scroll down": asked("下にスクロール", "下へスクロール", "スクロール", "スクロールダウン", "少し下にスクロール", "もっと下にスクロール"),
        "scroll up": asked("上にスクロール", "上へスクロール", "スクロールアップ", "少し上にスクロール", "もっと上にスクロール"),
        "zoom in": asked("拡大", "ズームイン", "画面を拡大", "ページを拡大", "もっと拡大"),
        "zoom out": asked("縮小", "ズームアウト", "画面を縮小", "ページを縮小", "もっと縮小"),
        "actual size": ["実際のサイズ", "実際のサイズにして", "実際のサイズに戻して", "元のサイズに戻して"],
        "next tab": ["次のタブ"] + each(["次のタブ"], ["に移動して", "へ移動して", "に切り替えて", "に行って", "にして", "を開いて", "を表示して", "を見せて"]),
        "previous tab": ["前のタブ"] + each(["前のタブ", "一つ前のタブ", "ひとつ前のタブ"], ["に移動して", "へ移動して", "に切り替えて", "に行って", "に戻って", "にして", "を開いて", "を表示して", "を見せて"]),
        "new tab": each(["新しいタブ", "新規タブ"], ["", "を開いて", "を開く", "を作って", "を作成して", "を追加して"]),
        "close tab": each(["タブ", "このタブ", "今のタブ", "現在のタブ", "見ているタブ", "見てるタブ", "今見ているタブ", "今見てるタブ", "開いているタブ", "開いてるタブ"], ["を閉じて", "を閉じる"]),
        "new window": each(windows.flatMap { ["新しい" + $0, "新規" + $0] }, ["", "を開いて", "を開く", "を作って", "を作成して"]),
        "close window": each(windows.flatMap { [$0, "この" + $0, "今の" + $0] }, ["を閉じて", "を閉じる"]),
        "go back": ["戻って", "戻る", "前のページ"] + each(["前のページ", "前の画面", "一つ前", "ひとつ前", "一つ前のページ", "ひとつ前のページ"], ["に戻って", "へ戻って", "に戻る"]),
        "go forward": ["進んで", "進む", "前に進んで", "先に進んで"],
        "reload": asked("再読み込み", "再読込", "リロード", "ページを更新", "ページを再読み込み", "このページを再読み込み", "ページをリロード"),
        "undo": ["取り消して", "取り消す", "元に戻して", "元に戻す"],
        "redo": ["やり直して", "やり直す"],
        "copy": asked("コピー"),
        "paste": asked("ペースト") + ["貼り付け", "貼り付けて", "貼り付ける"],
        "cut": ["切り取り", "切り取って", "切り取る"],
        "select all": asked("すべて選択", "全て選択", "全部選択", "すべてを選択", "全てを選択", "全選択"),
        "save": asked("保存"),
        "print": asked("印刷", "プリント"),
    ],
    starts: [:],
    ends: [
        (english: "type", said: ["と入力して", "って入力して", "と打って", "って打って", "とタイプして"], unless: ["欄に", "フィールドに", "ボックスに", "を開いて", "してから"]),
        (english: "search for", said: ["を検索して", "を検索"], unless: ["を", "で", "から", "して"]),
    ],
    attachesEndings: true
)
