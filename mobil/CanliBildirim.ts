// Android'de Canlı Etkinlik (iOS kilit ekranı / Dynamic Island) yerine: Paşam ya da bir ajan çalışırken
// bildirim çekmecesinde ve kilit ekranında duran, kaydırılıp kapatılamayan bir bildirim. İş bitince kalkar.
// Sınır: uygulamanın süreci sistemce kapatılırsa bildirim güncellenemez; uygulama yeniden açılınca düzelir.
// iOS'ta hiçbir şey yapmaz (orada Canlı Etkinlik var: CanliEtkinlik.tsx + servis/canli.py).
import { Platform } from 'react-native';
import * as Notifications from 'expo-notifications';

const KIMLIK = 'pasam-canli';
const KANAL = 'pasam-durum';
const YAZI: Record<string, string> = {
  yaziya_ceviriyor: 'Ne dediğine bakıyor…', dusunuyor: 'Düşünüyor…', konusuyor: 'Konuşuyor…',
};
let hazir = false;
let son: string | null = null;

async function hazirla() {
  if (hazir) return;
  hazir = true;
  // uygulama öndeyken de çekmecede dursun (diğer bildirimler önde gösterilmez: sohbet zaten ekranda)
  Notifications.setNotificationHandler({
    handleNotification: async (n) => ({
      shouldShowBanner: false, shouldShowList: n.request.identifier === KIMLIK, shouldPlaySound: false, shouldSetBadge: false,
    }),
  });
  await Notifications.setNotificationChannelAsync(KANAL, {
    name: 'Paşam çalışıyor', importance: Notifications.AndroidImportance.LOW, showBadge: false,
    sound: null, enableVibrate: false, vibrationPattern: null,
  });
}

export async function canliGuncelle(durum: string, ajanlar: string[]) {
  if (Platform.OS !== 'android') return;
  const parca = [YAZI[durum] ?? '', ajanlar.length ? `${ajanlar.length} ajan çalışıyor: ${ajanlar.slice(0, 3).join(', ')}` : '']
    .filter(Boolean);
  const metin = parca.join(' · ');
  if (metin === son) return;
  son = metin;
  try {
    if (!metin) { await Notifications.dismissNotificationAsync(KIMLIK); return; }
    await hazirla();
    await Notifications.scheduleNotificationAsync({
      identifier: KIMLIK,
      content: { title: 'Paşam', body: metin, sticky: true, autoDismiss: false,
        priority: Notifications.AndroidNotificationPriority.LOW },
      trigger: { channelId: KANAL },
    });
  } catch { /* bildirim izni yoksa sessizce geç */ }
}
