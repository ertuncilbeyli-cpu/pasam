// Paşam Windows kurulum penceresi: Mac'teki kurulum sihirbazının (uygulama/kurulum.swift) karşılığı.
// Her adımı sesli anlatır (servis hazırsa Paşam'ın kendi sesiyle, değilse Windows'un sesiyle) ve doğrular.
const $ = (id) => document.getElementById(id);
const api = () => window.pywebview.api;

const ADIMLAR = [
  { id: 'giris', baslik: 'Merhaba patron', dugme: 'Başlayalım',
    neden: "Paşam'ın beyni senin kendi Claude hesabın; sesin ve konuşman bilgisayarında işlenir.",
    anlatim: 'Merhaba patron, ben Paşam. Birkaç ayarı birlikte yapacağız: önce beynimi seçeceğiz, sonra mikrofonu deneyeceğiz, en sonda istersen telefonunu bağlayacağız. Her adımı tek tek anlatacağım; istemediğini atlayabilirsin.' },
  { id: 'model', baslik: 'Beynim: model ve efor', dugme: 'Kaydet',
    neden: "Sohbette Paşam'ın kendi modeli ve düşünme eforu. Sonradan bu pencereden değiştirebilirsin.",
    anlatim: 'Önce beynimi seçelim. Sonnet dengeli seçenek: hem akıllı hem hızlı, çoğu kişiye bu yeter. Opus en akıllısı ama daha yavaş ve kotanı daha çabuk bitirir. Haiku en hızlısı ve en ucuzu, basit sorular için iyidir. Efor ne kadar düşüneceğim demek: düşük hızlı cevap verir, yüksek zor işlerde daha dikkatli olur ama yavaşlar ve daha çok harcar. Ajan açtığımda onların modelini işe göre ben seçerim.' },
  { id: 'mikrofon', baslik: 'Mikrofon', dugme: 'Mikrofonu dene', ayar: 'ms-settings:privacy-microphone',
    neden: 'Konuşarak soru sormak için.',
    anlatim: "Şimdi mikrofonu deneyeceğim. Düğmeye basınca iki saniye boyunca bir şeyler söyle. Ses gelmezse Windows Ayarları'nda Gizlilik, Mikrofon bölümünde masaüstü uygulamalarının mikrofona erişimini aç. Sesin bu bilgisayarda yazıya çevrilir, bir yere kaydedilmez." },
  { id: 'bildirim', baslik: 'Bildirimler', dugme: 'Bildirim gönder', ayar: 'ms-settings:notifications', istegeBagli: true,
    neden: 'Sohbet kapalıyken iş bitince haber vermek için.',
    anlatim: 'Uzun bir iş bittiğinde sana Windows bildirimiyle haber verebilirim. Düğmeye basınca deneme bildirimi göndereceğim. Gelmezse bildirim ayarlarından Paşam ya da Python için bildirimleri aç. İstemezsen atla.' },
  { id: 'tailscale', baslik: 'Telefon bağlantısı (Tailscale)', dugme: "Tailscale'i aç", istegeBagli: true,
    neden: 'Telefon uygulamasının bu bilgisayara her yerden güvenle bağlanması için.',
    anlatim: "Telefonun bu bilgisayara her yerden güvenle bağlanabilsin diye Tailscale kullanıyoruz. Bu ücretsiz bir özel ağ. Önce burada Tailscale'e giriş yap, sonra telefona Tailscale uygulamasını kurup aynı hesapla giriş yap. Ben bağlantıyı görünce telefon için bir karekod hazırlayacağım." },
  { id: 'bitti', baslik: 'Hazırız', dugme: 'Bitir', neden: '',
    anlatim: 'Tamamdır patron, kurulum bitti. Ekranın tepesindeki panelde bana tıklayıp konuşabilirsin. Bu pencereyi panelin Kurulum düğmesiyle yeniden açabilirsin.' },
];

let sira = 0;
const tamam = {};
let ts = {};
let yoklayici = null;
let model = { secim: 'sonnet', efor: 'low', ozel: '' };

const adim = () => ADIMLAR[sira];
const notYaz = (m) => { $('not').textContent = m; };
const konus = (metin) => api().soyle(metin);

