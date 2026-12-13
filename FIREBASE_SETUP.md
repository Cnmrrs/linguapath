# Firebase kurulumu (web sürümü)

LinguaPath web sürümü Firebase ile çalışır: Google, Apple ve e-posta ile giriş, hesapsız (misafir) kullanım ve tüm verilerin bulutta saklanması.
`web/js/firebase-config.js` boş olduğu sürece uygulama **yerel modda** çalışır; veriler yalnızca tarayıcıda tutulur.

## 1. Proje ve web uygulaması

1. <https://console.firebase.google.com> → **Proje ekle** (Google Analytics gerekmez).
2. Proje ana sayfasında **</>** (Web) simgesi → uygulamaya bir ad ver → **Kaydet**. Firebase Hosting'i işaretlemene gerek yok.
3. Gösterilen `firebaseConfig` değerlerini `web/js/firebase-config.js` dosyasına yapıştır:

```js
export const firebaseConfig = {
  apiKey: 'AIza…',
  authDomain: 'proje-adin.firebaseapp.com',
  projectId: 'proje-adin',
  storageBucket: 'proje-adin.firebasestorage.app',
  messagingSenderId: '…',
  appId: '1:…:web:…',
};
```

Bu değerler gizli değildir; GitHub'a yüklenmeleri normaldir. Verilerin güvenliğini 4. adımdaki kurallar sağlar.

## 2. Giriş yöntemleri

**Authentication → Başlayın → Sign-in method** bölümünde şunları etkinleştir:

| Yöntem | Ayar |
|---|---|
| **Anonim** (Anonymous) | Etkinleştir. "Hesap açmadan devam et" bunu kullanır. |
| **E-posta/Şifre** | Etkinleştir (e-posta bağlantısı seçeneği kapalı kalabilir). |
| **Google** | Etkinleştir, proje destek e-postasını seç. |
| **Apple** | Aşağıdaki Apple adımlarına bak. |

**Authentication → Settings → Authorized domains** listesine `cnmrrs.github.io` alan adını ekle.
(`localhost` zaten listede olur.)

### Apple ile giriş

Apple girişi için ücretli bir **Apple Developer** hesabı gerekir.

1. [developer.apple.com](https://developer.apple.com/account/resources/identifiers/list) → **Identifiers**:
   - Bir **App ID** oluştur (ör. `com.linguapath.app`) ve **Sign In with Apple** yeteneğini aç.
   - Bir **Services ID** oluştur (ör. `com.linguapath.web`). Ardından **Sign In with Apple → Configure** bölümünde:
     - **Domains:** `proje-adin.firebaseapp.com`
     - **Return URL:** `https://proje-adin.firebaseapp.com/__/auth/handler`
2. **Keys** → yeni anahtar → **Sign In with Apple** → indir (`.p8`). Anahtarın **Key ID** değerini ve hesabının **Team ID** değerini not et.
3. Firebase → Sign-in method → **Apple**:
   - Etkinleştir.
   - **Services ID**, **Team ID**, **Key ID** ve `.p8` içeriğini (OAuth code flow bölümü) gir.

Apple adımlarını sonraya bırakabilirsin; bu sırada Apple düğmesi "Bu giriş yöntemi Firebase'de etkin değil" uyarısı verir, diğer yöntemler çalışır.

## 3. Firestore veritabanı

**Firestore Database → Veritabanı oluştur** → bir konum seç (ör. `eur3`) → **Üretim modunda başlat**.

## 4. Güvenlik kuralları

**Firestore → Kurallar** sekmesine bu depodaki [`firestore.rules`](firestore.rules) içeriğini yapıştır ve **Yayınla**.
Kural özetle şunu söyler: her kullanıcı yalnızca `users/{kendi uid'si}` altındaki verileri okuyup yazabilir.

Firebase CLI kullanıyorsan: `firebase deploy --only firestore:rules`

## 5. Yayınla

`firebase-config.js` dosyasını kaydet, commit'le ve `main` dalına gönder. GitHub Pages birkaç dakika içinde güncellenir.

## Veriler nerede saklanıyor?

| Yol | İçerik |
|---|---|
| `users/{uid}` | Profil (dil, amaç, beceriler, seviye), kişisel plan, ilerleme (XP, seri, rozetler, günlük kayıtlar, son etkinlikler) |
| `users/{uid}/private/settings` | Yapay zekâ API anahtarları. Ayarlar'daki "Anahtarı hesabımda sakla" seçeneği kapatılırsa buluta yazılmaz. |
| `users/{uid}/sessions/{id}` | Her ders sonucu ve sohbet dökümü (düzeltmelerle birlikte) |

Misafir kullanıcılar Firebase'in anonim hesabını kullanır, yani verileri yine bulutta tutulur. Misafir sonradan Google, Apple veya e-posta ile hesap açtığında hesap aynı kimlikle yükseltilir ve hiçbir veri kaybolmaz.
Misafir, zaten var olan bir hesaba giriş yaparsa: o hesapta veri varsa hesabın verisi kullanılır, yoksa misafir verisi hesaba taşınır.

## Yerelde test (isteğe bağlı)

Firebase emülatörleriyle gerçek proje olmadan deneyebilirsin (Java gerekir):

```bash
npx firebase-tools emulators:start --only auth,firestore --project demo-linguapath
cd web && python3 -m http.server 8765
# Tarayıcıda: http://localhost:8765/?emulator=1
```
