// Ajanlar ekranı kartları: çalışan ajanda ilerleme çubuğu + o anki adım + sayaç, onay bekleyen ajanda son sözü ve
// düğmeler, bugün bitenlerde saat. Veri servisten (ajan_kayit.ozet_liste): ilerleme {adim, arac, tamam?, toplam?}
// ve onay (alıntı). Görev listesi yoksa yüzde uydurulmaz: çubuk belirsiz (kayan parça) olur.
import { useEffect, useRef, useState } from 'react';
import { Animated, Easing, Pressable, StyleSheet, Text, View } from 'react-native';
import { T, golgeStil, BASLIK_YAZI } from './tema';

export type AjanIlerleme = { adim?: string; arac?: number; tamam?: number; toplam?: number };

const YESIL = T.basariAcik;
const SARI = T.uyariAcik;

export function IlerlemeCubugu({ oran }: { oran: number | null }) {
  const [en, setEn] = useState(0);
  const p = useRef(new Animated.Value(0)).current;
  const belirsiz = oran === null;
  useEffect(() => {
    if (!belirsiz) return;
    const a = Animated.loop(Animated.timing(p, { toValue: 1, duration: 1400, easing: Easing.inOut(Easing.quad), useNativeDriver: true }));
    a.start();
    return () => { a.stop(); p.setValue(0); };
  }, [belirsiz, p]);
  const parca = en * 0.3;
  return (
    <View style={st.cubuk} onLayout={(e) => setEn(e.nativeEvent.layout.width)}
      accessibilityRole="progressbar" accessibilityLabel={belirsiz ? 'İlerleme bilinmiyor, çalışıyor' : `Yüzde ${Math.round((oran ?? 0) * 100)}`}>
      {belirsiz ? (
        en > 0 && <Animated.View style={[st.dolu, { width: parca, transform: [{ translateX: p.interpolate({ inputRange: [0, 1], outputRange: [-parca, en] }) }] }]} />
      ) : (
        <View style={[st.dolu, { width: `${Math.max(3, Math.min(100, (oran ?? 0) * 100))}%` }]}>
          <View style={st.uc} />
        </View>
      )}
    </View>
  );
}

function Etiket({ onay }: { onay?: boolean }) {
  return (
    <View style={[st.etiket, onay ? { backgroundColor: SARI } : { backgroundColor: T.basariDolgu, borderColor: 'rgba(21,128,61,0.35)', borderWidth: 1 }]}>
      <Text style={[st.etiketYazi, { color: onay ? T.metin : T.basari }]}>{onay ? 'ONAY BEKLİYOR' : 'ÇALIŞIYOR'}</Text>
    </View>
  );
}

export function AjanKarti({ ad, alt, ilerleme, onay, ac, uzun, onayla, yanitla, kapat }: {
  ad: string; alt: string; ilerleme?: AjanIlerleme; onay?: string;
  ac: () => void; uzun?: () => void; onayla?: () => void; yanitla?: () => void; kapat?: () => void;
}) {
  const il = ilerleme ?? {};
  const oran = il.toplam ? (il.tamam ?? 0) / il.toplam : null;
  const sayac = il.toplam ? `${il.tamam ?? 0}/${il.toplam}` : il.arac ? `${il.arac} adım` : '';
  return (
    <Pressable onPress={ac} onLongPress={uzun} delayLongPress={400}
      style={({ pressed }) => [st.kart, onay ? st.onayKart : st.calisanKart, pressed && { opacity: 0.75 }]}>
      <View style={st.ust}>
        <Text style={st.ad} numberOfLines={2}>{ad}</Text>
        <Etiket onay={!!onay} />
      </View>
      {!!alt && <Text style={st.alt} numberOfLines={1}>{alt}</Text>}
      {onay ? (
        <>
          <View style={st.alinti}><Text style={st.alintiYazi} numberOfLines={5}>“{onay}”</Text></View>
          <View style={st.dugmeler}>
            <Pressable onPress={onayla} style={({ pressed }) => [st.dugme, st.dugmeDolu, pressed && { opacity: 0.7 }]} accessibilityLabel="Onayla, devam etsin">
              <Text style={[st.dugmeYazi, { color: T.metin }]}>Onayla</Text>
            </Pressable>
            <Pressable onPress={yanitla} style={({ pressed }) => [st.dugme, st.dugmeBos, pressed && { opacity: 0.7 }]} accessibilityLabel="Cevap yaz">
              <Text style={st.dugmeYazi}>Yanıtla</Text>
            </Pressable>
          </View>
          {!!kapat && (
            <Pressable onPress={kapat} hitSlop={8} style={{ alignSelf: 'center', marginTop: 8 }} accessibilityLabel="Onay kartını kapat">
              <Text style={st.kapat}>Gerek yok, kapat</Text>
            </Pressable>
          )}
        </>
      ) : (
        <>
          <IlerlemeCubugu oran={oran} />
          <View style={st.adimSatir}>
            <Text style={st.adim} numberOfLines={1}>{il.adim || 'Başlıyor…'}</Text>
            {!!sayac && <Text style={st.sayac}>{sayac}</Text>}
          </View>
        </>
      )}
    </Pressable>
  );
}

