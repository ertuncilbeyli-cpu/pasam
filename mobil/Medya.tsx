// Paşam'ın Mac'ten gönderdiği medya: sohbet balonu, tam ekran görüntüleyici ve medya arşivi.
// Dosyalar Mac'teki servisten https://<mac>.ts.net/medya/<id>?jeton=… adresinden gelir (Range destekli).
import { Ikon, IKON_TURUNCU, type IkonAd } from './Ikon';
import { useEffect, useRef, useState } from 'react';
import {
  ActivityIndicator, Dimensions, FlatList, Image, Modal, Pressable, ScrollView, StyleSheet, Text, useWindowDimensions, View,
} from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';
import { Directory, File, Paths } from 'expo-file-system';
import * as Sharing from 'expo-sharing';
import { Asset as GaleriOgesi, requestPermissionsAsync } from 'expo-media-library';
import { useVideoPlayer, VideoView } from 'expo-video';
import { T } from './tema';
import { Alert, Toast } from './Katman';

export type MedyaOge = {
  id: string; ad: string; tur: 'resim' | 'video' | 'ses' | 'dosya'; mime?: string; boyut?: number;
  zaman?: number; aciklama?: string; sure?: number; onizleme?: boolean; kimden?: 'ben';
  en?: number; boy?: number;   // önizlemenin piksel boyutu (servis yazar): balon medyanın kendi oranıyla çizilir
};

// Sohbet balonundaki resim/video kutusu: dikey dikey, yatay yatay, kırpılmadan (WhatsApp gibi).
const BALON_EN = 260, BALON_BOY = 340;
function balonBoyutu(oran: number) {
  const r = Math.min(3, Math.max(1 / 3, oran || 4 / 3));
  const en = Math.min(BALON_EN, BALON_BOY * r);
  return { width: Math.round(en), height: Math.round(en / r) };
}

