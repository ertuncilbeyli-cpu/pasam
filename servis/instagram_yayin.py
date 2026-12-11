#!/usr/bin/env python3
"""Instagram Reels zamanlanmış yayın (Mesai Raporu serisi): 2 günde bir, yalnız ONAYLI sıradaki bölüm.

Komutlar:
  liste                         bölümler, onay ve yayın durumu, sıradaki yayın
  onayla N  /  onay-kaldir N    bölümü onayla / onayı geri al (Paşam bunu kullanır: "onayla 2")
  ekle N --ad AD --video MP4 --kapak PNG --aciklama MD   yeni bölüm ekle (onaysız)
  tur [--kuru] [--saat-yoksay]  launchd her gün 19:30'da çağırır. Son yayından >= 47 saat geçtiyse ve saat yayın
                                penceresindeyse sıradaki onaylı bölümü yükler. --kuru: hiçbir şey yüklemez, yalnız
                                denetler ve ne yapacağını yazar (API'ye yalnız okuma istekleri gider).
  canli ac|kapat                gerçek yayını aç/kapat (kapalıyken her tur kuru çalışır)
  test                          sahte API ile uçtan uca deneme (ağa ve hesaba dokunmaz)

Kuyruk + onay listesi: servis/instagram_yayin.json (örnek: instagram_yayin.ornek.json).
Kapak: Graph API özel kapak için herkese açık adres ister; bu yüzden kapak görseli videonun başına 2 kare olarak
eklenir ve thumb_offset=0 verilir (kapak = ilk kare). Açıklama, bölüm .md dosyasındaki "## Açıklama" kod bloğundan okunur.
Gizli değerler IG_GIZLI_DOSYA (yoksa <proje>/.secrets/instagram.env) içinde; hiçbir çıktıya yazılmaz.
"""
import fcntl, hashlib, json, os, re, subprocess, sys, tempfile, time, urllib.error, urllib.parse, urllib.request
from datetime import datetime, timedelta
from pathlib import Path

KOK = Path(__file__).resolve().parent
GIZLI = Path(os.environ.get("IG_YAYIN_GIZLI_DOSYA") or KOK.parent / ".secrets/instagram.env").expanduser()
KUYRUK = KOK / "instagram_yayin.json"
GUNLUK = KOK / "instagram_yayin.log"
KILIT = KOK / ".instagram_yayin.lock"
ONERI = KOK / "instagram_oneriler.json"
SURUM = "v21.0"
ARA_SAAT = 47            # iki yayın arası en az
PENCERE = (19, 23)       # yayın yalnız bu saatler arasında (uykudan geç uyanınca gece yarısı yayın olmasın)
SURE_ARALIK = (20, 35)   # video süresi (sn)
KAPAK_KARE = 2


# ---------------------------------------------------------------- yardımcılar
def json_oku(yol, varsayilan):
    try:
        return json.loads(Path(yol).read_text(encoding="utf-8"))
    except Exception:
        return varsayilan


def json_yaz(yol, veri):
    gecici = Path(str(yol) + ".tmp")
    gecici.write_text(json.dumps(veri, ensure_ascii=False, indent=1), encoding="utf-8")
    os.replace(gecici, yol)


_GIZLILER = []


def maskele(t):
    t = str(t)
    for v in _GIZLILER:
        t = t.replace(v, "***")
    return t


def gunluk(*parcalar):
    satir = maskele(f"{datetime.now():%Y-%m-%d %H:%M:%S} " + " ".join(str(p) for p in parcalar)).replace("\n", " ⏎ ")
    try:
        with open(GUNLUK, "a", encoding="utf-8") as f:
            f.write(satir + "\n")
    except Exception:
        pass
    print(satir, flush=True)


def gizli_oku():
    d = {}
    for s in open(GIZLI, encoding="utf-8"):
        if "=" in s and not s.startswith("#"):
            k, v = s.rstrip("\n").split("=", 1)
            d[k] = v
    _GIZLILER.extend(v for v in d.values() if len(v) > 6)
    return d


