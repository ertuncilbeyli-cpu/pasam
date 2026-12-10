# Paşam'ı Windows'a kurmak (deneysel)

> **Dürüst not:** Windows desteği yazıldı ama **gerçek bir Windows makinesinde henüz test edilmedi.**
> Yalnız statik denetimlerden geçti: PowerShell ayrıştırıcısı, betiğin her adımının "kuru" çalıştırılması,
> Python derleme/pyflakes denetimi, arayüzün tarayıcıda (three.js kafa, sohbet, kurulum penceresi) sahte
> bir servisle çizdirilmesi. İlk deneyen sen olabilirsin; sorun çıkarsa GitHub'da bildir.

## Gerekenler

- Windows 10 (2004 ve üstü) ya da Windows 11, 64 bit; ~8 GB boş disk
- **winget** (Microsoft Store'daki "Uygulama Yükleyicisi"; Windows 11'de hazır gelir)
- Claude Pro/Max aboneliği (önerilen) **ya da** Anthropic API anahtarı
- Sesli anlatım için (isteğe bağlı): Ayarlar > Saat ve dil > Konuşma'dan **Türkçe** ses

## Kurulum

PowerShell'i aç, repoyu indir ve repo klasöründe:

```powershell
git clone https://github.com/<hesap>/pasam.git
cd pasam
powershell -ExecutionPolicy Bypass -File .\kur.ps1 -KuruCalistir   # önce ne yapacağını gör
powershell -ExecutionPolicy Bypass -File .\kur.ps1
```

(Git yoksa GitHub'dan "Download ZIP" ile indirip açabilirsin.) Betik her adımı sesli anlatır ve sırayla:

1. Ön denetim (Windows sürümü, disk, winget)
2. **winget** ile Python 3.12, Git (Claude Code'un Bash aracı için), **ffmpeg** (video araçları)
3. Claude Code (resmi kurulum betiği) ve senin Claude hesabınla giriş (ya da API anahtarın)
4. Paşam'a özel Python ortamı (`%LOCALAPPDATA%\Pasam\.venv`)
5. Ses motoru: Türkçe Pocket TTS + **faster-whisper** (Mac'teki MLX Whisper'ın Windows karşılığı)
6. Servis, dokunma sesleri, proje haritası
7. Masaüstü paneli (three.js resmi npm paketinden indirilir), Başlat menüsü ve başlangıç kısayolu
8. Tailscale (isteğe bağlı) ve Paşam'ın açılması

Tek adımı yeniden çalıştırmak için: `-Adim ses` (adımlar: denetim, paketler, claude, claude_giris, python,
ses, servis, ses_varliklari, harita, arayuz, baslangic, tailscale, ac).

## Masaüstü paneli

Mac'teki çentik arayüzünün karşılığı: ekranın **tepesinden sarkan küçük siyah panel**. Aynı 3B robot kafası,
aynı durum renkleri (dinlerken mavi, düşünürken sarı, konuşurken kırmızı-turuncu). Kafaya tıkla: irkilir ve
söylenir. Mikrofon düğmesi: bas, konuş, yeniden bas. Ok düğmesi sohbeti açar. Bildirim alanındaki simgeden
paneli gizleyebilir, kurulum penceresini açabilir, servisi yeniden başlatabilirsin.

İlk açılışta **kurulum penceresi** gelir: Paşam'ın modeli ve eforu, mikrofon denemesi, bildirim denemesi,
Tailscale ve telefon karekodu. Yeniden açmak için paneldeki "Kurulum" düğmesi.

## Windows'ta neler var, neler yok?

| Özellik | Windows |
|---|---|
| Sesli sohbet, yazılı sohbet, seçenek düğmeleri, sıra | ✅ |
| Ajanlar, not defteri, proje haritası, Claude Code oturumları | ✅ |
| Ekrana bakma (`ekran.py`), fare/klavye (`fare.py`, cliclick sözdizimi) | ✅ |
| Video araçları (`video.py`, ffmpeg), telefona medya gönderme/alma | ✅ |
| Telefon uygulaması (iPhone/Android) Tailscale üzerinden | ✅ |
| Bildirim (Windows bildirimi, tepsi simgesi üzerinden) | ✅ |
| Planlı uyku ve uyanma (`uyku.py`, pmset) | ❌ yalnız Mac |
| Telefondan **Mac Ekranı** (canlı ekran izleme/yönetme) | ❌ yalnız Mac |
| WhatsApp taslağında rehberden numara bulma (Kişiler) | ❌ yalnız Mac (numara elle verilir) |
| AppleScript / Otomasyon, Tam Disk Erişimi, Mac izinleri | ❌ Mac'e özgü |

## Sorun çözme

- **Servis günlüğü:** `%LOCALAPPDATA%\Pasam\servis\log.txt`
- **Ses gelmiyor:** Ayarlar > Gizlilik ve güvenlik > Mikrofon > "Masaüstü uygulamalarının mikrofona
  erişmesine izin ver" açık olmalı. Kurulum penceresindeki "Mikrofonu dene" düzeyi gösterir.
- **Ses tanıma yavaş:** `pasam.config` içinde `WHISPER_MODELI="small"` (ya da `medium`), sonra
  `kur.ps1 -Adim servis`. NVIDIA ekran kartı varsa faster-whisper onu kendisi kullanır.
- **Claude bulunamadı:** yeni bir PowerShell penceresi aç (PATH yenilenir) ve `claude --version` dene.
- **Panel görünmüyor:** WebView2 çalışma zamanı gerekir (Windows 11'de hazır; Windows 10'da Microsoft
  Edge WebView2 Runtime'ı kur).

## Kaldırma

Başlangıç ve Başlat menüsündeki "Paşam" kısayollarını sil, paneli tepsi simgesinden kapat, sonra
`%LOCALAPPDATA%\Pasam` klasörünü sil (sohbet geçmişi, notlar ve modeller de silinir). Telefon kapısı açıldıysa:
`tailscale serve reset`.
