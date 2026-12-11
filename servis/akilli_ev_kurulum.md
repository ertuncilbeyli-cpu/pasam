# Akıllı ev kurulumu (Paşam ve kurulumu yapan yapay zekâ için tarif)

Amaç: kullanıcının TV, priz, ampul gibi cihazlarını Paşam'a bağlamak; sonra sesle "salon ışığını kapat",
"TV'nin sesini kıs" diyebilsin. Araç: `akilli_ev.py` (Paşam'ın servis klasöründe). Kullanıcıyı uğraştırma:
komutları, ayarları ve web adımlarını sen yap. Kullanıcıdan yalnız şunları iste: hesaba giriş ve şifre, 2FA,
TV ekranında "İzin ver", köprü düğmesine basmak, telefon uygulamasında bir QR okutmak gibi fiziksel işler.

## Gizlilik (KESİN)

- Cihaz listesi: `<Paşam>/akilli-ev/cihazlar.json`. Anahtarlar: `<Paşam>/akilli-ev/.secrets` (izin 600). İkisi de
  repoya girmez. Bu klasörün dışına (proje klasörü, not, HAKKIMDA, sohbet) cihaz kimliği ya da anahtar yazma.
- Anahtar/jeton/şifre değerini asla ekrana basma, sohbete yazma, komut satırına açık metin koyma.
  Web sayfasındaki anahtarı panoya kopyala (sayfadaki "Kopyala" düğmesi ya da seçip Cmd+C), sonra
  `akilli_ev.py gizli-yaz <AD> --panodan` çalıştır: değer panodan okunur, dosyaya yazılır, pano temizlenir.
- Şifreyi Paşam istemez. Şifreli girişler kullanıcının kendi Terminal penceresinde ya da tarayıcıda olur.
- `ekle --ayar` içine anahtar konmaz (araç reddeder). Ayarda yalnız IP, MAC, cihaz numarası gibi şeyler durur.

## 1. Sor (tek seferde, kısa)

1. "Akıllı ev aletlerini ve TV'ni de bağlamak ister misin?" Hayır → `akilli_ev.py teklif istemiyor`, bitti.
2. Evet ise her cihaz için: **ne** (TV, priz, ampul, şalter, klima, robot süpürge…), **marka ve model**
   (bilmiyorsa kutusundaki ya da uygulamadaki adı yeter), **hangi odada**, **hangi uygulamayla kullanıyor**
   (eWeLink, Tuya / Smart Life, SmartThings, Mi Home, Google Home, Apple Ev, LG ThinQ, Hue, markanın kendi uygulaması).
3. Evde Home Assistant ya da Homebridge var mı? (Varsa çoğu iş kısalır.)

Cevapları kendin not al; tekrar sorma. Sonra kullanıcıya her cihaz için seçtiğin yolu tek cümleyle söyle.

## 2. Yol seçimi (öncelik sırası)

1. **Yerel ağ, resmi API** (internet gerekmez, hızlı): Samsung TV, LG TV, Philips Hue, Shelly, Tasmota, WLED.
2. **Hazır açık kaynak kütüphane** ile yerel ağ: Tuya (tinytuya), Xiaomi (python-miio), LG (aiowebostv).
3. **Bulut API** (markanın resmi geliştirici API'si): eWeLink, SmartThings, Tuya bulut.
4. **Köprü**: kullanıcıda Home Assistant varsa `homeassistant` sürücüsü (her markayı kapsar); Apple Ev'deki
   cihazlar için macOS **Kısayollar** (`kisayol` sürücüsü); yalnız Homebridge eklentisi olan cihazlar için
   Homebridge → Apple Ev → Kısayollar.

Önce `akilli_ev.py kesfet` çalıştır: ağdaki TV'leri, Hue köprüsünü, eWeLink/Shelly/HomeKit/Home Assistant
cihazlarını ve IP'lerini gösterir. `akilli_ev.py surucular` her sürücünün istediği ayarı ve anahtarı listeler.

Kalıcı olsun diye: TV ve köprüler gibi IP ile bağlanan cihazlara modemden **sabit IP** (DHCP rezervasyonu)
verilmesini öner; modem arayüzüne girmek kullanıcıda (şifre), sayfayı bulmak sende.

## 3. Hazır tarifler

### Samsung TV (Tizen, 2016 ve sonrası) → `samsung_tv` (yerel)
1. `kesfet` ile IP'yi bul. `akilli_ev.py ekle --ad "Salon TV" --surucu samsung_tv --tur tv --oda salon --ayar ip=<IP>`
2. TV açıkken `akilli_ev.py esle "Salon TV"` → kullanıcı TV ekranındaki soruda **İzin ver**'i seçer. Jeton ve
   MAC adresi kendiliğinden kaydedilir.
3. TV'yi sesle **açabilmek** için TV'de: Ayarlar > Genel > Ağ > Uzman Ayarları > **Mobil Cihazla Aç: Açık**
   (kablosuz TV'de şart). Kapatma, ses, kanal, tuşlar bu ayar olmadan da çalışır.
4. Dene: `yap "Salon TV" ses -2`, `yap "Salon TV" kanal 5`, `yap "Salon TV" kapat`, sonra `ac`.
- 2016 öncesi Samsung (port 55000) bu sürücüyle çalışmaz → SmartThings ya da Home Assistant yolu.

### LG TV (webOS) → `lg_tv` (yerel)
1. `akilli_ev.py paket lg` (aiowebostv kütüphanesi). `ekle --ad "TV" --surucu lg_tv --tur tv --ayar ip=<IP> mac=<MAC>`
   MAC: TV'de Ayarlar > Genel > Hakkında / Ağ > Wi-Fi > Gelişmiş, ya da TV açıkken `arp -n <IP>`.
2. `esle "TV"` → TV'de bağlantı isteğini **Kabul et**.
3. Açma için TV'de: Ayarlar > Genel > Cihazlar > **Mobil ile TV'yi aç** (ya da "LG Connect Apps") açık olmalı.

### LG ThinQ (klima, çamaşır makinesi, buzdolabı)
LG'nin resmi **ThinQ Connect** API'si kişisel erişim jetonuyla (PAT) çalışır: connect-pat.lgthinq.com. En az uğraş:
Home Assistant'ın resmi "LG ThinQ" entegrasyonu (PAT ile) → `homeassistant` sürücüsü. Home Assistant yoksa
ve kullanıcı yalnız aç/kapat istiyorsa `http` sürücüsüyle ThinQ Connect uç noktaları tanımlanabilir
(güncel belgeyi oku, jetonu `gizli-yaz THINQ_PAT --panodan`, başlıklarda `{gizli:THINQ_PAT}`).

### Philips Hue → `hue` (yerel)
1. `kesfet` köprünün IP'sini verir. `ekle --ad "Bütün ışıklar" --surucu hue --tur isik --ayar ip=<IP> grup=0`
2. `esle "Bütün ışıklar"` → kullanıcı 30 sn içinde köprünün üstündeki yuvarlak düğmeye basar.
3. `akilli_ev.py ice-aktar hue` → her ampul ve Hue uygulamasındaki her oda ayrı cihaz olarak eklenir.

### Tuya / Smart Life (ve onun beyaz etiketli uygulamaları) → `tuya`
Gosund, Nous, LSC, Teckin, Blitzwolf, Ledvance, Tuya Smart, Smart Life… çoğu Tuya altyapısıdır.
1. `akilli_ev.py paket tuya` (tinytuya).
2. Tuya geliştirici hesabı (ücretsiz): iot.tuya.com → kullanıcı Tuya/Smart Life hesabıyla ya da yeni hesapla girer.
   Sen Chrome'da: Cloud > Development > **Create Cloud Project** (Industry: Smart Home, Development Method:
   Smart Home, veri merkezi: kullanıcının uygulamadaki bölgesi; Türkiye hesapları genelde **Central Europe**).
   Proje > Devices > **Link App Account** > QR kodu göster → kullanıcı Smart Life uygulamasında
   (Ben > sağ üst tarama) okutup onaylar. Proje "Overview"daki **Access ID** ve **Access Secret**'ı panoya kopyala:
   `gizli-yaz TUYA_ERISIM_KIMLIGI --panodan`, `gizli-yaz TUYA_ERISIM_SIRRI --panodan`.
3. `akilli_ev.py ice-aktar tuya eu` (bölge: eu / us / cn / in) → hesaptaki bütün cihazlar, yerel anahtarlarıyla
   (local key) eklenir; ağda bulunanların IP'si de yazılır. Komutlar önce yerel ağdan, olmazsa buluttan gider.
4. Çok kanallı şalterde kanal `--ayar anahtar_dp=2` gibi; emin değilsen `yap "<cihaz>" durum` çıktısına bak.
- Cihazı uygulamadan silip yeniden eklemek yerel anahtarı değiştirir → `ice-aktar tuya` yeniden.

### eWeLink / Sonoff → `ewelink` (resmi v2 bulut API)
1. Geliştirici kimliği: dev.ewelink.cc → kullanıcı eWeLink hesabıyla girer; sen Chrome'da kişisel
   geliştirici başvurusunu ve yeni uygulamayı oluştur (Redirect URL: `http://127.0.0.1:47812/ewelink`).
   Onay birkaç gün sürebilir; bunu kullanıcıya söyle. **APPID** ve **APP SECRET**'ı panodan kaydet:
   `gizli-yaz EWELINK_APPID --panodan`, `gizli-yaz EWELINK_SECRET --panodan`.
2. `akilli_ev.py giris ewelink` → tarayıcıda eWeLink girişi açılır, kullanıcı girer; jetonlar kaydedilir
   (30 gün geçerli, kendiliğinden yenilenir; 60 gün hiç kullanılmazsa giriş yeniden).
   Uygulamada OAuth kapalıysa: kullanıcının kendi Terminal'inde `akilli_ev.py giris ewelink --sifre` (şifreyi kendisi yazar).
3. `akilli_ev.py ice-aktar ewelink` → bütün cihazlar (çok kanallı şalterin her kanalı ayrı) eklenir.
- Geliştirici onayı beklenemiyorsa ve Home Assistant varsa: HACS'tan **SonoffLAN** (AlexxIT) entegrasyonu
  (yerel ağdan çalışır) → `homeassistant` sürücüsü.

### Samsung SmartThings → `smartthings` (bulut)
1. account.smartthings.com/tokens → kullanıcı Samsung hesabıyla girer; sen yeni jeton oluştur (Devices: list,
   see, control izinleri) → `gizli-yaz SMARTTHINGS_JETON --panodan`.
2. `akilli_ev.py ice-aktar smartthings` → aç/kapat yeteneği olan cihazlar eklenir.
- DİKKAT: SmartThings'in yeni kişisel jetonları **24 saat** geçerli. Deneme için iyi; kalıcı kullanım için
  Home Assistant'ın resmi SmartThings entegrasyonu (OAuth, kendiliğinden yenilenir) ya da cihazın yerel yolu
  (Samsung TV → `samsung_tv`) tercih edilir. Bunu kullanıcıya söyle.

### Xiaomi / Mi Home (MIoT; Yeelight dahil) → `xiaomi` (yerel)
1. `akilli_ev.py paket xiaomi` (python-miio).
2. Cihaz jetonu (32 haneli token): açık kaynak **Xiaomi-cloud-tokens-extractor** (github.com/PiotrMachowski).
   Bunu kullanıcının kendi Terminal penceresinde çalıştır (Xiaomi şifresini ve 2FA'yı kullanıcı yazar); çıktıdaki
   jetonu kullanıcı panoya kopyalar, sen `gizli-yaz XIAOMI_<KİMLİK>_JETON --panodan` (KİMLİK = `liste`deki cihazın
   `kimlik` alanı; cihazı önce `ekle` ile ekle). Aynı çıktı cihazın IP'sini ve modelini de verir.
3. `ekle --ad "Masa lambası" --surucu xiaomi --tur isik --ayar ip=<IP>`; aç/kapat özelliği çoğu cihazda 2/1.
   Değilse home.miot-spec.com'da modeli ara, "on" / "switch-status" özelliğinin siid/piid'ini `--ayar guc=S/P` yaz.
- Yeelight ampulde Yeelight uygulamasında "LAN Kontrol" açık olmalı.

### Google Home
Google Home'un Mac'ten kullanılabilen genel bir kontrol API'si yok. Sırayla:
1. Cihazın asıl markasını bul (Google Home'a bağlanan priz/ampullerin çoğu Tuya, eWeLink, Xiaomi, Hue…) ve o tarifi uygula.
2. Cihaz **Matter** destekliyorsa Google Home'dan eşleştirme kodu al (cihaz > Ayarlar > Bağlı Matter uygulamaları),
   Apple Ev'e de ekle → Kısayollar yolu.
3. Home Assistant varsa (Google Cast ve Matter entegrasyonları) → `homeassistant`.
Chromecast / Google TV: Home Assistant "Google Cast" ya da Android TV Remote entegrasyonu.

### Apple Ev (HomeKit / Matter) → `kisayol` (macOS Kısayollar)
1. Mac aynı iCloud hesabıyla Ev'e bağlı olmalı. Kısayollar uygulamasında her eylem için bir kısayol:
   ör. "Paşam Salon Işığı Aç" (Ev > "Ev aksesuarını denetle" > aç). Kullanıcı bilgisayar başındaysa bunu ekrandan
   sen yap (fare aracıyla), değilse sonraya bırak.
2. `ekle --ad "Salon ışığı" --surucu kisayol --tur isik --ayar ac="Paşam Salon Işığı Aç" kapat="Paşam Salon Işığı Kapat"`
   (durum için metin döndüren bir kısayol da `durum=` ile verilebilir.)

### Home Assistant (her marka için köprü) → `homeassistant`
1. HA > Profil > Güvenlik > **Uzun ömürlü erişim jetonu** oluştur → `gizli-yaz HOMEASSISTANT_JETON --panodan`.
2. `akilli_ev.py ice-aktar homeassistant http://homeassistant.local:8123` → ışık, priz, medya oynatıcı, klima,
   fan, perde varlıkları eklenir. Çok fazla varlık gelirse kullanıcıya hangilerini tutacağını sor, gerisini `cikar`.

### Shelly, Tasmota, WLED ve yerel HTTP API'si olan her şey → `http`
- Shelly (Gen2+): `ekle --ad "Şofben" --surucu http --tur priz --ayar ac="http://<IP>/rpc/Switch.Set?id=0&on=true"
  kapat="http://<IP>/rpc/Switch.Set?id=0&on=false" durum="http://<IP>/rpc/Switch.GetStatus?id=0" durum_alan=output`
- Shelly (Gen1): `ac=http://<IP>/relay/0?turn=on`, `kapat=…turn=off`, `durum=http://<IP>/relay/0`, `durum_alan=ison`
- Tasmota: `ac="http://<IP>/cm?cmnd=Power%20On"`, `kapat="…Power%20Off"`, `durum="…cmnd=Power"`, `durum_alan=POWER`
- WLED: `ac=http://<IP>/json/state govde_ac='{"on":true}'`, `kapat=http://<IP>/json/state govde_kapat='{"on":false}'`
- Parola/jeton isteyen API'de değeri `gizli-yaz` ile kaydet, ayarda `{gizli:AD}` yaz; komut değeri için `{deger}`.

### Homebridge (son çare)
Cihazın yalnız bir Homebridge eklentisi varsa: kullanıcının onayıyla Homebridge'i kur (`npm i -g homebridge
homebridge-config-ui-x`, Node gerekir), eklentiyi ekle, Apple Ev'e QR ile bağla (kullanıcı iPhone'da okutur),
sonra Kısayollar yolu. Home Assistant zaten varsa onu tercih et.

## 4. Bilinmeyen marka: araştırma akışı

1. **Uygulamadan altyapıyı tanı**: App Store / Google Play'de uygulamanın geliştiricisine bak. "Tuya Inc.",
   "Volcano Technology" → Tuya; "CoolKit / eWeLink" → eWeLink; "Xiaomi" → Mi Home. Altyapı bilinen bir
   platformsa o tarifi uygula.
2. **Ağda bak**: `akilli_ev.py kesfet`; cihazın IP'sini modemden ya da `arp -a` ile bul ve sık portları yokla
   (`nc -z -w1 <IP> 80 443 8081 6668 1400 8008 55443`; 80 açıksa tarayıcıda yerel bir arayüz olabilir).
3. **Ara** (WebSearch): "<marka model> local API", "<marka> Home Assistant integration", "<marka> python library",
   "<marka> REST API", GitHub. Resmi geliştirici belgesi > bakımlı açık kaynak kütüphane > forum tarifi.
4. **Seç**: yerel HTTP/REST varsa `http`; yalnız Home Assistant entegrasyonu varsa (ve HA varsa) `homeassistant`;
   HomeKit/Matter destekliyorsa `kisayol`; kütüphane gerektiren yerel protokolse kütüphaneyi Paşam'ın Python'una
   kur ve küçük bir betikle (Paşam'ın akilli-ev klasöründe) dene, sonra `kisayol` ya da `http` gibi mevcut bir
   sürücüye bağla. Hiçbiri yoksa dürüstçe söyle ve en yakın çözümü öner (ör. akıllı prizle aç/kapat, Matter köprüsü).
5. Bulunan yolu kullanıcıya bir cümleyle anlat, ücret ya da yeni hesap gerekiyorsa önce sor.

## 5. Bitiş

- Her cihazı `akilli_ev.py yap "<ad>" durum` ve bir aç/kapat ile dene; çalışmayanı söyle, nedenini yaz.
- Adları kullanıcının konuşma diline göre koy ("salon ışığı", "yatak odası lambası", "TV"), `--oda` ve
  `--takma "salon lambası,büyük ışık"` ekle: sesle bulmayı kolaylaştırır.
- Kullanıcıya kısa özet: hangi cihazlar bağlandı, hangileri kaldı ve neden, örnek bir sesli komut.
- Bağlı cihazlar yeni sohbette Paşam'ın talimatına kendiliğinden girer.
