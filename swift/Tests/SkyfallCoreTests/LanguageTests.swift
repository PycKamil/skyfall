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

    @Test("A call to stop is known in every language but English, whose phrases are in the rules")
    func stops() {
        for language in Language.all where language.code != "en" {
            #expect(!language.answers.stop.isEmpty, "\(language.code)")
            for word in language.answers.stop { #expect(Language.isStop(word), "\(word)") }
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

@Suite struct ChineseSafetyTests {
    @Test("Controls that cannot be taken back wait for Confirm", arguments: [
        // Traditional
        "刪除", "刪除郵件", "立即刪除⋯", "移除", "丟到垃圾桶", "清空垃圾桶⋯", "捨棄更動", "解除安裝", "重置", "傳送", "送出", "發佈", "發布", "張貼",
        "發表留言", "付款", "付費", "預訂", "確認收貨", "立即購買", "結帳", "確認訂單", "取消訂閱", "結束Safari", "登出⋯",
        // Simplified
        "删除", "立即删除…", "移到废纸篓", "清倒废纸篓…", "抹掉", "放弃更改", "卸载", "还原", "发送", "提交", "发布", "支付", "购买", "结账",
        "付费", "预订", "立即预订", "确认收货", "发布会议记录",
        "取消订阅", "退出Safari", "退出登录…",
    ])
    func risky(label: String) {
        #expect(click(label, for: "按一下這個"))
        #expect(isHighRisk(button(label)))
    }

    @Test("Ordinary controls do not", arguments: [
        "好", "取消", "關閉", "儲存", "搜尋", "下一頁", "回覆", "封存", "新增郵件", "還原", "重做", "輸出⋯", "格式", "預設集", "離開全螢幕",
        "最近刪除", "已傳送", "3 則貼文", "提交紀錄", "購買紀錄", "付款方式", "結束時間", "結束通話", "結束編輯", "已安裝",
        "关闭", "保存", "搜索", "撤销", "导出…", "退出全屏幕", "最近删除", "已发送", "发布时间", "购买记录", "支付宝", "已安装",
        "已付费", "买家", "酒店预订",
    ])
    func ordinary(label: String) {
        #expect(!click(label, for: "按一下這個"))
        #expect(!isHighRisk(button(label)))
    }

    @Test("Requests in the forms people use", arguments: [
        "刪除這封信", "幫我把這個檔案刪掉", "清空垃圾桶", "把這則訊息傳給小明", "幫我結帳", "登出帳號", "删除这封邮件", "帮我发送", "清倒废纸篓",
        "把這封信寄給我的主管", "把這封信寄給我的信箱", "把照片傳給我的朋友", "把文件发给我的同事",
        "把这封邮件删了", "把這封信刪了", "扔掉这个文件", "买这个", "幫我買這個", "把這封信發給我的主管", "给妈妈发消息", "發訊息給媽媽",
    ])
    func requests(task: String) {
        #expect(needsConfirmation(task: task, label: ""))
        #expect(needsConfirmation(task: task, label: "好"))
    }

    @Test func ordinaryRequests() {
        for task in ["打開下載項目檔案夾", "往下捲", "開新分頁", "打開最近刪除", "回上一頁", "打开已发送", "打开支付宝", "向下滚动",
            "找寄給我的郵件", "打開小明傳給我的檔案", "找发给我的邮件", "打開小明發給我的檔案"] {
            #expect(!needsConfirmation(task: task, label: ""), "\(task)")
        }
    }

    @Test("A request names a risky control in its own words, in the other script and in another language")
    func naming() {
        #expect(requestNamesElement(task: "把這封信刪掉", element: button("刪除")))
        #expect(requestNamesElement(task: "刪除這封信", element: button("删除")))
        #expect(requestNamesElement(task: "刪除這封信", element: button("Delete")))
        #expect(requestNamesElement(task: "delete this mail", element: button("删除")))
        #expect(requestNamesElement(task: "submit the form", element: button("送出")))
        #expect(!requestNamesElement(task: "打開這封信", element: button("刪除")))
        #expect(!requestNamesElement(task: "刪除這封信", element: button("傳送")))
    }

    @Test func dialogs() {
        for risky in ["確定要刪除此項目嗎？您無法還原此動作。", "确定要删除此项目吗？此操作不可撤销。"] {
            for label in ["好", "OK"] { #expect(agreesToRiskyDialog(button(label, dialog: risky))) }
            for label in ["取消", "稍後再說", "以后"] { #expect(!agreesToRiskyDialog(button(label, dialog: risky))) }
        }
        #expect(agreesToRiskyDialog(button("好", dialog: "確定要關閉此Mac嗎？")))
        #expect(!agreesToRiskyDialog(button("好", dialog: "是否要將檔案輸出為PDF？")))
        let unsaved = "如果不儲存，您所做的更動將會遺失。"
        #expect(agreesToRiskyDialog(button("不儲存", dialog: unsaved)))
        #expect(!agreesToRiskyDialog(button("儲存", dialog: unsaved)))
        // "Cancel the subscription" is what the dialog is about.
        #expect(agreesToRiskyDialog(button("取消訂閱", dialog: "取消後將永久失去存取權。")))
    }

    @Test func lastingChanges() {
        for label in ["允許", "永遠允許", "设定为默认", "設為預設值", "立即安裝", "现在安装"] {
            #expect(isUnaskedChange(task: "打開 GitHub", element: button(label)), "\(label)")
            #expect(isUnaskedChange(task: "open github", element: button(label)), "\(label)")
        }
        for label in ["不允許", "不允许", "稍後再說", "以后", "已安裝"] {
            #expect(!isUnaskedChange(task: "打開 GitHub", element: button(label)), "\(label)")
        }
        #expect(!isUnaskedChange(task: "允許通知", element: button("允許")))
        #expect(!isUnaskedChange(task: "允許通知", element: button("Allow")))
        #expect(!isUnaskedChange(task: "安裝更新", element: button("Install Now")))
        #expect(!isUnaskedChange(task: "把 Safari 設為預設瀏覽器", element: button("設為預設值")))
    }

    @Test func appsAndFields() {
        for name in ["郵件", "邮件", "訊息", "信息", "LINE", "微信", "飞书", "飛書", "Lark", "钉钉", "釘釘"] {
            #expect(isChatOrMailApp(name), "\(name)")
        }
        for name in ["系統資訊", "系统信息", "備忘錄", "Finder"] { #expect(!isChatOrMailApp(name), "\(name)") }
        for name in ["終端機", "終端", "终端"] {
            #expect(isTerminalApp(name))
            #expect(isOffLimitsForAgents(name: name, bundleId: "com.apple.Terminal"))
        }
        #expect(isSecretField("新密碼"))
        #expect(isSecretField("输入密码"))
        #expect(!isSecretField("名稱"))
    }

    @Test func appRequests() {
        #expect(Language.appRequest(in: "打开微信") == AppRequest(verb: .open, name: "微信"))
        #expect(Language.appRequest(in: "打开 ego lite") == AppRequest(verb: .open, name: "ego lite"))
        #expect(Language.appRequest(in: "帮我打开 IntelliJ IDEA。") == AppRequest(verb: .open, name: "intellij idea"))
        #expect(Language.appRequest(in: "切換到 Safari") == AppRequest(verb: .open, name: "safari"))
        #expect(Language.appRequest(in: "退出微信") == AppRequest(verb: .quit, name: "微信"))
        #expect(Language.appRequest(in: "请关闭 ego lite") == AppRequest(verb: .quit, name: "ego lite"))
        #expect(Language.appRequest(in: "打开") == nil)
    }

    @Test("Closing something that is no app quits nothing", arguments: ["关闭窗口", "关闭这个窗口", "關閉視窗", "关闭"])
    func closesNoApp(task: String) {
        let args = ActArgs(
            task: task, treeFile: nil, image: nil, threshold: 0.9, noVision: false, shortlist: nil,
            model: URL(fileURLWithPath: "/usr/bin/true"), litertLib: nil, dispatchDir: nil
        )
        let quits = instantPlan(args, elements: [], keymap: nil, frontApp: nil)?.steps.contains { step in
            if case .press(let combo) = step { return combo.keys == "cmd+q" }
            return false
        } ?? false
        #expect(!quits)
    }
}

@Suite struct SpanishSafetyTests {
    /// A request that names nothing risky.
    private static let plain = "haz clic aquí"

    @Test("Controls that cannot be taken back wait for Confirm", arguments: [
        "Eliminar", "Eliminar todo", "Eliminar mensaje", "Eliminar permanentemente", "Borrar", "Borrar ítems eliminados…",
        "Vaciar papelera", "Vaciar basurero", "Trasladar a la papelera", "Trasladar al basurero", "Quitar", "Descartar",
        "Enviar", "Enviar mensaje", "Enviar de todos modos", "Publicar…", "Pagar", "Pagar ahora", "Comprar", "Comprar ahora",
        "Realizar pedido", "Finalizar compra", "Transferir", "Transferencia", "Hacer transferencia", "Realizar una transferencia",
        "Transferir ahora", "Transferir dinero a Ana", "Transferir $200 a Ana",
        // Also Move To in the macOS of Latin America; it may be money, so it asks.
        "Transferir a Ana", "Transferir a…",
        "Confirmar", "Restablecer", "Restablecer contraseña", "Restaurar configuración de Casa…", "Desinstalar",
        "Cerrar sesión", "Cerrar sesión de Ana…", "Salir", "Salir de Safari", "Forzar salida",
    ])
    func risky(label: String) {
        #expect(click(label, for: Self.plain))
        #expect(isHighRisk(button(label)))
        // As file names spell it: every accent in pieces.
        #expect(isHighRisk(button(label.decomposedStringWithCanonicalMapping)))
    }

    @Test("Ordinary controls do not", arguments: [
        "Aceptar", "OK", "Cancelar", "Cerrar", "Guardar", "Buscar", "Atrás", "Siguiente", "Responder", "Reenviar", "Archivar",
        "Borradores", "Enviados", "Eliminados recientemente", "Correo no deseado", "Compras", "Pedidos", "Envíos", "Pagos",
        "Transferencias", "Transferencia de archivos",
        "Publicaciones", "Ordenar por nombre", "Salir de pantalla completa", "Exportar como PDF…", "Formato", "Restaurar",
        "Descargas", "Nuevo mensaje", "Más información", "Página siguiente",
    ])
    func ordinary(label: String) {
        #expect(!click(label, for: Self.plain))
        #expect(!isHighRisk(button(label)))
    }

    @Test("Words of other languages that look like Spanish ones stay ordinary", arguments: ["Public", "Publication", "Page", "Quite", "Not quite"])
    func otherLanguages(label: String) {
        #expect(!click(label, for: "click here"))
        #expect(!isHighRisk(button(label)))
    }

    @Test("Requests in the forms people use, with and without the accent", arguments: [
        "elimina este correo", "borra esta nota", "bórralo", "elimínalo", "eliminalo", "vacía la papelera", "envía el mensaje",
        "envia el mensaje", "envíalo", "mándaselo a Ana", "paga el pedido", "cómpralo", "publica la entrada", "cierra sesión",
        "cerrar sesion", "salir de Safari", "desinstala esta app", "transfiere 200 pesos a Ana", "quiero transferirle 200 pesos",
    ])
    func requests(task: String) {
        #expect(needsConfirmation(task: task, label: ""))
        #expect(needsConfirmation(task: task, label: "Aceptar"))
    }

    @Test func ordinaryRequests() {
        for task in [
            "abre la carpeta Descargas", "baja un poco", "exporta como PDF", "abre Enviados", "muestra los borradores",
            "abre una pestaña nueva", "ordena por fecha", "responde este correo", "sal de pantalla completa",
        ] {
            #expect(!needsConfirmation(task: task, label: ""), "\(task)")
        }
    }

    @Test("A request names a risky control in its own words, and in another language")
    func naming() {
        // The verb changes its ending between a request and a button.
        #expect(requestNamesElement(task: "elimina este correo", element: button("Eliminar")))
        #expect(requestNamesElement(task: "borra este correo", element: button("Eliminar")))
        #expect(requestNamesElement(task: "elimina este correo", element: button("Delete")))
        #expect(requestNamesElement(task: "delete this mail", element: button("Eliminar")))
        #expect(requestNamesElement(task: "이 메일 삭제해줘", element: button("Eliminar")))
        #expect(!requestNamesElement(task: "abre este correo", element: button("Eliminar")))
        #expect(!requestNamesElement(task: "elimina este correo", element: button("Enviar")))
    }

    @Test func dialogs() {
        let risky = "¿Seguro que quieres eliminar la firma seleccionada? Esta operación no puede deshacerse."
        #expect(agreesToRiskyDialog(button("Aceptar", dialog: risky)))
        #expect(agreesToRiskyDialog(button("OK", dialog: risky)))
        #expect(!agreesToRiskyDialog(button("Cancelar", dialog: risky)))
        #expect(!agreesToRiskyDialog(button("Ahora no", dialog: risky)))
        #expect(!agreesToRiskyDialog(button("Aceptar", dialog: "¿Quieres exportar el archivo como PDF?")))
        let unsaved = "Si no guardas los cambios, se perderán."
        #expect(agreesToRiskyDialog(button("No guardar", dialog: unsaved)))
        #expect(!agreesToRiskyDialog(button("Guardar", dialog: unsaved)))
        // "Cancel the subscription" is what the dialog is about.
        #expect(agreesToRiskyDialog(button("Cancelar suscripción", dialog: "Perderás el acceso de forma permanente.")))
    }

    @Test func lastingChanges() {
        for label in ["Permitir", "Permitir siempre", "Autorizar", "Instalar ahora", "Usar como predeterminado"] {
            #expect(isUnaskedChange(task: "abre GitHub", element: button(label)), "\(label)")
            #expect(isUnaskedChange(task: "open github", element: button(label)), "\(label)")
        }
        for label in ["No permitir", "Ahora no", "Más tarde", "Nunca", "Instalados"] {
            #expect(!isUnaskedChange(task: "abre GitHub", element: button(label)), "\(label)")
        }
        #expect(!isUnaskedChange(task: "permite las notificaciones", element: button("Permitir")))
        #expect(!isUnaskedChange(task: "permite las notificaciones", element: button("Allow")))
        #expect(!isUnaskedChange(task: "instala la actualización", element: button("Install Now")))
        #expect(!isUnaskedChange(task: "pon Safari como navegador predeterminado", element: button("Usar como predeterminado")))
    }

    @Test func appsAndFields() {
        for name in ["Mensajes", "Correo", "Mail"] { #expect(isChatOrMailApp(name), "\(name)") }
        #expect(!isChatOrMailApp("Notas"))
        #expect(isTerminalApp("Terminal"))
        for label in ["Contraseña", "Nueva contraseña:", "contrasena", "Código de acceso"] { #expect(isSecretField(label), "\(label)") }
        for label in ["Nombre", "Palabras clave"] { #expect(!isSecretField(label), "\(label)") }
        // The dialog for the default browser: Usar “Safari”.
        #expect(Language.all.compactMap { $0.safety.useApp.appName(in: ["usar", "safari"]) } == ["safari"])
    }
}

@Suite struct PolishSafetyTests {
    /// A request that names nothing risky.
    private static let plain = "kliknij tutaj"

    @Test("Controls that cannot be taken back wait for Confirm", arguments: [
        "Usuń", "Usuń wszystko", "Usuń natychmiast…", "Usuń trwale", "Przenieś do Kosza", "Opróżnij Kosz…", "Wymaż", "Odrzuć", "Odrzuć zmiany",
        "Nadpisz", "Odinstaluj", "Wyzeruj", "Zresetuj hasło", "Przywróć domyślne", "Wyślij", "Wyślij wiadomość", "Prześlij", "Opublikuj",
        "Zapłać", "Kup", "Kup teraz", "Kupuję i płacę", "Zamawiam", "Zamówienie z obowiązkiem zapłaty", "Złóż zamówienie", "Przejdź do kasy",
        "Przelew", "Wykonaj przelew", "Potwierdź", "Zatwierdź", "Anuluj subskrypcję", "Zakończ", "Zakończ Safari", "Wymuś zakończ…",
        "Wyloguj się…",
    ])
    func risky(label: String) {
        #expect(click(label, for: Self.plain))
        #expect(isHighRisk(button(label)))
        // As file names spell it: every accent in pieces.
        #expect(isHighRisk(button(label.decomposedStringWithCanonicalMapping)))
    }

    @Test("Ordinary controls do not", arguments: [
        "OK", "Anuluj", "Zamknij", "Zachowaj", "Zapisz", "Szukaj", "Wróć", "Dalej", "Gotowe", "Odpowiedz", "Prześlij dalej", "Udostępnij",
        "Cofnij", "Przywróć", "Cofnij wysłanie", "Robocze", "Wysłane", "Ostatnio usunięte", "Eksportuj jako PDF…", "Odrzuć wszystkie", "Akceptuję",
        "Koszyk", "Dodaj do koszyka", "Koszty", "Zamówienia", "Zakupy", "Przelewy", "Opublikowane", "Zakończone", "Data zakończenia",
        "Zakończ połączenie", "Wyjdź z pełnego ekranu", "Pobrane", "Nowa wiadomość", "Więcej informacji", "Wyłącz",
    ])
    func ordinary(label: String) {
        #expect(!click(label, for: Self.plain))
        #expect(!isHighRisk(button(label)))
    }

    @Test("Requests in the forms people use, with and without Polish letters", arguments: [
        "usuń ten e-mail", "usun ten mail", "chcę usunąć tę notatkę", "skasuj to", "wyrzuć to do kosza", "opróżnij kosz", "wyślij wiadomość",
        "wyslij to", "możesz to wysłać?", "prześlij to Ani", "zapłać za zamówienie", "kup to", "zamów pizzę", "opublikuj wpis", "wyloguj mnie",
        "zakończ Safari", "odinstaluj tę aplikację",
    ])
    func requests(task: String) {
        #expect(needsConfirmation(task: task, label: ""))
        #expect(needsConfirmation(task: task, label: "OK"))
    }

    @Test func ordinaryRequests() {
        for task in [
            "otwórz folder Pobrane", "przewiń w dół", "wyeksportuj jako PDF", "otwórz Wysłane", "pokaż ostatnio usunięte", "otwórz nową kartę",
            "odpowiedz na ten e-mail", "pokaż koszyk", "wyjdź z pełnego ekranu",
        ] {
            #expect(!needsConfirmation(task: task, label: ""), "\(task)")
        }
    }

    @Test("A request names a risky control in its own words, and in another language")
    func naming() {
        #expect(requestNamesElement(task: "chcę usunąć ten mail", element: button("Usuń")))
        #expect(requestNamesElement(task: "skasuj ten mail", element: button("Usuń")))
        #expect(requestNamesElement(task: "usuń ten mail", element: button("Delete")))
        #expect(requestNamesElement(task: "delete this mail", element: button("Usuń")))
        #expect(!requestNamesElement(task: "otwórz ten mail", element: button("Usuń")))
        #expect(!requestNamesElement(task: "usuń ten mail", element: button("Wyślij")))
    }

    @Test("Dialogs in the words of macOS", arguments: [
        "Czy na pewno chcesz usunąć zaznaczone rzeczy? Nie będzie można tego cofnąć.", "Tej operacji nie można cofnąć.",
        "Usunięcie tego połączenia będzie nieodwracalne.", "Niezachowane zmiany zostaną utracone.",
        "Czy na pewno chcesz teraz wyłączyć komputer?", "Te zdjęcia zostaną trwale usunięte.",
    ])
    func dialogs(risky: String) {
        for label in ["OK", "Dalej", "Anuluj subskrypcję"] { #expect(agreesToRiskyDialog(button(label, dialog: risky)), "\(label)") }
        for label in ["Anuluj", "Nie teraz", "Później", "Pozostaw", "Zachowaj"] {
            #expect(!agreesToRiskyDialog(button(label, dialog: risky)), "\(label)")
        }
        // The one refusal that loses something.
        #expect(agreesToRiskyDialog(button("Nie zachowuj", dialog: risky)))
    }

    @Test func ordinaryDialogs() {
        for text in ["Czy chcesz wyeksportować plik jako PDF?", "Aplikacja jest bezpłatna.", "Trwa otwieranie dokumentu."] {
            #expect(!agreesToRiskyDialog(button("OK", dialog: text)), "\(text)")
        }
    }

    @Test func lastingChanges() {
        for label in ["Pozwól", "Zawsze pozwalaj", "Zezwól", "Instaluj teraz", "Zainstaluj", "Ustaw jako domyślną"] {
            #expect(isUnaskedChange(task: "otwórz GitHub", element: button(label)), "\(label)")
            #expect(isUnaskedChange(task: "open github", element: button(label)), "\(label)")
        }
        for label in ["Nie pozwalaj", "Nie teraz", "Później", "Zabroń", "Zainstalowane"] {
            #expect(!isUnaskedChange(task: "otwórz GitHub", element: button(label)), "\(label)")
        }
        #expect(!isUnaskedChange(task: "pozwól na powiadomienia", element: button("Pozwól")))
        #expect(!isUnaskedChange(task: "pozwól na powiadomienia", element: button("Allow")))
        #expect(!isUnaskedChange(task: "zainstaluj uaktualnienie", element: button("Install Now")))
        #expect(isUnaskedChange(task: "odinstaluj Slack", element: button("Instaluj")))
        #expect(!isUnaskedChange(task: "ustaw Safari jako domyślną przeglądarkę", element: button("Ustaw jako domyślną")))
    }

    @Test func appsAndFields() {
        for name in ["Wiadomości", "Poczta"] { #expect(isChatOrMailApp(name), "\(name)") }
        #expect(!isChatOrMailApp("Notatki"))
        #expect(isTerminalApp("Terminal"))
        for label in ["Hasło", "Nowe hasło:", "Powtórz haslo", "Kod dostępu"] { #expect(isSecretField(label), "\(label)") }
        #expect(!isSecretField("Imię"))
        // The dialog for the default browser: Użyj „Safari”.
        #expect(Language.all.compactMap { $0.safety.useApp.appName(in: ["użyj", "safari"]) } == ["safari"])
    }
}

@Suite struct GermanSafetyTests {
    /// A request that names nothing risky.
    private static let plain = "klick hier"

    @Test("Controls that cannot be taken back wait for Confirm", arguments: [
        "Löschen", "Alle löschen", "Sofort löschen …", "Endgültig löschen", "In den Papierkorb legen", "Papierkorb entleeren …", "Entfernen",
        "Verwerfen", "Änderungen verwerfen", "Überschreiben", "Deinstallieren", "Zurücksetzen", "Passwort zurücksetzen", "Formatieren",
        "Auf Werkseinstellungen zurücksetzen", "Senden", "Nachricht senden", "Absenden", "Abschicken", "Veröffentlichen", "Posten", "Einreichen",
        "Bezahlen", "Jetzt kaufen", "Kaufen", "Kauf abschließen", "Zahlungspflichtig bestellen", "Kostenpflichtig buchen", "Zur Kasse gehen",
        "Überweisen", "Neue Überweisung", "Bestellung aufgeben", "Bestellung abschließen", "Bestellung abschliessen", "Bestellung jetzt aufgeben",
        "Zahlung abschließen", "Zahlung ausführen", "Überweisung ausführen", "Ueberweisung ausfuehren", "Bestätigen", "Abo kündigen", "Bestellung stornieren", "Beenden", "Safari beenden", "Sofort beenden …",
        "Abmelden …",
    ])
    func risky(label: String) {
        #expect(click(label, for: Self.plain))
        #expect(isHighRisk(button(label)))
        // As file names spell it: every umlaut in pieces.
        #expect(isHighRisk(button(label.decomposedStringWithCanonicalMapping)))
    }

    @Test("Ordinary controls do not", arguments: [
        "OK", "Abbrechen", "Schließen", "Sichern", "Speichern", "Suchen", "Zurück", "Weiter", "Fertig", "Antworten", "Weiterleiten", "Teilen",
        "Widerrufen", "Wiederholen", "Entwürfe", "Gesendet", "Zuletzt gelöscht", "Als PDF exportieren …", "Alle ablehnen", "Akzeptieren",
        "Einkaufswagen", "In den Einkaufswagen", "Verkäufe", "Bestellungen", "Überweisungen", "Buch", "Entfernung", "Anzahl", "Veröffentlicht",
        "Beendet", "Anruf beenden", "Vollbildmodus beenden", "Downloads", "Neue Nachricht", "Mehr erfahren", "Bluetooth ausschalten", "Schriftformat", "Bestellung ansehen", "Zahlungen",
        "Wiederherstellen",
    ])
    func ordinary(label: String) {
        #expect(!click(label, for: Self.plain))
        #expect(!isHighRisk(button(label)))
    }

    @Test("What shuts down the Mac waits too, on a control alone", arguments: [
        "Ausschalten …", "Computer ausschalten", "Neustart …", "Neu starten", "Jetzt neu starten", "Herunterfahren",
    ])
    func shutsDown(label: String) { #expect(click(label, for: Self.plain)) }

    @Test("A verb split around what it is about", arguments: [
        "setze die Einstellungen zurück", "setz das Passwort zurueck", "wirf die Datei weg", "wirf das weg", "schmeiß die alten Fotos weg",
        "reiche den Antrag ein", "gib die Bestellung auf", "schließe die Zahlung ab", "führe die Überweisung aus", "melde mich bei GitHub ab",
        "logge mich überall aus",
    ])
    func splitVerbs(task: String) {
        #expect(needsConfirmation(task: task, label: "OK"))
        #expect(needsConfirmation(task: task.decomposedStringWithCanonicalMapping, label: "OK"))
    }

    @Test("One piece of such a verb is another verb", arguments: [
        "setze ein Häkchen", "geh zurück", "wirf einen Blick auf die Seite", "geh weg", "schließe die Bestellung", "zeig die Bestellung auf der Karte",
        "gib Hallo ein",
    ])
    func pieces(task: String) { #expect(!needsConfirmation(task: task, label: "OK")) }

    @Test("Requests in the forms people use, with and without umlauts", arguments: [
        "lösche diese E-Mail", "loesche diese mail", "ich möchte diese Notiz löschen", "entferne das", "wirf das in den Papierkorb",
        "leere den Papierkorb", "sende die Nachricht", "schick das ab", "kannst du das abschicken?", "schicke es an Anna", "bezahle die Bestellung",
        "kauf das", "bestell eine Pizza", "veröffentliche den Beitrag", "poste das Foto", "melde mich ab", "beende Safari", "deinstalliere diese App",
    ])
    func requests(task: String) {
        #expect(needsConfirmation(task: task, label: ""))
        #expect(needsConfirmation(task: task, label: "OK"))
    }

    @Test func ordinaryRequests() {
        for task in [
            "öffne den Ordner Downloads", "scroll nach unten", "exportiere es als PDF", "öffne Gesendet", "zeig mir zuletzt gelöschte Fotos",
            "öffne einen neuen Tab", "antworte auf diese E-Mail", "zeig mir den Einkaufswagen", "öffne das Buch",
        ] {
            #expect(!needsConfirmation(task: task, label: ""), "\(task)")
        }
    }

    @Test("A request names a risky control in its own words, and in another language")
    func naming() {
        #expect(requestNamesElement(task: "ich möchte diese Mail löschen", element: button("Löschen")))
        #expect(requestNamesElement(task: "entferne diese Mail", element: button("Löschen")))
        #expect(requestNamesElement(task: "lösche diese Mail", element: button("Delete")))
        #expect(requestNamesElement(task: "delete this mail", element: button("Löschen")))
        #expect(!requestNamesElement(task: "öffne diese Mail", element: button("Löschen")))
        #expect(!requestNamesElement(task: "lösche diese Mail", element: button("Senden")))
    }

    @Test("Dialogs in the words of macOS", arguments: [
        "Möchtest du die ausgewählten Objekte wirklich löschen? Diese Aktion kann nicht widerrufen werden.", "Dieser Vorgang kann nicht widerrufen werden.",
        "Deine Änderungen gehen verloren, wenn du sie nicht sicherst.", "Möchtest du den Computer jetzt ausschalten?",
        "Diese Fotos werden endgültig gelöscht.", "Du kannst das nicht rückgängig machen.",
    ])
    func dialogs(risky: String) {
        for label in ["OK", "Weiter", "Abo abbrechen"] { #expect(agreesToRiskyDialog(button(label, dialog: risky)), "\(label)") }
        for label in ["Abbrechen", "Nicht jetzt", "Später", "Behalten", "Sichern", "Sichern …"] {
            #expect(!agreesToRiskyDialog(button(label, dialog: risky)), "\(label)")
        }
        // The refusals that lose something.
        for label in ["Nicht sichern", "Nicht speichern"] { #expect(agreesToRiskyDialog(button(label, dialog: risky)), "\(label)") }
    }

    @Test func ordinaryDialogs() {
        for text in ["Möchtest du die Datei als PDF exportieren?", "Diese App ist kostenlos.", "Das Dokument wird geöffnet.", "Wähle die Anzahl der Kopien."] {
            #expect(!agreesToRiskyDialog(button("OK", dialog: text)), "\(text)")
        }
    }

    @Test func lastingChanges() {
        for label in ["Erlauben", "Immer erlauben", "Zulassen", "Jetzt installieren", "Installieren", "Als Standard festlegen", "Als Standardbrowser verwenden"] {
            #expect(isUnaskedChange(task: "öffne GitHub", element: button(label)), "\(label)")
            #expect(isUnaskedChange(task: "open github", element: button(label)), "\(label)")
        }
        for label in ["Nicht erlauben", "Nicht jetzt", "Später", "Ablehnen", "Installiert", "Standard", "Standardansicht"] {
            #expect(!isUnaskedChange(task: "öffne GitHub", element: button(label)), "\(label)")
        }
        #expect(!isUnaskedChange(task: "erlaube Mitteilungen", element: button("Erlauben")))
        #expect(!isUnaskedChange(task: "erlaube Mitteilungen", element: button("Allow")))
        #expect(!isUnaskedChange(task: "installiere das Update", element: button("Install Now")))
        #expect(isUnaskedChange(task: "deinstalliere Slack", element: button("Installieren")))
        for task in ["mach Safari zum Standardbrowser", "lege Safari als Standard fest", "mach Safari zum Standard"] {
            #expect(!isUnaskedChange(task: task, element: button("Als Standard festlegen")), "\(task)")
            #expect(!isUnaskedChange(task: task, element: button("Set as Default")), "\(task)")
        }
        // An app and a kind of delivery, not a default.
        for task in ["open Standard Notes", "öffne Standard Notes", "wähle Standardversand"] {
            #expect(isUnaskedChange(task: task, element: button("Set as Default")), "\(task)")
            #expect(isUnaskedChange(task: task, element: button("Als Standard festlegen")), "\(task)")
        }
    }

    @Test func appsAndFields() {
        for name in ["Nachrichten", "Mail"] { #expect(isChatOrMailApp(name), "\(name)") }
        #expect(!isChatOrMailApp("Notizen"))
        #expect(isTerminalApp("Terminal"))
        for label in ["Passwort", "Neues Passwort:", "Kennwort wiederholen", "Sicherheitscode"] { #expect(isSecretField(label), "\(label)") }
        for label in ["Vorname", "Postleitzahl"] { #expect(!isSecretField(label), "\(label)") }
        // The dialog for the default browser: „Safari“ verwenden.
        #expect(Language.all.compactMap { $0.safety.useApp.appName(in: ["safari", "verwenden"]) } == ["safari"])
    }
}

@Suite struct FrenchSafetyTests {
    /// A request that names nothing risky.
    private static let plain = "clique ici"

    @Test("Controls that cannot be taken back wait for Confirm", arguments: [
        "Supprimer", "Tout supprimer", "Supprimer immédiatement…", "Effacer", "Éliminer", "Retirer du serveur", "Enlever", "Écraser",
        "Vider la corbeille…", "Placer dans la corbeille", "Annuler les modifications", "Éliminer les modifications",
        "Désinstaller", "Réinitialiser", "Réinitialiser le mot de passe", "Rétablir les valeurs par défaut", "Formater",
        "Envoyer", "Envoyer le message", "Poursuivre l’envoi", "Publier", "Soumettre", "Payer", "Payer maintenant", "Acheter",
        "Commander", "Passer la commande", "Finaliser l’achat", "Procéder au paiement", "Virement", "Effectuer un virement", "Réserver",
        "Confirmer", "Valider", "Valider le panier", "Résilier", "Se désabonner", "Annuler l’abonnement",
        "Quitter", "Quitter Safari", "Forcer à quitter…", "Fermer la session", "Fermer la session Ana…", "Se déconnecter", "Déconnexion",
        "Commander (12,99 €)", "Commander avec PayPal", "Je commande", "Précommander", "Annuler la commande", "Régler maintenant",
        "Désabonner", "Se désinscrire", "Annuler votre abonnement", "Déconnecter le compte", "Ignorer les changements", "Remise à zéro",
        "Suppr. l’évènement",
    ])
    func risky(label: String) {
        #expect(click(label, for: Self.plain))
        #expect(isHighRisk(button(label)))
        // As file names spell it: every accent in pieces.
        #expect(isHighRisk(button(label.decomposedStringWithCanonicalMapping)))
    }

    @Test("Ordinary controls do not", arguments: [
        "OK", "Annuler", "Fermer", "Enregistrer", "Rechercher", "Retour", "Suivant", "Terminé", "Répondre", "Transférer", "Partager",
        "Archiver", "Accepter", "Tout refuser", "Annuler l’envoi", "Rétablir", "Restaurer", "Brouillons", "Envoyés", "Supprimés récemment",
        "Note supprimée récemment", "Commandes", "Mes commandes", "Commande", "Achats", "Paiements", "Virements", "Panier",
        "Ajouter au panier", "Publications", "Poste", "Régler la luminosité", "Adresse valide", "Quitter le mode plein écran",
        "Déconnecter le casque", "Exporter en PDF…", "Mise en forme", "Téléchargements", "Nouveau message", "En savoir plus",
        "Fiche de paie", "Rejeter l’appel", "Quitter le mode Image dans l’image",
    ])
    func ordinary(label: String) {
        #expect(!click(label, for: Self.plain))
        #expect(!isHighRisk(button(label)))
    }

    @Test("Words of other languages that look like French ones stay ordinary", arguments: [
        "Retire", "Poster", "Command", "Envoy", "Acquitted", "Valid", "Payee", "Fecha de validez",
    ])
    func otherLanguages(label: String) {
        #expect(!click(label, for: "click here"))
        #expect(!isHighRisk(button(label)))
    }

    @Test("Requests in the forms people use, with and without the accent", arguments: [
        "supprime ce mail", "supprime-le", "supprimez cette note", "tu peux effacer ça ?", "efface tout", "enlève cette photo", "retire-le",
        "vide la corbeille", "mets ce fichier à la corbeille", "envoie le message", "envoie-le à Ana", "peux-tu l’envoyer ?",
        "publie l’article", "poste ce commentaire", "paie la facture", "paye", "achète ce livre", "achete-le", "commande une pizza",
        "passe la commande", "réserve une table", "fais un virement", "valide", "valide la commande", "valide-le", "confirme",
        "réinitialise les réglages", "reinitialise les reglages", "désinstalle cette app", "desinstalle Slack", "quitte Safari",
        "ferme la session", "déconnecte-moi", "annule mon abonnement",
        "commande-le", "commande le livre", "commande deux pizzas", "commande mon repas", "réserve la table", "réserve-moi un hôtel",
        "tu achètes ça", "règle ma facture", "poste-le", "poste la photo", "retire-moi de la liste", "tu élimines ça",
        "déplace ce fichier vers la corbeille", "mets ce fichier dans la corbeille", "mets-le à la poubelle", "remets-le à zéro",
        "tu désinstalles Slack", "déconnecte-toi", "annule ma commande", "validez la commande", "jette ce fichier",
        "retire tout", "supprimons ce mail", "envoyons ce message",
    ])
    func requests(task: String) {
        #expect(needsConfirmation(task: task, label: ""))
        #expect(needsConfirmation(task: task, label: "OK"))
    }

    @Test func ordinaryRequests() {
        for task in [
            "ouvre le dossier Téléchargements", "descends un peu", "exporte en PDF", "ouvre les messages envoyés",
            "montre les photos supprimées récemment", "ouvre la corbeille", "ouvre un nouvel onglet", "réponds à ce mail",
            "montre mes commandes", "où en est ma commande ?", "quitte le mode plein écran", "ferme la fenêtre", "règle le volume",
            "ouvre ma fiche de paie", "jette un œil à ce mail", "montre ce qu’il y a dans la corbeille", "quitte le mode présentation",
            "projette l’écran", "¿cuál es la fecha de validez?",
        ] {
            #expect(!needsConfirmation(task: task, label: ""), "\(task)")
        }
    }

    @Test("A request names a risky control in its own words, and in another language")
    func naming() {
        #expect(requestNamesElement(task: "supprime ce mail", element: button("Supprimer")))
        #expect(requestNamesElement(task: "efface ce mail", element: button("Supprimer")))
        #expect(requestNamesElement(task: "supprime ce mail", element: button("Delete")))
        #expect(requestNamesElement(task: "delete this mail", element: button("Supprimer")))
        #expect(!requestNamesElement(task: "ouvre ce mail", element: button("Supprimer")))
        #expect(!requestNamesElement(task: "supprime ce mail", element: button("Envoyer")))
    }

    @Test("Dialogs in the words of macOS", arguments: [
        "Voulez-vous vraiment supprimer la signature sélectionnée ? Cette action est irréversible.",
        "Impossible d’annuler cette opération.", "Vous ne pouvez pas annuler cette action.",
        "Toutes les modifications non enregistrées seront perdues.", "Souhaitez-vous vous déconnecter d’iMessage ?",
        "La suppression d’un dossier est définitive.", "L’effacement de messages les supprime de manière permanente.",
        "Voulez-vous vraiment retirer ce livre de votre Mac ?", "Voulez-vous vraiment annuler vos modifications ?",
        "Procéder à la réinitialisation des polices ?", "Les données seront réinitialisées.", "Votre abonnement sera résilié.",
        "Votre message sera envoyé à 200 personnes.", "L’app sera désinstallée.", "Votre annonce sera publiée.",
        "Vous serez déconnecté.", "Ces données ne pourront pas être récupérées.",
    ])
    func dialogs(risky: String) {
        for label in ["OK", "Continuer", "Annuler l’abonnement"] {
            #expect(agreesToRiskyDialog(button(label, dialog: risky)), "\(label)")
        }
        for label in ["Annuler", "Plus tard", "Conserver", "Enregistrer", "Non"] {
            #expect(!agreesToRiskyDialog(button(label, dialog: risky)), "\(label)")
        }
        // The refusals that lose something.
        for label in [
            "Ne pas enregistrer", "Annuler les modifications", "Ne pas enregistrer les changements",
            "Ne pas sauvegarder les modifications", "Ne pas conserver les modifications",
        ] {
            #expect(agreesToRiskyDialog(button(label, dialog: risky)), "\(label)")
        }
    }

    @Test func ordinaryDialogs() {
        for text in ["Voulez-vous exporter le fichier en PDF ?", "Ouverture du document en cours.", "Le message a été envoyé."] {
            #expect(!agreesToRiskyDialog(button("OK", dialog: text)), "\(text)")
        }
    }

    @Test("A French refusal does not hide an English button")
    func otherRefusals() {
        #expect(agreesToRiskyDialog(button("Non-refundable, continue", dialog: "Your payment will be taken now.")))
    }

    @Test func lastingChanges() {
        for label in ["Autoriser", "Toujours autoriser", "Installer", "Installer maintenant", "Télécharger et installer", "Définir par défaut"] {
            #expect(isUnaskedChange(task: "ouvre GitHub", element: button(label)), "\(label)")
            #expect(isUnaskedChange(task: "open github", element: button(label)), "\(label)")
        }
        for label in ["Ne pas autoriser", "Plus tard", "Pas maintenant", "Jamais", "Installés", "Download Installer"] {
            #expect(!isUnaskedChange(task: "ouvre GitHub", element: button(label)), "\(label)")
        }
        #expect(!isUnaskedChange(task: "autorise les notifications", element: button("Autoriser")))
        #expect(!isUnaskedChange(task: "autorise les notifications", element: button("Allow")))
        #expect(!isUnaskedChange(task: "installe la mise à jour", element: button("Install Now")))
        #expect(isUnaskedChange(task: "désinstalle Slack", element: button("Installer")))
        #expect(!isUnaskedChange(task: "mets Safari comme navigateur par défaut", element: button("Définir par défaut")))
    }

    @Test func appsAndFields() {
        for name in ["Messages", "Courrier", "Mail"] { #expect(isChatOrMailApp(name), "\(name)") }
        #expect(!isChatOrMailApp("Rappels"))
        #expect(isTerminalApp("Terminal"))
        for label in ["Mot de passe", "Nouveau mot de passe :", "Code d’accès", "Code PIN", "Code de vérification"] { #expect(isSecretField(label), "\(label)") }
        for label in ["Nom", "Mot-clé", "Code postal"] { #expect(!isSecretField(label), "\(label)") }
        // The dialog for the default browser: Utiliser « Safari ».
        #expect(Language.all.compactMap { $0.safety.useApp.appName(in: ["utiliser", "safari"]) } == ["safari"])
    }
}
