// Paşam Windows paneli: servise (ws://127.0.0.1:47800) Mac uygulamasıyla AYNI mesajlarla bağlanır.
// Mac'teki Model sınıfının (uygulama/main.swift) karşılığı: durum, ses seviyesi, sohbet, seçenek düğmeleri, sıra.
import { Robot, durumRengiCss } from './kafa.js';

const PORT = new URLSearchParams(location.search).get('port') || '47800';
const $ = (id) => document.getElementById(id);
// pywebview yoksa (tarayıcıda deneme) boş api
const api = () => (window.pywebview && window.pywebview.api) || new Proxy({}, { get: () => async () => null });

const durumlar = {
  baglaniyor: 'Uyanıyor…', dinliyor: 'Dinliyorum, söyle…', yaziya_ceviriyor: 'Ne dedin, bakıyorum…',
  dusunuyor: 'Düşünüyorum…', konusuyor: 'Konuşuyor',
};
const m = {
  durum: 'baglaniyor', seviye: 0, sessiz: false, acik: false, bilgi: '', mesajlar: [],
  cevapIndeks: null, cevapOfset: 0, sonCevap: '', bakis: null,
};
let ws = null, bilgiZamani = null, sonServisDenemesi = 0;

// ---------------- bağlantı ----------------
function baglan() {
  ws = new WebSocket(`ws://127.0.0.1:${PORT}`);
  ws.onmessage = (e) => { try { isle(JSON.parse(e.data)); } catch (h) { console.error(h); } };
  ws.onclose = () => {
    m.durum = 'baglaniyor'; ciz();
    if (Date.now() - sonServisDenemesi > 8000) { sonServisDenemesi = Date.now(); api().servis_baslat(); }
    setTimeout(baglan, 1000);
  };
}
export function gonder(o) { if (ws && ws.readyState === WebSocket.OPEN) ws.send(JSON.stringify(o)); }

function isle(o) {
  switch (o.tip) {
    case 'durum': m.durum = o.durum || m.durum; if (m.durum === 'dinliyor') bilgiGoster(''); break;
    case 'kota': kota(o.haftalik); break;
    case 'sessiz': m.sessiz = !!o.acik; break;
    case 'seviye': m.seviye = Number(o.deger) || 0; return;
    case 'secenekler': secenekler(o.secenekler || []); break;
    case 'sira': sira(o.liste || []); break;
    case 'kullanici': secenekler([]); ekle('ben', o.metin || ''); m.cevapIndeks = null; m.cevapOfset = 0; m.sonCevap = ''; break;
    case 'cevap': {
      const tam = o.metin || ''; m.sonCevap = tam;
      const parca = tam.slice(m.cevapOfset).trim();
      if (!parca) break;
      if (m.cevapIndeks != null && m.mesajlar[m.cevapIndeks]) { m.mesajlar[m.cevapIndeks].metin = parca; mesajlariCiz(); }
      else { ekle('o', parca); m.cevapIndeks = m.mesajlar.length - 1; }
      break;
    }
    case 'bilgi': bilgiGoster(o.metin || ''); ekle('bilgi', o.metin || ''); m.cevapIndeks = null; m.cevapOfset = m.sonCevap.length; break;
    case 'bitti':
      if (!m.acik && m.sonCevap) api().bildir('Paşam', m.sonCevap.slice(0, 200));
      m.cevapIndeks = null; m.cevapOfset = 0; m.sonCevap = ''; break;
    case 'gecmis':
      m.mesajlar = (o.mesajlar || []).map((x) => ({ tur: x.tur === 'medya' ? 'o' : (x.tur || 'o'), metin: x.metin || '' }));
      m.cevapIndeks = null; m.cevapOfset = 0; m.sonCevap = ''; mesajlariCiz(); break;
    case 'medya': {
      const ad = (o.oge && o.oge.ad) || 'dosya';
      ekle(o.oge && o.oge.kimden === 'ben' ? 'ben' : 'o', o.oge && o.oge.kimden === 'ben' ? `Dosya: ${ad} (telefondan)` : `Dosya telefona gönderildi: ${ad}`);
      break;
    }
    case 'ajanlar': { const a = o.adlar || []; $('bilgi').textContent = a.length ? `${a.length} ajan çalışıyor: ${a.slice(0, 2).join(', ')}` : ''; break; }
    case 'ortam': bilgiGoster(o.metin || ''); break;
    case 'ortam_yorum': ekle('o', o.metin || ''); bilgiGoster(o.metin || ''); break;
    case 'ozet': ekle('o', `${o.baslik || 'Oturum'}: ${o.metin || ''}`); bilgiGoster(o.metin || ''); break;
    case 'hata': ekle('hata', o.metin || ''); break;
    default: break;
  }
  ciz();
}

