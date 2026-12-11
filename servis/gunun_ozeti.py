#!/usr/bin/env python3
"""Günün özeti için yerel kaynakları tek seferde toplar (salt okuma; hiçbir şeye yazmaz).

Kaynaklara Mac Takvim'i (Google senkron, bugünkü etkinlikler) da dahil.
CarPlay bağlanınca Paşam "günün özetini geçeyim mi?" diye sorar; patron "evet" derse bu betiği çalıştırır,
çıktıyı Gmail (önemli/okunmamış mailler, bugünkü davetler) ile birleştirip 4-5 kısa cümleyle söyler.

  gunun_ozeti.py            kısa metin (Paşam için)
  gunun_ozeti.py --json     aynı bilgi JSON

Kaynaklar: iş defteri (isler.py: onay bekleyen + açık), araba bakım defteri (araba.py: geçen/bugün/yaklaşan),
Not defteri (bekleyen/yapılan notlar), Müzik Dersim son 24 saat destek talepleri + hata raporları
(md_dinleyici.py Firestore salt okuma yoklaması) ve rutin/hazir'da onay bekleyen hazır işler.
Her kaynak ayrı korunur: biri hata verirse "okunamadı" yazılır, ötekiler yine gelir.
"""
import datetime as dt, json, sys, threading, time
from pathlib import Path

KOK = Path(__file__).resolve().parent
sys.path.insert(0, str(KOK))


def _isler():
    import isler
    l = isler.acik_isler()
    onay = [x for x in l if x["durum"] == "onay"]
    return {"acik": len(l), "onay": len(onay), "onay_ornek": [x["aciklama"][:110] for x in onay[:4]],
            "suruyor": len([x for x in l if x["durum"] == "suruyor"])}


def _araba():
    import araba
    uyari = [i for i in araba.isler() if i["asama"] in ("gecti", "bugun", "yaklasiyor")]
    return {"uyari": [araba.is_satiri(i)[:160] for i in uyari[:4]], "sayi": len(uyari)}


def _notlar():
    v = json.loads((KOK / "notlar.json").read_text())
    bekleyen, bugun = [], 0
    gun_basi = time.mktime(dt.date.today().timetuple())
    for b in v.get("basliklar", []):
        for n in b.get("notlar", []):
            if n.get("durum", "bekliyor") != "yapildi":
                bekleyen.append(f"{b.get('ad', '?')}: {str(n.get('metin') or 'medya')[:80]}")
            if (n.get("zaman") or 0) >= gun_basi: bugun += 1
    return {"bekleyen": len(bekleyen), "ornek": bekleyen[:3], "bugun_eklenen": bugun}


def _md():
    import md_dinleyici as md
    sonra = (dt.datetime.now(dt.timezone.utc) - dt.timedelta(hours=24)).strftime("%Y-%m-%dT%H:%M:%SZ")
    try: olaylar = md.olaylari_cek(sonra)
    except Exception:   # ilk çağrıda jeton/ağ bazen bir kez düşüyor: bir kez daha dene
        time.sleep(1); olaylar = md.olaylari_cek(sonra)
    destek_hepsi = [o for o in olaylar if o["tur"] == "destek"]
    # cevaplanmış (durum okundu/kapali ya da yanit var) talepler tek tek sayılmaz, yalnız "cevap verildi" denir
    cevapli = [o for o in destek_hepsi if (o["veri"].get("durum") or "acik") not in ("acik", "yeni", None)]
    destek = [o["ozet"][:120] for o in destek_hepsi if o not in cevapli]
    hata = [o["ozet"][:120] for o in olaylar if o["tur"] == "hata"]
    return {"destek": len(destek), "cevapli": len(cevapli), "destek_ornek": destek[:3], "hata": len(hata), "hata_ornek": hata[:3]}


def _hazir():
    d = KOK / "rutin" / "hazir"
    sinir = time.time() - 2 * 86400
    l = sorted((p for p in d.glob("*.md") if p.stat().st_mtime >= sinir), key=lambda p: -p.stat().st_mtime)
    return {"sayi": len(l), "adlar": [p.stem for p in l[:4]]}


_TAKVIM_AS = '''
set bas to current date
set time of bas to 0
set son to bas + 1 * days
set cikti to ""
tell application "Calendar"
  repeat with k in calendars
    set kad to name of k
    if kad is not "Siri Önerileri" then
      repeat with e in (every event of k whose start date ≥ bas and start date < son)
        set s to start date of e
        set cikti to cikti & (hours of s) & ":" & text -2 thru -1 of ("0" & (minutes of s)) & "|" & (allday event of e) & "|" & (summary of e) & linefeed
      end repeat
    end if
  end repeat
end tell
return cikti
'''


