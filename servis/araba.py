#!/usr/bin/env python3
"""Paşam araba bakım defteri: bakım/masraf kayıtları, km takibi, "sıradaki işler" ve sabah hatırlatması.
Kayıtlar servis/araba.json'da (kişisel veri, repoya girmez); bakım aralıkları ve kaynakları servis/araba_kurallar.json'da.
Kayıt silinmez; yanlış kayıt `duzelt` ile düzeltilir (eski değerler kayıtta saklanır).

  araba.py turler                                         kayıt türleri ve bakım aralıkları (kaynak/doğrulama durumu)
  araba.py ekle <tür> [--tarih T] [--km N] [--tutar TL] [--not "..."]
                [--bitis T] [--donem 2027-1] [--sonraki-tarih T] [--sonraki-km N]
        tür: muayene, sigorta, kasko, yag, hava_filtresi, polen_filtresi, buji, fren_hidroligi, triger,
             lastik, aku, mtv, diger  (Türkçe yazımlar da olur: "yağ", "hava filtresi", "fren hidroliği" …)
        --bitis: poliçe bitişi (sigorta/kasko; yoksa tarih + 1 yıl) · --donem: MTV taksiti (2027-1 Ocak, 2027-2 Temmuz,
        2027 ikisi) · --sonraki-*: servisin söylediği sonraki bakım (kuraldaki aralığın yerine geçer)
  araba.py km <N> [--tarih T] [--zorla]                   güncel kilometre (geriye giderse --zorla ister)
  araba.py liste [--tur <tür>] [--hepsi]                  kayıtlar (yeniden eskiye; varsayılan son 20)
  araba.py siradaki [--hepsi]                             yaklaşan / günü gelen / geçen işler (tarih ve km'ye göre)
  araba.py duzelt <kimlik> [--tur] [--tarih] [--km] [--tutar] [--not] [--bitis] [--donem] [--sonraki-tarih] [--sonraki-km]
  araba.py arac [--tescil T]                              araç bilgisi (ilk tescil tarihi: ilk muayene hesabı için)
  araba.py hatirlat [--kuru]                              sabah rutini: yeni uyarı varsa telefona bildirim + Not defteri
                                                          "Araba" başlığı (--kuru: göndermez, yalnız yazar)
Tarih: YYYY-AA-GG, GG.AA.YYYY, "bugün", "dün". Tutar: 1250, 1.250,50, "1250 TL"."""
import argparse, fcntl, json, os, re, sys, time, uuid
from contextlib import contextmanager
from datetime import date, timedelta
from pathlib import Path

S = Path(__file__).resolve().parent
DOSYA = Path(os.environ.get("ARABA_DOSYA") or S / "araba.json")
KURAL_DOSYA = S / "araba_kurallar.json"
KILIT = DOSYA.with_name("." + DOSYA.stem + ".kilit")
ASAMA_YAZI = {"gecti": "GEÇTİ", "bugun": "BUGÜN", "yaklasiyor": "yaklaşıyor", "ileride": "ileride",
              "kayit_yok": "kayıt yok"}
TEKRAR_GUN = 7   # geçmiş iş, yapılana kadar bu kadar günde bir yeniden hatırlatılır


# ------------------------------------------------------------------ veri

def kurallar():
    return json.loads(KURAL_DOSYA.read_text())


def _oku():
    try: v = json.loads(DOSYA.read_text())
    except Exception: v = {}
    v.setdefault("arac", {})
    v.setdefault("kayitlar", [])
    v.setdefault("km", [])
    v.setdefault("bildirimler", {})
    return v


def _yaz(v):
    gecici = DOSYA.with_suffix(".json.tmp")
    gecici.write_text(json.dumps(v, ensure_ascii=False, indent=1))
    gecici.replace(DOSYA)


@contextmanager
def _kilitli():
    with open(KILIT, "a") as k:
        fcntl.flock(k, fcntl.LOCK_EX)
        try: yield
        finally: fcntl.flock(k, fcntl.LOCK_UN)


