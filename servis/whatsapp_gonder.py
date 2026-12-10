#!/usr/bin/env python3
"""Tek kişiye kısa, zararsız WhatsApp mesajını Mac'teki WhatsApp Desktop'tan GERÇEKTEN gönderir (CarPlay onaylı akış).
kullanım: whatsapp_gonder.py "<kişi adı>" <metin dosyası> [--numara N] [--deneme] [--deneme-ac]
  --deneme     : hiçbir şey açmaz/göndermez; kişi eşleşmesini ve içerik kontrolünü yapıp ne yapacağını söyler.
  --deneme-ac  : sohbeti açar, metni yazı kutusuna koyar ve doğrular, sonra kutuyu TEMİZLER; Enter'a basmaz.
Güvenlik:
  * Kişi Mac Kişiler'de TEK ve NET eşleşmeli (tam ad ya da adın tüm kelimeleri), tek cep numarası olmalı. Birden fazla
    aday, benzerlik tahmini, numarasız kart, birden fazla farklı numara → GÖNDERMEZ (çıkış kodu 3).
  * İçerik: en fazla 300 karakter, bağlantı/e-posta/uzun rakam dizisi/para-ödeme-şifre sözcükleri yok → GÖNDERMEZ (kod 4).
  * Yalnız numaraya giden bire bir sohbet (whatsapp://send?phone=...): grup/toplu gönderim yok, dosya yok.
  * Ekran kilitliyse ya da yazı kutusundaki metin bizimkiyle birebir aynı değilse GÖNDERMEZ (kod 5).
  * Gönderdikten sonra sohbet içinden "Mesajınız, <metin>, <zaman>, X adlı kişiye gönderildi" satırını arar.
    Çıkış: 0 gönderildi ve doğrulandı, 6 Enter'a basıldı ama doğrulanamadı (dürüstçe söyle)."""
import argparse, json, re, subprocess, sys, time, unicodedata
from pathlib import Path
from urllib.parse import quote

S = Path(__file__).resolve().parent
sys.path.insert(0, str(S))
from whatsapp_taslak import kisiler_al, numara_duzelt, sade  # noqa: E402

GUNLUK = S / "whatsapp_gonderilen.jsonl"
AZAMI = 300
YASAK_ICERIK = re.compile(
    r"(https?://|www\.|\.com\b|\.net\b|[\w.+-]+@[\w-]+\.|\b\d[\d\s]{8,}\d\b|iban|\btr\d{2}\b|havale|\beft\b|"
    r"ödeme|odeme|öde\b|ode\b|para\b|parayı|parayi|borç|borc|\btl\b|₺|\$|€|lira|dolar|euro|kart\b|kredi|şifre|sifre|"
    r"parola|kod\b|kodu|onay kodu|pin\b|hesap no|hesap numara|tc kimlik|kimlik no|adres)", re.I)

AX_OKU = r"""
function run(argv) {
  var se = Application("System Events");
  var p = se.processes.byName("WhatsApp");
  var sonuc = {on: false, baslik: "", kutu: null, mesajlar: [], sohbet: ""};
  try { sonuc.on = p.frontmost(); } catch (e) {}
  var w; try { w = p.windows[0]; w.role(); } catch (e) { return JSON.stringify(sonuc); }
  function gez(e, d) {
    if (d > 60) return;
    var r = "", ds = "";
    try { r = e.role(); } catch (x) {}
    try { ds = e.description() || ""; } catch (x) {}
    if (/Sohbetler listesi|^koleksiyon$/.test(ds)) return;   // kenar çubuğunu gezme (yavaş ve gereksiz)
    if (r == "AXTextArea" && /Mesaj oluştur/.test(ds)) { try { var v = e.value(); sonuc.kutu = v == null ? "" : String(v); } catch (x) { sonuc.kutu = ""; } return; }
    if (r == "AXGroup" && /ile olan sohbetteki mesajlar/.test(ds)) {
      sonuc.sohbet = ds;
      var c = []; try { c = e.uiElements(); } catch (x) {}
      for (var j = 0; j < c.length; j++) { var cd = ""; try { cd = c[j].description() || ""; } catch (x) {}
        if (/^\W*(Mesajınız|Senin)[ ,]/.test(cd)) sonuc.mesajlar.push(cd); }
      return;
    }
    var k = []; try { k = e.uiElements(); } catch (x) {}
    for (var i = 0; i < k.length; i++) gez(k[i], d + 1);
  }
  gez(w, 0);
  return JSON.stringify(sonuc);
}
"""


def ax_oku():
    r = subprocess.run(["osascript", "-l", "JavaScript", "-e", AX_OKU], capture_output=True, text=True, timeout=60)
    if r.returncode != 0:
        raise RuntimeError("WhatsApp ekranı okunamadı (Erişilebilirlik izni?): " + r.stderr.strip()[:200])
    return json.loads(r.stdout)