// ---------------- görünüm ----------------
function ciz() {
  document.documentElement.style.setProperty('--renk', durumRengiCss(m.durum));
  $('durumYazi').textContent = m.bilgi || durumlar[m.durum] || 'Tıkla, konuş';
  $('mik').classList.toggle('aktif', m.durum === 'dinliyor');
  $('sesYolu').setAttribute('d', m.sessiz
    ? 'M16.5 12 19 9.5 17.6 8.1 15 10.6 12.5 8.1 11 9.5l2.5 2.5-2.5 2.5 1.4 1.4 2.6-2.5 2.5 2.5 1.4-1.4zM3 9v6h4l5 5V4L7 9H3z'
    : 'M3 9v6h4l5 5V4L7 9H3zm13.5 3A4.5 4.5 0 0 0 14 8v8a4.5 4.5 0 0 0 2.5-4z');
  $('iptal').classList.toggle('gizli', !['dinliyor', 'yaziya_ceviriyor', 'dusunuyor', 'konusuyor'].includes(m.durum));
}
function bilgiGoster(metin) {
  m.bilgi = metin; clearTimeout(bilgiZamani);
  if (metin) bilgiZamani = setTimeout(() => { m.bilgi = ''; ciz(); }, 5000);
  ciz();
}
function ekle(tur, metin) { m.mesajlar.push({ tur, metin }); if (m.mesajlar.length > 300) m.mesajlar.shift(); mesajlariCiz(); }
function mesajlariCiz() {
  const k = $('mesajlar'); const altta = k.scrollHeight - k.scrollTop - k.clientHeight < 40;
  k.replaceChildren(...m.mesajlar.map((x) => { const d = document.createElement('div'); d.className = `mesaj ${x.tur}`; d.textContent = x.metin; return d; }));
  if (altta) k.scrollTop = k.scrollHeight;
}
function secenekler(liste) {
  $('secenekler').replaceChildren(...liste.map((s) => {
    const b = document.createElement('button'); b.textContent = s;
    b.onclick = () => { secenekler([]); gonder({ tip: 'yaz', metin: s, kaynak: 'mac' }); };
    return b;
  }));
}
function sira(liste) {
  $('sira').replaceChildren(...liste.map((x) => {
    const d = document.createElement('span'); d.className = 'siraOge'; d.textContent = `Sırada: ${x.metin}`;
    const sil = document.createElement('b'); sil.textContent = '×'; sil.title = 'Sıradan çıkar';
    sil.onclick = () => gonder({ tip: 'sira_iptal', id: x.id }); d.append(sil); return d;
  }));
}
function kota(y) {
  const e = $('kota'); if (typeof y !== 'number') { e.classList.add('gizli'); return; }
  e.classList.remove('gizli'); e.textContent = `%${Math.round(y)}`;
  e.style.color = y >= 80 ? '#ff5c5c' : y >= 50 ? '#ffa33b' : '#4dd17d';
}

