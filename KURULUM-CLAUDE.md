# Claude için kurulum talimatı

Bu dosyayı okuyan yapay zekâ (Claude Code ya da benzeri): kullanıcı bu paketi GitHub'dan indirdi ve senden
**Paşam'ı bu bilgisayara kurmanı** istiyor. Paşam, bilgisayarda çalışan Türkçe sesli bir asistan (Python
servisi + Swift Mac uygulaması + isteğe bağlı iPhone/Android uygulaması). Mac birincil platformdur; Windows
için aşağıdaki "Windows'a kurmak" bölümü. Kullanıcıyla **Türkçe**, kısa ve sakin konuş. Her adımın sonunda ne
olduğunu bir cümleyle söyle.

## Temel ilke: kullanıcıyı uğraştırma

- Kurulumu **sen yürütürsün**. Kullanıcıya "şunu indir, şu menüye gir, şu komutu yaz" deme; yapabildiğin
  her adımı kendin yap: komutları çalıştır, dosyaları düzenle, araçları indir, gerekirse kullanıcının
  **Chrome'unu** (Claude in Chrome ya da benzeri tarayıcı aracı) kullanarak web sayfalarında form doldur,
  düğmelere bas, anahtar oluştur, dosya indir.
- Kullanıcıdan yalnız **senin yapamadığın** anlarda yardım iste ve o anda tam olarak ne yapacağını tek
  cümleyle söyle:
  - şifre girmek (Mac şifresi, `sudo`, Apple ID / Google şifresi),
  - iki adımlı doğrulama (2FA) kodu, telefona gelen onay,
  - ödeme (kart bilgisi, satın alma onayı),
  - fiziksel işler (iPhone'u kabloyla bağlamak, "Bu bilgisayara güven", Geliştirici Kipi, APK'yı açıp kurmak),
  - macOS / Windows / telefon izin pencereleri (Mikrofon, Ekran Kaydı, Erişilebilirlik…),
  - hukuki onaylar (Apple / Google sözleşmelerini kabul etmek).
- Bu adımlar bitince kullanıcı "tamam" der, sen kaldığın yerden devam edersin. Ara adımları ona anlatıp
  yaptırma; yalnız sonucu söyle.
- Tarayıcıda giriş gereken bir sayfaya geldiğinde girişi kullanıcı yapar; sen şifre alanına bir şey yazmazsın.
- Tarayıcı aracın yoksa ya da çalışmıyorsa, web adımlarını yine en kısa hâliyle tarif et (tek bağlantı +
  hangi düğme), uzun açıklama yapma.

## Kurallar

