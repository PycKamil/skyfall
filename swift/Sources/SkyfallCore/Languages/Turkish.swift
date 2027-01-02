extension Language {
    /// Turkish attaches endings to stems ("gönderin", "silmek", "kaldır") and
    /// puts the verb at the end ("Safari'yi aç"). Short stems that can appear
    /// inside unrelated words in other languages ("sil" in "silver") stay in
    /// `words` rather than `parts`.
    static let turkish = Language(
        code: "tr",
        attachesEndings: true,
        answers: AnswerWords(
            yes: ["evet", "tamam", "olur", "peki", "doğru", "onayla", "onaylıyorum", "aynen", "tabii"],
            no: ["hayır", "yok", "olmaz", "istemiyorum", "vazgeç", "iptal", "iptal et"],
            stop: [
                "dur", "durdur", "durun", "bekle", "bekleyin", "yeter", "bırak", "iptal", "iptalet", "vazgeç",
            ]
        ),
        apps: AppRequestWords(
            open: ["başlat", "çalıştır", "getir", "geç", "uygulamasını aç", "programını aç"],
            quit: ["çık", "çıkış yap", "sonlandır"],
            turnOn: ["aç", "açar mısın", "açabilir misin", "açsana", "açın", "etkinleştir"],
            turnOff: ["kapat", "kapatır mısın", "kapatabilir misin", "kapatın", "devre dışı bırak"],
            spacedVerbs: true,
            except: ["yeniden başlat", "tekrar başlat"],
            openings: ["lütfen", "rica etsem"],
            endings: ["lütfen", "rica etsem"],
            fillers: ["şimdi", "hemen", "hızlıca", "bir", "şu", "lütfen"],
            particles: turkishSuffixes(turkishCases),
            bareEndings: turkishCases,
            kinds: ["uygulama", "uygulaması", "uygulamasını", "program", "programı", "programını", "tarayıcı", "tarayıcısı"],
            nicknames: [
                "tarayıcı": "safari", "web tarayıcısı": "safari", "varsayılan tarayıcı": "safari",
                "posta": "mail", "e-posta": "mail", "eposta": "mail",
                "ayarlar": "system settings", "sistem ayarları": "system settings", "sistem tercihleri": "system settings",
                "takvim": "calendar", "notlar": "notes", "mesajlar": "messages", "fotoğraflar": "photos",
                "harita": "maps", "haritalar": "maps", "müzik": "music", "hesap makinesi": "calculator",
                "anımsatıcılar": "reminders", "kişiler": "contacts", "hava durumu": "weather",
                "sesli notlar": "voice memos", "ekran görüntüsü": "screenshot",
                "chrome": "google chrome", "google chrome": "google chrome",
                "vs code": "visual studio code", "vscode": "visual studio code",
            ]
        ),
        clicks: ClickWords(
            after: [
                "tıkla", "tıklar mısın", "tıklayabilir misin", "tıklayın", "seç", "seçin",
            ] + CommandWords.each(["düğmesine", "butonuna"], ["bas", "basar mısın", "basın"]),
            // Without an apostrophe the final vowel may be part of the name ("Ara").
            endings: turkishSuffixes(["ye", "ya", "ne", "na", "e", "a"] + turkishCases),
            kinds: [
                "düğme", "düğmesine", "düğmesini", "buton", "butonuna", "butonunu",
                "bağlantı", "bağlantısına", "sekme", "sekmesine",
            ]
        ),
        safety: SafetyWords(
            acts: [
                // "son silinenler" / "silinmiş" are folders; "silgi" is an eraser.
                .delete: WordList(
                    words: [
                        "hesabı sil", "üyeliği sil", "sil", "silin", "silmek", "silme", "siler", "silelim", "temizle", "temizleyin",
                        "boşalt", "boşaltın", "üzerine yaz", "kalıcı olarak sil",
                    ],
                    parts: [
                        "çöpe taşı", "çöpe at", "çöp sepetine taşı", "çöp sepetini boşalt", "kaldır", "yok et", "imha et",
                    ],
                    except: ["kaldırıldı", "kaldırılan", "son silinenler", "silinenler", "silinmiş", "silgi"]
                ),
                .uninstall: WordList(
                    words: ["uygulamayı kaldır", "programı kaldır"],
                    parts: ["kaldırıcı", "sistemden kaldır"]
                ),
                .reset: WordList(
                    words: ["sıfırla", "sıfırlayın", "fabrika ayarları", "biçimlendir", "biçimlendirin"],
                    parts: ["sıfırla", "fabrika ayarlarına", "biçimlendir"]
                ),
                // "gönderilenler" is Sent Mail, "gönderen" is Sender.
                .send: WordList(
                    words: ["gönder", "gönderin", "göndermek", "ilet", "iletin"],
                    parts: ["gönder", "yanıtı gönder", "postayı gönder"],
                    except: ["gönderiler", "gönderilen", "gönderildi", "gönderen", "gönderilmiş", "gönderim"]
                ),
                .publish: WordList(
                    words: ["yayınla", "yayınlayın", "yayımla", "yayımlayın", "paylaş", "paylaşın", "gönder", "onayla ve gönder"],
                    parts: ["yayınla", "yayımla"],
                    except: ["yayınlar", "yayınlandı", "yayınlanan", "yayımlandı", "yayımlanan", "yayın tarihi"]
                ),
                .pay: WordList(
                    words: ["öde", "ödeyin", "ödeme yap", "satın al", "sipariş ver", "siparişi onayla", "havale", "eft"],
                    parts: ["satın al", "ödeme yap", "sipariş ver", "para gönder", "para transferi"],
                    except: ["ödeme geçmişi", "sipariş geçmişi", "siparişlerim", "satın alma geçmişi", "ödeme yöntemleri"]
                ),
                .agree: WordList(
                    words: ["onayla", "onaylayın", "abonelikten çık", "hesabı kapat", "iptal et"],
                    parts: ["aboneliği iptal", "hesabı kapat", "üyeliği iptal", "onaylıyorum"]
                ),
                .quit: WordList(
                    words: ["çık", "çıkış", "çıkış yap", "sonlandır"],
                    parts: ["uygulamadan çık", "sistemden çık", "bilgisayarı kapat", "yeniden başlat"],
                    except: ["çıkış tarihi", "çıkış saati"]
                ),
                .signOut: WordList(
                    words: ["oturumu kapat", "çıkış yap", "hesaptan çık"],
                    parts: ["oturumu kapat", "oturumdan çık"]
                ),
            ],
            controls: WordList(
                exact: [
                    "abone ol", "bağış yap", "rezervasyon yap", "sistemi kapat", "siparişi tamamla", "ödemeyi tamamla",
                    "ücretsiz denemeyi başlat", "aboneliği sonlandır", "rezervasyonu iptal et", "siparişi iptal et",
                ]
            ),
            trash: WordList(words: ["çöp", "çöp sepeti"], parts: ["çöp sepeti"]),
            changes: [
                .defaultApp: WordList(
                    words: ["varsayılan yap", "varsayılan olarak ayarla"],
                    parts: ["varsayılan tarayıcı", "varsayılan uygulama", "varsayılan yap", "varsayılan olarak ayarla"]
                ),
                .permission: WordList(
                    words: ["izin ver", "onayla", "kabul et", "yetkilendir"],
                    parts: ["izin ver", "erişime izin ver", "yetkilendir"],
                    except: ["izin verildi", "izin verilen", "onaylandı"]
                ),
                .install: WordList(
                    // “Yükle” can also load more results, reload a page or upload a file.
                    exact: ["yükle"],
                    words: ["kur", "güncelle", "uygulamayı yükle", "güncellemeyi yükle", "indir ve yükle"],
                    parts: ["şimdi yükle", "kurulumu başlat", "yüklemeyi başlat"],
                    except: ["yüklendi", "yüklü", "kuruldu", "kurulu"]
                ),
            ],
            asksForChange: [
                .defaultApp: WordList(words: ["varsayılan"], parts: ["varsayılan"]),
                .permission: WordList(words: ["izin", "onay", "yetki", "kabul"], parts: ["izin ver", "yetkilendir", "onayla"]),
                .install: WordList(
                    exact: ["yükle"], words: ["kur", "güncelle", "yükselt", "uygulamayı yükle", "güncellemeyi yükle"],
                    parts: ["güncelle", "yükselt"]
                ),
            ],
            refuses: WordList(
                words: ["izin verme", "reddet", "şimdi değil", "daha sonra", "hayır", "kabul etme"],
                parts: ["izin verme", "şimdi değil", "reddet"]
            ),
            useApp: UseApp(after: ["kullan", "kullanın"], asked: WordList(words: ["kullan"], parts: ["kullan"])),
            dialogRisks: WordList(
                words: [
                    "sil", "silmek", "silmeyi", "silinsin", "silinecek", "silinecektir", "silinmesini", "sileyim",
                    "kaldır", "kaldırmak", "kaldırılacak", "kalıcı", "geri alınamaz", "boşaltmak", "sıfırlamak",
                    "imha etmek", "göndermek", "ödemek", "satın almak", "yayınlamak", "onaylamak",
                    "kaybolacak", "kaybedilecek", "üzerine yaz", "sıfırla", "sıfırlanacak", "boşalt",
                    "gönder", "gönderilecek", "öde", "satın al", "yayınla", "oturumu kapat",
                    "bilgisayarı kapat", "yeniden başlat",
                ],
                parts: [
                    "geri alınamaz", "kalıcı olarak", "çöp sepeti", "üzerine yaz", "kaybolacak",
                    "kaydedilmemiş", "oturumu kapat", "fabrika ayarlarına",
                ],
                except: ["dışa aktar"]
            ),
            backsOut: WordList(
                exact: ["vazgeç", "iptal", "kapat", "hayır", "geri", "kaydet", "yardım", "daha fazla bilgi"],
                words: ["şimdi değil", "izin verme", "koru", "sakla"],
                parts: ["şimdi değil", "daha sonra"]
            ),
            losesWork: WordList(exact: ["kaydetme", "kaydetmeden çık", "değişiklikleri sil", "vazgeç ve sil"]),
            secretFields: WordList(
                exact: ["pin"], words: ["parola", "şifre", "gizli anahtar", "pin kodu"], parts: ["parola", "şifre"]
            ),
            chatOrMailApps: WordList(words: ["posta", "mesajlar", "mail"], parts: ["mesajlar"]),
            terminalApps: WordList(words: ["uçbirim", "terminal"], parts: ["uçbirim"])
        ),
        commands: CommandWords(
            openings: ["lütfen", "rica etsem"], endings: ["lütfen"],
            whole: ["press enter": ["enter'a bas", "enter’a bas", "enter tuşuna bas"]], starts: [:]
        )
    )
}

private let turkishCases = ["yi", "yı", "yu", "yü", "ni", "nı", "nu", "nü", "i", "ı", "u", "ü"]

private func turkishSuffixes(_ endings: [String]) -> [String] {
    endings.flatMap { ["'" + $0, "’" + $0] }
}
