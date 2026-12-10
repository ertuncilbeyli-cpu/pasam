# Paşam

**Mac'inde yaşayan, Türkçe konuşan, huysuz ama sadık sesli asistan.** Ona "patron" dersin, o da sana
söylene söylene ama eksiksiz iş yapar. Beyni senin kendi **Claude Code** hesabın; sesi ve kulağı tamamen
bilgisayarında çalışan açık modeller.

- 🎙️ **Konuş, dinle:** Mac'teki çentikte duran 3B robot kafasına tıkla, konuş. Ses tanıma (Whisper) ve
  konuşma (Türkçe Pocket TTS) bilgisayarında çalışır.
- 🧠 **İş yapar:** Claude Code ile dosya okur/yazar, komut çalıştırır, program kurar, ekrana bakar,
  fare/klavye kullanır. Riskli işlerden önce mutlaka sorar; tehlikeli komutlar her durumda kapalıdır.
- 🤖 **Ajanlar:** Uzun işleri ayrı Claude ajanlarına verir, bitince sonucu sesli özetler.
- 🗂️ **Projelerini tanır:** Kurulumda `~/Projects` klasöründen otomatik proje haritası çıkarır.
- 📝 **Not defteri, medya, WhatsApp taslağı, uyku/planlı uyanma,** seçenek düğmeli sorular…
- 📱 **iPhone uygulaması (isteğe bağlı):** sohbet, not defteri, medya arşivi, Mac Ekranı (telefondan Mac'i
  görme ve yönetme), kilit ekranında Canlı Etkinlik, CarPlay'de sesli kullanım.

> Paşam bir hobi projesidir. Bilgisayarında senin adına komut çalıştırabilir; ne yaptığını görmek için
> konuşmayı izle. İzinlerin hepsini istediğin zaman Sistem Ayarları'ndan geri alabilirsin.

## Gerekenler

| | |
|---|---|
| Mac | Apple Silicon (M1 ve üstü), macOS 14 Sonoma ya da üstü, ~8 GB boş disk |
| Claude | Claude Pro/Max aboneliği (önerilen) **ya da** Anthropic API anahtarı |
| Telefon (isteğe bağlı) | iPhone + [Tailscale](https://tailscale.com) (ücretsiz) + **kendi Apple Developer hesabın** (yıllık ücretli) |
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
   kendi ses motoruyla üretilmesi; proje haritası; Mac uygulaması (`/Applications/Paşam.app`);
   oturum açılınca başlatma
7. Tailscale (isteğe bağlı) ve Paşam'ın açılması

Sonra Paşam'ın **kurulum penceresi** açılır: önce ne yapacağını sakin bir dille anlatır, sonra izinleri
**tek tek** ister (Mikrofon, Ekran Kaydı, Erişilebilirlik, Otomasyon, Kişiler, Bildirimler, Tam Disk
Erişimi, uyku izni) ve her birini doğrular. En sonda telefon bağlantısı için Tailscale'e girişi anlatır ve
telefonun okutacağı karekodu gösterir.

Kurulumu önce denemek istersen: `./kur.sh --kuru-calistir` (hiçbir şeyi değiştirmeden adımları gösterir).
Tek bir adımı yeniden çalıştırmak için: `./kur.sh --adim ses` · Pencereyi yeniden açmak için:
`open -a Paşam --args --kurulum`.

**Claude Code ile kurmak istersen:** bu repoyu klonla, Claude Code'u repo klasöründe aç ve
"KURULUM-CLAUDE.md dosyasındaki talimatlara göre Paşam'ı kur" de. Claude betiği çalıştırır, hataları
çözer ve izinleri sırayla açtırır.

## Ayarlar: `pasam.config`

İlk çalıştırmada `pasam.config.ornek` → `pasam.config` olarak kopyalanır (git'e girmez). Önemlileri:

- `CLAUDE_GIRIS` — `abonelik` (kendi girişin ve kotan) ya da `api_anahtari`
- `PASAM_MODEL`, `PASAM_EFOR` — Paşam'ın modeli ve düşünme eforu
- `PROJELER_KLASORU` — proje haritasının çıkarılacağı klasör
- `ISLEM_YETKISI` — `hayir` dersen Paşam yalnız okur
- `IOS_*`, `APNS_*`, `CARPLAY_ACIK` — iPhone uygulaması için kendi Apple kimliklerin ([belgeler/ios.md](belgeler/ios.md))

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
| `mobil/` | iPhone uygulaması (Expo / React Native + yerel Swift: CarPlay, Canlı Etkinlik, 3B kafa) |

## Sesler ve modeller (lisanslar)

Model ağırlıkları repoda **yoktur**; kurulum betiği resmi kaynaklarından indirir.

| Parça | Kaynak | Lisans |
|---|---|---|
| Konuşma motoru (kod) | [kyutai-labs/pocket-tts](https://github.com/kyutai-labs/pocket-tts) | MIT |
| Türkçe konuşma modeli | [kaanhgunay/pocket-tts-tr](https://huggingface.co/kaanhgunay/pocket-tts-tr) (Kyutai Pocket TTS tabanlı, `serdarcaglar/turkish-tts-audiobooks` ile eğitilmiş) | CC-BY-4.0 |
| Varsayılan ses örneği | [erkamk/yazgi-tts-1](https://huggingface.co/erkamk/yazgi-tts-1) `samples/male-01-dates.wav` (modelin sentetik sesi) | Apache-2.0 |
| Ses tanıma | [mlx-community/whisper-large-v3-turbo](https://huggingface.co/mlx-community/whisper-large-v3-turbo) (OpenAI Whisper) + [mlx-whisper](https://github.com/ml-explore/mlx-examples) | MIT |

CC-BY-4.0 atıf gereği: Türkçe model Kaan H. Günay'ın çalışmasıdır, Kyutai'nin Pocket TTS modeline dayanır.

**Kendi sesini eklemek** (ya da izni olan başka bir sesi): [belgeler/kendi-sesin.md](belgeler/kendi-sesin.md).
Bir başkasının sesini, açık izni olmadan klonlama.

## Gizlilik

- Sesin bilgisayarında yazıya çevrilir; Paşam'ın konuşması da bilgisayarında üretilir.
- Sorduğun sorular ve Paşam'ın kullandığı araçların sonuçları, Claude'a (Anthropic) senin hesabınla gider.
- Telefon bağlantısı yalnız senin Tailscale ağında, jetonla korunur; dışarıya port açılmaz.
- Paşam `.env`/anahtar dosyalarını kullanabilir ama değerlerini asla söylemez/yazmaz (sistem talimatında).

## Lisans

MIT — bkz. [LICENSE](LICENSE). Modellerin ve seslerin kendi lisansları yukarıda.
