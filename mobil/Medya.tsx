// Paşam'ın Mac'ten gönderdiği medya: sohbet balonu, tam ekran görüntüleyici ve medya arşivi.
// Dosyalar Mac'teki servisten https://<mac>.ts.net/medya/<id>?jeton=… adresinden gelir (Range destekli).
import { Ikon, IKON_TURUNCU, type IkonAd } from './Ikon';
import { useEffect, useState } from 'react';
import {
  ActivityIndicator, Alert, Dimensions, FlatList, Image, Modal, Pressable, ScrollView, StyleSheet, Text, View,
} from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';
import { File, Paths } from 'expo-file-system';
import * as Sharing from 'expo-sharing';
import { Asset as GaleriOgesi, requestPermissionsAsync } from 'expo-media-library';
import { useVideoPlayer, VideoView } from 'expo-video';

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
          <Image source={{ uri: medyaAdresi(ws, oge.id, true) }} style={[st.balonResim, kutu]} resizeMode="contain"
            onLoad={(e) => {
              const k = e.nativeEvent?.source;
              if (k?.width && k?.height && Math.abs(k.width / k.height - oran) > 0.01) setOran(k.width / k.height);
            }} />
          {oge.tur === 'video' && (
            <View style={st.oynatKap} pointerEvents="none"><View style={st.oynat}><Ikon ad="oynat" boyut={20} /></View></View>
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

// ---------------- indirme yardımcısı (paylaş / galeriye kaydet için) ----------------
async function indir(ws: string, oge: MedyaOge): Promise<File> {
  const hedef = new File(Paths.cache, `${oge.id}-${oge.ad.replace(/[/\\]/g, '_')}`);
  if (hedef.exists && hedef.size > 0) return hedef;
  return File.downloadFileAsync(medyaAdresi(ws, oge.id), hedef);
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

// ---------------- tam ekran görüntüleyici ----------------
export function Goruntuleyici({ oge, ws, kapat }: { oge: MedyaOge | null; ws: string; kapat: () => void }) {
  const [isleniyor, setIsleniyor] = useState<string | null>(null);
  if (!oge) return null;
  const adres = medyaAdresi(ws, oge.id);
  const { width, height } = Dimensions.get('window');

  const paylas = async () => {
    try { setIsleniyor('İndiriliyor…'); const f = await indir(ws, oge); setIsleniyor(null); await Sharing.shareAsync(f.uri); }
    catch (e: any) { setIsleniyor(null); Alert.alert('Olmadı', String(e?.message ?? e)); }
  };
  const kaydet = async () => {
    try {
      const izin = await requestPermissionsAsync(true);
      if (!izin.granted) { Alert.alert('İzin yok', "Ayarlar > Paşam > Fotoğraflar'dan izin ver."); return; }
      setIsleniyor('Kaydediliyor…');
      const f = await indir(ws, oge);
      await GaleriOgesi.create(f.uri);
      setIsleniyor(null);
      Alert.alert('Kaydedildi', 'Fotoğraflar uygulamasında.');
    } catch (e: any) { setIsleniyor(null); Alert.alert('Kaydedilemedi', String(e?.message ?? e)); }
  };

  return (
    <Modal visible animationType="fade" onRequestClose={kapat} supportedOrientations={['portrait', 'landscape']}>
      <SafeAreaView style={st.tam} edges={['top', 'bottom']}>
        <View style={st.tamUst}>
          <Pressable onPress={kapat} hitSlop={10}><Text style={st.tamDugme}>Kapat</Text></Pressable>
          <Text style={st.tamBaslik} numberOfLines={1}>{oge.ad}</Text>
          {(oge.tur === 'resim' || oge.tur === 'video') && (
            <Pressable onPress={kaydet} hitSlop={10}><Text style={st.tamDugme}>Kaydet</Text></Pressable>
          )}
          <Pressable onPress={paylas} hitSlop={10}><Text style={st.tamDugme}>Paylaş</Text></Pressable>
        </View>
        <View style={{ flex: 1 }}>
          {oge.tur === 'resim' ? (
            <ScrollView maximumZoomScale={5} minimumZoomScale={1} centerContent
              contentContainerStyle={{ flexGrow: 1, justifyContent: 'center' }}
              showsHorizontalScrollIndicator={false} showsVerticalScrollIndicator={false}>
              <Image source={{ uri: adres }} style={{ width, height: height - 140 }} resizeMode="contain" />
            </ScrollView>
          ) : oge.tur === 'video' || oge.tur === 'ses' ? (
            <View style={{ flex: 1 }}>
              {oge.tur === 'ses' && <View style={st.sesIkon}><Ikon ad="muzik" boyut={56} renk={IKON_TURUNCU} /></View>}
              <VideoOynatici adres={adres} />
            </View>
          ) : (
            <View style={st.dosyaOrta}>
              <Ikon ad="belge" boyut={64} renk={IKON_TURUNCU} />
              <Text style={st.dosyaAd}>{oge.ad}</Text>
              <Text style={st.dosyaAlt}>{boyutYazi(oge.boyut)}</Text>
              <Pressable style={st.dugme} onPress={paylas}><Text style={st.dugmeYazi}>Aç / Dosyalar'a kaydet</Text></Pressable>
            </View>
          )}
          {!!oge.aciklama && <Text style={[st.aciklama, { padding: 12 }]}>{oge.aciklama}</Text>}
        </View>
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
  if (liste === null) return <ActivityIndicator style={{ marginTop: 40 }} color="#aaa" />;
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
            <Image source={{ uri: medyaAdresi(ws, item.id, true) }} style={{ flex: 1, backgroundColor: '#222' }} />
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
  balon: { maxWidth: 260, borderRadius: 16, overflow: 'hidden', backgroundColor: 'rgba(255,255,255,0.11)' },
  balonResim: { backgroundColor: '#222' },
  oynatKap: { position: 'absolute', top: 0, left: 0, right: 0, bottom: 0, alignItems: 'center', justifyContent: 'center' },
  oynat: { width: 50, height: 50, borderRadius: 25,
    backgroundColor: 'rgba(0,0,0,0.55)', alignItems: 'center', justifyContent: 'center' },
  oynatYazi: { color: '#fff', fontSize: 22, marginLeft: 4 },
  sure: { position: 'absolute', right: 6, bottom: 5, color: '#fff', fontSize: 12, fontWeight: '600',
    backgroundColor: 'rgba(0,0,0,0.55)', paddingHorizontal: 5, borderRadius: 4, overflow: 'hidden' },
  dosyaSatir: { flexDirection: 'row', alignItems: 'center', gap: 10, padding: 12, minWidth: 200 },
  dosyaAd: { color: '#fff', fontSize: 15 },
  dosyaAlt: { color: '#999', fontSize: 12, marginTop: 2 },
  aciklama: { color: '#ddd', fontSize: 14, paddingHorizontal: 12, paddingVertical: 8 },
  tam: { flex: 1, backgroundColor: '#000' },
  tamUst: { flexDirection: 'row', alignItems: 'center', gap: 16, paddingHorizontal: 16, paddingVertical: 10 },
  tamBaslik: { flex: 1, color: '#ccc', fontSize: 14, textAlign: 'center' },
  tamDugme: { color: '#4da3ff', fontSize: 16 },
  sesIkon: { alignItems: 'center', marginTop: 60 },
  dosyaOrta: { flex: 1, alignItems: 'center', justifyContent: 'center', gap: 8, padding: 24 },
  dugme: { backgroundColor: '#3b82f6', borderRadius: 12, paddingVertical: 12, paddingHorizontal: 20, marginTop: 16 },
  dugmeYazi: { color: '#fff', fontSize: 16, fontWeight: '600' },
  isleniyor: { position: 'absolute', alignSelf: 'center', top: '45%', flexDirection: 'row', gap: 10,
    backgroundColor: 'rgba(40,40,40,0.95)', padding: 14, borderRadius: 12 },
  bos: { color: '#777', fontSize: 15, textAlign: 'center', margin: 40, lineHeight: 22 },
  kareIkon: { flex: 1, backgroundColor: '#1c1c20', alignItems: 'center', justifyContent: 'center', padding: 6 },
  kareAd: { color: '#aaa', fontSize: 11, textAlign: 'center', marginTop: 4 },
});