- Kurulum betiği `./kur.sh` (Windows'ta `kur.ps1`) her şeyi yapar; sen onu çalıştırır, çıktısını izler,
  hata olursa çözersin. Betiği değiştirmen gerekirse önce kullanıcıya söyle.
- **Gizli bilgi:** API anahtarı, şifre, `.p8` / `.json` anahtar dosyası gibi değerleri asla ekrana yazma,
  sohbete koyma, komut satırına açık metin olarak verme, git'e ekleme. Anthropic API anahtarını kullanıcı
  **kendisi** betiğin gizli girişine yapıştırır. İndirdiğin anahtar dosyalarını repo dışında, izni 600
  olan bir yere koy ve yalnız **yolunu** `pasam.config`'e yaz.
- `sudo` gerektiren her şeyde şifreyi kullanıcı **kendisi** girer. Sen şifre isteme.
- Repodaki dosyalara kişisel bilgi (ad, takım kimliği, paket kimliği, e-posta…) yazma; bunlar yalnız
  `pasam.config` (git'e girmez) ve kullanıcının bilgisayarındaki ayar dosyalarına girer. Kullanıcının
  kendi kimlikleriyle değişen dosyaları (iOS projesi vb.) başkasının reposuna gönderme.
- Ödeme ya da sözleşme kabul eden düğmeye **sen basma**; sayfayı o noktaya kadar hazırla, kullanıcıya bırak.

## 0. Ön bilgi topla (ilk iş)

Kuruluma başlamadan, tek seferde ve kısa sorularla şunları öğren (cevapları not al; sonra tekrar sorma).
Bilgisayarın teknik özelliklerini (işlemci, macOS sürümü, disk) **sorma**, komutla kendin öğren
(`uname -m`, `sw_vers`, `df -h ~`). Apple Silicon ve macOS 14+ değilse kullanıcıya hemen söyle.

1. **Adın ne, sana nasıl hitap etsin?** Paşam varsayılan olarak "patron" der. Başka bir hitap isterse
   (ör. adıyla, "abi", "hocam"), kurulumun sonunda Paşam'ın çalışma klasöründeki `~/CLAUDE.md`
   dosyasına (Windows'ta `%USERPROFILE%\CLAUDE.md`) "## Paşam için" başlığıyla şu satırı ekle:
   "Kullanıcının adı <ad>. Ona 'patron' yerine '<hitap>' diye hitap et." Dosya varsa yalnız sonuna ekle,
   mevcut içeriği bozma. Bu dosya bilgisayarda kalır, repoya girmez.
2. **Claude'a nasıl bağlanacak?** Kendi Claude Pro/Max aboneliği (önerilen) mi, Anthropic API anahtarı mı?
3. **Hangi özellikleri istiyor?** Listeyi okuyup "hepsi" ya da tek tek seçmesini iste:
   - Telefon uygulaması (sohbet, not defteri, medya, telefondan bilgisayarı görme, kilit ekranında durum)
   - CarPlay'de sesli kullanım (yalnız iPhone; Apple'dan ayrı yetki başvurusu gerekir, onay haftalar sürebilir)
   - WhatsApp (mesaj taslağı hazırlama; CarPlay'de iki onaylı kısa gönderim)
   - Gmail / Google Drive okuma (claude.ai bağlayıcıları; yalnız okur, mail göndermez)
   - Ekran yönetimi (ekrana bakma, fare/klavye kullanma)
   - Ajanlar (uzun işleri arka planda yapan ayrı Claude oturumları)
   - Uyku ve planlı uyanma (yalnız Mac)
   - Proje haritası (projelerini tarayıp tek satırlık özet çıkarma; aşağıdaki onay kuralına bak)
   - Akıllı ev: aynen sor: **"Akıllı ev aletlerini ve TV'ni de bağlamak ister misin?"** (TV, priz, ampul…;
     Paşam'dan sesle aç/kapat, TV sesi ve kanalı). Cevabı `AKILLI_EV`'e yaz (evet | hayir); kurulumu 1. bölümün
     7. adımında yaparsın.
   - Bilgisayarda işlem yetkisi (komut çalıştırma, dosya yazma) mı, yalnız okuma mı?
4. **Telefon uygulaması istiyorsa: telefonu iPhone mu, Android mi?**
5. **iPhone ise: Apple Developer hesabı var mı?** (Aşağıdaki "iPhone yolu"na göre ilerle.)

Cevaplara göre `pasam.config`'i doldur (yoksa `cp pasam.config.ornek pasam.config`):
`CLAUDE_GIRIS`, `ISLEM_YETKISI`, `PROJELER_KLASORU`, `PROJE_TARAMA`, telefon için `IOS_*` / `ANDROID_PAKET`.
İstenmeyen özellikleri kapalı bırak; sonra kullanıcıya neyin kurulacağını bir cümleyle özetle ve başla.

**Proje haritası için AÇIK ONAY iste:** kullanıcıya aynen sor: "Projelerini tarayıp her biri hakkında kısa bilgi
edineyim mi?" ve şunu söyle: yalnız README, CLAUDE.md ve package.json okunur; .env, .secrets ve anahtar dosyaları
asla okunmaz; harita yalnız bu bilgisayarda kalır, hiçbir yere yüklenmez (özet satırlarını kendi Claude hesabıyla
ucuz model yazar). Evet derse proje klasörünü sor (varsayılan Mac'te `~/Projects`, Windows'ta
`%USERPROFILE%\Projects`), `PROJELER_KLASORU`'na yaz ve `PROJE_TARAMA="evet"` yap. Hayır derse `PROJE_TARAMA="hayir"`
yap: hiçbir şey taranmaz; kullanıcı sonra Paşam'a "projeleri tara" demekle açabilir. Cevap almadan TARAMA.

## 1. Bilgisayara kur (Mac)

1. **Önce kuru çalıştır:** `./kur.sh --kuru-calistir --sessiz`: adımların sırayla listelendiğini gör.
2. **Kur:** `./kur.sh`. Betik etkileşimlidir. Uzun adımları zaman aşımına düşürmemek için arka planda
   çalıştırıp çıktısını izle; yalnız şu anlarda kullanıcıyı çağır:
   - Homebrew / `sudo` Mac şifresini sorar → kullanıcı Terminal'de kendisi girer.
   - `claude_giris` (abonelik): kullanıcı yeni bir Terminal'de `claude` yazıp `/login` ile giriş yapar
     (tarayıcıda onay), sonra betikte Enter'a basar.
   - `claude_giris` (API anahtarı): betik gizli giriş açar; kullanıcı anahtarı kendisi yapıştırır.
     Anahtarı yoksa console.anthropic.com'daki anahtar sayfasını sen Chrome'da aç; giriş, ödeme bilgisi ve
     anahtarı kopyalayıp gizli girişe yapıştırmak kullanıcıda.
   - Ses motoru adımı ~2,5 GB indirir; birkaç dakika sürebilir (kullanıcıya bir şey yaptırma, beklet).
3. **Hata olursa:** Betik hangi adımda durduğunu söyler. Sorunu sen çöz ve `./kur.sh --adim <ad>` ile o
   adımdan devam et. Sık sorunlar:
   - `uv`/`brew` bulunamadı → `eval "$(/opt/homebrew/bin/brew shellenv)"` sonra tekrar.
   - Model indirme hatası → internet/Hugging Face erişimi; `./kur.sh --adim ses`.
   - Mac uygulaması derlenmedi → `xcode-select -p` ve `swiftc --version`; `./kur.sh --adim uygulama`.
   - Servis açılmadı → `~/Library/Application Support/Pasam/servis/log.txt` dosyasının son satırlarına bak.
4. **Model ve izinler:** Betik sonunda Paşam açılır ve **kurulum penceresi** gelir. İlk adımda Paşam'ın
   **kendi sohbet modelini ve eforunu** sorar: Sonnet (dengeli, önerilen), Opus (en akıllı, yavaş, çok harcar),
   Haiku (hızlı, ucuz) ya da kendi API'n; efor düşük/orta/yüksek. Kullanıcıya farkı bir cümleyle anlat;
   ajanların modeli sorulmaz, Paşam işe göre kendisi seçer. Sonra izin pencereleri sırayla gelir:
   Mikrofon → Ekran Kaydı (sonra "Paşam'ı yeniden başlat") → Erişilebilirlik → Otomasyon (Finder) →
   Kişiler → Bildirimler → Tam Disk Erişimi (isteğe bağlı) → Uyku izni (macOS şifre penceresi) → Tailscale.
   Bunlara kullanıcı basar; sen her birinde yalnız "şimdi çıkan pencerede İzin Ver'e bas" kadarını söyle.
   Kullanıcının istemediği özelliğin iznini atlat (ör. ekran yönetimi istemiyorsa Ekran Kaydı ve
   Erişilebilirlik; uyku istemiyorsa uyku izni; WhatsApp istemiyorsa Kişiler). Pencere her adımı sistemden
   okuyup doğrular (yeşil "Tamam"). Doğrulamak için:
   - Servis: `nc -z 127.0.0.1 47800 && echo ayakta`
   - Uyku izni: `sudo -n -l /usr/bin/pmset schedule cancel wake "01/01/30 00:00:00" && echo tamam`
5. **Gmail / Drive** (istendiyse): abonelikle girişte Paşam, kullanıcının claude.ai bağlayıcılarını kullanır.
   claude.ai > Ayarlar > Bağlayıcılar sayfasını sen Chrome'da aç, Gmail ve Google Drive'ın bağla düğmesine
   bas; Google hesabı seçimi ve izin onayı kullanıcıda. Paşam bunları yalnız okur.
6. **Hitap:** 0. adımda başka hitap istendiyse `~/CLAUDE.md` satırını şimdi ekle.
7. **Akıllı ev** (`AKILLI_EV="evet"` ise): [servis/akilli_ev_kurulum.md](servis/akilli_ev_kurulum.md) tarifini oku ve
   uygula. Kullanıcıya her cihazın ne olduğunu, marka/modelini, odasını ve **hangi uygulamayla kullandığını**
   (eWeLink, Tuya/Smart Life, SmartThings, Mi Home, Google Home, Apple Ev, LG ThinQ, Hue…) sor; en kolay yolu
   kendin seç (önce yerel ağ / resmi API ya da hazır açık kaynak kütüphane, sonra bulut API, en son Home Assistant /
   Kısayollar / Homebridge köprüsü) ve kurulumu sen yap. Araç: `"$PASAM_EV/servis/akilli_ev.py"`. Cihaz listesi
   `$PASAM_EV/akilli-ev/cihazlar.json`, anahtarlar `$PASAM_EV/akilli-ev/.secrets` (izin 600) içinde durur; ikisi de
   repoya girmez, anahtar değerlerini ekrana yazma (`gizli-yaz --panodan`). Kullanıcı şimdi istemezse ya da
   `AKILLI_EV` boşsa Paşam ilk sohbette bir kez kendisi sorar; sonradan "akıllı evimi bağla" demek de yeter.

## 2. Telefon bağlantısı (iPhone ve Android için ortak)

- Mac'te Tailscale'i `./kur.sh` kurar; hesaba giriş tarayıcıda kullanıcı yapar (Google/Apple hesabıyla olabilir).
- Telefona Tailscale'i kullanıcı kurar (App Store / Google Play) ve **aynı hesapla** giriş yapar.
- Kurulum penceresindeki Tailscale adımı telefon kapısını açar (`tailscale serve`). Tailnet'te HTTPS kapalıysa
  Tailscale bir bağlantı verir: o sayfayı sen Chrome'da açıp HTTPS'i etkinleştir.
- Uygulama kurulunca kullanıcı karekodu telefon kamerasıyla okutur (ya da bağlantı kodunu yapıştırır).

## 3. iPhone yolu

**Açıkça söyle:** iPhone uygulaması App Store'da yok; kullanıcının kendi telefonuna kurmak için
**Apple Developer Program üyeliği** (yıllık ücretli) gerekir. Ücretsiz Apple hesabıyla (Personal Team)
uygulama yalnız 7 gün çalışır, bildirim ve Canlı Etkinlik olmaz; bunu yalnız deneme için öner.
Ayrıca tam **Xcode** gerekir (Mac App Store'dan, büyük indirme). Yoksa Mac App Store sayfasını sen aç;
"Al/Yükle" ve Apple ID şifresi kullanıcıda. Ayrıntılar: [belgeler/ios.md](belgeler/ios.md).

**A) Hesabı yoksa:** "Hesap açma ve ödemede Chrome'dan sana yardım edebilirim; şifre, iki adımlı doğrulama
ve ödemeyi sen yaparsın" de. Onay verirse developer.apple.com/programs/enroll sayfasını Chrome'da aç,
formları sen doldur (ad, adres gibi bilgileri kullanıcıya sorarak), giriş / 2FA / ödeme / sözleşme onayını
kullanıcıya bırak. Apple'ın onayı birkaç saat ile iki gün sürebilir: bu sırada Mac kurulumunu bitir,
iPhone kısmını sonraya bırak ve bunu kullanıcıya söyle.

**B) Hesabı varsa:** derleme ve imzalamayı **App Store Connect API anahtarı** ile sen yaparsın (Xcode'a
hesap girmeye gerek kalmaz; cihaz kaydı, sertifika ve profiller otomatik olur).
1. Kullanıcıya sor: "App Store Connect API anahtarın var mı?" Varsa `.p8` dosyasının yolunu, Key ID'yi ve
   Issuer ID'yi `pasam.config`'teki `ASC_*` alanlarına yaz (değerleri sohbete yazdırma; dosyadan/sayfadan oku).
2. Yoksa: "İstersen anahtarı Chrome'dan ben oluştururum" de ve onay al. Sonra:
   - appstoreconnect.apple.com > Kullanıcılar ve Erişim > Entegrasyonlar > App Store Connect API sayfasını aç
     (giriş/2FA kullanıcıda). API erişimi daha önce hiç açılmadıysa "Erişim İste" ve sözleşme onayı
     hesap sahibinde (kullanıcıda).
   - "Takım Anahtarları" altında yeni anahtar oluştur: ad "Pasam", rol **Admin** (sertifika ve profil
     oluşturabilmesi için). `.p8`'i indir: **yalnız bir kez** indirilebilir.
   - Dosyayı `~/.appstoreconnect/private_keys/` altına taşı, `chmod 600` yap. Key ID ve sayfadaki Issuer ID'yi
     `pasam.config`'e yaz. Değerleri ekrana basma.
3. **Takım kimliği:** developer.apple.com > Membership sayfasından sen oku → `IOS_TAKIM_KIMLIGI`.
4. **Paket kimliği:** kullanıcıyı uğraştırma; `com.<kullanıcı-adından-türet>.pasam` gibi benzersiz bir kimlik
   öner, onayını al → `IOS_BUNDLE_ID`. App ID'yi developer.apple.com > Identifiers'ta (Push Notifications
   açık) sen oluştur; ya da imzalamada `-allowProvisioningUpdates` kendisi oluşturur.
5. **APNs anahtarı** (bildirim + Canlı Etkinlik): developer.apple.com > Keys > (+) > APNs; sen oluştur, `.p8`'i
   repo dışına koy (izin 600) → `APNS_ANAHTAR_KIMLIGI`, `APNS_ANAHTAR_DOSYASI`.
6. **CarPlay** istendiyse: yetki başvurusu formunu ([belgeler/carplay-basvurusu.md](belgeler/carplay-basvurusu.md))
   Chrome'da sen doldur, gönder düğmesine kullanıcı bassın. Onay gelene kadar `CARPLAY_ACIK="hayir"`.
7. `./kur.sh --adim servis` ve `./kur.sh --adim ios` (kimlikleri projeye işler, `npm ci` + `pod install`).
8. **Telefon:** kullanıcıdan yalnız şunu iste: "iPhone'u kabloyla Mac'e tak, telefonda 'Bu bilgisayara güven'e
   bas; Ayarlar > Gizlilik ve Güvenlik > Geliştirici Kipi'ni aç (telefon yeniden başlar)." Sonra sen derle ve kur:
   ```sh
   cd mobil
   xcodebuild -workspace ios/Pasam.xcworkspace -scheme Pasam -configuration Release \
     -destination 'generic/platform=iOS' -derivedDataPath /tmp/pasam-ios -allowProvisioningUpdates \
     -authenticationKeyPath "$ASC_ANAHTAR_DOSYASI" -authenticationKeyID "$ASC_ANAHTAR_KIMLIGI" \
     -authenticationKeyIssuerID "$ASC_YAYINCI_KIMLIGI" build
   xcrun devicectl list devices
   xcrun devicectl device install app --device <kimlik> /tmp/pasam-ios/Build/Products/Release-iphoneos/Pasam.app
   ```
   (Değişkenleri `source pasam.config` ile oku; değerleri ekrana yazdırma.)
   Uygulama açılınca bildirim, mikrofon ve konuşma tanıma izinlerine kullanıcı "İzin Ver" der.
9. 2. bölümdeki gibi karekodla bağla.

## 4. Android yolu (deneysel)

APK'yı **sen derleyip** kullanıcıya verirsin; kullanıcı Android Studio açmaz, komut yazmaz. Ayrıntılar:
[belgeler/android.md](belgeler/android.md).
1. Kullanıcıya bir kez sor: "Derleme için Java 17 ve Android SDK'yı (birkaç GB) indirip kurayım mı?" Onay gelince:
   - Mac: `brew install --cask zulu@17 android-commandlinetools`, sonra
     `sdkmanager "platform-tools" "platforms;android-35" "build-tools;35.0.0"` (sürümleri projenin istediğine
     göre ayarla). Lisans onayı için kullanıcıya "Android SDK lisansını kabul ediyor musun?" diye sor; evet
     derse `sdkmanager --licenses`'ı sen onayla.
   - Windows: `winget install Microsoft.OpenJDK.17` ve Android komut satırı araçları; aynı `sdkmanager` adımları.
   - `JAVA_HOME` ve `ANDROID_HOME`'u ayarla. Node 20+ yoksa onu da kur.
2. `ANDROID_PAKET`'i (ör. `com.<ad>.pasam`) öner, onayını al ve `pasam.config`'e yaz;
   `python3 araclar/android_yapilandir.py`, sonra `cd mobil && npm ci && npx expo prebuild --platform android`.
3. Bildirim istenirse (isteğe bağlı): Firebase konsolunda projeyi ve Android uygulamasını Chrome'dan sen
   oluştur (Google girişi kullanıcıda), `google-services.json`'ı `mobil/`'e, hizmet hesabı anahtarını
   Paşam'ın gizli klasörüne koy (repoya ve sohbete asla). İstenmezse atla; uygulama bildirimsiz de çalışır.
4. `cd android && ./gradlew assembleRelease` → `app/build/outputs/apk/release/app-release.apk`.
   Yalnız kendi telefonuna kurulacaksa ayrı yayın imzası gerekmez. APK'yı Masaüstü'ne `Pasam.apk` adıyla kopyala.
5. Kullanıcıya ver: telefon USB ile bağlı ve USB hata ayıklama açıksa `adb install` ile sen kur (USB hata
   ayıklamayı açmak ve telefondaki onay kullanıcıda). Değilse APK'yı en kolay yolla telefona ulaştır
   (ör. kullanıcının Google Drive'ına yükle) ve yalnız "telefonda dosyayı aç, bilinmeyen kaynaklara izin ver,
   Yükle'ye bas" de.
6. 2. bölümdeki gibi karekodla bağla.

## 5. Son kontrol

Kullanıcıdan Paşam'a tıklayıp "Merhaba Paşam" demesini iste. Cevap sesli gelirse kurulum tamam. Telefon
kurulduysa telefondan da bir mesaj attır. Sonunda kısa bir özet ver: neler kuruldu, hangi izinler açık,
neler atlandı, sonradan nasıl açılır (ör. `open -a Paşam --args --kurulum`, `./kur.sh --adim ios`).

## Windows'a kurmak (deneysel)

Kullanıcı Windows'taysa `kur.sh` yerine `kur.ps1` kullanılır; ayrıntı `belgeler/windows.md`. 0. adımdaki
soruları aynı şekilde sor (iPhone uygulaması Windows'ta derlenemez, bunun için bir Mac gerekir; bunu söyle.
Android yolu Windows'ta da çalışır).

1. PowerShell'de repo klasöründe: `powershell -ExecutionPolicy Bypass -File .\kur.ps1 -KuruCalistir`, sonra
   aynı komutu `-KuruCalistir` olmadan. Betik winget ile Python 3.12, Git, ffmpeg kurar; Claude Code'u resmi
   betikle kurar; modelleri indirir; `%LOCALAPPDATA%\Pasam` altına kurar ve başlangıca ekler.
2. Sonunda ekranın tepesinde panel ve kurulum penceresi açılır: model/efor, mikrofon denemesi, bildirim,
   Tailscale + telefon karekodu.
3. Windows'ta OLMAYANLAR: planlı uyku/uyanma, telefondan Mac Ekranı, WhatsApp taslağında rehberden numara.
   Windows desteği gerçek bir makinede test edilmedi: hata çıkarsa `%LOCALAPPDATA%\Pasam\servis\log.txt`'e bak.

## Kaldırma

```sh
launchctl bootout gui/$(id -u) ~/Library/LaunchAgents/org.pasam.uygulama.plist; rm ~/Library/LaunchAgents/org.pasam.uygulama.plist
pkill -x Pasam; rm -rf "/Applications/Paşam.app"
rm -rf "$HOME/Library/Application Support/Pasam"      # geçmiş, notlar ve modeller de silinir
sudo rm -f /etc/sudoers.d/pasam-uyanma                 # uyku izni kurulduysa
tailscale serve reset                                  # telefon kapısı açıldıysa
```
Silmeden önce kullanıcıya sor; geçmiş ve notlar geri gelmez.
