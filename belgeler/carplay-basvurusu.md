# CarPlay yetki başvurusu

Paşam'ın CarPlay'de sesli çalışabilmesi için Apple'ın özel bir yetkisi (entitlement) gerekir:
`com.apple.developer.carplay-voice-based-conversation` ("Voice-based conversational app").
Bu yetkiyi her geliştirici **kendi Apple Developer hesabıyla ayrıca** ister; Apple onaylamadan CarPlay
özelliği açık derleme imzalanamaz. Onay birkaç gün ile birkaç hafta sürebilir, garanti değildir.

Yetki gelene kadar `pasam.config` içinde `CARPLAY_ACIK="hayir"` bırak: uygulama CarPlay olmadan
derlenir, diğer her şey çalışır.

## Başvuru

Form: https://developer.apple.com/contact/carplay/ (Apple Developer hesabınla giriş yap)

- **App name:** Paşam (ya da kendi verdiğin ad)
- **Bundle ID:** `pasam.config` içindeki `IOS_BUNDLE_ID`
- **Category / Entitlement:** Voice-based conversational app (`com.apple.developer.carplay-voice-based-conversation`)
- **App Store link:** Yoksa "TestFlight'ta" yazıp App Store Connect'teki uygulama kimliğini (Apple ID) ver.

**Description (İngilizce, forma yapıştırabilirsin):**

> Paşam is a voice-first personal assistant. On iPhone the user talks to it by voice and it answers by
> voice. It can answer questions, read and summarize email, report the status of the user's ongoing work
> and projects, and take notes and reminders.
>
> In CarPlay the app uses only CPVoiceControlTemplate:
> - On launch it immediately starts listening. Speech ends automatically after a short silence.
> - The question is sent to the assistant, and the spoken answer plays through the car's speakers.
> - When the answer finishes, the app listens again for a follow-up. If the user says nothing, it waits on a "Tap to talk" state.
> - There are no lists, text entry or video. The screen shows only the assistant's animated face, the state (listening / thinking / speaking) and two buttons: Talk and Stop.
> - The audio session is released when a conversation ends.
>
> The app does not show content that distracts the driver. All interaction is by voice.

## Onay gelince

1. developer.apple.com > Certificates, IDs & Profiles > Identifiers > uygulamanın App ID'si: CarPlay
   yetkisinin listede göründüğünü kontrol et (Apple ekler).
2. `pasam.config`: `CARPLAY_ACIK="evet"`
3. `./kur.sh --adim ios` (yetkiyi entitlements dosyasına ekler), sonra Xcode'dan yeniden derle.
