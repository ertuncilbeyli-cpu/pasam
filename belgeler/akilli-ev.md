# Akıllı ev

Paşam; TV, akıllı priz, ampul, şalter gibi cihazları sesle kontrol edebilir: "salon ışığını kapat",
"TV'yi aç", "TV'nin sesini kıs", "5. kanalı aç", "her şeyi kapat".

## Nasıl bağlanır

Kurulumda (ya da kurulumda atlandıysa Paşam'la ilk sohbette) şu soru gelir: **"Akıllı ev aletlerini ve TV'ni de
bağlamak ister misin?"** Evet dersen Paşam her cihazın ne olduğunu, marka ve modelini, hangi odada olduğunu ve
**hangi uygulamayla kullandığını** (eWeLink, Tuya / Smart Life, SmartThings, Mi Home, Google Home, Apple Ev,
LG ThinQ, Hue…) sorar. Sonra en kolay yolu kendisi seçip kurar; senden yalnız hesap girişi, TV ekranında
"İzin ver" ya da köprü düğmesine basmak gibi işler ister. Sonradan "akıllı evimi bağla" demen de yeter.

Yol seçimi: önce yerel ağ / resmi API ya da hazır açık kaynak kütüphane, sonra markanın bulut API'si, en son
Home Assistant, Kısayollar (Apple Ev) ya da Homebridge köprüsü.

| Marka / uygulama | Yol |
|---|---|
| Samsung TV (2016+) | Yerel ağ (kumanda kanalı + Wake-on-LAN) |
| LG TV (webOS) | Yerel ağ (aiowebostv) |
| Philips Hue | Yerel köprü API'si |
| Tuya / Smart Life ve beyaz etiketli markalar | tinytuya: yerel ağ, olmazsa Tuya bulut |
| eWeLink / Sonoff | Resmi v2 bulut API (kendi geliştirici kimliğinle) |
| SmartThings | Resmi bulut API |
| Xiaomi / Mi Home, Yeelight | Yerel ağ (python-miio) |
| Shelly, Tasmota, WLED | Yerel HTTP |
| Apple Ev (HomeKit / Matter) | macOS Kısayollar |
| Google Home, LG ThinQ, diğerleri | Asıl marka, Matter → Apple Ev, ya da Home Assistant |

Bilinmeyen markalar için Paşam bir araştırma akışı izler (uygulamanın altyapısı, yerel ağ, açık kaynak entegrasyonlar).
Ayrıntılı tarif (yapay zekâ için): [servis/akilli_ev_kurulum.md](../servis/akilli_ev_kurulum.md). Araç: `servis/akilli_ev.py`.

## Gizlilik

- Cihaz listesi `~/Library/Application Support/Pasam/akilli-ev/cihazlar.json`, anahtar ve jetonlar aynı klasörde
  `.secrets` dosyasında (izin 600). İkisi de yalnız senin bilgisayarında kalır; repoya, sohbete, telefona gitmez.
- Paşam anahtarları panodan okuyup doğrudan dosyaya yazar; değerleri ekrana basmaz. Şifreni Paşam istemez:
  girişleri tarayıcıda ya da kendi Terminal pencerende sen yaparsın.
- Kurulumda `pasam.config` içindeki `AKILLI_EV="hayir"` bu özelliği ve ilk sohbetteki soruyu kapatır.
