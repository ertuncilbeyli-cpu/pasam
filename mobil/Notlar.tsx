// Paşam not defteri: başlıklar (ör. firma adı) ve her başlıkta kendine mesaj atar gibi not balonları.
// Veri Mac'teki serviste (servis/notlar.json); websocket'le gelir/gider. Medya, sohbetteki gibi /medya/yukle ile yüklenir.
// Bir nota dokun: Bekliyor → Yapılıyor → Yapıldı. Uzun bas: düzenle / durum seç / sil.
import { ActionSheetIOS, alertPrompt } from './AndroidKatman';   // Android karşılıkları
import { Ikon, IKON_TURUNCU } from './Ikon';
import { useEffect, useRef, useState } from 'react';
import {
  ActivityIndicator, FlatList, Image, Keyboard, Linking, Pressable, StyleSheet, Text, TextInput, View,
} from 'react-native';
import * as Haptics from 'expo-haptics';
import * as ImagePicker from 'expo-image-picker';
import * as DocumentPicker from 'expo-document-picker';
import { File } from 'expo-file-system';
import { AudioModule, RecordingPresets, setAudioModeAsync, useAudioRecorder, type AudioMode } from 'expo-audio';
import { MedyaBalon, medyaAdresi, type MedyaOge } from './Medya';
import { T, golgeStil, BASLIK_YAZI } from './tema';
import { Alert } from './Katman';

export type NotDurum = 'bekliyor' | 'yapiliyor' | 'yapildi';
export type Not = { id: string; metin: string; durum: NotDurum; zaman: number; medya?: MedyaOge | null; kaynak?: string };
export type NotBaslik = { id: string; ad: string; zaman: number; notlar: Not[] };

const SIRA: NotDurum[] = ['bekliyor', 'yapiliyor', 'yapildi'];
const YAZI: Record<NotDurum, string> = { bekliyor: 'Bekliyor', yapiliyor: 'Yapılıyor', yapildi: 'Yapıldı' };
const RENK: Record<NotDurum, string> = { bekliyor: T.uyariAcik, yapiliyor: '#3B82F6', yapildi: T.basariAcik };
const sonraki = (d: NotDurum) => SIRA[(SIRA.indexOf(d) + 1) % SIRA.length];

type Bekleyen = { anahtar: string; uri: string; ad: string; tur: string; yuzde: number };

function saat(sn: number) {
  const d = new Date(sn * 1000), b = new Date();
  const hm = d.toLocaleTimeString('tr-TR', { hour: '2-digit', minute: '2-digit' });
  return d.toDateString() === b.toDateString() ? hm : `${d.toLocaleDateString('tr-TR', { day: 'numeric', month: 'short' })} ${hm}`;
}

