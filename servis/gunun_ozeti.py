#!/usr/bin/env python3
"""Günün özeti için yerel kaynakları tek seferde toplar (salt okuma; hiçbir şeye yazmaz).

CarPlay bağlanınca Paşam "günün özetini geçeyim mi?" diye sorar; patron "evet" derse bu betiği çalıştırır,
çıktıyı Gmail (önemli/okunmamış mailler, bugünkü davetler) ile birleştirip 4-5 kısa cümleyle söyler.

  gunun_ozeti.py            kısa metin (Paşam için)
  gunun_ozeti.py --json     aynı bilgi JSON

Kaynaklar: iş defteri (isler.py: onay bekleyen + açık), araba bakım defteri (araba.py: geçen/bugün/yaklaşan),
Not defteri (bekleyen/yapılan notlar) ve rutin/hazir'da onay bekleyen hazır işler.
Kendi kaynağını eklemek için KAYNAKLAR'a bir işlev ve metin()'e bir satır ekle.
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


def _hazir():
    d = KOK / "rutin" / "hazir"
    sinir = time.time() - 2 * 86400
    l = sorted((p for p in d.glob("*.md") if p.stat().st_mtime >= sinir), key=lambda p: -p.stat().st_mtime)
    return {"sayi": len(l), "adlar": [p.stem for p in l[:4]]}


KAYNAKLAR = {"isler": _isler, "araba": _araba, "notlar": _notlar, "hazir": _hazir}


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
    h = s["hazir"]
    if "hata" not in h and h["sayi"]:
        out.append(f"Onaya hazır bekleyen iş dosyası (son 2 gün): {h['sayi']} ({', '.join(h['adlar'])}).")
    return "\n".join(out)


if __name__ == "__main__":
    s = topla()
    print(json.dumps(s, ensure_ascii=False, indent=1) if "--json" in sys.argv else metin(s))
