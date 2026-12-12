// Paşam — telefondan Mac'teki Paşam'la konuşma uygulaması.
// Mac'teki servis (servis/pasam.py) telefon kapısını 127.0.0.1:47801'de açar; Tailscale serve bunu
// https://<mac>.<tailnet>.ts.net adresine taşır. Bağlantı kodu: wss://<adres>/?jeton=<jeton>
import { ActionSheetIOS, alertPrompt, AndroidKatman } from './AndroidKatman';   // Android karşılıkları
import Svg, { Path } from 'react-native-svg';
import { StatusBar } from 'expo-status-bar';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  ActivityIndicator, Animated, AppState, Easing, Image, FlatList, Keyboard, KeyboardAvoidingView, Linking, Modal, Platform, Pressable,
  StyleSheet, Text, TextInput, View, PanResponder, useWindowDimensions,
  ScrollView,
} from 'react-native';
import Kafa from './Kafa';
import { Ikon, IKON_TURUNCU } from './Ikon';
import { bildirimDokunusu, pushTokenAl, rozetiSil } from './Bildirim';
import { NotDefteri, type NotBaslik } from './Notlar';
import { Goruntuleyici, MedyaArsivi, MedyaBalon, medyaAdresi, videoDurumu, type MedyaOge } from './Medya';
import { LinkKarti } from './LinkKarti';
import { AjanKarti, BitenSatir, type AjanIlerleme } from './AjanKarti';
import { MacEkrani, MacEkraniSimge, type EkranDinleyici } from './MacEkrani';
import { CanliAyar } from './CanliEtkinlik';
import { canliGuncelle } from './CanliBildirim';
import { DokunmaSesi } from './Dokunma';
import { akisKayitVar, akisModul, akisVar } from './AkisSes';
import * as ImagePicker from 'expo-image-picker';
import * as DocumentPicker from 'expo-document-picker';

// telefondan Mac'e giden ek: önce yüklenir (Mac'te Drive'daki "telefondan" klasörüne), sonra mesajla gider
type Ek = { anahtar: string; uri: string; ad: string; tur: string; yuzde: number; oge?: MedyaOge; hata?: boolean };
import { SafeAreaProvider, SafeAreaView } from 'react-native-safe-area-context';
import * as Clipboard from 'expo-clipboard';
import * as Haptics from 'expo-haptics';
import * as Speech from 'expo-speech';
import { File, Paths } from 'expo-file-system';
import {
  AudioModule, RecordingPresets, createAudioPlayer, setAudioModeAsync, setIsAudioActiveAsync, useAudioRecorder,
  type AudioPlayer,
} from 'expo-audio';
import { T, golgeStil, BASLIK_YAZI } from './tema';
import { Alert, Anahtar, KatmanKok, Toast } from './Katman';

// WhatsApp taslağı: dokununca WhatsApp o sohbette mesaj yazılı açılır; göndermeyi kullanıcı yapar
type Baglanti = { id: string; tur: string; kisi: string; numara: string; url: string; metin: string; not?: string };
// Paşam'ın [[SECENEK]] sorusu: her soru ayrı grup, sorunun geçtiği mesajın altında düğmeler (cevap: işaretlenmiş seçim)
type SecenekGrup = { soru: string; secenekler: string[]; cevap?: string };
type Mesaj = { id: string; tur: 'ben' | 'o' | 'bilgi' | 'hata' | 'medya' | 'baglanti'; metin: string; medya?: MedyaOge; zaman?: number; baglanti?: Baglanti;
  secenek?: SecenekGrup[]; ekler?: MedyaOge[]; alinti?: Alinti };
// WhatsApp tarzı alıntı: bir mesaja cevap verirken o mesajın kısa hali (servise de gider, geçmişte kalır)
type Alinti = { metin: string; kimden: 'ben' | 'o' };
const alintiYap = (m: Mesaj): Alinti | null => {
  const t = (m.tur === 'ben' ? m.metin.replace(EK_ISARET, '') : m.metin).replace(/\s+/g, ' ').trim().slice(0, 300);
  return t && (m.tur === 'ben' || m.tur === 'o') ? { metin: t, kimden: m.tur } : null;
};
const alintiOku = (a: any): Alinti | undefined =>
  a && typeof a.metin === 'string' && a.metin ? { metin: a.metin.slice(0, 300), kimden: a.kimden === 'ben' ? 'ben' : 'o' } : undefined;
// Mesajla gönderilen ekler balonda metnin ÜSTÜNDE görünsün: servis ekleri ayrı 'medya' (kimden: ben) kaydı olarak yollar
// (geçmişte mesajdan önce, canlıda sonra gelir); metindeki "📎N" işaretine göre o 'ben' mesajına bağlanır.
const EK_ISARET = /\s*📎\s?(\d+)(?: dosya)?\s*$/;
const ekSayisi = (m: Mesaj) => Number(m.metin.match(EK_ISARET)?.[1] ?? 0);
function ekleriBirlestir(m: Mesaj[]): Mesaj[] {
  const ekli = new Set(m.flatMap((x) => x.ekler?.map((e) => e.id) ?? []));
  const out: Mesaj[] = [];
  let bekleyen: Mesaj[] = [];
  for (const x of m) {
    if (x.tur === 'medya' && x.medya?.kimden === 'ben') {
      if (ekli.has(x.medya.id)) continue;   // aynı ek mesajın kendi listesinde zaten var
      const son = out[out.length - 1];
      if (!bekleyen.length && son?.tur === 'ben' && (son.ekler?.length ?? 0) < ekSayisi(son)) {
        out[out.length - 1] = { ...son, ekler: [...(son.ekler ?? []), x.medya] }; continue;
      }
      bekleyen.push(x); continue;
    }
    if (x.tur === 'ben' && bekleyen.length) {
      const eksik = ekSayisi(x) - (x.ekler?.length ?? 0);
      if (eksik > 0) {
        const al = bekleyen.slice(-eksik);
        out.push(...bekleyen.slice(0, bekleyen.length - al.length)); bekleyen = [];
        out.push({ ...x, ekler: [...(x.ekler ?? []), ...al.map((b) => b.medya!)] }); continue;
      }
    }
    out.push(...bekleyen); bekleyen = [];
    out.push(x);
  }
  out.push(...bekleyen);
  return out;
}
const ekMetni = (m: Mesaj) => (m.ekler?.length ? m.metin.replace(EK_ISARET, '').replace(/^📎 \d+ dosya$/, '').trim() : m.metin);
const sadeMetin = (t: string) => t.replace(/[*_`#>]+/g, '').replace(/\s+/g, ' ').trim().toLocaleLowerCase('tr');
// seçenek gruplarını mesajlara yerleştir: son kullanıcı mesajından sonraki Paşam balonlarından sorunun geçtiğine
// (bulunamazsa sonuncusuna). Aynı soru o balonda zaten varsa (yeniden bağlanınca tekrar gelir) eklenmez.
const gruplariYerlestir = (m: Mesaj[], gruplar: SecenekGrup[]): Mesaj[] => {
  let bas = 0;
  for (let i = m.length - 1; i >= 0; i--) if (m[i].tur === 'ben') { bas = i + 1; break; }
  let adaylar = m.map((x, i) => i).filter((i) => i >= bas && m[i].tur === 'o');
  if (!adaylar.length) {
    const son = m.map((x, i) => i).filter((i) => m[i].tur === 'o').pop();
    if (son === undefined) return m;
    adaylar = [son];
  }
  const yeni = [...m];
  let degisti = false;
  for (const g of gruplar) {
    const soru = sadeMetin(g.soru || '');
    const hedef = [...adaylar].reverse().find((i) => soru && sadeMetin(yeni[i].metin).includes(soru)) ?? adaylar[adaylar.length - 1];
    const x = yeni[hedef];
    const ayni = (y: SecenekGrup) => sadeMetin(y.soru) === soru && y.secenekler.join('|') === g.secenekler.join('|');
    if (adaylar.some((i) => (yeni[i].secenek ?? []).some(ayni))) continue;
    yeni[hedef] = { ...x, secenek: [...(x.secenek ?? []), { soru: g.soru || '', secenekler: g.secenekler }] };
    degisti = true;
  }
  return degisti ? yeni : m;
};
// cevaplanan soruları işaretle: en yeniden geriye, aynı sorunun cevaplanmamış ilk grubu; mesaj (balonun başı)
// verilmişse önce o balon aranır (aynı soru birkaç mesajda sorulduysa doğrusu işaretlensin)
type SecenekYanit = { soru: string; cevap: string; mesaj?: string };
const secenekIsaretle = (m: Mesaj[], yanitlar: SecenekYanit[]): Mesaj[] => {
  let yeni = m;
  for (const y of yanitlar) {
    const soru = sadeMetin(y.soru || '');
    const bas = sadeMetin(y.mesaj || '');
    const uygun = (i: number) => (yeni[i].secenek ?? []).findIndex((g) => sadeMetin(g.soru) === soru && !g.cevap);
    let sec = bas ? [...yeni.keys()].reverse().find((i) => sadeMetin(yeni[i].metin).startsWith(bas) && uygun(i) >= 0) : undefined;
    if (sec === undefined) sec = [...yeni.keys()].reverse().find((i) => uygun(i) >= 0);
    if (sec === undefined) continue;
    const i = sec, gi = uygun(i);
    if (yeni === m) yeni = [...m];
    yeni[i] = { ...yeni[i], secenek: yeni[i].secenek!.map((g, k) => (k === gi ? { ...g, cevap: y.cevap } : g)) };
  }
  return yeni;
};
// Tek sohbet var (sohbet listesi yok). Ajan = bir Claude Code oturumu; aynı oturumu sürdüren çalışmalar tek satır.
type Ekran = 'sohbet' | 'medya' | 'ajanlar' | 'ajan' | 'notlar';
type AjanOzet = { id: string; ad: string; klasor: string; basla?: number; bitis?: number | null; aktif: boolean; son: number; kayit: boolean;
  konu?: string; ozet?: string; ad_verildi?: boolean; arsiv?: boolean; kilitli?: boolean; calisma?: number; model_efor?: string;
  oturum?: string; ilerleme?: AjanIlerleme; onay?: string };
type AjanOlay = { tur: 'ben' | 'o' | 'arac' | 'sonuc' | 'bilgi'; metin: string; zaman?: number | null; hata?: boolean };
// Öndeyken sessiz anahtarına uyar (iOS "ambient"). Arka plana geçerken "playback"e döner ki konuşma sürsün
// (iOS'ta arka planda çalabilen mod sessiz anahtarını yok sayar; ikisi birden mümkün değil).
// playback kategorisi: ses tuşları zil değil medya sesini değiştirir (ambient'te zili değiştirir)
const SES_AYARI = { playsInSilentMode: true, allowsRecording: false, shouldPlayInBackground: true } as const;
const ARKA_PLAN_SES = { playsInSilentMode: true, allowsRecording: false, shouldPlayInBackground: true } as const;

const AYAR_DOSYASI = new File(Paths.document, 'baglanti.json');
let sayac = 0;
const yeniId = () => `${Date.now()}-${sayac++}`;
// Giden mesaj kuyruğu: yazılan/söylenen mesaj önce burada durur, servis 'alindi' (ack) diyene kadar
// gerekirse yeniden bağlanıp tekrar yollanır. Yazılı mesajlar uygulama kapansa da kaybolmasın diye diske yazılır.
type GidenDurum = 'bekliyor' | 'gonderiliyor' | 'iletildi' | 'hata';
type Giden = {
  gid: string; tip: 'yaz' | 'ses_kaydi' | 'ses_akis_bitti'; govde: Record<string, unknown>; metin: string; durum: GidenDurum;
  olusma: number; deneme: number; sonDeneme: number; bekleme: number; onay?: number; neden?: string;
  medya?: MedyaOge[];   // mesajla giden ekler (balonda metnin üstünde gösterilir)
};
const GIDEN_DOSYASI = new File(Paths.document, 'giden.json');
// Sesli mesaj ayarı: "Sessizlikte otomatik gönder" (varsayılan açık). Yalnız akışlı kayıt (yerel modül) varken çalışır.
const SES_AYAR_DOSYASI = new File(Paths.document, 'ses_ayar.json');
const SESSIZ_ESIK = 1.0;   // sn: konuşmadan sonra bu kadar sessizlik → kendiliğinden gönder (0,9 cümle arasında kesiyordu, benzetim)
const otoGonderOku = (): boolean => {
  try { return SES_AYAR_DOSYASI.exists ? JSON.parse(SES_AYAR_DOSYASI.textSync()).otoGonder !== false : true; } catch { return true; }
};
const ONAY_SURESI = 7000;            // bu sürede onay gelmezse soket yarı ölü sayılır: yeniden bağlan, yeniden yolla
const AZAMI_DENEME = 3;              // bu kadar yollamada onay yoksa "gönderilemedi"
const KUYRUK_OMRU = 5 * 60 * 1000;   // bağlantı bu kadar dönmezse otomatik gönderme yerine "gönderilemedi"
const PING_SURESI = 4000;            // ping'e bu sürede hiçbir şey gelmezse bağlantı ölü
const gidenKimlik = () => `g${Date.now().toString(36)}${Math.random().toString(36).slice(2, 9)}`;
const gidenYukle = (): Giden[] => {
  try {
    if (!GIDEN_DOSYASI.exists) return [];
    const l = JSON.parse(GIDEN_DOSYASI.textSync());
    if (!Array.isArray(l)) return [];
    const simdi = Date.now();
    return l.filter((x: Giden) => x && x.gid && x.tip === 'yaz').map((x: Giden) => ({
      ...x, deneme: 0, durum: simdi - x.olusma > KUYRUK_OMRU ? 'hata' as const : 'bekliyor' as const }));
  } catch { return []; }
};
// balonun altındaki saat (WhatsApp gibi): bugünse yalnız saat, değilse gün + saat
const iki = (n: number) => String(n).padStart(2, '0');
function saatYazi(ms?: number) {
  if (!ms) return '';
  const d = new Date(ms), b = new Date();
  const hm = `${iki(d.getHours())}:${iki(d.getMinutes())}`;
  if (d.toDateString() === b.toDateString()) return hm;
  const dun = new Date(b); dun.setDate(b.getDate() - 1);
  if (d.toDateString() === dun.toDateString()) return `Dün ${hm}`;
  return `${d.toLocaleDateString('tr-TR', { day: 'numeric', month: 'short' })} ${hm}`;
}

// Medya düğmesi simgesi: küçük resim çerçevesi (dağ + güneş), ek paket gerektirmez
function MedyaSimge({ renk }: { renk: string }) {
  return (
    <View style={{ width: 22, height: 18, borderWidth: 1.8, borderColor: renk, borderRadius: 4, overflow: 'hidden' }}>
      <View style={{ position: 'absolute', top: 3, right: 3, width: 4, height: 4, borderRadius: 2, backgroundColor: renk }} />
      <View style={{ position: 'absolute', bottom: -6, left: 1, width: 11, height: 11, backgroundColor: renk, transform: [{ rotate: '45deg' }] }} />
      <View style={{ position: 'absolute', bottom: -5, left: 8, width: 8, height: 8, backgroundColor: renk, transform: [{ rotate: '45deg' }] }} />
    </View>
  );
}

// Not defteri simgesi: çizgili kâğıt
function NotSimge({ renk, boy = 20 }: { renk: string; boy?: number }) {
  return (
    <Svg width={boy} height={boy * 1.1} viewBox="0 0 20 22">
      <Path d="M3 2h11l3 3v15H3z" stroke={renk} strokeWidth={1.8} fill="none" strokeLinejoin="round" />
      <Path d="M6.5 8h7M6.5 11.5h7M6.5 15h4.5" stroke={renk} strokeWidth={1.6} strokeLinecap="round" />
    </Svg>
  );
}

// Ses düğmesi simgesi: hoparlör + dalgalar; sessizde üstü çizili
function SesSimge({ renk, sessiz }: { renk: string; sessiz: boolean }) {
  return (
    <Svg width={24} height={20} viewBox="0 0 24 20">
      <Path d="M2 7h4l5-4.5v15L6 13H2z" fill={renk} />
      {sessiz ? (
        <Path d="M15 6.5l6 7M21 6.5l-6 7" stroke={renk} strokeWidth={2} strokeLinecap="round" />
      ) : (
        <Path d="M14.5 7a4 4 0 0 1 0 6M17.5 4.5a7.5 7.5 0 0 1 0 11" stroke={renk} strokeWidth={1.8} fill="none" strokeLinecap="round" />
      )}
    </Svg>
  );
}

const DURUM_YAZISI: Record<string, string> = {
  baglaniyor: 'Bağlanıyor…', bekliyor: 'Hazır', dinliyor: 'Dinliyor…', yaziya_ceviriyor: 'Ne dedin, bakıyorum…',
  dusunuyor: 'Düşünüyor…', konusuyor: 'Konuşuyor', kopuk: 'Bağlantı yok',
};
// düşünürken kafanın altındaki söz balonu
const DUSUNCE: Record<string, string> = {
  yaziya_ceviriyor: 'Ne dedin, bir bakayım…', dusunuyor: 'Düşünüyorum patron…',
};
const DURUM_RENGI: Record<string, string> = {
  bekliyor: T.basariAcik, dinliyor: '#0891B2', yaziya_ceviriyor: '#D97706', dusunuyor: '#D97706',
  konusuyor: T.vurgu, baglaniyor: T.metin3, kopuk: T.hata,
};

function adresCoz(kod: string): string | null {
  // React Native'in URL sınıfı searchParams'ı desteklemiyor: düz ifadeyle ayrıştır
  const t = kod.trim().replace(/^https:/, 'wss:').replace(/^http:/, 'ws:');
  const m = t.match(/^(wss?):\/\/([^\s/?#]+)\/?\?(?:.*&)?jeton=([\w-]+)/);
  return m ? `${m[1]}://${m[2]}/?jeton=${m[3]}` : null;
}

// ---------------- ses kuyruğu: Paşam'ın cümleleri sırayla çalar ----------------
type SesOge = { uri: string; metinler?: string[]; sure?: number };
class SesKuyrugu {
  // İki oynatıcı: biri çalarken öbürü sıradaki parçayı önceden yükler; bitince anında geçer (kesintisiz).
  // iOS "bitti"yi ses hoparlöre/kulaklığa tam ulaşmadan bildirir (Bluetooth'ta daha erken). Bu yüzden biten
  // oynatıcı durdurulmaz ve hemen üzerine yeni parça yüklenmez: kuyruğu kendi kendine boşaltsın.
  private oyuncular: AudioPlayer[] = [];
  private icerik: (SesOge | null)[] = [null, null];
  private aktif = 0;
  private hazir = false;          // aktif olmayan oynatıcıda sıradaki parça yüklü mü
  private kuyruk: SesOge[] = [];
  private caliyor = false;
  private gecis = 0;              // son parça geçişinin zamanı
  private yedek?: ReturnType<typeof setTimeout>;
  private yukZaman?: ReturnType<typeof setTimeout>;
  basladi: (metinler: string[] | undefined) => void = () => {};   // bir parça çalmaya başladı
  constructor(private degisti: (c: boolean) => void) {}
  get aktifMi() { return this.caliyor || this.okunan > 0 || this.akisCaliyor; }

  // ---- akışlı ses (servis canli_akisli_ses): PCM parçaları yerel oynatıcıya gider, ilk parça gelir gelmez çalar ----
  private akisCaliyor = false;
  private akisSon = 0;
  private akisYokla?: ReturnType<typeof setInterval>;
  akisEkle(o: any) {
    if (!akisModul || typeof o.veri !== 'string') return;
    akisModul.ekle(o.veri, Number(o.nesil) || 0, Number(o.sr) || 24000, !!o.son,
      Array.isArray(o.metinler) ? o.metinler.map(String) : null);
    this.akisSon = Date.now();
    if (!this.akisCaliyor) { this.akisCaliyor = true; if (!this.caliyor && this.okunan === 0) this.degisti(true); }
    if (!this.akisYokla) this.akisYokla = setInterval(() => { this.akisDurum(); }, 120);
  }
  private async akisDurum() {
    try {
      const d = await akisModul!.durum();
      for (const m of d.basladi ?? []) this.basladi(m);   // cümlenin sesi çıkmaya başladı: yazısı açılsın
      // yeni yollanan parça yerel kuyruğa daha girmemiş olabilir: son parçadan hemen sonra "bitti" sayma
      if (!d.caliyor && this.akisCaliyor && Date.now() - this.akisSon > 400) {
        this.akisDurdur();
        if (!this.caliyor && this.okunan === 0) this.degisti(false);
      }
    } catch {}
  }
  private akisDurdur() {
    clearInterval(this.akisYokla); this.akisYokla = undefined;
    this.akisCaliyor = false;
  }
  private hazirla() {
    if (this.oyuncular.length) return;
    for (let i = 0; i < 2; i++) {
      const o = createAudioPlayer(null);
      o.addListener('playbackStatusUpdate', (st) => {
        if (!st.didJustFinish || i !== this.aktif || !this.caliyor) return;
        if (Date.now() - this.gecis < 300) return;    // önceki parçadan kalma geç "bitti" olayı
        this.sonraki();
      });
      this.oyuncular.push(o);
    }
  }
  ekle(base64: string, bicim = 'mp3', metinler?: string[], sure?: number) {
    const f = new File(Paths.cache, `pasam-${yeniId()}.${bicim === 'wav' ? 'wav' : 'mp3'}`);
    f.write(base64, { encoding: 'base64' });
    this.kuyruk.push({ uri: f.uri, metinler, sure: Number(sure) || undefined });
    this.hazirla();
    if (!this.caliyor) this.sonraki();
    else this.onYukle(0);
  }
  // sıradaki parçayı boştaki oynatıcıya yükle; o oynatıcı az önce bittiyse kuyruğunun boşalmasını bekle
  private onYukle(gecikme: number) {
    if (this.hazir || !this.kuyruk.length || this.yukZaman) return;
    const yukle = () => {
      this.yukZaman = undefined;
      if (this.hazir || !this.caliyor || !this.kuyruk.length) return;
      const i = 1 - this.aktif;
      const o = this.kuyruk.shift()!;
      this.oyuncular[i].replace({ uri: o.uri });
      this.icerik[i] = o;
      this.hazir = true;
    };
    const gecen = Date.now() - this.gecis;
    if (gecikme > 0 && gecen < gecikme) this.yukZaman = setTimeout(yukle, gecikme - gecen);
    else yukle();
  }
  private sonraki() {
    clearTimeout(this.yedek);
    let i: number;
    if (this.hazir) {
      i = 1 - this.aktif; this.hazir = false;      // biteni durdurma: son hecesi hâlâ çıkıyor olabilir
    } else {
      clearTimeout(this.yukZaman); this.yukZaman = undefined;
      const o = this.kuyruk.shift();
      if (!o) { this.caliyor = false; this.degisti(false); return; }
      i = 1 - this.aktif;     // az önce biten oynatıcıya dokunma, öbürünü kullan
      this.oyuncular[i].replace({ uri: o.uri });
      this.icerik[i] = o;
    }
    this.aktif = i;
    this.gecis = Date.now();
    this.oyuncular[i].play();
    if (!this.caliyor) { this.caliyor = true; this.degisti(true); }
    const oge = this.icerik[i];
    this.basladi(oge?.metinler);
    // "bitti" olayı hiç gelmezse kuyruk takılmasın
    if (oge?.sure) this.yedek = setTimeout(() => {
      if (this.caliyor && this.aktif === i && this.icerik[i] === oge) this.sonraki();
    }, (oge.sure + 2) * 1000);
    this.onYukle(450);
  }
  sustur() {
    clearTimeout(this.yedek); clearTimeout(this.yukZaman); this.yukZaman = undefined;
    this.kuyruk = []; this.hazir = false;
    this.oyuncular.forEach((o) => o.pause());
    this.caliyor = false;
    this.okunan = 0; Speech.stop();
    if (this.akisCaliyor || this.akisYokla) { akisModul?.sustur(); this.akisDurdur(); }
    this.degisti(false);
    this.susturuldu();
  }
  susturuldu: () => void = () => {};

  // ---- iPhone'un kendi Türkçe sesi: Mac metni yollar, telefon okur (dosya yok, kesinti yok) ----
  private okunan = 0;               // sırada bekleyen + okunan cümle sayısı
  private iphoneSesi: string | undefined;
  bittiBildir: () => void = () => {};
  async sesSec() {
    try {
      const sesler = (await Speech.getAvailableVoicesAsync()).filter((v) => v.language?.startsWith('tr'));
      // en kaliteli Türkçe ses (gelişmiş/premium indirilmişse o)
      const puan = (v: Speech.Voice) => (v.quality === Speech.VoiceQuality.Enhanced ? 2 : 0) + (/premium/i.test(v.identifier) ? 3 : 0);
      this.iphoneSesi = sesler.sort((a, b) => puan(b) - puan(a))[0]?.identifier;
    } catch {}
  }
  konus(metin: string) {
    this.okunan++;
    if (this.okunan === 1) this.degisti(true);
    const bitti = () => {
      this.okunan = Math.max(0, this.okunan - 1);
      if (this.okunan === 0) { this.degisti(this.caliyor); this.bittiBildir(); }
    };
    Speech.speak(metin, { language: 'tr-TR', voice: this.iphoneSesi, rate: 0.53, pitch: 0.95,
      onDone: bitti, onError: bitti });
  }
}

// ---------------- daktilo: canlı gelen Paşam mesajı harf harf, hızlanarak yazılır ----------------
// Yalnız bu oturumda canlı gelen mesajlar kayıtlıdır (id → ekranda açılan harf sayısı); geçmişten
// gelenler kayıtta yok, tam görünür (eski mesajlar yeniden yazılmaz). Kayıt modül düzeyinde: liste
// satırı yeniden kurulsa da kaldığı yerden sürer. Metin sesle senkron değil, gelir gelmez yazılır.
const daktiloKonum = new Map<string, number>();
// basılı tutunca menü: düz metin kopyalar (sistem seçimi yazı rengini de taşıyor, Mail'de beyaz görünüyordu)
function metinMenusu(metin: string, alintila?: () => void) {
  const kopyala = () => { Clipboard.setStringAsync(metin).then(() => { Haptics.notificationAsync(Haptics.NotificationFeedbackType.Success); Toast.goster('Kopyalandı'); }).catch(() => {}); };
  Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Medium).catch(() => {});
  if (Platform.OS === 'ios') {
    ActionSheetIOS.showActionSheetWithOptions({ options: alintila ? ['Kopyala', 'Alıntıla', 'Vazgeç'] : ['Kopyala', 'Vazgeç'],
      cancelButtonIndex: alintila ? 2 : 1 }, i => { if (i === 0) kopyala(); else if (i === 1 && alintila) alintila(); });
  } else Alert.alert('', undefined, [{ text: 'Kopyala', onPress: kopyala }, ...(alintila ? [{ text: 'Alıntıla', onPress: alintila }] : []),
    { text: 'Vazgeç', style: 'cancel' as const }]);
}