def kuyruk():
    k = json_oku(KUYRUK, None)
    if k is None:
        raise SystemExit(f"Kuyruk dosyası yok: {KUYRUK} (örnek: instagram_yayin.ornek.json)")
    k.setdefault("canli", False)
    k.setdefault("bolumler", [])
    return k


def bolum_bul(k, no):
    b = next((b for b in k["bolumler"] if b["no"] == int(no)), None)
    if not b:
        raise SystemExit(f"{no}. bölüm kuyrukta yok.")
    return b


def onayli_bekleyenler(k):
    return sorted([b for b in k["bolumler"] if b.get("onay") and not b.get("medya_id")], key=lambda b: b["no"])


def aciklama_oku(b):
    if b.get("aciklama_metni"):
        return b["aciklama_metni"].strip()
    md = Path(b["aciklama"]).expanduser().read_text(encoding="utf-8")
    m = re.search(r"## Açıklama\s*```[^\n]*\n(.*?)```", md, re.S)
    if not m:
        raise ValueError("açıklama bloğu bulunamadı")
    return m.group(1).strip()


# ---------------------------------------------------------------- patrona bildirim (telefon push + Not defteri)
def patrona_gonder(baslik, govde):
    ok = False
    sys.path.insert(0, str(KOK))
    try:
        import notlar
        ok = bool(notlar.not_ekle("Instagram", f"{baslik}\n{govde}", kaynak="instagram")) or ok
    except Exception as e:
        gunluk("HATA not defteri:", type(e).__name__)
    try:
        import apns
        for t in json_oku(KOK / "gizli" / "push.json", []):
            if apns.gonder(t, "Paşam · Instagram", f"{baslik}\n{govde}"[:880], None) == "ok":
                ok = True
    except Exception as e:
        gunluk("HATA push:", type(e).__name__)
    return ok


# ---------------------------------------------------------------- Graph API
class Graph:
    def __init__(self, g):
        self.tok = g.get("IG_PAGE_TOKEN") or g["IG_ACCESS_TOKEN"]
        self.kullanici = g["IG_USER_ID"]

    def _istek(self, yontem, yol, params=None, sure=60):
        p = dict(params or {})
        p["access_token"] = self.tok
        url = f"https://graph.facebook.com/{SURUM}/{yol}"
        veri = None
        if yontem == "GET":
            url += "?" + urllib.parse.urlencode(p)
        else:
            veri = urllib.parse.urlencode(p).encode()
        try:
            with urllib.request.urlopen(urllib.request.Request(url, data=veri, method=yontem), timeout=sure) as r:
                return json.load(r)
        except urllib.error.HTTPError as e:
            try:
                h = json.load(e).get("error", {})
                raise RuntimeError(f"Graph {e.code} #{h.get('code')}/{h.get('error_subcode')}: {h.get('message', '')[:200]}")
            except (ValueError, AttributeError):
                raise RuntimeError(f"Graph {e.code}")

    def get(self, yol, **p): return self._istek("GET", yol, p)
    def post(self, yol, **p): return self._istek("POST", yol, p)

    def hesap(self):
        return self.get(self.kullanici, fields="username")

    def kota(self):
        d = self.get(f"{self.kullanici}/content_publishing_limit", fields="quota_usage,config").get("data", [{}])
        return d[0] if d else {}

    def reels_kap(self, aciklama):
        return self.post(f"{self.kullanici}/media", media_type="REELS", upload_type="resumable", caption=aciklama,
                         share_to_feed="true", thumb_offset="0")

    def yukle(self, kap_id, dosya):
        veri = Path(dosya).read_bytes()
        istek = urllib.request.Request(f"https://rupload.facebook.com/ig-api-upload/{SURUM}/{kap_id}", data=veri, method="POST",
                                       headers={"Authorization": f"OAuth {self.tok}", "offset": "0", "file_size": str(len(veri))})
        try:
            with urllib.request.urlopen(istek, timeout=600) as r:
                return json.load(r)
        except urllib.error.HTTPError as e:
            raise RuntimeError(f"Yükleme {e.code}: {e.read()[:200]!r}")

    def durum(self, kap_id):
        return self.get(kap_id, fields="status_code,status")

    def yayinla(self, kap_id):
        return self.post(f"{self.kullanici}/media_publish", creation_id=kap_id)

    def baglanti(self, medya_id):
        return self.get(medya_id, fields="permalink").get("permalink", "")


