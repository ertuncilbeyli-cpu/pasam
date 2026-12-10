# Remotion ile animasyonlu video (isteğe bağlı)

Paşam'ın `video.py` aracı hazır videoları keser, birleştirir, altyazı ve müzik ekler, boyutlandırır.
**Sıfırdan animasyonlu video** (yazı animasyonları, grafikler, tanıtım filmi, sosyal medya kısası) için
[Remotion](https://www.remotion.dev) kullanılabilir: videoyu React bileşenleriyle kodla yazıp MP4'e çevirir.

> Lisans: Remotion bireyler ve küçük ekipler için ücretsiz, şirketler için ücretli olabilir; kullanmadan önce
> [lisans sayfasına](https://www.remotion.dev/license) bak.

## Kurulum (bir kez)

Node 20+ gerekir (Mac'te `kur.sh` kurar; Windows'ta `winget install OpenJS.NodeJS.LTS`).

```sh
cd <projeler klasörün>
npx create-video@latest tanitim-videosu      # şablon seç (ör. "Hello World")
cd tanitim-videosu
npm run dev                                  # tarayıcıda önizleme (Remotion Studio)
```

## Paşam'a yaptırmak

Uzun ve çok adımlı bir iş olduğu için Paşam bunu **ajana** verir. Örnek istekler:

- "Projeler klasöründe Remotion ile 15 saniyelik dikey bir tanıtım videosu yap: başlık, üç madde, sonda logo."
- "Tanıtım videosuna şu müziği ekle ve telefona gönder."

Ajan `src/` altındaki bileşenleri yazar, sonra çıktıyı üretir:

```sh
npx remotion render src/index.ts <Kompozisyon-adı> out/video.mp4
```

Çıkan dosyayı Paşam `video.py` ile son rötuşlardan geçirip (`muzik`, `sikistir`, `boyut … --kirp`)
`medya.py` ile telefona gönderebilir.

## İpuçları

- Görsel ve sesleri projenin `public/` klasörüne koy (`staticFile("ad.png")` ile kullanılır).
- Dikey video: kompozisyonu `width={1080} height={1920}` tanımla.
- Uzun render'ları bilgisayar uyumasın diye ajan üzerinden çalıştır (ajan çalışırken Paşam uykuyu engeller).
