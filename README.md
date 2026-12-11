# Paşam

📄 **Kurulum soruları (PDF):** [Türkçe](docs/pasam-kurulum-sorulari-tr.pdf) · [English](docs/pasam-setup-questions-en.pdf)
— Paşam'ı yapay zekâna kurdururken karşına çıkacak sorular, yardım istenecek anlar, gereken hesaplar ve izinler.

<div align="center">

https://github.com/ertuncilbeyli-cpu/pasam/releases/download/tanitim-videosu/pasam-github-yatay-web.mp4

<video src="https://github.com/ertuncilbeyli-cpu/pasam/releases/download/tanitim-videosu/pasam-github-yatay-web.mp4" controls muted width="100%"></video>

<sub>Tanıtım videosu (2 dk). Dikey sürüm: <a href="https://github.com/ertuncilbeyli-cpu/pasam/releases/download/tanitim-videosu/pasam-github-dikey-web.mp4">indir</a> · Müzik: Envato Elements lisanslı.</sub>

</div>

**Bilgisayarında yaşayan, Türkçe konuşan, huysuz ama sadık sesli asistan.** (Mac; Windows deneysel) Ona "patron" dersin, o da sana
söylene söylene ama eksiksiz iş yapar. Beyni senin kendi **Claude Code** hesabın; sesi ve kulağı tamamen
bilgisayarında çalışan açık modeller.

- 🎙️ **Konuş, dinle:** Mac'teki çentikte duran 3B robot kafasına tıkla, konuş. Ses tanıma (Whisper) ve
  konuşma (Türkçe Pocket TTS) bilgisayarında çalışır.
- 🧠 **İş yapar:** Claude Code ile dosya okur/yazar, komut çalıştırır, program kurar, ekrana bakar,
  fare/klavye kullanır. Riskli işlerden önce mutlaka sorar; tehlikeli komutlar her durumda kapalıdır.
- 🤖 **Ajanlar:** Uzun işleri ayrı Claude ajanlarına verir, bitince sonucu sesli özetler.
- 🗂️ **Projelerini tanır (izin verirsen):** Kurulum sorar; evet dersen proje klasöründeki her proje için tek satırlık
  yerel bir harita çıkarır (yalnız README/CLAUDE.md/package.json; `.env` ve anahtar dosyaları asla okunmaz).
  Hayır dersen hiçbir şey taranmaz; sonra Paşam'a "projeleri tara" demen yeter. Harita haftada bir kendiliğinden yenilenir.
- 🎬 **Video ve medya:** telefona fotoğraf/video/belge gönderir, telefondan dosya alır; ffmpeg ile keser,
  birleştirir, altyazı ve müzik ekler, dikey yapar, dönüştürür, ekran görüntüsü alır.
- 📝 **Not defteri, WhatsApp taslağı, uyku/planlı uyanma,** seçenek düğmeli sorular…
- 🏠 **Akıllı ev (isteğe bağlı):** kurulumda ya da ilk sohbette sorar; TV, priz, ampul gibi cihazlarının markasını
  ve hangi uygulamayla kullandığını öğrenip en kolay bağlantı yolunu kendisi kurar (Samsung/LG TV ve Hue yerel ağdan,
  Tuya, eWeLink, SmartThings, Xiaomi, Home Assistant, Apple Ev/Kısayollar…). Sonra "salon ışığını kapat", "TV'nin
  sesini kıs" demen yeter. Cihaz listesi ve anahtarlar yalnız senin bilgisayarında durur: [belgeler/akilli-ev.md](belgeler/akilli-ev.md)
- 🧭 **Beynini sen seçersin:** kurulumda Paşam'ın modeli (Sonnet, Opus, Haiku ya da kendi API'n) ve eforu;
  ajanların modelini ise işe göre, az token harcayacak şekilde Paşam kendisi seçer.
- 📱 **iPhone uygulaması (isteğe bağlı):** sohbet, not defteri, medya arşivi, Mac Ekranı (telefondan Mac'i
  görme ve yönetme), kilit ekranında Canlı Etkinlik, CarPlay'de sesli kullanım (arabadan gelen işlem
  isteklerinde iki kez onay sorar, tehlikeli işleri hiç yapmaz).
- 🤖 **Android uygulaması (deneysel):** aynı uygulama; Canlı Etkinlik yerine süren bildirim, Firebase bildirimleri.
- 🪟 **Windows (deneysel):** ekranın tepesinde aynı kafayla küçük panel, tek komutla kurulum (`kur.ps1`).

> Paşam bir hobi projesidir. Bilgisayarında senin adına komut çalıştırabilir; ne yaptığını görmek için
> konuşmayı izle. İzinlerin hepsini istediğin zaman Sistem Ayarları'ndan geri alabilirsin.

## Gerekenler