# ---------------------------------------------------------------- video
def ffprobe(dosya):
    r = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration:stream=width,height,codec_type", "-of", "json",
                        str(dosya)], capture_output=True, text=True, check=True)
    j = json.loads(r.stdout)
    v = next(s for s in j["streams"] if s["codec_type"] == "video")
    ses = any(s["codec_type"] == "audio" for s in j["streams"])
    return float(j["format"]["duration"]), v["width"], v["height"], ses


def video_denetle(b):
    """Dosyalar okunabiliyor mu (Drive dahil), süre/boyut uygun mu. Sorun listesi döner."""
    sorun = []
    for alan in ("video", "kapak"):
        yol = Path(b[alan]).expanduser()
        try:
            with open(yol, "rb") as f:
                h = hashlib.sha1()
                for p in iter(lambda: f.read(1 << 20), b""):
                    h.update(p)
        except Exception as e:
            sorun.append(f"{alan} okunamadı ({type(e).__name__})")
    if not sorun:
        try:
            sure, w, h, ses = ffprobe(Path(b["video"]).expanduser())
            if not (SURE_ARALIK[0] <= sure <= SURE_ARALIK[1]): sorun.append(f"süre {sure:.1f} sn")
            if (w, h) != (1080, 1920): sorun.append(f"boyut {w}x{h}")
            if not ses: sorun.append("ses yok")
        except Exception as e:
            sorun.append(f"ffprobe hatası ({type(e).__name__})")
    try:
        a = aciklama_oku(b)
        if len(a) > 2200: sorun.append("açıklama 2200 karakteri aşıyor")
    except Exception as e:
        sorun.append(f"açıklama: {e}")
    return sorun


def kapakli_video(b, hedef):
    """Kapak görselini videonun başına KAPAK_KARE kare olarak ekler (thumb_offset=0 ile kapak olur)."""
    sn = KAPAK_KARE / 30
    gecikme = round(sn * 1000)
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-loop", "1", "-t", f"{sn:.4f}", "-framerate", "30",
                    "-i", str(Path(b["kapak"]).expanduser()), "-i", str(Path(b["video"]).expanduser()), "-filter_complex",
                    "[0:v]scale=1080:1920,fps=30,format=yuv420p,setsar=1[c];[1:v]fps=30,format=yuv420p,setsar=1[v];"
                    f"[c][v]concat=n=2:v=1:a=0[vo];[1:a]adelay={gecikme}|{gecikme}[ao]",
                    "-map", "[vo]", "-map", "[ao]", "-c:v", "libx264", "-preset", "medium", "-crf", "17", "-pix_fmt", "yuv420p",
                    "-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-movflags", "+faststart", str(hedef)], check=True)


# ---------------------------------------------------------------- az kaldı bildirimi
def konu_onerisi(k):
    yapilan = {b.get("ad", "").lower() for b in k["bolumler"]}
    havuz = [x for x in k.get("konu_havuzu", []) if x.lower() not in yapilan and x not in k.get("onerilen_konular", [])]
    takipci = sorted([o for o in json_oku(ONERI, []) if o.get("durum") == "bekliyor"], key=lambda o: -o.get("kac_kisi", 0))
    if takipci:
        return f"takipçi önerisi: {takipci[0]['konu']}", None
    return (havuz[0], havuz[0]) if havuz else ("serbest konu", None)


