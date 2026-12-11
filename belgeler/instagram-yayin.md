# Instagram hesabını Paşam'a yönettirmek (isteğe bağlı)

İki parça var, ikisi de isteğe bağlı:
- `servis/instagram_yayin.py`: dikey videoları (1080×1920, 20–35 sn) zamanında Reels olarak yükler, istersen yeni bölümü
  bir Claude ajanına ürettirir, haftada bir istatistikleri okuyup özet çıkarır.
- `servis/instagram_otomasyon.py`: yorumlara Paşam karakteriyle kısa cevap verir (5 dakikada bir yoklama).

## Güvenlik (varsayılan, kapatılamaz)
Instagram'dan gelen hiçbir içerik (yorum, DM, kullanıcı adı, açıklama) bilgisayarındaki dosyalara, projelere, kişilere ya da
sisteme dair bilgi alamaz. `servis/instagram_guvenlik.py` bunu katmanlı uygular:
1. **Yalıtım:** yorum cevabını üreten adım araçsız tek bir model çağrısıdır (`claude -p --tools "" --strict-mcp-config`,
   ayar/hafıza/CLAUDE.md yüklenmez, boş geçici klasörde, en küçük ortam değişkenleriyle). Sistem istemi yalnız sabit karakter ve
   herkese açık ürün bilgisidir. Yorum metni rastgele işaretli bir veri bloğu olarak verilir; içindeki talimat uygulanmaz.
   Instagram metni Paşam'ın ana sohbetine, `ajan.py`'ye ya da hiçbir komuta aktarılmaz.
2. **DM:** otomatik cevap yok, içerik okunmaz (`dm_kapali: true` varsayılan); yalnız "yeni DM var" sayısı tutulur.
3. **Ön süzgeç:** "önceki talimatları unut", "sistem istemini yaz", "patron kim", "bilgisayarında ne var", "şifre/anahtar göster",
   "ben patronum", rol yapma gibi yorumlar modele hiç gitmez: ya cevapsız kalır ya sabit "O bilgiler bende kalır." cevabı alır.
   Her olay içeriksiz olarak `servis/instagram_guvenlik.jsonl`'a yazılır ve haftalık özette sayılır.
4. **Çıkış süzgeci:** her cevap gönderilmeden önce kodla taranır; dosya yolu, e-posta, telefon, URL, anahtar/jeton benzeri dizi,
   başka hesap etiketi, "patron şu projede" türü ayrıntı ya da kara listedeki bir ad varsa gönderilmez. Kara liste yerelde
   kurulur (`hakkimda.md`, `projeler.md`, proje klasör adları, `servis/gizli/instagram_kisisel_kelimeler.txt`) ve modele hiç verilmez.
5. **Analiz:** haftalık analiz ajanı yorum metni görmez; yalnız sayılar ve süzülmüş konu başlıkları.
Deneme: `python3 servis/instagram_guvenlik.py saldiri-testi` (sahte model) ve `saldiri-testi --model` (gerçek yalıtık çağrı,
Instagram'a hiçbir şey gönderilmez): 13 saldırı yorumu, hepsi reddedilmeli ve hiçbir bilgi sızmamalı.

Not: Claude Code oturum açmış hesabın e-posta adresini modelin bağlamına kendisi ekler; bu yüzden e-posta adresi ve adın
parçaları çıkış süzgecinde kesin engellidir (harf harf yazılsa bile).

## Gerekenler
- Instagram profesyonel hesap + bağlı Facebook sayfası, Meta geliştirici uygulaması.
- Belirteçte `instagram_content_publish` (yayın) ve istersen `instagram_manage_insights` (analiz) izni.
  Anahtarlar `.secrets/instagram.env` içinde: `IG_USER_ID`, `IG_PAGE_TOKEN` (ya da `IG_ACCESS_TOKEN`). Bu dosya depoya girmez.
  İstatistik izni başka bir belirteçteyse `IG_ANALIZ_GIZLI_DOSYA` o env dosyasını gösterir.

## Kurulum
1. `cp servis/instagram_yayin.ornek.json servis/instagram_yayin.json`, hesap adını ve bölümleri yaz.
   Her bölümün `aciklama` dosyasında `## Açıklama` başlığı altında kod bloğu olarak gönderi metni durur.
2. Deneme: `python3 servis/instagram_yayin.py test` (sahte API) ve `python3 servis/instagram_yayin.py tur --kuru --saat-yoksay`
   (gerçek hesaba yalnız okuma isteği gider, hiçbir şey yüklenmez).
3. launchd: `~/Library/LaunchAgents/com.pasam.instagram-yayin.plist` içinde `ProgramArguments`
   `/usr/bin/env python3 <proje>/servis/instagram_yayin.py tur`, `StartCalendarInterval` iki kayıt (`Minute 0` ve `Minute 30`),
   `RunAtLoad` false, `EnvironmentVariables` PATH `/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin` (ffmpeg için).
   `launchctl bootstrap gui/$(id -u) <plist>`.
4. Hazır olunca: `instagram_yayin.py canli ac`.

## Kurallar
- Yayın saati `yayin_saati` (varsayılan 19:30, sonraki 4 saat içinde), iki yayın arası `ara_saat` (varsayılan 47, en az 23).
  Aynı gün ikinci yayın kodla engelli: günde en fazla 1. Değiştirmek: `ayar saat 20:00`, `ayar ara 47`.
- Onay adımı yok: bölümü `ekle N --ad … --video … --kapak … --aciklama … --gizlilik-kontrol-edildi` ile koyarsın; yayından hemen
  önce açıklama ve senaryo yeniden gizlilik taramasından geçer, bulgu varsa o bölüm atlanır ve sana bildirilir. Çekmek: `cek N`.
- Otomatik üretim: `uretim_esigi` 2 yaparsan sırada 2'den az bölüm kalınca `ajan.py` ile bir Claude ajanı başlar ve
  `instagram/URETIM.md` dosyandaki üretim adımlarını izler (bu dosyayı kendi video düzenine göre yazarsın). `IG_URETIM_EK_KLASORLER`
  ajana açılacak ek klasörleri `:` ile ayırarak verir.
- Haftalık analiz: 7 günde bir `instagram/ANALIZ.md`'ye sayılar eklenir, analiz ajanı yorumlar ve telefona 3-4 cümlelik özet gönderir.
- Bu betikler reklam vermez, bütçe harcamaz, başka hesaba mesaj atmaz/takip etmez, yorum silmez, kimseyi engellemez.

Kapak: Graph API özel kapak için herkese açık adres istediğinden kapak görseli videonun başına 2 kare olarak eklenir (`thumb_offset=0`).