function Daktilo({ id, metin: m, style, menu, alintila }: { id: string; metin?: string; style: any; menu?: boolean; alintila?: () => void }) {
  const metin = m ?? '';
  const canli = daktiloKonum.has(id);
  const [n, setN] = useState(() => (canli ? daktiloKonum.get(id)! : metin.length));
  const hedef = useRef(metin);
  hedef.current = metin;
  // Akışta metin çok sık büyür: zamanlayıcı her değişimde yeniden kurulursa hiç ilerlemeyebilir (metin
  // görünmezdi). Tek döngü: hedef ref'ten okunur; yalnız 'eksik' false olunca (yazı ekranda tam) temizlenir.
  // Döngü kendini durdurmaz: eskiden t >= L olunca clearInterval ediyordu; son setN ile yeni gelen metin
  // aynı render'a düşünce 'eksik' true kalıyor, effect yeniden çalışmıyor ve yazı yarıda takılıyordu.
  const eksik = canli && n < metin.length;
  useEffect(() => {
    if (!eksik) return;
    let k = Math.min(daktiloKonum.get(id) ?? 0, hedef.current.length);
    let hiz = Math.max(70, (hedef.current.length - k) / 1.2);   // harf/sn; uzun metin ~1 sn'de biter
    let son = Date.now();
    const z = setInterval(() => {
      const simdi = Date.now();
      const L = hedef.current.length;
      hiz = Math.max(hiz * 1.06, (L - k) / 1.2);   // her adım hızlanır; yeni gelen metin de ~1 sn'de yetişir
      k = Math.min(L, k + (hiz * (simdi - son)) / 1000);
      son = simdi;
      const t = Math.floor(k);
      daktiloKonum.set(id, t); setN(t);
      if (t >= L) hiz = 70;   // yetişti: sonraki parça yine yumuşak yazılsın (aynı değer setN'i render etmez)
    }, 33);
    return () => clearInterval(z);
  }, [id, eksik]);
  return <Text style={style} onLongPress={() => metinMenusu(metin, alintila)}>{canli ? metin.slice(0, n) : metin}</Text>;
}

// Balonu sağa kaydırınca (WhatsApp gibi) alıntıyla cevap verilir; kısa süreli vurgu alıntıdan gelinen mesajı gösterir
const KAYDIR_ESIK = 38;
function KaydirCevap({ onCevap, vurgu, children }: { onCevap: () => void; vurgu: boolean; children: React.ReactNode }) {
  const x = useRef(new Animated.Value(0)).current;
  const parlak = useRef(new Animated.Value(0)).current;
  const cb = useRef(onCevap);
  cb.current = onCevap;
  const esik = useRef(false);
  const pan = useRef(PanResponder.create({
    onMoveShouldSetPanResponder: (_, g) => g.dx > 12 && g.dx > Math.abs(g.dy) * 2,
    onPanResponderTerminationRequest: () => false,
    onPanResponderMove: (_, g) => {
      const d = Math.max(0, Math.min(g.dx, 140)) * 0.5;
      x.setValue(d);
      const asti = d >= KAYDIR_ESIK;
      if (asti !== esik.current) { esik.current = asti; if (asti) Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Light).catch(() => {}); }
    },
    onPanResponderRelease: () => {
      const git = esik.current;
      esik.current = false;
      Animated.spring(x, { toValue: 0, useNativeDriver: true, bounciness: 0, speed: 20 }).start();
      if (git) cb.current();
    },
    onPanResponderTerminate: () => { esik.current = false; Animated.spring(x, { toValue: 0, useNativeDriver: true }).start(); },
  })).current;
  useEffect(() => {
    if (!vurgu) return;
    parlak.setValue(1);
    Animated.timing(parlak, { toValue: 0, duration: 1500, delay: 500, useNativeDriver: false }).start();
  }, [vurgu, parlak]);
  return (
    <Animated.View style={{ borderRadius: 18, backgroundColor: parlak.interpolate({ inputRange: [0, 1], outputRange: ['rgba(243,99,24,0)', 'rgba(243,99,24,0.2)'] }) }}>
      <Animated.View style={[s.kaydirIkon, { opacity: x.interpolate({ inputRange: [0, KAYDIR_ESIK], outputRange: [0, 1], extrapolate: 'clamp' }),
        transform: [{ scale: x.interpolate({ inputRange: [0, KAYDIR_ESIK], outputRange: [0.5, 1], extrapolate: 'clamp' }) }] }]} pointerEvents="none">
        <Ikon ad="geri" boyut={16} renk={T.vurguMetin} />
      </Animated.View>
      <Animated.View style={{ transform: [{ translateX: x }] }} {...pan.panHandlers}>{children}</Animated.View>
    </Animated.View>
  );
}

// balonun üstündeki alıntı kutucuğu: kim, kısa metin; dokununca alıntılanan mesaja gider
function AlintiKutu({ a, git, sag }: { a: Alinti; git?: () => void; sag?: boolean }) {
  return (
    <Pressable onPress={git} disabled={!git} accessibilityLabel="Alıntılanan mesaja git"
      style={({ pressed }) => [s.alintiKutu, sag && { alignSelf: 'flex-end' }, pressed && { opacity: 0.6 }]}>
      <View style={[s.alintiCizgi, { backgroundColor: a.kimden === 'ben' ? T.kullaniciBalon : T.bilgi }]} />
      <View style={{ flexShrink: 1, paddingVertical: 6, paddingRight: 10, paddingLeft: 8 }}>
        <Text style={[s.alintiKim, { color: a.kimden === 'ben' ? T.vurguMetin : T.bilgi }]}>{a.kimden === 'ben' ? 'Sen' : 'Paşam'}</Text>
        <Text style={s.alintiMetin} numberOfLines={2}>{a.metin}</Text>
      </View>
    </Pressable>
  );
}

// ---------------- ajan şeridi: yanıp sönen yeşil ışık ----------------
function YanipSonen({ renk = T.basariAcik }: { renk?: string }) {
  const p = useRef(new Animated.Value(0)).current;
  useEffect(() => {
    const a = Animated.loop(Animated.sequence([
      Animated.timing(p, { toValue: 1, duration: 700, useNativeDriver: true }),
      Animated.timing(p, { toValue: 0, duration: 700, useNativeDriver: true }),
    ]));
    a.start();
    return () => a.stop();
  }, [p]);
  return <Animated.View style={[s.ajanIsik, { backgroundColor: renk, opacity: p.interpolate({ inputRange: [0, 1], outputRange: [0.25, 1] }) }]} />;
}

