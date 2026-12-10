# Paşam — "Mac Ekranı": telefondan Mac'i uzaktan görme ve yönetme.
#
# Ekran yakalama, fare/klavye olayları ve odak algılama Swift yardımcısında (mac_ekran_yardimci.swift →
# mac-ekran-yardimci): ScreenCaptureKit + CGEvent + Erişilebilirlik API. Bu modül yardımcıyı yalnız telefonun
# Mac Ekranı açıkken çalıştırır, kareleri mevcut (jetonla doğrulanmış) telefon websocket'ine aktarır.
#
# Telefondan gelen (yalnız telefon kapısı, CarPlay bağlı değilken):
#   {"tip":"ekran_ac","genislik":1024}       akışı başlat (başka telefonda açıksa oradaki kapanır)
#   {"tip":"ekran_kapat"}                     akışı durdur
#   {"tip":"ekran_tamam"}                     bir kare alındı (akış denetimi: yolda en çok 2 kare)
#   {"tip":"ekran_girdi","k":"tik","u":0..1,"v":0..1,"n":1|2}      tık / çift tık
#   {"tip":"ekran_girdi","k":"sag","u":..,"v":..}                  sağ tık
#   {"tip":"ekran_girdi","k":"surukle","faz":"bas|hareket|birak","u":..,"v":..}
#   {"tip":"ekran_girdi","k":"kaydir","dx":..,"dy":..,"u":..,"v":..}  kaydırma tekerleği
#   {"tip":"ekran_girdi","k":"yaz","metin":".."}                   metin (Türkçe karakterler dahil)
#   {"tip":"ekran_girdi","k":"tus","ad":"sil|enter|esc|tab|sol|sag|yukari|asagi|bosluk|ileri_sil"}
#   {"tip":"ekran_girdi","k":"masaustu","yon":"sol|sag"}            masaüstleri arası (ctrl+ok)
#   {"tip":"ekran_girdi","k":"ayar","genislik":..}                  yakınlaştırınca daha net kare
# Telefona giden:
#   {"tip":"ekran_kare","veri":"<jpeg base64>","g":..,"y":..,"n":..}
#   {"tip":"ekran_bilgi","nokta_g":..,"nokta_y":..,"piksel_g":..,"olcek":..}
#   {"tip":"ekran_odak","metin":true|false,"rol":"AXTextField"}    odaktaki öğe metin alanı mı
#   {"tip":"ekran_durum","acik":true|false,"neden":".."}  {"tip":"ekran_hata","metin":".."}
#   {"tip":"ekran_alindi","i":".."}  numaralı girdi (tık/tuş/yazı) işlendi: telefon yeniden göndermesin
#   {"tip":"ekran_nabiz"}   akış açıkken her NABIZ_SN'de (ekran değişmese de); telefon sessizlikte yeniden bağlanır
# u, v: ana ekranın sol üst köşesine göre 0…1 (yardımcı bunu Mac nokta koordinatına çevirir; Retina farkı orada).
import asyncio, json, subprocess, sys, time, traceback
from pathlib import Path

KOK = Path(__file__).resolve().parent
YARDIMCI = KOK / "mac-ekran-yardimci"
KAYNAK = KOK / "mac_ekran_yardimci.swift"

MAKS_YOLDA = 2            # telefona ulaşıp onaylanmamış en çok kare (yavaş hatta birikmesin)
VARSAYILAN_GENISLIK = 1024
KALITE = 0.5
FPS = 8
NABIZ_SN = 2              # ekran değişmese de bu aralıkla telefona "canlıyım" (telefon 7 sn sessizlikte yeniden bağlanır)
GONDERIM_SURESI = 12      # tek mesaj bu kadar sürede gidemezse hat ölü say
_islenen_idler: dict[str, float] = {}   # telefonun numaralı girdileri: yeniden gönderilirse ikinci kez işlenmez
TUSLAR = {"sil", "enter", "esc", "tab", "sol", "sag", "yukari", "asagi", "bosluk", "ileri_sil"}


