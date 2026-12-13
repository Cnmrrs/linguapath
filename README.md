# LinguaPath 🦉🌍

Amacına göre şekillenen, yapay zekâ destekli kişisel dil öğrenme uygulaması (iOS 17+, SwiftUI).

## Özellikler

| | |
|---|---|
| 🎯 **Amaca göre plan** | Onboarding'de *neden* öğrendiğin (seyahat, kariyer, sınav, taşınma…), *neyi* geliştirmek istediğin (konuşma, yazma, okuma, gramer), seviyen ve günlük süren sorulur. Yapay zekâ 4 ünite × 5 derslik kişisel plan çıkarır; plan bitince hatalarına göre yeni üniteler üretir. |
| 🌐 **Diller** | Türkçe arayüz → İngilizce, Fransızca, İtalyanca, İspanyolca, Rusça · İngilizce arayüz → Türkçe, Fransızca, İtalyanca, İspanyolca, Rusça |
| 📝 **9 alıştırma türü** | Gramer ipucu, çoktan seçmeli, çeviri, boşluk doldurma, cümle kurma, okuma parçası, dinleme (TTS), konuşma (mikrofon + konuşma tanıma), yazma (yapay zekâ puanlar ve düzeltir) |
| 🤖 **Sohbet partneri** | Amacına özel rol yapma senaryoları (otelde check-in, iş mülakatı, doktorda…), anlık hata düzeltme, çeviri, sesli okuma |
| 🔥 **Motivasyon** | Seri (streak), XP, seviye, elmas, rozetler, seri dondurucu mağazası, kombo, konfeti, yapay zekânın her gün yazdığı kişisel motivasyon mesajı, hata tekrarı |
| 🔒 **Uygulama kısıtlama** | Ekran Süresi API'si ile: günlük hedefini tamamlamazsan seçtiğin uygulamalar kilitlenir. *Son saat modu* (ör. 21:00'e kadar ders yapılmazsa) veya *Sıkı mod* (sabahtan itibaren kilitli, ders bitince açılır). Özel kilit ekranı, acil durum kilit açma (50 💎). |
| 📱 **Widget'lar** | Seri & günlük hedef (küçük, orta, kilit ekranı yuvarlak/dikdörtgen/satır içi), Günün Kelimesi |
| 🏝️ **Canlı Etkinlikler** | Ders sırasında ilerleme (Dynamic Island + kilit ekranı); uygulamadan çıkınca son saate geri sayım |
| 🗣️ **Siri / Kestirmeler** | "LinguaPath dersimi başlat", "LinguaPath serim kaç gün", "LinguaPath ile konuşma pratiği yap", "LinguaPath günün kelimesi" |
| 🔑 **Kendi API anahtarın** | Claude, ChatGPT veya Gemini. Anahtar sadece cihazın Keychain'inde durur. Model adı ayarlardan değiştirilebilir. |

**Günlük hedef kuralı:** o gün en az 1 ders + seçtiğin dakika (sohbet pratiği de sayılır). Tamamlanınca seri artar, kilitler kalkar, bildirimler iptal olur.

## 🌐 Web sürümü (GitHub Pages)

`web/` klasörü, iOS uygulamasının tarayıcıda çalışan sürümüdür (derleme gerektirmez, saf HTML/CSS/JS).

- Aynı onboarding, kişisel plan, 9 alıştırma türü, sohbet partneri, seri/XP/rozetler, mağaza, Türkçe/İngilizce arayüz
- Telefona **Ana Ekrana Ekle** ile uygulama gibi kurulur (PWA, çevrimdışı açılır)
- Ses: tarayıcının konuşma sentezi ve konuşma tanıması (Chrome/Edge/Safari). Desteklenmeyen tarayıcıda konuşma alıştırmaları yazılı cevaplanır
- **Hesaplar (Firebase):** Google, Apple veya e-posta ile giriş; ya da hesap açmadan misafir olarak devam et (sonradan veri kaybetmeden hesaba yükseltilir)
- Profil, plan, ilerleme, ders/sohbet geçmişi ve (isteğe bağlı) API anahtarı Firestore'da saklanır, cihazlar arasında canlı eşitlenir. Kurulum: [FIREBASE_SETUP.md](FIREBASE_SETUP.md)
- Firebase yapılandırılmadıysa uygulama yerel modda çalışır (veriler tarayıcıda)
- Apple tarzı sade "liquid glass" tasarım, açık/koyu mod
- Web'de **olmayanlar:** widget'lar, Siri, Canlı Etkinlikler, uygulama kısıtlama, bildirimler

