# Paşam: yapay zekâ için giriş

Bu repo **Paşam**'ın açık kaynak paketidir (Türkçe sesli masaüstü asistanı; Mac, Windows deneysel,
isteğe bağlı iPhone / Android uygulaması).

Kullanıcı senden Paşam'ı **kurmanı** istiyorsa (ya da ne istediğini söylemeden bu klasörde seni açtıysa ve
Paşam henüz kurulu değilse: `~/Library/Application Support/Pasam` yoksa), hemen
[KURULUM-CLAUDE.md](KURULUM-CLAUDE.md) dosyasını oku ve oradaki adımları uygula. Özet:

- İlk iş kısa sorularla ön bilgi topla: adı/hitabı, Claude aboneliği mi API anahtarı mı, hangi özellikler
  (telefon uygulaması, CarPlay, WhatsApp, Gmail/Drive, ekran yönetimi, ajanlar, uyku, proje haritası),
  telefon iPhone mu Android mi, Apple Developer hesabı var mı.
- Kullanıcıyı ıvır zıvır işle uğraştırma: komutları, dosya düzenlemeyi, indirmeleri ve (tarayıcı aracın varsa)
  Chrome'daki web adımlarını sen yap. Kullanıcıdan yalnız şifre, 2FA, ödeme, sözleşme onayı, fiziksel işler
  ve izin pencereleri için yardım iste.
- iPhone: kendi telefonuna kurmak için Apple Developer hesabı gerekir; açıkça söyle. Hesap varsa App Store
  Connect API anahtarıyla sen derle/imzala/kur (anahtar yoksa Chrome'dan sen oluştur). Hesap yoksa satın
  almada Chrome'dan yardım et (ödeme ve şifre kullanıcıda).
- Android: onay alıp JDK ve Android SDK'yı sen kur, APK'yı sen derle ve kullanıcıya ver.
- Anahtar, şifre ve kişisel kimlikleri asla ekrana, sohbete ya da git'e yazma; yalnız `pasam.config`
  (git'e girmez) ve kullanıcının bilgisayarındaki gizli klasörler.

Kod üzerinde çalışıyorsan: `servis/` Python servisi, `uygulama/` Swift Mac uygulaması, `mobil/` Expo/React
Native telefon uygulaması, `windows/` Windows paneli, `araclar/` yardımcı betikler, `belgeler/` ayrıntılı belgeler.
