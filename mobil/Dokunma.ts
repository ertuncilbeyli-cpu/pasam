// Kafaya dokununca söylenen huysuz tepkiler: hazır ses dosyaları (assets/dokunma, servis/dokunma_sesleri.py üretir)
// telefondan anında çalınır; servise/Mac'e gidip seslendirilmeyi beklemez.
// Seçim servisteki gibi: cümleler karışık sırayla söylenir, hepsi bitmeden hiçbiri tekrar etmez; bitince yeni
// karışık sıra (tur geçişinde aynı cümle art arda gelmez). Sıra dosyada tutulur, uygulama kapansa da sürer.
// Düşük gecikme: sıradaki tepki bir oynatıcıya önceden yüklenir; dokununca yalnız play() çağrılır.
import { createAudioPlayer, type AudioPlayer } from 'expo-audio';
import { File, Paths } from 'expo-file-system';
import { DOKUNMA_SESLERI } from './dokunmaSesleri';

type Sira = { sira: number[]; i: number; adet: number };
const SIRA_DOSYASI = new File(Paths.document, 'dokunma-sira.json');

export class DokunmaSesi {
  private d: Sira = { sira: [], i: 0, adet: 0 };
  private oyuncular: AudioPlayer[] = [];
  private hazir = 0;                 // sıradaki tepkinin yüklendiği oynatıcı
  private hazirIndeks = -1;          // o oynatıcıya yüklenen tepki
  private bitis?: ReturnType<typeof setTimeout>;
  constructor(private degisti: (caliyor: boolean) => void) {
    try { if (SIRA_DOSYASI.exists) this.d = JSON.parse(SIRA_DOSYASI.textSync()); } catch {}
    this.duzelt();
  }

  // sıra bitti ya da cümle sayısı değişti → yeni karışık sıra (servisteki siradaki_tepki ile aynı)
  private duzelt() {
    const n = DOKUNMA_SESLERI.length;
    if (this.d.adet === n && Array.isArray(this.d.sira) && this.d.i < this.d.sira.length) return;
    const onceki = this.d.sira?.length ? this.d.sira[this.d.sira.length - 1] : undefined;
    const sira = Array.from({ length: n }, (_, k) => k);
    for (let k = n - 1; k > 0; k--) { const j = Math.floor(Math.random() * (k + 1)); [sira[k], sira[j]] = [sira[j], sira[k]]; }
    if (onceki !== undefined && sira[0] === onceki) sira.push(sira.shift()!);
    this.d = { sira, i: 0, adet: n };
  }

  // sıradaki tepkiyi boştaki oynatıcıya önceden yükle
  hazirla() {
    if (!DOKUNMA_SESLERI.length) return;
    // keepAudioSessionActive: expo-audio varsayılan olarak çalma "bitti" (ya da pause) olayından ~100 ms sonra
    // iOS ses oturumunu kapatıyor. AVPlayer "bitti"yi ses donanımdan çıkmadan verdiği için (hoparlörde onlarca ms,
    // Bluetooth'ta 150-300 ms gecikme) tepkinin son hecesi kesiliyordu. Bu oynatıcılar oturumu kapatmaz
    // (uygulama önde zaten oturumu açık tutuyor); dosyaların sonunda ayrıca 0,5 sn sessizlik payı var.
    if (!this.oyuncular.length) this.oyuncular = [0, 1].map(() => createAudioPlayer(null, { keepAudioSessionActive: true }));
    const k = this.d.sira[this.d.i];
    if (k === this.hazirIndeks) return;
    const o = this.oyuncular[this.hazir];
    o.pause();                        // replace() çalan oynatıcıda yeni sesi hemen çalar
    o.replace(DOKUNMA_SESLERI[k].ses);
    this.hazirIndeks = k;
  }

  /** Sıradaki tepkiyi verir; sesli ise hemen çalar (öncekini keser). */
  dokun(sesli: boolean): string {
    if (!DOKUNMA_SESLERI.length) return '';
    this.duzelt();
    const k = this.d.sira[this.d.i];
    const t = DOKUNMA_SESLERI[k];
    if (sesli) {
      this.hazirla();                 // normalde k zaten yüklü; değilse (ilk dokunuş vb.) şimdi yükler
      this.sustur(false);
      this.oyuncular[this.hazir].play();
      this.degisti(true);
      this.bitis = setTimeout(() => this.degisti(false), t.sure * 1000);
      this.hazir = 1 - this.hazir;
      this.hazirIndeks = -1;
    }
    this.d.i++;
    try { SIRA_DOSYASI.write(JSON.stringify(this.d)); } catch {}
    this.duzelt();
    if (sesli || this.oyuncular.length) this.hazirla();
    return t.metin;
  }

  sustur(bildir = true) {
    clearTimeout(this.bitis);
    this.oyuncular.forEach((o, i) => { if (i !== this.hazir) o.pause(); });
    if (bildir) this.degisti(false);
  }
}
