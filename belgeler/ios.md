# iPhone uygulamasını kendi hesabınla derlemek

iPhone uygulaması App Store'da yok; herkes **kendi Apple Developer hesabıyla** derleyip kendi telefonuna
kurar. Uygulamadaki hiçbir kimlik sabit değildir; hepsi `pasam.config` dosyasından gelir.

## Gerekenler

- Tam **Xcode** (App Store'dan; yalnız komut satırı araçları yetmez) ve iOS SDK'sı
- **Apple Developer Program** üyeliği (yıllık ücretli). Ücretsiz "Personal Team" ile push bildirimi ve
  Canlı Etkinlik çalışmaz; yalnız sohbet kısmı denenebilir.
- iPhone'da **Tailscale** uygulaması (Mac ile aynı hesap)

## 1. Apple tarafı (developer.apple.com)

1. **Takım kimliği:** Membership sayfasındaki 10 karakterli *Team ID* → `IOS_TAKIM_KIMLIGI`.
2. **App ID:** Certificates, IDs & Profiles > Identifiers > (+) App IDs. Kimlik ör. `com.adin.pasam`
   → `IOS_BUNDLE_ID`. Yetenekler: **Push Notifications** işaretli olsun.
   Kilit ekranı/Denetim Merkezi kontrolü için ikinci bir kimlik otomatik oluşur:
   `<IOS_BUNDLE_ID>.PasamKontrol` (Xcode "Automatically manage signing" ile kendisi açar).
3. **APNs anahtarı** (bildirim + Canlı Etkinlik): Keys > (+) > "Apple Push Notifications service (APNs)".
   `.p8` dosyasını indir, **repo dışında** güvenli bir yere koy (ör. `~/Belgeler/anahtarlar/`).
   - `APNS_ANAHTAR_KIMLIGI` = anahtarın *Key ID*'si (10 karakter)
   - `APNS_ANAHTAR_DOSYASI` = `.p8` dosyasının tam yolu
   Kurulum anahtarı Paşam'ın gizli klasörüne (`…/Pasam/servis/gizli/`, izin 600) kopyalar.
4. **CarPlay** (isteğe bağlı): ayrı başvuru, bkz. [carplay-basvurusu.md](carplay-basvurusu.md).
   Onay gelene kadar `CARPLAY_ACIK="hayir"`.
5. **App Store Connect API anahtarı** (isteğe bağlı, önerilen): kurulumu bir yapay zekâya yaptırıyorsan
   Xcode'a hesap girmeden derleyip imzalayabilsin diye. appstoreconnect.apple.com > Kullanıcılar ve Erişim >
   Entegrasyonlar > App Store Connect API > Takım Anahtarları > (+), rol **Admin**. `.p8` yalnız bir kez
   indirilir; repo dışına koy (ör. `~/.appstoreconnect/private_keys/`, izin 600). `pasam.config`:
   `ASC_ANAHTAR_KIMLIGI` (Key ID), `ASC_YAYINCI_KIMLIGI` (Issuer ID), `ASC_ANAHTAR_DOSYASI` (yol).
   Derlerken `xcodebuild … -allowProvisioningUpdates -authenticationKeyPath … -authenticationKeyID …
   -authenticationKeyIssuerID …` (bkz. [KURULUM-CLAUDE.md](../KURULUM-CLAUDE.md)).

Uygulama App Group kullanmaz; ayrıca bir grup oluşturman gerekmez.

## 2. Yapılandır ve hazırla

```sh
# pasam.config içinde IOS_BUNDLE_ID, IOS_TAKIM_KIMLIGI, APNS_* alanlarını doldur, sonra:
./kur.sh --adim servis   # APNs anahtarını ve paket kimliğini servise tanıtır
./kur.sh --adim ios      # kimlikleri iOS projesine işler, npm ci + pod install
```

`araclar/ios_yapilandir.py` şu dosyalardaki kimlikleri günceller: `mobil/app.json`,
`mobil/ios/Pasam/Info.plist`, `mobil/ios/Pasam.xcodeproj/project.pbxproj`, `*.entitlements`, URL şeması
(`<IOS_BUNDLE_ID>://dinle`, `<IOS_BUNDLE_ID>://baglan`). Bu dosyalar git'te değişmiş görünür; kendi
kimliklerini başkasının reposuna gönderme.

## 3. Telefona kur

**Xcode ile (en kolayı):**
```sh
open mobil/ios/Pasam.xcworkspace
```
Üstte hedef olarak iPhone'unu seç (USB ya da aynı Wi-Fi; telefonda Ayarlar > Gizlilik ve Güvenlik >
Geliştirici Kipi açık olmalı), ▶︎ ile derle ve çalıştır. "Signing & Capabilities" sekmesinde takımın seçili
görünmeli.

**Komut satırıyla (Release):**
```sh
cd mobil
xcodebuild -workspace ios/Pasam.xcworkspace -scheme Pasam -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath /tmp/pasam-ios -allowProvisioningUpdates build
xcrun devicectl list devices                      # telefonunun kimliğini bul
xcrun devicectl device install app --device <kimlik> /tmp/pasam-ios/Build/Products/Release-iphoneos/Pasam.app
```

Debug derlemesi Metro sunucusu ister (`npx expo start`); günlük kullanım için Release önerilir.
Arkadaşlarına dağıtmak istersen kendi hesabınla TestFlight kullanabilirsin (App Store Connect'te uygulama
kaydı gerekir).

## 4. Bağlan

1. Mac'te Paşam'ın kurulum penceresindeki **Tailscale** adımını bitir (karekod görünür).
   Pencereyi yeniden açmak için: `open -a Paşam --args --kurulum`
2. iPhone'da Tailscale açık olsun.
3. Paşam'ı aç → karekodu iPhone kamerasıyla okut (uygulama açılıp kendiliğinden bağlanır) ya da
   "Kodu kopyala" ile aldığın `wss://…?jeton=…` kodunu uygulamaya yapıştır.

Bağlantı kodu bir şifre gibidir: yalnız kendi telefonunda kullan. Yenilemek için
`…/Pasam/servis/ayar.json` içindeki `telefon_jeton` satırını sil ve servisi yeniden başlat.

## Sorun giderme

- **İmzalama hatası "CarPlay entitlement":** `CARPLAY_ACIK="hayir"` yap, `./kur.sh --adim ios`.
- **Bildirim gelmiyor:** `APNS_*` doğru mu? Deneme: `"$HOME/Library/Application Support/Pasam/.venv/bin/python" "$HOME/Library/Application Support/Pasam/servis/canli.py" --dene`
  ("400 BadDeviceToken" görürsen anahtar/takım/konu doğrudur).
- **Bağlanmıyor:** iPhone'da Tailscale açık mı? Mac'te `tailscale serve status` 47801'i gösteriyor mu?