export function BitenSatir({ ad, saat, ac, uzun }: { ad: string; saat: string; ac: () => void; uzun?: () => void }) {
  return (
    <Pressable onPress={ac} onLongPress={uzun} delayLongPress={400}
      style={({ pressed }) => [st.biten, pressed && { opacity: 0.6 }]}>
      <Text style={st.bitenAd} numberOfLines={1}>{ad}</Text>
      <View style={st.saatKutu}><Text style={st.saat}>{saat}</Text></View>
    </Pressable>
  );
}

const st = StyleSheet.create({
  kart: { borderRadius: 16, padding: 14, gap: 4 },
  calisanKart: { backgroundColor: T.yuzey, borderWidth: 1, borderColor: 'rgba(34,197,94,0.45)', ...golgeStil },
  onayKart: { backgroundColor: T.yuzey, borderWidth: 1, borderColor: 'rgba(245,158,11,0.55)', ...golgeStil },
  ust: { flexDirection: 'row', alignItems: 'flex-start', gap: 10 },
  ad: { flex: 1, color: T.metin, fontSize: 17, ...BASLIK_YAZI, fontWeight: '700' },
  etiket: { borderRadius: 6, paddingHorizontal: 7, paddingVertical: 3, marginTop: 1 },
  etiketYazi: { fontSize: 11, ...BASLIK_YAZI, fontWeight: '800', letterSpacing: 0.5 },
  alt: { color: T.metin3, fontSize: 12, fontVariant: ['tabular-nums'] },
  cubuk: { height: 8, borderRadius: 4, backgroundColor: T.yuzey3, overflow: 'hidden', marginTop: 10 },
  dolu: { height: 8, borderRadius: 4, backgroundColor: YESIL, justifyContent: 'center', alignItems: 'flex-end' },
  uc: { width: 8, height: 8, borderRadius: 4, backgroundColor: T.yuzey },
  adimSatir: { flexDirection: 'row', alignItems: 'center', gap: 10, marginTop: 6 },
  adim: { flex: 1, color: T.metin2, fontSize: 13 },
  sayac: { color: T.metin3, fontSize: 13, fontVariant: ['tabular-nums'] },
  alinti: { backgroundColor: T.uyariDolgu, borderRadius: 12, padding: 12, marginTop: 8 },
  alintiYazi: { color: T.metin, fontSize: 14, lineHeight: 20 },
  dugmeler: { flexDirection: 'row', gap: 10, marginTop: 10 },
  dugme: { flex: 1, borderRadius: 12, paddingVertical: 11, alignItems: 'center' },
  dugmeDolu: { backgroundColor: SARI },
  dugmeBos: { borderWidth: 1, borderColor: T.kenarKoyu, backgroundColor: T.yuzey },
  dugmeYazi: { color: T.metin, fontSize: 15, ...BASLIK_YAZI, fontWeight: '700' },
  kapat: { color: T.metin3, fontSize: 12 },
  biten: { flexDirection: 'row', alignItems: 'center', gap: 10, paddingHorizontal: 14, paddingVertical: 12, borderRadius: 12,
    backgroundColor: T.yuzey, borderWidth: 1, borderColor: T.kenar },
  bitenAd: { flex: 1, color: T.metin, fontSize: 15 },
  saatKutu: { backgroundColor: T.yuzey2, borderRadius: 6, paddingHorizontal: 7, paddingVertical: 3 },
  saat: { color: T.metin2, fontSize: 12, fontVariant: ['tabular-nums'] },
});