def degistir(f):
    with _kilitli():
        v = _oku(); r = f(v); _yaz(v); return r


def hepsi():
    with _kilitli(): return _oku()


# ------------------------------------------------------------------ çözümleme

TR = str.maketrans("çğıöşüÇĞİÖŞÜ", "cgiosuCGIOSU")


def sade(s): return re.sub(r"[^a-z0-9]+", "_", str(s).translate(TR).lower()).strip("_")


def tur_bul(ad, K=None):
    K = K or kurallar()
    s = sade(ad)
    for k, d in K["kalemler"].items():
        if s == k or s in (sade(x) for x in d.get("diger_adlar", [])) or s == sade(d["ad"]):
            return k
    raise SystemExit(f"Bilinmeyen tür: {ad!r}. Türler: {', '.join(K['kalemler'])}")


def tarih_coz(s):
    if s is None: return None
    t = sade(s)
    if t in ("bugun", "today"): return date.today()
    if t == "dun": return date.today() - timedelta(days=1)
    m = re.fullmatch(r"(\d{4})-(\d{1,2})-(\d{1,2})", s.strip())
    if m: return date(int(m[1]), int(m[2]), int(m[3]))
    m = re.fullmatch(r"(\d{1,2})[./](\d{1,2})[./](\d{4})", s.strip())
    if m: return date(int(m[3]), int(m[2]), int(m[1]))
    raise SystemExit(f"Tarih anlaşılmadı: {s!r} (YYYY-AA-GG ya da GG.AA.YYYY)")


def sayi_coz(s, tam=False):
    if s is None: return None
    t = re.sub(r"(?i)\s*(tl|₺|km)\s*", "", str(s)).replace(" ", "")
    if "," in t: t = t.replace(".", "").replace(",", ".")
    elif tam or re.fullmatch(r"\d{1,3}(\.\d{3})+", t): t = t.replace(".", "")
    try: x = float(t)
    except ValueError: raise SystemExit(f"Sayı anlaşılmadı: {s!r}")
    if x < 0: raise SystemExit("Negatif değer olmaz.")
    return int(round(x)) if tam else round(x, 2)


def ay_ekle(d, ay):
    y, m = divmod(d.month - 1 + ay, 12)
    yil, ayi = d.year + y, m + 1
    gun = min(d.day, [31, 29 if yil % 4 == 0 and (yil % 100 or yil % 400 == 0) else 28, 31, 30, 31, 30, 31, 31, 30, 31,
                      30, 31][ayi - 1])
    return date(yil, ayi, gun)


def donem_coz(s):
    """'2027-1' → ['2027-1'], '2027' → ['2027-1', '2027-2']."""
    m = re.fullmatch(r"(\d{4})(?:[-/ ]([12]))?", (s or "").strip())
    if not m: raise SystemExit(f"MTV dönemi anlaşılmadı: {s!r} (ör. 2027-1, 2027-2 ya da 2027)")
    return [f"{m[1]}-{m[2]}"] if m[2] else [f"{m[1]}-1", f"{m[1]}-2"]


def _id(on): return on + uuid.uuid4().hex[:6]


def tl(x): return f"{x:,.2f}".replace(",", "X").replace(".", ",").replace("X", ".").removesuffix(",00") + " TL"


def km_yaz(x): return f"{x:,}".replace(",", ".") + " km"


def gun_yaz(d): return d.strftime("%d.%m.%Y") if d else "-"


# ------------------------------------------------------------------ km

def km_okumalari(v):
    """(tarih, km) — km kayıtları + km'si olan bakım kayıtları, tarihe göre."""
    l = [(date.fromisoformat(k["tarih"]), k["km"]) for k in v["km"]]
    l += [(date.fromisoformat(r["tarih"]), r["km"]) for r in v["kayitlar"] if r.get("km") is not None]
    return sorted(l)