function cubuk() {
  $('cubuk').replaceChildren(...ADIMLAR.map((a, i) => {
    const s = document.createElement('span'); s.className = i === sira ? 'simdi' : (tamam[a.id] ? 'tamam' : ''); return s;
  }));
}

function ozelAlan() {
  const k = $('ozel'); k.replaceChildren();
  const a = adim();
  if (a.id === 'model') {
    k.innerHTML = `
      <div class="kutu">
        <label><input type="radio" name="m" value="sonnet"> <b>Sonnet</b> — dengeli, önerilen</label>
        <label><input type="radio" name="m" value="opus"> <b>Opus</b> — en akıllı, yavaş, en çok harcar</label>
        <label><input type="radio" name="m" value="haiku"> <b>Haiku</b> — en hızlı, en ucuz, basit işler</label>
        <label><input type="radio" name="m" value="ozel"> <b>Kendi API'n / başka model</b></label>
        <div class="efor" style="margin-top:10px">
          <label><input type="radio" name="e" value="low"> Düşük</label>
          <label><input type="radio" name="e" value="medium"> Orta</label>
          <label><input type="radio" name="e" value="high"> Yüksek</label>
        </div>
        <p class="kucuk">Düşük: hızlı ve az harcar (günlük sohbet için yeter). Orta: biraz daha düşünür. Yüksek: zor işlerde daha dikkatli ama yavaş ve daha çok token harcar.</p>
        <div id="ozelKutu" class="gizli">
          <input type="text" id="ozelModel" placeholder="Model adı (ör. claude-sonnet-5-5)">
          <input type="password" id="anahtar" placeholder="API anahtarı (boş bırakırsan mevcut giriş kullanılır)" autocomplete="off">
          <input type="text" id="adres" placeholder="Sunucu adresi (isteğe bağlı, Anthropic uyumlu)">
          <p class="kucuk">Anahtar yalnız bu bilgisayarda, Paşam'ın gizli klasörüne yazılır. Paşam Claude Code üzerinde çalışır:
          Codex/OpenAI modelleri doğrudan desteklenmez; Anthropic uyumlu bir aracı sunucu (ör. LiteLLM) adresi verirsen denenebilir.</p>
        </div>
      </div>`;
    k.querySelector(`input[name=m][value="${model.secim}"]`).checked = true;
    k.querySelector(`input[name=e][value="${model.efor}"]`).checked = true;
    $('ozelModel').value = model.ozel;
    const goster = () => $('ozelKutu').classList.toggle('gizli', k.querySelector('input[name=m]:checked').value !== 'ozel');
    k.querySelectorAll('input[name=m]').forEach((r) => { r.onchange = goster; });
    goster();
  } else if (a.id === 'tailscale') {
    const satir = (m, renk) => `<p class="kucuk" style="color:${renk || 'inherit'}">${m}</p>`;
    let h = '<div class="kutu">';
    if (!ts.kurulu) h += satir("1) Tailscale bu bilgisayarda kurulu değil. Düğmeye basınca kurulur (winget).");
    else if (!ts.calisiyor) h += satir('1) Bildirim alanındaki Tailscale simgesinden giriş yap (Google, Microsoft, Apple ya da GitHub hesabınla).');
    else h += satir(`1) Tailscale açık: ${ts.ad || ''}`, '#4dd17d');
    h += satir("2) Telefona Tailscale uygulamasını kur, aynı hesapla giriş yap ve VPN'i aç.");
    h += satir('3) Telefonda Paşam uygulamasını aç ve aşağıdaki karekodu kamerayla okut (ya da kodu kopyalayıp yapıştır).');
    if (ts.svg) h += `<div style="display:flex;gap:14px;align-items:flex-start"><div id="karekod">${ts.svg}</div>
      <div><p class="kucuk">Bağlantı kodu gizlidir; yalnız kendi telefonunda kullan.</p><button id="kopyala">Kodu kopyala</button></div></div>`;
    k.innerHTML = h + '</div>';
    if ($('kopyala')) $('kopyala').onclick = async () => { await api().kodu_kopyala(); notYaz('Kod panoda.'); };
  }
}

