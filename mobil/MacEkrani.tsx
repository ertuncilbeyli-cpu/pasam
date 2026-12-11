// Mac Ekranı: Mac'in ana ekranını canlı izleme ve telefondan dokunarak yönetme.
// Kareler ve komutlar mevcut (jetonlu) websocket bağlantısından gider; servis tarafı: servis/mac_ekran.py.
//   tek dokunuş: tık · çift dokunuş: çift tık · iki parmakla dokunuş: sağ tık (iki parmağın ortasında)
//   basılı tut (~0,4 sn): sol tuş Mac'te basılı kalır, parmak kaydıkça fare sürüklenir, kalkınca bırakılır
//   tek parmakla sürükle: Mac'te sayfa kaydırma (tekerlek; bırakınca hızına göre bir süre süzülür) — tık GİTMEZ
//   iki kez dokunup ikincide sürükle: fareyle sürükleme (pencere / dosya taşıma, seçim)
//   iki parmak: yakınlaştır / kaydır (yakınlaşmamışken iki parmakla kaydırma da Mac'te tekerlek kaydırması)
// Dayanıklılık: servis akış açıkken her 2 sn'de "ekran_nabiz" yollar; 7 sn hiçbir şey gelmezse bağlantı yarı ölü
// sayılır ve yeniden kurulur. Tık/tuş/yazı numaralıdır, servis "ekran_alindi" ile onaylar; onaylanmayanlar
// (5 sn'den eskiler hariç) yeniden bağlanınca bir kez daha gider, servis aynı numarayı ikinci kez işlemez.
//   üç parmakla sağa/sola: masaüstleri arası geçiş
// Koordinatlar Mac'e 0…1 (ana ekrana göre) gider; Retina / nokta ölçeklemesi Mac tarafında yapılır.
// Yalnız bu bölümde telefon yan yatırılabilir: yatayda görüntü tüm genişliği kullanır (iki parmakla aşağı/yukarı
// kaydırılır, sıkıştırınca ekranın tamamı sığar); bölümden çıkınca dikeye kilitlenir.
import { useEffect, useMemo, useRef, useState } from 'react';
import {
  ActivityIndicator, AppState, Image, KeyboardAvoidingView, PanResponder, PixelRatio, Platform, Pressable, StyleSheet, Text, TextInput, View,
  useWindowDimensions,
  type GestureResponderEvent, type HostInstance, type NativeTouchEvent, type TextInputInstance,
} from 'react-native';
import Svg, { Path, Rect } from 'react-native-svg';
import * as Haptics from 'expo-haptics';
import * as ScreenOrientation from 'expo-screen-orientation';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import { T, BASLIK_YAZI } from './tema';

export type EkranDinleyici = ((o: any) => void) | null;

type Props = {
  gonder: (m: object) => void;
  dinleyici: { current: EkranDinleyici };
  bagli: boolean;          // websocket açık mı (yeniden bağlanınca akış kendiliğinden yeniden istenir)
  geri: () => void;
  yenidenBaglan?: () => void;   // yarı ölü bağlantıyı bırakıp hemen yenisini kur
};

type Kare = { id: number; uri: string };
type Gorunum = { s: number; x: number; y: number };   // s: yakınlaştırma (1 = ekrana sığmış), x/y: görüntünün sol üstü
type Nokta = { x: number; y: number };
type Dokunuslar = readonly NativeTouchEvent[];

const DOKUNMA_ESIK = 10;      // bu kadar kayarsa dokunuş değil kaydırma
const SESSIZLIK_MS = 7000;    // akış açıkken bu kadar süre servisten hiçbir şey gelmezse yeniden bağlan
const GIRDI_OMRU_MS = 5000;   // bağlantı koparken gönderilen tık/tuş en çok bu kadar eskiyse yeniden gönderilir
const SUZULME_ESIK = 0.25;    // px/ms: bırakırken bundan hızlıysa kaydırma süzülerek sürer
const UZUN_BASMA_MS = 400;     // basılı tutma: fareyle sürükleme başlar
const IKI_DOKUNUS_MS = 450;    // iki parmak bu sürede hareketsiz kalkarsa sağ tık
const CIFT_TIK_MS = 280;
// En çok yakınlaştırma: 1 Mac pikseli telefonda ~3 nokta olana kadar (piksel netliği; 2940 px Retina'da dikeyde ≈ 22×)
const MAKS_OLCEK_ALT = 8;
// ekranda kaplanan piksel genişliğine göre istenecek kare genişliği (biraz altı yeterince net, bant dostu)
const genislikSec = (px: number) => (px < 1100 ? 1024 : px < 1800 ? 1600 : 2940);

export function MacEkraniSimge({ renk, boy = 24 }: { renk: string; boy?: number }) {
  return (
    <Svg width={boy} height={boy} viewBox="0 0 24 24" fill="none" stroke={renk} strokeWidth={1.8} strokeLinecap="round" strokeLinejoin="round">
      <Rect x={2.5} y={3.5} width={19} height={13} rx={2} />
      <Path d="M8 20.5h8M12 16.5v4" />
    </Svg>
  );
}

function KlavyeSimge({ renk }: { renk: string }) {
  return (
    <Svg width={24} height={24} viewBox="0 0 24 24" fill="none" stroke={renk} strokeWidth={1.7} strokeLinecap="round" strokeLinejoin="round">
      <Rect x={2} y={5.5} width={20} height={13} rx={2} />
      <Path d="M6 9.5h.01M10 9.5h.01M14 9.5h.01M18 9.5h.01M6 12.5h.01M10 12.5h.01M14 12.5h.01M18 12.5h.01M8 15.5h8" />
    </Svg>
  );
}

const NEDEN_YAZISI: Record<string, string> = {
  arac: 'Araç (CarPlay) bağlıyken Mac Ekranı kapalı.',
  'baska cihazda acildi': 'Mac Ekranı başka bir cihazda açıldı.',
  'telefon yanit vermiyor': 'Bağlantı yavaşladı, akış durdu.',
  'gonderim takildi': 'Bağlantı takıldı, yeniden bağlanılıyor…',
  arka_plan: 'Uygulama arka plana geçti.',
};

const orta = (t: Dokunuslar): Nokta => {
  let x = 0, y = 0;
  for (const d of t) { x += d.pageX; y += d.pageY; }
  return { x: x / t.length, y: y / t.length };
};
const mesafe = (t: Dokunuslar) => Math.hypot(t[0].pageX - t[1].pageX, t[0].pageY - t[1].pageY);

const OTURUM = Math.random().toString(36).slice(2, 8);   // girdi numaraları uygulama açılışları arasında çakışmasın
const ONAYLI = new Set(['tik', 'sag', 'tus', 'yaz', 'masaustu']);   // kaybolmaması gereken girdiler