def son_km(v):
    l = km_okumalari(v)
    return (max(k for _, k in l), max(l, key=lambda x: (x[1], x[0]))[0]) if l else (None, None)


def gunluk_km(v):
    """Ortalama günlük km: en az 14 gün aralı iki okumadan (yoksa None)."""
    l = km_okumalari(v)
    if len(l) < 2: return None
    (t0, k0), (t1, k1) = l[0], max(l, key=lambda x: (x[1], x[0]))
    gun = (t1 - t0).days
    return (k1 - k0) / gun if gun >= 14 and k1 > k0 else None


# ------------------------------------------------------------------ sıradaki işler

def mtv_donem(d): return f"{d.year}-{1 if d.month <= 6 else 2}"


def mtv_son_gun(donem):
    y, n = donem.split("-")
    return date(int(y), 1, 31) if n == "1" else date(int(y), 7, 31)


def isler(v=None, K=None, bugun=None):
    """Her kalem için sıradaki iş: {kalem, ad, hedef_tarih, hedef_km, gun_kalan, km_kalan, asama, son, aciklama, dogrulama}."""
    v = v or hepsi(); K = K or kurallar(); bugun = bugun or date.today()
    esik_gun, esik_km = K["esikler"]["gun"], K["esikler"]["km"]
    km, _ = son_km(v); gkm = gunluk_km(v)
    sonuc = []
    for k, d in K["kalemler"].items():
        kay = sorted((r for r in v["kayitlar"] if r["tur"] == k), key=lambda r: (r["tarih"], r.get("km") or 0))
        son = kay[-1] if kay else None
        ht = hk = None; acik = ""
        if d.get("tip") == "mtv":
            odenen = {p for r in kay for p in (r.get("donem") or [])}
            yil = bugun.year
            adaylar = [f"{y}-{n}" for y in (yil - 1, yil, yil + 1) for n in (1, 2)]
            alt = bugun - timedelta(days=200) if kay else bugun
            adaylar = [p for p in adaylar if p not in odenen and mtv_son_gun(p) >= alt]
            if adaylar:
                p = adaylar[0]; ht = mtv_son_gun(p)
                acik = f"{p[:4]} {'1. (Ocak)' if p.endswith('1') else '2. (Temmuz)'} taksit, son gün {gun_yaz(ht)}"
        elif son and (son.get("sonraki_tarih") or son.get("sonraki_km") is not None):
            ht = date.fromisoformat(son["sonraki_tarih"]) if son.get("sonraki_tarih") else None
            hk = son.get("sonraki_km"); acik = "servisin söylediği sonraki tarih/km"
        elif d.get("tip") == "police" and son:
            ht = date.fromisoformat(son["bitis"]) if son.get("bitis") else ay_ekle(date.fromisoformat(son["tarih"]), d["ay"])
            acik = "poliçe bitişi"
        elif d.get("tip") == "muayene":
            if son: ht = ay_ekle(date.fromisoformat(son["tarih"]), d["ay"]); acik = "son muayeneden " + str(d["ay"] // 12) + " yıl"
            elif v["arac"].get("tescil_tarihi"):
                ilk = ay_ekle(date.fromisoformat(v["arac"]["tescil_tarihi"]), d["ilk_ay"])
                if ilk >= bugun - timedelta(days=60): ht = ilk; acik = "ilk muayene (tescilden 3 yıl)"
                else: acik = "ilk muayene tarihi geçmiş görünüyor: son muayene tarihini gir"
        elif son and (d.get("ay") or d.get("km")):
            if d.get("ay"): ht = ay_ekle(date.fromisoformat(son["tarih"]), d["ay"])
            if d.get("km") and son.get("km") is not None: hk = son["km"] + d["km"]
            parca = [x for x in (d.get("km") and km_yaz(d["km"]), d.get("ay") and f"{d['ay']} ay") if x]
            acik = " / ".join(parca) + " (hangisi önce dolarsa)"
        gk = (ht - bugun).days if ht else None
        kk = (hk - km) if (hk is not None and km is not None) else None
        if gk is None and kk is None:
            asama = "kayit_yok" if not son and d.get("tip") != "mtv" and (d.get("ay") or d.get("km") or d.get("tip")) else None
        elif (gk is not None and gk < 0) or (kk is not None and kk < 0): asama = "gecti"
        elif gk == 0 or kk == 0: asama = "bugun"
        elif (gk is not None and gk <= esik_gun) or (kk is not None and kk <= esik_km): asama = "yaklasiyor"
        else: asama = "ileride"
        if asama is None: continue
        tahmin = None
        if kk is not None and gkm: tahmin = bugun + timedelta(days=int(kk / gkm))
        sonuc.append({"kalem": k, "ad": d["ad"], "hedef_tarih": ht, "hedef_km": hk, "gun_kalan": gk, "km_kalan": kk,
                      "tahmini_tarih": tahmin, "asama": asama, "son": son, "aciklama": acik,
                      "dogrulama": d.get("durum", "")})
    sira = {"gecti": 0, "bugun": 1, "yaklasiyor": 2, "ileride": 3, "kayit_yok": 4}
    sonuc.sort(key=lambda i: (sira[i["asama"]], i["gun_kalan"] if i["gun_kalan"] is not None else 99999))
    return sonuc


def is_satiri(i):
    p = []
    if i["hedef_tarih"]:
        g = i["gun_kalan"]
        p.append(f"{gun_yaz(i['hedef_tarih'])} ({'bugün' if g == 0 else f'{g} gün kaldı' if g > 0 else f'{-g} gün geçti'})")
    if i["hedef_km"] is not None:
        kk = i["km_kalan"]
        p.append(f"{km_yaz(i['hedef_km'])}" + ("" if kk is None else f" ({km_yaz(kk)} kaldı)" if kk >= 0 else
                                               f" ({km_yaz(-kk)} geçti)"))
    if i["tahmini_tarih"] and i["km_kalan"] is not None and i["km_kalan"] > 0:
        p.append(f"km'ye göre tahmini {gun_yaz(i['tahmini_tarih'])}")
    if i["asama"] == "kayit_yok":
        p.append("son yapıldığı tarih/km bilinmiyor; kaydını gir")
    ek = f" — {i['aciklama']}" if i["aciklama"] else ""
    dg = " [aralık kontrol edilmeli]" if i["dogrulama"] == "kontrol_edilmeli" else ""
    return f"[{ASAMA_YAZI[i['asama']]}] {i['ad']}: {'; '.join(p) or '-'}{ek}{dg}"


# ------------------------------------------------------------------ komutlar

def k_turler(a):
    K = kurallar()
    print(f"Araç: {K['arac']['ad']}  ·  uyarı eşiği: {K['esikler']['gun']} gün ya da {km_yaz(K['esikler']['km'])} kala")
    for k, d in K["kalemler"].items():
        ar = [x for x in (d.get("km") and km_yaz(d["km"]), d.get("ay") and f"{d['ay']} ay") if x]
        if d.get("tip") == "mtv": ar = ["Ocak ve Temmuz (son gün 31 Ocak / 31 Temmuz)"]
        if d.get("tip") == "muayene": ar = [f"ilk {d['ilk_ay'] // 12} yıl, sonra {d['ay'] // 12} yılda bir"]
        print(f"- {k}: {d['ad']} — {' / '.join(ar) or 'sabit aralık yok'} [{d.get('durum', '-')}]")
        if d.get("not"): print(f"    not: {d['not']}")
        for kay in d.get("kaynak", []):
            on = kay.split(" ")[0]
            if on != "kilavuz" and on in K.get("_kaynaklar", {}): kay = K["_kaynaklar"][on] + kay[len(on):]
            print(f"    kaynak: {kay}")
    print(f"Kılavuz: {K.get('_kaynaklar', {}).get('kilavuz', '-')}")


def _alanlar(a, K, kayit, yeni):
    if a.tur is not None: kayit["tur"] = tur_bul(a.tur, K)
    if a.tarih is not None: kayit["tarih"] = tarih_coz(a.tarih).isoformat()
    elif yeni: kayit["tarih"] = date.today().isoformat()
    for alan, deger in (("km", sayi_coz(a.km, tam=True)), ("tutar", sayi_coz(a.tutar)),
                        ("sonraki_km", sayi_coz(a.sonraki_km, tam=True))):
        if deger is not None: kayit[alan] = deger
    if a.not_ is not None: kayit["not"] = a.not_.strip()
    if a.bitis is not None: kayit["bitis"] = tarih_coz(a.bitis).isoformat()
    if a.sonraki_tarih is not None: kayit["sonraki_tarih"] = tarih_coz(a.sonraki_tarih).isoformat()
    if a.donem is not None: kayit["donem"] = donem_coz(a.donem)
    elif kayit["tur"] == "mtv" and not kayit.get("donem"):
        kayit["donem"] = [mtv_donem(date.fromisoformat(kayit["tarih"]))]
    if kayit["tur"] != "mtv": kayit.pop("donem", None)


def k_ekle(a):
    K = kurallar()
    r = {"id": _id("r"), "tur": tur_bul(a.tur, K), "zaman": int(time.time())}
    a.tur = None
    _alanlar(a, K, r, True)
    if date.fromisoformat(r["tarih"]) > date.today() + timedelta(days=1):
        raise SystemExit("Tarih gelecekte olamaz (gelecekteki bakım için --sonraki-tarih kullan).")
    degistir(lambda v: v["kayitlar"].append(r))
    print(f"Eklendi ({r['id']}): {kayit_satiri(r, K)}")
    _siradaki_tek(r["tur"], K)


def k_km(a):
    n = sayi_coz(a.deger, tam=True)
    t = (tarih_coz(a.tarih) if a.tarih else date.today()).isoformat()

    def f(v):
        enb, _ = son_km(v)
        if enb is not None and n < enb and not a.zorla:
            raise SystemExit(f"Son bilinen km {km_yaz(enb)}; {km_yaz(n)} daha az. Doğruysa --zorla ekle "
                             f"(ya da yanlış kaydı duzelt ile düzelt).")
        v["km"].append({"id": _id("k"), "tarih": t, "km": n, "zaman": int(time.time())})
    degistir(f)
    print(f"Km güncellendi: {km_yaz(n)} ({gun_yaz(date.fromisoformat(t))})")
    yakin = [i for i in isler() if i["asama"] in ("gecti", "bugun", "yaklasiyor") and i["km_kalan"] is not None]
    for i in yakin: print("  " + is_satiri(i))


def kayit_satiri(r, K):
    p = [gun_yaz(date.fromisoformat(r["tarih"])), K["kalemler"].get(r["tur"], {}).get("ad", r["tur"])]
    if r.get("km") is not None: p.append(km_yaz(r["km"]))
    if r.get("tutar") is not None: p.append(tl(r["tutar"]))
    if r.get("bitis"): p.append(f"bitiş {gun_yaz(date.fromisoformat(r['bitis']))}")
    if r.get("donem"): p.append("dönem " + ", ".join(r["donem"]))
    if r.get("sonraki_tarih"): p.append(f"sonraki {gun_yaz(date.fromisoformat(r['sonraki_tarih']))}")
    if r.get("sonraki_km") is not None: p.append(f"sonraki {km_yaz(r['sonraki_km'])}")
    if r.get("not"): p.append(f"“{r['not']}”")
    if r.get("duzeltmeler"): p.append(f"({len(r['duzeltmeler'])} düzeltme)")
    return " · ".join(p)


def k_liste(a):
    K = kurallar(); v = hepsi()
    kay = v["kayitlar"]
    if a.tur: t = tur_bul(a.tur, K); kay = [r for r in kay if r["tur"] == t]
    kay = sorted(kay, key=lambda r: (r["tarih"], r["zaman"]), reverse=True)
    km, kt = son_km(v)
    print(f"Araç: {K['arac']['ad']}" + (f" · son km {km_yaz(km)} ({gun_yaz(kt)})" if km is not None else " · km girilmedi"))
    if not kay: print("Kayıt yok."); return
    gosterilen = kay if a.hepsi else kay[:20]
    for r in gosterilen: print(f"{r['id']}  {kayit_satiri(r, K)}")
    if len(kay) > len(gosterilen): print(f"… {len(kay) - len(gosterilen)} kayıt daha (--hepsi)")
    toplam = {}
    for r in kay:
        if r.get("tutar") is not None: toplam[r["tarih"][:4]] = toplam.get(r["tarih"][:4], 0) + r["tutar"]
    if toplam: print("Yıllık masraf: " + ", ".join(f"{y}: {tl(t)}" for y, t in sorted(toplam.items(), reverse=True)))
    if a.hepsi and v["km"]:
        print("Km okumaları: " + ", ".join(f"{k['id']} {gun_yaz(date.fromisoformat(k['tarih']))} {km_yaz(k['km'])}"
                                           for k in sorted(v["km"], key=lambda k: k["tarih"])))


def _siradaki_tek(kalem, K):
    for i in isler(K=K):
        if i["kalem"] == kalem and i["asama"] != "kayit_yok": print("  Sıradaki: " + is_satiri(i))


def k_siradaki(a):
    v = hepsi(); l = isler(v)
    km, kt = son_km(v)
    print("Son km: " + (f"{km_yaz(km)} ({gun_yaz(kt)})" if km is not None else "girilmedi"))
    gos = l if a.hepsi else [i for i in l if i["asama"] != "ileride"]
    if not gos: print("Yaklaşan ya da geçen iş yok.")
    for i in gos: print(is_satiri(i))
    if not a.hepsi and len(gos) < len(l): print(f"(+{len(l) - len(gos)} ileride; --hepsi)")


def k_duzelt(a):
    K = kurallar()

    def f(v):
        hedef = next((r for r in v["kayitlar"] + v["km"] if r["id"] == a.kimlik), None)
        if not hedef: raise SystemExit(f"Kayıt bulunamadı: {a.kimlik} (liste --hepsi ile kimliklere bak)")
        eski = {k: x for k, x in hedef.items() if k not in ("id", "zaman", "duzeltmeler")}
        if hedef["id"].startswith("k"):
            if a.km is not None: hedef["km"] = sayi_coz(a.km, tam=True)
            if a.tarih is not None: hedef["tarih"] = tarih_coz(a.tarih).isoformat()
        else:
            _alanlar(a, K, hedef, False)
        if {k: x for k, x in hedef.items() if k not in ("id", "zaman", "duzeltmeler")} == eski:
            raise SystemExit("Değişecek alan verilmedi.")
        hedef.setdefault("duzeltmeler", []).append({"zaman": int(time.time()), "eski": eski})
        return hedef
    r = degistir(f)
    print(f"Düzeltildi ({r['id']}): " + (kayit_satiri(r, K) if r["id"].startswith("r") else
                                          f"{gun_yaz(date.fromisoformat(r['tarih']))} {km_yaz(r['km'])}"))


def k_arac(a):
    K = kurallar()
    if a.tescil:
        t = tarih_coz(a.tescil).isoformat()
        degistir(lambda v: v["arac"].update(tescil_tarihi=t))
    v = hepsi()
    print(f"Araç: {K['arac']['ad']} · model yılı {K['arac'].get('model_yili', '-')} · ilk tescil: "
          f"{gun_yaz(date.fromisoformat(v['arac']['tescil_tarihi'])) if v['arac'].get('tescil_tarihi') else 'girilmedi'}")


def bildir(metin):
    """Telefona APNs bildirimi + Not defterinde 'Araba' başlığına not. Biri başarılıysa True."""
    ok = False
    try:
        import notlar
        ok = bool(notlar.not_ekle("Araba", metin, kaynak="araba")) or ok
    except Exception as e: print("HATA not defteri:", type(e).__name__, file=sys.stderr)
    try:
        import apns
        tokenlar = json.loads((S / "gizli" / "push.json").read_text())
        for t in tokenlar:
            if apns.gonder(t, "Paşam · Araba", metin[:880], None) == "ok": ok = True
    except Exception as e: print("HATA push:", type(e).__name__, file=sys.stderr)
    return ok


def k_hatirlat(a):
    v = hepsi(); bugun = date.today()
    yeni = []
    for i in isler(v, bugun=bugun):
        if i["asama"] not in ("gecti", "bugun", "yaklasiyor"): continue
        anahtar = f"{i['kalem']}:{i['hedef_tarih'] or '-'}:{i['hedef_km'] if i['hedef_km'] is not None else '-'}"
        once = v["bildirimler"].get(anahtar)
        if once and once["asama"] == i["asama"] and (i["asama"] != "gecti" or
                                                      time.time() - once["zaman"] < TEKRAR_GUN * 86400 - 3600):
            continue
        yeni.append((anahtar, i))
    km, kt = son_km(v)
    km_eski = bool(km is not None and kt and (bugun - kt).days > 45 and
                   time.time() - v["bildirimler"].get("_km_sor", {}).get("zaman", 0) > 30 * 86400)
    if not yeni and not km_eski:
        print(f"{time.strftime('%Y-%m-%d %H:%M')} hatırlatılacak yeni iş yok."); return
    satirlar = [is_satiri(i) for _, i in yeni]
    if km_eski: satirlar.append(f"Km en son {gun_yaz(kt)} tarihinde girildi ({km_yaz(km)}); güncel km'yi söyler misin?")
    metin = "Araba bakım hatırlatması:\n" + "\n".join(satirlar)
    print(f"{time.strftime('%Y-%m-%d %H:%M')} {'(kuru) ' if a.kuru else ''}{metin}")
    if a.kuru: return
    if not bildir(metin): print("Bildirim gönderilemedi; tekrar denenecek.", file=sys.stderr); sys.exit(1)

    def f(v):
        for anahtar, i in yeni: v["bildirimler"][anahtar] = {"asama": i["asama"], "zaman": int(time.time())}
        if km_eski: v["bildirimler"]["_km_sor"] = {"zaman": int(time.time())}
    degistir(f)


def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    alt = p.add_subparsers(dest="komut", required=True)
    alt.add_parser("turler")

    def alan_ekle(q, tur_zorunlu):
        if tur_zorunlu: q.add_argument("tur")
        else: q.add_argument("--tur")
        q.add_argument("--tarih"); q.add_argument("--km"); q.add_argument("--tutar")
        q.add_argument("--not", dest="not_"); q.add_argument("--bitis"); q.add_argument("--donem")
        q.add_argument("--sonraki-tarih", dest="sonraki_tarih"); q.add_argument("--sonraki-km", dest="sonraki_km")
    alan_ekle(alt.add_parser("ekle"), True)
    q = alt.add_parser("km"); q.add_argument("deger"); q.add_argument("--tarih"); q.add_argument("--zorla", action="store_true")
    q = alt.add_parser("liste"); q.add_argument("--tur"); q.add_argument("--hepsi", action="store_true")
    q = alt.add_parser("siradaki"); q.add_argument("--hepsi", action="store_true")
    q = alt.add_parser("duzelt"); q.add_argument("kimlik"); alan_ekle(q, False)
    q = alt.add_parser("arac"); q.add_argument("--tescil")
    q = alt.add_parser("hatirlat"); q.add_argument("--kuru", action="store_true")
    a = p.parse_args()
    {"turler": k_turler, "ekle": k_ekle, "km": k_km, "liste": k_liste, "siradaki": k_siradaki, "duzelt": k_duzelt,
     "arac": k_arac, "hatirlat": k_hatirlat}[a.komut](a)


if __name__ == "__main__":
    main()
