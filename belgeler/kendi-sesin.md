# Kendi sesini eklemek

Paşam'ın konuşma motoru (Türkçe Pocket TTS) kısa bir **örnek ses kaydından** o sesin tınısını taklit
eder. Kurulum, açık lisanslı (Apache-2.0) sentetik bir erkek sesiyle gelir: `varsayilan-erkek`.

> Yalnız **kendi** sesini ya da sesi kullanmak için **açık izin** aldığın birinin sesini kullan.
> Ünlülerin, tanıdıkların ya da herhangi birinin sesini izinsiz klonlamak hem etik değil hem de
> birçok ülkede yasa dışıdır.

## Adımlar

1. **Kayıt:** Sessiz bir odada, normal konuşma hızında 10–20 saniyelik tek parça Türkçe konuşma kaydet
   (QuickTime Player > Yeni Ses Kaydı ya da telefon). Arka plan müziği, yankı ve gürültü olmasın.
2. **Dönüştür:** 24 kHz mono WAV yap:
   ```sh
   ffmpeg -i kayit.m4a -ac 1 -ar 24000 benim-sesim.wav
   ```
3. **Koy:** `~/Library/Application Support/Pasam/servis/sesler/benim-sesim.wav`
4. **Dene:**
   ```sh
   P="$HOME/Library/Application Support/Pasam"
   "$P/.venv/bin/python" araclar/ses_dene.py "$P/servis/pocket-tr.yaml" "$P/servis/sesler/benim-sesim.wav" \
       "Merhaba patron, yeni sesim nasıl?" /tmp/deneme.wav && afplay /tmp/deneme.wav
   ```
5. **Seç:** `pasam.config` içinde `PASAM_SES="benim-sesim"`, sonra `./kur.sh --adim servis` ve Paşam'ı
   yeniden başlat: `pkill -f servis/pasam.py` (Paşam.app servisi kendisi yeniden açar).

Ses dosyaları `sesler/` klasöründe kalır, git'e girmez (`.gitignore`). Başkasıyla paylaşma.

İpucu: Ses çok hızlı/yavaş ya da robotik çıkıyorsa daha temiz ve daha uzun (20 sn) bir kayıt dene.