**Yayınlama:** repo ayarlarında *Settings → Pages → Deploy from a branch → main / (root)*. Kökteki `index.html` ziyaretçiyi `web/` klasörüne yönlendirir; site `https://<kullanıcı>.github.io/<repo>/` adresinde açılır.

**Yerelde denemek:** `cd web && python3 -m http.server 8000` → http://localhost:8000

## Kurulum (Mac + Xcode 16+)

```bash
brew install xcodegen
cd LinguaPath
xcodegen generate
open LinguaPath.xcodeproj
```

1. `project.yml` içindeki `DEVELOPMENT_TEAM` alanına Team ID'ni yaz (veya Xcode'da her hedef için *Signing & Capabilities* → Team seç).
2. Bundle ID'ler `com.linguapath.app…` ve App Group `group.com.linguapath.app`. Kendi kimliklerini kullanacaksan şunları birlikte değiştir:
   `project.yml` (bundle ID'ler + entitlements) ve `Shared/Core/SharedStore.swift` → `AppGroup.id`.
3. **Gerçek bir iPhone'da** çalıştır (Ekran Süresi, konuşma tanıma ve Canlı Etkinlikler simülatörde tam çalışmaz).
4. Uygulamayı aç → onboarding → API anahtarını yapıştır → "Bağlantıyı test et".

### Hedefler

| Hedef | Görevi |
|---|---|
| `LinguaPath` | Ana uygulama + App Intents (Siri) |
| `LinguaWidgets` | Widget'lar + Canlı Etkinlik arayüzü |
| `LessonLockMonitor` | DeviceActivity eklentisi: uygulama kapalıyken son saatte kilidi uygular, gün sonunda kaldırır |
| `LessonLockShield` | Kilitli uygulama açılınca görünen özel "Önce dersini bitir!" ekranı |

## ⚠️ Önemli notlar

- **Family Controls yetkisi:** Geliştirme sırasında kendi cihazında sorunsuz çalışır. **App Store / TestFlight dağıtımı için** Apple'dan *Family Controls (Distribution)* yetkisi istemen gerekir: developer.apple.com → Account → *Request Family Controls Entitlement*. Onay gelene kadar bu 3 hedefte (uygulama, monitor, shield) yetki sadece "Development" olarak çalışır.
- Kilit ekranındaki butonla uygulama doğrudan açılamaz (Apple kısıtı); kullanıcı LinguaPath'i kendisi açar.
- DeviceActivity aralığı en az 15 dk olmalı, bu yüzden son saat en geç **23:30** olabilir.
- **API maliyeti:** Bir ders ~1 plan isteği değil, ~1 ders üretimi + birkaç değerlendirme isteğidir. Ucuz modeller (claude-haiku-5-5, gpt-5-mini, gemini-2.5-flash) günlük kullanım için yeterlidir.
- Model adları zamanla değişir; ayarlardaki model alanına sağlayıcının güncel model kimliğini yazabilirsin.
- Siri cümleleri Türkçe ve İngilizce olarak kodda tanımlı. Siri'nin cihaz diline göre tam yerelleştirme için Xcode'da bir `AppShortcuts.xcstrings` eklenebilir.

## Klasör yapısı

```
App/            Ana uygulama (SwiftUI)
  AI/           Claude / OpenAI / Gemini istemcileri, istemler, Keychain
  Models/       Profil, plan, ders, oyunlaştırma
  Services/     Ekran Süresi, bildirimler, Canlı Etkinlik, ses, değerlendirme
  Intents/      Siri & Kestirmeler
  Views/        Onboarding, Ana sayfa, Ders, Pratik, İlerleme, Ayarlar
Shared/         Uygulama + eklentilerin ortak kodu (App Group deposu, modeller)
SharedScreenTime/  Kilitleme mantığı (uygulama + monitor eklentisi)
Widgets/        Widget'lar + Canlı Etkinlik
Extensions/     DeviceActivity monitor + Shield yapılandırması
```