| | |
|---|---|
| Mac | Apple Silicon (M1 ve üstü), macOS 14 Sonoma ya da üstü, ~8 GB boş disk |
| ya da Windows (deneysel) | Windows 10 (2004+) / 11, 64 bit, winget, ~8 GB boş disk — [belgeler/windows.md](belgeler/windows.md) |
| Claude | Claude Pro/Max aboneliği (önerilen) **ya da** Anthropic API anahtarı |
| Telefon (isteğe bağlı) | iPhone + [Tailscale](https://tailscale.com) (ücretsiz) + **kendi Apple Developer hesabın** (yıllık ücretli) |
| ya da Android (deneysel) | Android telefon + Tailscale; APK'yı kendin derlersin — [belgeler/android.md](belgeler/android.md) |
| CarPlay (isteğe bağlı) | Apple'dan ayrı yetki başvurusu: [belgeler/carplay-basvurusu.md](belgeler/carplay-basvurusu.md) |

## Kurulum (tek komut)

```sh
git clone https://github.com/<hesap>/pasam.git
cd pasam
./kur.sh
```

Betik her adımı Türkçe **sesli** anlatır (önce macOS'un sesiyle, ses motoru kurulunca Paşam'ın kendi
sesiyle) ve sırayla şunları yapar:

1. Ön denetim (macOS sürümü, işlemci, disk)
2. Xcode komut satırı araçları, Homebrew
3. Python 3.12, uv, cliclick, ffmpeg, Node, OpenSSL
4. Claude Code ve **senin** Claude hesabınla giriş (ya da kendi API anahtarın)
5. Paşam'a özel Python ortamı ve ses motoru (modeller Hugging Face'teki resmi depolarından indirilir)
6. Servis; uygulamalara gömülen kısa seslerin (kafaya dokununca söylenen tepkiler, CarPlay uyarıları)
   kendi ses motoruyla üretilmesi; proje haritası (yalnız onay verirsen); Mac uygulaması (`/Applications/Paşam.app`);
   oturum açılınca başlatma
7. Tailscale (isteğe bağlı) ve Paşam'ın açılması

Sonra Paşam'ın **kurulum penceresi** açılır: önce ne yapacağını sakin bir dille anlatır ve **beynini**
sorar: hangi model (Sonnet dengeli ve önerilen; Opus en akıllı ama yavaş ve kotanı çabuk bitirir; Haiku en
hızlı ve en ucuz; ya da kendi API anahtarın) ve hangi efor (düşük hızlı ve az harcar, yüksek zor işlerde daha
dikkatli ama yavaş ve pahalı). Sonra izinleri
**tek tek** ister (Mikrofon, Ekran Kaydı, Erişilebilirlik, Otomasyon, Kişiler, Bildirimler, Tam Disk
Erişimi, uyku izni) ve her birini doğrular. En sonda telefon bağlantısı için Tailscale'e girişi anlatır ve
telefonun okutacağı karekodu gösterir.

Kurulumu önce denemek istersen: `./kur.sh --kuru-calistir` (hiçbir şeyi değiştirmeden adımları gösterir).
Tek bir adımı yeniden çalıştırmak için: `./kur.sh --adim ses` · Pencereyi yeniden açmak için:
`open -a Paşam --args --kurulum`.

**Windows'ta (deneysel):** PowerShell'de repo klasöründe
`powershell -ExecutionPolicy Bypass -File .\kur.ps1` — ayrıntı ve Windows'ta olmayan özellikler:
[belgeler/windows.md](belgeler/windows.md).

### En kolayı: yapay zekâna kurdur

Bu repoyu indir, Claude Code'u (ya da benzeri bir kod yapay zekâsını) repo klasöründe aç ve
"Paşam'ı kur" de. Yapay zekâ [KURULUM-CLAUDE.md](KURULUM-CLAUDE.md)'deki yönergeyi izler:

- Önce birkaç kısa soru sorar: adın ve sana nasıl hitap edilsin, Claude aboneliği mi API anahtarı mı,
  hangi özellikleri istiyorsun (telefon uygulaması, CarPlay, WhatsApp, Gmail/Drive, ekran yönetimi,
  ajanlar, uyku…), telefonun iPhone mu Android mi, Apple Developer hesabın var mı.
- Sonra kurulumu **kendisi** yürütür: komutları çalıştırır, hataları çözer, gerekirse Chrome'unu kullanarak
  web sayfalarındaki adımları (ör. App Store Connect API anahtarı, APNs anahtarı, Firebase projesi) kendisi yapar.
- Senden yalnız yapamadığı şeyleri ister: şifre, iki adımlı doğrulama, ödeme, sözleşme onayı, izin
  pencereleri ve telefonu kabloyla bağlamak gibi fiziksel işler.
