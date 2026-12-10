#!/usr/bin/env python3
"""Paşam not defteri: başlıklar (her biri ayrı bir sohbet, ör. bir firma) ve içindeki not mesajları.
Her not: metin ve/veya medya (telefondan yüklenen fotoğraf/video/belge/ses), durumu bekliyor | yapiliyor | yapildi.
Veri servis/notlar.json'da; servis (pasam.py) bu modülü içe aktarır, Paşam da komut satırından kullanır:

  notlar.py liste                                  başlıklar (kimlik, ad, not sayıları)
  notlar.py oku <başlık kimliği|adı>               o başlıktaki notlar (kimlik, durum, saat, metin, medya tam yolu)
  notlar.py durum <not kimliği> <bekliyor|yapiliyor|yapildi>
  notlar.py durum <başlık> <sıra no> <durum>       (oku çıktısındaki sıra numarasıyla)
  notlar.py ekle "<başlık adı>" "<metin>"          başlık yoksa açılır

Silinen not/başlıklar notlar-silinen.json'a yedeklenir (geri alınabilir)."""
import json, sys, time, uuid
try: import fcntl
except ImportError: fcntl = None   # Windows
from contextlib import contextmanager
from pathlib import Path

S = Path(__file__).resolve().parent
DOSYA = S / "notlar.json"
KILIT = S / ".notlar.kilit"
SILINEN = S / "notlar-silinen.json"
MEDYA_KAYIT = S / "medya" / "arsiv.json"
DURUMLAR = ("bekliyor", "yapiliyor", "yapildi")
DURUM_YAZI = {"bekliyor": "Bekliyor", "yapiliyor": "Yapılıyor", "yapildi": "Yapıldı"}


def _kimlik(): return uuid.uuid4().hex[:8]


def _oku():
    try: v = json.loads(DOSYA.read_text())
    except Exception: v = {}
    v.setdefault("basliklar", [])
    return v


def _yaz(v):
    gecici = DOSYA.with_suffix(".json.tmp")
    gecici.write_text(json.dumps(v, ensure_ascii=False, indent=1))
    gecici.replace(DOSYA)


@contextmanager
def _kilitli():
    """Servis ile komut satırı aynı anda yazmasın."""
    with open(KILIT, "a") as k:
        if fcntl is None:   # Windows: msvcrt ile ilk baytı kilitle
            import msvcrt
            while True:
                try: k.seek(0); msvcrt.locking(k.fileno(), msvcrt.LK_LOCK, 1); break
                except OSError: time.sleep(0.05)
            try: yield
            finally: k.seek(0); msvcrt.locking(k.fileno(), msvcrt.LK_UNLCK, 1)
            return
        fcntl.flock(k, fcntl.LOCK_EX)
        try: yield
        finally: fcntl.flock(k, fcntl.LOCK_UN)


def degistir(f):
    """f(veri) veriyi yerinde değiştirir; dönüşü aynen döner."""
    with _kilitli():
        v = _oku(); r = f(v); _yaz(v); return r


def hepsi():
    with _kilitli(): return _oku()


def _kucuk(s): return (s or "").replace("I", "ı").replace("İ", "i").lower().strip()


def baslik_bul(v, ad_ya_da_id):
    """Kimlik, tam ad ya da adın parçası (büyük/küçük harf duyarsız)."""
    a = _kucuk(ad_ya_da_id)
    bs = v["basliklar"]
    for b in bs:
        if b["id"] == ad_ya_da_id: return b
    for b in bs:
        if _kucuk(b["ad"]) == a: return b
    adaylar = [b for b in bs if a and a in _kucuk(b["ad"])]
    return adaylar[0] if len(adaylar) == 1 else None


def not_bul(v, kimlik):
    for b in v["basliklar"]:
        for n in b["notlar"]:
            if n["id"] == kimlik: return b, n
    return None, None


def _yedekle(tur, oge, baslik=None):
    try: l = json.loads(SILINEN.read_text())
    except Exception: l = []
    l.append({"tur": tur, "silinme": int(time.time()), "baslik": baslik, "oge": oge})
    SILINEN.write_text(json.dumps(l, ensure_ascii=False, indent=1))


# ---------------- işlemler (servis ve komut satırı ortak) ----------------
def baslik_ekle(ad):
    ad = (ad or "").strip()[:80]
    if not ad: return None
    def f(v):
        b = baslik_bul(v, ad)
        if b and _kucuk(b["ad"]) == _kucuk(ad): return b
        b = {"id": _kimlik(), "ad": ad, "zaman": int(time.time()), "notlar": []}
        v["basliklar"].append(b); return b
    return degistir(f)


def baslik_adlandir(kimlik, ad):
    ad = (ad or "").strip()[:80]
    def f(v):
        b = next((x for x in v["basliklar"] if x["id"] == kimlik), None)
        if b and ad: b["ad"] = ad
        return b
    return degistir(f)


def baslik_sil(kimlik):
    def f(v):
        b = next((x for x in v["basliklar"] if x["id"] == kimlik), None)
        if b: v["basliklar"].remove(b); _yedekle("baslik", b)
        return b
    return degistir(f)