def azalma_kontrol(k, kuru):
    kalan = len(onayli_bekleyenler(k))
    if kalan > 1:
        k["azalma_bildirildi"] = None
        return
    if k.get("azalma_bildirildi") == kalan:
        return
    onaysiz = [b["no"] for b in k["bolumler"] if not b.get("onay") and not b.get("medya_id")]
    konu, havuzdan = konu_onerisi(k)
    govde = (f"Onaylı {'tek bölüm kaldı' if kalan == 1 else 'bölüm kalmadı'} patron. "
             + (f"Onay bekleyen: {', '.join(map(str, onaysiz))} (izle, 'Mesai Raporu {onaysiz[0]}. bölümü onayla' de). " if onaysiz else "")
             + f"Yeni bölüm için önerim: {konu}. 'Yeni Mesai Raporu senaryosu yaz' dersen hazırlarım.")
    gunluk(("KURU " if kuru else "") + "BİLDİRİM azalma:", govde)
    if not kuru:
        patrona_gonder("Mesai Raporu: sıra azaldı", govde)
        k["azalma_bildirildi"] = kalan
        if havuzdan:
            k.setdefault("onerilen_konular", []).append(havuzdan)


# ---------------------------------------------------------------- tur
def tur(kuru_istendi=False, saat_yoksay=False, api=None, simdi=None, uyku=time.sleep):
    with open(KILIT, "w") as kilit:
        try:
            fcntl.flock(kilit, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            gunluk("ATLA önceki tur sürüyor"); return "kilit"
        k = kuyruk()
        kuru = kuru_istendi or not k["canli"]
        on = "KURU " if kuru else ""
        simdi = simdi or datetime.now()
        try:
            sonuc = _tur(k, kuru, on, saat_yoksay, api, simdi, uyku)
        except Exception as e:
            sonuc = "hata"
            gunluk(on + "HATA:", maskele(e))
            if not kuru:
                patrona_gonder("Mesai Raporu yayın hatası", maskele(f"{type(e).__name__}: {e}")[:400])
        try:
            azalma_kontrol(k, kuru)
        except Exception as e:
            gunluk("HATA azalma:", maskele(e))
        if not kuru:
            json_yaz(KUYRUK, k)
        return sonuc


def _tur(k, kuru, on, saat_yoksay, api, simdi, uyku):
    son = k.get("son_yayin")
    if son:
        gecen = (simdi - datetime.fromisoformat(son)).total_seconds() / 3600
        if gecen < ARA_SAAT:
            gunluk(on + f"ATLA son yayından {gecen:.1f} sa geçti (< {ARA_SAAT})"); return "erken"
    if not saat_yoksay and not (PENCERE[0] <= simdi.hour <= PENCERE[1]):
        gunluk(on + f"ATLA saat {simdi:%H:%M} yayın penceresi dışında"); return "pencere"
    sira = onayli_bekleyenler(k)
    if not sira:
        gunluk(on + "ATLA onaylı bölüm yok, hiçbir şey paylaşılmadı"); return "onay_yok"
    b = sira[0]
    sorun = video_denetle(b)
    if sorun:
        raise RuntimeError(f"{b['no']}. bölüm denetimi geçemedi: {'; '.join(sorun)}")
    aciklama = aciklama_oku(b)
    api = api or Graph(gizli_oku())
    hesap = api.hesap().get("username")
    beklenen = k.get("hesap")
    if beklenen and hesap != beklenen:
        raise RuntimeError(f"belirteç beklenen hesaba ait değil ({hesap})")
    kota = api.kota()
    gunluk(on + f"ÖN KONTROL hesap @{hesap}, 24 saatlik kota kullanımı {kota.get('quota_usage', '?')}/"
           f"{(kota.get('config') or {}).get('quota_total', '?')}, bölüm {b['no']} ({b.get('ad')}), açıklama {len(aciklama)} karakter")
    if kuru:
        gunluk(on + f"YAPILACAKTI: {b['no']}. bölüm Reels olarak yüklenecekti. Gerçek istek gönderilmedi."); return "kuru_yayin"

    with tempfile.TemporaryDirectory(prefix="ig-yayin-") as gecici:
        dosya = Path(gecici) / "yayin.mp4"
        kapakli_video(b, dosya)
        kap = api.reels_kap(aciklama)["id"]
        gunluk(f"KAPSAYICI {kap}, yükleniyor ({dosya.stat().st_size // 1024} KB)")
        api.yukle(kap, dosya)
        for _ in range(60):
            d = api.durum(kap)
            if d.get("status_code") == "FINISHED": break
            if d.get("status_code") in ("ERROR", "EXPIRED"):
                raise RuntimeError(f"Instagram işleyemedi: {d.get('status', '')[:200]}")
            uyku(10)
        else:
            raise RuntimeError("Instagram 10 dakikada işlemeyi bitirmedi")
        medya = api.yayinla(kap)["id"]
    link = ""
    try:
        link = api.baglanti(medya)
    except Exception:
        pass
    b.update(medya_id=medya, yayin=simdi.isoformat(timespec="seconds"), baglanti=link)
    k["son_yayin"] = simdi.isoformat(timespec="seconds")
    json_yaz(KUYRUK, k)
    gunluk(f"YAYINDA {b['no']}. bölüm: {link or medya}")
    patrona_gonder(f"Mesai Raporu No.{b['no']:02d} yayında", f"{b.get('ad', '')} Instagram'da. {link}".strip())
    return "yayin"


# ---------------------------------------------------------------- komutlar
def liste():
    k = kuyruk()
    print(f"Mod: {'CANLI' if k['canli'] else 'KURU (hiçbir şey yüklenmez)'} · son yayın: {k.get('son_yayin') or 'hiç'}")
    for b in sorted(k["bolumler"], key=lambda b: b["no"]):
        dur = f"yayında {b['yayin'][:16]}" if b.get("medya_id") else ("ONAYLI, sırada" if b.get("onay") else "onay bekliyor")
        print(f"  {b['no']:>2}. {b.get('ad', ''):<28} {dur}")
    sira = onayli_bekleyenler(k)
    if not sira:
        print("Sıradaki: onaylı bölüm yok, paylaşım yapılmayacak."); return
    t = datetime.now().replace(hour=19, minute=30, second=0, microsecond=0)
    en_erken = datetime.fromisoformat(k["son_yayin"]) + timedelta(hours=ARA_SAAT) if k.get("son_yayin") else t
    while t < datetime.now() or t < en_erken:
        t += timedelta(days=1)
    print(f"Sıradaki: {sira[0]['no']}. bölüm, en erken {t:%d.%m %H:%M} turunda.")


def onay(no, deger):
    k = kuyruk()
    b = bolum_bul(k, no)
    if b.get("medya_id"):
        print(f"{no}. bölüm zaten yayında."); return
    if deger:
        sorun = video_denetle(b)
        if sorun:
            print(f"{no}. bölüm onaylanamadı: {'; '.join(sorun)}"); return
    b["onay"] = deger
    b["onay_tarihi"] = datetime.now().isoformat(timespec="seconds") if deger else None
    if len(onayli_bekleyenler(k)) > 1:
        k["azalma_bildirildi"] = None
    json_yaz(KUYRUK, k)
    gunluk(f"ONAY {no}. bölüm → {'onaylı' if deger else 'onaysız'}")
    print(f"{no}. bölüm ({b.get('ad', '')}) {'onaylandı, sıraya girdi' if deger else 'onayı kaldırıldı'}.")


def ekle(argv):
    import argparse
    p = argparse.ArgumentParser(prog="ekle")
    p.add_argument("no", type=int); p.add_argument("--ad", required=True)
    p.add_argument("--video", required=True); p.add_argument("--kapak", required=True); p.add_argument("--aciklama", required=True)
    a = p.parse_args(argv)
    k = kuyruk()
    if any(b["no"] == a.no for b in k["bolumler"]):
        raise SystemExit(f"{a.no}. bölüm zaten var.")
    k["bolumler"].append({"no": a.no, "ad": a.ad, "video": a.video, "kapak": a.kapak, "aciklama": a.aciklama, "onay": False})
    json_yaz(KUYRUK, k)
    print(f"{a.no}. bölüm eklendi (onaysız). Onay: instagram_yayin.py onayla {a.no}")


def canli(ac):
    k = kuyruk(); k["canli"] = ac; json_yaz(KUYRUK, k)
    print("Gerçek yayın AÇIK." if ac else "Gerçek yayın KAPALI: turlar kuru çalışır.")


def test():
    """Sahte API + geçici kuyrukla uçtan uca: erken/pencere/onay yok/yayın/azalma senaryoları."""
    global KUYRUK, GUNLUK, KILIT, patrona_gonder, kapakli_video, video_denetle
    gercek = (KUYRUK, GUNLUK, KILIT, patrona_gonder, kapakli_video, video_denetle)
    bildirimler = []

    class Sahte:
        def __init__(self): self.yuklenen = []
        def hesap(self): return {"username": "deneme"}
        def kota(self): return {"quota_usage": 0, "config": {"quota_total": 50}}
        def reels_kap(self, a): return {"id": "KAP1"}
        def yukle(self, k, d): self.yuklenen.append(k)
        def durum(self, k): return {"status_code": "FINISHED"}
        def yayinla(self, k): return {"id": "MEDYA1"}
        def baglanti(self, m): return "https://instagram.example/p/1"

    with tempfile.TemporaryDirectory() as d:
        KUYRUK, GUNLUK, KILIT = Path(d) / "k.json", Path(d) / "g.log", Path(d) / "k.lock"
        patrona_gonder = lambda b, g: bildirimler.append(b) or True
        kapakli_video = lambda b, h: Path(h).write_bytes(b"x")
        video_denetle = lambda b: []
        md = Path(d) / "a.md"; md.write_text("## Açıklama\n```\nDeneme açıklaması\n```\n", encoding="utf-8")
        bol = lambda n, o: {"no": n, "ad": f"B{n}", "video": "v", "kapak": "k", "aciklama": str(md), "onay": o}
        json_yaz(KUYRUK, {"canli": True, "hesap": "deneme", "bolumler": [bol(1, True), bol(2, False)]})
        api = Sahte()
        aksam = datetime(2026, 12, 12, 19, 30)
        try:
            assert tur(api=api, simdi=aksam.replace(hour=15)) == "pencere"
            assert tur(api=api, simdi=aksam, kuru_istendi=True) == "kuru_yayin" and not api.yuklenen
            assert tur(api=api, simdi=aksam) == "yayin" and api.yuklenen == ["KAP1"]
            k = json_oku(KUYRUK, {})
            assert k["bolumler"][0]["medya_id"] == "MEDYA1" and k["son_yayin"].startswith("2026-12-12T19:30")
            assert any("yayında" in x for x in bildirimler) and any("azaldı" in x for x in bildirimler)
            n = len(bildirimler)
            assert tur(api=api, simdi=aksam + timedelta(days=1)) == "erken"
            assert tur(api=api, simdi=aksam + timedelta(days=2)) == "onay_yok" and len(bildirimler) == n  # azalma tekrar edilmez
            onay(2, True)
            assert tur(api=api, simdi=aksam + timedelta(days=2)) == "yayin"
            bozuk = Sahte(); bozuk.durum = lambda k: {"status_code": "ERROR", "status": "bozuk"}
            k = json_oku(KUYRUK, {}); k["bolumler"].append(bol(3, True)); json_yaz(KUYRUK, k)
            assert tur(api=bozuk, simdi=aksam + timedelta(days=4)) == "hata" and any("hata" in x for x in bildirimler)
            print("TEST GEÇTİ: pencere, kuru, yayın, erken, onay yok, azalma bildirimi, hata bildirimi")
        finally:
            KUYRUK, GUNLUK, KILIT, patrona_gonder, kapakli_video, video_denetle = gercek


def main(argv):
    if not argv or argv[0] in ("-h", "--help"):
        print(__doc__); return
    k, a = argv[0], argv[1:]
    if k == "liste": liste()
    elif k == "onayla" and a: onay(a[0], True)
    elif k in ("onay-kaldir", "onay_kaldir") and a: onay(a[0], False)
    elif k == "ekle": ekle(a)
    elif k == "tur": print("sonuç:", tur("--kuru" in a, "--saat-yoksay" in a))
    elif k == "canli" and a and a[0] in ("ac", "kapat"): canli(a[0] == "ac")
    elif k == "test": test()
    else: print(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])