- **iPhone:** kendi telefonuna kurmak için **Apple Developer hesabı** (yıllık ücretli) gerekir. Hesabın yoksa
  açarken Chrome'dan yardım eder; ödemeyi ve şifreyi sen yaparsın.
- **Android:** gereken araçları (Java, Android SDK) senin onayınla indirir, APK'yı derleyip sana verir.

Anahtarların ve kişisel bilgilerin yalnız senin bilgisayarında kalır; repoya girmez.

## Ayarlar: `pasam.config`

İlk çalıştırmada `pasam.config.ornek` → `pasam.config` olarak kopyalanır (git'e girmez). Önemlileri:

- `CLAUDE_GIRIS` — `abonelik` (kendi girişin ve kotan) ya da `api_anahtari`
- `PASAM_MODEL`, `PASAM_EFOR` — Paşam'ın modeli ve düşünme eforu (boş bırakırsan kurulum penceresi sorar;
  sonradan pencereden değiştirebilirsin: `open -a Paşam --args --kurulum`)
- `PROJELER_KLASORU` — proje haritasının çıkarılacağı klasör
- `PROJE_TARAMA` — `evet` / `hayir`; boşsa kurulum sorar (projeleri tarama izni)
- `ISLEM_YETKISI` — `hayir` dersen Paşam yalnız okur
- `IOS_*`, `APNS_*`, `CARPLAY_ACIK` — iPhone uygulaması için kendi Apple kimliklerin ([belgeler/ios.md](belgeler/ios.md))
- `ANDROID_PAKET`, `FCM_HIZMET_HESABI` — Android uygulaması ([belgeler/android.md](belgeler/android.md))

Değiştirdikten sonra `./kur.sh` yeniden çalıştır (yalnız gerekenleri günceller; sohbet geçmişin, notların
ve medyan korunur).

## Nerede ne var?

