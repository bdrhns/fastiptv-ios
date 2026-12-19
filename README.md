# ⚡ FastIPTV iOS (iPhone 14 Pro)

Windows için geliştirilen **FastIPTV** uygulamasının **SwiftUI + MobileVLCKit (VideoToolbox donanım hızlandırma) + SQLite FTS5** tabanlı, Mac gerektirmeden **GitHub Actions** ile derlenip **Sideloadly / SideStore** üzerinden ücretsiz Apple ID ile iPhone'a kurulabilen yerel iOS sürümü.

## Özellikler (Windows FastIPTV ile 1:1)
- **Gece Yarısı & Elektrik İndigo (`NoirTheme`)** koyu cam tasarımı
- **Xtream Codes & M3U** desteği, şifreler **iOS Keychain** içinde saklanır
- **SQLite WAL + FTS5** ile anlık arama ve çevrimdışı katalog önbelleği
- **Canlı TV:** Düşük gecikme profilleri (`Ultra Düşük Gecikme`, `Dengeli-Hızlı`, `Sıfır Donma`), otomatik `.ts` ↔ `.m3u8` failover, Short EPG (Şu An / Sonra), kanal zap, Kategori Gizleme & tek tıkla **"Sadece TR Göster"**
- **Multiview:** 2–4 canlı kanalı aynı anda yan yana izleme (dokunduğun ekranın sesi aktif)
- **Akıllı Ses & Altyazı Otomasyonu:** Film/dizide otomatik Orijinal Ses + Türkçe Altyazı (yerli içerikte altyazı açmaz), altyazı gecikmesi (`±0.1s`), içerik bazlı parça ve saniye hatırlama
- **Vitrin, Kategoriler, Listeler, Top 100, Yönetmenler & Seriler, İzleme Listem, Benzer Yapımlar**
- **TMDB v3/v4** zenginleştirme & **Resmi IMDb Puan Veri Seti (~7 MB)** yerel içe aktarma

## Mac Olmadan `.ipa` Derleme (GitHub Actions)
1. Bu klasörü kendi GitHub hesabında yeni bir repoya (Public veya Private) push'la.
2. GitHub reposunda **Actions → Build iOS IPA** iş akışı otomatik başlar (~4-6 dk).
3. İşlem bitince **Artifacts → `FastIPTV-iOS-IPA`** dosyasını indir ve içindeki `FastIPTV-iOS.ipa` dosyasını çıkar.

## iPhone 14 Pro'ya Ücretsiz Kurulum (Windows'tan)
### Yöntem A — Sideloadly (En Hızlı İlk Kurulum)
1. Windows'a Apple'ın klasik **iTunes** ve **iCloud** kurucularını + **Sideloadly** indir.
2. iPhone 14 Pro'yu USB kablo ile bağla, **Sideloadly** içine `FastIPTV-iOS.ipa` dosyasını sürükle.
3. Ücretsiz Apple ID'ni girip **Start**'a bas.
4. iPhone'da: **Ayarlar → Genel → VPN ve Aygıt Yönetimi** → Apple ID'ne güven + **Ayarlar → Gizlilik ve Güvenlik → Geliştirici Modu**nu aç.

### Yöntem B — SideStore (7 Günlük Yenilemeyi PC Olmadan Telefondan Yapmak İçin)
1. İlk seferde Windows'tan **AltServer / SideServer** ile iPhone'a **SideStore** kur.
2. `FastIPTV-iOS.ipa` dosyasını iPhone'a gönderip **SideStore** içinden yükle.
3. Sonraki tüm 7 günlük yenilemeleri PC'ye bağlamadan telefondan Wi-Fi üzerinden tek tıkla yapabilirsin.
