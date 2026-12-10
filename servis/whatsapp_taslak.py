#!/usr/bin/env python3
"""WhatsApp taslağını telefona gönderir (ASLA kendisi mesaj göndermez).
kullanım: whatsapp_taslak.py <kişi adı | numara | ben | -> <metin dosyası> [--numara N]
  kişi adı: Mac Kişiler'de aranır (bulunamazsa numarasız devam eder); "ben": kendi kartın (Notlarım sohbeti);
  "-": numarasız (WhatsApp'ta kişi seçilir).
https://wa.me/<numara>?text=<metin> bağlantısı üretir ve Paşam telefon sohbetine "WhatsApp'ta aç" düğmesi olarak
yollar. Kullanıcı dokununca WhatsApp o sohbette mesaj yazılı açılır; göndermeyi kullanıcı kendisi yapar."""
import argparse, difflib, json, re, subprocess, sys, time, unicodedata, uuid
from pathlib import Path
from urllib.parse import quote

S = Path(__file__).resolve().parent
YENI = S / "baglantilar" / "yeni"

JXA = r"""
var C = Application("Contacts");
var adlar = C.people.name(), degerler = C.people.phones.value(), etiketler = C.people.phones.label();
var ben = null;
try { var m = C.myCard(); ben = {ad: m.name(), tel: m.phones().map(function (p) { return {v: p.value(), l: p.label()}; })}; } catch (e) {}
JSON.stringify({ben: ben, kisiler: adlar.map(function (a, i) {
  return {ad: a, tel: degerler[i].map(function (v, j) { return {v: v, l: etiketler[i][j]}; })};
})});
"""


def sade(t):
    t = (t or "").replace("ı", "i").replace("İ", "i").casefold()
    t = unicodedata.normalize("NFKD", t)
    return " ".join("".join(c for c in t if not unicodedata.combining(c)).split())


def numara_duzelt(n):
    """wa.me biçimi: yalnız rakam, ülke koduyla, + olmadan (Türkiye varsayılan)."""
    r = re.sub(r"\D", "", n or "")
    if r.startswith("00"): r = r[2:]
    elif r.startswith("0") and len(r) == 11: r = "90" + r[1:]
    elif len(r) == 10 and r.startswith("5"): r = "90" + r
    return r if len(r) >= 10 else ""


def cep_sec(tel):
    if not tel: return ""
    puan = lambda t: 2 if re.search(r"mobile|cep|iphone|cell", t.get("l") or "", re.I) else 0
    return max(tel, key=puan)["v"]


def kisiler_al():
    if sys.platform != "darwin": raise RuntimeError("Rehber yalnız Mac'te okunabiliyor")
    r = subprocess.run(["osascript", "-l", "JavaScript", "-e", JXA], capture_output=True, text=True, timeout=60)
    if r.returncode != 0:
        raise RuntimeError(r.stderr.strip() or "Kişiler okunamadı")
    return json.loads(r.stdout)


def kisi_bul(sorgu, veri):
    """(ad, numara, adaylar) döner. Tam ad > tüm kelimeler içinde > benzerlik."""
    q = sade(sorgu); kelimeler = q.split()
    adaylar = []
    for k in veri["kisiler"]:
        ad = sade(k["ad"])
        if not ad: continue
        if ad == q: p = 3
        elif all(w in ad.split() for w in kelimeler): p = 2.5
        elif all(w in ad for w in kelimeler): p = 2
        else:
            p = difflib.SequenceMatcher(None, q, ad).ratio()
            if p < 0.75: continue
        adaylar.append((p, k))
    adaylar.sort(key=lambda x: -x[0])
    telefonlu = [(p, k) for p, k in adaylar if k["tel"]]
    if not telefonlu:
        return (adaylar[0][1]["ad"] if adaylar else None), "", [k["ad"] for _, k in adaylar[:5]]
    p, k = telefonlu[0]
    return k["ad"], cep_sec(k["tel"]), [x["ad"] for _, x in telefonlu[:5]]


def main():
    a = argparse.ArgumentParser()
    a.add_argument("kisi", help="kişi adı, numara, 'ben' ya da '-' (numarasız)")
    a.add_argument("metin_dosyasi")
    a.add_argument("--numara", help="numarayı elle ver (Kişiler'e bakılmaz)")
    g = a.parse_args()
    metin = Path(g.metin_dosyasi).expanduser().read_text().strip()
    if not metin: sys.exit("metin dosyası boş")

    kisi_adi, ham, adaylar, not_ = g.kisi, "", [], ""
    if g.numara:
        ham = g.numara
    elif g.kisi.strip() == "-":
        kisi_adi = ""
    elif re.fullmatch(r"[\d\s+()\-]{10,}", g.kisi.strip()):
        ham, kisi_adi = g.kisi, ""
    else:
        try:
            veri = kisiler_al()
            if sade(g.kisi) in ("ben", "kendim", "notlarim"):
                b = veri.get("ben") or {}
                kisi_adi, ham = (b.get("ad") or "Ben") + " (Notlarım)", cep_sec(b.get("tel"))
            else:
                bulunan, ham, adaylar = kisi_bul(g.kisi, veri)
                kisi_adi = bulunan or g.kisi
        except Exception as e:
            not_ = f"Kişiler'e bakılamadı ({e}); numarasız devam."
    numara = numara_duzelt(ham)
    if not numara and kisi_adi and not not_:
        not_ = f"'{g.kisi}' için Kişiler'de numara bulunamadı; WhatsApp'ta kişiyi sen seçeceksin."
    url = (f"https://wa.me/{numara}" if numara else "https://wa.me/") + "?text=" + quote(metin, safe="")

    kimlik = uuid.uuid4().hex[:12]
    oge = {"id": kimlik, "tur": "whatsapp", "kisi": kisi_adi or "", "numara": numara, "url": url, "metin": metin,
           "not": not_, "zaman": int(time.time())}
    YENI.mkdir(parents=True, exist_ok=True)
    gecici = YENI / f".{kimlik}.json"
    gecici.write_text(json.dumps(oge, ensure_ascii=False))
    gecici.rename(YENI / f"{kimlik}.json")
    kime = kisi_adi or "kişi seçilecek"
    print(f"WhatsApp taslağı telefona gönderildi → {kime}" + (f" (+{numara})" if numara else " (numarasız)"))
    if len(adaylar) > 1: print("Benzer kişiler: " + ", ".join(adaylar[1:]))
    if not_: print(not_)
    print("Mesaj otomatik GÖNDERİLMEDİ: kullanıcı telefonda 'WhatsApp'ta aç'a dokunup kendisi gönderecek.")


if __name__ == "__main__":
    main()
