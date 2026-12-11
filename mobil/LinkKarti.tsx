// Sohbetteki bağlantı önizleme kartı (WhatsApp gibi): görsel, başlık, açıklama, alan adı.
// Veriyi Mac'teki servis çeker ve önbellekler (/medya/link?url=…); görsel de servisten gelir (/medya/link_gorsel/<anahtar>).
import { useEffect, useState } from 'react';
import { Image, Linking, Pressable, StyleSheet, Text, View } from 'react-native';
import * as Haptics from 'expo-haptics';
import { medyaAdresi } from './Medya';
import { T } from './tema';
import { Alert } from './Katman';

export type LinkOnizleme = {
  url: string; alan?: string; baslik?: string; aciklama?: string; site?: string; gorsel?: string; hata?: string;
};

const LINK = /(https?:\/\/[^\s<>"'`]+|www\.[^\s<>"'`]+\.[a-z]{2,}[^\s<>"'`]*)/i;

/** metindeki ilk bağlantı (sondaki noktalama ve kapanmamış parantez atılır) */
export function ilkLink(metin?: string): string | null {
  const m = (metin ?? '').match(LINK);
  if (!m) return null;
  let u = m[1].replace(/[.,;:!?)\]}»"']+$/, '');
  if ((u.match(/\(/g) ?? []).length > (u.match(/\)/g) ?? []).length && m[1].includes(u + ')')) u += ')';
  if (!/^https?:\/\//i.test(u)) u = `https://${u}`;
  return u.length > 10 ? u : null;
}

const onbellek = new Map<string, LinkOnizleme>();
const suren = new Map<string, Promise<LinkOnizleme | null>>();

function getir(ws: string, url: string): Promise<LinkOnizleme | null> {
  const k = onbellek.get(url);
  if (k) return Promise.resolve(k);
  let p = suren.get(url);
  if (!p) {
    const adres = medyaAdresi(ws, 'link');
    if (!adres) return Promise.resolve(null);
    p = fetch(`${adres}&url=${encodeURIComponent(url)}`)
      .then((r) => (r.ok ? r.json() : null))
      .then((v: LinkOnizleme | null) => { if (v && !v.hata) onbellek.set(url, v); return v; })
      .catch(() => null)
      .finally(() => suren.delete(url));
    suren.set(url, p);
  }
  return p;
}

/** Metinde bağlantı varsa altına önizleme kartı çizer; yoksa ya da önizleme çıkmazsa hiçbir şey göstermez. */
export function LinkKarti({ metin, ws, sag }: { metin?: string; ws: string; sag?: boolean }) {
  const url = ilkLink(metin);
  const [v, setV] = useState<LinkOnizleme | null>(() => (url ? onbellek.get(url) ?? null : null));
  const [oran, setOran] = useState(1.91);
  useEffect(() => {
    if (!url || !ws) { setV(null); return; }
    const hazir = onbellek.get(url);
    if (hazir) { setV(hazir); return; }
    setV(null);
    let iptal = false;
    // Paşam yazarken bağlantı parça parça gelir: metin durulunca iste
    const z = setTimeout(() => { getir(ws, url).then((x) => { if (!iptal) setV(x && !x.hata ? x : null); }); }, 900);
    return () => { iptal = true; clearTimeout(z); };
  }, [url, ws]);
  if (!url || !v) return null;
  const ac = () => {
    Haptics.selectionAsync().catch(() => {});
    Linking.openURL(v.url || url).catch((e) => Alert.alert('Açılamadı', String(e?.message ?? e)));
  };
  const gorsel = v.gorsel ? medyaAdresi(ws, `link_gorsel/${v.gorsel}`) : '';
  const genis = oran >= 1.3;   // geniş görsel üstte tam en; kare/dikey küçük resim solda (WhatsApp gibi)
  return (
    <Pressable onPress={ac} accessibilityRole="link" accessibilityLabel={`Bağlantıyı aç: ${v.baslik || v.alan}`}
      style={({ pressed }) => [st.kart, sag && { alignSelf: 'flex-end' }, pressed && { opacity: 0.75 }]}>
      {!!gorsel && genis && (
        <Image source={{ uri: gorsel }} style={[st.genisGorsel, { aspectRatio: Math.min(2.6, oran) }]} resizeMode="cover"
          onLoad={(e) => { const s = e.nativeEvent?.source; if (s?.width && s?.height) setOran(s.width / s.height); }} />
      )}
      <View style={st.satir}>
        {!!gorsel && !genis && <Image source={{ uri: gorsel }} style={st.kucukGorsel} resizeMode="cover" />}
        <View style={{ flex: 1, gap: 2 }}>
          {!!v.baslik && <Text style={st.baslik} numberOfLines={2}>{v.baslik}</Text>}
          {!!v.aciklama && <Text style={st.aciklama} numberOfLines={3}>{v.aciklama}</Text>}
          <Text style={st.alan} numberOfLines={1}>{v.site && v.site.toLowerCase() !== v.alan ? `${v.site} · ${v.alan}` : v.alan}</Text>
        </View>
      </View>
    </Pressable>
  );
}

const st = StyleSheet.create({
  kart: { width: 260, marginTop: 4, borderRadius: 12, overflow: 'hidden', backgroundColor: T.yuzey2,
    borderLeftWidth: 3, borderLeftColor: T.basariAcik },
  genisGorsel: { width: '100%', backgroundColor: T.yuzey3 },
  satir: { flexDirection: 'row', gap: 8, padding: 9 },
  kucukGorsel: { width: 58, height: 58, borderRadius: 6, backgroundColor: T.yuzey3 },
  baslik: { color: T.metin, fontSize: 14, fontWeight: '600' },
  aciklama: { color: T.metin2, fontSize: 12.5, lineHeight: 17 },
  alan: { color: T.metin3, fontSize: 11.5, marginTop: 2 },
});