// "5 dk önce" gibi
function onceYazi(sn?: number | null) {
  if (!sn) return '';
  const f = Math.max(0, Date.now() / 1000 - sn);
  if (f < 60) return 'az önce';
  if (f < 3600) return `${Math.floor(f / 60)} dk önce`;
  if (f < 86400) return `${Math.floor(f / 3600)} sa önce`;
  return new Date(sn * 1000).toLocaleString('tr-TR', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' });
}
function sureYazi(bas?: number, bit?: number | null) {
  if (!bas) return '';
  const d = Math.max(0, Math.round(((bit ?? Date.now() / 1000) - bas) / 60));
  return d < 60 ? `${d} dk` : `${Math.floor(d / 60)} sa ${d % 60} dk`;
}
// ajan şu an ne yapıyor: son olaydan
function simdiYazi(olaylar: AjanOlay[]) {
  const o = olaylar[olaylar.length - 1];
  if (!o) return 'Başlıyor…';
  if (o.tur === 'arac') return o.metin;
  if (o.tur === 'o') return 'Yazıyor…';
  if (o.tur === 'sonuc') return 'Sonuca bakıyor…';
  if (o.tur === 'ben') return 'Görevi okuyor…';
  return o.metin;
}

// Sohbetin altındaki ince durum satırı: servisin 'faz' yayınını (Dinliyor, Düşünüyor, Dosya okuyor…) gösterir
function DurumSatiri({ faz, metin }: { faz: string; metin: string }) {
  const p = useRef(new Animated.Value(0)).current;
  useEffect(() => {
    const a = Animated.loop(Animated.sequence([
      Animated.timing(p, { toValue: 1, duration: 600, useNativeDriver: true }),
      Animated.timing(p, { toValue: 0, duration: 600, useNativeDriver: true }),
    ]));
    a.start();
    return () => a.stop();
  }, [p]);
  const renk = FAZ_RENGI[faz] ?? '#D97706';
  return (
    <View style={s.fazSatir} accessibilityLabel={`Paşam: ${metin}`}>
      <Animated.View style={[s.fazNokta, { backgroundColor: renk, shadowColor: renk,
        opacity: p.interpolate({ inputRange: [0, 1], outputRange: [0.35, 1] }),
        transform: [{ scale: p.interpolate({ inputRange: [0, 1], outputRange: [0.8, 1.15] }) }] }]} />
      <Text style={s.fazYazi} numberOfLines={1}>{metin}</Text>
    </View>
  );
}
const FAZ_RENGI: Record<string, string> = {
  dinliyor: '#0891B2', yaziya_ceviriyor: '#D97706', dusunuyor: '#D97706', arac: T.mor, yaziyor: T.basariAcik, konusuyor: T.vurgu,
};

// Yığına itilmiş tam sayfa hissi: sağdan kayarak gelir, sol kenardan kaydırarak (iOS geri hareketi) ya da geri
// düğmesiyle kayarak kapanır. Altındaki sohbet bağlı kalır (durumu kaybolmaz). ustte: true ise geri hareketi
// sayfayı kapatmaz, yalnız `geri` çağrılır (ör. ajan ayrıntısından listeye).
function KenarSayfa({ geri, kapatmaz, children }: { geri: () => void; kapatmaz: boolean; children: (kapat: () => void) => React.ReactNode }) {
  const { width } = useWindowDimensions();
  const x = useRef(new Animated.Value(width)).current;
  const son = useRef({ geri, kapatmaz, width });
  son.current = { geri, kapatmaz, width };
  useEffect(() => {
    Animated.timing(x, { toValue: 0, duration: 260, easing: Easing.out(Easing.cubic), useNativeDriver: true }).start();
  }, [x]);
  const kapat = useCallback(() => {
    Keyboard.dismiss();
    Animated.timing(x, { toValue: son.current.width, duration: 220, easing: Easing.in(Easing.cubic), useNativeDriver: true })
      .start(({ finished }) => { if (finished) son.current.geri(); });
  }, [x]);
  const geriGel = () => Animated.timing(x, { toValue: 0, duration: 180, useNativeDriver: true }).start();
  const pan = useRef(PanResponder.create({
    onStartShouldSetPanResponder: () => true,
    onMoveShouldSetPanResponder: () => true,
    onPanResponderMove: (_, g) => x.setValue(Math.max(0, g.dx)),
    onPanResponderRelease: (_, g) => {
      if (g.dx > son.current.width * 0.3 || g.vx > 0.6) {
        if (son.current.kapatmaz) { geriGel(); son.current.geri(); } else kapat();
      } else geriGel();
    },
    onPanResponderTerminate: geriGel,
  })).current;
  return (
    <Animated.View style={[StyleSheet.absoluteFill, { backgroundColor: T.zemin, transform: [{ translateX: x }] }]}>
      {children(kapat)}
      <View {...pan.panHandlers} style={{ position: 'absolute', left: 0, top: 0, bottom: 0, width: 22 }} />
    </Animated.View>
  );
}

function AjanSeridi({ adlar, ac }: { adlar: string[]; ac: () => void }) {
  const p = useRef(new Animated.Value(0)).current;
  useEffect(() => {
    const a = Animated.loop(Animated.sequence([
      Animated.timing(p, { toValue: 1, duration: 700, useNativeDriver: true }),
      Animated.timing(p, { toValue: 0, duration: 700, useNativeDriver: true }),
    ]));
    a.start();
    return () => a.stop();
  }, [p]);
  return (
    <Pressable style={({ pressed }) => [s.ajan, pressed && { opacity: 0.6 }]} onPress={ac} accessibilityLabel="Ajanları göster">
      <Animated.View style={[s.ajanIsik, { opacity: p.interpolate({ inputRange: [0, 1], outputRange: [0.25, 1] }) }]} />
      <Text style={s.ajanSayi}>{adlar.length} ajan çalışıyor</Text>
      <Text style={s.ajanAd} numberOfLines={1}>{adlar.join(', ')}</Text>
      <Text style={s.ajanOk}>›</Text>
    </Pressable>
  );
}

// ---------------- kurulum: bağlantı kodunu yapıştır ----------------
function Kurulum({ kaydet }: { kaydet: (adres: string) => void }) {
  const [kod, setKod] = useState('');
  const dene = (t: string) => {
    const a = adresCoz(t);
    if (!a) { Alert.alert('Geçersiz kod', "Mac'te kopyalanan bağlantı kodunu yapıştır (wss://…?jeton=…)."); return; }
    kaydet(a);
  };
  return (
    <View style={s.kurulum}>
      <Text style={s.baslikBuyuk}>Paşam</Text>
      <Text style={s.aciklama}>
        Mac'teki Paşam'a bağlanmak için bağlantı kodu gerekiyor. Telefonda Tailscale açık olmalı. En kolayı: Mac'teki Paşam kurulum penceresindeki karekodu iPhone kamerasıyla okut.
      </Text>
      <TextInput style={s.kodKutusu} value={kod} onChangeText={setKod} placeholder="wss://…?jeton=…"
        placeholderTextColor={T.metin3} selectionColor={T.vurgu} keyboardAppearance="light" autoCapitalize="none" autoCorrect={false} multiline />
      <Pressable style={s.dugme} onPress={async () => { const t = await Clipboard.getStringAsync(); setKod(t); dene(t); }}>
        <Text style={s.dugmeYazi}>Panodan yapıştır ve bağlan</Text>
      </Pressable>
      {kod.length > 0 && (
        <Pressable style={[s.dugme, s.dugmeIkincil]} onPress={() => dene(kod)}>
          <Text style={[s.dugmeYazi, { color: T.metin }]}>Bağlan</Text>
        </Pressable>
      )}
    </View>
  );
}

// ---------------- ana ekran ----------------
function Sohbet({ adres, cikis }: { adres: string; cikis: () => void }) {
  const [durum, setDurum] = useState('baglaniyor');
  const [mesajlar, setMesajlar] = useState<Mesaj[]>([]);
  const [ajanlar, setAjanlar] = useState<string[]>([]);
  // Android: Paşam/ajan çalışırken süren bildirim (iOS'taki Canlı Etkinlik'in karşılığı)
  useEffect(() => { canliGuncelle(durum, ajanlar); }, [durum, ajanlar]);
  // çok sorulu mesajda henüz gönderilmemiş seçimler: mesaj id → grup sırası → seçilen cevap
  const [secimler, setSecimler] = useState<Record<string, Record<number, string>>>({});
  const benimYanitlar = useRef(new Set<string>());   // bu telefonun gönderdiği seçenek cevapları (yankısı atlanır)
  // Paşam meşgulken gönderilen, serviste sırada bekleyen mesajlar (✕ ile sıradan çıkarılır)
  const [sira, setSira] = useState<{ id: string; metin: string; kaynak?: string; alinti?: Alinti }[]>([]);
  const [ekran, setEkran] = useState<Ekran>('sohbet');
  // açılışta ana menü (Not defteri / Paşam); notTek: not defteri menüden tek başına açık
  const [anaMenu, setAnaMenu] = useState(true);
  const [ayarAcik, setAyarAcik] = useState(false);
  const [notTek, setNotTek] = useState(false);
  // Mac Ekranı: menüden açılır; kareler / odak bilgisi isle() → ekranDinleyici ile doğrudan bileşene gider
  const [macTek, setMacTek] = useState(false);
  const ekranDinleyici = useRef<EkranDinleyici>(null);
  const [medyalar, setMedyalar] = useState<MedyaOge[] | null>(null);
  const [acikMedya, setAcikMedya] = useState<MedyaOge | null>(null);
  const [acikMedyaListesi, setAcikMedyaListesi] = useState<MedyaOge[] | undefined>(undefined);
  // galeri: açılan medya + yana kaydırınca geçilecek liste (sohbetteki / arşivdeki / not başlığındaki bütün medya)
  const medyaAc = (o: MedyaOge, liste?: MedyaOge[]) => { setAcikMedyaListesi(liste); setAcikMedya(o); };
  const gorunenMesajlar = useMemo(() => ekleriBirlestir(mesajlar), [mesajlar]);
  const sohbetMedyalari = useMemo(() => gorunenMesajlar.flatMap((x) => (x.tur === 'medya' && x.medya ? [x.medya] : x.ekler ?? [])), [gorunenMesajlar]);
  const sohbetMedyaAc = (o: MedyaOge) => medyaAc(o, sohbetMedyalari);
  const [ortam, setOrtam] = useState('');
  const [klavye, setKlavye] = useState(false);
  const seviye = useRef(0);
  const ortamZaman = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  const [silinecek, setSilinecek] = useState<string | null>(null);
  const [yazi, setYazi] = useState('');
  const [alinti, setAlinti] = useState<Alinti | null>(null);   // yazı alanının üstündeki alıntı şeridi
  const [vurguId, setVurguId] = useState<string | null>(null);   // alıntıdan gelinen mesaj kısa süre vurgulanır
  const girdiRef = useRef<any>(null);
  const [kayitta, setKayitta] = useState(false);
  // canlı ses adım 4: kayıt yerel modülle akar (parçalar servise gider, servis "ara_metin" ile canlı yazı yollar)
  const [araMetin, setAraMetin] = useState('');
  const [otoGonder, setOtoGonderD] = useState(otoGonderOku);
  const otoGonderRef = useRef(otoGonder);
  const setOtoGonder = (v: boolean) => {
    otoGonderRef.current = v; setOtoGonderD(v);
    try { SES_AYAR_DOSYASI.write(JSON.stringify({ otoGonder: v })); } catch {}
  };
  const servisAkisKayit = useRef(false);   // servis "servis_yetenek" ile akis_kayit:true dediyse parçalar yollanır
  // akis: süren akışlı kayıt (id, yollanan parça sayısı, bozuk: bir parça yollanamadı → bitişte m4a gider)
  const akisKayit = useRef<{ id: string; sira: number; bozuk: boolean } | null>(null);
  const akisYedek = useRef(new Map<string, string>());   // gid → m4a yolu (servis "eksik" derse bu gider)
  const [ekler, setEkler] = useState<Ek[]>([]);
  const [kota, setKota] = useState<{ haftalik: number; sifirlanma?: number } | null>(null);
  const [sessiz, setSessiz] = useState(false);   // sessiz kip: Paşam telefonda konuşmaz, yalnız yazar
  // CarPlay'e bağlanınca "günün özetini geçeyim mi?" sorusu (ayar serviste; null: servis henüz bildirmedi)
  const [carplayOzet, setCarplayOzet] = useState<boolean | null>(null);
  const [sesCaliyor, setSesCaliyor] = useState(false);
  // servis: Paşam gerçekten iş yapıyor mu (ses beklemesi hariç); alttaki durdur düğmesi yalnız bunda görünür
  const [islem, setIslem] = useState(false);
  const [faz, setFaz] = useState({ faz: 'bekliyor', metin: 'Hazır' });   // servisin anlık fazı (durum satırı)
  // sesi şu an Mac'te üretilen / telefonda çalan cümle (servis 'ses_uretim' + çalan parçanın metinleri):
  // mesaj düğmesi yalnız gerçekten o mesajın sesi üretiliyor/çalıyorsa durdur olur
  const [uretilenMetin, setUretilenMetin] = useState<string | null>(null);
  const [calanMetin, setCalanMetin] = useState<string | null>(null);
  // kullanıcı bu turun sesini mesajın düğmesinden durdurdu: yoldaki/gelecek ses parçaları çalınmaz
  const [sesKapali, setSesKapaliD] = useState(false);
  const sesKapaliRef = useRef(false);
  const setSesKapali = useCallback((v: boolean) => { sesKapaliRef.current = v; setSesKapaliD(v); }, []);
  // kafaya dokununca tepki sesi telefondan (hazır dosya) çalar; servise yalnız "dokundu" bilgisi gider
  const [dokunmaCaliyor, setDokunmaCaliyor] = useState(false);
  const dokunma = useRef<DokunmaSesi | null>(null);
  if (!dokunma.current) dokunma.current = new DokunmaSesi(setDokunmaCaliyor);
  useEffect(() => { dokunma.current?.hazirla(); return () => dokunma.current?.sustur(); }, []);
  const [okunanId, setOkunanIdD] = useState<string | null>(null);   // 'sesli oku' ile okunan mesaj
  const okunanRef = useRef<string | null>(null);
  const setOkunanId = useCallback((v: string | null | ((x: string | null) => string | null)) => {
    okunanRef.current = typeof v === 'function' ? v(okunanRef.current) : v;
    setOkunanIdD(okunanRef.current);
  }, []);
  const [notBasliklar, setNotBasliklar] = useState<NotBaslik[] | null>(null);
  const bildirimOku = useRef<{ metin: string; zaman: number } | null>(null);   // dokunulan bildirimin metni: bağlanınca okunur
  // ajanlar ekranı: liste + seçili ajanın canlı akışı
  const [ajanListesi, setAjanListesi] = useState<AjanOzet[] | null>(null);
  const [arsivdekiler, setArsivdekiler] = useState<AjanOzet[]>([]);
  const [arsivAcik, setArsivAcik] = useState(false);
  const [acikAjan, setAcikAjan] = useState<string | null>(null);
  const [ajanOlaylari, setAjanOlaylari] = useState<AjanOlay[]>([]);
  const [ajanAktif, setAjanAktif] = useState(false);
  const acikAjanRef = useRef<string | null>(null);
  const ajanOfset = useRef(0);
  // telefonda ses çalarken ağız oynasın (iPhone sesinde ses seviyesi bilinmiyor: hafif rastgele titreşim)
  useEffect(() => {
    if (!sesCaliyor) { seviye.current = 0; return; }
    const z = setInterval(() => { seviye.current = 0.25 + Math.random() * 0.6; }, 90);
    return () => { clearInterval(z); seviye.current = 0; };
  }, [sesCaliyor]);
  const ws = useRef<WebSocket | null>(null);
  // Yarı ölü bağlantıyı (onclose hiç gelmeyen) beklemeden hemen yenisini kur: Mac Ekranı sessizlik bekçisi kullanır
  const yenidenBaglan = useRef<() => void>(() => {});
  const [giden, setGidenD] = useState<Giden[]>(gidenYukle);
  const gidenRef = useRef<Giden[]>(giden);
  const setGiden = useCallback((f: (l: Giden[]) => Giden[]) => {
    const yeni = f(gidenRef.current);
    if (yeni === gidenRef.current) return;
    gidenRef.current = yeni; setGidenD(yeni);
    try {
      const kalici = yeni.filter((x) => x.tip === 'yaz' && x.durum !== 'iletildi');
      if (kalici.length) GIDEN_DOSYASI.write(JSON.stringify(kalici));
      else if (GIDEN_DOSYASI.exists) GIDEN_DOSYASI.delete();
    } catch {}
  }, []);
  const sonAlinan = useRef(Date.now());   // servisten en son bir şey gelen an (bağlantı canlı mı)
  const pingZamani = useRef(0);           // yanıtı beklenen ping (0: yok)
  const sonYenileme = useRef(0);
  // açık soketten kuyruktaki ('bekliyor') mesajları sırayla yolla
  const gidenYolla = useCallback(() => {
    const w = ws.current;
    if (!w || w.readyState !== WebSocket.OPEN) return;
    const l = gidenRef.current.filter((x) => x.durum === 'bekliyor');
    if (!l.length) return;
    const yollanan = new Set<string>();
    for (const x of l) {
      try { w.send(JSON.stringify({ ...x.govde, tip: x.tip, id: x.gid })); yollanan.add(x.gid); } catch {}
    }
    const simdi = Date.now();
    setGiden((k) => k.map((x) => (yollanan.has(x.gid) ? { ...x, durum: 'gonderiliyor', deneme: x.deneme + 1, sonDeneme: simdi } : x)));
  }, [setGiden]);
  // bağlantıyı yokla: cevap (herhangi bir mesaj) gelmezse yarı açık soket sayılır, yenisi kurulur
  const ping = useCallback(() => {
    const w = ws.current;
    if (!w || w.readyState !== WebSocket.OPEN || pingZamani.current) return;
    pingZamani.current = Date.now();
    try { w.send(JSON.stringify({ tip: 'ping', id: String(pingZamani.current) })); } catch {}
  }, []);
  const gidenSifirla = useCallback(() => {
    // soket değişiyor: onayı beklenenler yeni sokette yeniden yollanır (servis aynı kimliği iki kez işlemez)
    pingZamani.current = 0;
    setGiden((l) => (l.some((x) => x.durum === 'gonderiliyor')
      ? l.map((x) => (x.durum === 'gonderiliyor' ? { ...x, durum: 'bekliyor' } : x)) : l));
  }, [setGiden]);
  const liste = useRef<FlatList<Mesaj>>(null);
  // cevap tutucusu: son = gelen tam metin, goster = ekranda açılan uzunluk (senkronda ses çaldıkça ilerler)
  type Tutucu = { id: string | null; ofset: number; son: string; goster: number; olusma: number };
  const yeniTutucu = (): Tutucu => ({ id: null, ofset: 0, son: '', goster: 0, olusma: Date.now() });
  const cevap = useRef<Tutucu>(yeniTutucu());
  const bekleyenler = useRef<Tutucu[]>([]);   // önceki cevaplardan sesi henüz çalmamış yazısı olanlar
  const sesZaman = useRef(0);
  const ses = useRef(new SesKuyrugu(setSesCaliyor)).current;
  // servis seçenekleri metin biter bitmez (ses sürerken) yollar; senkron yazıda düğmeler yazının
  // tamamı ekranda açılınca görünsün (sesin bitmesi beklenmez)
  const bekleyenSecenek = useRef<SecenekGrup[] | null>(null);
  const secenekKontrol = useCallback(() => {
    const b = bekleyenSecenek.current;
    if (!b) return;
    const acik = [...bekleyenler.current, cevap.current].every((h) => !h.son.slice(Math.max(h.goster, h.ofset)).trim());
    if (acik) { bekleyenSecenek.current = null; setMesajlar((m) => gruplariYerlestir(m, b)); }
  }, []);
  const yaziAc = useCallback((h: Tutucu) => {
    const parca = h.son.slice(h.ofset, Math.max(h.goster, h.ofset)).trim();
    if (parca) {
      if (h.id === null) {
        const id = yeniId(); h.id = id;
        daktiloKonum.set(id, 0);   // canlı gelen mesaj: daktilo efektiyle yazılsın
        setMesajlar((m) => [...m, { id, tur: 'o', metin: parca, zaman: Date.now() }]);
      } else {
        const id = h.id;
        setMesajlar((m) => m.map((x) => (x.id === id ? { ...x, metin: parca } : x)));
      }
    }
    secenekKontrol();
  }, [secenekKontrol]);
  const hepsiniAc = useCallback(() => {
    for (const h of [...bekleyenler.current, cevap.current]) {
      if (h.goster < h.son.length) { h.goster = h.son.length; yaziAc(h); }
    }
    bekleyenler.current = [];
    secenekKontrol();
  }, [yaziAc, secenekKontrol]);
  useEffect(() => {
    ses.sesSec();
    // iPhone sesi bitince Mac'e haber ver: "bitti"yi ve bildirimi o zaman göndersin
    ses.bittiBildir = () => { if (ws.current?.readyState === WebSocket.OPEN) ws.current.send(JSON.stringify({ tip: 'konusma_bitti' })); };
    // bir cümlenin sesi çalmaya başlayınca o cümlenin yazısını aç
    ses.basladi = (metinler) => {
      setCalanMetin(metinler?.find((x) => !!x) ?? null);
      sesZaman.current = Date.now();
      for (const m of metinler ?? []) {
        if (!m) continue;
        const h = [...bekleyenler.current, cevap.current].find((x) => x.son.indexOf(m, x.goster) >= 0 || x.son.indexOf(m, x.ofset) >= 0);
        if (!h) continue;
        let i = h.son.indexOf(m, h.goster);
        if (i < 0) i = h.son.indexOf(m, h.ofset);
        const yeni = i + m.length;
        if (yeni > h.goster) { h.goster = yeni; yaziAc(h); }
      }
      bekleyenler.current = bekleyenler.current.filter((h) => h.goster < h.son.length);
    };
    ses.susturuldu = () => { setCalanMetin(null); hepsiniAc(); };
    videoDurumu.basladi = () => { ses.sustur(); dokunma.current?.sustur(); };
    // güvenlik ağı: ses gelmezse/çalmazsa yazı takılı kalmasın
    const z = setInterval(() => {
      if (ses.aktifMi) return;
      const simdi = Date.now();
      const takili = [...bekleyenler.current, cevap.current].some(
        (h) => h.goster < h.son.length && simdi - Math.max(sesZaman.current, h.olusma) > 7000);
      if (takili) hepsiniAc();
    }, 1000);
    return () => clearInterval(z);
  }, [ses, yaziAc, hepsiniAc]);
  const kaydedici = useAudioRecorder({ ...RecordingPresets.HIGH_QUALITY, isMeteringEnabled: true });
  const kayitAsama = useRef<'bos' | 'hazirlaniyor' | 'kayitta'>('bos');
  const [kayitSure, setKayitSure] = useState(0);
  const [alanBoy, setAlanBoy] = useState(500);
  const buyut = useRef(new Animated.Value(0)).current;   // 0: kafa üstte, 1: ortada büyük (dinliyor)

  const isle = useCallback((o: any) => {
    const c = cevap.current;
    switch (o.tip) {
      case 'durum': setDurum(o.durum); break;
      case 'faz': setFaz({ faz: String(o.faz ?? 'bekliyor'), metin: String(o.metin ?? '') }); break;
      case 'kota': setKota({ haftalik: o.haftalik, sifirlanma: o.sifirlanma }); break;
      case 'sessiz': setSessiz(!!o.acik); break;
      case 'servis_yetenek': servisAkisKayit.current = !!o.akis_kayit; break;
      case 'ara_metin':
        if (akisKayit.current && o.akis === akisKayit.current.id) setAraMetin(String(o.metin ?? ''));
        break;
      case 'carplay_ozet': setCarplayOzet(!!o.acik); break;
      case 'kullanici':
        // yeni tur başladı (ör. sıradaki mesaj): önceki cevabın telefonda hâlâ çalan sesi sussun
        if (ses.aktifMi) ses.sustur();
        setSesKapali(false);   // yeni turun sesi yeniden çalabilir
        hepsiniAc();   // bekleyen seçenekler de önceki cevaba yerleşir (cevaplanmamış soru düğmeleriyle kalır)
        bekleyenSecenek.current = null;
        {
          // telefondan giden mesaj: aynı kimlikli balon zaten varsa (onay önce geldi) yinelenmez
          const gid = typeof o.gid === 'string' && o.gid ? o.gid : null;
          const gidenKayit = gid ? gidenRef.current.find((y) => y.gid === gid) : undefined;
          const gidenEk = gidenKayit?.medya;
          const alinti = alintiOku(o.alinti) ?? alintiOku(gidenKayit?.govde.alinti);   // eski servis alıntıyı geri yollamaz
          setMesajlar((m) => (o.gizli ? m : gid && m.some((x) => x.id === gid)   // gizli: seçenek cevabı, balon yok
            ? m.map((x) => (x.id === gid ? { ...x, metin: o.metin ?? x.metin, alinti: x.alinti ?? alinti } : x))
            : [...m, { id: gid ?? yeniId(), tur: 'ben', metin: o.metin ?? '', zaman: Date.now(), ekler: gidenEk, alinti }]));
          if (gid) setGiden((l) => (l.some((x) => x.gid === gid) ? l.filter((x) => x.gid !== gid) : l));
        }
        cevap.current = yeniTutucu(); break;
      case 'alindi': {
        // servis mesajı aldı (ack)
        const gid = String(o.id ?? '');
        const x = gidenRef.current.find((y) => y.gid === gid);
        if (!x) break;
        if (o.sonuc === 'dolu' || o.sonuc === 'alinamadi') {
          setGiden((l) => l.map((y) => (y.gid === gid
            ? { ...y, durum: 'hata', neden: o.sonuc === 'dolu' ? 'sıra dolu' : 'Paşam şu an alamadı' } : y)));
        } else if (o.sonuc === 'basladi') {
          // tur hemen başladı: balon sohbete geçer ('kullanici' gelince yinelenmez)
          if (!x.govde.secenek_kimlik) setMesajlar((m) => (m.some((y) => y.id === gid) ? m : [...m, { id: gid, tur: 'ben', metin: x.metin, zaman: x.olusma, ekler: x.medya, alinti: alintiOku(x.govde.alinti) }]));
          setGiden((l) => l.filter((y) => y.gid !== gid));
        } else if (x.tip === 'ses_akis_bitti' && o.sonuc === 'eksik') {
          // akış parçası kaybolmuş (bağlantı koptu / servis yeniden başladı): aynı kayıt m4a olarak eski yoldan gider
          const uri = akisYedek.current.get(gid);
          akisYedek.current.delete(gid);
          (async () => {
            try {
              if (!uri) throw new Error('yedek yok');
              const f = new File(uri);
              const veri = await f.base64();
              try { f.delete(); } catch {}
              setGiden((l) => l.map((y) => (y.gid === gid ? { ...y, tip: 'ses_kaydi', govde: { veri, bicim: 'm4a', kaynak: 'telefon', alinti: y.govde.alinti },
                durum: 'bekliyor', deneme: 0, bekleme: ONAY_SURESI + Math.min(40000, veri.length / 50) } : y)));
              gidenYolla();
            } catch {
              setGiden((l) => l.map((y) => (y.gid === gid ? { ...y, durum: 'hata', neden: 'ses kaydı eksik gitti' } : y)));
            }
          })();
        } else if (x.tip === 'ses_kaydi' || x.tip === 'ses_akis_bitti') {
          setGiden((l) => l.filter((y) => y.gid !== gid));   // yazıya çevrilince 'kullanici' / sıra balonu olarak gelir
          const uri = akisYedek.current.get(gid);
          if (uri) { akisYedek.current.delete(gid); try { new File(uri).delete(); } catch {} }
        } else {
          // sıraya girdi: 'sira' listesi gelince onun soluk balonu gösterir
          setGiden((l) => l.map((y) => (y.gid === gid ? { ...y, durum: 'iletildi', onay: Date.now() } : y)));
        }
        break;
      }
      case 'cevap': {
        const tam: string = o.metin ?? '';
        c.son = tam;
        // metin sesle senkron beklemez: gelir gelmez gösterilir (Daktilo harf harf yazar)
        c.goster = tam.length;
        yaziAc(c);
        break;
      }
      case 'bilgi':
        c.goster = c.son.length; yaziAc(c);
        if (o.metin) setMesajlar((m) => [...m, { id: yeniId(), tur: 'bilgi', metin: o.metin }]);
        c.id = null; c.ofset = c.goster = c.son.length; break;
      case 'bitti':
        // tur tamam: "ses üretiliyor" göstergesi (turuncu durdur + halka) takılı kalmasın
        setUretilenMetin(null);
        if (c.goster < c.son.length) bekleyenler.current.push(c);
        cevap.current = yeniTutucu(); break;
      case 'seviye': seviye.current = Number(o.deger) || 0; break;
      case 'ortam':
        setOrtam(o.metin ?? ''); clearTimeout(ortamZaman.current);
        ortamZaman.current = setTimeout(() => setOrtam(''), 5000); break;
      case 'medya':
        c.goster = c.son.length; yaziAc(c);
        if (o.oge) {
          setMesajlar((m) => [...m, { id: yeniId(), tur: 'medya', metin: o.oge.ad, medya: o.oge, zaman: Date.now() }]);
          setMedyalar((l) => (l ? [o.oge, ...l.filter((x) => x.id !== o.oge.id)] : l));
          Haptics.notificationAsync(Haptics.NotificationFeedbackType.Success);
        }
        c.id = null; c.ofset = c.goster = c.son.length; break;
      case 'medya_listesi': setMedyalar(o.liste ?? []); break;
      case 'baglanti':
        c.goster = c.son.length; yaziAc(c);
        if (o.oge) {
          setMesajlar((m) => [...m, { id: yeniId(), tur: 'baglanti', metin: o.oge.metin ?? '', baglanti: o.oge, zaman: Date.now() }]);
          Haptics.notificationAsync(Haptics.NotificationFeedbackType.Success);
        }
        c.id = null; c.ofset = c.goster = c.son.length; break;
      case 'ortam_yorum': setMesajlar((m) => [...m, { id: yeniId(), tur: 'o', metin: o.metin ?? '', zaman: Date.now() }]); break;
      case 'ozet': setMesajlar((m) => [...m, { id: yeniId(), tur: 'o', metin: `${o.baslik}: ${o.metin}`, zaman: Date.now() }]); break;
      case 'hata': setMesajlar((m) => [...m, { id: yeniId(), tur: 'hata', metin: o.metin ?? '' }]); break;
      case 'gecmis':
        setMesajlar((o.mesajlar ?? []).map((x: any) => ({ id: yeniId(), tur: x.tur, metin: x.metin, medya: x.medya, baglanti: x.baglanti,
          zaman: x.zaman ? x.zaman * 1000 : undefined, alinti: alintiOku(x.alinti),
          secenek: Array.isArray(x.secenekler) && x.secenekler.length ? x.secenekler : undefined })));
        setSecimler({});
        // başka sohbete geçildi: önceki sohbetin yarım cevabı yeni sohbete düşmesin
        bekleyenler.current = []; cevap.current = yeniTutucu();
        // arka planda sürüp öne alınan sohbet: akış, zaten listede olan kısmın sonrasından devam eder
        if (o.ofset) { cevap.current.ofset = cevap.current.goster = Number(o.ofset) || 0; }
        break;
      case 'ajanlar': setAjanlar(o.adlar ?? []); break;
      case 'secenekler': {
        // gruplar: her soru ayrı (yeni servis); yoksa tek grup. Boş liste eski uygulamalar içindir: burada düğmeler
        // mesajın altında kalır, yeni tur başlasa da cevaplanmamış soru kaybolmaz.
        const l: string[] = Array.isArray(o.secenekler) ? o.secenekler : [];
        const gr: SecenekGrup[] = Array.isArray(o.gruplar)
          ? o.gruplar.filter((g: any) => Array.isArray(g?.secenekler) && g.secenekler.length)
            .map((g: any) => ({ soru: String(g.soru ?? ''), secenekler: g.secenekler.map(String) }))
          : l.length ? [{ soru: '', secenekler: l }] : [];
        if (!gr.length) break;
        bekleyenSecenek.current = gr; secenekKontrol();   // yazı hâlâ açılıyorsa (senkron) açılınca görünür
        break;
      }
      case 'secenek_cevap': {
        // başka cihazdan (Mac / öbür telefon) cevaplandı: düğmeler işaretlensin (bu telefonunki zaten işaretli)
        if (o.kimlik && benimYanitlar.current.has(String(o.kimlik))) break;
        const y: SecenekYanit[] = Array.isArray(o.yanitlar) ? o.yanitlar : [];
        if (y.length) setMesajlar((m) => secenekIsaretle(m, y));
        break;
      }
      case 'sira': {
        const l = Array.isArray(o.liste) ? o.liste : [];
        setSira(l.map((x: any) => ({ ...x, alinti: alintiOku(x?.alinti) })));
        const g = new Set(l.map((x: any) => x?.gid).filter(Boolean));
        if (g.size) setGiden((k) => (k.some((y) => g.has(y.gid)) ? k.filter((y) => !g.has(y.gid)) : k));
        break;
      }
      case 'islem': setIslem(!!o.acik); break;
      case 'ses_uretim': setUretilenMetin(typeof o.metin === 'string' && o.metin.trim() ? o.metin.trim() : null); break;
      case 'ses':
        if (sesKapaliRef.current) break;   // kullanıcı bu mesajın sesini durdurdu: yolda kalan parça çalmasın
        // yankı: kullanıcı konuşurken Paşam'ın sesi çalmasın (mikrofona karışıp mesajın sonuna ekleniyordu)
        if (kayitAsama.current === 'kayitta') { ses.bittiBildir(); break; }
        if (videoDurumu.engelli() && !okunanRef.current) { ses.bittiBildir(); break; }   // video izlenirken otomatik ses yok
        if (o.veri) ses.ekle(o.veri, o.bicim, o.metinler, o.sure);
        break;
      case 'ses_parca':   // akışlı ses (yalnız akis yeteneği bildiren sürümlere gelir)
        if (sesKapaliRef.current) break;
        if (kayitAsama.current === 'kayitta') { if (o.son) ses.bittiBildir(); break; }   // yankı: kayıt sürerken çalma
        if (videoDurumu.engelli() && !okunanRef.current) { if (o.son) ses.bittiBildir(); break; }
        ses.akisEkle(o);
        break;
      case 'konus':
        if (sesKapaliRef.current || kayitAsama.current === 'kayitta' || (videoDurumu.engelli() && !okunanRef.current)) { ses.bittiBildir(); break; }
        if (o.metin) ses.konus(o.metin);
        break;
      case 'okuma_bitti': setOkunanId((x) => (x === o.id ? null : x)); break;
      case 'notlar': setNotBasliklar(Array.isArray(o.basliklar) ? o.basliklar : []); break;
      case 'ajan_listesi': setAjanListesi(o.liste ?? []); setArsivdekiler(o.arsivdekiler ?? []); break;
      case 'ekran_kare': case 'ekran_bilgi': case 'ekran_odak': case 'ekran_durum': case 'ekran_hata': case 'ekran_nabiz': case 'ekran_alindi':
        ekranDinleyici.current?.(o); break;
      case 'ajan_olaylari':
        if (o.id !== acikAjanRef.current) break;
        if (o.ilk) setAjanOlaylari(o.olaylar ?? []);
        else if (o.olaylar?.length) setAjanOlaylari((l) => [...l, ...o.olaylar]);
        ajanOfset.current = o.ofset ?? ajanOfset.current;
        setAjanAktif(!!o.aktif);
        break;
    }
  }, [ses, yaziAc, hepsiniAc, secenekKontrol, setSesKapali, setGiden, gidenYolla]);

  // bağlantı + otomatik yeniden bağlanma
  useEffect(() => {
    let kapandi = false;
    let zamanlayici: ReturnType<typeof setTimeout> | undefined;
    const baglan = () => {
      setDurum('baglaniyor');
      const w = new WebSocket(adres);
      ws.current = w;
      w.onmessage = (e) => {
        if (ws.current === w) { sonAlinan.current = Date.now(); pingZamani.current = 0; }   // her gelen mesaj: bağlantı canlı
        try { isle(JSON.parse(String(e.data))); } catch {}
      };
      w.onopen = () => {
        sonAlinan.current = Date.now(); pingZamani.current = 0;
        w.send(JSON.stringify({ tip: 'uygulama_durumu', onde: AppState.currentState === 'active' }));
        w.send(JSON.stringify({ tip: 'yetenek', wav: true, iphone_sesi: true, akis: akisVar }));   // sesi iPhone'un kendisi okusun
        pushTokenAl().then((t) => { if (t && w.readyState === WebSocket.OPEN) w.send(JSON.stringify({ tip: 'push_kayit', token: t })); });
        w.send(JSON.stringify({ tip: 'notlar' }));
        gidenYolla();   // kopukken yazılan / onayı gelmeyen mesajlar
      };
      w.onclose = (e) => {
        if (kapandi) return;
        gidenSifirla();
        setDurum('kopuk'); setFaz({ faz: 'bekliyor', metin: 'Hazır' }); setOkunanId(null); setIslem(false); setUretilenMetin(null);
        if (e.code === 4401) { Alert.alert('Jeton hatalı', 'Bağlantı kodunu yeniden gir.'); cikis(); return; }
        zamanlayici = setTimeout(baglan, 3000);
      };
      w.onerror = () => {};
    };
    yenidenBaglan.current = () => {
      if (kapandi) return;
      const eski = ws.current;
      if (eski) { eski.onclose = null; eski.onmessage = null; eski.onopen = null; try { eski.close(); } catch {} }
      clearTimeout(zamanlayici);
      gidenSifirla();
      sonYenileme.current = Date.now();
      baglan();
    };
    baglan();
    return () => { kapandi = true; clearTimeout(zamanlayici); ws.current?.close(); };
  }, [adres, isle, cikis, gidenYolla, gidenSifirla]);

  // giden kuyruğu + bağlantı bekçisi: onay gelmeyeni yeniden yolla, ping'e cevap yoksa yeniden bağlan
  useEffect(() => {
    const z = setInterval(() => {
      const simdi = Date.now();
      let yenile = false;
      let yeniden = false;
      setGiden((l) => {
        let degisti = false;
        const yeni = l.flatMap((x): Giden[] => {
          if (x.durum === 'gonderiliyor' && simdi - x.sonDeneme > x.bekleme) {
            degisti = true;
            if (x.deneme >= AZAMI_DENEME) return [{ ...x, durum: 'hata' }];
            yenile = true; yeniden = true;
            return [{ ...x, durum: 'bekliyor' }];
          }
          if (x.durum === 'bekliyor' && simdi - x.olusma > KUYRUK_OMRU) { degisti = true; return [{ ...x, durum: 'hata' }]; }
          if (x.durum === 'iletildi' && simdi - (x.onay ?? 0) > 8000) { degisti = true; return []; }   // sıra balonu gelmiş olmalı
          return [x];
        });
        return degisti ? yeni : l;
      });
      if (pingZamani.current && simdi - pingZamani.current > PING_SURESI) { pingZamani.current = 0; yenile = true; }
      else if (AppState.currentState === 'active' && simdi - sonAlinan.current > 25000) ping();   // uzun sessizlik: yokla
      if (yenile && simdi - sonYenileme.current > 3000) yenidenBaglan.current();
      else if (yeniden) gidenYolla();
    }, 1000);
    return () => clearInterval(z);
  }, [setGiden, gidenYolla, ping]);

  useEffect(() => {
    // ön planda oturumu aktif tut: oynatıcı çalmasa da ses tuşları medya sesine bağlanır
    setAudioModeAsync(SES_AYARI).then(() => setIsAudioActiveAsync(true)).catch(() => {});
    rozetiSil();
    const d = AppState.addEventListener('change', (st) => {
      const onde = st === 'active';
      // ön plandan ayrılırken (inactive) hemen arka plan ses moduna geç: konuşma kesilmesin
      setAudioModeAsync(onde ? SES_AYARI : ARKA_PLAN_SES)
        .then(() => (onde ? setIsAudioActiveAsync(true) : undefined)).catch(() => {});
      if (onde) rozetiSil();
      if (st !== 'inactive' && ws.current?.readyState === WebSocket.OPEN) {
        ws.current.send(JSON.stringify({ tip: 'uygulama_durumu', onde }));
        // öne gelince sohbeti sunucudaki güncel hâliyle eşitle (servis yalnız tur sürmüyorsa yollar)
        if (onde) ws.current.send(JSON.stringify({ tip: 'tazele' }));
      }
      // arka plandan dönünce: soket yarı açık kalmış olabilir (iOS askıya aldı, ağ değişti) → hemen yokla
      if (onde) {
        const w = ws.current;
        if (!w || w.readyState === WebSocket.CLOSED || w.readyState === WebSocket.CLOSING) yenidenBaglan.current();
        else ping();
      }
    });
    const a = Keyboard.addListener('keyboardWillShow', () => setKlavye(true));
    const k = Keyboard.addListener('keyboardWillHide', () => setKlavye(false));
    return () => { a.remove(); k.remove(); d.remove(); };
  }, [ping]);

  const gonder = (m: object) => {
    if (ws.current?.readyState === WebSocket.OPEN) ws.current.send(JSON.stringify(m));
  };
  const mesgul = ['dinliyor', 'yaziya_ceviriyor', 'dusunuyor', 'konusuyor'].includes(durum) || sesCaliyor;

  const ekYukleniyor = ekler.some((e) => !e.oge && !e.hata);
  const hazirEkler = ekler.filter((e) => e.oge);
  const yaziGonder = () => {
    const t = yazi.trim();
    if ((!t && !hazirEkler.length) || ekYukleniyor) return;
    // meşgulken mesaj serviste sıraya girer: o an okunan cevabı kesme (yeni tur başlayınca 'kullanici' ile susar)
    if (!mesgul) ses.sustur();
    const ekIdleri = hazirEkler.map((e) => e.oge!.id);
    gidenEkle('yaz', { metin: t, ekler: ekIdleri, kaynak: 'telefon', ...(alinti ? { alinti } : {}) }, t || `📎 ${ekIdleri.length} dosya`, ONAY_SURESI,
      hazirEkler.map((e) => e.oge!));
    setYazi(''); setEkler([]); setAlinti(null);
  };
  // mesaj hemen sohbette (giden balonu) görünür; bağlantı varsa yollanır, yoksa kuyrukta bekler
  const gidenEkle = (tip: Giden['tip'], govde: Record<string, unknown>, metin: string, bekleme = ONAY_SURESI, medya?: MedyaOge[]) => {
    const x: Giden = { gid: gidenKimlik(), tip, govde, metin, durum: 'bekliyor', olusma: Date.now(), deneme: 0, sonDeneme: 0, bekleme,
      ...(medya?.length ? { medya } : {}) };
    setGiden((l) => [...l, x]);
    gidenYolla();
    if (Date.now() - sonAlinan.current > 15000) ping();   // uzun süredir ses yoksa bağlantıyı da yokla
    return x.gid;
  };
  const tekrarDene = (gid: string) => {
    Haptics.selectionAsync();
    setGiden((l) => l.map((y) => (y.gid === gid ? { ...y, durum: 'bekliyor', deneme: 0, olusma: Date.now(), neden: undefined } : y)));
    const w = ws.current;
    if (!w || w.readyState === WebSocket.CLOSED || w.readyState === WebSocket.CLOSING) yenidenBaglan.current();
    else { gidenYolla(); ping(); }
  };

  // ---- dosya ekleme: galeri / kamera / dosyalar → Mac'e yükle ----
  const yukle = async (uri: string, ad: string, tur: string) => {
    const anahtar = yeniId();
    setEkler((l) => [...l, { anahtar, uri, ad, tur, yuzde: 0 }]);
    const guncelle = (d: Partial<Ek>) => setEkler((l) => l.map((e) => (e.anahtar === anahtar ? { ...e, ...d } : e)));
    try {
      const url = medyaAdresi(adres, 'yukle').replace('/medya/yukle?', `/medya/yukle?ad=${encodeURIComponent(ad)}&`);
      const r = await new File(uri).upload(url, {
        httpMethod: 'POST', headers: { 'Content-Type': 'application/octet-stream' },
        onProgress: (p: any) => { if (p?.totalBytes) guncelle({ yuzde: p.bytesSent / p.totalBytes }); },
      } as any);
      if (r.status !== 200) throw new Error(`HTTP ${r.status}`);
      guncelle({ oge: JSON.parse(r.body).oge, yuzde: 1 });
    } catch (e: any) {
      guncelle({ hata: true });
      Alert.alert('Yüklenemedi', `${ad}: ${String(e?.message ?? e)}`);
    }
  };
  const ekSec = () => {
    Keyboard.dismiss();
    ActionSheetIOS.showActionSheetWithOptions(
      { options: ['Vazgeç', 'Fotoğraf / Video', 'Kamera', 'Dosya'], cancelButtonIndex: 0 },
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
              const ad = a.fileName || `${tur === 'video' ? 'video' : 'foto'}-${Date.now()}.${tur === 'video' ? 'mov' : 'jpg'}`;
              yukle(a.uri, ad, tur);
            }
          } else if (i === 3) {
            const r = await DocumentPicker.getDocumentAsync({ multiple: true, copyToCacheDirectory: true });
            if (r.canceled) return;
            for (const a of r.assets) yukle(a.uri, a.name, (a.mimeType ?? '').startsWith('image/') ? 'resim' : 'dosya');
          }
        } catch (e: any) { Alert.alert('Olmadı', String(e?.message ?? e)); }
      });
  };

  // bir kere bas: dinlemeye başla; bir daha bas: bitir ve gönder; ✕: vazgeç (gönderme)
  const kayitBasla = async () => {
    if (kayitAsama.current !== 'bos') return;
    kayitAsama.current = 'hazirlaniyor';
    dokunma.current?.sustur();
    try {
      const izin = await AudioModule.requestRecordingPermissionsAsync();
      if (!izin.granted) {
        kayitAsama.current = 'bos';
        Alert.alert('Mikrofon izni yok', "Ayarlar > Paşam'dan mikrofonu aç."); return;
      }
      Keyboard.dismiss();
      ses.sustur();
      await setAudioModeAsync({ playsInSilentMode: true, allowsRecording: true, shouldPlayInBackground: false });
      // önce akışlı kayıt (yerel modül): açılamazsa eski expo-audio m4a kaydı
      akisKayit.current = null;
      setAraMetin('');
      if (akisKayitVar) {
        try {
          if (await akisModul!.kayitBasla!(SESSIZ_ESIK)) {
            const acik = ws.current?.readyState === WebSocket.OPEN;
            akisKayit.current = { id: `k${yeniId()}`, sira: 0, bozuk: !(servisAkisKayit.current && acik) };
          }
        } catch { akisKayit.current = null; }
      }
      if (!akisKayit.current) {
        await kaydedici.prepareToRecordAsync();
        kaydedici.record();
      }
      kayitAsama.current = 'kayitta';
      setKayitta(true); setKayitSure(0);
      Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Medium);
    } catch (e: any) {
      kayitAsama.current = 'bos'; setKayitta(false);
      await setAudioModeAsync(SES_AYARI).catch(() => {});
      Alert.alert('Kayıt başlamadı', String(e?.message ?? e));
    }
  };
  // akışlı kayıt parçasını servise yolla; yollanamazsa akış bozuk sayılır (bitişte m4a dosyası gider)
  const akisParcaYolla = (parcalar: string[]) => {
    const a = akisKayit.current;
    if (!a || a.bozuk) return;
    const w = ws.current;
    for (const veri of parcalar) {
      if (!w || w.readyState !== WebSocket.OPEN) { a.bozuk = true; return; }
      try { w.send(JSON.stringify({ tip: 'ses_akis', akis: a.id, sira: a.sira, veri })); a.sira += 1; }
      catch { a.bozuk = true; return; }
    }
  };
  const kayitDurdur = async (gonderilsin: boolean) => {
    if (kayitAsama.current !== 'kayitta') return;
    kayitAsama.current = 'hazirlaniyor';
    setKayitta(false); seviye.current = 0;
    const a = akisKayit.current;
    if (a) {
      // akışlı kayıt: kalan parça + yedek m4a
      let uri = '';
      try { const b = await akisModul!.kayitBitir!(); uri = b.uri; if (gonderilsin) akisParcaYolla(b.parcalar); } catch { a.bozuk = true; }
      akisKayit.current = null;
      await setAudioModeAsync(SES_AYARI).catch(() => {});
      kayitAsama.current = 'bos';
      Haptics.impactAsync(gonderilsin ? Haptics.ImpactFeedbackStyle.Light : Haptics.ImpactFeedbackStyle.Rigid);
      if (!gonderilsin) {
        if (!a.bozuk && ws.current?.readyState === WebSocket.OPEN) ws.current.send(JSON.stringify({ tip: 'ses_akis_iptal', akis: a.id }));
        if (uri) try { new File(uri).delete(); } catch {}
        setAraMetin('');
        return;
      }
      if (!a.bozuk && a.sira > 0) {
        const gid = gidenEkle('ses_akis_bitti', { akis: a.id, adet: a.sira, kaynak: 'telefon', ...(alinti ? { alinti } : {}) }, '🎤 Sesli mesaj');
        setAlinti(null);
        if (uri) akisYedek.current.set(gid, uri);
        return;
      }
      // akış hiç olmadı ya da koptu: eski yol, bütün kayıt tek m4a
      if (!uri) return;
      try {
        const f = new File(uri);
        const veri = await f.base64();
        gidenEkle('ses_kaydi', { veri, bicim: 'm4a', kaynak: 'telefon', ...(alinti ? { alinti } : {}) }, '🎤 Sesli mesaj', ONAY_SURESI + Math.min(40000, veri.length / 50));
        setAlinti(null);
        try { f.delete(); } catch {}
      } catch {}
      return;
    }
    try { await kaydedici.stop(); } catch {}
    // kayıttan sonra ses hoparlörden (ahizeden değil) çalsın; sessiz anahtarına yine uysun
    await setAudioModeAsync(SES_AYARI).catch(() => {});
    kayitAsama.current = 'bos';
    Haptics.impactAsync(gonderilsin ? Haptics.ImpactFeedbackStyle.Light : Haptics.ImpactFeedbackStyle.Rigid);
    const uri = kaydedici.uri;
    if (!uri) return;
    const f = new File(uri);
    if (gonderilsin) {
      const veri = await f.base64();
      // büyük ses dosyası yavaş ağda geç yüklenir: onay süresi boyla uzar
      gidenEkle('ses_kaydi', { veri, bicim: 'm4a', kaynak: 'telefon', ...(alinti ? { alinti } : {}) }, '🎤 Sesli mesaj', ONAY_SURESI + Math.min(40000, veri.length / 50));
      setAlinti(null);
    }
    try { f.delete(); } catch {}
  };

  // Kilit ekranı / Denetim Merkezi kontrolü ("Paşam'a sor") uygulamayı com.ornek.pasam://dinle ile açar:
  // açılınca hemen dinlemeye başla
  const kayitBaslaRef = useRef(kayitBasla);
  kayitBaslaRef.current = kayitBasla;
  useEffect(() => {
    const ac = (url?: string | null) => {
      if (!url || !/:\/\/dinle\b/.test(url)) return;
      setAnaMenu(false); setNotTek(false); setMacTek(false);
      setEkran('sohbet');
      setTimeout(() => { if (AppState.currentState === 'active') kayitBaslaRef.current(); }, 700);
    };
    Linking.getInitialURL().then(ac).catch(() => {});
    const d = Linking.addEventListener('url', (ev) => ac(ev.url));
    return () => d.remove();
  }, []);

  // kayıt sürerken: ses seviyesi kafaya (ağız/gözler seninle oynar), süre sayacı
  // akışlı kayıtta: yerel modülü 100 ms'de bir yokla, parçaları servise yolla; susunca (ayar açıksa) kendiliğinden gönder
  const kayitDurdurRef = useRef(kayitDurdur);
  kayitDurdurRef.current = kayitDurdur;
  useEffect(() => {
    if (!kayitta) return;
    const bas = Date.now();
    let yokluyor = false;
    const z = setInterval(() => {
      setKayitSure(Math.floor((Date.now() - bas) / 1000));
      if (akisKayit.current) {
        if (yokluyor) return;
        yokluyor = true;
        akisModul!.kayitAl!().then((d) => {
          if (!akisKayit.current) return;
          seviye.current = d.seviye;
          akisParcaYolla(d.parcalar);
          if (d.bitsin && otoGonderRef.current) kayitDurdurRef.current(true);
        }).catch(() => {}).finally(() => { yokluyor = false; });
        return;
      }
      try {
        const db = kaydedici.getStatus().metering ?? -160;
        seviye.current = Math.max(0, Math.min(1, (db + 50) / 45));
      } catch {}
    }, 80);
    return () => clearInterval(z);
  }, [kayitta, kaydedici]);

  // dinlerken kafa ortaya gelip büyür; bitince yerine döner
  useEffect(() => {
    Animated.spring(buyut, { toValue: kayitta ? 1 : 0, useNativeDriver: true, friction: 7, tension: 60 }).start();
  }, [kayitta, buyut]);

  // Bildirime dokunup açınca: bildirimin metnini mevcut 'sesli oku' yoluyla oku. Metin sohbetteki bir Paşam
  // mesajına aitse o mesaj (tamamı) okunur ve yanındaki düğme ⏹ olur. Bağlantı/Paşam hazır olana kadar bekler.
  const [bildirimSayac, setBildirimSayac] = useState(0);
  useEffect(() => bildirimDokunusu((metin) => {
    bildirimOku.current = { metin, zaman: Date.now() };
    setAnaMenu(false); setNotTek(false); setMacTek(false);
    setEkran('sohbet');
    setBildirimSayac((x) => x + 1);
  }), []);
  useEffect(() => {
    const b = bildirimOku.current;
    if (!b) return;
    if (Date.now() - b.zaman > 90000) { bildirimOku.current = null; return; }
    if (ws.current?.readyState !== WebSocket.OPEN || !['bekliyor', 'konusuyor'].includes(durum)) return;
    bildirimOku.current = null;
    if (videoDurumu.engelli()) return;   // video izlenirken bildirim otomatik okunmaz (birikmez de)
    const bas = b.metin.slice(0, 60);
    const m = [...mesajlar].reverse().find((x) => (x.tur === 'o' || x.tur === 'medya' || x.tur === 'baglanti') && x.metin
      && (x.metin.startsWith(bas) || b.metin.startsWith(x.metin.slice(0, 60))));
    ses.sustur();
    const id = m?.id ?? `bildirim-${Date.now()}`;
    setOkunanId(id);
    gonder({ tip: 'sesli_oku', metin: m && m.tur === 'o' ? m.metin : b.metin, id });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [durum, mesajlar, bildirimSayac]);

  // ajanlar listesi açıkken 5 sn'de bir, bir ajan açıkken (çalışıyorsa) 2 sn'de bir tazele
  useEffect(() => {
    if (ekran !== 'ajanlar') return;
    gonder({ tip: 'ajan_listesi' });
    const z = setInterval(() => gonder({ tip: 'ajan_listesi' }), 5000);
    return () => clearInterval(z);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [ekran]);
  useEffect(() => {
    if (ekran !== 'ajan' || !acikAjan || !ajanAktif) return;
    const z = setInterval(() => {
      if (ajanOfset.current > 0) gonder({ tip: 'ajan_izle', id: acikAjan, ofset: ajanOfset.current });
    }, 2000);
    return () => clearInterval(z);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [ekran, acikAjan, ajanAktif]);
  const ajanAc = (id: string) => {
    acikAjanRef.current = id; ajanOfset.current = 0;
    setAcikAjan(id); setAjanOlaylari([]); setAjanAktif(false);
    gonder({ tip: 'ajan_izle', id, ofset: 0 });
    setEkran('ajan');
  };
  const ajanlariAc = () => { Keyboard.dismiss(); setEkran('ajanlar'); };

  // alttaki durdur: yalnız işi (cevap üretimi / araç) durdurur; ses bundan bağımsız, onu mesajın düğmesi keser
  const iptal = () => { Haptics.selectionAsync().catch(() => {}); gonder({ tip: 'iptal', sadece_islem: true }); };
  // Paşam cevabı sesli okurken son cevabın hoparlörü durdur düğmesi olur (yalnız sesi keser, işi iptal etmez)
  // cümle metninden mesajı bul (en yeniden geriye): ses kuyruğu önceki mesajı çalıyorsa düğme o mesajda olur
  const metindenId = (m: string | null) => {
    if (!m) return null;
    const bas = m.slice(0, 50);
    return [...mesajlar].reverse().find((x) => x.tur === 'o' && !!x.metin && x.metin.includes(bas))?.id ?? null;
  };
  const canliId = sesCaliyor && !okunanId
    ? metindenId(calanMetin) ?? [...mesajlar].reverse().find((x) => x.tur === 'o')?.id ?? null : null;
  // sesi hazırlanıyor/bekleniyor (henüz çalmıyor): düğme durdur + küçük yükleniyor halkası
  const bekleyenId = okunanId && !sesCaliyor ? okunanId
    : (() => {
      if (sesKapali) return null;
      // telefonda ses yok ama servis konuşuyor (ör. ses Mac'te çalıyor): son cevabın düğmesi durdur olsun,
      // basınca servis üretimi ve Mac'te çalan sesi keser (Mac uygulamasındaki okuyor() ile aynı)
      if (!uretilenMetin) {
        if (durum !== 'konusuyor' || canliId) return null;
        return [...mesajlar].reverse().find((x) => x.tur === 'o')?.id ?? null;
      }
      if (sessiz) return null;
      const id = metindenId(uretilenMetin);
      return id && id !== canliId ? id : null;
    })();
  const sesliOku = (item: Mesaj) => {
    Haptics.selectionAsync().catch(() => {});
    ses.sustur();
    videoDurumu.duraklat();   // bilerek basıldı: izlenen video duraklar, mesaj okunur
    // ses Mac'te üretilirken de (henüz gelmemiş) durdur: servis üretimi keser, yoldaki parça da çalmaz
    if (canliId === item.id || bekleyenId === item.id || okunanId === item.id) {
      setSesKapali(true); setOkunanId(null); gonder({ tip: 'sesli_oku_dur' }); return;
    }
    setSesKapali(false);
    setOkunanId(item.id);
    gonder({ tip: 'sesli_oku', metin: item.metin, id: item.id });
  };

  // ---- seçenekli sorular (Claude Code masaüstündeki gibi): her soru ayrı grup; tek soruda dokununca gider,
  // çok soruda her grup için seçilir, hepsi seçilince cevaplar soru → cevap biçiminde tek mesajla birlikte gider
  // son kullanıcı mesajından sonraki (aynı tur) tüm cevaplanmamış seçenek grupları: tek mesajda birlikte cevaplanır
  const turAcik = (): { id: string; gi: number }[] => {
    const sonBen = mesajlar.map((x) => x.tur).lastIndexOf('ben');
    const l: { id: string; gi: number }[] = [];
    mesajlar.forEach((x, i) => { if (i > sonBen) (x.secenek ?? []).forEach((g, gi) => { if (!g.cevap) l.push({ id: x.id, gi }); }); });
    return l;
  };
  const secenekGonder = (yanitlar: { id: string; gi: number; cevap: string }[]) => {
    if (!yanitlar.length) return;
    const sonBen = mesajlar.map((x) => x.tur).lastIndexOf('ben');
    const bul = (id: string) => mesajlar.find((x) => x.id === id);
    const soruOf = (y: { id: string; gi: number }) => bul(y.id)?.secenek?.[y.gi]?.soru ?? '';
    const tekGrup = yanitlar.length === 1 && (bul(yanitlar[0].id)?.secenek?.length ?? 0) === 1
      && mesajlar.findIndex((x) => x.id === yanitlar[0].id) > sonBen;   // en son cevap (araya kullanıcı mesajı girmedi)
    const kisa = (t: string) => (t.length > 90 ? `${t.slice(0, 88)}…` : t);
    const metin = tekGrup
      ? yanitlar[0].cevap
      : (yanitlar.length > 1 ? 'Sorularına cevaplarım:\n' : '') + yanitlar.map((y) => {
        const soru = soruOf(y);
        return `${yanitlar.length > 1 ? '• ' : ''}${soru ? `"${kisa(soru)}" → ` : ''}${y.cevap}`;
      }).join('\n');
    const kimlik = yeniId();
    benimYanitlar.current.add(kimlik);
    const basOf = (id: string) => (bul(id)?.metin ?? '').slice(0, 80);
    const govde = yanitlar.map((y) => ({ soru: soruOf(y), cevap: y.cevap, mesaj: basOf(y.id) }));
    Haptics.selectionAsync();
    ses.sustur();
    setMesajlar((m) => m.map((x) => (yanitlar.some((y) => y.id === x.id)
      ? { ...x, secenek: x.secenek?.map((g, k) => { const y = yanitlar.find((z) => z.id === x.id && z.gi === k); return y ? { ...g, cevap: y.cevap } : g; }) } : x)));
    setSecimler((l) => { const k = { ...l }; yanitlar.forEach((y) => { delete k[y.id]; }); return k; });
    // giden kuyruğundan: bağlantı o an kopuksa da onay gelene kadar yeniden yollanır
    gidenEkle('yaz', { metin, kaynak: 'telefon', secenek_kimlik: kimlik, secenek_yanit: govde }, metin);
  };
  const secenekSec = (item: Mesaj, gi: number, cevap: string) => {
    const acik = turAcik();
    if (acik.length <= 1) { secenekGonder([{ id: item.id, gi, cevap }]); return; }
    Haptics.selectionAsync();
    const sec = { ...secimler, [item.id]: { ...(secimler[item.id] ?? {}), [gi]: cevap } };
    if (acik.every((a) => sec[a.id]?.[a.gi] !== undefined)) { secenekGonder(acik.map((a) => ({ ...a, cevap: sec[a.id][a.gi] }))); return; }
    setSecimler(sec);
  };
  const secenekGruplari = (item: Mesaj) => {
    const gruplar = item.secenek ?? [];
    if (!gruplar.length) return null;
    // yeni bir seçenekli mesaj geldiyse bu mesajdaki CEVAPLANMAMIŞ gruplar gizlenir (cevaplılar ✓ kayıt olarak kalır)
    const sonBen = mesajlar.map((x) => x.tur).lastIndexOf('ben');
    const eski = mesajlar.findIndex((x) => x.id === item.id) < sonBen;
    const sonSecenekli = mesajlar.reduce((r, x, i) => (x.secenek?.length ? i : r), -1);
    const sonMu = mesajlar.findIndex((x) => x.id === item.id) === sonSecenekli;   // toplu gönder düğmesi yalnız bir yerde
    if (eski && !gruplar.some((g) => g.cevap)) return null;
    const sec = secimler[item.id] ?? {};
    const tum = turAcik();
    const coklu = gruplar.length > 1 || (!eski && tum.length > 1);
    const secilen = tum.filter((a) => secimler[a.id]?.[a.gi] !== undefined);
    return (
      <View style={s.secenekKutu}>
        {gruplar.map((g, gi) => (eski && !g.cevap) ? null : (
          <View key={gi} style={{ gap: 6 }}>
            {coklu && !!g.soru && (
              <Text style={[s.secenekSoru, g.cevap ? { color: T.metin3 } : null]} numberOfLines={2}>
                {g.cevap || sec[gi] !== undefined ? '✓ ' : `${gi + 1}. `}{g.soru}
              </Text>
            )}
            <View style={s.secenekSatir}>
              {g.secenekler.map((x) => {
                const cevapli = !!g.cevap, bu = g.cevap === x || (!cevapli && sec[gi] === x);
                return (
                  <Pressable key={x} disabled={cevapli} accessibilityLabel={x} accessibilityState={{ selected: bu, disabled: cevapli }}
                    style={({ pressed }) => [s.secenek, bu && s.secenekSecili, cevapli && !bu && s.secenekSonuk, pressed && { opacity: 0.6 }]}
                    onPress={() => secenekSec(item, gi, x)}>
                    <Text style={[s.secenekYazi, bu && { color: T.ustuneMetin }, cevapli && !bu && { color: T.metin3 }]}>{bu ? '✓ ' : ''}{x}</Text>
                  </Pressable>
                );
              })}
            </View>
          </View>
        ))}
        {!eski && sonMu && coklu && secilen.length > 0 && secilen.length < tum.length && (
          <Pressable style={({ pressed }) => [s.secenekGonder, pressed && { opacity: 0.6 }]} accessibilityLabel="Seçilenleri gönder"
            onPress={() => secenekGonder(secilen.map((a) => ({ ...a, cevap: secimler[a.id][a.gi] })))}>
            <Text style={s.secenekGonderYazi}>Seçilenleri gönder ({secilen.length}/{tum.length})</Text>
          </Pressable>
        )}
      </View>
    );
  };

  // alıntı: balon menüsünden / kaydırarak seçilir; şerit yazı alanının üstünde çıkar
  const alintiKur = (m: Mesaj) => {
    const a = alintiYap(m);
    if (!a) return;
    Haptics.selectionAsync().catch(() => {});
    setAlinti(a);
    setTimeout(() => girdiRef.current?.focus(), 50);
  };
  // alıntıdan gelinen mesaj: önce bu mesajdan önceki (yoksa tüm) listede metni eşleşeni bul, kaydır, vurgula
  const alintiyaGit = (a: Alinti, oncekiId?: string) => {
    const norm = (t: string) => t.replace(EK_ISARET, '').replace(/\s+/g, ' ').trim();
    const ara = norm(a.metin).slice(0, 120);
    const uyar = (x: Mesaj) => x.tur === a.kimden && norm(x.metin).startsWith(ara);
    const son = oncekiId ? gorunenMesajlar.findIndex((x) => x.id === oncekiId) : -1;
    let i = -1;
    for (let k = (son >= 0 ? son : gorunenMesajlar.length) - 1; k >= 0 && i < 0; k--) if (uyar(gorunenMesajlar[k])) i = k;
    for (let k = gorunenMesajlar.length - 1; k >= 0 && i < 0; k--) if (uyar(gorunenMesajlar[k])) i = k;
    if (i < 0) { Toast.goster('Mesaj artık listede yok'); return; }
    Haptics.selectionAsync().catch(() => {});
    Keyboard.dismiss();
    liste.current?.scrollToIndex({ index: gorunenMesajlar.length - 1 - i, viewPosition: 0.5, animated: true });
    const id = gorunenMesajlar[i].id;
    setVurguId(id);
    setTimeout(() => setVurguId((v) => (v === id ? null : v)), 2400);
  };
  const balon = ({ item }: { item: Mesaj }) => (item.tur === 'ben' || item.tur === 'o'
    ? <KaydirCevap onCevap={() => alintiKur(item)} vurgu={vurguId === item.id}>{balonIc({ item })}</KaydirCevap>
    : balonIc({ item }));
  const balonIc = ({ item }: { item: Mesaj }) => {
    const saat = saatYazi(item.zaman);
    if (item.tur === 'ben')
      return (
        <View style={s.benSatir}>
          {!!item.ekler?.length && (
            <View style={s.ekKutu}>
              {item.ekler.map((e) => <MedyaBalon key={e.id} oge={e} ws={adres} ac={sohbetMedyaAc} />)}
            </View>
          )}
          {!!item.alinti && <AlintiKutu a={item.alinti} git={() => alintiyaGit(item.alinti!, item.id)} sag />}
          {!!ekMetni(item) && <Text style={[s.balon, s.benBalon]} onLongPress={() => metinMenusu(item.metin, () => alintiKur(item))}>{ekMetni(item)}</Text>}
          <LinkKarti metin={item.metin} ws={adres} sag />
          {!!saat && <Text style={[s.saat, { textAlign: 'right' }]}>{saat}</Text>}
        </View>
      );
    if (item.tur === 'o')
      return (
        <View style={s.oSatir}>
          <View style={{ flexShrink: 1 }}>
            <Daktilo id={item.id} metin={item.metin} style={[s.balon, s.oBalon]} menu alintila={() => alintiKur(item)} />
            <LinkKarti metin={item.metin} ws={adres} />
            {secenekGruplari(item)}
            {!!saat && <Text style={s.saat}>{saat}</Text>}
          </View>
          <View>
          <Pressable onPress={() => sesliOku(item)} hitSlop={10} style={s.okuDugme}
            accessibilityLabel={okunanId === item.id || canliId === item.id || bekleyenId === item.id ? 'Okumayı durdur' : 'Sesli oku'}>
            {okunanId === item.id || canliId === item.id || bekleyenId === item.id
              ? <Ikon ad="durdur" boyut={bekleyenId === item.id ? 12 : 22} renk={IKON_TURUNCU} />
              : <Ikon ad="hoparlor" boyut={22} renk={IKON_TURUNCU} />}
            {bekleyenId === item.id && <ActivityIndicator size="small" color={IKON_TURUNCU} style={StyleSheet.absoluteFill} />}
          </Pressable>
          </View>
        </View>
      );
    if (item.tur === 'medya' && item.medya)
      return (
        <View style={item.medya.kimden === 'ben' ? s.benSatir : { alignItems: 'flex-start', paddingRight: 48 }}>
          <MedyaBalon oge={item.medya} ws={adres} ac={sohbetMedyaAc} />
          {!!saat && <Text style={s.saat}>{saat}</Text>}
        </View>
      );
    if (item.tur === 'baglanti' && item.baglanti) {
      const b = item.baglanti;
      return (
        <View style={{ alignItems: 'flex-start', paddingRight: 48 }}>
          <View style={s.waKart}>
            <View style={{ flexDirection: 'row', alignItems: 'center', gap: 6 }}><Ikon ad="sohbet" boyut={16} renk={T.whatsapp} /><Text style={s.waBaslik}>WhatsApp taslağı · {b.kisi || 'kişiyi sen seç'}</Text></View>
            {!!b.numara && <Text style={s.waNumara}>+{b.numara}</Text>}
            <Text style={s.waMetin} onLongPress={() => metinMenusu(b.metin)}>{b.metin}</Text>
            {!!b.not && <Text style={s.waNot}>{b.not}</Text>}
            <Pressable style={({ pressed }) => [s.waDugme, pressed && { opacity: 0.7 }]} accessibilityLabel="WhatsApp'ta aç"
              onPress={() => { Haptics.selectionAsync().catch(() => {}); Linking.openURL(b.url).catch((e) => Alert.alert('Açılamadı', String(e?.message ?? e))); }}>
              <Text style={s.waDugmeYazi}>WhatsApp'ta aç</Text>
            </Pressable>
            <Text style={s.waNot}>Otomatik gönderilmez; WhatsApp'ta kendin gönder.</Text>
          </View>
          {!!saat && <Text style={s.saat}>{saat}</Text>}
        </View>
      );
    }
    if (item.tur === 'hata') return <Text style={s.hata} onLongPress={() => metinMenusu(item.metin)}>{item.metin}</Text>;
    return <Text style={s.bilgi}>· {item.metin}</Text>;
  };

  // ajan yönetimi: ad verilen ajan otomatik arşive girmez; silme kalıcı değil (kayıt arşive, çıktı Çöp Kutusu'na)
  const ajanAdlandir = (item: AjanOzet) => {
    alertPrompt('Ajanı adlandır', 'Adı verilen ajan otomatik arşive alınmaz. Paşam bu adla sürdürebilir.', [
      { text: 'Vazgeç', style: 'cancel' },
      { text: 'Kaydet', onPress: (ad?: string) => {
        const t = (ad ?? '').trim();
        if (!t) return;
        setAjanListesi((l) => l?.map((x) => (x.id === item.id ? { ...x, ad: t, ad_verildi: true } : x)) ?? l);
        gonder({ tip: 'ajan_adlandir', id: item.id, ad: t });
      } },
    ], 'plain-text', item.ad);
  };
  const ajanSil = (item: AjanOzet) => {
    setAjanListesi((l) => l?.filter((x) => x.id !== item.id) ?? l);
    setArsivdekiler((l) => l.filter((x) => x.id !== item.id));
    gonder({ tip: 'ajan_sil', id: item.id }); setSilinecek(null);
  };
  const ajanArsiv = (item: AjanOzet, arsiv: boolean) => gonder({ tip: 'ajan_arsiv', id: item.id, arsiv });
  // kilitli ajan 2 saat sonra otomatik temizlenmez (biten ajanlar listeden arşive alınır)
  const ajanKilit = (item: AjanOzet) => {
    Haptics.selectionAsync().catch(() => {});
    const k = !item.kilitli;
    setAjanListesi((l) => l?.map((x) => (x.id === item.id ? { ...x, kilitli: k } : x)) ?? l);
    setArsivdekiler((l) => l.filter((x) => x.id !== item.id || !k));
    gonder({ tip: 'ajan_kilit', id: item.id, kilitli: k });
  };
  // kart/satıra uzun basınca: adlandır, kilitle, sil (çalışan ajan silinmez)
  const ajanMenusu = (item: AjanOzet) => {
    Haptics.selectionAsync().catch(() => {});
    Alert.alert(item.ad, item.konu || undefined, [
      { text: 'Adlandır', onPress: () => ajanAdlandir(item) },
      { text: item.kilitli ? 'Kilidi aç' : 'Kilitle (otomatik silinmesin)', onPress: () => ajanKilit(item) },
      ...(!item.aktif ? [{ text: 'Sil', style: 'destructive' as const, onPress: () => ajanSil(item) }] : []),
      { text: 'Vazgeç', style: 'cancel' as const },
    ]);
  };
  // onay bekleyen ajana cevap: Paşam'a mesaj olarak gider (o, ajanı aynı oturumla sürdürür); kart kapanır
  const onayKapat = (item: AjanOzet) => {
    setAjanListesi((l) => l?.map((x) => (x.id === item.id ? { ...x, onay: undefined } : x)) ?? l);
    gonder({ tip: 'ajan_onay_yanit', id: item.id });
  };
  const ajanaCevap = (item: AjanOzet, cevap: string) => {
    Haptics.notificationAsync(Haptics.NotificationFeedbackType.Success).catch(() => {});
    onayKapat(item);
    const t = `"${item.ad}" ajanının sorusuna cevabım: ${cevap}${item.oturum ? ` (ajan oturumu ${item.oturum}; aynı oturumla sürdür)` : ''}`;
    gidenEkle('yaz', { metin: t, ekler: [], kaynak: 'telefon' }, t);
    setEkran('sohbet');
  };
  // Ajanlar tam sayfa olarak sohbetin ÜSTÜNE biner (yığına itilen ekran); altta sohbet/sekme kaldığı yerde durur
  const ajanSayfasi = ekran === 'ajanlar' || ekran === 'ajan';
  const altEkran = useRef<Ekran>('sohbet');
  if (!ajanSayfasi) altEkran.current = ekran;
  const goster: Ekran = ajanSayfasi ? altEkran.current : ekran;
  const sekme = (e: Ekran) => {
    setEkran((x) => (x === e ? 'sohbet' : e));
    if (e === 'medya') gonder({ tip: 'medya_listesi' });
    if (e === 'notlar') { Keyboard.dismiss(); gonder({ tip: 'notlar' }); }
  };
  const tersMesajlar = gorunenMesajlar.slice().reverse();
  const ajanSatiri = (item: AjanOzet) => {
    const ozet = item.ozet || item.konu || '';
    return (
      <View style={[s.sohbetSatir, item.aktif && s.ajanAktifSatir]}>
        <Pressable style={({ pressed }) => [{ flex: 1, flexDirection: 'row', alignItems: 'center', gap: 10 }, pressed && { opacity: 0.6 }]}
          onPress={() => ajanAc(item.id)} onLongPress={() => ajanAdlandir(item)} delayLongPress={400}>
          {item.aktif ? <YanipSonen /> : <View style={[s.ajanIsik, { backgroundColor: T.kenarKoyu, shadowOpacity: 0 }]} />}
          <View style={{ flex: 1 }}>
            <View style={{ flexDirection: 'row', alignItems: 'center', gap: 5 }}>{item.ad_verildi ? <Ikon ad="sabit" boyut={14} renk={IKON_TURUNCU} /> : null}<Text style={[s.sohbetAd, item.ad_verildi && { ...BASLIK_YAZI, fontWeight: '700' }]} numberOfLines={1}>{item.ad}</Text></View>
            <Text style={[s.sohbetAlt, item.aktif && { color: T.basari }]} numberOfLines={1}>
              {item.aktif ? 'Çalışıyor' : 'Bitti'} · {onceYazi(item.son)}{item.klasor && item.klasor !== item.ad ? ` · ${item.klasor}` : ''}{(item.calisma ?? 1) > 1 ? ` · ${item.calisma} görev` : ''}{item.model_efor ? ` · ${item.model_efor}` : ''}
            </Text>
            {!!ozet && <Text style={s.sohbetAlt} numberOfLines={2}>{ozet}</Text>}
          </View>
        </Pressable>
        {silinecek === item.id ? (
          <View style={{ flexDirection: 'row', gap: 12 }}>
            <Pressable onPress={() => ajanSil(item)} hitSlop={8}><Text style={{ color: T.hata, ...BASLIK_YAZI, fontWeight: '700' }}>Sil</Text></Pressable>
            <Pressable onPress={() => setSilinecek(null)} hitSlop={8}><Text style={{ color: T.metin2 }}>Vazgeç</Text></Pressable>
          </View>
        ) : (
          <View style={{ flexDirection: 'row', gap: 14 }}>
            {item.arsiv && (
              <Pressable onPress={() => ajanArsiv(item, false)} hitSlop={10} accessibilityLabel="Arşivden geri getir">
                <Ikon ad="geri" boyut={18} renk={T.metin3} />
              </Pressable>
            )}
            <Pressable onPress={() => ajanKilit(item)} hitSlop={10} accessibilityLabel={item.kilitli ? 'Kilidi aç' : 'Kilitle (otomatik temizlenmesin)'}>
              <Ikon ad={item.kilitli ? 'kilit' : 'kilitacik'} boyut={18} renk={item.kilitli ? IKON_TURUNCU : T.metin3} />
            </Pressable>
            <Pressable onPress={() => ajanAdlandir(item)} hitSlop={10} accessibilityLabel="Ajanı adlandır">
              <Ikon ad="kalem" boyut={18} renk={T.metin3} />
            </Pressable>
            {!item.aktif && (
              <Pressable onPress={() => setSilinecek(item.id)} hitSlop={10} accessibilityLabel="Ajanı sil">
                <Ikon ad="cop" boyut={18} renk={T.metin3} />
              </Pressable>
            )}
          </View>
        )}
      </View>
    );
  };

  // ---- ana menü ----
  const pasamAc = () => {
    Haptics.selectionAsync().catch(() => {});
    setNotTek(false); setAnaMenu(false); setEkran('sohbet');
  };
  const notDefteriAc = () => {
    Haptics.selectionAsync().catch(() => {});
    Keyboard.dismiss();
    setNotTek(true); setAnaMenu(false);
    gonder({ tip: 'notlar' });
  };
  const macEkraniAc = () => {
    Haptics.selectionAsync().catch(() => {});
    Keyboard.dismiss();
    setMacTek(true); setNotTek(false); setAnaMenu(false);
  };
  const menuyeDon = () => {
    Keyboard.dismiss();
    if (kayitAsama.current === 'kayitta') kayitDurdur(false);
    setAnaMenu(true); setNotTek(false); setMacTek(false); setEkran('sohbet');
  };

  if (anaMenu)
    return (
      <View style={s.menu}>
        <Pressable style={({ pressed }) => [s.menuDugme, pressed && { opacity: 0.7 }]} onPress={notDefteriAc}
          accessibilityLabel="Not defteri">
          <NotSimge renk={T.vurgu} boy={66} />
          <Text style={s.menuYazi}>Not defteri</Text>
          <Text style={s.menuAlt}>{notBasliklar ? `${notBasliklar.length} başlık` : ' '}</Text>
        </Pressable>
        <Pressable style={({ pressed }) => [s.menuDugme, pressed && { opacity: 0.7 }]} onPress={pasamAc}
          accessibilityLabel="Paşam">
          <View pointerEvents="none"><Kafa durum={durum} seviye={seviye} caliyor={sesCaliyor} boy={84} /></View>
          <Text style={s.menuYazi}>Paşam</Text>
          <View style={{ flexDirection: 'row', alignItems: 'center', gap: 6 }}>
            <View style={[s.nokta, { backgroundColor: DURUM_RENGI[durum] ?? '#888' }]} />
            <Text style={s.menuAlt} numberOfLines={1}>{DURUM_YAZISI[durum] ?? durum}{ajanlar.length > 0 ? ` · ${ajanlar.length} ajan çalışıyor` : ''}</Text>
          </View>
        </Pressable>
        <Pressable style={({ pressed }) => [s.menuDugme, pressed && { opacity: 0.7 }]} onPress={macEkraniAc}
          accessibilityLabel="Mac Ekranı">
          <MacEkraniSimge renk="#4A9FD8" boy={72} />
          <Text style={s.menuYazi}>Mac Ekranı</Text>
          <Text style={s.menuAlt}>Mac'i telefondan yönet</Text>
        </Pressable>
        <Pressable style={({ pressed }) => [s.ayarSatir, pressed && { opacity: 0.7 }]} onPress={() => setAyarAcik(true)}
          accessibilityLabel="Ayarlar">
          <Ikon ad="disli" boyut={18} renk={T.metin2} />
          <Text style={s.ayarSatirYazi}>Ayarlar</Text>
          <Ikon ad="sag" boyut={14} renk={T.metin3} />
        </Pressable>
      <Modal visible={ayarAcik} animationType="slide" presentationStyle="pageSheet" onRequestClose={() => setAyarAcik(false)}>
        <View style={s.ayarSayfa}>
          <View style={s.ayarUst}>
            <Text style={s.ad}>Ayarlar</Text>
            <Pressable onPress={() => setAyarAcik(false)} hitSlop={12} accessibilityLabel="Ayarları kapat"><Ikon ad="kapat" boyut={22} renk={T.metin2} /></Pressable>
          </View>
          <ScrollView contentContainerStyle={{ gap: 20 }}>
            <CanliAyar />
            {akisKayitVar ? (
              <View style={s.ayarKutu}>
                <View style={{ flex: 1 }}>
                  <Text style={s.ayarBaslik}>Sessizlikte otomatik gönder</Text>
                  <Text style={s.ayarAlt}>Sesli mesajda sustuğunda (~1 sn) Paşam kendiliğinden gönderir; onay düğmesi yine çalışır</Text>
                </View>
                <Anahtar value={otoGonder} accessibilityLabel="Sessizlikte otomatik gönder" onValueChange={setOtoGonder} />
              </View>
            ) : null}
            {Platform.OS === 'ios' && carplayOzet !== null ? (
              <View style={s.ayarKutu}>
                <View style={{ flex: 1 }}>
                  <Text style={s.ayarBaslik}>CarPlay'de günün özeti</Text>
                  <Text style={s.ayarAlt}>Arabaya binince Paşam özeti geçmeyi önce sorar (günde en çok 3, saatte 1)</Text>
                </View>
                <Anahtar value={carplayOzet} accessibilityLabel="CarPlay'de günün özeti" onValueChange={(v) => {
                  setCarplayOzet(v);
                  if (ws.current?.readyState === WebSocket.OPEN) ws.current.send(JSON.stringify({ tip: 'carplay_ozet', acik: v }));
                }} />
              </View>
            ) : null}
          </ScrollView>
        </View>
      </Modal>
      </View>
    );

  if (macTek)
    return (
      <MacEkrani gonder={gonder} dinleyici={ekranDinleyici} bagli={!['kopuk', 'baglaniyor'].includes(durum)} geri={menuyeDon}
        yenidenBaglan={() => yenidenBaglan.current()} />
    );

  if (notTek)
    return (
      <KeyboardAvoidingView style={{ flex: 1 }} behavior={Platform.OS === 'ios' ? 'padding' : undefined}>
        <View style={s.ust}>
          <Pressable onPress={menuyeDon} hitSlop={12} accessibilityLabel="Ana menüye dön"><Text style={s.geri}>‹</Text></Pressable>
          <Text style={s.ad}>Not defteri</Text>
        </View>
        <NotDefteri adres={adres} basliklar={notBasliklar} gonder={gonder} medyaAc={medyaAc}
          susturt={() => ses.sustur()} sesAyari={SES_AYARI} />
        <Goruntuleyici oge={acikMedya} liste={acikMedyaListesi} ws={adres} kapat={() => setAcikMedya(null)} />
      </KeyboardAvoidingView>
    );

  return (
    <KeyboardAvoidingView style={{ flex: 1 }} behavior={Platform.OS === 'ios' ? 'padding' : undefined}>
      <View style={s.ust}>
        <Pressable onPress={menuyeDon} hitSlop={10} accessibilityLabel="Ana menüye dön" style={{ marginRight: -2 }}>
          <Text style={s.geri}>‹</Text>
        </Pressable>
        <View style={[s.nokta, { backgroundColor: DURUM_RENGI[durum] ?? '#888' }]} />
        <Text style={s.ad}>Paşam</Text>
        {kota && (
          <Pressable hitSlop={8} onPress={() => Alert.alert(`Haftalık kullanım %${kota.haftalik}`,
            kota.sifirlanma ? `Sıfırlanma: ${new Date(kota.sifirlanma * 1000).toLocaleString('tr-TR',
              { weekday: 'long', day: 'numeric', month: 'long', hour: '2-digit', minute: '2-digit' })}` : undefined)}>
            <View style={[s.kota, { borderColor: kotaRengi(kota.haftalik) }]}>
              <Text style={[s.kotaYazi, { color: kotaRengi(kota.haftalik) }]}>%{kota.haftalik}</Text>
            </View>
          </Pressable>
        )}
        <View style={{ flex: 1, minWidth: 4 }} />
        <Pressable onPress={() => { Keyboard.dismiss(); setEkran('ajanlar'); }}
          hitSlop={8} style={{ flexDirection: 'row', alignItems: 'center', gap: 5 }}
          accessibilityLabel={ajanlar.length ? `Ajanlar, ${ajanlar.length} çalışıyor` : 'Ajanlar'}>
          {ajanlar.length > 0 && <YanipSonen />}
          <Text style={[s.ustDugme, ajanSayfasi && s.ustSecili]}>Ajanlar</Text>
        </Pressable>
        <Pressable hitSlop={8} style={{ marginLeft: 4 }}
          accessibilityLabel={sessiz ? 'Sessiz kip açık, sesi aç' : 'Sessize al'}
          onPress={() => {
            const yeni = !sessiz;
            setSessiz(yeni);
            if (yeni) ses.sustur();
            Haptics.selectionAsync();
            if (ws.current?.readyState === WebSocket.OPEN) ws.current.send(JSON.stringify({ tip: 'sessiz', acik: yeni }));
          }}>
          <SesSimge renk={sessiz ? T.hata : T.metin2} sessiz={sessiz} />
        </Pressable>
        <Pressable onPress={() => sekme('notlar')} hitSlop={10} accessibilityLabel="Not defteri" style={{ marginLeft: 4 }}>
          <NotSimge renk={goster === 'notlar' ? T.vurgu : T.metin2} />
        </Pressable>
        <Pressable onPress={() => sekme('medya')} hitSlop={10} accessibilityLabel="Medya" style={{ marginLeft: 4 }}>
          <MedyaSimge renk={goster === 'medya' ? T.vurgu : T.metin2} />
        </Pressable>
        <Pressable onLongPress={() => Alert.alert('Bağlantıyı unut?', 'Bağlantı kodunu yeniden girmen gerekir.', [
          { text: 'Vazgeç', style: 'cancel' }, { text: 'Unut', style: 'destructive', onPress: cikis }])} hitSlop={8}>
          <Ikon ad="ayar" boyut={20} renk={T.metin2} />
        </Pressable>
      </View>

      {goster === 'notlar' ? (
        <NotDefteri adres={adres} basliklar={notBasliklar} gonder={gonder} medyaAc={medyaAc}
          susturt={() => ses.sustur()} sesAyari={SES_AYARI} />
      ) : goster === 'medya' ? (
        <MedyaArsivi liste={medyalar} ws={adres} ac={(o) => medyaAc(o, medyalar ?? undefined)} sil={(id) => gonder({ tip: 'medya_sil', id })} />
      ) : (
        <View style={{ flex: 1 }} onLayout={(e) => setAlanBoy(e.nativeEvent.layout.height)}>
          {mesajlar.length === 0 && !sira.length && !giden.length ? (
            <Text style={[s.bos, { marginTop: klavye ? 40 : 170 }]}>Ne var patron? Yaz ya da mikrofona bas.</Text>
          ) : (
            // ters liste: sohbet açılınca doğrudan en son mesaj görünür (yukarıdan aşağı kaydırma yok)
            <FlatList
              ref={liste}
              inverted
              data={tersMesajlar}
              keyExtractor={(x) => x.id}
              renderItem={balon}
              extraData={`${okunanId}|${canliId}|${bekleyenId}|${vurguId}|${JSON.stringify(secimler)}`}
              onScrollToIndexFailed={(i) => {
                liste.current?.scrollToOffset({ offset: i.averageItemLength * i.index, animated: true });
                setTimeout(() => liste.current?.scrollToIndex({ index: i.index, viewPosition: 0.5, animated: true }), 450);
              }}
              contentContainerStyle={{ padding: 12, gap: 8 }}
              // ters listede başlık en altta: sırada bekleyen mesajlar son mesajın altında soluk balon olarak
              ListHeaderComponent={sira.length || giden.some((y) => !y.govde.secenek_kimlik) ? (
                <View style={{ gap: 8, marginTop: 8 }}>
                  {sira.map((x) => (
                    <View key={x.id}>
                      <View style={[s.siraSatir, { paddingLeft: 48 }]}>
                        <Pressable style={s.siraSil} hitSlop={8} accessibilityLabel="Sıradan çıkar"
                          onPress={() => { Haptics.selectionAsync(); setSira((l) => l.filter((y) => y.id !== x.id)); gonder({ tip: 'sira_iptal', id: x.id }); }}>
                          <Ikon ad="kapat" boyut={14} renk={T.metin2} kalin={2.5} />
                        </Pressable>
                        <View style={{ flexShrink: 1, alignItems: 'flex-end' }}>
                          {!!x.alinti && <AlintiKutu a={x.alinti} git={() => alintiyaGit(x.alinti!)} sag />}
                          <Text style={[s.balon, s.benBalon, s.siraBalon]}>{x.metin}</Text>
                        </View>
                      </View>
                      <Text style={s.siraEtiket}>sırada{x.kaynak && x.kaynak !== 'telefon' ? ` · ${x.kaynak === 'mac' ? "Mac'ten" : x.kaynak === 'carplay' ? "CarPlay'den" : x.kaynak}` : ''}</Text>
                    </View>
                  ))}
                  {/* giden mesajlar: servis onaylayana kadar durumuyla; gönderilemeyene dokununca tekrar denenir */}
                  {giden.filter((x) => !x.govde.secenek_kimlik).map((x) => (
                    <View key={x.gid}>
                      <View style={[s.siraSatir, { paddingLeft: 48 }]}>
                        {x.durum === 'hata' && (
                          <Pressable style={s.siraSil} hitSlop={8} accessibilityLabel="Mesajı sil"
                            onPress={() => { Haptics.selectionAsync(); setGiden((l) => l.filter((y) => y.gid !== x.gid)); }}>
                            <Ikon ad="kapat" boyut={14} renk={T.metin2} kalin={2.5} />
                          </Pressable>
                        )}
                        <Pressable style={{ flexShrink: 1, alignItems: 'flex-end' }} disabled={x.durum !== 'hata'} onPress={() => tekrarDene(x.gid)}
                          accessibilityLabel={x.durum === 'hata' ? 'Gönderilemedi, tekrar dene' : undefined}>
                          {!!alintiOku(x.govde.alinti) && <AlintiKutu a={alintiOku(x.govde.alinti)!} sag />}
                          {!!x.medya?.length && (
                            <View style={[s.ekKutu, x.durum !== 'iletildi' && s.gidenBalon]}>
                              {x.medya.map((e) => <MedyaBalon key={e.id} oge={e} ws={adres} ac={(o) => medyaAc(o, x.medya)} />)}
                            </View>
                          )}
                          {!!(x.medya?.length ? x.metin.replace(/^📎 \d+ dosya$/, '') : x.metin) && <Text style={[s.balon, s.benBalon, x.durum === 'hata' ? s.gidenHata : x.durum !== 'iletildi' && s.gidenBalon]}>{x.metin}</Text>}
                        </Pressable>
                      </View>
                      <Text style={[s.siraEtiket, x.durum === 'hata' ? s.gidenHataEtiket : s.gidenEtiket]}>
                        {x.durum === 'bekliyor' ? 'bağlantı bekleniyor…' : x.durum === 'gonderiliyor' ? 'gönderiliyor…'
                          : x.durum === 'iletildi' ? 'iletildi ✓' : `${x.neden ? `${x.neden} · ` : ''}gönderilemedi · dokun, tekrar dene`}
                      </Text>
                    </View>
                  ))}
                </View>
              ) : undefined}
              ListFooterComponent={<View style={{ height: klavye ? 0 : 120 }} />}
              keyboardDismissMode="interactive"
            />
          )}
          {/* dinlerken arka plan kararır, kafa öne çıkar */}
          <Animated.View pointerEvents="none" style={[StyleSheet.absoluteFill, s.karartma, { opacity: buyut.interpolate({ inputRange: [0, 1], outputRange: [0, 0.8] }) }]} />
          {(!klavye || kayitta) && (
            // kafa havada yüzer: arkasında bant yok, mesajlar altından kayar
            <Animated.View style={[s.kafaAlan, { transform: [
              { translateY: buyut.interpolate({ inputRange: [0, 1], outputRange: [0, Math.max(0, alanBoy / 2 - 150)] }) },
              { scale: buyut.interpolate({ inputRange: [0, 1], outputRange: [1, 2.1] }) },
            ] }]} pointerEvents="box-none">
              <Kafa durum={kayitta ? 'dinliyor' : durum} seviye={seviye} caliyor={(sesCaliyor || dokunmaCaliyor) && !kayitta} boy={112}
                onDokun={() => {
                  Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Light);
                  // eskiden servis yalnız boştayken ("bekliyor") tepki veriyordu; bağlantı yokken de yerelden söyler.
                  // Sessiz kipte yalnız yazı; telefonun sessiz anahtarına ses oturumu (ambient) zaten uyuyor.
                  if (!kayitta && (durum === 'bekliyor' || durum === 'kopuk')) {
                    const t = dokunma.current?.dokun(!sessiz && !videoDurumu.engelli()) ?? '';
                    if (t) {
                      setOrtam(t); clearTimeout(ortamZaman.current);
                      ortamZaman.current = setTimeout(() => setOrtam(''), 5000);
                    }
                  }
                  gonder({ tip: 'dokun', yerel: true });   // servis Mac'teki ortam konuşmasını keser, kendisi söylemez
                }} />
              {kayitta ? null : DUSUNCE[durum] ? (
                <Text style={s.ortam} numberOfLines={2}>{DUSUNCE[durum]}</Text>
              ) : !!ortam && <Text style={s.ortam} numberOfLines={2}>{ortam}</Text>}
            </Animated.View>
          )}
          {kayitta && (
            <View style={s.dinlemeYazi} pointerEvents="none">
              <Text style={s.dinlemeBaslik}>Dinliyorum patron…</Text>
              {!!araMetin && <Text style={s.dinlemeCanli} numberOfLines={4} ellipsizeMode="head">{araMetin}</Text>}
              <Text style={s.dinlemeAlt}>{Math.floor(kayitSure / 60)}:{String(kayitSure % 60).padStart(2, '0')} · {akisKayit.current && otoGonder
                ? 'susunca kendiliğimden gönderirim' : 'bitince onay düğmesine bas'}</Text>
            </View>
          )}
        </View>
      )}

      {goster !== 'ajanlar' && goster !== 'ajan' && goster !== 'notlar' && (kayitta || (faz.faz !== 'bekliyor' && !!faz.metin && durum !== 'kopuk')) && (
        <DurumSatiri faz={kayitta ? 'dinliyor' : faz.faz} metin={kayitta ? 'Dinliyor' : faz.metin} />
      )}
      {ajanlar.length > 0 && goster !== 'ajanlar' && goster !== 'ajan' && goster !== 'notlar' && <AjanSeridi adlar={ajanlar} ac={ajanlariAc} />}
      {goster !== 'notlar' && (<>

      {!!alinti && (
        <View style={s.alintiSerit}>
          <View style={[s.alintiCizgi, { backgroundColor: alinti.kimden === 'ben' ? T.kullaniciBalon : T.bilgi, alignSelf: 'stretch' }]} />
          <View style={{ flex: 1, paddingVertical: 8, paddingHorizontal: 10 }}>
            <Text style={[s.alintiKim, { color: alinti.kimden === 'ben' ? T.vurguMetin : T.bilgi }]}>{alinti.kimden === 'ben' ? 'Sen' : 'Paşam'}</Text>
            <Text style={s.alintiMetin} numberOfLines={2}>{alinti.metin}</Text>
          </View>
          <Pressable onPress={() => { Haptics.selectionAsync().catch(() => {}); setAlinti(null); }} hitSlop={10} style={s.alintiKapat}
            accessibilityLabel="Alıntıyı kaldır">
            <Ikon ad="kapat" boyut={16} renk={T.metin2} kalin={2.5} />
          </Pressable>
        </View>
      )}
      {ekler.length > 0 && !kayitta && (
        <View style={s.ekSatir}>
          {ekler.map((e) => (
            <View key={e.anahtar} style={[s.ekCip, e.hata && { borderColor: T.hata }]}>
              {e.tur === 'resim' || e.tur === 'video'
                ? <Image source={{ uri: e.uri }} style={s.ekResim} />
                : <Ikon ad="belge" boyut={24} renk={IKON_TURUNCU} />}
              {!e.oge && !e.hata && (
                <View style={s.ekYuzde}><Text style={s.ekYuzdeYazi}>{Math.round(e.yuzde * 100)}%</Text></View>
              )}
              <Pressable style={s.ekSil} hitSlop={8} onPress={() => setEkler((l) => l.filter((x) => x.anahtar !== e.anahtar))}>
                <Ikon ad="kapat" boyut={13} renk="#fff" kalin={2.5} />
              </Pressable>
            </View>
          ))}
        </View>
      )}
      <View style={s.alt}>
        {kayitta ? (
          <>
            <Pressable style={[s.yuvarlak, { backgroundColor: T.yuzey2, borderWidth: 1, borderColor: T.kenar }]} onPress={() => kayitDurdur(false)} hitSlop={6}>
              <Ikon ad="kapat" boyut={22} />
            </Pressable>
            <View style={s.kayitCubuk}>
              <View style={s.kayitNokta} />
              <Text style={s.kayitCubukYazi}>Dinliyor · {Math.floor(kayitSure / 60)}:{String(kayitSure % 60).padStart(2, '0')}</Text>
            </View>
            <Pressable style={[s.yuvarlak, s.kayitBuyuk, { backgroundColor: T.basariAcik }]} onPress={() => kayitDurdur(true)} hitSlop={6}>
              <Ikon ad="onay" boyut={24} renk={T.ustuneMetin} />
            </Pressable>
          </>
        ) : (
          <>
            <Pressable style={s.arti} onPress={ekSec} hitSlop={6}><Ikon ad="arti" boyut={26} renk={T.metin2} /></Pressable>
            <TextInput ref={girdiRef} style={s.girdi} value={yazi} onChangeText={setYazi} placeholder="Yaz bakalım…"
              placeholderTextColor={T.metin3} selectionColor={T.vurgu} keyboardAppearance="light" multiline onSubmitEditing={yaziGonder} />
            {/* durdur ayrı küçük düğme: gönder/mikrofon meşgulken de çalışır (mesaj serviste sıraya girer) */}
            {(islem || durum === 'yaziya_ceviriyor') && (
              <Pressable style={s.durdurKucuk} onPress={iptal} hitSlop={8} accessibilityLabel="Durdur">
                <Ikon ad="durdur" boyut={16} renk={IKON_TURUNCU} />
              </Pressable>
            )}
            {yazi.trim() || ekler.length ? (
              <Pressable style={[s.yuvarlak, { backgroundColor: ekYukleniyor ? T.yuzey2 : T.vurgu }]} onPress={yaziGonder}>
                {ekYukleniyor ? <ActivityIndicator color={T.metin3} /> : <Ikon ad="gonder" boyut={24} renk={T.ustuneMetin} />}
              </Pressable>
            ) : (
              <Pressable style={[s.yuvarlak, { backgroundColor: T.yuzey2, borderWidth: 1, borderColor: T.kenar }]} onPress={kayitBasla} hitSlop={6}>
                <Ikon ad="mikrofon" boyut={22} />
              </Pressable>
            )}
          </>
        )}
      </View>
      </>)}
      {durum === 'yaziya_ceviriyor' && <ActivityIndicator style={{ marginBottom: 6 }} color={T.uyariAcik} />}
      <Goruntuleyici oge={acikMedya} liste={acikMedyaListesi} ws={adres} kapat={() => setAcikMedya(null)} />
      {ajanSayfasi && (
        <KenarSayfa kapatmaz={ekran === 'ajan'} geri={() => setEkran(ekran === 'ajan' ? 'ajanlar' : 'sohbet')}>
          {(kapat) => (ekran === 'ajanlar' ? (((kapat: () => void) => {
        // çalışanlar ve onay bekleyenler kart, bugün bitenler saatli satır, daha eskiler eski satır biçiminde
        const L = ajanListesi ?? [];
        const bugunBas = new Date(); bugunBas.setHours(0, 0, 0, 0);
        const calisan = L.filter((a) => a.aktif);
        const onayda = L.filter((a) => !a.aktif && !!a.onay);
        const bugun = L.filter((a) => !a.aktif && !a.onay && !!a.bitis && a.bitis * 1000 >= bugunBas.getTime());
        const diger = L.filter((a) => !calisan.includes(a) && !onayda.includes(a) && !bugun.includes(a));
        const altYazi = (a: AjanOzet) => [a.model_efor, a.klasor && a.klasor !== a.ad ? a.klasor : '', onceYazi(a.son)].filter(Boolean).join(' · ');
        return (
        <View style={{ flex: 1 }}>
        <View style={s.ajanBaslik}>
          <Pressable onPress={kapat} hitSlop={12} accessibilityLabel="Geri"><Text style={s.geri}>‹</Text></Pressable>
          <Text style={[s.sohbetAd, { flex: 1, fontSize: 22, ...BASLIK_YAZI, fontWeight: '800' }]}>Ajanlar</Text>
          {calisan.length > 0 && <Text style={[s.sohbetAlt, { color: T.basari }]}>{calisan.length} çalışıyor</Text>}
        </View>
        <FlatList
          data={diger}
          keyExtractor={(x) => x.id}
          contentContainerStyle={{ padding: 12, gap: 8 }}
          ListHeaderComponent={
            <View style={{ gap: 8 }}>
              {calisan.map((a) => (
                <AjanKarti key={a.id} ad={a.ad} alt={altYazi(a)} ilerleme={a.ilerleme} ac={() => ajanAc(a.id)} uzun={() => ajanMenusu(a)} />
              ))}
              {onayda.map((a) => (
                <AjanKarti key={a.id} ad={a.ad} alt={altYazi(a)} onay={a.onay} ac={() => ajanAc(a.id)} uzun={() => ajanMenusu(a)}
                  onayla={() => ajanaCevap(a, 'Onaylıyorum, devam et.')} kapat={() => onayKapat(a)}
                  yanitla={() => alertPrompt(a.ad, 'Ajana cevabın (Paşam iletir):', [
                    { text: 'Vazgeç', style: 'cancel' },
                    { text: 'Gönder', onPress: (x?: string) => { const c = (x ?? '').trim(); if (c) ajanaCevap(a, c); } },
                  ], 'plain-text')} />
              ))}
              {bugun.length > 0 && <Text style={[s.gecmisBaslik, { marginTop: 8 }]}>BUGÜN BİTENLER</Text>}
              {bugun.map((a) => (
                <BitenSatir key={a.id} ad={a.ad} saat={saatYazi((a.bitis ?? a.son) * 1000)} ac={() => ajanAc(a.id)} uzun={() => ajanMenusu(a)} />
              ))}
              {diger.length > 0 && L.length > diger.length && <Text style={[s.gecmisBaslik, { marginTop: 8 }]}>DAHA ÖNCE</Text>}
            </View>
          }
          ListEmptyComponent={ajanListesi === null ? <ActivityIndicator color={T.metin3} style={{ marginTop: 30 }} />
            : L.length ? undefined : <Text style={s.bos}>Henüz ajan yok.</Text>}
          ListFooterComponent={arsivdekiler.length ? (
            <View style={{ gap: 8, marginTop: 8 }}>
              <Pressable onPress={() => setArsivAcik((x) => !x)} hitSlop={8}>
                <View style={{ flexDirection: 'row', alignItems: 'center', gap: 4 }}><Ikon ad={arsivAcik ? 'asagi' : 'sag'} boyut={14} renk={T.metin3} /><Text style={s.gecmisBaslik}>Arşiv ({arsivdekiler.length}) · 3 günden eski, adsız ajanlar</Text></View>
              </Pressable>
              {arsivAcik && arsivdekiler.map((item) => <View key={item.id}>{ajanSatiri(item)}</View>)}
            </View>
          ) : undefined}
          renderItem={({ item }) => ajanSatiri(item)}
        />
        </View>
        );
      }))(kapat) : (() => {
        const a = ajanListesi?.find((x) => x.id === acikAjan);
        return (
          <View style={{ flex: 1 }}>
            <View style={s.ajanBaslik}>
              <Pressable onPress={() => setEkran('ajanlar')} hitSlop={12}><Text style={s.geri}>‹</Text></Pressable>
              <View style={{ flex: 1 }}>
                <Text style={s.sohbetAd} numberOfLines={1}>{a?.ad ?? 'Ajan'}</Text>
                <View style={{ flexDirection: 'row', alignItems: 'center', gap: 6, marginTop: 2 }}>
                  {ajanAktif ? <YanipSonen /> : null}
                  <Text style={[s.sohbetAlt, ajanAktif && { color: T.basari }]} numberOfLines={2}>
                    {ajanAktif ? `Şu an: ${simdiYazi(ajanOlaylari)}` : `Bitti${a?.bitis ? ` · ${onceYazi(a.bitis)}` : ''}`}
                  </Text>
                </View>
              </View>
            </View>
            <FlatList
              inverted
              data={ajanOlaylari.slice().reverse()}
              keyExtractor={(_, i) => String(ajanOlaylari.length - i)}
              contentContainerStyle={{ padding: 12, gap: 6 }}
              ListEmptyComponent={<ActivityIndicator color={T.metin3} style={{ marginTop: 30 }} />}
              renderItem={({ item }) => {
                const saat = item.zaman ? saatYazi(item.zaman * 1000) : '';
                if (item.tur === 'ben')
                  return (
                    <View style={s.benSatir}>
                      <Text style={[s.balon, s.benBalon, { fontSize: 14, lineHeight: 19 }]} onLongPress={() => metinMenusu(item.metin)}>{item.metin}</Text>
                      {!!saat && <Text style={[s.saat, { textAlign: 'right' }]}>{saat}</Text>}
                    </View>
                  );
                if (item.tur === 'o')
                  return (
                    <View style={{ alignItems: 'flex-start', paddingRight: 24 }}>
                      <Text style={[s.balon, s.oBalon, { fontSize: 14, lineHeight: 19 }]} onLongPress={() => metinMenusu(item.metin)}>{item.metin}</Text>
                      {!!saat && <Text style={s.saat}>{saat}</Text>}
                    </View>
                  );
                if (item.tur === 'arac') return <Text style={s.ajanArac} numberOfLines={3}>{item.metin}</Text>;
                if (item.tur === 'sonuc')
                  return item.metin ? <Text style={[s.ajanSonuc, item.hata && { color: T.hata }]} numberOfLines={2}>{item.metin}</Text> : null;
                return <Text style={[s.bilgi, { textAlign: 'center' }]}>· {item.metin} ·</Text>;
              }}
            />
          </View>
        );
      })())}
        </KenarSayfa>
      )}
    </KeyboardAvoidingView>
  );
}

export default function App() {
  const [adres, setAdres] = useState<string | null | undefined>(undefined);
  useEffect(() => {
    try { setAdres(AYAR_DOSYASI.exists ? JSON.parse(AYAR_DOSYASI.textSync()).adres ?? null : null); }
    catch { setAdres(null); }
  }, []);
  const kaydet = (a: string) => { AYAR_DOSYASI.write(JSON.stringify({ adres: a })); setAdres(a); };
  const cikis = useCallback(() => { try { AYAR_DOSYASI.delete(); } catch {} setAdres(null); }, []);
  // Mac'teki Paşam kurulum penceresinin karekodu uygulamayı <paket kimliği>://baglan?kod=<wss://…?jeton=…> ile açar
  useEffect(() => {
    const ac = (url?: string | null) => {
      const m = url?.match(/:\/\/baglan\?(?:.*&)?kod=([^&#]+)/);
      if (!m) return;
      let kod = m[1];
      try { kod = decodeURIComponent(kod); } catch {}
      const a = adresCoz(kod);
      if (!a) { Alert.alert('Geçersiz karekod', "Mac'teki Paşam kurulum penceresindeki karekodu okut."); return; }
      AYAR_DOSYASI.write(JSON.stringify({ adres: a }));
      setAdres(null); setTimeout(() => setAdres(a), 50);   // açık bağlantı varsa yenisiyle baştan kur
    };
    Linking.getInitialURL().then(ac).catch(() => {});
    const d = Linking.addEventListener('url', (ev) => ac(ev.url));
    return () => d.remove();
  }, []);
  return (
    <SafeAreaProvider>
      <SafeAreaView style={s.kok} edges={['top', 'bottom']}>
        <StatusBar style="dark" />
        {adres === undefined ? null : adres ? <Sohbet adres={adres} cikis={cikis} /> : <Kurulum kaydet={kaydet} />}
        <KatmanKok />
      </SafeAreaView>
      <AndroidKatman />
    </SafeAreaProvider>
  );
}

// Claude'daki gibi: yeşil < %50, turuncu %50–79, kırmızı ≥ %80
const kotaRengi = (y: number) => (y >= 80 ? T.hata : y >= 50 ? T.uyari : T.basari);

const s = StyleSheet.create({
  kota: { borderWidth: 1, borderRadius: 9, paddingHorizontal: 6, paddingVertical: 1 },
  kotaYazi: { fontSize: 12, ...BASLIK_YAZI, fontWeight: '700', fontVariant: ['tabular-nums'] },
  kok: { flex: 1, backgroundColor: T.zemin },
  ust: { flexDirection: 'row', alignItems: 'center', gap: 10, paddingHorizontal: 16, paddingVertical: 12,
    borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: T.kenar },
  nokta: { width: 9, height: 9, borderRadius: 5 },
  ad: { color: T.metin, fontSize: 17, ...BASLIK_YAZI, fontWeight: '700' },
  durum: { color: T.metin3, fontSize: 13 },
  durumSabit: { color: T.uyari, fontSize: 13, marginLeft: 8, flexShrink: 1 },
  ustDugme: { color: T.metin2, fontSize: 15, marginLeft: 4 },
  ustSecili: { color: T.metin, fontWeight: '600' },
  kafaAlan: { position: 'absolute', top: 4, left: 0, right: 0, alignItems: 'center' },
  ortam: { color: T.vurguMetin, fontSize: 13, textAlign: 'center', paddingHorizontal: 14, paddingVertical: 5, marginHorizontal: 40,
    fontStyle: 'italic', backgroundColor: 'rgba(253,251,249,0.92)', borderRadius: 10, overflow: 'hidden' },
  sohbetAcik: { backgroundColor: T.basariDolgu, borderWidth: 1, borderColor: 'rgba(34,197,94,0.45)' },
  acikNokta: { width: 7, height: 7, borderRadius: 4, backgroundColor: T.basariAcik },
  acikYazi: { color: T.basari, fontSize: 11, ...BASLIK_YAZI, fontWeight: '700' },
  benSatir: { alignItems: 'flex-end', paddingLeft: 48 },
  kaydirIkon: { position: 'absolute', left: 8, top: 0, bottom: 0, width: 26, justifyContent: 'center', alignItems: 'center' },
  alintiKutu: { flexDirection: 'row', alignItems: 'stretch', maxWidth: '88%', marginBottom: 4, borderRadius: 12, overflow: 'hidden',
    backgroundColor: T.yuzey2, borderWidth: 1, borderColor: T.kenar },
  alintiCizgi: { width: 4 },
  alintiKim: { fontSize: 12, ...BASLIK_YAZI, fontWeight: '700', marginBottom: 1 },
  alintiMetin: { color: T.metin2, fontSize: 13.5, lineHeight: 18 },
  alintiSerit: { flexDirection: 'row', alignItems: 'center', marginHorizontal: 10, marginTop: 6, borderRadius: 14, overflow: 'hidden',
    backgroundColor: T.yuzey, borderWidth: 1, borderColor: T.kenar, ...golgeStil },
  alintiKapat: { width: 36, height: 36, alignItems: 'center', justifyContent: 'center', marginRight: 2 },
  saat: { color: T.metin3, fontSize: 11, marginTop: 3, marginHorizontal: 6, fontVariant: ['tabular-nums'] },
  waKart: { backgroundColor: T.yuzey, borderWidth: 1, borderColor: 'rgba(37,211,102,0.5)', borderRadius: 16,
    padding: 12, gap: 6, maxWidth: '100%' },
  waBaslik: { color: T.whatsapp, fontSize: 13, ...BASLIK_YAZI, fontWeight: '700' },
  waNumara: { color: T.metin3, fontSize: 12, fontVariant: ['tabular-nums'] },
  waMetin: { color: T.metin, fontSize: 15, lineHeight: 21 },
  waNot: { color: T.metin3, fontSize: 11.5 },
  waDugme: { backgroundColor: '#25d366', borderRadius: 12, paddingVertical: 11, alignItems: 'center', marginTop: 4 },
  waDugmeYazi: { color: '#062e16', fontSize: 15, ...BASLIK_YAZI, fontWeight: '800' },
  okunmamisNokta: { width: 8, height: 8, borderRadius: 4, backgroundColor: T.vurgu, marginLeft: 5 },
  yeniArti: { color: T.metin2, fontSize: 28, fontWeight: '300', lineHeight: 30, marginLeft: 4, marginTop: -3 },
  oSatir: { flexDirection: 'row', justifyContent: 'flex-start', alignItems: 'center', paddingRight: 8 },
  balon: { color: T.metin, fontSize: 16, lineHeight: 22, paddingHorizontal: 13, paddingVertical: 9, borderRadius: 16, overflow: 'hidden' },
  benBalon: { backgroundColor: T.kullaniciBalon, color: T.ustuneMetin },
  oBalon: { backgroundColor: T.yuzey, borderWidth: 1, borderColor: T.kenar },
  okuDugme: { width: 46, height: 46, borderRadius: 23, marginLeft: 8, alignItems: 'center', justifyContent: 'center', backgroundColor: T.yuzey, borderWidth: 1, borderColor: T.kenar, ...golgeStil },   // gönder düğmesiyle aynı boy
  okuSimge: { color: T.metin, fontSize: 20 },
  bilgi: { color: T.metin3, fontSize: 13 },
  hata: { color: T.hata, fontSize: 14 },
  bos: { color: T.metin3, fontSize: 15, textAlign: 'center', marginTop: 40 },
  ekKutu: { alignItems: 'flex-end', gap: 4, marginBottom: 4 },
  fazSatir: { flexDirection: 'row', alignItems: 'center', gap: 8, paddingHorizontal: 16, paddingVertical: 5 },
  fazNokta: { width: 7, height: 7, borderRadius: 3.5, shadowOpacity: 0.8, shadowRadius: 4, shadowOffset: { width: 0, height: 0 } },
  fazYazi: { color: T.metin2, fontSize: 12.5, flexShrink: 1 },
  ajan: { flexDirection: 'row', alignItems: 'center', gap: 8, paddingHorizontal: 16, paddingVertical: 7, backgroundColor: 'rgba(34,197,94,0.08)' },
  ajanIsik: { width: 10, height: 10, borderRadius: 5, backgroundColor: T.basariAcik, shadowColor: T.basariAcik, shadowOpacity: 0.9, shadowRadius: 5 },
  ajanSayi: { color: T.metin, fontSize: 13, fontWeight: '600' },
  ajanAd: { color: T.metin3, fontSize: 12, flex: 1 },
  ajanOk: { color: T.metin3, fontSize: 22, fontWeight: '300', marginLeft: 4 },
  ajanAktifSatir: { backgroundColor: 'rgba(34,197,94,0.10)', borderWidth: 1, borderColor: 'rgba(34,197,94,0.3)' },
  ajanBaslik: { flexDirection: 'row', alignItems: 'center', gap: 12, paddingHorizontal: 14, paddingVertical: 10,
    borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: T.kenar },
  geri: { color: T.metin2, fontSize: 32, fontWeight: '300', lineHeight: 34 },
  ajanArac: { color: T.metin2, fontSize: 12.5, fontFamily: Platform.OS === 'ios' ? 'Menlo' : 'monospace', paddingHorizontal: 6 },
  ajanSonuc: { color: T.metin3, fontSize: 12, paddingHorizontal: 18 },
  secenekKutu: { gap: 10, marginTop: 8, marginLeft: 2 },
  secenekSatir: { flexDirection: 'row', flexWrap: 'wrap', gap: 8 },
  secenekSoru: { color: T.metin2, fontSize: 13, fontWeight: '600' },
  secenekSecili: { backgroundColor: T.vurgu, borderColor: T.vurgu },
  secenekSonuk: { backgroundColor: T.yuzey2, borderColor: T.kenar },
  secenekGonder: { alignSelf: 'flex-start', paddingHorizontal: 14, paddingVertical: 7, borderRadius: 16, borderWidth: 1, borderColor: T.vurgu },
  secenekGonderYazi: { color: T.vurguMetin, fontSize: 14, fontWeight: '600' },
  secenek: { paddingHorizontal: 16, paddingVertical: 9, borderRadius: 20, backgroundColor: T.yuzey, borderWidth: 1, borderColor: T.kenarKoyu },
  secenekYazi: { color: T.metin, fontSize: 15, fontWeight: '600' },
  // yazma şeridi sohbet alanıyla aynı zeminde (kok rengi); yazı kutusu kenarlıklı, yuvarlak köşeli
  alt: { flexDirection: 'row', alignItems: 'flex-end', gap: 10, padding: 10 },
  girdi: { flex: 1, color: T.metin, fontSize: 16, maxHeight: 120, minHeight: 46, paddingHorizontal: 16, paddingTop: 12, paddingBottom: 12,
    backgroundColor: T.yuzey, borderRadius: 23, borderWidth: 1, borderColor: T.kenarKoyu },
  menu: { flex: 1, padding: 20, gap: 20, justifyContent: 'center' },
  menuDugme: { flex: 1, maxHeight: 320, overflow: 'hidden', paddingVertical: 8, borderRadius: 24, backgroundColor: T.yuzey, borderWidth: 1, ...golgeStil,
    borderColor: T.kenar, alignItems: 'center', justifyContent: 'center', gap: 10 },
  menuYazi: { color: T.metin, fontSize: 24, ...BASLIK_YAZI, fontWeight: '700' },
  menuAlt: { color: T.metin3, fontSize: 14 },
  ayarKutu: { flexDirection: 'row', alignItems: 'center', gap: 12, paddingHorizontal: 18, paddingVertical: 12, borderRadius: 18,
    backgroundColor: T.yuzey, borderWidth: 1, borderColor: T.kenar, ...golgeStil },
  ayarBaslik: { color: T.metin, fontSize: 16, fontWeight: '600' },
  ayarSatir: { flexDirection: 'row', alignItems: 'center', gap: 10, paddingHorizontal: 16, height: 44, borderRadius: 14,
    backgroundColor: T.yuzey, borderWidth: 1, borderColor: T.kenar, ...golgeStil },
  ayarSatirYazi: { flex: 1, color: T.metin, fontSize: 15, fontWeight: '600' },
  ayarSayfa: { flex: 1, backgroundColor: T.zemin, padding: 20, gap: 16 },
  ayarUst: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between' },
  ayarAlt: { color: T.metin3, fontSize: 12, marginTop: 2 },
  yuvarlak: { width: 46, height: 46, borderRadius: 23, alignItems: 'center', justifyContent: 'center' },
  durdurKucuk: { width: 34, height: 34, borderRadius: 17, marginBottom: 6, alignItems: 'center', justifyContent: 'center',
    backgroundColor: T.vurguAcik, borderWidth: 1.5, borderColor: T.vurgu },
  durdurKucukIkon: { color: T.vurgu, fontSize: 13 },
  siraSatir: { flexDirection: 'row', justifyContent: 'flex-end', alignItems: 'center', gap: 8 },
  siraBalon: { opacity: 0.55, borderStyle: 'dashed', borderWidth: 1, borderColor: 'rgba(255,255,255,0.5)' },
  siraEtiket: { color: T.uyari, fontSize: 11.5, textAlign: 'right', marginTop: 2 },
  gidenBalon: { opacity: 0.7 },
  gidenHata: { opacity: 0.85, borderWidth: 1, borderColor: T.hata },
  gidenEtiket: { color: T.metin3 },
  gidenHataEtiket: { color: T.hata },
  siraSil: { width: 26, height: 26, borderRadius: 13, backgroundColor: T.yuzey3, alignItems: 'center', justifyContent: 'center' },
  kayitBuyuk: { transform: [{ scale: 1.25 }] },
  ikon: { color: T.metin, fontSize: 20 },
  karartma: { backgroundColor: T.zemin },
  arti: { width: 36, height: 46, alignItems: 'center', justifyContent: 'center' },
  artiYazi: { color: T.metin2, fontSize: 26, fontWeight: '300' },
  ekSatir: { flexDirection: 'row', flexWrap: 'wrap', gap: 8, paddingHorizontal: 12, paddingTop: 8 },
  ekCip: { width: 58, height: 58, borderRadius: 10, overflow: 'hidden', backgroundColor: T.yuzey2, alignItems: 'center',
    justifyContent: 'center', borderWidth: 1, borderColor: T.kenar },
  ekResim: { width: '100%', height: '100%' },
  ekYuzde: { position: 'absolute', top: 0, left: 0, right: 0, bottom: 0, backgroundColor: 'rgba(0,0,0,0.55)', alignItems: 'center', justifyContent: 'center' },
  ekYuzdeYazi: { color: '#fff', fontSize: 12, ...BASLIK_YAZI, fontWeight: '700' },
  ekSil: { position: 'absolute', top: 2, right: 2, width: 18, height: 18, borderRadius: 9, backgroundColor: 'rgba(0,0,0,0.7)',
    alignItems: 'center', justifyContent: 'center' },
  dinlemeYazi: { position: 'absolute', left: 0, right: 0, bottom: 28, alignItems: 'center' },
  dinlemeBaslik: { color: '#0891B2', fontSize: 20, ...BASLIK_YAZI, fontWeight: '700' },
  dinlemeAlt: { color: T.metin3, fontSize: 13, marginTop: 4 },
  dinlemeCanli: { color: T.metin, fontSize: 17, lineHeight: 23, textAlign: 'center', marginTop: 8, marginHorizontal: 24 },
  kayitCubuk: { flex: 1, height: 46, borderRadius: 23, backgroundColor: T.vurguAcik, flexDirection: 'row',
    alignItems: 'center', justifyContent: 'center', gap: 8 },
  kayitNokta: { width: 10, height: 10, borderRadius: 5, backgroundColor: T.hata },
  kayitCubukYazi: { color: T.metin, fontSize: 15, fontWeight: '600' },
  gecmisBaslik: { color: T.metin2, fontSize: 13, fontWeight: '600', marginBottom: 4 },
  sohbetSatir: { flexDirection: 'row', alignItems: 'center', gap: 10, padding: 12, borderRadius: 12, backgroundColor: T.yuzey, borderWidth: 1, borderColor: T.kenar },
  sohbetAd: { color: T.metin, fontSize: 15 },
  sohbetAlt: { color: T.metin3, fontSize: 12, marginTop: 2 },
  kurulum: { flex: 1, padding: 24, justifyContent: 'center', gap: 16 },
  baslikBuyuk: { color: T.metin, fontSize: 34, ...BASLIK_YAZI, fontWeight: '800' },
  aciklama: { color: T.metin2, fontSize: 15, lineHeight: 21 },
  kodKutusu: { color: T.metin, backgroundColor: T.yuzey, borderWidth: 1, borderColor: T.kenarKoyu, borderRadius: 12, padding: 12, minHeight: 80, fontSize: 14 },
  dugme: { backgroundColor: T.vurgu, borderRadius: 12, padding: 14, alignItems: 'center' },
  dugmeIkincil: { backgroundColor: T.yuzey2, borderWidth: 1, borderColor: T.kenarKoyu },
  dugmeYazi: { color: T.ustuneMetin, fontSize: 16, fontWeight: '600' },
});
