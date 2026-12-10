# Claude için kurulum talimatı

Bu dosyayı okuyan Claude Code: kullanıcı senden **Paşam'ı bu bilgisayara kurmanı** istiyor (Mac; Windows için
aşağıdaki "Windows'a kurmak" bölümü). Paşam, Mac'te
çalışan Türkçe sesli bir asistan (Python servisi + Swift Mac uygulaması + isteğe bağlı iPhone uygulaması).
Aşağıdaki adımları sırayla uygula. Kullanıcıyla **Türkçe**, kısa ve sakin konuş. Her adımın sonunda ne
olduğunu bir cümleyle söyle.

## Kurallar

- Kurulum betiği `./kur.sh` her şeyi yapar; sen onu çalıştırır, çıktısını izler, hata olursa çözersin.
  Betiği değiştirmen gerekirse önce kullanıcıya söyle.
- **Gizli bilgi:** API anahtarı, şifre, `.p8` dosyası gibi değerleri asla ekrana yazma, sohbete koyma,
  komut satırına açık metin olarak verme. API anahtarını kullanıcı **kendisi** betiğin gizli girişine yazar.
- `sudo` gerektiren her şeyde şifreyi kullanıcı **kendisi** girer. Sen şifre isteme.
- macOS izin pencerelerini (Mikrofon, Ekran Kaydı, Erişilebilirlik…) sen açamazsın; kullanıcıya hangi
  düğmeye basacağını söyle. Paşam'ın kurulum penceresi bunları zaten tek tek sorar.
- Repodaki dosyalara kişisel bilgi (takım kimliği, paket kimliği, e-posta…) yazma; bunlar yalnız
  `pasam.config` içine girer ve o dosya git'e girmez.

## Adımlar

1. **Ön koşulları sor:** Mac Apple Silicon mı (`uname -m` → `arm64`), macOS 14+ mı (`sw_vers`)?
   Claude'a nasıl bağlanılacak: kendi Claude aboneliği (önerilen) mi, API anahtarı mı?
   iPhone uygulaması da isteniyor mu (Apple Developer hesabı gerekir)?

2. **Yapılandırma:** `pasam.config` yoksa `cp pasam.config.ornek pasam.config`. Kullanıcının cevabına göre
   `CLAUDE_GIRIS` (`abonelik` | `api_anahtari`) ayarla. Projeleri `~/Projects` dışındaysa
   `PROJELER_KLASORU`'nu düzelt. iPhone isteniyorsa `IOS_BUNDLE_ID` ve `IOS_TAKIM_KIMLIGI`'ni kullanıcıdan
   al (bkz. `belgeler/ios.md`).
   **Proje haritası için AÇIK ONAY iste:** kullanıcıya aynen sor: "Projelerini tarayıp her biri hakkında kısa bilgi
   edineyim mi?" ve şunu söyle: yalnız README, CLAUDE.md ve package.json okunur; .env, .secrets ve anahtar dosyaları
   asla okunmaz; harita yalnız bu bilgisayarda kalır, hiçbir yere yüklenmez (özet satırlarını kendi Claude hesabıyla
   ucuz model yazar). Evet derse proje klasörünü sor (varsayılan Mac'te `~/Projects`, Windows'ta
   `%USERPROFILE%\Projects`), `PROJELER_KLASORU`'na yaz ve `PROJE_TARAMA="evet"` yap. Hayır derse `PROJE_TARAMA="hayir"`
   yap: hiçbir şey taranmaz; kullanıcı sonra Paşam'a "projeleri tara" demekle açabilir. Cevap almadan TARAMA.

3. **Önce kuru çalıştır:** `./kur.sh --kuru-calistir --sessiz` — adımların sırayla listelendiğini gör.

4. **Kur:** `./kur.sh` çalıştır. Betik etkileşimlidir; şu noktalarda kullanıcıyı yönlendir:
   - Homebrew kurulumu Mac şifresini sorar → kullanıcı Terminal'de kendisi girer.
   - `claude_giris` adımı (abonelik): kullanıcıdan **yeni bir Terminal** penceresinde `claude` yazıp
     `/login` ile giriş yapmasını iste, sonra betikte Enter'a bassın.
   - `claude_giris` adımı (API anahtarı): betik gizli giriş açar; kullanıcı anahtarı kendisi yapıştırır.
   - Ses motoru adımı ~2,5 GB indirir; birkaç dakika sürebilir.
   Uzun komutları zaman aşımına düşürmemek için betiği arka planda çalıştırıp çıktısını izleyebilirsin,
   ama etkileşimli adımlarda kullanıcının Terminal'de olması gerekir. En kolayı: kullanıcıya
   `./kur.sh` komutunu kendi Terminal'inde çalıştırmasını söyle, sen hataları birlikte çöz.

