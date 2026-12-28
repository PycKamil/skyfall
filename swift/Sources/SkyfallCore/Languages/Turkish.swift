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
            open: [
                "aç", "açar mısın", "açabilir misin", "açsana", "açın", "başlat", "çalıştır", "getir", "geç",
                "uygulamasını aç", "programını aç",
            ],
            quit: ["kapat", "kapatır mısın", "kapatabilir misin", "kapatın", "çık", "çıkış yap", "sonlandır"],
            turnOn: ["aç", "etkinleştir"],
            turnOff: ["kapat", "devre dışı bırak"],
            endings: [
                "lütfen", "mısın", "misin", "musun", "müsün", "mısınız", "misiniz", "rica etsem",
            ],
            fillers: ["şimdi", "hemen", "hızlıca", "bir", "şu", "lütfen", "tekrar", "yeniden"],
            particles: ["yi", "yı", "yu", "yü", "ni", "nı", "nu", "nü"],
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
                "tıkla", "tıklar mısın", "tıklayabilir misin", "tıklayın", "bas", "basar mısın", "basın", "seç", "seçin",
            ],
            endings: ["ye", "ya", "ne", "na", "e", "a", "yi", "yı", "i", "ı"],
            kinds: ["düğme", "düğmesine", "düğmesini", "buton", "butonuna", "butonunu", "bağlantı", "bağlantısına", "sekme", "sekmesine"]
        ),
        safety: SafetyWords(
            acts: [
                // "son silinenler" / "silinmiş" are folders; "silgi" is an eraser.
                .delete: WordList(
                    words: [
                        "sil", "silin", "silmek", "silme", "siler", "silelim", "temizle", "temizleyin",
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
                    except: ["gönderilen", "gönderildi", "gönderen", "gönderilmiş", "gönderim"]
                ),
                .publish: WordList(
                    words: ["yayınla", "yayınlayın", "yayımla", "yayımlayın", "paylaş", "paylaşın", "gönder", "onayla ve gönder"],
                    parts: ["yayınla", "yayımla"],
                    except: ["yayınlandı", "yayınlanan", "yayımlandı", "yayımlanan", "yayın tarihi"]
                ),
                .pay: WordList(
                    words: ["öde", "ödeyin", "ödeme yap", "satın al", "sipariş ver", "siparişi onayla", "havale", "eft"],
                    parts: ["satın al", "ödeme yap", "sipariş ver", "para gönder", "para transferi"],
                    except: ["ödeme geçmişi", "sipariş geçmişi", "siparişlerim", "satın alma geçmişi", "ödeme yöntemleri"]
                ),
                .agree: WordList(
                    words: ["abonelikten çık", "üyeliği sil", "hesabı sil", "hesabı kapat", "iptal et", "i\u{0307}ptal et"],
                    parts: ["aboneliği iptal", "aboneliği i\u{0307}ptal", "hesabı sil", "hesabı kapat", "üyeliği iptal", "üyeliği i\u{0307}ptal", "onaylıyorum"]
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
                    words: ["yükle", "kur", "güncelle"],
                    parts: ["şimdi yükle", "kurulumu başlat", "yüklemeyi başlat"],
                    except: ["yüklendi", "yüklü", "kuruldu", "kurulu"]
                ),
            ],
            asksForChange: [
                .defaultApp: WordList(words: ["varsayılan"], parts: ["varsayılan"]),
                .permission: WordList(words: ["izin", "onay", "yetki", "kabul"], parts: ["izin ver", "yetkilendir", "onayla"]),
                .install: WordList(words: ["yükle", "kur", "güncelle", "yükselt"], parts: ["yükle", "güncelle", "yükselt"]),
            ],
            refuses: WordList(
                words: ["izin verme", "reddet", "şimdi değil", "daha sonra", "hayır", "kabul etme"],
                parts: ["izin verme", "şimdi değil", "reddet"]
            ),
            useApp: UseApp(after: ["kullan", "kullanın"], asked: WordList(words: ["kullan"], parts: ["kullan"])),
            dialogRisks: WordList(
                words: [
                    "sil", "silinecek", "silinsin", "kaldır", "kaldırılacak", "kalıcı", "geri alınamaz",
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
            secretFields: WordList(words: ["parola", "şifre", "gizli anahtar", "pin"], parts: ["parola", "şifre"]),
            chatOrMailApps: WordList(words: ["posta", "mesajlar", "mail"], parts: ["mesajlar"]),
            terminalApps: WordList(words: ["uçbirim", "terminal"], parts: ["uçbirim"])
        )
    )
}
