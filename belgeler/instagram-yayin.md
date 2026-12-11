# Instagram Reels zamanlanmış yayın (isteğe bağlı)

`servis/instagram_yayin.py` hazırladığın dikey videoları (1080×1920, 20–35 sn) Instagram hesabına **yalnız sen onayladıysan**
ve son yayından en az 47 saat geçtiyse Reels olarak yükler. Paylaşım olunca, hata çıkınca ve onaylı bölüm azalınca
telefonuna bildirim gelir (Paşam iPhone uygulaması kuruluysa).

## Gerekenler
- Instagram profesyonel hesap + bağlı Facebook sayfası, Meta geliştirici uygulaması.
- Belirteçte `instagram_content_publish` izni. Anahtarlar `.secrets/instagram.env` içinde:
  `IG_USER_ID`, `IG_PAGE_TOKEN` (ya da `IG_ACCESS_TOKEN`). Bu dosya depoya girmez.

## Kurulum
1. `cp servis/instagram_yayin.ornek.json servis/instagram_yayin.json`, bölümleri ve hesap adını yaz.
   Her bölümün `aciklama` dosyasında `## Açıklama` başlığı altında bir kod bloğu olarak gönderi metni durur.
2. Deneme: `python3 servis/instagram_yayin.py test` (sahte API) ve `python3 servis/instagram_yayin.py tur --kuru --saat-yoksay`
   (gerçek hesaba yalnız okuma isteği gider, hiçbir şey yüklenmez).
3. Her gün 19:30 için launchd: `~/Library/LaunchAgents/com.pasam.instagram-yayin.plist` içinde `ProgramArguments`
   `/usr/bin/env python3 <proje>/servis/instagram_yayin.py tur`, `StartCalendarInterval` Hour 19 Minute 30, `RunAtLoad` false,
   `EnvironmentVariables` PATH `/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin` (ffmpeg için). `launchctl bootstrap gui/$(id -u) <plist>`.
4. Hazır olunca: `instagram_yayin.py canli ac`. Bölüm onaylamak: `instagram_yayin.py onayla 2` (ya da Paşam'a "2. bölümü onayla" de).

Kapak: Graph API özel kapak için herkese açık adres istediğinden kapak görseli videonun başına 2 kare olarak eklenir
(`thumb_offset=0`). Yayın yalnız 19:00–23:59 arasında yapılır (Mac geç uyanırsa gece yarısı paylaşım olmasın diye).