def not_ekle(baslik, metin="", medya=None, kaynak="telefon", ac=True):
    """baslik: kimlik ya da ad (ac=True ise bulunamazsa o adla açılır). medya: medya arşivi kimliği."""
    metin = (metin or "").strip()
    if not metin and not medya: return None
    def f(v):
        b = baslik_bul(v, baslik)
        if not b:
            if not ac or not baslik.strip(): return None
            b = {"id": _kimlik(), "ad": baslik.strip()[:80], "zaman": int(time.time()), "notlar": []}
            v["basliklar"].append(b)
        n = {"id": _kimlik(), "metin": metin, "durum": "bekliyor", "zaman": int(time.time()), "kaynak": kaynak}
        if medya: n["medya"] = medya
        b["notlar"].append(n); b["zaman"] = n["zaman"]
        return b, n
    return degistir(f)


def not_duzenle(kimlik, metin):
    def f(v):
        b, n = not_bul(v, kimlik)
        if n is None: return None
        n["metin"] = (metin or "").strip(); n["duzenleme"] = int(time.time())
        return n
    return degistir(f)


def not_durum(kimlik, durum):
    if durum not in DURUMLAR: return None
    def f(v):
        b, n = not_bul(v, kimlik)
        if n is None: return None
        n["durum"] = durum; n["durum_zaman"] = int(time.time())
        return n
    return degistir(f)


def not_sil(kimlik):
    def f(v):
        b, n = not_bul(v, kimlik)
        if n is None: return None
        b["notlar"].remove(n); _yedekle("not", n, b["ad"])
        return n
    return degistir(f)


# ---------------- komut satırı ----------------
def _medya_arsivi():
    try: return {o["id"]: o for o in json.loads(MEDYA_KAYIT.read_text())}
    except Exception: return {}


def _saat(t): return time.strftime("%d.%m.%Y %H:%M", time.localtime(t)) if t else ""


def _sayilar(b):
    s = {d: 0 for d in DURUMLAR}
    for n in b["notlar"]: s[n.get("durum", "bekliyor")] = s.get(n.get("durum", "bekliyor"), 0) + 1
    return s


def _cik(mesaj, kod=1):
    print(mesaj); sys.exit(kod)


def ana(arg):
    if not arg or arg[0] in ("-h", "--help", "yardim"):
        _cik(__doc__, 0)
    k = arg[0]
    if k == "liste":
        bs = hepsi()["basliklar"]
        if not bs: _cik("Henüz not başlığı yok.", 0)
        for b in sorted(bs, key=lambda x: -x.get("zaman", 0)):
            s = _sayilar(b)
            print(f"[{b['id']}] {b['ad']} — {len(b['notlar'])} not (bekliyor {s['bekliyor']}, yapılıyor {s['yapiliyor']}, "
                  f"yapıldı {s['yapildi']}) · son {_saat(b.get('zaman'))}")
    elif k == "oku" and len(arg) >= 2:
        v = hepsi(); b = baslik_bul(v, " ".join(arg[1:]))
        if not b: _cik(f"Başlık bulunamadı: {' '.join(arg[1:])}. 'notlar.py liste' ile bak.")
        arsiv = _medya_arsivi()
        print(f"Başlık: {b['ad']} [{b['id']}] — {len(b['notlar'])} not")
        for i, n in enumerate(b["notlar"], 1):
            satir = f"{i}. [{n['id']}] ({DURUM_YAZI.get(n.get('durum'), n.get('durum'))}) {_saat(n.get('zaman'))}"
            if n.get("metin"): satir += f": {n['metin']}"
            print(satir)
            if n.get("medya"):
                o = arsiv.get(n["medya"])
                print(f"   medya: {o['tur']} · {o['ad']} · {o['yol']}" if o else f"   medya: {n['medya']} (arşivde yok)")
    elif k == "durum" and len(arg) in (3, 4):
        durum = _kucuk(arg[-1]).replace("ı", "i")
        if durum not in DURUMLAR: _cik("Durum şunlardan biri olmalı: bekliyor, yapiliyor, yapildi")
        kimlik = arg[1]
        if len(arg) == 4:
            b = baslik_bul(hepsi(), arg[1])
            if not b: _cik(f"Başlık bulunamadı: {arg[1]}")
            try: kimlik = b["notlar"][int(arg[2]) - 1]["id"]
            except (ValueError, IndexError): _cik(f"Bu başlıkta {arg[2]} numaralı not yok.")
        n = not_durum(kimlik, durum)
        if not n: _cik(f"Not bulunamadı: {kimlik}")
        print(f"Tamam: [{n['id']}] → {DURUM_YAZI[durum]}" + (f" ({n['metin'][:60]})" if n.get("metin") else ""))
    elif k == "ekle" and len(arg) >= 3:
        r = not_ekle(arg[1], " ".join(arg[2:]), kaynak="pasam")
        if not r: _cik("Not eklenemedi (başlık ya da metin boş).")
        b, n = r
        print(f"Eklendi: {b['ad']} [{b['id']}] → not [{n['id']}] (Bekliyor)")
    else:
        _cik(__doc__)


if __name__ == "__main__":
    ana(sys.argv[1:])