function goster() {
  const a = adim();
  $('baslik').textContent = a.baslik;
  $('neden').textContent = a.neden;
  $('anlatim').textContent = a.anlatim;
  $('geri').classList.toggle('gizli', sira === 0);
  $('ayar').classList.toggle('gizli', !a.ayar);
  const ara = a.id !== 'giris' && a.id !== 'bitti';
  $('atla').classList.toggle('gizli', !ara);
  $('atla').textContent = tamam[a.id] ? 'Devam' : (a.istegeBagli ? 'Atla' : 'Sonra');
  $('ana').textContent = a.dugme;
  cubuk(); ozelAlan();
}

async function tazele() {
  const a = adim();
  if (a.id === 'model') { const d = await api().ayar_oku(); tamam.model = !!d.model_secildi; }
  if (a.id === 'tailscale') {
    const yeni = await api().tailscale_durum();
    const degisti = JSON.stringify(yeni) !== JSON.stringify(ts);
    ts = yeni; tamam.tailscale = !!ts.svg;
    if (degisti) { goster(); }
  }
  cubuk();
}

async function ileri() {
  if (adim().id === 'bitti') { await api().kurulum_bitti(); window.close(); return; }
  sira = Math.min(sira + 1, ADIMLAR.length - 1); notYaz(''); await api().kurulum_sira(sira);
  goster(); await tazele(); konus(adim().anlatim);
}

async function iste() {
  const a = adim();
  if (a.id === 'giris' || a.id === 'bitti') return ileri();
  if (a.id === 'model') {
    const secim = document.querySelector('input[name=m]:checked').value;
    const efor = document.querySelector('input[name=e]:checked').value;
    const ozel = secim === 'ozel' ? $('ozelModel').value.trim() : '';
    const sonuc = await api().model_kaydet(secim, efor, ozel, secim === 'ozel' ? $('anahtar').value : '', secim === 'ozel' ? $('adres').value.trim() : '');
    if (secim === 'ozel') $('anahtar').value = '';
    model = { secim, efor, ozel };
    notYaz(sonuc.mesaj); if (sonuc.ok) { tamam.model = true; konus(sonuc.soz); cubuk(); }
    return;
  }
  if (a.id === 'mikrofon') {
    notYaz('Dinliyorum… iki saniye konuş.');
    const r = await api().mikrofon_dene();
    tamam.mikrofon = r.ok; notYaz(r.mesaj); if (r.ok) konus('Tamam, sesin geliyor.');
    cubuk(); return;
  }
  if (a.id === 'bildirim') { await api().bildir('Paşam', 'Deneme bildirimi: bunu görüyorsan tamam.'); tamam.bildirim = true; notYaz('Bildirim gönderildi. Gördüysen Devam de.'); cubuk(); return; }
  if (a.id === 'tailscale') {
    if (!ts.kurulu) { await api().tailscale_kur(); notYaz('Tailscale kuruluyor (ayrı pencerede). Bitince bildirim alanındaki simgeden giriş yap.'); konus("Tailscale'i kuruyorum. Bitince simgesinden giriş yap."); return; }
    if (!ts.calisiyor) { await api().tailscale_ac(); notYaz('Tailscale girişi açıldı. Giriş yapınca ben fark edeceğim.'); return; }
    notYaz('Telefon kapısını açıyorum…');
    const r = await api().kapilari_ac();
    notYaz(r.mesaj); if (r.ok) konus("Tamamdır. Telefonda Paşam'ı açıp karekodu okut."); else if (r.sayfa) konus("Tailscale ayarlarında HTTPS sertifikalarını açman gerekiyor. Açılan sayfada etkinleştir, sonra tekrar bas.");
    ts = {}; await tazele(); return;
  }
}

$('ana').onclick = iste;
$('atla').onclick = ileri;
$('geri').onclick = async () => { if (sira > 0) { sira -= 1; await api().kurulum_sira(sira); notYaz(''); goster(); await tazele(); konus(adim().anlatim); } };
$('dinle').onclick = () => konus(adim().anlatim);
$('ayar').onclick = () => api().ayarlari_ac(adim().ayar);

window.addEventListener('pywebviewready', async () => {
  const d = await api().ayar_oku();
  model = { secim: d.secim || 'sonnet', efor: d.efor || 'low', ozel: d.ozel || '' };
  sira = Math.min(await api().kurulum_sira(null), ADIMLAR.length - 1);
  goster(); await tazele();
  setTimeout(() => konus(adim().anlatim), 1500);
  yoklayici = setInterval(tazele, 2000);
});
