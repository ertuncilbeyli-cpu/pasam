#!/usr/bin/env python3
"""Paşam iş defteri: yapılan her iş (Paşam'ın kendi turları + ajanlar) tarih, proje, açıklama ve durumla.
Veri: servis/isler.json (kişisel; açık kaynak depoya girmez).
Durumlar: suruyor (ajan çalışıyor) · bekliyor (yapılacak) · onay (kullanıcı onayı bekliyor) · bitti · birlesti (yinelenen, gizli)

kullanım:
  isler.py ekle "<açıklama>" [--proje P] [--durum bekliyor|suruyor|onay|bitti] [--not "..."]
  isler.py durum <id> <durum> [--not "..."]          (id: #12 ya da 12)
  isler.py not <id> "<ek not>"
  isler.py acik                                        açık işler (bitti olmayan)
  isler.py rapor [--gun N]                             son N günde açılan/değişen işler (varsayılan 1)
  isler.py ara "<kelime>"
  isler.py birlestir <kalan id> <yinelenen id>         yineleneni kalana katar (silmez, 'birlesti' olur)
  isler.py ozet                                        sistem istemindeki kısa açık işler listesi
Ajan başlangıç/bitişleri servis tarafından otomatik yazılır (ajan_basladi / ajan_bitti)."""
import argparse, json, sys, time
from contextlib import contextmanager
from pathlib import Path
try: import fcntl   # Windows'ta yok: kilit atlanır (tek kullanıcı, nadir çakışma)
except ImportError: fcntl = None

KOK = Path(__file__).resolve().parent
DOSYA = KOK / "isler.json"
KILIT = KOK / ".isler.kilit"
DURUMLAR = {"suruyor": "sürüyor", "bekliyor": "bekliyor", "onay": "onay bekliyor", "bitti": "bitti", "birlesti": "birleşti"}
ACIK = ("suruyor", "bekliyor", "onay")
ESANLAM = {"onay_bekliyor": "onay", "onay-bekliyor": "onay", "yapildi": "bitti", "tamam": "bitti", "sürüyor": "suruyor",
           "yapiliyor": "suruyor", "acik": "bekliyor", "birleşti": "birlesti"}


@contextmanager
def _kilitli():
    with open(KILIT, "a") as k:
        fcntl and fcntl.flock(k, fcntl.LOCK_EX)
        try: yield
        finally: fcntl and fcntl.flock(k, fcntl.LOCK_UN)


def _yukle():
    try: return json.loads(DOSYA.read_text())
    except Exception: return {"son_id": 0, "isler": []}


def _kaydet(v):
    gecici = DOSYA.with_suffix(".json.tmp")
    gecici.write_text(json.dumps(v, ensure_ascii=False, indent=1))
    gecici.replace(DOSYA)


def _durum(d):
    d = (d or "").strip().lower()
    d = ESANLAM.get(d, d)
    if d not in DURUMLAR: raise SystemExit(f"bilinmeyen durum: {d} (seçenekler: {', '.join(DURUMLAR)})")
    return d


def _id(s):
    return int(str(s).lstrip("#"))


def _tarih(t): return time.strftime("%d.%m %H:%M", time.localtime(t))


def ekle(aciklama, proje="", durum="bekliyor", not_="", kaynak="paşam", oturum=None):
    with _kilitli():
        v = _yukle()
        v["son_id"] += 1
        simdi = int(time.time())
        x = {"id": v["son_id"], "acilis": simdi, "guncel": simdi, "proje": proje or "", "aciklama": aciklama.strip(),
             "durum": _durum(durum), "kaynak": kaynak, **({"not": not_} if not_ else {}), **({"oturum": oturum} if oturum else {})}
        v["isler"].append(x)
        _kaydet(v)
        return x


def guncelle(kimlik, durum=None, not_=None, ek_not=None):
    with _kilitli():
        v = _yukle()
        x = next((i for i in v["isler"] if i["id"] == kimlik), None)
        if not x: return None
        if durum: x["durum"] = _durum(durum)
        if not_ is not None: x["not"] = not_
        if ek_not: x["not"] = (x.get("not", "") + " | " if x.get("not") else "") + ek_not
        x["guncel"] = int(time.time())
        _kaydet(v)
        return x


def birlestir(kalan, yinelenen):
    with _kilitli():
        v = _yukle()
        a = next((i for i in v["isler"] if i["id"] == kalan), None)
        b = next((i for i in v["isler"] if i["id"] == yinelenen), None)
        if not a or not b or a is b: return None
        b["durum"], b["birlesti"], b["guncel"] = "birlesti", kalan, int(time.time())
        a["not"] = (a.get("not", "") + " | " if a.get("not") else "") + f"#{yinelenen} birleşti: {b['aciklama'][:80]}"
        a["guncel"] = int(time.time())
        _kaydet(v)
        return a


def satir(x, uzun=False):
    s = f"#{x['id']} [{DURUMLAR.get(x['durum'], x['durum'])}] {_tarih(x['acilis'])}"
    if x.get("proje"): s += f" · {x['proje']}"
    s += f" · {x['aciklama']}"
    if uzun and x.get("not"): s += f" — {x['not'][:300]}"
    return s


def acik_isler():
    return [x for x in _yukle()["isler"] if x["durum"] in ACIK]