class _Akis:
    def __init__(self, ws):
        self.ws = ws
        self.surec = None
        self.okuyucu = None
        self.bekci = None
        self.gonderici = None
        self.bekleyen = None     # henüz gönderilmemiş en yeni kare (eskisi gelirse üstüne yazılır)
        self.olaylar = []        # kare dışı küçük olaylar (odak, bilgi, hata): sırayla gider
        self.yolda = 0
        self.son_gonderim = 0.0
        self.son_mesaj = 0.0     # telefona en son ne zaman bir şey gitti (nabız için)
        self.son_tamam = time.time()
        self.son_hata = ""
        self.uyari = asyncio.Event()   # gönderilecek bir şey var / yolda yer açıldı


_akis: _Akis | None = None


def _derle():
    """Yardımcı yoksa ya da kaynak daha yeniyse derle."""
    if YARDIMCI.exists() and YARDIMCI.stat().st_mtime >= KAYNAK.stat().st_mtime:
        return
    r = subprocess.run(["xcrun", "swiftc", "-O", "-swift-version", "5", "-o", str(YARDIMCI), str(KAYNAK)],
                       capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError("mac-ekran-yardimci derlenemedi: " + r.stderr[-400:])


async def _yolla(ws, veri, sure=None):
    try:
        v = veri if isinstance(veri, str) else json.dumps(veri, ensure_ascii=False)
        if sure:
            await asyncio.wait_for(ws.send(v), sure)
        else:
            await ws.send(v)
        return True
    except Exception:
        return False


def _kopar(ws):
    """Yarı ölü bağlantıyı hemen kopar: telefon yeniden bağlansın (kapanış el sıkışmasını bekleme)."""
    try:
        ws.transport.abort()
    except Exception:
        pass


async def _gonder_dongu(a: _Akis):
    """Telefona giden her şey bu tek görevden çıkar. Okuyucu (yardımcının çıktısı) ve telefonun mesaj döngüsü
    websocket'i HİÇ beklemez: yavaş/ölü hatta kareler tıklamaları ve yardımcıyı tıkamaz (eski donmanın kökü)."""
    try:
        while True:
            try:
                await asyncio.wait_for(a.uyari.wait(), NABIZ_SN)
            except asyncio.TimeoutError:
                pass
            a.uyari.clear()
            while a.olaylar:
                if not await _yolla(a.ws, a.olaylar.pop(0), GONDERIM_SURESI):
                    raise ConnectionError("olay gönderilemedi")
                a.son_mesaj = time.time()
            if a.bekleyen is not None and a.yolda < MAKS_YOLDA:
                kare, a.bekleyen = a.bekleyen, None
                a.yolda += 1
                a.son_gonderim = time.time()
                if not await _yolla(a.ws, kare, GONDERIM_SURESI):
                    raise ConnectionError("kare gönderilemedi")
                a.son_mesaj = time.time()
            elif time.time() - a.son_mesaj >= NABIZ_SN:
                # ekran değişmezken de "hat canlı" haberi: telefon sessizlikten bağlantının öldüğünü anlar
                if not await _yolla(a.ws, '{"tip":"ekran_nabiz"}', GONDERIM_SURESI):
                    raise ConnectionError("nabız gönderilemedi")
                a.son_mesaj = time.time()
    except asyncio.CancelledError:
        raise
    except Exception as e:
        print(f"Mac Ekranı: telefona gönderim takıldı ({e}), bağlantı koparıldı", flush=True)
        _kopar(a.ws)
        if _akis is a:
            await durdur(a.ws, neden="gonderim takildi", bildir=False)


async def _oku(a: _Akis):
    """Yardımcının çıktısı: kareler (yalnız en yenisi) ve diğer olaylar gönderim görevine. Burada beklenmez."""
    try:
        async for satir in a.surec.stdout:
            try:
                metin = satir.decode("utf-8").strip()
                if not metin:
                    continue
                tip = json.loads(metin).get("tip")
            except Exception:
                continue
            if tip == "ekran_kare":
                a.bekleyen = metin
                a.uyari.set()
            elif tip in ("ekran_odak", "ekran_bilgi", "ekran_hata"):
                if tip == "ekran_hata":
                    a.son_hata = json.loads(metin).get("metin", "")
                a.olaylar = a.olaylar[-20:] + [metin]
                a.uyari.set()
    except asyncio.CancelledError:
        raise
    except Exception:
        traceback.print_exc()
    # yardımcı kendiliğinden kapandıysa (izin yok, ekran kilitlendi…) telefona haber ver
    if _akis is a:
        await durdur(a.ws, neden=a.son_hata or "yardimci kapandi")


async def _bekle(a: _Akis):
    """Akış denetimi bekçisi: onay kaybolursa akış takılmasın; telefon hiç cevap vermezse akışı kapat."""
    try:
        while True:
            await asyncio.sleep(2)
            simdi = time.time()
            if a.yolda >= MAKS_YOLDA and simdi - a.son_gonderim > 4:
                a.yolda = MAKS_YOLDA - 1          # onay kaybolmuş say, bir kare daha gönderebilsin
                a.uyari.set()
            if a.yolda > 0 and simdi - a.son_tamam > 30:
                print("Mac Ekranı: telefon 30 sn karşılık vermedi, akış durdu", flush=True)
                await durdur(a.ws, neden="telefon yanit vermiyor")
                return
            if a.surec and a.surec.returncode is not None:
                return
    except asyncio.CancelledError:
        pass


async def baslat(ws, genislik=VARSAYILAN_GENISLIK):
    global _akis
    a = _akis
    if a is not None and a.ws is ws and a.surec and a.surec.returncode is None:
        # aynı telefon yeniden istedi (yeniden bağlanma / öne gelme): süreci yeniden başlatma, yalnız tazele
        a.surec.stdin.write((json.dumps({"k": "ayar", "genislik": int(genislik)}) + "\n").encode())
        a.surec.stdin.write(b'{"k":"bilgi"}\n{"k":"odak"}\n')
        await asyncio.wait_for(a.surec.stdin.drain(), 3)
        a.yolda = 0
        a.olaylar.append('{"tip":"ekran_durum","acik":true}')
        a.uyari.set()
        return
    if _akis is not None:
        await durdur(_akis.ws, neden="baska cihazda acildi" if _akis.ws is not ws else "")
    try:
        await asyncio.to_thread(_derle)
    except Exception as e:
        await _yolla(ws, {"tip": "ekran_durum", "acik": False, "neden": str(e)[:200]})
        return
    a = _Akis(ws)
    _akis = a
    a.surec = await asyncio.create_subprocess_exec(
        str(YARDIMCI), "--genislik", str(int(genislik)), "--kalite", str(KALITE), "--fps", str(FPS),
        stdin=asyncio.subprocess.PIPE, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.DEVNULL,
        limit=2 ** 25)
    a.okuyucu = asyncio.create_task(_oku(a))
    a.bekci = asyncio.create_task(_bekle(a))
    a.olaylar.append('{"tip":"ekran_durum","acik":true}')
    a.gonderici = asyncio.create_task(_gonder_dongu(a))
    print("Mac Ekranı: akış başladı", flush=True)


async def durdur(ws=None, neden="", bildir=True):
    """ws verilirse yalnız o telefonun akışını durdurur."""
    global _akis
    a = _akis
    if a is None or (ws is not None and a.ws is not ws):
        return
    _akis = None
    for t in (a.bekci, a.okuyucu, a.gonderici):
        if t and t is not asyncio.current_task():
            t.cancel()
    s = a.surec
    if s and s.returncode is None:
        try:
            s.stdin.close()               # yardımcı stdin kapanınca kendisi çıkar
            await asyncio.wait_for(s.wait(), 1.5)
        except Exception:
            try: s.kill()
            except Exception: pass
    print(f"Mac Ekranı: akış durdu{' (' + neden + ')' if neden else ''}", flush=True)
    if bildir:
        await _yolla(a.ws, {"tip": "ekran_durum", "acik": False, "neden": neden}, 3)


def _sayi(m, ad, alt=0.0, ust=1.0, varsayilan=0.5):
    try:
        x = float(m.get(ad, varsayilan))
    except (TypeError, ValueError):
        x = varsayilan
    if x != x:   # NaN
        x = varsayilan
    return min(max(x, alt), ust)


def _girdi_temizle(m):
    """Telefondan gelen girdiyi beyaz listeyle yeniden kur: yalnız bilinen komut ve sınırlı değerler geçer."""
    k = m.get("k")
    if k in ("tik", "sag"):
        c = {"k": k, "u": _sayi(m, "u"), "v": _sayi(m, "v")}
        if k == "tik":
            c["n"] = 2 if m.get("n") == 2 else 1
        return c
    if k == "surukle":
        faz = m.get("faz") if m.get("faz") in ("bas", "hareket", "birak") else "birak"
        return {"k": k, "faz": faz, "u": _sayi(m, "u"), "v": _sayi(m, "v")}
    if k == "kaydir":
        c = {"k": k, "dx": _sayi(m, "dx", -2000, 2000, 0), "dy": _sayi(m, "dy", -2000, 2000, 0)}
        if "u" in m and "v" in m:
            c.update(u=_sayi(m, "u"), v=_sayi(m, "v"))
        return c
    if k == "yaz" and isinstance(m.get("metin"), str) and m["metin"]:
        return {"k": k, "metin": m["metin"][:4000]}
    if k == "tus" and m.get("ad") in TUSLAR:
        return {"k": k, "ad": m["ad"]}
    if k == "masaustu" and m.get("yon") in ("sol", "sag"):
        return {"k": k, "yon": m["yon"]}
    if k == "ayar":
        return {"k": k, "genislik": int(_sayi(m, "genislik", 320, 4096, VARSAYILAN_GENISLIK))}
    if k == "odak":
        return {"k": k}
    return None


async def isle(ws, m, arac=False):
    """pasam.py'nin telefon bağlantısındaki "ekran_*" mesajları. Yalnız doğrulanmış telefon kapısından çağrılır."""
    tip = m.get("tip")
    try:
        if tip == "ekran_ac":
            if sys.platform != "darwin":   # Mac Ekranı yalnız Mac'te (ScreenCaptureKit yardımcısı)
                await _yolla(ws, {"tip": "ekran_durum", "acik": False, "neden": "yalniz_mac"})
                return
            if arac:   # CarPlay / araç bağlantısında kapalı
                await _yolla(ws, {"tip": "ekran_durum", "acik": False, "neden": "arac"})
                return
            await baslat(ws, int(_sayi(m, "genislik", 320, 4096, VARSAYILAN_GENISLIK)))
        elif tip == "ekran_kapat":
            await durdur(ws, bildir=False)
        elif tip == "ekran_tamam":
            a = _akis
            if a and a.ws is ws:
                a.yolda = max(0, a.yolda - 1)
                a.son_tamam = time.time()
                a.uyari.set()          # beklemeden dön: telefonun mesaj döngüsü (tıklamalar) hiç tıkanmasın
        elif tip == "ekran_girdi":
            a = _akis
            if arac:
                await durdur(ws, neden="arac")
                return
            if not a or a.ws is not ws or not a.surec or a.surec.returncode is not None:
                return   # akışı açmamış bağlantıdan girdi kabul edilmez
            c = _girdi_temizle(m)
            if c is None:
                return
            i = m.get("i")
            i = i[:40] if isinstance(i, str) else None
            if i and i in _islenen_idler:          # bağlantı yenilenince telefon onaysızları yeniden yollar
                a.olaylar.append(json.dumps({"tip": "ekran_alindi", "i": i}))
                a.uyari.set()
                return
            a.surec.stdin.write((json.dumps(c, ensure_ascii=False) + "\n").encode("utf-8"))
            await asyncio.wait_for(a.surec.stdin.drain(), 3)
            if i:
                simdi = time.time()
                _islenen_idler[i] = simdi
                if len(_islenen_idler) > 500:
                    for eski in [k for k, t in _islenen_idler.items() if simdi - t > 120]:
                        _islenen_idler.pop(eski, None)
                a.olaylar.append(json.dumps({"tip": "ekran_alindi", "i": i}))
                a.uyari.set()
    except Exception:
        traceback.print_exc()