| Yol | İçerik |
|---|---|
| `~/Library/Application Support/Pasam/` | Kurulu servis, Python ortamı, modeller, ayarlar, sohbet geçmişi, notlar |
| `…/Pasam/servis/gizli/` | API anahtarı, APNs anahtarı, telefon jetonları (yalnız bu Mac'te; izin 700) |
| `/Applications/Paşam.app` | Mac uygulaması |
| `servis/` | Python servisi (ses, Claude bağlantısı, telefon kapısı, ajanlar, notlar, medya…) |
| `uygulama/` | Mac uygulaması (Swift: çentik arayüzü, 3B kafa, kurulum sihirbazı) |
| `mobil/` | iPhone ve Android uygulaması (Expo / React Native; iPhone'da yerel Swift: CarPlay, Canlı Etkinlik, 3B kafa) |
| `windows/`, `kur.ps1` | Windows masaüstü paneli (pywebview + three.js) ve kurulumu (deneysel) |
| `%LOCALAPPDATA%\Pasam\` | Windows'ta kurulu servis, ortam, modeller ve verin |

## Platformlar: ne nerede çalışır?

| Özellik | Mac | Windows (deneysel) | iPhone | Android (deneysel) |
|---|---|---|---|---|
| Sesli/yazılı sohbet, ajanlar, not defteri, proje haritası | ✅ | ✅ | ✅ | ✅ |
| 3B robot kafası | ✅ SceneKit | ✅ three.js | ✅ SceneKit | ✅ SVG |
| Ekrana bakma, fare/klavye | ✅ | ✅ | — | — |
| Video araçları (ffmpeg), medya gönderme/alma | ✅ | ✅ | ✅ (alır/gönderir) | ✅ (alır/gönderir) |
| Planlı uyku ve uyanma | ✅ | ❌ | — | — |
| Akıllı ev (TV, priz, ampul) | ✅ | ✅ (Kısayollar ve mDNS keşfi hariç) | ✅ (sesle, Mac üzerinden) | ✅ (sesle, bilgisayar üzerinden) |
| Telefondan Mac Ekranı | ✅ | ❌ (Windows ekranı izlenemez) | ✅ | ✅ |
| WhatsApp taslağında rehberden numara | ✅ | ❌ | — | — |
| Kilit ekranında süren durum | — | — | ✅ Canlı Etkinlik | ✅ süren bildirim |
| Arabada | — | — | ✅ CarPlay (Apple yetkisiyle) | ❌ Android Auto yok |
| Bildirimler | ✅ | ✅ | ✅ APNs | ✅ Firebase |

Windows ve Android sürümleri **gerçek cihazda test edilmedi**; yalnız statik denetimlerden geçti
(ayrıntı belgelerinde). Sorun görürsen bildir.

## Video ve medya

Paşam'a "masaüstündeki videonun ilk 30 saniyesini kes", "bu iki videoyu birleştir, altına şu altyazıyı ekle",
"dikey yap ve müzik koy, telefona gönder" gibi şeyler söyleyebilirsin. Bunun için `servis/video.py`
(ffmpeg: `kes`, `birlestir`, `altyazi`, `muzik`, `boyut`, `cevir`, `sikistir`, `kare`, `sessiz`, `ekran`) ve
`servis/medya.py` (telefona gönderme) kullanılır; telefondan gönderdiğin dosyaları da düzenleyebilir.
ffmpeg'i kurulum kurar (Mac: Homebrew, Windows: winget). Not: Homebrew'un ffmpeg'i altyazıyı görüntüye
gömemez (libass yok); o durumda altyazı ayrı iz olarak eklenir. Sıfırdan animasyonlu video için:
[belgeler/remotion.md](belgeler/remotion.md).

## Sesler ve modeller (lisanslar)

Model ağırlıkları repoda **yoktur**; kurulum betiği resmi kaynaklarından indirir.

| Parça | Kaynak | Lisans |
|---|---|---|
| Konuşma motoru (kod) | [kyutai-labs/pocket-tts](https://github.com/kyutai-labs/pocket-tts) | MIT |
| Türkçe konuşma modeli | [kaanhgunay/pocket-tts-tr](https://huggingface.co/kaanhgunay/pocket-tts-tr) (Kyutai Pocket TTS tabanlı, `serdarcaglar/turkish-tts-audiobooks` ile eğitilmiş) | CC-BY-4.0 |
| Varsayılan ses örneği | [erkamk/yazgi-tts-1](https://huggingface.co/erkamk/yazgi-tts-1) `samples/male-01-dates.wav` (modelin sentetik sesi) | Apache-2.0 |
| Ses tanıma (Mac) | [mlx-community/whisper-large-v3-turbo](https://huggingface.co/mlx-community/whisper-large-v3-turbo) (OpenAI Whisper) + [mlx-whisper](https://github.com/ml-explore/mlx-examples) | MIT |
| Ses tanıma (Windows) | [faster-whisper](https://github.com/SYSTRAN/faster-whisper) + [mobiuslabsgmbh/faster-whisper-large-v3-turbo](https://huggingface.co/mobiuslabsgmbh/faster-whisper-large-v3-turbo) | MIT |
| Windows paneli | [three.js](https://github.com/mrdoob/three.js) (kurulumda indirilir), [pywebview](https://github.com/r0x0r/pywebview), [pystray](https://github.com/moses-palmer/pystray) | MIT / BSD-3 / LGPL-3 |

CC-BY-4.0 atıf gereği: Türkçe model Kaan H. Günay'ın çalışmasıdır, Kyutai'nin Pocket TTS modeline dayanır.

**Kendi sesini eklemek** (ya da izni olan başka bir sesi): [belgeler/kendi-sesin.md](belgeler/kendi-sesin.md).
Bir başkasının sesini, açık izni olmadan klonlama.

## Gizlilik

- Sesin bilgisayarında yazıya çevrilir; Paşam'ın konuşması da bilgisayarında üretilir.
- Sorduğun sorular ve Paşam'ın kullandığı araçların sonuçları, Claude'a (Anthropic) senin hesabınla gider.
- Telefon bağlantısı yalnız senin Tailscale ağında, jetonla korunur; dışarıya port açılmaz.
- Kendi API anahtarını girersen yalnız bu bilgisayarda, Paşam'ın gizli klasöründe (izinleri kısıtlı) durur.
- Android bildirimleri senin kendi Firebase projenle gider; Paşam'ın ortak bir sunucusu yoktur.
- Proje haritası yalnız onayınla çıkarılır ve bu bilgisayarda kalır; `.env`, `.secrets`, anahtar/sertifika dosyaları
  okunmaz. Özet satırları senin Claude hesabınla ucuz modelle yazılır; `servis/ayar.json`'da `"harita_modeli": "yerel"`
  dersen hiç model çağrılmaz. Kapatmak: Paşam'a "taramayı kapat" de.
- Paşam'ın kalıcı hafızası (`servis/hakkimda.md`) ve iş defteri (`servis/isler.json`) yalnız bu bilgisayarda durur,
  depoya girmez. Paşam konuşurken öğrendiği kalıcı bilgileri kendiliğinden buraya yazar; şifre/anahtar gibi gizli
  bilgiyi araç reddeder. Gece bakımı (03:30) ajan artıklarını Çöp Kutusu'na taşır (kalıcı silmez) ve günün
  konuşmalarından kaçanları tamamlar. WhatsApp mesajı hazırlarken son konuşmaya yalnız okuma kipinde bakılır;
  mesaj içerikleri hiçbir yere kaydedilmez.
- Paşam `.env`/anahtar dosyalarını kullanabilir ama değerlerini asla söylemez/yazmaz (sistem talimatında).

## Lisans

MIT — bkz. [LICENSE](LICENSE). Modellerin ve seslerin kendi lisansları yukarıda.