def istem_ozeti(sinir=15):
    """Sistem istemi / tur notu için kısa açık işler listesi (en çok `sinir` satır; önce onay, sonra en yeni)."""
    sira = {"onay": 0, "suruyor": 1, "bekliyor": 2}
    l = sorted(acik_isler(), key=lambda x: (sira[x["durum"]], -x["guncel"]))
    if not l: return "(açık iş yok)"
    out = [satir(x)[:170] for x in l[:sinir]]
    if len(l) > sinir: out.append(f"… ve {len(l) - sinir} açık iş daha (isler.py acik)")
    return "\n".join(out)


# ---------------- ajanlar: servis otomatik yazar ----------------
def _ajan_isi(v, a):
    o = a.get("oturum")
    if o:
        for x in reversed(v["isler"]):
            if x.get("oturum") == o and x["durum"] != "birlesti": return x
    return None


def _proje(a):
    k = Path(a.get("klasor") or "")
    if k.name == "servis": k = k.parent   # Paşam'ın kendi servis klasörü → proje "pasam"
    return k.name if k.name and k != Path.home() else ""


def ajan_basladi(a):
    """ajan.py ile başlayan ajan: aynı oturumun kaydı varsa 'sürüyor' yapar, yoksa yeni iş açar."""
    with _kilitli():
        v = _yukle()
        x = _ajan_isi(v, a)
        simdi = int(time.time())
        aciklama = f"{a.get('ad') or 'ajan'} ajanı" + (f": {a['konu']}" if a.get("konu") else "")
        if x:
            x["durum"], x["guncel"] = "suruyor", simdi
        else:
            v["son_id"] += 1
            v["isler"].append({"id": v["son_id"], "acilis": simdi, "guncel": simdi, "proje": _proje(a),
                               "aciklama": aciklama, "durum": "suruyor", "kaynak": "ajan",
                               **({"oturum": a["oturum"]} if a.get("oturum") else {})})
        _kaydet(v)


def ajan_bitti(a, ozet=""):
    """Biten ajan: kaydını 'bitti' yapar ve kısa özeti not düşer (Paşam sonraki adım onay istiyorsa 'onay' yapar)."""
    with _kilitli():
        v = _yukle()
        x = _ajan_isi(v, a)
        simdi = int(time.time())
        if not x:
            v["son_id"] += 1
            x = {"id": v["son_id"], "acilis": int(a.get("basla") or simdi), "proje": _proje(a),
                 "aciklama": f"{a.get('ad') or 'ajan'} ajanı" + (f": {a['konu']}" if a.get("konu") else ""),
                 "kaynak": "ajan", **({"oturum": a["oturum"]} if a.get("oturum") else {})}
            v["isler"].append(x)
        if x.get("durum") != "onay": x["durum"] = "bitti"
        x["guncel"] = simdi
        if ozet: x["not"] = ozet.strip().replace("\n", " ")[:400]
        _kaydet(v)
        return x


def main():
    a = argparse.ArgumentParser(description="Paşam iş defteri")
    alt = a.add_subparsers(dest="k", required=True)
    e = alt.add_parser("ekle"); e.add_argument("aciklama"); e.add_argument("--proje", default="")
    e.add_argument("--durum", default="bekliyor"); e.add_argument("--not", dest="not_", default="")
    e.add_argument("--kaynak", default="paşam")
    d = alt.add_parser("durum"); d.add_argument("id"); d.add_argument("durum"); d.add_argument("--not", dest="not_")
    n = alt.add_parser("not"); n.add_argument("id"); n.add_argument("metin")
    alt.add_parser("acik")
    r = alt.add_parser("rapor"); r.add_argument("--gun", type=float, default=1)
    s = alt.add_parser("ara"); s.add_argument("kelime")
    b = alt.add_parser("birlestir"); b.add_argument("kalan"); b.add_argument("yinelenen")
    alt.add_parser("ozet")
    g = a.parse_args()
    if g.k == "ekle":
        print("eklendi:", satir(ekle(g.aciklama, g.proje, g.durum, g.not_, g.kaynak)))
    elif g.k == "durum":
        x = guncelle(_id(g.id), g.durum, ek_not=g.not_)
        print("güncellendi:" if x else "bulunamadı:", satir(x, True) if x else g.id)
    elif g.k == "not":
        x = guncelle(_id(g.id), ek_not=g.metin)
        print("not eklendi:" if x else "bulunamadı:", satir(x, True) if x else g.id)
    elif g.k == "acik":
        l = acik_isler()
        print("\n".join(satir(x, True) for x in sorted(l, key=lambda x: x["acilis"])) or "açık iş yok")
    elif g.k == "rapor":
        sinir = time.time() - g.gun * 86400
        l = [x for x in _yukle()["isler"] if x["guncel"] >= sinir and x["durum"] != "birlesti"]
        if not l: print(f"son {g.gun:g} günde kayıt yok"); return
        for dd in ("bitti", "onay", "suruyor", "bekliyor"):
            grup = [x for x in l if x["durum"] == dd]
            if grup:
                print(f"== {DURUMLAR[dd]} ({len(grup)})")
                for x in grup: print(" ", satir(x, True))
    elif g.k == "ara":
        k = g.kelime.casefold()
        l = [x for x in _yukle()["isler"] if k in (x["aciklama"] + " " + x.get("proje", "") + " " + x.get("not", "")).casefold()]
        print("\n".join(satir(x, True) for x in l[-30:]) or "bulunamadı")
    elif g.k == "birlestir":
        x = birlestir(_id(g.kalan), _id(g.yinelenen))
        print("birleştirildi:" if x else "olmadı (id'leri kontrol et)", satir(x, True) if x else "")
    elif g.k == "ozet":
        print(istem_ozeti())


if __name__ == "__main__":
    main()