// not metnindeki http(s):// ve www. bağlantıları: renkli + altı çizili, dokununca tarayıcıda açılır.
// Bağlantıya uzun basınca notun menüsü açılır (uzun = onLongPress verilince Text dokunmayı yutmaz).
const LINK = /(https?:\/\/[^\s<>"']+|www\.[^\s<>"']+)/gi;
function linkParcala(metin: string): { yazi: string; url?: string }[] {
  const parca: { yazi: string; url?: string }[] = [];
  let son = 0;
  for (const m of metin.matchAll(LINK)) {
    let ham = m[0];
    // sondaki noktalama bağlantıya dahil değil; kapanış parantezi ancak açılışı varsa dahil
    while (/[.,;:!?'"»)\]}]$/.test(ham)) {
      if (ham.endsWith(')') && (ham.match(/\(/g)?.length ?? 0) >= (ham.match(/\)/g)?.length ?? 0)) break;
      ham = ham.slice(0, -1);
    }
    const bas = m.index ?? 0;
    if (ham.length <= 4 || (ham.toLowerCase().startsWith('www.') && !ham.slice(4).includes('.'))) continue;
    if (bas > son) parca.push({ yazi: metin.slice(son, bas) });
    parca.push({ yazi: ham, url: /^https?:\/\//i.test(ham) ? ham : `https://${ham}` });
    son = bas + ham.length;
  }
  if (son < metin.length) parca.push({ yazi: metin.slice(son) });
  return parca;
}
function LinkliMetin({ metin, uzun }: { metin: string; uzun?: () => void }) {
  const parcalar = linkParcala(metin);
  if (!parcalar.some((p) => p.url)) return <>{metin}</>;
  return (
    <>
      {parcalar.map((p, i) => p.url ? (
        <Text key={i} style={st.link} accessibilityRole="link"
          onPress={() => { Haptics.selectionAsync().catch(() => {}); Linking.openURL(p.url!).catch((e) => Alert.alert('Açılamadı', String(e?.message ?? e))); }}
          onLongPress={uzun}>{p.yazi}</Text>
      ) : <Text key={i}>{p.yazi}</Text>)}
    </>
  );
}

function DurumEtiketi({ durum, dokun }: { durum: NotDurum; dokun?: () => void }) {
  return (
    <Pressable onPress={dokun} hitSlop={8} disabled={!dokun} accessibilityLabel={`Durum: ${YAZI[durum]}`}
      style={[st.etiket, { borderColor: RENK[durum], backgroundColor: RENK[durum] + '22' }]}>
      <View style={[st.etiketNokta, { backgroundColor: RENK[durum] }]} />
      <Text style={[st.etiketYazi, { color: RENK[durum] }]}>{YAZI[durum]}</Text>
    </Pressable>
  );
}

export function NotDefteri({ adres, basliklar, gonder, medyaAc, susturt, sesAyari }: {
  adres: string; basliklar: NotBaslik[] | null; gonder: (m: object) => void; medyaAc: (o: MedyaOge, liste?: MedyaOge[]) => void;
  susturt: () => void; sesAyari: Partial<AudioMode>;
}) {
  // dokununca durum anında değişsin: sunucunun yeni listesi gelene kadar yerel kopya
  // (sunucudan yeni liste gelince yerel değişiklikler kendiliğinden düşer)
  const [yerel, setYerel] = useState<{ kaynak: NotBaslik[] | null; liste: NotBaslik[] | null }>({ kaynak: null, liste: null });
  const veri = yerel.kaynak === basliklar && yerel.liste ? yerel.liste : basliklar;
  const setVeri = (f: (l: NotBaslik[] | null) => NotBaslik[] | null) =>
    setYerel((y) => ({ kaynak: basliklar, liste: f(y.kaynak === basliklar && y.liste ? y.liste : basliklar) }));
  const sayac = useRef(0);
  const [acik, setAcik] = useState<string | null>(null);
  const [yazi, setYazi] = useState('');
  const [bekleyenler, setBekleyenler] = useState<Bekleyen[]>([]);
  const [kayitta, setKayitta] = useState(false);
  const [kayitSure, setKayitSure] = useState(0);
  const kaydedici = useAudioRecorder(RecordingPresets.HIGH_QUALITY);
  const kayitAsama = useRef<'bos' | 'hazir' | 'kayit'>('bos');

  const baslik = veri?.find((b) => b.id === acik) ?? null;

  const notGuncelle = (id: string, d: Partial<Not> | null) => setVeri((l) => l && l.map((b) => ({
    ...b, notlar: d === null ? b.notlar.filter((n) => n.id !== id) : b.notlar.map((n) => (n.id === id ? { ...n, ...d } : n)),
  })));
  const durumYap = (n: Not, d: NotDurum) => {
    Haptics.selectionAsync().catch(() => {});
    notGuncelle(n.id, { durum: d });
    gonder({ tip: 'not_durum', id: n.id, durum: d });
  };
  const duzenle = (n: Not) => alertPrompt('Notu düzenle', undefined, [
    { text: 'Vazgeç', style: 'cancel' },
    { text: 'Kaydet', onPress: (t?: string) => {
      if (!(t ?? '').trim() && !n.medya) return;
      notGuncelle(n.id, { metin: (t ?? '').trim() }); gonder({ tip: 'not_duzenle', id: n.id, metin: (t ?? '').trim() });
    } },
  ], 'plain-text', n.metin);
  const sil = (n: Not) => Alert.alert('Not silinsin mi?', n.metin ? n.metin.slice(0, 80) : n.medya?.ad, [
    { text: 'Vazgeç', style: 'cancel' },
    { text: 'Sil', style: 'destructive', onPress: () => { notGuncelle(n.id, null); gonder({ tip: 'not_sil', id: n.id }); } },
  ]);
  const menu = (n: Not) => {
    Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Light).catch(() => {});
    const secenek = ['Vazgeç', ...SIRA.map((d) => (d === n.durum ? `✓ ${YAZI[d]}` : YAZI[d])), 'Düzenle', 'Sil'];
    ActionSheetIOS.showActionSheetWithOptions({ options: secenek, cancelButtonIndex: 0, destructiveButtonIndex: 5 }, (i) => {
      if (i >= 1 && i <= 3) durumYap(n, SIRA[i - 1]);
      else if (i === 4) duzenle(n);
      else if (i === 5) sil(n);
    });
  };

  // ---- başlıklar ----
  const yeniBaslik = () => alertPrompt('Yeni başlık', 'Örneğin firma adı.', [
    { text: 'Vazgeç', style: 'cancel' },
    { text: 'Aç', onPress: (t?: string) => { if ((t ?? '').trim()) gonder({ tip: 'not_baslik_ekle', ad: (t ?? '').trim() }); } },
  ], 'plain-text');
  const baslikMenu = (b: NotBaslik) => ActionSheetIOS.showActionSheetWithOptions(
    { options: ['Vazgeç', 'Yeniden adlandır', 'Başlığı sil'], cancelButtonIndex: 0, destructiveButtonIndex: 2, title: b.ad },
    (i) => {
      if (i === 1) alertPrompt('Başlığı adlandır', undefined, [
        { text: 'Vazgeç', style: 'cancel' },
        { text: 'Kaydet', onPress: (t?: string) => { if ((t ?? '').trim()) gonder({ tip: 'not_baslik_adlandir', id: b.id, ad: (t ?? '').trim() }); } },
      ], 'plain-text', b.ad);
      if (i === 2) Alert.alert(`"${b.ad}" silinsin mi?`, `İçindeki ${b.notlar.length} not da silinir.`, [
        { text: 'Vazgeç', style: 'cancel' },
        { text: 'Sil', style: 'destructive', onPress: () => gonder({ tip: 'not_baslik_sil', id: b.id }) },
      ]);
    });

  // ---- gönderme / medya ----
  const metinGonder = () => {
    const t = yazi.trim();
    if (!t || !baslik) return;
    gonder({ tip: 'not_ekle', baslik: baslik.id, metin: t });
    setYazi('');
  };
  const yukle = async (uri: string, ad: string, tur: string, silinsin = false) => {
    if (!baslik) return;
    const hedefBaslik = baslik.id;
    const anahtar = `y${sayac.current++}`;
    setBekleyenler((l) => [...l, { anahtar, uri, ad, tur, yuzde: 0 }]);
    const guncelle = (y: number) => setBekleyenler((l) => l.map((e) => (e.anahtar === anahtar ? { ...e, yuzde: y } : e)));
    try {
      const url = medyaAdresi(adres, 'yukle').replace('/medya/yukle?', `/medya/yukle?ad=${encodeURIComponent(ad)}&`);
      const r = await new File(uri).upload(url, {
        httpMethod: 'POST', headers: { 'Content-Type': 'application/octet-stream' },
        onProgress: (p: any) => { if (p?.totalBytes) guncelle(p.bytesSent / p.totalBytes); },
      } as any);
      if (r.status !== 200) throw new Error(`HTTP ${r.status}`);
      const oge: MedyaOge = JSON.parse(r.body).oge;
      gonder({ tip: 'not_ekle', baslik: hedefBaslik, medya: oge.id, metin: '' });
    } catch (e: any) {
      Alert.alert('Yüklenemedi', `${ad}: ${String(e?.message ?? e)}`);
    } finally {
      setBekleyenler((l) => l.filter((e) => e.anahtar !== anahtar));
      if (silinsin) { try { new File(uri).delete(); } catch {} }
    }
  };
  const ekSec = () => {
    Keyboard.dismiss();
    ActionSheetIOS.showActionSheetWithOptions(
      { options: ['Vazgeç', 'Fotoğraf / Video', 'Kamera', 'Belge / Ses dosyası'], cancelButtonIndex: 0 },
      async (i) => {
        try {
          if (i === 1 || i === 2) {
            if (i === 2) {
              const izin = await ImagePicker.requestCameraPermissionsAsync();
              if (!izin.granted) { Alert.alert('Kamera izni yok', "Ayarlar > Paşam'dan kamerayı aç."); return; }
            }
            const secim: ImagePicker.ImagePickerOptions = { mediaTypes: ['images', 'videos'], quality: 0.9 };
            const r = i === 1
              ? await ImagePicker.launchImageLibraryAsync({ ...secim, allowsMultipleSelection: true, selectionLimit: 10 })
              : await ImagePicker.launchCameraAsync(secim);
            if (r.canceled) return;
            for (const a of r.assets) {
              const tur = a.type === 'video' ? 'video' : 'resim';
              yukle(a.uri, a.fileName || `${tur === 'video' ? 'video' : 'foto'}-${Date.now()}.${tur === 'video' ? 'mov' : 'jpg'}`, tur);
            }
          } else if (i === 3) {
            const r = await DocumentPicker.getDocumentAsync({ multiple: true, copyToCacheDirectory: true });
            if (r.canceled) return;
            for (const a of r.assets) yukle(a.uri, a.name, 'dosya');
          }
        } catch (e: any) { Alert.alert('Olmadı', String(e?.message ?? e)); }
      });
  };

  // ---- sesli not: bas, konuş, ✓ ile kaydet ----
  const kayitBasla = async () => {
    if (kayitAsama.current !== 'bos') return;
    kayitAsama.current = 'hazir';
    try {
      const izin = await AudioModule.requestRecordingPermissionsAsync();
      if (!izin.granted) { kayitAsama.current = 'bos'; Alert.alert('Mikrofon izni yok', "Ayarlar > Paşam'dan mikrofonu aç."); return; }
      Keyboard.dismiss(); susturt();
      await setAudioModeAsync({ playsInSilentMode: true, allowsRecording: true, shouldPlayInBackground: false });
      await kaydedici.prepareToRecordAsync();
      kaydedici.record();
      kayitAsama.current = 'kayit'; setKayitta(true); setKayitSure(0);
      Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Medium).catch(() => {});
    } catch (e: any) {
      kayitAsama.current = 'bos'; setKayitta(false);
      await setAudioModeAsync(sesAyari).catch(() => {});
      Alert.alert('Kayıt başlamadı', String(e?.message ?? e));
    }
  };
  const kayitBitir = async (kaydet: boolean) => {
    if (kayitAsama.current !== 'kayit') return;
    kayitAsama.current = 'hazir'; setKayitta(false);
    try { await kaydedici.stop(); } catch {}
    await setAudioModeAsync(sesAyari).catch(() => {});
    kayitAsama.current = 'bos';
    const uri = kaydedici.uri;
    if (!uri) return;
    if (kaydet) {
      const d = new Date();
      const ad = `sesli-not-${d.getFullYear()}${String(d.getMonth() + 1).padStart(2, '0')}${String(d.getDate()).padStart(2, '0')}-${String(d.getHours()).padStart(2, '0')}${String(d.getMinutes()).padStart(2, '0')}${String(d.getSeconds()).padStart(2, '0')}.m4a`;
      yukle(uri, ad, 'ses', true);
    } else { try { new File(uri).delete(); } catch {} }
  };
  useEffect(() => {
    if (!kayitta) return;
    const bas = Date.now();
    const z = setInterval(() => setKayitSure(Math.floor((Date.now() - bas) / 1000)), 250);
    return () => clearInterval(z);
  }, [kayitta]);
  // ekrandan çıkarken kayıt açık kalmasın
  useEffect(() => () => { if (kayitAsama.current === 'kayit') { kaydedici.stop().catch(() => {}); setAudioModeAsync(sesAyari).catch(() => {}); } },
    // eslint-disable-next-line react-hooks/exhaustive-deps
    []);

  if (veri === null) return <ActivityIndicator style={{ marginTop: 40 }} color={T.metin3} />;

  // ---------------- başlık listesi ----------------
  if (!baslik) {
    const sirali = veri.slice().sort((a, b) => b.zaman - a.zaman);
    return (
      <FlatList
        data={sirali}
        keyExtractor={(b) => b.id}
        contentContainerStyle={{ padding: 12, gap: 8 }}
        ListHeaderComponent={
          <View style={{ gap: 8 }}>
            <Pressable style={({ pressed }) => [st.yeniBaslik, pressed && { opacity: 0.6 }]} onPress={yeniBaslik}>
              <Text style={st.yeniBaslikYazi}>＋  Yeni başlık</Text>
            </Pressable>
            <Text style={st.bolum}>Not defteri · başlığa dokun, uzun bas: adlandır / sil</Text>
          </View>
        }
        ListEmptyComponent={<Text style={st.bos}>Henüz başlık yok. Bir firma adıyla başlık aç, notlarını içine yaz.</Text>}
        renderItem={({ item }) => {
          const say = (d: NotDurum) => item.notlar.filter((n) => n.durum === d).length;
          const son = item.notlar[item.notlar.length - 1];
          return (
            <Pressable style={({ pressed }) => [st.satir, pressed && { opacity: 0.6 }]}
              onPress={() => { Haptics.selectionAsync().catch(() => {}); setAcik(item.id); }}
              onLongPress={() => baslikMenu(item)} delayLongPress={400}>
              <View style={{ flex: 1 }}>
                <Text style={st.satirAd} numberOfLines={1}>{item.ad}</Text>
                <Text style={st.satirAlt} numberOfLines={1}>
                  {son ? (son.metin || (son.medya ? son.medya.ad : '')) : 'Boş'}
                </Text>
              </View>
              <View style={{ flexDirection: 'row', gap: 5 }}>
                {SIRA.map((d) => say(d) > 0 && (
                  <View key={d} style={[st.sayac, { backgroundColor: RENK[d] + '33' }]}>
                    <Text style={[st.sayacYazi, { color: RENK[d] }]}>{say(d)}</Text>
                  </View>
                ))}
              </View>
              <Text style={st.ok}>›</Text>
            </Pressable>
          );
        }}
      />
    );
  }

  // ---------------- başlığın içi: not balonları ----------------
  const ters = baslik.notlar.slice().reverse();
  const say = (d: NotDurum) => baslik.notlar.filter((n) => n.durum === d).length;
  return (
    <View style={{ flex: 1 }}>
      <View style={st.ust}>
        <Pressable onPress={() => { setAcik(null); Keyboard.dismiss(); }} hitSlop={12}><Text style={st.geri}>‹</Text></Pressable>
        <View style={{ flex: 1 }}>
          <Text style={st.satirAd} numberOfLines={1}>{baslik.ad}</Text>
          <Text style={st.satirAlt}>
            {SIRA.map((d) => `${say(d)} ${YAZI[d].toLocaleLowerCase('tr-TR')}`).join(' · ')}
          </Text>
        </View>
      </View>
      <FlatList
        inverted
        data={ters}
        keyExtractor={(n) => n.id}
        keyboardDismissMode="interactive"
        contentContainerStyle={{ padding: 12, gap: 10 }}
        ListHeaderComponent={bekleyenler.length ? (
          <View style={{ gap: 8, marginTop: 10 }}>
            {bekleyenler.map((b) => (
              <View key={b.anahtar} style={[st.balonSatir]}>
                <View style={[st.balon, st.yukleniyor]}>
                  {b.tur === 'resim' || b.tur === 'video'
                    ? <Image source={{ uri: b.uri }} style={{ width: 52, height: 52, borderRadius: 8 }} />
                    : <Ikon ad={b.tur === 'ses' ? 'mikrofon' : 'belge'} boyut={26} renk={IKON_TURUNCU} />}
                  <Text style={st.satirAlt}>Yükleniyor %{Math.round(b.yuzde * 100)}</Text>
                </View>
              </View>
            ))}
          </View>
        ) : undefined}
        ListEmptyComponent={<Text style={st.bos}>İlk notunu yaz. Dokununca durumu değişir.</Text>}
        renderItem={({ item: n }) => {
          const bitti = n.durum === 'yapildi';
          return (
            <View style={st.balonSatir}>
              {n.medya ? (
                <View style={[st.medyaKap, { borderColor: RENK[n.durum] }]}>
                  <MedyaBalon oge={n.medya} ws={adres} ac={(o) => medyaAc(o, baslik.notlar.flatMap((x) => (x.medya ? [x.medya] : [])))} uzun={() => menu(n)} />
                  {!!n.metin && (
                    <Pressable onPress={() => durumYap(n, sonraki(n.durum))} onLongPress={() => menu(n)} delayLongPress={350}>
                      <Text style={[st.metin, { paddingHorizontal: 10, paddingTop: 6 }, bitti && st.bittiMetin]}><LinkliMetin metin={n.metin} uzun={() => menu(n)} /></Text>
                    </Pressable>
                  )}
                  <View style={st.altSatir}>
                    <DurumEtiketi durum={n.durum} dokun={() => durumYap(n, sonraki(n.durum))} />
                    <Text style={st.saat}>{saat(n.zaman)}{n.kaynak === 'pasam' ? ' · Paşam' : ''}</Text>
                  </View>
                </View>
              ) : (
                <Pressable onPress={() => durumYap(n, sonraki(n.durum))} onLongPress={() => menu(n)} delayLongPress={350}
                  style={({ pressed }) => [st.balon, { borderLeftColor: RENK[n.durum] }, pressed && { opacity: 0.75 }]}
                  accessibilityHint="Dokun: durumu değiştir. Uzun bas: menü.">
                  <Text style={[st.metin, bitti && st.bittiMetin]}><LinkliMetin metin={n.metin} uzun={() => menu(n)} /></Text>
                  <View style={st.altSatir}>
                    <DurumEtiketi durum={n.durum} />
                    <Text style={st.saat}>{saat(n.zaman)}{n.kaynak === 'pasam' ? ' · Paşam' : ''}</Text>
                  </View>
                </Pressable>
              )}
            </View>
          );
        }}
      />
      <View style={st.alt}>
        {kayitta ? (
          <>
            <Pressable style={[st.yuvarlak, { backgroundColor: T.yuzey2, borderWidth: 1, borderColor: T.kenar }]} onPress={() => kayitBitir(false)} hitSlop={6}>
              <Ikon ad="kapat" boyut={22} />
            </Pressable>
            <View style={st.kayitCubuk}>
              <View style={st.kayitNokta} />
              <Text style={st.kayitYazi}>Sesli not · {Math.floor(kayitSure / 60)}:{String(kayitSure % 60).padStart(2, '0')}</Text>
            </View>
            <Pressable style={[st.yuvarlak, { backgroundColor: T.basariAcik }]} onPress={() => kayitBitir(true)} hitSlop={6}>
              <Ikon ad="onay" boyut={24} renk={T.ustuneMetin} />
            </Pressable>
          </>
        ) : (
          <>
            <Pressable style={st.arti} onPress={ekSec} hitSlop={6} accessibilityLabel="Medya ekle"><Ikon ad="arti" boyut={26} renk={T.metin2} /></Pressable>
            <TextInput style={st.girdi} value={yazi} onChangeText={setYazi} placeholder="Not yaz…"
              placeholderTextColor={T.metin3} selectionColor={T.vurgu} keyboardAppearance="light" multiline />
            {yazi.trim() ? (
              <Pressable style={[st.yuvarlak, { backgroundColor: T.vurgu }]} onPress={metinGonder} accessibilityLabel="Notu gönder">
                <Ikon ad="gonder" boyut={24} renk={T.ustuneMetin} />
              </Pressable>
            ) : (
              <Pressable style={[st.yuvarlak, { backgroundColor: T.yuzey2, borderWidth: 1, borderColor: T.kenar }]} onPress={kayitBasla} hitSlop={6} accessibilityLabel="Sesli not kaydet">
                <Ikon ad="mikrofon" boyut={22} />
              </Pressable>
            )}
          </>
        )}
      </View>
    </View>
  );
}

const st = StyleSheet.create({
  bolum: { color: T.metin2, fontSize: 13, fontWeight: '600', marginTop: 4 },
  bos: { color: T.metin3, fontSize: 15, textAlign: 'center', marginTop: 40, marginHorizontal: 24, lineHeight: 21 },
  yeniBaslik: { padding: 13, borderRadius: 12, borderWidth: 1, borderColor: 'rgba(243,99,24,0.45)', backgroundColor: T.vurguAcik, alignItems: 'center' },
  yeniBaslikYazi: { color: T.vurguMetin, fontSize: 15, ...BASLIK_YAZI, fontWeight: '700' },
  satir: { flexDirection: 'row', alignItems: 'center', gap: 10, padding: 12, borderRadius: 12, backgroundColor: T.yuzey, borderWidth: 1, borderColor: T.kenar, ...golgeStil },
  satirAd: { color: T.metin, fontSize: 15, fontWeight: '600' },
  satirAlt: { color: T.metin3, fontSize: 12, marginTop: 2 },
  sayac: { minWidth: 22, paddingHorizontal: 6, paddingVertical: 2, borderRadius: 10, alignItems: 'center' },
  sayacYazi: { fontSize: 12, ...BASLIK_YAZI, fontWeight: '700', fontVariant: ['tabular-nums'] },
  ok: { color: T.metin3, fontSize: 22, fontWeight: '300' },
  ust: { flexDirection: 'row', alignItems: 'center', gap: 12, paddingHorizontal: 14, paddingVertical: 10,
    borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: T.kenar },
  geri: { color: T.metin2, fontSize: 32, fontWeight: '300', lineHeight: 34 },
  balonSatir: { alignItems: 'flex-end', paddingLeft: 40 },
  balon: { backgroundColor: T.yuzey, ...golgeStil, borderRadius: 16, borderLeftWidth: 4, paddingHorizontal: 12, paddingVertical: 8, maxWidth: '100%' },
  medyaKap: { borderRadius: 18, borderWidth: 2, overflow: 'hidden', backgroundColor: T.yuzey2 },
  yukleniyor: { flexDirection: 'row', alignItems: 'center', gap: 10, borderLeftColor: T.kenarKoyu },
  metin: { color: T.metin, fontSize: 16, lineHeight: 22 },
  bittiMetin: { color: T.metin3, textDecorationLine: 'line-through' },
  link: { color: T.bilgi, textDecorationLine: 'underline' },
  altSatir: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', gap: 10, marginTop: 6, paddingHorizontal: 2, paddingBottom: 2 },
  etiket: { flexDirection: 'row', alignItems: 'center', gap: 5, borderWidth: 1, borderRadius: 10, paddingHorizontal: 7, paddingVertical: 2, marginLeft: 4 },
  etiketNokta: { width: 7, height: 7, borderRadius: 4 },
  etiketYazi: { fontSize: 12, ...BASLIK_YAZI, fontWeight: '700' },
  saat: { color: T.metin3, fontSize: 11, fontVariant: ['tabular-nums'], marginRight: 6 },
  // yazma şeridi sohbetteki gibi: zeminle aynı, yazı kutusu kenarlıklı ve yuvarlak köşeli
  alt: { flexDirection: 'row', alignItems: 'flex-end', gap: 10, padding: 10 },
  girdi: { flex: 1, color: T.metin, fontSize: 16, maxHeight: 120, minHeight: 46, paddingHorizontal: 16, paddingTop: 12, paddingBottom: 12,
    backgroundColor: T.yuzey, borderRadius: 23, borderWidth: 1, borderColor: T.kenarKoyu },
  yuvarlak: { width: 46, height: 46, borderRadius: 23, alignItems: 'center', justifyContent: 'center' },
  ikon: { color: T.metin, fontSize: 20 },
  arti: { width: 36, height: 46, alignItems: 'center', justifyContent: 'center' },
  artiYazi: { color: T.metin2, fontSize: 26, fontWeight: '300' },
  kayitCubuk: { flex: 1, height: 46, borderRadius: 23, backgroundColor: T.vurguAcik, flexDirection: 'row', alignItems: 'center', justifyContent: 'center', gap: 8 },
  kayitNokta: { width: 10, height: 10, borderRadius: 5, backgroundColor: T.hata },
  kayitYazi: { color: T.metin, fontSize: 15, fontWeight: '600' },
});