def temiz(t):
    """Yön işaretleri ve fazla boşluklardan arındırılmış, karşılaştırılabilir metin."""
    t = re.sub(r"[‎‏‪-‮⁦-⁩]", "", t or "")
    return " ".join(unicodedata.normalize("NFC", t).split())


def ekran_kilitli():
    r = subprocess.run(["ioreg", "-n", "Root", "-d1"], capture_output=True, text=True, timeout=20)
    return '"CGSSessionScreenIsLocked"=Yes' in r.stdout


def cep_numaralari(tel):
    """Kişinin farklı numaraları (normalize). Cep etiketli varsa yalnız onlar."""
    cep = [t for t in tel if re.search(r"mobile|cep|iphone|cell", t.get("l") or "", re.I)] or tel
    return sorted({n for n in (numara_duzelt(t["v"]) for t in cep) if n})


def kisi_kesin(sorgu, veri):
    """(ad, numara, hata). Yalnız tam ad ya da tüm kelimelerin tam kelime olarak geçtiği TEK kişi kabul edilir."""
    q = sade(sorgu); kel = q.split()
    if not kel: return None, "", "kişi adı boş"
    tam = [k for k in veri["kisiler"] if sade(k["ad"]) == q]
    adaylar = tam or [k for k in veri["kisiler"] if sade(k["ad"]) and all(w in sade(k["ad"]).split() for w in kel)]
    if not adaylar:
        return None, "", f"'{sorgu}' Kişiler'de net bulunamadı"
    numarali = [(k["ad"], cep_numaralari(k["tel"])) for k in adaylar]
    numarali = [(a, n) for a, n in numarali if n]
    farkli = {n for _, ns in numarali for n in ns}
    if len(adaylar) > 1 and len(farkli) != 1:
        return None, "", "birden fazla aday var: " + ", ".join(k["ad"] for k in adaylar[:5])
    if not numarali:
        return None, "", f"'{adaylar[0]['ad']}' kartında numara yok"
    if len(farkli) > 1:
        return None, "", f"'{numarali[0][0]}' kartında birden fazla numara var"
    return numarali[0][0], farkli.pop(), ""


def icerik_kontrol(metin):
    if not metin: return "metin boş"
    if len(metin) > AZAMI: return f"metin çok uzun ({len(metin)} karakter, sınır {AZAMI})"
    if metin.count("\n") > 3: return "metin çok satırlı"
    m = YASAK_ICERIK.search(metin)
    if m: return f"metin CarPlay'den gönderilemeyecek içerik barındırıyor ('{m.group(0)}')"
    return ""


def gunluge(kayit):
    kayit["zaman"] = time.strftime("%Y-%m-%d %H:%M:%S")
    with GUNLUK.open("a") as f:
        f.write(json.dumps(kayit, ensure_ascii=False) + "\n")


def maske(n):
    return ("+" + n[:2] + "…" + n[-2:]) if n else ""


def bitir(kod, mesaj, kayit=None):
    print(mesaj)
    if kayit is not None:
        kayit.update(sonuc=kod, mesaj=mesaj); gunluge(kayit)
    sys.exit(kod)


def kutu_bekle(metin, sure=15):
    son = None
    for _ in range(sure * 2):
        time.sleep(0.5)
        try: son = ax_oku()
        except Exception: continue
        if son.get("kutu") is not None and temiz(son["kutu"]) == temiz(metin):
            return son
    return son


