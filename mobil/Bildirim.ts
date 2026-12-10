// Paşam bildirimleri: iPhone'da doğrudan APNs, Android'de doğrudan FCM (Expo push proxy'si yok). Ham APNs token'ı Mac'teki servise
// websocket'ten "push_kayit" ile gider; servis uygulama kapalı/arka plandayken sonucu bildirim olarak yollar.
import { Platform } from 'react-native';
import * as Notifications from 'expo-notifications';

let token: string | null = null;

export async function pushTokenAl(): Promise<string | null> {
  if (Platform.OS !== 'ios' && Platform.OS !== 'android') return null;
  if (token) return token;
  try {
    // uygulama öndeyken bildirim gösterme: zaten sohbet ekranda
    Notifications.setNotificationHandler({
      handleNotification: async (n) => ({
        shouldShowBanner: false, shouldShowList: n.request.identifier === 'pasam-canli', shouldPlaySound: false, shouldSetBadge: false,
      }),
    });
    const izin = await Notifications.getPermissionsAsync();
    if (izin.status !== 'granted') {
      const yeni = await Notifications.requestPermissionsAsync();
      if (yeni.status !== 'granted') return null;
    }
    const r = await Notifications.getDevicePushTokenAsync().catch(() => null);
    if (r && r.type === 'ios' && typeof r.data === 'string' && r.data) token = r.data;
    // Android: google-services.json ile derlendiyse FCM token'ı gelir (yoksa hata → bildirim kapalı)
    else if (r && r.type === 'android' && typeof r.data === 'string' && r.data) token = 'fcm:' + r.data;
  } catch { /* bildirim kaydı uygulamayı asla bozmasın */ }
  return token;
}

// Bildirime dokunulunca (uygulama kapalıyken açılış dahil) bildirimin metnini verir: sesli okunsun.
// Servis uzun cevaplarda tam metni data.oku'ya koyar (gövde 900 karakterde kesik); yoksa gövdenin kendisi.
const islenenler = new Set<string>();
export function bildirimDokunusu(okut: (metin: string) => void): () => void {
  const isle = (r: Notifications.NotificationResponse | null) => {
    if (!r || r.actionIdentifier !== Notifications.DEFAULT_ACTION_IDENTIFIER) return;
    const kimlik = r.notification.request.identifier;
    if (islenenler.has(kimlik)) return;
    islenenler.add(kimlik);
    try { Notifications.clearLastNotificationResponse(); } catch {}
    const c = r.notification.request.content;
    const oku = (c.data as any)?.oku;
    const metin = (typeof oku === 'string' && oku.trim() ? oku : c.body ?? '').trim();
    if (metin) okut(metin);
  };
  try { isle(Notifications.getLastNotificationResponse()); } catch {}
  const d = Notifications.addNotificationResponseReceivedListener(isle);
  return () => d.remove();
}

export function rozetiSil() {
  Notifications.setBadgeCountAsync(0).catch(() => {});
  Notifications.dismissAllNotificationsAsync().catch(() => {});
}
