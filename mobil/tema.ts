// "Açık kağıt" teması: tüm renkler burada. Değerler Higgsfield tema önerisinden
// ("açık kağıt" tema önerisi görsellerinden) örneklendi.
// Metin renkleri zemin (#F6EEE5) ve yüzey (#FDFBF9) üstünde WCAG AA okunurluğu için seçildi.
export const T = {
  zemin: '#F6EEE5', // ekran arka planı (sıcak kağıt)
  yuzey: '#FDFBF9', // kart, balon, panel
  yuzey2: '#F0E8DC', // ikincil zemin: basılı düğme, rozet, giriş alanı içi
  yuzey3: '#E8DFD1', // daha koyu ikincil (ilerleme izi, ayraç dolgu)
  kenar: '#E6DCCD', // ince kenar / ayraç
  kenarKoyu: '#D8CCBA', // belirgin kenar (ikincil düğme)
  metin: '#2A221E', // ana metin (mürekkep)
  metin2: '#5E554C', // ikincil metin
  metin3: '#857B70', // üçüncül: saat, ipucu, yer tutucu
  vurgu: '#F36318', // turuncu vurgu: ana düğme, simge, anahtar
  vurguMetin: '#B8480C', // açık zeminde turuncu yazı
  vurguAcik: 'rgba(243,99,24,0.12)', // turuncu hafif dolgu
  kullaniciBalon: '#D4500C', // kullanıcı mesaj balonu (üstünde beyaz yazı)
  ustuneMetin: '#FFFFFF', // renkli dolgu üstündeki yazı
  basari: '#15803D', // yeşil yazı
  basariAcik: '#22C55E', // yeşil nokta/anahtar
  basariDolgu: 'rgba(34,197,94,0.12)',
  hata: '#DC2626',
  hataDolgu: 'rgba(220,38,38,0.10)',
  uyari: '#B45309', // sarı/amber yazı
  uyariAcik: '#F59E0B', // amber nokta/dolgu
  uyariDolgu: 'rgba(245,158,11,0.14)',
  bilgi: '#2563EB', // mavi yazı/bağlantı
  bilgiDolgu: 'rgba(37,99,235,0.10)',
  mor: '#7C3AED',
  whatsapp: '#128C4B',
  whatsappDolgu: 'rgba(37,211,102,0.12)',
  golge: '#5A3C1E', // gölge rengi (opaklıkla kullan)
  ortu: 'rgba(42,34,30,0.45)', // modal arkası karartma
  ortuKoyu: 'rgba(20,16,14,0.88)', // tam ekran medya görüntüleyici arkası (koyu kalır)
} as const;

// kart/balon için ortak yumuşak gölge
export const golgeStil = {
  shadowColor: T.golge,
  shadowOpacity: 0.08,
  shadowRadius: 8,
  shadowOffset: { width: 0, height: 2 },
  elevation: 2,
} as const;

// Yazı tipi: Müzik Dersim ile aynı. Gövde metni sistem yazı tipi (SF Pro / Roboto),
// başlıklar ve kalın metinler iOS'ta yuvarlak SF (ui-rounded). Tek yerden yönetilir.
// Özel font dosyası yok: yazı tipi bulunamazsa sistem yazı tipine düşer.
import { Platform } from 'react-native';
export const BASLIK_YAZI = { fontFamily: Platform.OS === 'ios' ? 'ui-rounded' : undefined } as const;