def main():
    a = argparse.ArgumentParser()
    a.add_argument("kisi")
    a.add_argument("metin_dosyasi")
    a.add_argument("--numara", help="numarayı elle ver (yine de Kişiler'de bu numaralı TEK kişi aranır)")
    a.add_argument("--deneme", action="store_true", help="kuru çalıştırma: hiçbir şey açma/gönderme")
    a.add_argument("--deneme-ac", action="store_true", help="sohbeti aç, metni koy, doğrula, kutuyu temizle; gönderme")
    g = a.parse_args()
    if sys.platform != "darwin": sys.exit("whatsapp_gonder.py yalnız Mac'te çalışır (WhatsApp Desktop + Kişiler).")
    metin = Path(g.metin_dosyasi).expanduser().read_text().strip()

    hata = icerik_kontrol(metin)
    if hata: bitir(4, f"GÖNDERİLMEDİ: {hata}. Taslak aracını kullan ya da bilgisayar başında gönder.")

    try: veri = kisiler_al()
    except Exception as e: bitir(3, f"GÖNDERİLMEDİ: Kişiler okunamadı ({e}).")
    if g.numara:
        n = numara_duzelt(g.numara)
        sahip = [k["ad"] for k in veri["kisiler"] if n and n in cep_numaralari(k["tel"])]
        if len(sahip) != 1:
            bitir(3, "GÖNDERİLMEDİ: bu numara Kişiler'de tek bir kişiye ait değil; kişiyi netleştir.")
        ad, numara = sahip[0], n
    else:
        ad, numara, hata = kisi_kesin(g.kisi, veri)
        if hata: bitir(3, f"GÖNDERİLMEDİ: {hata}. Kişiyi sesle netleştir ya da taslağa düş (whatsapp_taslak.py).")

    print(f"Kişi: {ad} ({maske(numara)}). Metin ({len(metin)} karakter): {metin}")
    if g.deneme:
        kilit = "kilitli" if ekran_kilitli() else "açık"
        wa = subprocess.run(["pgrep", "-x", "WhatsApp"], capture_output=True).returncode == 0
        bitir(0, f"DENEME: gönderilmedi. Mac ekranı {kilit}, WhatsApp {'açık' if wa else 'kapalı (açılır)'}; "
                 f"gerçek çalıştırmada {ad} kişisine bu metin gönderilecekti.")
    if ekran_kilitli():
        bitir(5, "GÖNDERİLMEDİ: Mac ekranı kilitli. Taslağa düş (whatsapp_taslak.py).")

    kayit = {"kisi": ad, "numara": maske(numara), "uzunluk": len(metin), "deneme_ac": g.deneme_ac}
    oncesi = []
    try: oncesi = ax_oku().get("mesajlar", [])
    except Exception: pass
    subprocess.run(["open", f"whatsapp://send?phone={numara}&text={quote(metin, safe='')}"], check=False)
    durum = kutu_bekle(metin)
    if not durum or durum.get("kutu") is None or temiz(durum["kutu"]) != temiz(metin):
        bitir(5, "GÖNDERİLMEDİ: WhatsApp sohbeti açıldı ama yazı kutusundaki metin doğrulanamadı "
                 "(eski taslak ya da farklı sohbet olabilir). Bilgisayar başında bak.", kayit)
    sohbet = temiz(durum.get("sohbet", "")).replace(" ile olan sohbetteki mesajlar", "")
    kayit["sohbet"] = sohbet
    oncesi = durum.get("mesajlar", [])
    subprocess.run(["osascript", "-e", 'tell application "WhatsApp" to activate'], check=False)
    time.sleep(0.8)

    if g.deneme_ac:
        # Kutuyu temizle (Cmd+A, Sil), Enter'a BASMA.
        subprocess.run(["osascript", "-e", 'tell application "System Events" to tell process "WhatsApp"\n'
                        'keystroke "a" using command down\nkey code 51\nend tell'], check=False)
        time.sleep(1)
        son = ax_oku()
        bos = temiz(son.get("kutu") or "") == ""
        if son.get("mesajlar"): print("Son giden mesaj satırı örneği: " + temiz(son["mesajlar"][-1])[:120])
        bitir(0 if bos else 6, f"DENEME-AÇ: '{sohbet}' sohbeti açıldı, metin kutuda doğrulandı, gönderilmedi; kutu "
                               + ("temizlendi." if bos else "TEMİZLENEMEDİ, elle sil!"), kayit)

    # Gerçek gönderim: yalnız WhatsApp öndeyse Enter.
    if not ax_oku().get("on"):
        bitir(5, "GÖNDERİLMEDİ: WhatsApp öne gelmedi, Enter'a basılmadı. Metin kutuda bekliyor.", kayit)
    subprocess.run(["osascript", "-e", 'tell application "System Events" to tell process "WhatsApp" to key code 36'],
                   check=False)
    hedef = temiz(metin)[:40]
    durum_s, son_an = "", time.time() + 45
    while time.time() < son_an:
        time.sleep(1)
        try: son = ax_oku()
        except Exception: continue
        yeni = [m for m in son.get("mesajlar", []) if m not in oncesi or son["mesajlar"].count(m) > oncesi.count(m)]
        uygun = [temiz(m) for m in yeni if hedef in temiz(m)]
        if uygun and temiz(son.get("kutu") or "") == "":
            durum_s = uygun[-1]
            d = re.search(r"(gönderildi|teslim edildi|okundu|iletildi)", durum_s, re.I)
            if d:
                bitir(0, f"GÖNDERİLDİ ve doğrulandı: {sohbet} sohbetinde mesaj görünüyor ({d.group(1)}).", kayit)
    if durum_s:
        bitir(6, "Enter'a basıldı, mesaj sohbette görünüyor ama 'gönderildi' işareti henüz yok. "
                 "Bağlantı bekliyor olabilir.", kayit)
    bitir(6, "Enter'a basıldı ama mesajın gittiği ekrandan DOĞRULANAMADI. Bilgisayar başında kontrol et.", kayit)


if __name__ == "__main__":
    main()
