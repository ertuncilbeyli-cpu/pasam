// Canlı Etkinlik (kilit ekranı + Dynamic Island) aç/kapa ayarı. Varsayılan açık.
// "Kilit ekranında hep göster" (varsayılan kapalı): iş yokken de Mac durumu kartı açık kalır; iOS ~8 saatte bir
// etkinliği sonlandırdığı için servis yenisini push-to-start ile açar (uygulama kapalıyken de).
// Etkinliği Mac'teki servis APNs ile açar/günceller (servis/canli.py); burada yalnız ayar var:
// seçim Documents/canli.json'da durur, yerel modüle (ios/Pasam/PasamCanli.swift) iletilir, o da servise bildirir.
import { useEffect, useState } from 'react';
import { NativeModules, Platform, StyleSheet, Switch, Text, View } from 'react-native';
import { File, Paths } from 'expo-file-system';
import { T, golgeStil } from './tema';

const DOSYA = new File(Paths.document, 'canli.json');
const modul: { ayarla?: (acik: boolean) => void; kalici?: (v: boolean) => void } | undefined = NativeModules.PasamCanliModul;

type Ayar = { acik: boolean; kalici: boolean };

function oku(): Ayar {
  try {
    const j = DOSYA.exists ? JSON.parse(DOSYA.textSync()) : {};
    return { acik: j.acik !== false, kalici: j.kalici === true };
  } catch { return { acik: true, kalici: false }; }
}

export function CanliAyar() {
  const [ayar, setAyar] = useState(oku);
  useEffect(() => { modul?.ayarla?.(ayar.acik); modul?.kalici?.(ayar.kalici); }, []);   // açılışta yerel tarafla eşitle
  if (Platform.OS !== 'ios' || !modul) return null;
  const yaz = (y: Ayar) => {
    setAyar(y);
    try { DOSYA.write(JSON.stringify(y)); } catch {}
  };
  const acikDegistir = (v: boolean) => { yaz({ ...ayar, acik: v }); modul.ayarla?.(v); };
  const kaliciDegistir = (v: boolean) => { yaz({ ...ayar, kalici: v }); modul.kalici?.(v); };
  return (
    <View style={s.kutu}>
      <View style={s.satir}>
        <View style={{ flex: 1 }}>
          <Text style={s.baslik}>Canlı Etkinlik</Text>
          <Text style={s.alt}>Paşam ya da ajan çalışırken kilit ekranında ve Dynamic Island'da göster</Text>
        </View>
        <Switch trackColor={{ true: T.vurgu, false: T.yuzey3 }} value={ayar.acik} onValueChange={acikDegistir} accessibilityLabel="Canlı Etkinlik" />
      </View>
      {ayar.acik && modul.kalici ? (
        <View style={[s.satir, s.ayrac]}>
          <View style={{ flex: 1 }}>
            <Text style={s.baslik}>Kilit ekranında hep göster</Text>
            <Text style={s.alt}>İş yokken de Mac durumu kartı kalsın. iOS kartı ~8 saatte bir kapatır; Mac açıksa yenisi kendiliğinden gelir.</Text>
          </View>
          <Switch trackColor={{ true: T.vurgu, false: T.yuzey3 }} value={ayar.kalici} onValueChange={kaliciDegistir} accessibilityLabel="Kilit ekranında hep göster" />
        </View>
      ) : null}
    </View>
  );
}

const s = StyleSheet.create({
  kutu: { borderRadius: 18, backgroundColor: T.yuzey, borderWidth: 1, borderColor: T.kenar, ...golgeStil },
  satir: { flexDirection: 'row', alignItems: 'center', gap: 12, paddingHorizontal: 18, paddingVertical: 12 },
  ayrac: { borderTopWidth: 1, borderTopColor: T.kenar },
  baslik: { color: T.metin, fontSize: 16, fontWeight: '600' },
  alt: { color: T.metin2, fontSize: 12, marginTop: 2 },
});
