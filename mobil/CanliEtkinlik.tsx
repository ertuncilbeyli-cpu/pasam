// Canlı Etkinlik (kilit ekranı + Dynamic Island) aç/kapa ayarı. Varsayılan açık.
// Etkinliği Mac'teki servis APNs ile açar/günceller (servis/canli.py); burada yalnız ayar var:
// seçim Documents/canli.json'da durur, yerel modüle (ios/Pasam/PasamCanli.swift) iletilir, o da servise bildirir.
import { useEffect, useState } from 'react';
import { NativeModules, Platform, StyleSheet, Switch, Text, View } from 'react-native';
import { File, Paths } from 'expo-file-system';

const DOSYA = new File(Paths.document, 'canli.json');
const modul: { ayarla?: (acik: boolean) => void } | undefined = NativeModules.PasamCanliModul;

function oku(): boolean {
  try { return DOSYA.exists ? JSON.parse(DOSYA.textSync()).acik !== false : true; } catch { return true; }
}

export function CanliAyar() {
  const [acik, setAcik] = useState(oku);
  useEffect(() => { modul?.ayarla?.(acik); }, []);   // açılışta yerel tarafla eşitle
  if (Platform.OS !== 'ios' || !modul) return null;
  const degistir = (v: boolean) => {
    setAcik(v);
    try { DOSYA.write(JSON.stringify({ acik: v })); } catch {}
    modul.ayarla?.(v);
  };
  return (
    <View style={s.satir}>
      <View style={{ flex: 1 }}>
        <Text style={s.baslik}>Canlı Etkinlik</Text>
        <Text style={s.alt}>Paşam ya da ajan çalışırken kilit ekranında ve Dynamic Island'da göster</Text>
      </View>
      <Switch value={acik} onValueChange={degistir} accessibilityLabel="Canlı Etkinlik" />
    </View>
  );
}

const s = StyleSheet.create({
  satir: { flexDirection: 'row', alignItems: 'center', gap: 12, paddingHorizontal: 18, paddingVertical: 12, borderRadius: 18,
    backgroundColor: 'rgba(255,255,255,0.05)', borderWidth: 1, borderColor: 'rgba(255,255,255,0.08)' },
  baslik: { color: '#fff', fontSize: 16, fontWeight: '600' },
  alt: { color: '#888', fontSize: 12, marginTop: 2 },
});