5. **Hata olursa:** Betik hangi adımda durduğunu söyler. Sorunu çöz ve `./kur.sh --adim <ad>` ile o
   adımdan devam et. Sık sorunlar:
   - `uv`/`brew` bulunamadı → `eval "$(/opt/homebrew/bin/brew shellenv)"` sonra tekrar.
   - Model indirme hatası → internet/Hugging Face erişimi; `./kur.sh --adim ses`.
   - Mac uygulaması derlenmedi → `xcode-select -p` ve `swiftc --version`; `./kur.sh --adim uygulama`.
   - Servis açılmadı → `~/Library/Application Support/Pasam/servis/log.txt` dosyasının son satırlarına bak.

6. **Model ve izinler:** Betik sonunda Paşam açılır ve **kurulum penceresi** gelir. İlk adımda Paşam'ın
   **kendi sohbet modelini ve eforunu** sorar: Sonnet (dengeli, önerilen), Opus (en akıllı, yavaş, çok harcar),
   Haiku (hızlı, ucuz) ya da kendi API'n; efor düşük/orta/yüksek. Kullanıcıya farkı bir cümleyle anlat;
   ajanların modeli sorulmaz, Paşam işe göre kendisi seçer. Sonra pencerenin her
   adımda ne istediğini sırayla anlat: Mikrofon → Ekran Kaydı (sonra "Paşam'ı yeniden başlat") →
   Erişilebilirlik → Otomasyon (Finder) → Kişiler → Bildirimler → Tam Disk Erişimi (isteğe bağlı) →
   Uyku izni (macOS şifre penceresi) → Tailscale. İsteğe bağlı olanlar atlanabilir. Pencere her adımı
   sistemden okuyup doğrular (yeşil "Tamam").
   Doğrulamak için şunları da çalıştırabilirsin:
   - Servis: `nc -z 127.0.0.1 47800 && echo ayakta`
   - Uyku izni: `sudo -n -l /usr/bin/pmset schedule cancel wake "01/01/30 00:00:00" && echo tamam`

7. **Telefon (isteğe bağlı):**
   - Mac'te Tailscale'e giriş (menü çubuğundaki simge), iPhone'a App Store'dan Tailscale, aynı hesap.
   - Kurulum penceresindeki Tailscale adımı telefon kapısını açar (`tailscale serve`). Tailnet'te HTTPS
     kapalıysa Tailscale bir bağlantı verir; kullanıcı o sayfada HTTPS'i etkinleştirir.
   - iPhone uygulaması: `belgeler/ios.md`'deki adımlarla `./kur.sh --adim ios`, sonra Xcode'dan cihaza.
   - Uygulamada karekodu okut ya da bağlantı kodunu yapıştır.

8. **Son kontrol:** Kullanıcıdan Paşam'a tıklayıp "Merhaba Paşam" demesini iste. Cevap sesli gelirse
   kurulum tamam. Sonunda kullanıcıya kısa bir özet ver: neler kuruldu, hangi izinler açık, neler atlandı.

## Windows'a kurmak (deneysel)

Kullanıcı Windows'taysa `kur.sh` yerine `kur.ps1` kullanılır; ayrıntı `belgeler/windows.md`.

1. PowerShell'de repo klasöründe: `powershell -ExecutionPolicy Bypass -File .\kur.ps1 -KuruCalistir`, sonra
   aynı komutu `-KuruCalistir` olmadan. Betik winget ile Python 3.12, Git, ffmpeg kurar; Claude Code'u resmi
   betikle kurar; modelleri indirir; `%LOCALAPPDATA%\Pasam` altına kurar ve başlangıca ekler.
2. Sonunda ekranın tepesinde panel ve kurulum penceresi açılır: model/efor, mikrofon denemesi, bildirim,
   Tailscale + telefon karekodu.
3. Windows'ta OLMAYANLAR: planlı uyku/uyanma, telefondan Mac Ekranı, WhatsApp taslağında rehberden numara.
   Windows desteği gerçek bir makinede test edilmedi: hata çıkarsa `%LOCALAPPDATA%\Pasam\servis\log.txt`'e bak.

## Android uygulaması (deneysel)

`belgeler/android.md`: `python3 araclar/android_yapilandir.py`, sonra `npx expo prebuild --platform android`
ve `./gradlew assembleRelease` (ya da EAS Build). Bildirim için kullanıcının kendi Firebase projesi gerekir;
`google-services.json` ve hizmet hesabı anahtarı repoya girmez.

## Kaldırma

```sh
launchctl bootout gui/$(id -u) ~/Library/LaunchAgents/org.pasam.uygulama.plist; rm ~/Library/LaunchAgents/org.pasam.uygulama.plist
pkill -x Pasam; rm -rf "/Applications/Paşam.app"
rm -rf "$HOME/Library/Application Support/Pasam"      # geçmiş, notlar ve modeller de silinir
sudo rm -f /etc/sudoers.d/pasam-uyanma                 # uyku izni kurulduysa
tailscale serve reset                                  # telefon kapısı açıldıysa
```
Silmeden önce kullanıcıya sor; geçmiş ve notlar geri gelmez.