export function MacEkrani({ gonder, dinleyici, bagli, geri, yenidenBaglan }: Props) {
  const gonderRef = useRef(gonder);
  gonderRef.current = gonder;
  const yenidenRef = useRef(yenidenBaglan);
  yenidenRef.current = yenidenBaglan;
  const yolla = (m: object) => gonderRef.current(m);
  // onay bekleyen girdiler (tık, tuş, yazı): numara → mesaj + zaman
  const onaysiz = useRef(new Map<string, { m: object; t: number }>());
  const girdiNo = useRef(0);
  const acikRef = useRef(false);
  const girdiYolla = (m: { k: string; u?: number; v?: number; [x: string]: unknown }) => {
    if ((m.k === 'tik' || m.k === 'sag' || m.k === 'surukle') && typeof m.u === 'number' && typeof m.v === 'number')
      sonNokta.current = { u: m.u, v: m.v };
    let mesaj: object = { tip: 'ekran_girdi', ...m };
    // sürüklemenin başlangıcı ve bitişi de kaybolmamalı (yoksa Mac'te tuş basılı kalır); ara noktalar onaysız
    if (ONAYLI.has(m.k) || (m.k === 'surukle' && m.faz !== 'hareket')) {
      const i = `${OTURUM}-${++girdiNo.current}`;
      mesaj = { ...mesaj, i };
      onaysiz.current.set(i, { m: mesaj, t: Date.now() });
      if (!acikRef.current) return;   // akış yeniden kurulunca gider
    } else if (!acikRef.current) return;   // kaydırma/sürükleme parçaları bayatlar: bağlantı yokken atılır
    gonderRef.current(mesaj);
  };
  // akış (yeniden) açılınca onaylanmamış taze girdileri sırayla bir kez daha gönder; bayatları at
  const onaysizlariGonder = () => {
    const simdi = Date.now();
    for (const [i, g] of onaysiz.current) {
      if (simdi - g.t > GIRDI_OMRU_MS) onaysiz.current.delete(i);
      else gonderRef.current(g.m);
    }
  };
  const sonMesaj = useRef(Date.now());
  const yenidenDeneme = useRef(0);

  const [kareler, setKareler] = useState<Kare[]>([]);
  const kareNo = useRef(0);
  const hazirId = useRef(-1);
  const [durum, setDurum] = useState<'bekliyor' | 'acik' | 'kapali'>('bekliyor');
  const [neden, setNeden] = useState('');
  const [izinYok, setIzinYok] = useState(false);
  const [oran, setOran] = useState(1470 / 956);   // Mac ekranı genişlik / yükseklik (ekran_bilgi ile güncellenir)
  const bilgi = useRef({ g: 1470, y: 956, pg: 2940 });   // nokta boyutu + piksel genişliği (Retina)
  const [alan, setAlan] = useState({ w: 0, h: 0 });
  const alanKonum = useRef<Nokta>({ x: 0, y: 0 });
  const kutu = useRef<HostInstance>(null);
  const [gor, setGor] = useState<Gorunum>({ s: 1, x: 0, y: 0 });
  const gorRef = useRef(gor);
  gorRef.current = gor;
  const [fps, setFps] = useState(0);
  const yuklenenler = useRef<number[]>([]);
  const [klavye, setKlavye] = useState(false);
  const klavyeRef = useRef(false);
  klavyeRef.current = klavye;
  const otoActi = useRef(false);
  const sonMetinAlani = useRef(false);
  const girdi = useRef<TextInputInstance>(null);
  const onceki = useRef<string[]>([]);
  const temizleniyor = useRef(false);
  const [isaret, setIsaret] = useState<{ x: number; y: number; renk: string } | null>(null);
  const [bilgiYazi, setBilgiYazi] = useState('');
  const [ipucu, setIpucu] = useState(true);
  const sonGenislik = useRef(1024);
  // Yön: useWindowDimensions sahne tabanlı yapıda dönüşte güncellenmeyebiliyor; asıl kaynak ekran yönü olayı
  const pencere = useWindowDimensions();
  const [yonYatay, setYonYatay] = useState<boolean | null>(null);
  const yatay = yonYatay ?? pencere.width > pencere.height;
  useEffect(() => {
    const yatayMi = (o: ScreenOrientation.Orientation) =>
      o === ScreenOrientation.Orientation.LANDSCAPE_LEFT || o === ScreenOrientation.Orientation.LANDSCAPE_RIGHT;
    ScreenOrientation.getOrientationAsync().then((o) => setYonYatay(yatayMi(o))).catch(() => {});
    const d = ScreenOrientation.addOrientationChangeListener((e) => setYonYatay(yatayMi(e.orientationInfo.orientation)));
    return () => ScreenOrientation.removeOrientationChangeListener(d);
  }, []);
  const kenar = useSafeAreaInsets();
  const sonNokta = useRef<{ u: number; v: number } | null>(null);   // son dokunulan yer: alan değişince görünür kalsın

  // Yalnız bu bölümde yan yatırmaya izin ver; çıkınca dikeye kilitle
  useEffect(() => {
    ScreenOrientation.lockAsync(ScreenOrientation.OrientationLock.DEFAULT).catch(() => {});
    return () => { ScreenOrientation.lockAsync(ScreenOrientation.OrientationLock.PORTRAIT_UP).catch(() => {}); };
  }, []);

  // s=1 iken görüntünün yeri. Dikey: alana sığdır. Yatay: tüm genişliği kullan (taşan kısım kaydırılır).
  // min: en çok ne kadar uzaklaşılabilir (yatayda ekranın tamamının sığdığı ölçek)
  const taban = useMemo(() => {
    const { w, h } = alan;
    if (!w || !h) return { x: 0, y: 0, w: 0, h: 0, min: 1 };
    let fw = w, fh = w / oran;
    if (w > h) return { x: 0, y: 0, w: fw, h: fh, min: Math.min(1, Math.min(w, h * oran) / fw) };
    if (fh > h) { fh = h; fw = h * oran; }
    return { x: (w - fw) / 2, y: (h - fh) / 2, w: fw, h: fh, min: 1 };
  }, [alan, oran]);
  const tabanRef = useRef(taban);
  tabanRef.current = taban;
  const alanRef = useRef(alan);
  alanRef.current = alan;

  const maksOlcek = () => {
    const t = tabanRef.current;
    return t.w > 0 ? Math.max(MAKS_OLCEK_ALT, (bilgi.current.pg * 3) / t.w) : MAKS_OLCEK_ALT;
  };
  const sinirla = (g: Gorunum): Gorunum => {
    const t = tabanRef.current, a = alanRef.current;
    const s = Math.min(maksOlcek(), Math.max(t.min, g.s));
    const w = t.w * s, h = t.h * s;
    const x = w <= a.w ? (a.w - w) / 2 : Math.min(0, Math.max(a.w - w, g.x));
    const y = h <= a.h ? (a.h - h) / 2 : Math.min(0, Math.max(a.h - h, g.y));
    return { s, x, y };
  };
  // alan değişince (klavye açıldı, telefon döndü, ilk ölçüm) görünümü yeniden yerleştir:
  // yön değiştiyse yakınlaştırma sıfırlanır; son dokunulan yer (ör. yazılan metin alanı) görünür tutulur
  const sonYon = useRef<boolean | null>(null);
  useEffect(() => {
    const t = taban, a = alan;
    if (!t.w) return;
    const yon = a.w > a.h;
    const dondu = sonYon.current !== null && sonYon.current !== yon;
    sonYon.current = yon;
    setGor((g) => {
      const s = dondu ? 1 : g.s;
      const n = sonNokta.current;
      if (!n) return sinirla({ s, x: dondu ? 0 : g.x, y: dondu ? 0 : g.y });
      return sinirla({ s, x: a.w * 0.5 - n.u * t.w * s, y: a.h * 0.4 - n.v * t.h * s });
    });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [taban]);

  // sayfa koordinatı → Mac ekranında 0…1
  const esle = (px: number, py: number) => {
    const lx = px - alanKonum.current.x, ly = py - alanKonum.current.y;
    const g = gorRef.current, t = tabanRef.current;
    const u = (lx - g.x) / (t.w * g.s), v = (ly - g.y) / (t.h * g.s);
    return { u, v, lx, ly, ici: t.w > 0 && u >= 0 && u <= 1 && v >= 0 && v <= 1 };
  };

  const isaretle = (lx: number, ly: number, renk: string) => {
    setIsaret({ x: lx, y: ly, renk });
    setTimeout(() => setIsaret((i) => (i && i.x === lx && i.y === ly ? null : i)), 380);
  };
  const bildir = (t: string) => { setBilgiYazi(t); setTimeout(() => setBilgiYazi((x) => (x === t ? '' : x)), 1500); };

  // ---------------- servisten gelenler ----------------
  useEffect(() => {
    dinleyici.current = (o: any) => {
      sonMesaj.current = Date.now();
      switch (o.tip) {
        case 'ekran_nabiz': break;
        case 'ekran_alindi': onaysiz.current.delete(o.i); break;
        case 'ekran_kare': {
          yenidenDeneme.current = 0;
          yolla({ tip: 'ekran_tamam' });     // akış denetimi: bir sonraki kare gelebilir
          const id = ++kareNo.current;
          const uri = `data:image/jpeg;base64,${o.veri}`;
          // yüklenen son kare altta kalır, yenisi üstünde yüklenir (titreme olmasın); en çok 3 katman:
          // gösterilen + yüklenmekte olan en yeni + gelen
          setKareler((l) => {
            const gosterilen = l.filter((k) => k.id === hazirId.current);
            const bekleyen = l.filter((k) => k.id > hazirId.current).slice(-1);
            return [...gosterilen, ...bekleyen, { id, uri }];
          });
          break;
        }
        case 'ekran_bilgi':
          if (o.nokta_g > 0 && o.nokta_y > 0) {
            bilgi.current = { g: o.nokta_g, y: o.nokta_y, pg: o.piksel_g > 0 ? o.piksel_g : o.nokta_g * 2 };
            setOran(o.nokta_g / o.nokta_y);
          }
          break;
        case 'ekran_odak': {
          setIzinYok(o.izin === false);
          const metin = !!o.metin;
          // Mac'te metin alanına odaklanınca klavyeyi aç; kendimiz açtıysak odak gidince kapat
          if (metin && !sonMetinAlani.current && !klavyeRef.current) { otoActi.current = true; girdi.current?.focus(); }
          if (!metin && sonMetinAlani.current && otoActi.current && klavyeRef.current) { otoActi.current = false; girdi.current?.blur(); }
          sonMetinAlani.current = metin;
          break;
        }
        case 'ekran_durum':
          if (o.acik) { acikRef.current = true; setDurum('acik'); setNeden(''); onaysizlariGonder(); }
          else if (o.neden !== undefined) { acikRef.current = false; setDurum('kapali'); setNeden(o.neden || ''); }
          break;
        case 'ekran_hata': setNeden(o.metin ?? ''); break;
      }
    };
    return () => { dinleyici.current = null; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [dinleyici]);

  const istenenGenislik = () =>
    genislikSec((tabanRef.current.w || 390) * gorRef.current.s * PixelRatio.get() * 0.75);
  const ac = () => {
    acikRef.current = false;
    setDurum('bekliyor'); setNeden('');
    sonMesaj.current = Date.now();
    sonGenislik.current = istenenGenislik();
    yolla({ tip: 'ekran_ac', genislik: sonGenislik.current });
  };
  // bağlanınca / yeniden bağlanınca akışı iste; ekrandan çıkınca kapat
  const bagliRef = useRef(bagli);
  bagliRef.current = bagli;
  useEffect(() => {
    if (bagli) ac();
    else acikRef.current = false;
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [bagli]);
  // Sessizlik bekçisi: servis akış açıkken (ekran değişmese de) 2 sn'de bir nabız yollar. 7 sn hiçbir şey
  // gelmiyorsa bağlantı yarı ölüdür (iOS onclose'u dakikalarca geciktirebilir, giden tıklar boşa gider):
  // eski soketi bırak, yenisini kur; akış ve onaylanmamış tıklar kendiliğinden geri gelir.
  const durumRef = useRef(durum);
  durumRef.current = durum;
  useEffect(() => {
    const z = setInterval(() => {
      if (AppState.currentState !== 'active' || !bagliRef.current) return;
      const simdi = Date.now();
      if (durumRef.current !== 'kapali' && simdi - sonMesaj.current > SESSIZLIK_MS) {
        sonMesaj.current = simdi;
        acikRef.current = false;
        setDurum('bekliyor');
        if (yenidenRef.current) yenidenRef.current(); else ac();
      }
    }, 1000);
    return () => clearInterval(z);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  // geçici nedenle kapandıysa (yardımcı düştü, ekran kilitlendi, gönderim takıldı…) kendiliğinden yeniden aç
  useEffect(() => {
    if (durum !== 'kapali' || !bagli) return;
    if (['arac', 'baska cihazda acildi', 'arka_plan'].includes(neden)) return;
    if (yenidenDeneme.current >= 6) return;   // ısrarla düşüyorsa (izin yok vb.) kullanıcı dokunsun
    const z = setTimeout(() => { yenidenDeneme.current += 1; ac(); }, 1000 + 1500 * yenidenDeneme.current);
    return () => clearTimeout(z);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [durum, neden, bagli]);
  useEffect(() => () => { gonderRef.current({ tip: 'ekran_kapat' }); }, []);
  useEffect(() => {
    const d = AppState.addEventListener('change', (st) => {
      if (st === 'active') ac();
      else if (st === 'background') yolla({ tip: 'ekran_kapat' });
    });
    return () => d.remove();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  useEffect(() => { const z = setTimeout(() => setIpucu(false), 7000); return () => clearTimeout(z); }, []);

  // yakınlaşınca / yataya dönünce daha net kare iste
  useEffect(() => {
    if (!taban.w) return;
    const g = istenenGenislik();
    if (g === sonGenislik.current) return;
    const z = setTimeout(() => { sonGenislik.current = g; girdiYolla({ k: 'ayar', genislik: g }); }, 400);
    return () => clearTimeout(z);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [gor.s, taban.w]);

  const yuklendi = (id: number) => {
    if (id <= hazirId.current) return;
    hazirId.current = id;
    setKareler((l) => l.filter((k) => k.id >= id));
    const simdi = Date.now();
    yuklenenler.current = [...yuklenenler.current.filter((t) => simdi - t < 2000), simdi];
  };
  useEffect(() => {
    const z = setInterval(() => {
      const simdi = Date.now();
      yuklenenler.current = yuklenenler.current.filter((t) => simdi - t < 2000);
      setFps(Math.round(yuklenenler.current.length / 2));
    }, 1000);
    return () => clearInterval(z);
  }, []);

  // ---------------- dokunma ----------------
  const jest = useRef({
    mod: 'bos' as 'bos' | 'tek' | 'kaydir' | 'surukle' | 'iki' | 'uc',
    bas: { x: 0, y: 0 } as Nokta, son: { x: 0, y: 0 } as Nokta,
    uzunZ: undefined as ReturnType<typeof setTimeout> | undefined, uzunOldu: false,
    d0: 0, m0: { x: 0, y: 0 } as Nokta, g0: { s: 1, x: 0, y: 0 } as Gorunum, ikiAlt: '' as '' | 'gorunum' | 'mac',
    sonOrta: { x: 0, y: 0 } as Nokta, kaydirBirikim: { x: 0, y: 0 } as Nokta, sonKaydir: 0,
    uc0: { x: 0, y: 0 } as Nokta, uc: { x: 0, y: 0 } as Nokta,
    tikBekleyen: null as null | { u: number; v: number; x: number; y: number },
    tikZ: undefined as ReturnType<typeof setTimeout> | undefined,
    sonSurukle: 0,
    ikiT0: 0, ikiTik: false,   // iki parmakla dokunuş (sağ tık) adayı: başlama zamanı, hâlâ aday mı
    ikiNokta: { x: 0, y: 0 } as Nokta,
    suruklemeAdayi: false,      // dokunuştan hemen sonra aynı yere ikinci dokunuş: kayarsa fareyle sürükleme
    durdurmaDokunusu: false,    // süzülen kaydırmayı durdurmak için dokunuldu: tık sayılmaz
    kaydirU: undefined as undefined | { u: number; v: number },
    hiz: [] as { t: number; x: number; y: number }[],
    suzZ: undefined as ReturnType<typeof setInterval> | undefined,
  }).current;

  const uzunIptal = () => { if (jest.uzunZ) { clearTimeout(jest.uzunZ); jest.uzunZ = undefined; } };
  const suzDurdur = () => {
    if (!jest.suzZ) return false;
    clearInterval(jest.suzZ); jest.suzZ = undefined; jest.kaydirBirikim = { x: 0, y: 0 };
    return true;
  };
  useEffect(() => () => { suzDurdur(); uzunIptal(); }, []);   // eslint-disable-line react-hooks/exhaustive-deps
  // telefon pikseli → Mac noktası (görüntü ölçeğine göre): içerik parmağı izlesin
  const kaydirCarpan = () => {
    const t2 = tabanRef.current;
    return t2.h > 0 ? bilgi.current.y / (t2.h * gorRef.current.s) : 1;
  };
  // birikmiş kaydırmayı en çok ~30/sn gönder (tekerlek olayı; dy>0 = içerik aşağı iner, yukarısı görünür)
  const kaydirGonder = (zorla = false) => {
    const simdi = Date.now();
    const b = jest.kaydirBirikim;
    if (!zorla && simdi - jest.sonKaydir < 33) return;
    if (Math.abs(b.x) < 1 && Math.abs(b.y) < 1) return;
    girdiYolla({ k: 'kaydir', dx: Math.round(b.x), dy: Math.round(b.y), ...(jest.kaydirU ?? {}) });
    jest.kaydirBirikim = { x: 0, y: 0 }; jest.sonKaydir = simdi;
  };
  // bırakınca: son ~100 ms'deki hızla süzülerek yavaşlayan kaydırma (iPhone'daki gibi)
  const suzBaslat = () => {
    const h = jest.hiz;
    if (h.length < 2) return;
    const a = h[0], b = h[h.length - 1];
    const dt = Math.max(1, b.t - a.t);
    if (Date.now() - b.t > 80) return;   // parmak durup öyle kalktı: süzülme yok
    let vx = (b.x - a.x) / dt, vy = (b.y - a.y) / dt;
    if (Math.hypot(vx, vy) < SUZULME_ESIK) return;
    const f = kaydirCarpan();
    suzDurdur();
    jest.suzZ = setInterval(() => {
      jest.kaydirBirikim.x += vx * 33 * f;
      jest.kaydirBirikim.y += vy * 33 * f;
      kaydirGonder(true);
      vx *= 0.9; vy *= 0.9;
      if (Math.hypot(vx, vy) < 0.03) suzDurdur();
    }, 33);
  };
  const surukleBirak = (p: Nokta) => {
    const e = esle(p.x, p.y);
    girdiYolla({ k: 'surukle', faz: 'birak', u: e.u, v: e.v });
  };
  const ikiBaslat = (t: Dokunuslar) => {
    const m = orta(t);
    jest.d0 = Math.max(1, mesafe(t));
    jest.m0 = { x: m.x - alanKonum.current.x, y: m.y - alanKonum.current.y };
    jest.g0 = gorRef.current;
    jest.ikiAlt = '';
    jest.sonOrta = m;
  };

  const islem = {
    // yeni jest başladı: önceki jestin bitişi bir sebeple gelmediyse (eski sürümde kare değişince kaybolurdu)
    // yarım kalan durumu kapat, yoksa yeni dokunuşlar yok sayılır
    yeni() {
      if (jest.mod === 'surukle') surukleBirak(jest.son);
      uzunIptal();
      jest.mod = 'bos';
    },
    // parmak sayısı değişti (ilk dokunuş, parmak eklendi / kalktı)
    degisti(t: Dokunuslar) {
      const n = t.length;
      if (n >= 3) {
        if (jest.mod === 'surukle') surukleBirak(jest.son);
        uzunIptal();
        if (jest.mod !== 'uc') { jest.uc0 = orta(t); jest.uc = jest.uc0; }
        jest.mod = 'uc';
      } else if (n === 2 && jest.mod !== 'uc') {
        if (jest.mod !== 'iki') {
          // iki parmak (neredeyse) aynı anda değdi: hareketsiz kalkarsa sağ tık
          jest.ikiTik = jest.mod === 'bos' || (jest.mod === 'tek' && !jest.uzunOldu);
          const ilk = jest.tikBekleyen;
          if (ilk && !jest.tikZ) {   // ilk parmak bekleyen dokunuşun zamanlayıcısını durdurmuştu: o tık olarak gitsin
            jest.tikBekleyen = null;
            girdiYolla({ k: 'tik', u: ilk.u, v: ilk.v, n: 1 });
          }
          jest.ikiT0 = Date.now();
          jest.ikiNokta = orta(t);
        } else jest.ikiTik = false;   // parmaklardan biri kalkıp yeniden değdi: dokunuş değil
        if (jest.mod === 'surukle') surukleBirak(jest.son);
        uzunIptal();
        ikiBaslat(t);       // ikinci parmak geldi ya da üçten ikiye inmedi: yeni taban
        jest.mod = 'iki';
      } else if (n === 1 && jest.mod === 'bos') {
        jest.mod = 'tek';
        jest.bas = jest.son = { x: t[0].pageX, y: t[0].pageY };
        jest.uzunOldu = false;
        jest.durdurmaDokunusu = suzDurdur();   // süzülürken dokunmak yalnız durdurur
        jest.hiz = [{ t: Date.now(), x: jest.bas.x, y: jest.bas.y }];
        // az önceki dokunuşun yanına ikinci dokunuş: kalkarsa çift tık, kayarsa fareyle sürükleme
        const b0 = jest.tikBekleyen;
        const lx = jest.bas.x - alanKonum.current.x, ly = jest.bas.y - alanKonum.current.y;
        jest.suruklemeAdayi = !!b0 && Math.hypot(b0.x - lx, b0.y - ly) < 30;
        if (jest.suruklemeAdayi && jest.tikZ) { clearTimeout(jest.tikZ); jest.tikZ = undefined; }
        uzunIptal();
        jest.uzunZ = setTimeout(() => {
          jest.uzunZ = undefined;
          if (jest.mod !== 'tek') return;
          const e = esle(jest.bas.x, jest.bas.y);
          if (!e.ici) return;
          const onceki = jest.tikBekleyen;
          jest.tikBekleyen = null; if (jest.tikZ) clearTimeout(jest.tikZ); jest.tikZ = undefined;
          if (onceki && !jest.suruklemeAdayi) {   // uzaktaki bekleyen ilk dokunuş tık olarak gitsin, sonra bas
            girdiYolla({ k: 'tik', u: onceki.u, v: onceki.v, n: 1 });
          }
          // basılı tutma: sol tuş Mac'te basılı kalır; parmak kaydıkça sürüklenir, kalkınca bırakılır
          jest.uzunOldu = true;
          jest.mod = 'surukle';
          jest.sonSurukle = 0;
          Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Medium).catch(() => {});
          isaretle(e.lx, e.ly, '#f59e0b');
          girdiYolla({ k: 'surukle', faz: 'bas', u: e.u, v: e.v });
        }, UZUN_BASMA_MS);
      }
    },
    hareket(t: Dokunuslar) {
      const n = t.length;
      if (jest.mod === 'uc') { if (n >= 1) jest.uc = orta(t); return; }
      if (jest.mod === 'iki') {
        if (n < 2) return;
        const d = mesafe(t), mm = orta(t);
        const m = { x: mm.x - alanKonum.current.x, y: mm.y - alanKonum.current.y };
        if (jest.ikiAlt === 'mac' && Math.abs(d - jest.d0) > 45) {
          // iki parmakla kaydırma sanılmıştı ama parmaklar açılıp kapanıyor: yakınlaştırmaya geç (buradan taban al)
          kaydirGonder(true);
          ikiBaslat(t);
          jest.ikiAlt = 'gorunum';
          return;
        }
        if (jest.ikiTik && (Math.abs(d - jest.d0) > 12 || Math.hypot(m.x - jest.m0.x, m.y - jest.m0.y) > 10)) jest.ikiTik = false;
        if (!jest.ikiAlt) {
          if (Math.abs(d - jest.d0) > 18) jest.ikiAlt = 'gorunum';
          else if (Math.hypot(m.x - jest.m0.x, m.y - jest.m0.y) > 12) {
            const t0 = tabanRef.current, a0 = alanRef.current;
            const tasiyor = t0.w * jest.g0.s > a0.w + 1 || t0.h * jest.g0.s > a0.h + 1;
            jest.ikiAlt = tasiyor ? 'gorunum' : 'mac';
          }
          else return;
          jest.sonOrta = mm;
        }
        if (jest.ikiAlt === 'gorunum') {
          // parmakların başlangıçtaki ortasının altındaki nokta, parmakların şimdiki ortasına gelsin
          const s = Math.min(maksOlcek(), Math.max(tabanRef.current.min, jest.g0.s * (d / jest.d0)));
          const k = s / jest.g0.s;
          setGor(sinirla({ s, x: m.x - (jest.m0.x - jest.g0.x) * k, y: m.y - (jest.m0.y - jest.g0.y) * k }));
        } else {
          // yakınlaşmamışken iki parmakla kaydırma: Mac'te tekerlek (içerik parmağı izler)
          const f = kaydirCarpan();
          jest.kaydirBirikim.x += (mm.x - jest.sonOrta.x) * f;
          jest.kaydirBirikim.y += (mm.y - jest.sonOrta.y) * f;
          jest.sonOrta = mm;
          const e = esle(mm.x, mm.y);
          jest.kaydirU = e.ici ? { u: e.u, v: e.v } : undefined;
          kaydirGonder();
        }
        return;
      }
      if (n !== 1) return;
      const p = { x: t[0].pageX, y: t[0].pageY };
      const onceki = jest.son;
      jest.son = p;
      const simdiH = Date.now();
      jest.hiz = [...jest.hiz.filter((h) => simdiH - h.t < 100), { t: simdiH, x: p.x, y: p.y }];
      if (jest.mod === 'tek') {
        if (jest.uzunOldu || Math.hypot(p.x - jest.bas.x, p.y - jest.bas.y) < DOKUNMA_ESIK) return;
        uzunIptal();
        const b = esle(jest.bas.x, jest.bas.y);
        if (jest.suruklemeAdayi && b.ici) {
          // dokun + dokunup sürükle: fareyle sürükleme (bekleyen ilk dokunuş tık olarak gitmez)
          jest.tikBekleyen = null;
          jest.mod = 'surukle';
          girdiYolla({ k: 'surukle', faz: 'bas', u: b.u, v: b.v });
        } else {
          // tek parmakla sürükleme = sayfa kaydırma; bu dokunuş artık asla tık olmaz
          const ilk = jest.tikBekleyen;
          if (ilk && !jest.tikZ) {   // zamanlayıcısını bu dokunuş durdurmuştu: önceki dokunuş tık olarak gitsin
            jest.tikBekleyen = null;
            girdiYolla({ k: 'tik', u: ilk.u, v: ilk.v, n: 1 });
          }
          jest.mod = 'kaydir';
          jest.kaydirU = b.ici ? { u: b.u, v: b.v } : undefined;   // tekerlek, parmağın ilk değdiği yerdeki öğeye
          jest.kaydirBirikim = { x: 0, y: 0 };
          const f = kaydirCarpan();
          jest.kaydirBirikim.x += (p.x - jest.bas.x) * f;
          jest.kaydirBirikim.y += (p.y - jest.bas.y) * f;
          kaydirGonder(true);
          return;
        }
      }
      if (jest.mod === 'kaydir') {
        const f = kaydirCarpan();
        jest.kaydirBirikim.x += (p.x - onceki.x) * f;
        jest.kaydirBirikim.y += (p.y - onceki.y) * f;
        kaydirGonder();
        return;
      }
      if (jest.mod === 'surukle') {
        const simdi = Date.now();
        if (simdi - jest.sonSurukle < 16) return;   // ~60/sn; Mac tarafı aradaki boşluğu da doldurur
        jest.sonSurukle = simdi;
        const e = esle(p.x, p.y);
        girdiYolla({ k: 'surukle', faz: 'hareket', u: e.u, v: e.v });
      }
    },
    bitti(iptal = false) {
      uzunIptal();
      const mod = jest.mod;
      jest.mod = 'bos';
      if (mod === 'surukle') { surukleBirak(jest.son); return; }
      if (mod === 'kaydir') {
        kaydirGonder(true);           // kalan parça
        if (!iptal) suzBaslat();
        return;
      }
      if (iptal) return;
      if (mod === 'iki') {
        if (!jest.ikiTik || Date.now() - jest.ikiT0 > IKI_DOKUNUS_MS) return;
        jest.ikiTik = false;
        const e = esle(jest.ikiNokta.x, jest.ikiNokta.y);
        if (!e.ici) return;
        Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Medium).catch(() => {});
        isaretle(e.lx, e.ly, '#f59e0b');
        girdiYolla({ k: 'sag', u: e.u, v: e.v });
        return;
      }
      if (mod === 'uc') {
        const dx = jest.uc.x - jest.uc0.x, dy = jest.uc.y - jest.uc0.y;
        if (Math.abs(dx) > 50 && Math.abs(dx) > 1.5 * Math.abs(dy)) {
          // trackpad gibi: parmaklar sola → sağdaki masaüstü
          const yon = dx < 0 ? 'sag' : 'sol';
          Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Light).catch(() => {});
          girdiYolla({ k: 'masaustu', yon });
          bildir(yon === 'sag' ? 'Sağdaki masaüstü →' : '← Soldaki masaüstü');
        }
        return;
      }
      if (mod !== 'tek' || jest.uzunOldu) return;
      if (jest.durdurmaDokunusu) { jest.durdurmaDokunusu = false; return; }   // süzülmeyi durdurmaktı, tık değil
      // dokunuş: kısa sürede ikincisi gelirse çift tık
      const e = esle(jest.bas.x, jest.bas.y);
      if (!e.ici) return;
      const b = jest.tikBekleyen;
      if (b && Math.hypot(b.x - e.lx, b.y - e.ly) < 30) {
        if (jest.tikZ) clearTimeout(jest.tikZ);
        jest.tikBekleyen = null; jest.tikZ = undefined;
        Haptics.selectionAsync().catch(() => {});
        isaretle(b.x, b.y, '#a78bfa');
        girdiYolla({ k: 'tik', u: b.u, v: b.v, n: 2 });
        return;
      }
      if (b && jest.tikZ) {   // uzak ikinci dokunuş: öncekini hemen tek tık olarak gönder
        clearTimeout(jest.tikZ);
        girdiYolla({ k: 'tik', u: b.u, v: b.v, n: 1 });
      }
      jest.tikBekleyen = { u: e.u, v: e.v, x: e.lx, y: e.ly };
      isaretle(e.lx, e.ly, '#60a5fa');
      jest.tikZ = setTimeout(() => {
        const x = jest.tikBekleyen;
        jest.tikBekleyen = null; jest.tikZ = undefined;
        if (!x) return;
        Haptics.selectionAsync().catch(() => {});
        girdiYolla({ k: 'tik', u: x.u, v: x.v, n: 1 });
      }, CIFT_TIK_MS);
    },
  };
  const islemRef = useRef(islem);
  islemRef.current = islem;

  // Alanın sayfadaki yeri doğrudan dokunma olayından: kareler dokunulamaz olduğu için hedef hep bu alan,
  // locationX/Y ona göredir → sayfa - konum = alanın sol üstü. (measureInWindow dönüş / klavye / güvenli alan
  // değişiminde eski kalabiliyordu: tıklar kayıyordu.)
  const konumAl = (e: GestureResponderEvent) => {
    const n = e.nativeEvent;
    const a = alanRef.current;
    if (Number.isFinite(n.locationX) && Number.isFinite(n.pageX) && n.locationX >= -1 && n.locationY >= -1
        && n.locationX <= a.w + 1 && n.locationY <= a.h + 1)
      alanKonum.current = { x: n.pageX - n.locationX, y: n.pageY - n.locationY };
  };
  const tutucu = useRef(PanResponder.create({
    onStartShouldSetPanResponder: () => true,
    onMoveShouldSetPanResponder: () => true,
    onPanResponderTerminationRequest: () => false,
    onShouldBlockNativeResponder: () => true,
    onPanResponderGrant: (e: GestureResponderEvent) => { konumAl(e); islemRef.current.yeni(); islemRef.current.degisti(e.nativeEvent.touches); },
    onPanResponderStart: (e: GestureResponderEvent) => { konumAl(e); islemRef.current.degisti(e.nativeEvent.touches); },
    onPanResponderMove: (e: GestureResponderEvent) => { konumAl(e); islemRef.current.hareket(e.nativeEvent.touches); },
    onPanResponderEnd: (e: GestureResponderEvent) => { if (e.nativeEvent.touches.length) islemRef.current.degisti(e.nativeEvent.touches); },
    onPanResponderRelease: () => islemRef.current.bitti(),
    onPanResponderTerminate: () => islemRef.current.bitti(true),
  })).current;

  // ---------------- klavye ----------------
  // Gizli metin kutusu: kutudaki değişiklik farkı Mac'e gider (silinen kadar ⌫, eklenen metin olduğu gibi).
  // Tahmin / kaydırarak yazma / Türkçe karakterler bu yolla doğru gider.
  const metinDegisti = (t: string) => {
    const yeni = Array.from(t);
    if (temizleniyor.current && yeni.length === 0) { temizleniyor.current = false; onceki.current = []; return; }
    const p = onceki.current;
    let i = 0;
    while (i < p.length && i < yeni.length && p[i] === yeni[i]) i++;
    for (let k = 0; k < p.length - i; k++) girdiYolla({ k: 'tus', ad: 'sil' });
    const eklenen = yeni.slice(i).join('');
    if (eklenen) girdiYolla({ k: 'yaz', metin: eklenen });
    onceki.current = yeni;
  };
  const kutuyuTemizle = () => {
    temizleniyor.current = true;
    onceki.current = [];
    girdi.current?.clear();
    setTimeout(() => { temizleniyor.current = false; }, 150);
  };
  const tus = (ad: string) => {
    Haptics.selectionAsync().catch(() => {});
    girdiYolla({ k: 'tus', ad });
    if (ad === 'enter' || ad === 'esc' || ad === 'tab') kutuyuTemizle();
  };
  const klavyeDegistir = () => {
    if (klavye) { otoActi.current = false; girdi.current?.blur(); }
    else { otoActi.current = false; girdi.current?.focus(); }
  };

  // ---------------- görünüm ----------------
  const rect = { left: gor.x, top: gor.y, width: taban.w * gor.s, height: taban.h * gor.s };
  const kareVar = kareler.length > 0;
  const durumYazi = durum === 'acik' ? (fps ? `${fps} kare/sn` : 'canlı') : durum === 'bekliyor' ? 'bağlanıyor…' : 'kapalı';

  const nokta = <View style={[st.nokta, { backgroundColor: durum === 'acik' ? T.basariAcik : durum === 'bekliyor' ? T.uyariAcik : T.hata }]} />;
  const sifirla = Math.abs(gor.s - 1) > 0.01 && (
    <Pressable onPress={() => { sonNokta.current = null; setGor(sinirla({ s: 1, x: 0, y: 0 })); }} hitSlop={8}
      style={[st.ustDugme, yatay && st.yuzen]} accessibilityLabel="Yakınlaştırmayı sıfırla">
      <Text style={st.ustDugmeYazi}>{gor.s.toFixed(1)}×</Text>
    </Pressable>
  );
  const klavyeDugme = (
    <Pressable onPress={klavyeDegistir} hitSlop={8} style={[st.ustDugme, yatay && st.yuzen, klavye && st.ustDugmeAcik]} accessibilityLabel="Klavye">
      <KlavyeSimge renk={klavye ? T.ustuneMetin : T.metin2} />
    </Pressable>
  );

  return (
    <KeyboardAvoidingView style={{ flex: 1, paddingLeft: yatay ? kenar.left : 0, paddingRight: yatay ? kenar.right : 0 }}
      behavior={Platform.OS === 'ios' ? 'padding' : undefined}>
      {!yatay && (
        <View style={st.ust}>
          <Pressable onPress={geri} hitSlop={12} accessibilityLabel="Ana menüye dön"><Text style={st.geri}>‹</Text></Pressable>
          {nokta}
          <Text style={st.ad}>Mac Ekranı</Text>
          <Text style={st.durum}>{durumYazi}</Text>
          <View style={{ flex: 1 }} />
          {sifirla}
          {klavyeDugme}
        </View>
      )}

      <View style={{ flex: 1 }}>
      <View ref={kutu} style={st.alan} {...tutucu.panHandlers}
        onLayout={(e) => {
          const { width, height } = e.nativeEvent.layout;
          setAlan({ w: width, h: height });
          kutu.current?.measureInWindow((x: number, y: number) => { alanKonum.current = { x, y }; });
        }}>
        {/* KÖK NEDEN DÜZELTMESİ: kareler dokunma hedefi OLMAMALI. Her yeni karede eski <Image> kaldırılıyor;
            yeni mimaride (Fabric) dokunuşun başladığı görünüm kalkınca o dokunuşun hareket/bırakma olayları
            düşürülüyor → tek parmak kaydırma ve iki parmak yakınlaştırma ilk kare değişiminde duruyordu.
            pointerEvents="none" ile hedef hep sabit alan görünümü olur. */}
        <View pointerEvents="none" style={StyleSheet.absoluteFill}>
          {kareler.map((k) => (
            <Image key={k.id} source={{ uri: k.uri }} style={[st.kare, rect]} resizeMode="stretch" fadeDuration={0}
              onLoad={() => yuklendi(k.id)} onError={() => yuklendi(k.id)} />
          ))}
        </View>
        {isaret && <View pointerEvents="none" style={[st.isaret, { left: isaret.x - 16, top: isaret.y - 16, borderColor: isaret.renk }]} />}
        {!kareVar && (
          <View style={st.orta} pointerEvents="box-none">
            {durum === 'kapali' ? (
              <>
                <Text style={st.ortaYazi}>{NEDEN_YAZISI[neden] ?? (neden ? `Akış durdu: ${neden}` : 'Akış durdu.')}</Text>
                {neden !== 'arac' && (
                  <Pressable style={st.dugme} onPress={() => { yenidenDeneme.current = 0; ac(); }}><Text style={st.dugmeYazi}>Yeniden dene</Text></Pressable>
                )}
              </>
            ) : (
              <>
                <ActivityIndicator color="#d8d0c6" />
                <Text style={st.ortaYazi}>{bagli ? 'Mac ekranı açılıyor…' : 'Paşam\'a bağlanılıyor…'}</Text>
              </>
            )}
          </View>
        )}
        {kareVar && durum === 'kapali' && (
          <Pressable style={[st.serit, yatay && { top: 52 }]} onPress={neden === 'arac' ? undefined : () => { yenidenDeneme.current = 0; ac(); }}>
            <Text style={st.seritYazi}>{NEDEN_YAZISI[neden] ?? 'Akış durdu.'}{neden === 'arac' ? '' : ' Yeniden başlatmak için dokun.'}</Text>
          </Pressable>
        )}
        {izinYok && (
          <View style={[st.serit, yatay && { top: 52 }]} pointerEvents="none">
            <Text style={st.seritYazi}>Mac'te Erişilebilirlik izni yok: tıklama ve klavye çalışmayabilir.</Text>
          </View>
        )}
        {!!bilgiYazi && <View style={st.rozet} pointerEvents="none"><Text style={st.rozetYazi}>{bilgiYazi}</Text></View>}
        {ipucu && kareVar && (
          <View style={st.ipucu} pointerEvents="none">
            <Text style={st.ipucuYazi}>Dokun: tık · İki kez: çift tık · İki parmakla dokun: sağ tık · Sürükle: kaydır{'\n'}Basılı tut + sürükle: taşı · İki parmak: yakınlaştır · Üç parmak: masaüstü</Text>
          </View>
        )}
      </View>
      {yatay && (
        // yatayda başlık yok: görüntü tüm alanı kullansın, denetimler köşelerde yüzsün
        <View style={st.yuzenSatir} pointerEvents="box-none">
          <Pressable onPress={geri} hitSlop={10} style={[st.ustDugme, st.yuzen]} accessibilityLabel="Ana menüye dön">
            <Text style={[st.geri, { fontSize: 26, lineHeight: 28 }]}>‹</Text>
          </Pressable>
          <View style={[st.yuzen, st.yuzenDurum]} pointerEvents="none">{nokta}<Text style={st.durum}>{durumYazi}</Text></View>
          <View style={{ flex: 1 }} pointerEvents="none" />
          {sifirla}
          {klavyeDugme}
        </View>
      )}
      </View>

      {klavye && (
        <View style={st.tuslar}>
          {([['esc', 'esc'], ['tab', '⇥'], ['sol', '←'], ['yukari', '↑'], ['asagi', '↓'], ['sag', '→'], ['sil', '⌫'], ['enter', '⏎']] as const).map(([ad, yazi]) => (
            <Pressable key={ad} onPress={() => tus(ad)} style={({ pressed }) => [st.tus, pressed && { backgroundColor: T.yuzey3 }]}
              accessibilityLabel={ad}>
              <Text style={st.tusYazi}>{yazi}</Text>
            </Pressable>
          ))}
        </View>
      )}
      <TextInput ref={girdi} style={st.gizliGirdi} autoCorrect={false} autoCapitalize="none" spellCheck={false} autoComplete="off"
        keyboardAppearance="light" returnKeyType="default" submitBehavior="submit" caretHidden
        onChangeText={metinDegisti}
        onKeyPress={(e) => { if (e.nativeEvent.key === 'Backspace' && onceki.current.length === 0) girdiYolla({ k: 'tus', ad: 'sil' }); }}
        onSubmitEditing={() => { girdiYolla({ k: 'tus', ad: 'enter' }); kutuyuTemizle(); }}
        onFocus={() => setKlavye(true)} onBlur={() => { setKlavye(false); otoActi.current = false; }} />
    </KeyboardAvoidingView>
  );
}

const st = StyleSheet.create({
  ust: { flexDirection: 'row', alignItems: 'center', gap: 10, paddingHorizontal: 16, paddingVertical: 10,
    borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: T.kenar },
  geri: { color: T.metin2, fontSize: 32, fontWeight: '300', lineHeight: 34 },
  nokta: { width: 9, height: 9, borderRadius: 5 },
  ad: { color: T.metin, fontSize: 17, ...BASLIK_YAZI, fontWeight: '700' },
  durum: { color: T.metin3, fontSize: 12, fontVariant: ['tabular-nums'] },
  ustDugme: { minWidth: 40, height: 34, borderRadius: 10, paddingHorizontal: 8, alignItems: 'center', justifyContent: 'center',
    backgroundColor: T.yuzey2 },
  ustDugmeAcik: { backgroundColor: T.vurgu },
  ustDugmeYazi: { color: T.metin2, fontSize: 13, ...BASLIK_YAZI, fontWeight: '700', fontVariant: ['tabular-nums'] },
  alan: { flex: 1, backgroundColor: '#000', overflow: 'hidden' },
  yuzenSatir: { position: 'absolute', top: 8, left: 8, right: 8, flexDirection: 'row', alignItems: 'center', gap: 8 },
  yuzen: { backgroundColor: 'rgba(253,251,249,0.88)', borderWidth: StyleSheet.hairlineWidth, borderColor: T.kenarKoyu },
  yuzenDurum: { flexDirection: 'row', alignItems: 'center', gap: 6, height: 34, borderRadius: 10, paddingHorizontal: 10 },
  kare: { position: 'absolute' },
  isaret: { position: 'absolute', width: 32, height: 32, borderRadius: 16, borderWidth: 2.5, backgroundColor: 'rgba(255,255,255,0.15)' },
  orta: { position: "absolute", top: 0, left: 0, right: 0, bottom: 0, alignItems: 'center', justifyContent: 'center', gap: 14, padding: 24 },
  ortaYazi: { color: '#d8d0c6', fontSize: 15, textAlign: 'center' },
  dugme: { backgroundColor: T.vurgu, borderRadius: 12, paddingHorizontal: 18, paddingVertical: 11 },
  dugmeYazi: { color: T.ustuneMetin, fontSize: 15, fontWeight: '600' },
  serit: { position: 'absolute', left: 10, right: 10, top: 10, backgroundColor: 'rgba(30,30,34,0.92)', borderRadius: 10, padding: 10 },
  seritYazi: { color: '#fbbf24', fontSize: 13, textAlign: 'center' },
  rozet: { position: 'absolute', alignSelf: 'center', top: '42%', backgroundColor: 'rgba(0,0,0,0.75)', borderRadius: 14,
    paddingHorizontal: 16, paddingVertical: 10 },
  rozetYazi: { color: '#fff', fontSize: 16, ...BASLIK_YAZI, fontWeight: '700' },
  ipucu: { position: 'absolute', left: 10, right: 10, bottom: 10, backgroundColor: 'rgba(20,20,24,0.88)', borderRadius: 10, padding: 9 },
  ipucuYazi: { color: '#cfcfd4', fontSize: 12, lineHeight: 17, textAlign: 'center' },
  tuslar: { flexDirection: 'row', gap: 6, paddingHorizontal: 8, paddingVertical: 7, backgroundColor: T.zemin,
    borderTopWidth: StyleSheet.hairlineWidth, borderTopColor: T.kenar },
  tus: { flex: 1, height: 38, borderRadius: 8, backgroundColor: T.yuzey, borderWidth: StyleSheet.hairlineWidth, borderColor: T.kenarKoyu, alignItems: 'center', justifyContent: 'center' },
  tusYazi: { color: T.metin, fontSize: 15, fontWeight: '600' },
  gizliGirdi: { position: 'absolute', left: -100, bottom: 0, width: 10, height: 10, opacity: 0 },
});