export function medyaAdresi(ws: string, id: string, onizleme = false) {
  const m = ws.match(/^wss?:\/\/([^/?#]+)\/?\?(?:.*&)?jeton=([\w-]+)/);
  if (!m) return '';
  const sema = ws.startsWith('wss') ? 'https' : 'http';
  return `${sema}://${m[1]}/medya/${id}${onizleme ? '/onizleme' : ''}?jeton=${m[2]}`;
}

const boyutYazi = (b?: number) =>
  !b ? '' : b > 1 << 30 ? `${(b / (1 << 30)).toFixed(1)} GB` : b > 1 << 20 ? `${(b / (1 << 20)).toFixed(1)} MB` : `${Math.max(1, Math.round(b / 1024))} KB`;
const sureYazi = (s?: number) => (s ? `${Math.floor(s / 60)}:${String(Math.round(s % 60)).padStart(2, '0')}` : '');
const IKON: Record<string, IkonAd> = { resim: 'resim', video: 'video', ses: 'muzik', dosya: 'belge' };

// ---------------- sohbet içindeki balon ----------------
export function MedyaBalon({ oge, ws, ac, uzun }: { oge: MedyaOge; ws: string; ac: (o: MedyaOge) => void; uzun?: () => void }) {
  const gorsel = oge.tur === 'resim' || oge.tur === 'video';   // önizlemeyi sunucu istenince üretir
  // oran: servisin yazdığı en/boy; eski kayıtlarda yoksa görsel yüklenince gerçek boyuttan alınır
  const [oran, setOran] = useState(() => (oge.en && oge.boy ? oge.en / oge.boy : 0));
  const kutu = balonBoyutu(oran);
  return (
    <Pressable onPress={() => ac(oge)} onLongPress={uzun} delayLongPress={350}
      style={[st.balon, gorsel && { width: kutu.width }]}>
      {gorsel ? (
        <View style={kutu}>
          <OnbellekliResim ws={ws} oge={oge} onizleme style={[st.balonResim, kutu]} resizeMode="contain"
            onLoad={(e) => {
              const k = e.nativeEvent?.source;
              if (k?.width && k?.height && Math.abs(k.width / k.height - oran) > 0.01) setOran(k.width / k.height);
            }} />
          {oge.tur === 'video' && (
            <View style={st.oynatKap} pointerEvents="none"><View style={st.oynat}><Ikon ad="oynat" boyut={20} renk="#fff" /></View></View>
          )}
          {oge.tur === 'video' && !!oge.sure && <Text style={st.sure}>{sureYazi(oge.sure)}</Text>}
        </View>
      ) : (
        <View style={st.dosyaSatir}>
          <Ikon ad={IKON[oge.tur] ?? 'belge'} boyut={28} renk={IKON_TURUNCU} />
          <View style={{ flex: 1 }}>
            <Text style={st.dosyaAd} numberOfLines={2}>{oge.ad}</Text>
            <Text style={st.dosyaAlt}>{boyutYazi(oge.boyut)}{oge.sure ? ` · ${sureYazi(oge.sure)}` : ''}</Text>
          </View>
        </View>
      )}
      {!!oge.aciklama && <Text style={st.aciklama}>{oge.aciklama}</Text>}
    </Pressable>
  );
}

// ---------------- cihazdaki önbellek ----------------
// Bir kez açılan/indirilen medya (tam dosya ve önizleme) Caches/medya klasöründe kalır; tekrar açınca yeniden
// indirilmez. Önce .part adına iner, bitince asıl adına taşınır (yarım iniş önbellekte bozuk dosya bırakmaz).
// Klasör ONBELLEK_SINIR'ı aşarsa en eski dosyalar silinir. (iOS yer daralırsa Caches'i kendisi de boşaltabilir.)
const ONBELLEK_SINIR = 2 * 1024 ** 3, ONBELLEK_HEDEF = 1.5 * 1024 ** 3;
const yerelUri = new Map<string, string>();
const surenIndirme = new Map<string, Promise<string | null>>();
let dizinHazir = false;
function onbellekDizini() {
  const d = new Directory(Paths.cache, 'medya');
  if (!dizinHazir) { try { d.create({ idempotent: true, intermediates: true }); dizinHazir = true; } catch {} }
  return d;
}
function onbellekDosyasi(oge: MedyaOge, onizleme: boolean) {
  const ad = onizleme ? `${oge.id}-onizleme.jpg` : `${oge.id}-${oge.ad.replace(/[/\\]/g, '_')}`;
  return new File(onbellekDizini(), ad);
}
/** Önbellekte varsa yerel adres (eşzamanlı); yoksa null. */
export function onbellekte(oge: MedyaOge, onizleme = false): string | null {
  const k = `${oge.id}|${onizleme ? 1 : 0}`;
  const v = yerelUri.get(k);
  if (v) return v;
  try {
    const f = onbellekDosyasi(oge, onizleme);
    if (f.exists && (f.size ?? 0) > 0) { yerelUri.set(k, f.uri); return f.uri; }
  } catch {}
  return null;
}
/** Medyayı önbelleğe indirir (aynı dosya için tek iniş); yerel adres ya da hata olursa null. */
export function onbellegeAl(ws: string, oge: MedyaOge, onizleme = false): Promise<string | null> {
  const k = `${oge.id}|${onizleme ? 1 : 0}`;
  const var_ = onbellekte(oge, onizleme);
  if (var_) return Promise.resolve(var_);
  const s = surenIndirme.get(k);
  if (s) return s;
  const url = medyaAdresi(ws, oge.id, onizleme);
  if (!url) return Promise.resolve(null);
  const p = (async () => {
    const hedef = onbellekDosyasi(oge, onizleme);
    const gecici = new File(onbellekDizini(), `${hedef.name}.part`);
    try {
      if (gecici.exists) gecici.delete();
      await File.downloadFileAsync(url, gecici, { idempotent: true });
      if (hedef.exists) hedef.delete();
      await gecici.move(hedef);
      yerelUri.set(k, hedef.uri);
      onbellekBuda();
      return hedef.uri;
    } catch {
      try { if (gecici.exists) gecici.delete(); } catch {}
      return null;
    } finally { surenIndirme.delete(k); }
  })();
  surenIndirme.set(k, p);
  return p;
}
let budamaZamani = 0;
function onbellekBuda() {
  if (Date.now() - budamaZamani < 60_000) return;
  budamaZamani = Date.now();
  setTimeout(() => {
    try {
      const dosyalar = onbellekDizini().list().filter((x): x is File => x instanceof File);
      let toplam = dosyalar.reduce((a, f) => a + (f.size ?? 0), 0);
      if (toplam <= ONBELLEK_SINIR) return;
      for (const f of dosyalar.sort((a, b) => (a.modificationTime ?? 0) - (b.modificationTime ?? 0))) {
        if (toplam <= ONBELLEK_HEDEF) break;
        if (f.name.endsWith('.part')) continue;
        toplam -= f.size ?? 0;
        for (const [k, v] of yerelUri) if (v === f.uri) yerelUri.delete(k);
        try { f.delete(); } catch {}
      }
    } catch {}
  }, 2000);
}
/** Görsel için adres: önbellekteyse hemen yerel; değilse önbelleğe indirip yerel (inemezse uzak adrese düşer). */
function useYerelGorsel(ws: string, oge: MedyaOge, onizleme: boolean) {
  const [uri, setUri] = useState<string | null>(() => onbellekte(oge, onizleme));
  useEffect(() => {
    let iptal = false;
    const v = onbellekte(oge, onizleme);
    if (v) { setUri(v); return; }
    setUri(null);
    onbellegeAl(ws, oge, onizleme).then((u) => { if (!iptal) setUri(u ?? medyaAdresi(ws, oge.id, onizleme)); });
    return () => { iptal = true; };
  }, [ws, oge.id, onizleme]);   // eslint-disable-line react-hooks/exhaustive-deps
  return uri;
}
function OnbellekliResim({ ws, oge, onizleme, style, resizeMode, onLoad }: {
  ws: string; oge: MedyaOge; onizleme: boolean; style: any; resizeMode?: 'contain' | 'cover'; onLoad?: (e: any) => void;
}) {
  const uri = useYerelGorsel(ws, oge, onizleme);
  if (!uri) return <View style={[style, { backgroundColor: T.yuzey3, alignItems: 'center', justifyContent: 'center' }]}><ActivityIndicator color={T.metin3} /></View>;
  return <Image source={{ uri }} style={style} resizeMode={resizeMode} onLoad={onLoad} />;
}

// ---------------- indirme yardımcısı (paylaş / galeriye kaydet için) ----------------
async function indir(ws: string, oge: MedyaOge): Promise<File> {
  const u = await onbellegeAl(ws, oge);
  if (!u) throw new Error('İndirilemedi');
  return new File(u);
}

// Video izlenirken Paşam'ın otomatik konuşmaları (yeni mesaj sesi, bildirim okuma, dokunma tepkisi) çalmaz ve
// sonradan da okunmaz (gelirken düşürülür). Bilerek basılan hoparlör düğmesi videoyu duraklatıp çalabilir.
export const videoDurumu = {
  oynuyor: false, acik: 0,
  basladi: (() => {}) as () => void,   // video açılınca: çalmakta olan Paşam sesi kesilir (App bağlar)
  oynatici: null as null | { pause: () => void },
  /** otomatik sesler engelli mi (video oynuyor ya da video görüntüleyici açık) */
  engelli() { return this.oynuyor || this.acik > 0; },
  duraklat() { try { this.oynatici?.pause(); } catch {} this.oynuyor = false; },
};

function VideoOynatici({ adres }: { adres: string }) {
  const oyuncu = useVideoPlayer({ uri: adres }, (p) => { p.play(); });
  useEffect(() => {
    videoDurumu.acik++; videoDurumu.oynatici = oyuncu; videoDurumu.oynuyor = true; videoDurumu.basladi();
    const a = oyuncu.addListener('playingChange', (e: { isPlaying: boolean }) => { videoDurumu.oynuyor = !!e.isPlaying; });
    return () => {
      a.remove();
      videoDurumu.acik = Math.max(0, videoDurumu.acik - 1);
      if (videoDurumu.oynatici === oyuncu) { videoDurumu.oynatici = null; videoDurumu.oynuyor = false; }
    };
  }, [oyuncu]);
  return <VideoView player={oyuncu} style={{ flex: 1 }} nativeControls contentFit="contain" allowsPictureInPicture />;
}

// ---------------- tam ekran görüntüleyici (galeri) ----------------
// liste verilirse (sohbetteki / arşivdeki bütün medya) yana kaydırarak öncekine/sonrakine geçilir.
// Video/ses yalnız görünen sayfada çalar; önbellekteyse yerel dosyadan, değilse akıştan çalar ve arka planda
// önbelleğe iner (bir dahakine yeniden indirilmez).
function VideoSayfa({ ws, oge }: { ws: string; oge: MedyaOge }) {
  const [adres] = useState(() => onbellekte(oge) ?? medyaAdresi(ws, oge.id));
  useEffect(() => { if (!onbellekte(oge)) onbellegeAl(ws, oge); }, [ws, oge]);
  return <VideoOynatici adres={adres} />;
}

function Sayfa({ ws, oge, aktif, en, boy, paylas }: { ws: string; oge: MedyaOge; aktif: boolean; en: number; boy: number; paylas: () => void }) {
  return (
    <View style={{ width: en, flex: 1 }}>
      {oge.tur === 'resim' ? (
        <ScrollView maximumZoomScale={5} minimumZoomScale={1} centerContent
          contentContainerStyle={{ flexGrow: 1, justifyContent: 'center' }}
          showsHorizontalScrollIndicator={false} showsVerticalScrollIndicator={false}>
          <OnbellekliResim ws={ws} oge={oge} onizleme={false} style={{ width: en, height: boy }} resizeMode="contain" />
        </ScrollView>
      ) : oge.tur === 'video' || oge.tur === 'ses' ? (
        <View style={{ flex: 1 }}>
          {oge.tur === 'ses' && <View style={st.sesIkon}><Ikon ad="muzik" boyut={56} renk={IKON_TURUNCU} /></View>}
          {aktif ? <VideoSayfa ws={ws} oge={oge} /> : oge.tur === 'video' ? (
            <View style={{ flex: 1, justifyContent: 'center' }}>
              <OnbellekliResim ws={ws} oge={oge} onizleme style={{ width: en, height: boy }} resizeMode="contain" />
              <View style={st.oynatKap} pointerEvents="none"><View style={st.oynat}><Ikon ad="oynat" boyut={20} renk="#fff" /></View></View>
            </View>
          ) : null}
        </View>
      ) : (
        <View style={st.dosyaOrta}>
          <Ikon ad="belge" boyut={64} renk={IKON_TURUNCU} />
          <Text style={[st.dosyaAd, { color: '#fff' }]}>{oge.ad}</Text>
          <Text style={[st.dosyaAlt, { color: '#aaa' }]}>{boyutYazi(oge.boyut)}</Text>
          <Pressable style={st.dugme} onPress={paylas}><Text style={st.dugmeYazi}>Aç / Dosyalar'a kaydet</Text></Pressable>
        </View>
      )}
      {!!oge.aciklama && <Text style={[st.aciklama, { padding: 12, color: '#ddd' }]}>{oge.aciklama}</Text>}
    </View>
  );
}

export function Goruntuleyici({ oge, liste, ws, kapat }: { oge: MedyaOge | null; liste?: MedyaOge[]; ws: string; kapat: () => void }) {
  if (!oge) return null;
  return <Galeri key={oge.id} oge={oge} liste={liste} ws={ws} kapat={kapat} />;
}

function Galeri({ oge, liste, ws, kapat }: { oge: MedyaOge; liste?: MedyaOge[]; ws: string; kapat: () => void }) {
  const [ogeler] = useState(() => (liste && liste.some((x) => x.id === oge.id) ? liste : [oge]));
  const [sira, setSira] = useState(() => Math.max(0, ogeler.findIndex((x) => x.id === oge.id)));
  const [isleniyor, setIsleniyor] = useState<string | null>(null);
  const { width, height } = useWindowDimensions();
  const liste_ = useRef<FlatList<MedyaOge>>(null);
  const simdiki = ogeler[sira] ?? oge;
  // dönünce (yatay/dikey) aynı sayfada kal
  useEffect(() => { liste_.current?.scrollToOffset({ offset: sira * width, animated: false }); }, [width]);   // eslint-disable-line react-hooks/exhaustive-deps

  const paylas = async () => {
    try { setIsleniyor('İndiriliyor…'); const f = await indir(ws, simdiki); setIsleniyor(null); await Sharing.shareAsync(f.uri); }
    catch (e: any) { setIsleniyor(null); Alert.alert('Olmadı', String(e?.message ?? e)); }
  };
  const kaydet = async () => {
    try {
      const izin = await requestPermissionsAsync(true);
      if (!izin.granted) { Alert.alert('İzin yok', "Ayarlar > Paşam > Fotoğraflar'dan izin ver."); return; }
      setIsleniyor('Kaydediliyor…');
      const f = await indir(ws, simdiki);
      await GaleriOgesi.create(f.uri);
      setIsleniyor(null);
      Toast.goster('Fotoğraflar uygulamasına kaydedildi');
    } catch (e: any) { setIsleniyor(null); Alert.alert('Kaydedilemedi', String(e?.message ?? e)); }
  };

  return (
    <Modal visible animationType="fade" onRequestClose={kapat} supportedOrientations={['portrait', 'landscape']}>
      <SafeAreaView style={st.tam} edges={['top', 'bottom']}>
        <View style={st.tamUst}>
          <Pressable onPress={kapat} hitSlop={10}><Text style={st.tamDugme}>Kapat</Text></Pressable>
          <View style={{ flex: 1 }}>
            <Text style={st.tamBaslik} numberOfLines={1}>{simdiki.ad}</Text>
            {ogeler.length > 1 && <Text style={[st.tamBaslik, { fontSize: 12, color: '#888' }]}>{sira + 1} / {ogeler.length}</Text>}
          </View>
          {(simdiki.tur === 'resim' || simdiki.tur === 'video') && (
            <Pressable onPress={kaydet} hitSlop={10}><Text style={st.tamDugme}>Kaydet</Text></Pressable>
          )}
          <Pressable onPress={paylas} hitSlop={10}><Text style={st.tamDugme}>Paylaş</Text></Pressable>
        </View>
        <FlatList
          ref={liste_}
          data={ogeler}
          keyExtractor={(x) => x.id}
          horizontal
          pagingEnabled
          showsHorizontalScrollIndicator={false}
          initialScrollIndex={sira}
          getItemLayout={(_, i) => ({ length: width, offset: width * i, index: i })}
          windowSize={3}
          initialNumToRender={1}
          maxToRenderPerBatch={2}
          onMomentumScrollEnd={(e) => {
            const i = Math.round(e.nativeEvent.contentOffset.x / Math.max(1, width));
            if (i !== sira && i >= 0 && i < ogeler.length) setSira(i);
          }}
          style={{ flex: 1 }}
          renderItem={({ item, index }) => (
            <Sayfa ws={ws} oge={item} aktif={index === sira} en={width} boy={height - 140} paylas={paylas} />
          )}
        />
        {isleniyor && (
          <View style={st.isleniyor}><ActivityIndicator color="#fff" /><Text style={{ color: '#fff' }}>{isleniyor}</Text></View>
        )}
      </SafeAreaView>
    </Modal>
  );
}

// ---------------- medya arşivi ----------------
export function MedyaArsivi({ liste, ws, ac, sil }: {
  liste: MedyaOge[] | null; ws: string; ac: (o: MedyaOge) => void; sil: (id: string) => void;
}) {
  const kare = (Dimensions.get('window').width - 4 * 3) / 3;
  if (liste === null) return <ActivityIndicator style={{ marginTop: 40 }} color={T.metin3} />;
  if (!liste.length) return (
    <Text style={st.bos}>Arşiv boş. Paşam'a "masaüstündeki resmi gönder" gibi bir şey de, buraya düşsün.</Text>
  );
  return (
    <FlatList
      data={liste}
      keyExtractor={(x) => x.id}
      numColumns={3}
      contentContainerStyle={{ gap: 3, padding: 3 }}
      columnWrapperStyle={{ gap: 3 }}
      renderItem={({ item }) => (
        <Pressable style={{ width: kare, height: kare }} onPress={() => ac(item)}
          onLongPress={() => Alert.alert('Arşivden çıkar?', `${item.ad}\nMac'teki asıl dosyaya dokunulmaz.`, [
            { text: 'Vazgeç', style: 'cancel' }, { text: 'Çıkar', style: 'destructive', onPress: () => sil(item.id) }])}>
          {item.tur === 'resim' || item.tur === 'video' ? (
            <OnbellekliResim ws={ws} oge={item} onizleme style={{ flex: 1, backgroundColor: T.yuzey3 }} resizeMode="cover" />
          ) : (
            <View style={st.kareIkon}>
              <Ikon ad={IKON[item.tur] ?? 'belge'} boyut={32} renk={IKON_TURUNCU} />
              <Text style={st.kareAd} numberOfLines={2}>{item.ad}</Text>
            </View>
          )}
          {item.tur === 'video' && <Text style={st.sure}>{sureYazi(item.sure)}</Text>}
        </Pressable>
      )}
    />
  );
}

const st = StyleSheet.create({
  balon: { maxWidth: 260, borderRadius: 16, overflow: 'hidden', backgroundColor: T.yuzey, borderWidth: 1, borderColor: T.kenar },
  balonResim: { backgroundColor: T.yuzey3 },
  oynatKap: { position: 'absolute', top: 0, left: 0, right: 0, bottom: 0, alignItems: 'center', justifyContent: 'center' },
  oynat: { width: 50, height: 50, borderRadius: 25,
    backgroundColor: 'rgba(0,0,0,0.55)', alignItems: 'center', justifyContent: 'center' },
  oynatYazi: { color: '#fff', fontSize: 22, marginLeft: 4 },
  sure: { position: 'absolute', right: 6, bottom: 5, color: '#fff', fontSize: 12, fontWeight: '600',
    backgroundColor: 'rgba(0,0,0,0.55)', paddingHorizontal: 5, borderRadius: 4, overflow: 'hidden' },
  dosyaSatir: { flexDirection: 'row', alignItems: 'center', gap: 10, padding: 12, minWidth: 200 },
  dosyaAd: { color: T.metin, fontSize: 15 },
  dosyaAlt: { color: T.metin3, fontSize: 12, marginTop: 2 },
  aciklama: { color: T.metin2, fontSize: 14, paddingHorizontal: 12, paddingVertical: 8 },
  tam: { flex: 1, backgroundColor: '#000' },
  tamUst: { flexDirection: 'row', alignItems: 'center', gap: 16, paddingHorizontal: 16, paddingVertical: 10 },
  tamBaslik: { flex: 1, color: '#ccc', fontSize: 14, textAlign: 'center' },
  tamDugme: { color: '#FF8A4C', fontSize: 16 },
  sesIkon: { alignItems: 'center', marginTop: 60 },
  dosyaOrta: { flex: 1, alignItems: 'center', justifyContent: 'center', gap: 8, padding: 24 },
  dugme: { backgroundColor: T.vurgu, borderRadius: 12, paddingVertical: 12, paddingHorizontal: 20, marginTop: 16 },
  dugmeYazi: { color: T.ustuneMetin, fontSize: 16, fontWeight: '600' },
  isleniyor: { position: 'absolute', alignSelf: 'center', top: '45%', flexDirection: 'row', gap: 10,
    backgroundColor: 'rgba(40,40,40,0.95)', padding: 14, borderRadius: 12 },
  bos: { color: T.metin3, fontSize: 15, textAlign: 'center', margin: 40, lineHeight: 22 },
  kareIkon: { flex: 1, backgroundColor: T.yuzey2, alignItems: 'center', justifyContent: 'center', padding: 6 },
  kareAd: { color: T.metin2, fontSize: 11, textAlign: 'center', marginTop: 4 },
});
