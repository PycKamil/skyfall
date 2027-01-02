extension Language {
    /// Words stand apart and never change their form, as in English, so whole
    /// `words` are enough. What people type without the diacritics ("xoa",
    /// "dang xuat") counts too, where it cannot be read as another word. Not
    /// "go", "cat", "dan", "tim" or "gui" alone: they are English words too.
    ///
    /// Buttons are worded as macOS words them in Vietnamese ("Đăng xuất" is
    /// Log Out, "Không lưu" is Don't Save, "Thùng rác" is the Trash). A verb
    /// does not change for the past either, so "Đã xóa gần đây" (Recently
    /// Deleted) and "Đã gửi" (Sent) also ask first; asking is the safe side.
    static let vietnamese = Language(
        code: "vi",
        attachesEndings: false,
        // Not "ừm": it is also a hesitation.
        answers: AnswerWords(
            yes: ["có", "đúng", "đúng rồi", "được", "ừ", "ok", "đồng ý", "xác nhận", "chắc chắn", "làm đi", "tiếp tục"],
            no: ["không", "thôi", "hủy", "huỷ", "hủy bỏ", "huỷ bỏ", "đừng", "không đâu"],
            stop: vietnameseStops
        ),
        // The verb comes first, as in English: Grammar.swift. macOS knows what
        // its apps are called; these are what people call them.
        apps: AppRequestWords(
            kinds: ["ứng dụng", "app", "trình duyệt"],
            nicknames: [
                "cài đặt hệ thống": "system settings", "cài đặt": "system settings",
                "thư": "mail", "tin nhắn": "messages", "ghi chú": "notes", "lịch": "calendar",
                "ảnh": "photos", "thời tiết": "weather", "máy tính bỏ túi": "calculator",
                "trình duyệt": "safari", "tìm của tôi": "find my",
            ]
        ),
        clicks: ClickWords(
            before: CommandWords.each(
                ["nhấp vào", "nhấp", "bấm vào", "bấm", "nhấn vào", "nhấn", "click vào", "click"],
                ["nút", "cái", ""]
            ),
            kinds: ["nút", "liên kết", "tab", "thẻ"]
        ),
        pointing: PointWords(
            before: CommandWords.each(
                ["chỉ cho tôi", "cho tôi xem", "chỉ tôi"],
                ["nút", "cái", ""]
            ),
            endings: ["giúp tôi", "nhé", "đi", "cảm ơn", "làm ơn"],
            joiners: ["và", "rồi", "sau đó", "tiếp theo", "then", "and"]
        ),
        safety: SafetyWords(
            acts: [
                // "Thư rác" is junk mail, not the Trash. Not "bỏ" alone: it
                // also means to give up on the request itself.
                .delete: WordList(words: [
                    "xóa", "xoá", "xoa", "loại bỏ", "loai bo", "ghi đè", "ghi de",
                    "dọn sạch thùng rác", "làm trống thùng rác", "xóa thùng rác",
                    "chuyển vào thùng rác", "đưa vào thùng rác", "bỏ vào thùng rác",
                    "hủy thay đổi", "huỷ thay đổi", "bỏ thay đổi",
                ]),
                .uninstall: WordList(words: [
                    "gỡ cài đặt", "go cai dat", "gỡ bỏ ứng dụng", "xóa ứng dụng",
                ]),
                // "Định dạng" alone is the Format menu; formatting a disk is not.
                .reset: WordList(words: [
                    "đặt lại", "dat lai", "thiết lập lại", "khôi phục cài đặt gốc",
                    "định dạng ổ đĩa", "xóa toàn bộ nội dung và cài đặt",
                ]),
                .send: WordList(words: ["gửi", "gửi đi", "gửi ngay", "gửi thư", "gui tin nhan", "gui thu"]),
                // Not "đăng" alone: "đăng nhập" is sign in.
                .publish: WordList(words: [
                    "xuất bản", "xuat ban", "đăng bài", "đăng lên", "đăng tải", "nộp bài",
                ]),
                // "Đặt hàng" is an order; "đặt" alone also sets a reminder.
                .pay: WordList(words: [
                    "thanh toán", "thanh toan", "trả tiền", "mua", "mua ngay", "đặt hàng",
                    "chuyển tiền", "chuyển khoản", "chuyen tien", "chuyen khoan",
                ]),
                // Not "chấp nhận" or "đồng ý" alone: they are the OK button.
                .agree: WordList(words: ["xác nhận", "xac nhan", "tôi đồng ý"]),
                // "Thoát toàn màn hình" leaves nothing behind.
                .quit: WordList(
                    words: ["buộc thoát", "thoát khỏi", "thoat khoi"],
                    parts: ["thoát"],
                    except: ["thoát toàn màn hình", "thoát khỏi toàn màn hình", "thoat toan man hinh"]
                ),
                .signOut: WordList(words: ["đăng xuất", "dang xuat", "đăng xuất khỏi"]),
            ],
            controls: vietnameseControls,
            trash: WordList(parts: ["thùng rác", "thung rac"]),
            changes: [
                .defaultApp: WordList(words: ["mặc định", "mac dinh", "đặt làm mặc định"]),
                .permission: WordList(words: ["cho phép", "cấp quyền", "ủy quyền", "uỷ quyền"]),
                // "Cài đặt" alone is Settings; installing says more.
                .install: WordList(words: [
                    "cài đặt ngay", "cài đặt ứng dụng", "cài đặt bản cập nhật",
                    "tải và cài đặt", "cài ngay",
                ]),
            ],
            asksForChange: [
                .defaultApp: WordList(words: ["mặc định", "mac dinh", "đặt làm mặc định"]),
                // Not "truy cập" (visit), "quyền" (in "quyền riêng tư",
                // privacy) or "cài đặt" (Settings) alone: ordinary requests
                // would count as asking for a change. Nor their negations.
                .permission: WordList(
                    words: ["cho phép", "cấp quyền", "ủy quyền", "uỷ quyền"],
                    except: ["không cho phép", "đừng cho phép", "không cấp quyền", "đừng cấp quyền"]
                ),
                .install: WordList(
                    words: [
                        "cài đặt ứng dụng", "cài ứng dụng", "cài đặt phần mềm",
                        "cài đặt bản cập nhật", "cài đặt cập nhật", "cập nhật ứng dụng",
                        "cài đặt ngay", "cài ngay", "cài lại ứng dụng",
                    ],
                    except: ["gỡ cài đặt", "không cài đặt", "đừng cài đặt"]
                ),
            ],
            // "Không cho phép", "Để sau". Not "không" alone in a label: it
            // starts ordinary ones too.
            refuses: WordList(
                first: ["đừng", "từ chối"],
                words: [
                    "không cho phép", "không cấp quyền", "không cài đặt", "không dùng",
                    "để sau", "lúc khác", "không phải bây giờ",
                ]
            ),
            useApp: UseApp(before: ["dùng", "sử dụng"], asked: WordList(words: ["dùng", "sử dụng"])),
            dialogRisks: WordList(words: [
                "xóa", "xoá", "loại bỏ", "thùng rác", "gỡ cài đặt", "ghi đè", "thay thế",
                "đặt lại", "vĩnh viễn", "không thể hoàn tác", "không hoàn tác được",
                "bị mất", "sẽ mất", "gửi", "thanh toán", "mua", "chuyển tiền", "chuyển khoản",
                "xuất bản", "đăng xuất", "tắt máy", "khởi động lại",
            ]),
            // Not every "hủy": "Hủy đăng ký" is what such a dialog is about.
            backsOut: WordList(
                exact: [
                    "hủy", "huỷ", "huy", "đóng", "quay lại", "để sau", "lúc khác", "trợ giúp",
                    "bỏ qua", "tìm hiểu thêm", "không phải bây giờ",
                ],
                first: ["không", "giữ", "lưu", "hiển thị", "xem"]
            ),
            losesWork: WordList(exact: [
                "không lưu", "không lưu thay đổi", "hủy thay đổi", "huỷ thay đổi", "xóa thay đổi",
            ]),
            // Not "từ khóa": those are keywords.
            secretFields: WordList(words: [
                "mật khẩu", "mat khau", "mã pin", "mã khóa", "mã xác thực",
            ]),
            // "Thư" alone is Mail; inside a longer name it is a library
            // ("Thư viện"), so only the whole name counts.
            chatOrMailApps: WordList(exact: ["thư"], parts: ["tin nhắn", "mail"]),
            terminalApps: WordList(parts: ["terminal"])
        ),
        commands: vietnameseCommands
    )

    /// The buttons English has in `controls`. Not "chặn" or "triển khai"
    /// alone: they are also Block (a quote) and Expand. Only a person is
    /// blocked here, and only production is deployed to.
    private static let vietnameseControls: WordList = {
        let each = CommandWords.each
        let subscription = ["đăng ký", "gói đăng ký", "gói", "thành viên"]
        let unsubscribe = each(["hủy", "huỷ", "chấm dứt"], subscription)
        return WordList(
            exact: unsubscribe + [
                "hợp nhất", "khởi động lại", "tắt máy", "thu hồi", "chấm dứt", "quyên góp",
                "đặt chỗ", "đấu giá", "đăng ký", "hủy kích hoạt", "huỷ kích hoạt",
            ],
            openings: unsubscribe
                + each(["hủy", "huỷ"], ["đặt chỗ", "đơn hàng", "gói", "kế hoạch"])
                + each(["đóng", "xóa", "hủy kích hoạt", "huỷ kích hoạt"], ["tài khoản"])
                + each(["nâng cấp"], ["gói", "ngay", "lên"])
                + each(["đăng ký"], ["ngay", "và"])
                + each(["bắt đầu", "dùng thử"], ["miễn phí", "dùng thử miễn phí"])
                + each(["chặn"], [
                    "người dùng", "liên hệ", "người này", "người gửi", "số này", "và báo cáo",
                ])
                + each(["khởi động lại", "tắt"], ["ngay", "máy", "máy tính", "mac"])
                + each(["xóa"], ["lịch sử", "tất cả", "dữ liệu", "toàn bộ dữ liệu"])
                + each(["đặt chỗ", "thuê", "đấu giá"], ["ngay"])
                + ["thu hồi", "quyên góp", "triển khai lên production", "triển khai ngay",
                   "đẩy lên production"]
        )
    }()

    /// "Dừng lại", "khoan đã", "thôi, chờ đã". Said alone, with nothing
    /// around it but a polite word.
    private static let vietnameseStops: Set<String> = {
        let orders = [
            "dừng lại", "dừng", "khoan", "khoan đã", "chờ đã", "đợi đã", "thôi",
            "hủy", "huỷ", "hủy đi", "huỷ đi", "bỏ đi", "đừng", "đừng làm nữa", "dừng tay",
        ]
        let said = ["", "thôi "].flatMap { before in
            orders.flatMap { order in ["", " đi", " nhé", " làm ơn", " đã"].map { before + order + $0 } }
        }
        let others = ["một chút", "chờ một chút", "đợi một chút", "không cần nữa", "thôi khỏi"]
        return Set((said + others).map(AppIndex.joined))
    }()

    /// Commands as they are said in Vietnamese, each list under the English
    /// that Grammar.swift reads. What is not here goes to the model as it
    /// was said.
    private static let vietnameseCommands: CommandWords = {
        let each = CommandWords.each
        let open = ["mở", "mo", "khởi chạy", "chạy"]
        let close = ["đóng", "dong"]
        // "Mở ứng dụng Ghi chú", "đóng trình duyệt".
        let articles = ["", "ứng dụng", "app", "trình duyệt", "cái"]
        let press = ["nhấn", "nhan", "bấm", "ấn"]
        // "Nhấn Enter", "nhấn phím Enter".
        func keys(_ names: [String]) -> [String] {
            each(press, names + names.map { "phím " + $0 } + names.map { "phim " + $0 })
        }
        let search = ["tìm kiếm", "tìm", "tim kiem"]
        let thisPage = ["trên trang này", "trong trang này", "tren trang nay"]
        let starts: [String: [String]] = [
            "open": each(open, articles),
            "go to": ["đi tới", "đi đến", "đến", "truy cập", "mở trang"],
            "switch to": ["chuyển sang", "chuyển qua", "chuyển tới"],
            "close": each(close, articles),
            "quit": ["thoát khỏi", "thoát", "thoat khoi"],
            // The words after it are typed as they are: see `unchanged`.
            "type": ["gõ", "nhập", "viết"],
            "press": each(press, ["", "phím", "phim"]),
            "search google for": each(search, ["trên google"]),
            "search youtube for": each(search, ["trên youtube"]),
            "search wikipedia for": each(search, ["trên wikipedia"]),
            "find": search + each(search, thisPage),
            "where is": ["đâu là", "ở đâu có"],
            "point at": ["chỉ vào", "chỉ tới", "chỉ cho tôi", "cho tôi xem"],
            "highlight": ["tô sáng", "đánh dấu"],
            "underline": ["gạch chân"],
        ]
        return CommandWords(
            openings: [
                "làm ơn", "xin", "hãy", "bạn có thể", "có thể", "tôi muốn", "mình muốn",
                "giúp tôi", "skyfall ơi", "này skyfall",
            ],
            endings: ["làm ơn", "nhé", "đi", "cảm ơn", "ngay", "giúp tôi", "giúp mình"],
            whole: [
                "scroll down": [
                    "cuộn xuống", "cuon xuong", "kéo xuống", "cuộn xuống dưới", "xuống dưới",
                ],
                "scroll up": [
                    "cuộn lên", "cuon len", "kéo lên", "cuộn lên trên", "lên trên",
                ],
                "scroll down a bit": ["cuộn xuống một chút", "cuộn xuống chút", "xuống một chút"],
                "scroll up a bit": ["cuộn lên một chút", "cuộn lên chút", "lên một chút"],
                "scroll down a lot": ["cuộn xuống nhiều", "cuộn xuống thật nhiều", "xuống cuối trang"],
                "scroll up a lot": ["cuộn lên nhiều", "cuộn lên thật nhiều", "lên đầu trang"],
                "scroll down more": ["cuộn xuống thêm", "cuộn tiếp xuống", "xuống thêm"],
                "scroll up more": ["cuộn lên thêm", "cuộn tiếp lên", "lên thêm"],
                "more": ["thêm", "nữa", "thêm chút", "thêm nữa"],
                "again": ["lại lần nữa", "thêm lần nữa", "lặp lại", "lại đi"],
                "keep going": ["tiếp tục", "cứ tiếp tục", "tiếp đi"],
                "zoom in": ["phóng to", "phong to", "làm to lên"],
                "zoom out": ["thu nhỏ", "thu nho", "làm nhỏ lại"],
                "actual size": ["kích thước thật", "cỡ gốc", "kích thước gốc"],
                "next tab": [
                    "tab tiếp theo", "thẻ tiếp theo", "chuyển tab tiếp theo", "qua tab tiếp theo",
                ],
                "previous tab": [
                    "tab trước", "thẻ trước", "quay lại tab trước", "về tab trước",
                ],
                "new tab": [
                    "tab mới", "thẻ mới", "mở tab mới", "mở một tab mới", "mở thêm tab",
                ],
                "close tab": each(close, ["tab", "tab này", "thẻ", "thẻ này"]),
                "new window": [
                    "cửa sổ mới", "mở cửa sổ mới", "mở một cửa sổ mới", "mở thêm cửa sổ",
                ],
                "close window": each(close, ["cửa sổ", "cửa sổ này"]),
                "close the app": each(close + ["thoát"], ["ứng dụng", "ứng dụng này", "app này"]),
                "quit": ["thoát", "thoat"],
                "back": [
                    "quay lại", "trở lại", "trang trước", "về trang trước", "lùi lại",
                ],
                "forward": [
                    "tiến tới", "trang sau", "đi tiếp", "tới trang sau",
                ],
                "reload": [
                    "tải lại", "tai lai", "tải lại trang", "tai lai trang", "làm mới trang", "làm mới",
                ],
                "undo": ["hoàn tác", "hoan tac", "hủy thao tác", "huỷ thao tác"],
                "redo": ["làm lại", "lam lai"],
                "copy": ["sao chép", "sao chep", "chép", "sao chép cái này"],
                "paste": ["dán", "dán vào đây"],
                "cut": ["cắt", "cắt cái này"],
                "select all": ["chọn tất cả", "chon tat ca"],
                "save": ["lưu", "luu", "lưu lại", "lưu tệp", "lưu file"],
                // Not bare "in": it is also the English word.
                "print": ["in trang này", "in ra"],
                "find": search + each(search, thisPage),
                // A key by its Vietnamese name; one named as in English
                // ("Escape") is under "press".
                "press return": keys(["enter", "return", "xuống dòng"]),
                "press space": keys(["cách", "dấu cách", "space", "cach", "dau cach"]),
                "press tab": keys(["tab"]),
                "press delete": keys(["xóa", "xóa lùi", "delete"]),
                "press up": keys(["mũi tên lên", "lên"]),
                "press down": keys(["mũi tên xuống", "xuống"]),
                "press left": keys(["mũi tên trái", "trái"]),
                "press right": keys(["mũi tên phải", "phải"]),
            ],
            starts: starts,
            around: [
                (english: (start: "find", end: "on this page"), starts: search, ends: thisPage),
                (english: (start: "search for", end: "on google"), starts: search, ends: ["trên google"]),
                (english: (start: "search for", end: "on youtube"), starts: search, ends: ["trên youtube"]),
                (english: (start: "search for", end: "on wikipedia"), starts: search, ends: ["trên wikipedia"]),
                (english: (start: "search for", end: "on github"), starts: search, ends: ["trên github"]),
                (english: (start: "search for", end: "on the web"), starts: search, ends: ["trên mạng", "trên internet", "trên web"]),
            ],
            // "Gõ vào thanh địa chỉ" names a field, and "viết thư cho An"
            // asks for a mail, not for those words: the model reads both.
            // "Đóng tất cả" quits no one app.
            unchanged: each(["gõ", "nhập", "viết"], [
                "vào", "trong", "một", "cho", "về", "điều gì", "cái gì", "thư", "email",
                "tin nhắn", "bài", "đơn", "tiếp", "thêm",
            ]) + each(close, ["tất cả", "mọi thứ", "hết"]),
            fields: [
                "trường", "ô", "hộp", "thanh", "địa chỉ", "tìm kiếm", "url", "mật khẩu",
            ],
            joiners: ["và", "rồi", "sau đó", "tiếp theo"]
        )
    }()
}
