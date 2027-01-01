import Foundation

extension Language {
    /// The article, "and", and pronouns are attached to a word ("الحذف",
    /// "احذفها"), so a stem that is in no other word is a `part`. The others
    /// are whole `words`, in each form people use.
    ///
    /// Buttons are worded as macOS words them ("خروج" is Log Out, "عدم الحفظ"
    /// is Don't Save), and as other apps do. Requests are in Standard Arabic
    /// and in what people say in Egypt and elsewhere ("ابعت", "شيل").
    static let arabic = Language(
        code: "ar",
        attachesEndings: true,
        // Not "اه", "تمام" or "طيب": they are also hesitations.
        answers: AnswerWords(
            yes: Set(spelled(["نعم", "أيوه", "أيوة", "أيوا", "أجل", "أكيد", "موافق", "موافقة", "صح", "صحيح", "أكد"])),
            no: Set(spelled(["لا", "لأ", "لاء", "كلا", "إلغاء", "ألغ", "ألغي", "الغيه", "الغيها"])),
            stop: arabicStops
        ),
        // Requests to open an app or to click are not read in Arabic yet.
        apps: AppRequestWords(kinds: []),
        clicks: ClickWords(),
        safety: SafetyWords(
            acts: [
                // "محذوفة مؤخرًا" is a folder and has another stem. "مسح" is
                // to erase, and to scan. "سلة المهملات" alone is opened.
                .delete: WordList(
                    words: spelled([
                        "أزل", "أزله", "أزلها", "أزيل", "شيل", "شيله", "شيلها", "شيلهم", "تشيل", "تشيله", "تشيلها", "أشيل",
                        "ارمي", "ارميه", "ارميها", "ارم", "تخلص من", "استبعاد", "إفراغ", "أفرغ", "فرغ", "فضي سلة", "فضي السلة",
                        "إلى سلة المهملات", "لسلة المهملات", "الكتابة فوق", "اكتب فوق",
                    ]) + changesLost,
                    parts: spelled(["حذف", "مسح", "إزالة", "في سلة المهملات"]),
                    except: spelled([
                        "تم حذف", "إلغاء الحذف", "عدم حذف", "عدم الحذف", "التراجع عن الحذف", "تراجع عن الحذف", "حذفت",
                        "تم مسح", "عدم المسح", "مسحت", "مسحوق",
                        "المسح الضوئي", "مسح ضوئي", "مسح رمز", "امسح رمز", "مسح الرمز", "امسح الرمز", "مسح كود", "مسح الكود", "مسح qr",
                        "تم إزالة", "تمت إزالة", "عدم إزالة", "عدم الإزالة",
                        "ما في سلة المهملات",
                    ])
                ),
                .uninstall: WordList(words: spelled([
                    "إلغاء التثبيت", "إلغاء تثبيت التطبيق", "إلغاء تثبيت البرنامج", "ألغ تثبيت", "ألغي تثبيت", "ألغي التثبيت",
                ])),
                // "تنسيق" is the Format menu.
                .reset: WordList(words: spelled([
                    "إعادة تعيين", "أعد تعيين", "إعادة الضبط", "إعادة ضبط", "أعد ضبط", "ضبط المصنع",
                    "استعادة الإعدادات الافتراضية", "تهيئة", "فرمت", "فورمات", "ريسيت",
                ])),
                // "ارسل" is also "he sent": not after "that". "تابعت" is "I
                // followed", "الإرسال السريع" AirDrop.
                .send: WordList(
                    words: spelled(["تبعت", "تبعته", "تبعتها", "تبعتله", "تبعتلها", "نبعت"]),
                    parts: spelled(["إرسال", "أرسل", "ترسل", "نرسل", "ابعت", "ابعث"]),
                    except: spelled([
                        "تم إرسال", "تم الإرسال", "عدم إرسال", "عدم الإرسال", "تاريخ الإرسال", "وقت الإرسال", "صوت إرسال",
                        "التراجع عن الإرسال", "تراجع عن الإرسال", "التراجع عن إرسال", "تراجع عن إرسال", "إلغاء الإرسال", "إلغاء إرسال",
                        "الإرسال السريع", "أرسلت", "الذي أرسل", "التي أرسل", "اللي أرسل", "تابعت",
                    ])
                ),
                // "نشرة" is a newsletter and "منشور" a post: whole words.
                // "تقديم" is also in "عرض تقديمي", a presentation.
                .publish: WordList(
                    exact: spelled(["تقديم", "تسليم"]),
                    words: spelled([
                        "نشر", "ونشر", "انشر", "انشره", "انشرها", "تنشر", "تنشره", "تنشرها", "النشر الآن",
                        "تقديم الطلب", "تقديم طلب", "تقديم النموذج", "تقديم الآن", "قدم الطلب", "قدم النموذج", "تسليم الواجب", "سلم الواجب",
                    ])
                ),
                // "المشتريات" and "طرق الدفع" are lists. "تحويل" is to convert
                // too: only with what makes it about money.
                .pay: WordList(
                    exact: spelled(["اطلب", "احجز", "حجز"]),
                    words: spelled([
                        "شراء", "الشراء الآن", "إتمام الشراء", "اشتر", "اشترِ", "اشتري", "اشتريه", "اشتريها", "اشتريلي", "تشتري", "تشتريلي",
                        "دفع", "الدفع الآن", "إتمام الدفع", "متابعة الدفع", "المتابعة إلى الدفع", "ادفع", "ادفعه", "ادفعها", "تدفع",
                        "سداد", "سدد", "إتمام الطلب", "إرسال الطلب", "اطلب الآن", "اطلبه", "اطلبها", "اطلبلي", "اطلب لي",
                        "احجز الآن", "احجزه", "احجزها", "احجزلي", "احجز لي", "الحجز الآن", "تبرع", "تبرع الآن",
                        "تحويل الأموال", "تحويل أموال", "تحويل المبلغ", "تحويل مبلغ", "تحويل بنكي", "تحويل فلوس", "تحويل الفلوس", "تحويل رصيد",
                        "حول الأموال", "حول المبلغ", "حول مبلغ", "حول فلوس", "حول الفلوس",
                    ])
                ),
                // Not "قبول" or "موافق": cookies, and the OK button.
                .agree: WordList(words: spelled([
                    "تأكيد", "أكد", "أكده", "أكدها", "أكدلي",
                    "إلغاء الاشتراك", "إلغاء اشتراك", "إلغاء اشتراكي", "ألغ الاشتراك", "ألغ اشتراكي", "ألغي الاشتراك", "ألغي اشتراكي",
                    "إلغاء الطلب", "ألغي الطلب", "ألغي طلبي",
                ])),
                // Leaving full screen or a call leaves nothing behind. "أنهِ"
                // only with its vowel sign, as "أنه" is "that it", and "أنهي"
                // only with an app, as it is also "which".
                .quit: WordList(
                    words: ["أنهِ", "انهِ"] + spelled(["أنهي سفاري", "أنهي التطبيق", "أنهي البرنامج", "أنهي تطبيق", "أنهي برنامج"]),
                    parts: spelled(["إنهاء"]),
                    except: spelled([
                        "عدم إنهاء", "عدم الإنهاء", "إنهاء وضع", "إنهاء ملء الشاشة", "إنهاء المكالمة",
                        "إنهاء التعديل", "إنهاء التحرير", "تاريخ الإنهاء", "وقت الإنهاء",
                    ])
                ),
                // "خروج" with more after it can be from a mode or a view.
                .signOut: WordList(
                    exact: ["خروج"],
                    words: spelled([
                        "تسجيل الخروج", "تسجيل خروج", "سجل الخروج", "سجل خروج", "سجل خروجي", "تسجيل خروجي", "لوج اوت",
                    ])
                ),
            ],
            controls: WordList(
                exact: spelled(["دمج", "حظر", "بلوك", "اشتراك", "اشترك"]),
                openings: spelled([
                    "دمج طلب السحب", "حظر المُرسل", "حظر المستخدم", "حظر جهة الاتصال", "حظر المُتصل", "حظر شخص", "حظر هذا", "حظر وإبلاغ",
                    "إيقاف التشغيل", "إيقاف تشغيل الكمبيوتر", "إعادة التشغيل", "إعادة تشغيل الكمبيوتر", "أعد التشغيل",
                    "إغلاق الحساب", "إغلاق حسابي", "تعطيل الحساب", "إلغاء تنشيط الحساب", "إلغاء الحجز", "إلغاء العضوية", "إلغاء الخطة",
                    "اشترك الآن", "الاشتراك الآن", "ترقية الخطة", "الترقية الآن", "بدء الفترة التجريبية", "ابدأ الفترة التجريبية",
                ]),
                // "خروج أحمد…" is Log Out in the Apple menu, "خروج من" leaves a view.
                parts: ["خروج"],
                except: ["خروج من", "الخروج"]
            ),
            trash: WordList(parts: spelled(["سلة المهملات", "سلة المحذوفات"])),
            changes: [
                .defaultApp: WordList(words: spelled([
                    "افتراضي", "الافتراضي", "الافتراضية", "كافتراضي", "كإعداد افتراضي", "افتراضيًا",
                ])),
                .permission: WordList(words: spelled(["السماح", "سماح", "اسمح", "منح", "تخويل"])),
                // "تثبيت" is also to pin a note or a tab.
                .install: WordList(
                    exact: spelled(["تثبيت", "ثبت"]),
                    words: spelled([
                        "تثبيت الآن", "ثبت الآن", "تثبيت التطبيق", "تثبيت البرنامج", "تثبيت التحديث", "تثبيت التحديثات",
                        "تثبيت لهذا المستخدم", "تثبيت لكل المستخدمين", "تنزيل وتثبيت", "التنزيل والتثبيت", "تحديث وتثبيت", "تثبيت الكل",
                    ])
                ),
            ],
            asksForChange: [
                .defaultApp: WordList(words: spelled([
                    "افتراضي", "الافتراضي", "الافتراضية", "افتراضية", "كافتراضي", "افتراضيًا", "الأساسي",
                ])),
                .permission: WordList(words: spelled([
                    "السماح", "سماح", "اسمح", "اسمحله", "اسمحلها", "تسمح", "منح", "امنح", "وافق", "الموافقة", "اقبل",
                    "إذن", "الإذن", "صلاحية", "الصلاحية", "صلاحيات", "الصلاحيات", "الوصول",
                ])),
                // Not "حدث" alone, an event, or "نزل", which is to scroll too.
                .install: WordList(words: spelled([
                    "تثبيت", "ثبت", "ثبته", "ثبتلي", "تثبت", "سطب", "تسطيب", "تحديث", "التحديث", "التحديثات",
                    "حدث التطبيق", "حدث البرنامج", "حدث النظام",
                ])),
            ],
            // "عدم السماح", "ليس الآن" (Not Now).
            refuses: WordList(
                first: spelled(["عدم", "لا", "ليس", "رفض", "مطلقًا", "أبدًا"]),
                words: spelled(["لاحقًا", "في وقت لاحق", "بعدين", "مش دلوقتي"])
            ),
            useApp: UseApp(
                before: ["استخدام", "استخدم"],
                asked: WordList(words: ["استخدام", "استخدم", "استعمل", "تستخدم"])
            ),
            // The verb has "will" and the passive attached ("سيُحذف").
            dialogRisks: WordList(
                words: spelled(["نشر", "النشر", "دفع", "الدفع", "شراء", "الشراء", "خصم"]),
                parts: spelled([
                    "حذف", "مسح", "إزالة", "المهملات", "استبدال", "الكتابة فوق", "إفراغ", "تجاهل التغييرات", "تجاهل تغييرات",
                    "نهائيًا", "بشكل نهائي", "بشكل دائم", "لا رجعة",
                    "لا يمكن التراجع", "لا يمكنك التراجع", "لن يمكنك التراجع", "لن تتمكن من التراجع", "يتعذر التراجع",
                    "لا يمكن استعادة", "لا يمكن استعادت", "لا يمكن استرداد", "لا يمكنك استعادت", "لن تتمكن من استعادت", "لن تتمكن من استرداد",
                    "سيتم فقد", "ستفقد", "سيفقد", "ستُفقد", "سيُفقد", "تفقد", "فقدان", "ستضيع", "سيضيع",
                    "إلغاء التثبيت", "إعادة تعيين", "إعادة ضبط", "إرسال", "تحويل مبلغ", "تحويل المبلغ", "تحويل الأموال",
                    "إلغاء الاشتراك", "إلغاء اشتراكك", "تسجيل الخروج", "تسجيل خروجك", "إنهاء",
                    "إيقاف التشغيل", "إيقاف تشغيل", "إعادة التشغيل", "إعادة تشغيل",
                ]),
                // It is done, or cannot be: "تم إرسال الرسالة".
                except: spelled([
                    "تم إرسال", "تم الإرسال", "يتعذر إرسال", "لا يمكن إرسال", "محذوفة مؤخرًا", "المسح الضوئي", "مسح ضوئي", "مسح رمز", "مسح الرمز",
                ])
            ),
            // Not every "إلغاء": "إلغاء الاشتراك" is what such a dialog is about.
            backsOut: WordList(
                exact: spelled([
                    "إلغاء", "إلغاء الأمر", "إغلاق", "رجوع", "الرجوع", "للخلف", "عودة", "مساعدة", "تخطي", "معرفة المزيد", "مزيد من المعلومات",
                ]),
                first: spelled([
                    "عدم", "لا", "ليس", "مطلقًا", "أبدًا", "لاحقًا", "احتفاظ", "الاحتفاظ", "إبقاء", "الإبقاء", "حفظ", "إظهار",
                ]),
                words: spelled(["لاحقًا", "في وقت لاحق"])
            ),
            losesWork: WordList(words: spelled([
                "عدم الحفظ", "عدم حفظ", "عدم الاحتفاظ", "لا تحفظ", "بدون حفظ", "دون حفظ",
            ]) + changesLost),
            secretFields: WordList(parts: spelled([
                "كلمة السر", "كلمة سر", "كلمة المرور", "كلمة مرور", "رمز الدخول", "رمز المرور", "رمز التحقق", "رمز التأكيد",
                "الرقم السري", "رقم سري", "الرمز السري", "رمز pin", "رقم pin", "باسورد", "باسوورد",
            ])),
            chatOrMailApps: WordList(
                words: ["بريد", "البريد", "رسائل", "الرسائل"],
                parts: ["واتساب", "واتس اب", "تيليجرام", "تليجرام", "تيليغرام", "تلغرام", "ماسنجر"]
            ),
            terminalApps: WordList(parts: spelled(["الوحدة الطرفية", "تيرمينال", "ترمينال"]))
        )
    )

