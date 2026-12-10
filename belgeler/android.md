# Android uygulaması (deneysel)

> **Dürüst not:** Android sürümü yazıldı ama **gerçek bir Android cihazda ya da emülatörde test edilmedi**
> (geliştirme makinesinde Android SDK yok). Denetlenenler: TypeScript tür denetimi, `expo prebuild --platform
> android` ile yerel projenin üretilmesi ve `expo export --platform android` ile JavaScript paketinin
> derlenmesi. Sorun çıkarsa GitHub'da bildir.

Uygulama iPhone sürümüyle aynı Expo projesidir (`mobil/`). Android'de iOS'a özgü parçaların karşılıkları:

| iPhone | Android |
|---|---|
| 3B kafa (yerel SceneKit) | Aynı robotun SVG çizimi (`Kafa.android.tsx`): aynı renkler, ifadeler, jestler, irkilme |
| Canlı Etkinlik (kilit ekranı, Dynamic Island) | Paşam ya da bir ajan çalışırken **süren bildirim** (`CanliBildirim.ts`) |
| APNs bildirimleri | **Firebase Cloud Messaging** (servis doğrudan yollar: `servis/fcm.py`) |
| CarPlay | **Yok**: Android Auto'nun üçüncü taraf uygulama kategorileri (medya, mesajlaşma, navigasyon…) arasında sesli sohbet asistanı yok; bu yüzden eklenmedi |
| Siri kısayolu | Yok |
| Dokunma sesleri, sohbet, not defteri, medya, Mac Ekranı | Aynı (JavaScript; Mac Ekranı yalnız Mac'teki Paşam'a bağlanırken çalışır) |
| Sistem menüleri (ActionSheet, metin sorusu) | Alttan açılan liste ve metin kutulu pencere (`AndroidKatman.tsx`) |

Süren bildirimin sınırı: uygulamanın süreci Android tarafından tamamen kapatılırsa bildirim güncellenemez;
uygulama yeniden açılınca düzelir. (iPhone'daki Canlı Etkinlik ise Mac'ten güncellenir.)

## Derleme

Gerekenler: Node 20+, Java 17 (JDK), Android Studio (Android SDK). Ya da Expo'nun bulut derlemesi (EAS).

```sh
cd pasam
cp pasam.config.ornek pasam.config          # yoksa; ANDROID_PAKET'i yaz (ör. com.adin.pasam)
python3 araclar/android_yapilandir.py        # app.json: paket adı, URL şeması, (varsa) Firebase
cd mobil
npm ci
npx expo prebuild --platform android         # mobil/android/ klasörünü üretir (repoya girmez)
```

**Yerel derleme (APK):**

```sh
cd android
./gradlew assembleRelease                    # çıktı: app/build/outputs/apk/release/app-release.apk
```

Yayın imzası için kendi anahtarını oluştur (`keytool -genkeypair …`) ve `android/app/build.gradle`'daki
`signingConfigs`'e ekle; anahtarı ve şifresini **repoya koyma**. Yalnız kendi telefonuna kuracaksan
`./gradlew assembleDebug` yeterli (`app-debug.apk`).

**EAS ile (bulutta, Android Studio'suz):**

```sh
npm install -g eas-cli
eas login
eas build -p android --profile preview       # APK; eas.json yoksa EAS kendisi önerir
```

APK'yı telefona at ve kur (Ayarlar'da "bilinmeyen kaynaklardan yükleme" izni gerekir).

## Bağlanma

Telefona Google Play'den **Tailscale** kur, bilgisayardakiyle aynı hesapla giriş yap. Bilgisayardaki Paşam
kurulum penceresinin Tailscale adımındaki karekodu Android kamerasıyla (ya da Google Lens ile) okut; Paşam
uygulaması açılır ve bağlanır. Ya da "Kodu kopyala" ile kodu telefona aktarıp uygulamaya yapıştır.

## Bildirimler (isteğe bağlı): kendi Firebase projen

1. [Firebase konsolu](https://console.firebase.google.com) > yeni proje > Android uygulaması ekle; paket adı
   `ANDROID_PAKET` (ya da `IOS_BUNDLE_ID`) ile aynı.
2. İndirilen `google-services.json`'ı `mobil/google-services.json` olarak koy (git'e girmez), sonra
   `python3 araclar/android_yapilandir.py` ve yeniden derle.
3. Proje ayarları > Hizmet hesapları > "Yeni özel anahtar oluştur" ile JSON indir. Bunu Paşam'ın gizli
   klasörüne koy: Mac'te `~/Library/Application Support/Pasam/servis/gizli/firebase-hizmet-hesabi.json`,
   Windows'ta `%LOCALAPPDATA%\Pasam\servis\gizli\firebase-hizmet-hesabi.json` (ya da yolunu
   `pasam.config` → `FCM_HIZMET_HESABI`). Bu dosya **gizlidir**: repoya, sohbete, hiçbir yere koyma.
4. Paşam servisini yeniden başlat. Uygulama açılınca bildirim izni ister ve token'ını servise bildirir.

Firebase yoksa uygulama yine çalışır; yalnız uygulama kapalıyken bildirim gelmez.