// ---------------- dokunma tepkileri (kurulumda üretilen hazır sesler; servisi beklemez) ----------------
const dokunma = { liste: [], sira: [], i: 0, ses: null, analiz: null, veri: null };
fetch('dokunma/liste.json').then((r) => r.json()).then((j) => { dokunma.liste = j.tepkiler || []; }).catch(() => {});
function dokunmaCal() {
  if (!dokunma.liste.length) return '';
  if (dokunma.i >= dokunma.sira.length) {   // karışık sıra; hepsi bitmeden tekrar yok
    const son = dokunma.sira[dokunma.sira.length - 1];
    dokunma.sira = dokunma.liste.map((_, i) => i).sort(() => Math.random() - 0.5);
    if (dokunma.sira[0] === son && dokunma.sira.length > 1) dokunma.sira.push(dokunma.sira.shift());
    dokunma.i = 0;
  }
  const t = dokunma.liste[dokunma.sira[dokunma.i++]];
  if (!m.sessiz) {
    try {
      dokunma.ses?.pause();
      const a = new Audio(`dokunma/${t.dosya}`); dokunma.ses = a;
      const ctx = dokunma.ctx || (dokunma.ctx = new AudioContext());
      const kaynak = ctx.createMediaElementSource(a); const an = ctx.createAnalyser(); an.fftSize = 512;
      kaynak.connect(an); an.connect(ctx.destination); dokunma.analiz = an; dokunma.veri = new Float32Array(an.fftSize);
      a.onended = () => { dokunma.analiz = null; };
      a.play().catch(() => {});
    } catch { /* ses çalınamadı: yalnız yazı */ }
  }
  return t.metin;
}
function dokunmaSeviyesi() {
  if (!dokunma.analiz) return null;
  dokunma.analiz.getFloatTimeDomainData(dokunma.veri);
  let t = 0; for (const v of dokunma.veri) t += v * v;
  return Math.min(1, Math.sqrt(t / dokunma.veri.length) * 4);
}

// ---------------- etkileşim ----------------
const robot = new Robot($('kafa'));
robot.boyutla($('kafa').clientWidth, $('kafa').clientHeight);
$('kafa').onclick = () => {
  robot.irk(performance.now() / 1000);
  if (m.durum === 'bekliyor') { const t = dokunmaCal(); if (t) bilgiGoster(t); }
  gonder({ tip: 'dokun', yerel: true });
};
$('mik').onclick = () => {
  if (m.durum === 'dinliyor') gonder({ tip: 'dinle_bitir' });
  else if (m.durum === 'dusunuyor' || m.durum === 'yaziya_ceviriyor') bilgiGoster('Daha bitirmedim patron, bekle ya da iptal et.');
  else gonder({ tip: 'dinle_basla' });
};
const acKapa = () => { m.acik = !m.acik; $('panel').classList.toggle('acik', m.acik); $('panel').classList.toggle('kapali', !m.acik);
  api().boyut(m.acik); if (m.acik) setTimeout(() => { $('metin').focus(); mesajlariCiz(); }, 60); };
$('ac').onclick = acKapa;
$('yazilar').onclick = acKapa;
$('iptal').onclick = () => gonder({ tip: 'iptal' });
$('sessiz').onclick = () => { m.sessiz = !m.sessiz; gonder({ tip: 'sessiz', acik: m.sessiz }); ciz(); };
$('kurulum').onclick = () => api().kurulum_ac();
const yaz = () => {
  const t = $('metin').value.trim(); if (!t) return;
  gonder({ tip: 'yaz', metin: t, kaynak: 'mac' }); $('metin').value = ''; $('metin').style.height = '';
};
$('gonder').onclick = yaz;
$('metin').addEventListener('keydown', (e) => { if (e.key === 'Enter' && !e.shiftKey) { e.preventDefault(); yaz(); } });
$('metin').addEventListener('input', (e) => { e.target.style.height = ''; e.target.style.height = `${Math.min(120, e.target.scrollHeight)}px`; });
document.addEventListener('keydown', (e) => { if (e.key === 'Escape' && m.acik) acKapa(); });
// fareye bakma (yalnız fare panelin üstündeyken)
document.addEventListener('mousemove', (e) => {
  const r = $('kafa').getBoundingClientRect();
  m.bakis = { x: Math.max(-1, Math.min(1, (e.clientX - (r.left + r.width / 2)) / 300)),
              y: Math.max(-1, Math.min(1, -(e.clientY - (r.top + r.height / 2)) / 300)) };
});
document.addEventListener('mouseleave', () => { m.bakis = null; });

function kare() {
  const t = performance.now() / 1000;
  const yerel = dokunmaSeviyesi();
  robot.guncelle(m.durum, yerel ?? m.seviye, t, m.bakis);
  requestAnimationFrame(kare);
}
ciz();
baglan();
requestAnimationFrame(kare);
if (new URLSearchParams(location.search).has('acik')) acKapa();   // deneme: sohbet açık başlasın