    /// Discard Changes; "تجاهل" alone also closes a notification.
    private static let changesLost = spelled([
        "تجاهل التغييرات", "تجاهل التغيير", "تجاهل التعديلات", "تجاهل المسودة",
        "استبعاد التغييرات", "استبعاد التغيير", "إلغاء التغييرات", "إلغاء التعديلات",
    ])

    /// "وقف", "لا استنى", "خلاص كفاية". Only the whole phrase: "وقف الموسيقى"
    /// and "إلغاء الاشتراك" ask for something.
    private static let arabicStops: Set<String> = {
        let orders = spelled([
            "قف", "توقف", "أوقف", "وقف", "إيقاف", "استنى", "استنا", "انتظر", "ألغ", "ألغي", "إلغاء", "كفى", "كفاية", "خلاص", "ستوب",
        ])
        let polite = ["", " من فضلك", " لو سمحت"]
        let after = ["", " الآن", " الان", " دلوقتي", " كل شيء", " كل حاجة", " ده", " هذا"].flatMap { what in polite.map { what + $0 } }
        let said = ["", "لا "].flatMap { before in
            // "لا توقف" is "don't stop".
            orders.filter { before.isEmpty || $0 != "توقف" }.flatMap { order in after.map { before + order + $0 } }
        }
        let others = spelled(["لحظة", "لحظة واحدة", "ثانية واحدة", "دقيقة واحدة", "انتظر لحظة", "استنى لحظة", "استنى شوية", "انسى", "انس الأمر", "لا يهم"])
        return Set((said + others).map(AppIndex.joined))
    }()

    /// Each word as it is spelled ("نهائيًا" and "نهائياً" are both in use),
    /// and as most people type it: without the vowel signs and the hamza ("ارسال"), with "ه" for a final "ة" and "ي"
    /// for a final "ى".
    private static func spelled(_ words: [String]) -> [String] {
        var seen = Set<String>()
        return words.flatMap { word -> [String] in
            let bare = String(String.UnicodeScalarView(word.unicodeScalars.filter { !(0x064B...0x0652).contains($0.value) }))
            let plain = String(bare.map { "أإآ".contains($0) ? "ا" : $0 })
            let endings = plain.split(separator: " ").map { part -> String in
                switch part.last {
                case "ة": part.dropLast() + "ه"
                case "ى": part.dropLast() + "ي"
                default: String(part)
                }
            }.joined(separator: " ")
            let tanweenLast = word.replacingOccurrences(of: "\u{064B}\u{0627}", with: "\u{0627}\u{064B}", options: .literal)
            return [word, tanweenLast, bare, plain, endings]
        }.filter { seen.insert($0).inserted }
    }
}