def _takvim():
    import subprocess
    if subprocess.run(["pgrep", "-x", "Calendar"], capture_output=True).returncode:
        subprocess.run(["open", "-g", "-a", "Calendar"], timeout=5); time.sleep(3)   # kapalıysa arka planda aç
    r = subprocess.run(["osascript", "-e", _TAKVIM_AS], capture_output=True, text=True, timeout=11)
    if r.returncode: raise RuntimeError("osascript")
    l = []
    for sat in r.stdout.splitlines():
        p = sat.split("|", 2)
        if len(p) == 3 and p[2].strip():
            l.append(("tüm gün" if p[1] == "true" else p[0]) + " " + p[2].strip()[:80])
    l = sorted(set(l), key=lambda x: (x[0] != "t", x.zfill(90)))
    return {"sayi": len(l), "etkinlik": l[:6]}


KAYNAKLAR = {"takvim": _takvim, "isler": _isler, "araba": _araba, "notlar": _notlar, "md": _md, "hazir": _hazir}


def topla(zaman_asimi=12):
    sonuc = {}

    def calis(ad, f):
        try: sonuc[ad] = f()
        except Exception as e: sonuc[ad] = {"hata": f"{type(e).__name__}"}

    ipler = [threading.Thread(target=calis, args=(a, f), daemon=True) for a, f in KAYNAKLAR.items()]
    for t in ipler: t.start()
    bitis = time.time() + zaman_asimi
    for t in ipler: t.join(max(0.0, bitis - time.time()))
    for a in KAYNAKLAR: sonuc.setdefault(a, {"hata": "zaman aşımı"})
    return sonuc


def metin(s):
    out = []
    k = s["takvim"]
    if "hata" in k: out.append("Takvim okunamadı.")
    elif k["sayi"]:
        out.append(f"Bugünkü takvim: {k['sayi']} etkinlik.")
        for x in k["etkinlik"]: out.append(f"  {x}")
    else: out.append("Bugün takvimde etkinlik yok.")
    i = s["isler"]
    if "hata" in i: out.append("İş defteri okunamadı.")
    else:
        out.append(f"İş defteri: {i['acik']} açık iş, {i['onay']} tanesi patronun onayını bekliyor, {i['suruyor']} sürüyor.")
        for x in i["onay_ornek"]: out.append(f"  onay bekleyen: {x}")
    a = s["araba"]
    if "hata" in a: out.append("Araba defteri okunamadı.")
    elif a["sayi"]:
        out.append(f"Araba: {a['sayi']} bakım uyarısı.")
        for x in a["uyari"]: out.append(f"  {x}")
    else: out.append("Araba: geçen ya da yaklaşan bakım yok (kaydı girilmemiş kalemler sayılmadı).")
    n = s["notlar"]
    if "hata" in n: out.append("Not defteri okunamadı.")
    else:
        out.append(f"Not defteri: {n['bekleyen']} bekleyen not, bugün {n['bugun_eklenen']} not eklendi.")
        for x in n["ornek"]: out.append(f"  {x}")
    m = s["md"]
    if isinstance(m.get("hata"), str): out.append("Müzik Dersim destek/hata kayıtları okunamadı.")
    else:
        if m["destek"]: out.append(f"Müzik Dersim: {m['destek']} destek talebi cevap bekliyor.")
        if m.get("cevapli"): out.append("Müzik Dersim: son 24 saatteki öbür destek taleplerine cevap verildi (tek tek okuma).")
        if m["hata"]: out.append(f"Müzik Dersim son 24 saat: {m['hata']} hata raporu.")
        for x in m["destek_ornek"]: out.append(f"  destek: {x}")
        for x in m["hata_ornek"]: out.append(f"  hata: {x}")
    h = s["hazir"]
    if "hata" not in h and h["sayi"]:
        out.append(f"Onaya hazır bekleyen iş dosyası (son 2 gün): {h['sayi']} ({', '.join(h['adlar'])}).")
    return "\n".join(out)


if __name__ == "__main__":
    s = topla()
    print(json.dumps(s, ensure_ascii=False, indent=1) if "--json" in sys.argv else metin(s))
