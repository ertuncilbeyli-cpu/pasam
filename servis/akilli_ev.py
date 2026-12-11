#!/usr/bin/env python3
"""Paşam akıllı ev: TV, akıllı priz, ampul gibi cihazları sesle aç/kapat, TV sesi/kanalı.

Cihaz listesi ve anahtarlar kullanıcının bilgisayarında, Paşam'ın klasöründe durur (repoya GİRMEZ):
  <Paşam>/akilli-ev/cihazlar.json   cihazlar (ad, oda, tür, sürücü, IP gibi gizli olmayan ayarlar)
  <Paşam>/akilli-ev/.secrets        anahtarlar/jetonlar (ANAHTAR=değer, izin 600). Değerler ASLA ekrana yazılmaz.
Klasör izni 700. Kurulum tarifleri: belgeler/akilli-ev.md.

  akilli_ev.py liste                              bağlı cihazlar (ad, oda, tür, sürücü)
  akilli_ev.py yap "<cihaz|oda|hepsi>" <eylem> [değer]
        eylem: ac, kapat, durum, ses <0-100 | +N | -N>, sessiz, kanal <no | yukari | asagi>,
               parlaklik <0-100>, tus <ad>   (Türkçe yazımlar da olur: "aç", "kapa", "sesi kıs" …)
  akilli_ev.py durum ["<cihaz>"]                  cihaz(lar)ın açık/kapalı durumu
  akilli_ev.py surucular                          desteklenen sürücüler, gereken ayar ve anahtarlar
  akilli_ev.py kesfet [--sure 4]                  yerel ağda TV / köprü / priz arar (SSDP + mDNS + Hue)
  akilli_ev.py ekle --ad "<ad>" --surucu <s> [--tur tv|priz|isik|klima|diger] [--oda O] [--takma "a,b"]
                    [--ayar anahtar=değer ...]    cihaz ekler (aynı adlıyı günceller)
  akilli_ev.py cikar "<ad>"                       cihazı listeden çıkarır (anahtarlara dokunmaz)
  akilli_ev.py esle "<cihaz>"                     eşleştirme: Samsung/LG TV'de "İzin ver", Hue'da köprü düğmesi
  akilli_ev.py giris ewelink [--sifre]            eWeLink hesabı (tarayıcıyla OAuth; --sifre: Terminal'de şifre)
  akilli_ev.py ice-aktar <ewelink|hue|smartthings|homeassistant|tuya> [ek]   hesaptaki cihazları listeye ekler
        ek: hue → köprü IP'si, homeassistant → adres, tuya → bölge (eu/us/cn/in) ya da tinytuya devices.json
  akilli_ev.py gizli-yaz <AD> [--panodan]         anahtarı stdin'den ya da panodan .secrets'a yazar (ekrana basmaz)
  akilli_ev.py gizli-var <AD>                     anahtar kayıtlı mı (yalnız evet/hayır)
  akilli_ev.py paket <tuya|xiaomi|lg>             gereken açık kaynak kütüphaneyi Paşam'ın Python'una kurar
  akilli_ev.py teklif <soruldu|istemiyor|sifirla> ilk sohbetteki "akıllı evini bağlayalım mı" sorusunun durumu
"""
import argparse, base64, getpass, hashlib, hmac, json, os, re, secrets as _rnd, shutil, socket, ssl, struct
import subprocess, sys, time, unicodedata, urllib.error, urllib.parse, urllib.request
from pathlib import Path

try:
    import yapilandirma
    EV = yapilandirma.EV_KLASORU
except Exception:   # servis dışından (repo içinden) çalıştırıldıysa
    yapilandirma = None
    EV = Path(os.environ.get("PASAM_EV") or Path.home() / "Library" / "Application Support" / "Pasam")

KLASOR = Path(os.environ.get("AKILLI_EV_KLASOR") or EV / "akilli-ev")
CIHAZ_DOSYA = KLASOR / "cihazlar.json"
GIZLI_DOSYA = KLASOR / ".secrets"
TEKLIF_DOSYA = KLASOR / "teklif.json"
ZAMAN = 8


class Hata(Exception):
    pass


# ------------------------------------------------------------------ dosyalar

def _klasor():
    KLASOR.mkdir(parents=True, exist_ok=True)
    try: os.chmod(KLASOR, 0o700)
    except OSError: pass


def cihazlar() -> list:
    try: return json.loads(CIHAZ_DOSYA.read_text(encoding="utf-8")).get("cihazlar", [])
    except (OSError, ValueError): return []


def cihazlari_yaz(liste):
    _klasor()
    gecici = CIHAZ_DOSYA.with_suffix(".tmp")
    gecici.write_text(json.dumps({"cihazlar": liste}, ensure_ascii=False, indent=2), encoding="utf-8")
    os.replace(gecici, CIHAZ_DOSYA)


def _gizliler() -> dict:
    d = {}
    try:
        for s in GIZLI_DOSYA.read_text(encoding="utf-8").splitlines():
            if "=" in s and not s.lstrip().startswith("#"):
                k, v = s.split("=", 1); d[k.strip()] = v.strip()
    except OSError: pass
    return d


def gizli(ad, zorunlu=True):
    v = _gizliler().get(ad, "")
    if not v and zorunlu:
        raise Hata(f"{ad} anahtarı kayıtlı değil (akilli_ev.py gizli-yaz {ad} --panodan ya da eşleştirme)")
    return v


def gizli_yaz(ad, deger):
    if not re.fullmatch(r"[A-Z0-9_]+", ad): raise Hata("anahtar adı yalnız BÜYÜK harf, rakam ve _ olabilir")
    if "\n" in deger: raise Hata("anahtar tek satır olmalı")
    _klasor()
    d = _gizliler(); d[ad] = deger
    eski = os.umask(0o077)
    try:
        gecici = GIZLI_DOSYA.with_name(".secrets.tmp")
        gecici.write_text("# Paşam akıllı ev anahtarları: PAYLAŞMA, repoya koyma\n"
                          + "".join(f"{k}={v}\n" for k, v in d.items()), encoding="utf-8")
        os.chmod(gecici, 0o600); os.replace(gecici, GIZLI_DOSYA)
    finally: os.umask(eski)


def kimlik_yap(metin):
    s = unicodedata.normalize("NFKD", metin.translate(str.maketrans("ıİşŞğĞçÇöÖüÜ", "iIsSgGcCoOuU")))
    s = re.sub(r"[^A-Za-z0-9]+", "_", s.encode("ascii", "ignore").decode()).strip("_").upper()
    return s or "CIHAZ"


def gizli_adi(cihaz, son):
    return f"{cihaz['surucu'].upper()}_{cihaz.get('kimlik') or kimlik_yap(cihaz['ad'])}_{son}"


def _sade(m):
    m = m.lower().translate(str.maketrans("ıİşğçöüâî", "iisgcouai"))
    return re.sub(r"\s+", " ", re.sub(r"[^a-z0-9 ]", " ", m)).strip()


# ------------------------------------------------------------------ ağ yardımcıları

def http(url, yontem="GET", govde=None, basliklar=None, zaman=ZAMAN, guvensiz=False, ham=False):
    veri = govde if isinstance(govde, (bytes, type(None))) else json.dumps(govde).encode()
    b = {"Content-Type": "application/json"} if veri is not None and not isinstance(govde, bytes) else {}
    b.update(basliklar or {})
    istek = urllib.request.Request(url, data=veri, method=yontem, headers=b)
    baglam = ssl._create_unverified_context() if guvensiz else None
    try:
        with urllib.request.urlopen(istek, timeout=zaman, context=baglam) as y:
            icerik = y.read()
    except urllib.error.HTTPError as h:
        ic = h.read()[:300].decode("utf-8", "replace")
        raise Hata(f"{urllib.parse.urlsplit(url).netloc} HTTP {h.code}: {ic}")
    except (urllib.error.URLError, OSError) as h:
        raise Hata(f"{urllib.parse.urlsplit(url).netloc} cihazına ulaşılamadı ({getattr(h, 'reason', h)})")
    if ham: return icerik
    try: return json.loads(icerik) if icerik.strip() else {}
    except ValueError: return icerik.decode("utf-8", "replace")


def wol(mac, ip=None):
    """Wake-on-LAN sihirli paketi (yayın + tek hedef, port 9 ve 7)."""
    m = re.sub(r"[^0-9A-Fa-f]", "", mac or "")
    if len(m) != 12: raise Hata("TV'yi açmak için MAC adresi gerekli (ayar: mac=AA:BB:CC:DD:EE:FF)")
    paket = b"\xff" * 6 + bytes.fromhex(m) * 16
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        s.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
        for _ in range(3):
            for hedef in ["255.255.255.255"] + ([ip] if ip else []):
                for port in (9, 7):
                    try: s.sendto(paket, (hedef, port))
                    except OSError: pass
            time.sleep(0.2)


def _tekrar(deger, varsayilan=1):
    try: return max(1, min(20, abs(int(str(deger).strip("+-") or varsayilan))))
    except ValueError: return varsayilan


def _sayi(deger, ad="değer"):
    try: n = int(float(str(deger).replace("%", "").strip()))
    except (TypeError, ValueError): raise Hata(f"{ad} için sayı gerekli")
    return max(0, min(100, n))


def _ses_yon(deger):
    """'+3' / 'artir' → ('+', 3); '-2' / 'azalt' → ('-', 2); '25' → ('=', 25)."""
    d = _sade(str(deger or "+"))
    if d in ("", "artir", "ac", "yukselt", "arttir", "yukari"): return "+", 2
    if d in ("azalt", "kis", "dusur", "asagi"): return "-", 2
    if str(deger).strip().startswith(("+", "-")): return str(deger).strip()[0], _tekrar(deger)
    return "=", _sayi(deger, "ses")


# ------------------------------------------------------------------ sürücüler

class Surucu:
    ad = ""; aciklama = ""; ayarlar = ""; anahtarlar = ""; paket = None

    def __init__(self, cihaz):
        self.c, self.a = cihaz, cihaz.get("ayar", {})

    def ayar(self, k, zorunlu=True):
        v = self.a.get(k)
        if (v is None or v == "") and zorunlu: raise Hata(f"'{self.c['ad']}' için '{k}' ayarı eksik")
        return v

    def yap(self, eylem, deger):
        f = getattr(self, "e_" + eylem, None)
        if not f: raise Hata(f"{self.ad} sürücüsü '{eylem}' komutunu desteklemiyor")
        return f(deger)

    def e_durum(self, _):
        return "durum okunamıyor (sürücü desteklemiyor)"


class SamsungTV(Surucu):
    ad = "samsung_tv"
    aciklama = "Samsung Smart TV (Tizen, 2016+) yerel ağdan: kumanda tuşları, ses, kanal; açma Wake-on-LAN ile"
    ayarlar = "ip (zorunlu), mac (açmak için)"
    anahtarlar = "eşleştirmede TV'nin verdiği jeton (otomatik)"

    def _url(self):
        ad = base64.b64encode("Paşam".encode()).decode()
        j = gizli(gizli_adi(self.c, "JETON"), zorunlu=False)
        return (f"wss://{self.ayar('ip')}:8002/api/v2/channels/samsung.remote.control?name={ad}"
                + (f"&token={j}" if j else ""))

    def _baglan(self, bekle=8):
        from websockets.sync.client import connect
        try: ws = connect(self._url(), ssl=ssl._create_unverified_context(), open_timeout=6, close_timeout=2)
        except Exception as h: raise Hata(f"TV'ye bağlanılamadı (kapalı ya da ağda değil): {h}")
        son = time.time() + bekle
        while time.time() < son:
            try: m = json.loads(ws.recv(timeout=max(0.5, son - time.time())))
            except TimeoutError: break
            except Exception as h: ws.close(); raise Hata(f"TV bağlantıyı kapattı: {h}")
            if m.get("event") == "ms.channel.connect":
                j = (m.get("data") or {}).get("token")
                if j: gizli_yaz(gizli_adi(self.c, "JETON"), str(j))
                return ws
            if m.get("event") == "ms.channel.unauthorized":
                ws.close(); raise Hata("TV izin vermedi: TV ekranındaki soruda 'İzin ver' seçilmeli (akilli_ev.py esle)")
        ws.close(); raise Hata("TV cevap vermedi; TV ekranında izin sorusu çıktıysa 'İzin ver'e basıp tekrar dene")

    def tuslar(self, *tuslar):
        ws = self._baglan()
        try:
            for t in tuslar:
                ws.send(json.dumps({"method": "ms.remote.control", "params": {
                    "Cmd": "Click", "DataOfCmd": t, "Option": "false", "TypeOfRemote": "SendRemoteKey"}}))
                time.sleep(0.35)
        finally: ws.close()

    def acik_mi(self):
        try: d = http(f"http://{self.ayar('ip')}:8001/api/v2/", zaman=2)
        except Hata: return False
        return (d.get("device", {}).get("PowerState", "on") if isinstance(d, dict) else "on") == "on"

    def esle(self):
        print("TV ekranında 'Paşam bağlanmak istiyor' sorusu çıkacak: kumandayla 'İzin ver'i seç (30 sn).", flush=True)
        self._baglan(bekle=30).close()
        ek = ""
        if not self.a.get("mac"):   # açabilmek için MAC: TV'nin kendi bilgi sayfasından
            try:
                mac = http(f"http://{self.ayar('ip')}:8001/api/v2/", zaman=3).get("device", {}).get("wifiMac")
                if mac: self.c.setdefault("ayar", {})["mac"] = mac; ekle(self.c); ek = " MAC adresi de kaydedildi."
            except Exception: pass
        return "Samsung TV eşleşti; jeton kaydedildi." + ek

    def e_durum(self, _): return "açık" if self.acik_mi() else "kapalı (ya da ağda değil)"

    def e_ac(self, _):
        if self.acik_mi(): return "TV zaten açık"
        wol(self.a.get("mac"), self.a.get("ip"))
        for _ in range(12):
            time.sleep(1)
            if self.acik_mi(): return "TV açıldı"
        return ("açma sinyali gönderildi ama TV cevap vermedi (kablosuz TV'de Ayarlar > Genel > Ağ > Uzman Ayarları > "
                "'Mobil Cihazla Aç' açık olmalı)")

    def e_kapat(self, _):
        if not self.acik_mi(): return "TV zaten kapalı"
        self.tuslar("KEY_POWER"); return "TV kapatıldı"

    def e_ses(self, deger):
        yon, n = _ses_yon(deger)
        if yon == "=":
            govde = (f'<?xml version="1.0"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" '
                     f's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body>'
                     f'<u:SetVolume xmlns:u="urn:schemas-upnp-org:service:RenderingControl:1"><InstanceID>0</InstanceID>'
                     f'<Channel>Master</Channel><DesiredVolume>{n}</DesiredVolume></u:SetVolume></s:Body></s:Envelope>')
            http(f"http://{self.ayar('ip')}:9197/upnp/control/RenderingControl1", "POST", govde.encode(),
                 {"Content-Type": 'text/xml; charset="utf-8"',
                  "SOAPACTION": '"urn:schemas-upnp-org:service:RenderingControl:1#SetVolume"'})
            return f"TV sesi {n} yapıldı"
        self.tuslar(*(["KEY_VOLUP" if yon == "+" else "KEY_VOLDOWN"] * n))
        return f"TV sesi {n} kademe {'açıldı' if yon == '+' else 'kısıldı'}"

    def e_sessiz(self, _): self.tuslar("KEY_MUTE"); return "TV sessiz tuşuna basıldı"

    def e_kanal(self, deger):
        d = _sade(str(deger or ""))
        if d in ("yukari", "sonraki", "ileri", "+"): self.tuslar("KEY_CHUP"); return "sonraki kanal"
        if d in ("asagi", "onceki", "geri", "-"): self.tuslar("KEY_CHDOWN"); return "önceki kanal"
        if not d.isdigit(): raise Hata("kanal numara, 'yukari' ya da 'asagi' olmalı")
        self.tuslar(*[f"KEY_{r}" for r in d], "KEY_ENTER"); return f"{d}. kanal açıldı"

    TUS = {"ev": "KEY_HOME", "ana": "KEY_HOME", "geri": "KEY_RETURN", "tamam": "KEY_ENTER", "ok": "KEY_ENTER",
           "yukari": "KEY_UP", "asagi": "KEY_DOWN", "sol": "KEY_LEFT", "sag": "KEY_RIGHT", "kaynak": "KEY_SOURCE",
           "menu": "KEY_MENU", "oynat": "KEY_PLAY", "duraklat": "KEY_PAUSE", "durdur": "KEY_STOP"}

    def e_tus(self, deger):
        t = self.TUS.get(_sade(str(deger or "")), str(deger or "").upper())
        if not t.startswith("KEY_"): t = "KEY_" + t
        self.tuslar(t); return f"{t} tuşuna basıldı"


class LGTV(Surucu):
    ad = "lg_tv"
    aciklama = "LG webOS TV yerel ağdan (aiowebostv kütüphanesi): kapatma, ses, kanal, tuş; açma Wake-on-LAN ile"
    ayarlar = "ip (zorunlu), mac (açmak için)"
    anahtarlar = "eşleştirmede TV'nin verdiği client-key (otomatik)"
    paket = "aiowebostv"

    def _calis(self, islem):
        try: from aiowebostv import WebOsClient
        except ImportError: raise Hata("LG sürücüsü için kütüphane yok: akilli_ev.py paket lg")
        import asyncio
        anahtar_adi = gizli_adi(self.c, "ANAHTAR")

        async def akis():
            c = WebOsClient(self.ayar("ip"), client_key=gizli(anahtar_adi, zorunlu=False) or None)
            try: await asyncio.wait_for(c.connect(), 40)
            except Exception as h: raise Hata(f"LG TV'ye bağlanılamadı (kapalı ya da izin verilmedi): {h}")
            try:
                if c.client_key and c.client_key != gizli(anahtar_adi, zorunlu=False):
                    gizli_yaz(anahtar_adi, c.client_key)
                return await islem(c)
            finally:
                await c.disconnect()
        return asyncio.run(akis())

    def acik_mi(self):
        try:
            with socket.create_connection((self.ayar("ip"), 3001), 2): return True
        except OSError:
            try:
                with socket.create_connection((self.ayar("ip"), 3000), 2): return True
            except OSError: return False

    def esle(self):
        print("LG TV ekranında bağlantı isteği çıkacak: kumandayla 'Kabul et'i seç (40 sn).", flush=True)
        async def bos(c): return None
        self._calis(bos); return "LG TV eşleşti; anahtar kaydedildi."

    def e_durum(self, _): return "açık" if self.acik_mi() else "kapalı (ya da ağda değil)"

    def e_ac(self, _):
        if self.acik_mi(): return "TV zaten açık"
        wol(self.a.get("mac"), self.a.get("ip"))
        for _ in range(12):
            time.sleep(1)
            if self.acik_mi(): return "TV açıldı"
        return "açma sinyali gönderildi ama TV cevap vermedi (TV ayarlarında 'Mobil ile aç / LG Connect Apps' açık olmalı)"

    def e_kapat(self, _):
        async def f(c): await c.power_off()
        self._calis(f); return "TV kapatıldı"

    def e_ses(self, deger):
        yon, n = _ses_yon(deger)
        async def f(c):
            if yon == "=": await c.set_volume(n)
            else:
                for _ in range(n): await (c.volume_up() if yon == "+" else c.volume_down())
        self._calis(f)
        return f"TV sesi {n} yapıldı" if yon == "=" else f"TV sesi {n} kademe {'açıldı' if yon == '+' else 'kısıldı'}"

    def e_sessiz(self, _):
        async def f(c): await c.set_mute(not getattr(c, "is_muted", False))
        self._calis(f); return "TV sessiz modu değişti"

    def e_kanal(self, deger):
        d = _sade(str(deger or ""))
        async def f(c):
            if d in ("yukari", "sonraki", "ileri", "+"): await c.channel_up()
            elif d in ("asagi", "onceki", "geri", "-"): await c.channel_down()
            elif d.isdigit():
                for r in d: await c.button(r)
                await c.button("ENTER")
            else: raise Hata("kanal numara, 'yukari' ya da 'asagi' olmalı")
        self._calis(f); return f"kanal: {d}"

    def e_tus(self, deger):
        t = {"ev": "HOME", "geri": "BACK", "tamam": "ENTER", "yukari": "UP", "asagi": "DOWN", "sol": "LEFT",
             "sag": "RIGHT", "menu": "MENU"}.get(_sade(str(deger or "")), str(deger or "").upper())
        async def f(c): await c.button(t)
        self._calis(f); return f"{t} tuşuna basıldı"


class Hue(Surucu):
    ad = "hue"
    aciklama = "Philips Hue köprüsü, yerel REST API (ampul ya da oda/grup)"
    ayarlar = "ip (köprü), isik=<no> ya da grup=<no>"
    anahtarlar = "HUE_KULLANICI (köprü düğmesiyle eşleştirmede otomatik)"

    def _taban(self): return f"http://{self.ayar('ip')}/api/{gizli('HUE_KULLANICI')}"

    def _yaz(self, durum):
        if self.a.get("grup") not in (None, ""): yol = f"groups/{self.a['grup']}/action"
        else: yol = f"lights/{self.ayar('isik')}/state"
        sonuc = http(f"{self._taban()}/{yol}", "PUT", durum)
        if isinstance(sonuc, list) and sonuc and "error" in sonuc[0]:
            raise Hata("Hue: " + sonuc[0]["error"].get("description", "hata"))

    def esle(self):
        ip = self.ayar("ip")
        print("Hue köprüsünün üstündeki yuvarlak düğmeye bas (30 sn içinde).", flush=True)
        for _ in range(30):
            r = http(f"http://{ip}/api", "POST", {"devicetype": "pasam#mac"})
            if isinstance(r, list) and r and "success" in r[0]:
                gizli_yaz("HUE_KULLANICI", r[0]["success"]["username"]); return "Hue köprüsü eşleşti."
            time.sleep(1)
        raise Hata("köprü düğmesine basılmadı")

    def e_ac(self, _): self._yaz({"on": True}); return "açıldı"
    def e_kapat(self, _): self._yaz({"on": False}); return "kapatıldı"

    def e_parlaklik(self, deger):
        n = _sayi(deger, "parlaklık"); self._yaz({"on": n > 0, "bri": max(1, round(n * 2.54))})
        return f"parlaklık %{n}"

    def e_durum(self, _):
        if self.a.get("grup") not in (None, ""):
            d = http(f"{self._taban()}/groups/{self.a['grup']}"); acik = d.get("state", {}).get("any_on")
        else:
            d = http(f"{self._taban()}/lights/{self.ayar('isik')}"); acik = d.get("state", {}).get("on")
        return "açık" if acik else "kapalı"


class Tuya(Surucu):
    ad = "tuya"
    aciklama = "Tuya / Smart Life cihazları (priz, ampul, şalter): önce yerel ağ, olmazsa Tuya bulut API (tinytuya)"
    ayarlar = "id (cihaz kimliği), ip (yoksa ağda aranır), surum (3.3 / 3.4 / 3.5), anahtar_dp (varsayılan 1), bolge (bulut: eu/us/cn/in)"
    anahtarlar = "TUYA_<KİMLİK>_YEREL (local key, ice-aktar tuya yazar); bulut için TUYA_ERISIM_KIMLIGI, TUYA_ERISIM_SIRRI"
    paket = "tinytuya"

    def _tt(self):
        try: import tinytuya; return tinytuya
        except ImportError: raise Hata("Tuya sürücüsü için kütüphane yok: akilli_ev.py paket tuya")

    def _yerel(self):
        tt = self._tt(); anahtar = gizli(gizli_adi(self.c, "YEREL"), zorunlu=False)
        if not anahtar: return None
        sinif = tt.BulbDevice if self.c.get("tur") == "isik" else tt.OutletDevice
        d = sinif(self.ayar("id"), self.a.get("ip") or "Auto", anahtar, version=float(self.a.get("surum") or 3.3))
        d.set_socketTimeout(4); d.set_socketRetryLimit(1)
        return d

    def _bulut(self, komutlar):
        tt = self._tt()
        bulut = tt.Cloud(apiRegion=self.a.get("bolge") or "eu", apiKey=gizli("TUYA_ERISIM_KIMLIGI"),
                         apiSecret=gizli("TUYA_ERISIM_SIRRI"))
        r = bulut.sendcommand(self.ayar("id"), {"commands": komutlar})
        if not (isinstance(r, dict) and r.get("success")): raise Hata(f"Tuya bulut komutu reddetti: {r}")

    def _anahtar(self, acik):
        dp = int(self.a.get("anahtar_dp") or 1)
        d = self._yerel()
        if d is not None:
            r = d.set_status(acik, switch=dp)
            if not (isinstance(r, dict) and r.get("Error")): return "açıldı" if acik else "kapatıldı"
        self._bulut([{"code": self.a.get("anahtar_kod") or ("switch_led" if self.c.get("tur") == "isik" else "switch_1"),
                      "value": acik}])
        return ("açıldı" if acik else "kapatıldı") + " (bulut üzerinden)"

    def e_ac(self, _): return self._anahtar(True)
    def e_kapat(self, _): return self._anahtar(False)

    def e_parlaklik(self, deger):
        n = _sayi(deger, "parlaklık"); d = self._yerel()
        if d is None or not hasattr(d, "set_brightness_percentage"): raise Hata("parlaklık yalnız yerel anahtarlı ampulde")
        d.set_brightness_percentage(max(1, n)); return f"parlaklık %{n}"

    def e_durum(self, _):
        d = self._yerel()
        if d is None: return "durum yalnız yerel anahtarla okunur"
        r = d.status(); dps = (r or {}).get("dps") or {}
        v = dps.get(str(self.a.get("anahtar_dp") or 1), dps.get("20"))
        return "açık" if v is True else "kapalı" if v is False else f"okunamadı ({(r or {}).get('Error', 'yanıt yok')})"


EWELINK_BOLGE = {"+90": "as", "+86": "cn", "+1": "us", "+55": "us", "+52": "us"}


class Ewelink(Surucu):
    ad = "ewelink"
    aciklama = "eWeLink / Sonoff (priz, şalter, ampul) resmi v2 bulut API"
    ayarlar = "id (deviceid), kanal (çok kanallı şalterde 0,1,2…)"
    anahtarlar = "EWELINK_APPID, EWELINK_SECRET (dev.ewelink.cc), EWELINK_AT / EWELINK_RT / EWELINK_BOLGE (giriş yazar)"

    @staticmethod
    def host(bolge): return "https://cn-apia.coolkit.cn" if bolge == "cn" else f"https://{bolge}-apia.coolkit.cc"

    @staticmethod
    def imzali(url, govde: dict):
        bayt = json.dumps(govde, separators=(",", ":")).encode()
        imza = base64.b64encode(hmac.new(gizli("EWELINK_SECRET").encode(), bayt, hashlib.sha256).digest()).decode()
        r = http(url, "POST", bayt, {"Content-Type": "application/json", "X-CK-Appid": gizli("EWELINK_APPID"),
                                     "X-CK-Nonce": _rnd.token_hex(4), "Authorization": "Sign " + imza})
        if r.get("error"): raise Hata(f"eWeLink: {r.get('msg') or r.get('error')}")
        return r.get("data", {})

    @classmethod
    def bearer(cls, yol, govde=None, yenile=True):
        bolge = gizli("EWELINK_BOLGE", zorunlu=False) or "eu"
        r = http(cls.host(bolge) + yol, "POST" if govde is not None else "GET", govde,
                 {"X-CK-Appid": gizli("EWELINK_APPID"), "Authorization": "Bearer " + gizli("EWELINK_AT")})
        if r.get("error") in (401, 402) and yenile:      # jeton süresi bitti: yenile, bir kez daha dene
            d = cls.imzali(cls.host(bolge) + "/v2/user/refresh", {"rt": gizli("EWELINK_RT")})
            gizli_yaz("EWELINK_AT", d["at"]); d.get("rt") and gizli_yaz("EWELINK_RT", d["rt"])
            return cls.bearer(yol, govde, yenile=False)
        if r.get("error"): raise Hata(f"eWeLink: {r.get('msg') or r.get('error')} (gerekirse: akilli_ev.py giris ewelink)")
        return r.get("data", {})

    def _anahtar(self, acik):
        v = "on" if acik else "off"
        kanal = self.a.get("kanal")
        params = {"switches": [{"switch": v, "outlet": int(kanal)}]} if kanal not in (None, "") else {"switch": v}
        self.bearer("/v2/device/thing/status", {"type": 1, "id": self.ayar("id"), "params": params})
        return "açıldı" if acik else "kapatıldı"

    def e_ac(self, _): return self._anahtar(True)
    def e_kapat(self, _): return self._anahtar(False)

    def e_parlaklik(self, deger):
        n = _sayi(deger, "parlaklık")
        self.bearer("/v2/device/thing/status", {"type": 1, "id": self.ayar("id"), "params": {"brightness": max(1, n)}})
        return f"parlaklık %{n}"

    def e_durum(self, _):
        d = self.bearer(f"/v2/device/thing/status?type=1&id={urllib.parse.quote(self.ayar('id'))}&params=switch%7Cswitches")
        p = d.get("params", {}); kanal = self.a.get("kanal")
        if kanal not in (None, "") and p.get("switches"):
            p = next((s for s in p["switches"] if s.get("outlet") == int(kanal)), {})
        return {"on": "açık", "off": "kapalı"}.get(p.get("switch"), "bilinmiyor (cihaz çevrimdışı olabilir)")


class SmartThings(Surucu):
    ad = "smartthings"
    aciklama = "Samsung SmartThings bulut API (SmartThings'e bağlı her cihaz; Samsung TV dahil)"
    ayarlar = "id (cihaz kimliği)"
    anahtarlar = "SMARTTHINGS_JETON (account.smartthings.com/tokens; yeni jetonlar 24 saat geçerli, bkz. belge)"

    def _komut(self, yetenek, komut, *arg):
        govde = {"commands": [{"component": "main", "capability": yetenek, "command": komut, "arguments": list(arg)}]}
        http(f"https://api.smartthings.com/v1/devices/{self.ayar('id')}/commands", "POST", govde,
             {"Authorization": "Bearer " + gizli("SMARTTHINGS_JETON")})

    def e_ac(self, _): self._komut("switch", "on"); return "açıldı"
    def e_kapat(self, _): self._komut("switch", "off"); return "kapatıldı"
    def e_parlaklik(self, d): n = _sayi(d, "parlaklık"); self._komut("switchLevel", "setLevel", n); return f"parlaklık %{n}"
    def e_sessiz(self, _): self._komut("audioMute", "mute"); return "sessize alındı"

    def e_ses(self, deger):
        yon, n = _ses_yon(deger)
        if yon == "=": self._komut("audioVolume", "setVolume", n); return f"ses {n} yapıldı"
        for _ in range(n): self._komut("audioVolume", "volumeUp" if yon == "+" else "volumeDown")
        return f"ses {n} kademe {'açıldı' if yon == '+' else 'kısıldı'}"

    def e_kanal(self, deger):
        d = _sade(str(deger or ""))
        if d in ("yukari", "sonraki", "+"): self._komut("tvChannel", "channelUp")
        elif d in ("asagi", "onceki", "-"): self._komut("tvChannel", "channelDown")
        elif d.isdigit(): self._komut("tvChannel", "setTvChannel", d)
        else: raise Hata("kanal numara, 'yukari' ya da 'asagi' olmalı")
        return f"kanal: {d}"

    def e_durum(self, _):
        d = http(f"https://api.smartthings.com/v1/devices/{self.ayar('id')}/status",
                 basliklar={"Authorization": "Bearer " + gizli("SMARTTHINGS_JETON")})
        v = d.get("components", {}).get("main", {}).get("switch", {}).get("switch", {}).get("value")
        return {"on": "açık", "off": "kapalı"}.get(v, "bilinmiyor")


class Xiaomi(Surucu):
    ad = "xiaomi"
    aciklama = "Xiaomi / Mi Home (MIoT) cihazları yerel ağdan (python-miio); Yeelight dahil"
    ayarlar = "ip, guc=siid/piid (varsayılan 2/1), parlaklik=siid/piid (varsayılan 2/2)"
    anahtarlar = "XIAOMI_<KİMLİK>_JETON (32 haneli token; Xiaomi-cloud-tokens-extractor ile)"
    paket = "python-miio"

    def _cihaz(self):
        try: from miio import MiotDevice
        except ImportError: raise Hata("Xiaomi sürücüsü için kütüphane yok: akilli_ev.py paket xiaomi")
        return MiotDevice(self.ayar("ip"), gizli(gizli_adi(self.c, "JETON")), timeout=5)

    def _ozellik(self, ad, vars_):
        s, p = str(self.a.get(ad) or vars_).split("/"); return int(s), int(p)

    def e_ac(self, _): self._cihaz().set_property_by(*self._ozellik("guc", "2/1"), True); return "açıldı"
    def e_kapat(self, _): self._cihaz().set_property_by(*self._ozellik("guc", "2/1"), False); return "kapatıldı"

    def e_parlaklik(self, deger):
        n = _sayi(deger, "parlaklık"); self._cihaz().set_property_by(*self._ozellik("parlaklik", "2/2"), max(1, n))
        return f"parlaklık %{n}"

    def e_durum(self, _):
        s, p = self._ozellik("guc", "2/1")
        r = self._cihaz().get_property_by(s, p)
        v = r[0].get("value") if r else None
        return "açık" if v is True else "kapalı" if v is False else "bilinmiyor"


class HomeAssistant(Surucu):
    ad = "homeassistant"
    aciklama = "Home Assistant köprüsü (REST): HA'ya bağlanan her marka (Google Home, Matter, Zigbee, LG ThinQ …)"
    ayarlar = "url (ör. http://homeassistant.local:8123), varlik (entity_id, ör. light.salon)"
    anahtarlar = "HOMEASSISTANT_JETON (HA > Profil > Güvenlik > Uzun ömürlü erişim jetonu)"

    def _servis(self, alan, servis, **veri):
        http(f"{self.ayar('url').rstrip('/')}/api/services/{alan}/{servis}", "POST",
             {"entity_id": self.ayar("varlik"), **veri}, {"Authorization": "Bearer " + gizli("HOMEASSISTANT_JETON")})

    def _alan(self): return self.ayar("varlik").split(".")[0]

    def e_ac(self, _): self._servis("homeassistant", "turn_on"); return "açıldı"
    def e_kapat(self, _): self._servis("homeassistant", "turn_off"); return "kapatıldı"
    def e_parlaklik(self, d): n = _sayi(d, "parlaklık"); self._servis("light", "turn_on", brightness_pct=n); return f"parlaklık %{n}"
    def e_sessiz(self, _): self._servis("media_player", "volume_mute", is_volume_muted=True); return "sessize alındı"

    def e_ses(self, deger):
        yon, n = _ses_yon(deger)
        if yon == "=": self._servis("media_player", "volume_set", volume_level=n / 100); return f"ses {n} yapıldı"
        for _ in range(n): self._servis("media_player", "volume_up" if yon == "+" else "volume_down")
        return f"ses {n} kademe {'açıldı' if yon == '+' else 'kısıldı'}"

    def e_kanal(self, deger):
        d = _sade(str(deger or ""))
        if d in ("yukari", "sonraki", "+"): self._servis("media_player", "media_next_track")
        elif d in ("asagi", "onceki", "-"): self._servis("media_player", "media_previous_track")
        elif d.isdigit(): self._servis("media_player", "play_media", media_content_id=d, media_content_type="channel")
        else: raise Hata("kanal numara, 'yukari' ya da 'asagi' olmalı")
        return f"kanal: {d}"

    def e_durum(self, _):
        d = http(f"{self.ayar('url').rstrip('/')}/api/states/{self.ayar('varlik')}",
                 basliklar={"Authorization": "Bearer " + gizli("HOMEASSISTANT_JETON")})
        return {"on": "açık", "off": "kapalı", "playing": "açık (oynatıyor)", "idle": "açık"}.get(d.get("state"), d.get("state"))


class Kisayol(Surucu):
    ad = "kisayol"
    aciklama = "Apple Ev (HomeKit/Matter) ya da başka her şey için macOS Kısayollar köprüsü: her eylem bir kısayol"
    ayarlar = "ac=<kısayol adı>, kapat=<kısayol adı>, durum=<metin döndüren kısayol> (isteğe bağlı), ses/kanal… da olur"
    anahtarlar = "yok"

    def yap(self, eylem, deger):
        ad = self.a.get(eylem)
        if not ad: raise Hata(f"'{self.c['ad']}' için '{eylem}' kısayolu tanımlı değil (ayar: {eylem}=<kısayol adı>)")
        if not shutil.which("shortcuts"): raise Hata("Kısayollar yalnız macOS'ta var")
        komut = ["shortcuts", "run", ad]
        r = subprocess.run(komut, input=str(deger or "").encode(), capture_output=True, timeout=60)
        if r.returncode: raise Hata(f"kısayol çalışmadı: {r.stderr.decode('utf-8', 'replace')[:200]}")
        cikti = r.stdout.decode("utf-8", "replace").strip()
        return cikti or ("açıldı" if eylem == "ac" else "kapatıldı" if eylem == "kapat" else "yapıldı")


class Http(Surucu):
    ad = "http"
    aciklama = ("Yerel HTTP API'si olan her cihaz (Shelly, Tasmota, WLED, LG ThinQ Connect…): her eylem bir istek. "
                "URL/başlık/gövdede {gizli:AD} yazılırsa .secrets'tan doldurulur, {deger} komut değeriyle")
    ayarlar = "ac=<url> kapat=<url> [durum=<url> durum_alan=<json alanı>] [yontem=GET|POST] [govde_ac=<json>] [baslik=Ad: değer]"
    anahtarlar = "isteğe bağlı, istediğin adla (gizli-yaz)"

    def _doldur(self, metin, deger):
        metin = re.sub(r"\{gizli:([A-Z0-9_]+)\}", lambda m: gizli(m.group(1)), str(metin))
        return metin.replace("{deger}", urllib.parse.quote(str(deger if deger is not None else "")))

    def yap(self, eylem, deger):
        url = self.a.get(eylem)
        if not url: raise Hata(f"'{self.c['ad']}' için '{eylem}' adresi tanımlı değil")
        basliklar = {}
        for b in [self.a.get("baslik")] + list(self.a.get("basliklar") or []):
            if b and ":" in b: k, v = b.split(":", 1); basliklar[k.strip()] = self._doldur(v.strip(), deger)
        govde = self.a.get("govde_" + eylem)
        govde = self._doldur(govde, deger).encode() if govde else None
        if govde: basliklar.setdefault("Content-Type", "application/json")
        r = http(self._doldur(url, deger), self.a.get("yontem_" + eylem) or self.a.get("yontem") or ("POST" if govde else "GET"),
                 govde, basliklar)
        if eylem == "durum":
            alan = self.a.get("durum_alan")
            if alan and isinstance(r, dict):
                for k in alan.split("."): r = r.get(k) if isinstance(r, dict) else None
            return {True: "açık", False: "kapalı", "ON": "açık", "OFF": "kapalı", "on": "açık", "off": "kapalı"}.get(r, str(r)[:120])
        return "açıldı" if eylem == "ac" else "kapatıldı" if eylem == "kapat" else "yapıldı"


SURUCULER = {s.ad: s for s in (SamsungTV, LGTV, Hue, Tuya, Ewelink, SmartThings, Xiaomi, HomeAssistant, Kisayol, Http)}
PAKETLER = {"tuya": "tinytuya", "xiaomi": "python-miio", "lg": "aiowebostv"}


# ------------------------------------------------------------------ eylemler ve cihaz bulma

EYLEM = {"ac": "ac", "acik": "ac", "yak": "ac", "on": "ac", "calistir": "ac",
         "kapat": "kapat", "kapa": "kapat", "sondur": "kapat", "off": "kapat",
         "durum": "durum", "ne durumda": "durum", "acik mi": "durum",
         "ses": "ses", "sesi ac": "ses+", "sesi artir": "ses+", "sesi arttir": "ses+", "sesi yukselt": "ses+",
         "sesi kis": "ses-", "sesi azalt": "ses-", "sesi dusur": "ses-",
         "sessiz": "sessiz", "sessize al": "sessiz", "sustur": "sessiz",
         "kanal": "kanal", "kanal degistir": "kanal", "sonraki kanal": "kanal+", "onceki kanal": "kanal-",
         "parlaklik": "parlaklik", "isik seviyesi": "parlaklik", "tus": "tus", "tusa bas": "tus"}


def eylem_coz(eylem, deger):
    e = EYLEM.get(_sade(eylem))
    if e is None: raise Hata(f"'{eylem}' anlaşılmadı. Eylemler: ac, kapat, durum, ses, sessiz, kanal, parlaklik, tus")
    if e in ("ses+", "ses-"):
        n = str(deger).lstrip("+-") if deger is not None and str(deger).lstrip("+-").isdigit() else "2"
        return "ses", e[-1] + n
    if e in ("kanal+", "kanal-"): return "kanal", "yukari" if e.endswith("+") else "asagi"
    return e, deger


def bul(sorgu) -> list:
    """Ada, takma ada ya da odaya göre cihazlar. 'hepsi' → tümü."""
    liste, s = cihazlar(), _sade(sorgu)
    if s in ("hepsi", "tumu", "her sey", "butun cihazlar", "tum cihazlar"): return liste
    tam = [c for c in liste if s in [_sade(c["ad"])] + [_sade(t) for t in c.get("takma", [])]]
    if tam: return tam
    oda = [c for c in liste if c.get("oda") and _sade(c["oda"]) == s]
    if oda: return oda
    parca = [c for c in liste if s and (s in _sade(c["ad"]) or any(s in _sade(t) for t in c.get("takma", [])))]
    if parca: return parca
    kelime = set(s.split())
    return [c for c in liste if kelime and kelime <= set(_sade(" ".join([c["ad"], c.get("oda", ""), *c.get("takma", [])])).split())]


def calistir(c, eylem, deger):
    s = SURUCULER.get(c.get("surucu"))
    if not s: raise Hata(f"bilinmeyen sürücü: {c.get('surucu')}")
    return s(c).yap(eylem, deger)


# ------------------------------------------------------------------ keşif

def kesfet(sure=4):
    bulunan = {}
    ms = ("M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 2\r\nST: ssdp:all\r\n\r\n").encode()
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_UDP) as s:
        s.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_TTL, 2); s.settimeout(0.5)
        for _ in range(2): s.sendto(ms, ("239.255.255.250", 1900))
        son = time.time() + sure
        while time.time() < son:
            try: veri, (ip, _) = s.recvfrom(4096)
            except socket.timeout: continue
            except OSError: break
            t = veri.decode("utf-8", "replace")
            b = {k.strip().upper(): v.strip() for k, _, v in (l.partition(":") for l in t.split("\r\n")) if v}
            iz = " ".join([b.get("ST", ""), b.get("SERVER", ""), b.get("USN", "")]).lower()
            tur = ("Samsung TV → samsung_tv" if "samsung" in iz and ("tv" in iz or "remotecontrol" in iz) else
                   "LG webOS TV → lg_tv" if "webos" in iz or "lge" in iz else
                   "Philips Hue köprüsü → hue" if "ipbridge" in iz or "hue" in iz else
                   "Roku" if "roku" in iz else "Sonos" if "sonos" in iz else
                   "Android TV / Chromecast" if "dial" in iz and "google" in iz else None)
            if tur: bulunan.setdefault(ip, tur)
    try:
        for k in http("https://discovery.meethue.com", zaman=4):
            bulunan.setdefault(k.get("internalipaddress"), "Philips Hue köprüsü → hue")
    except Exception: pass
    if shutil.which("dns-sd"):     # macOS mDNS: eWeLink LAN, Shelly, HomeKit, Home Assistant, Chromecast
        for tip, ad in (("_ewelink._tcp", "eWeLink/Sonoff (yerel)"), ("_shelly._tcp", "Shelly → http"),
                        ("_hap._tcp", "HomeKit cihazı → kisayol"), ("_home-assistant._tcp", "Home Assistant → homeassistant"),
                        ("_googlecast._tcp", "Chromecast / Google TV")):
            try:
                p = subprocess.Popen(["dns-sd", "-B", tip, "local."], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
                time.sleep(1.5); p.terminate(); cikti = p.communicate(timeout=2)[0].decode("utf-8", "replace")
            except Exception: continue
            adlar = [l.split(tip + ".", 1)[-1].strip() for l in cikti.splitlines() if " Add " in l]
            if adlar: bulunan[f"mDNS {tip}"] = f"{ad}: {len(adlar)} cihaz ({', '.join(sorted(set(adlar))[:4])})"
    return bulunan


# ------------------------------------------------------------------ hesaptan içe aktarma / giriş

def ewelink_giris(sifreyle=False):
    gizli("EWELINK_APPID"); gizli("EWELINK_SECRET")
    if sifreyle:
        if not sys.stdin.isatty(): raise Hata("şifreli giriş yalnız Terminal'de, kullanıcı kendisi yazarak yapılır")
        hesap = input("eWeLink e-posta ya da telefon: ").strip()
        ulke = (input("Ülke kodu [+90]: ").strip() or "+90")
        sifre = getpass.getpass("eWeLink şifresi (ekranda görünmez, kaydedilmez): ")
        govde = {"countryCode": ulke, "password": sifre, ("email" if "@" in hesap else "phoneNumber"): hesap}
        bolge = EWELINK_BOLGE.get(ulke, "eu")
        d = Ewelink.imzali(Ewelink.host(bolge) + "/v2/user/login", govde)
        if d.get("region") and d["region"] != bolge:
            bolge = d["region"]; d = Ewelink.imzali(Ewelink.host(bolge) + "/v2/user/login", govde)
        del sifre
        gizli_yaz("EWELINK_AT", d["at"]); gizli_yaz("EWELINK_RT", d["rt"]); gizli_yaz("EWELINK_BOLGE", d.get("region") or bolge)
        return "eWeLink girişi tamam."
    # OAuth: tarayıcıda eWeLink giriş sayfası açılır; dönüş bu Mac'teki geçici sunucuya gelir
    from http.server import BaseHTTPRequestHandler, HTTPServer
    port = 47812; donus = f"http://127.0.0.1:{port}/ewelink"; durum = _rnd.token_hex(8)
    seq = str(int(time.time() * 1000)); appid = gizli("EWELINK_APPID")
    imza = base64.b64encode(hmac.new(gizli("EWELINK_SECRET").encode(), f"{appid}_{seq}".encode(), hashlib.sha256).digest()).decode()
    url = ("https://c2ccdn.coolkit.cc/oauth/index.html?" + urllib.parse.urlencode({
        "state": durum, "clientId": appid, "authorization": imza, "seq": seq, "redirectUrl": donus,
        "nonce": _rnd.token_hex(4), "grantType": "authorization_code", "showQRCode": "false"}))
    gelen = {}

    class Yakala(BaseHTTPRequestHandler):
        def do_GET(self):
            q = dict(urllib.parse.parse_qsl(urllib.parse.urlsplit(self.path).query)); gelen.update(q)
            self.send_response(200); self.send_header("Content-Type", "text/html; charset=utf-8"); self.end_headers()
            self.wfile.write("<h2>Paşam: eWeLink bağlandı, bu sekmeyi kapatabilirsin.</h2>".encode())
        def log_message(self, *a): pass

    sunucu = HTTPServer(("127.0.0.1", port), Yakala); sunucu.timeout = 5
    print(f"Tarayıcıda eWeLink girişi açılıyor (redirect adresi dev.ewelink.cc'de {donus} olmalı). 5 dk bekliyorum.", flush=True)
    subprocess.run(["open", url]) if sys.platform == "darwin" else print(url)
    son = time.time() + 300
    while time.time() < son and "code" not in gelen: sunucu.handle_request()
    sunucu.server_close()
    if gelen.get("state") != durum or "code" not in gelen: raise Hata("eWeLink girişi tamamlanmadı")
    bolge = gelen.get("region") or "eu"
    d = Ewelink.imzali(Ewelink.host(bolge) + "/v2/user/oauth/token",
                       {"code": gelen["code"], "redirectUrl": donus, "grantType": "authorization_code"})
    gizli_yaz("EWELINK_AT", d["accessToken"]); gizli_yaz("EWELINK_RT", d.get("refreshToken", "")); gizli_yaz("EWELINK_BOLGE", bolge)
    return "eWeLink hesabı bağlandı."


def ice_aktar(kaynak, dosya=None):
    yeni = []
    if kaynak == "ewelink":
        for t in Ewelink.bearer("/v2/device/thing?num=0&lang=en").get("thingList", []):
            d = t.get("itemData") or {}
            if not d.get("deviceid"): continue
            sw = (d.get("params") or {}).get("switches")
            if sw and len(sw) > 1:
                for i in range(len(sw)):
                    yeni.append({"ad": f"{d.get('name')} {i + 1}", "surucu": "ewelink", "tur": "priz",
                                 "ayar": {"id": d["deviceid"], "kanal": i}})
            else: yeni.append({"ad": d.get("name") or d["deviceid"], "surucu": "ewelink", "tur": "priz", "ayar": {"id": d["deviceid"]}})
    elif kaynak == "hue":
        hue = next((c for c in cihazlar() if c["surucu"] == "hue"), None)
        ip = (hue or {}).get("ayar", {}).get("ip") or dosya
        if not ip: raise Hata("Hue köprüsünün IP'sini ver: akilli_ev.py ice-aktar hue <ip> (önce esle)")
        taban = f"http://{ip}/api/{gizli('HUE_KULLANICI')}"
        for no, l in (http(taban + "/lights") or {}).items():
            yeni.append({"ad": l.get("name", f"Hue {no}"), "surucu": "hue", "tur": "isik", "ayar": {"ip": ip, "isik": no}})
        for no, g in (http(taban + "/groups") or {}).items():
            if g.get("type") in ("Room", "Zone"):
                yeni.append({"ad": g.get("name", f"Oda {no}") + " ışıkları", "oda": g.get("name"), "surucu": "hue",
                             "tur": "isik", "ayar": {"ip": ip, "grup": no}})
    elif kaynak == "smartthings":
        d = http("https://api.smartthings.com/v1/devices", basliklar={"Authorization": "Bearer " + gizli("SMARTTHINGS_JETON")})
        for x in d.get("items", []):
            yetenek = {c["id"] for comp in x.get("components", []) for c in comp.get("capabilities", [])}
            if "switch" not in yetenek: continue
            tur = "tv" if "tvChannel" in yetenek or "samsungvd.mediaInputSource" in yetenek else "isik" if "switchLevel" in yetenek else "priz"
            yeni.append({"ad": x.get("label") or x.get("name"), "surucu": "smartthings", "tur": tur, "ayar": {"id": x["deviceId"]}})
    elif kaynak == "homeassistant":
        ha = next((c for c in cihazlar() if c["surucu"] == "homeassistant"), None)
        url = (dosya or (ha or {}).get("ayar", {}).get("url") or "http://homeassistant.local:8123").rstrip("/")
        for s in http(url + "/api/states", basliklar={"Authorization": "Bearer " + gizli("HOMEASSISTANT_JETON")}):
            alan = s["entity_id"].split(".")[0]
            if alan not in ("light", "switch", "media_player", "climate", "fan", "cover"): continue
            tur = {"light": "isik", "switch": "priz", "media_player": "tv", "climate": "klima"}.get(alan, "diger")
            yeni.append({"ad": s.get("attributes", {}).get("friendly_name") or s["entity_id"], "surucu": "homeassistant",
                         "tur": tur, "ayar": {"url": url, "varlik": s["entity_id"]}})
    elif kaynak == "tuya":
        if dosya and dosya.endswith(".json"):     # tinytuya wizard çıktısı (devices.json)
            try: liste = json.loads(Path(dosya).read_text())
            except (OSError, ValueError): raise Hata(f"tinytuya çıktısı okunamadı: {Path(dosya).name}")
            bolge = None
        else:                                      # Tuya bulut projesinden: cihazlar + yerel anahtarlar, sonra ağda IP
            tt = Tuya({"ad": "-", "ayar": {}})._tt(); bolge = dosya or "eu"
            liste = tt.Cloud(apiRegion=bolge, apiKey=gizli("TUYA_ERISIM_KIMLIGI"),
                             apiSecret=gizli("TUYA_ERISIM_SIRRI")).getdevices(verbose=False)
            if not isinstance(liste, list): raise Hata(f"Tuya bulutu cihaz vermedi: {liste}")
            try: agda = {v.get("gwId") or v.get("id"): (ip, v.get("version")) for ip, v in tt.deviceScan(False, 6).items()}
            except Exception: agda = {}
            for x in liste:
                if x.get("id") in agda: x["ip"], x["version"] = agda[x["id"]][0], agda[x["id"]][1] or x.get("version")
        for x in liste:
            if not x.get("id"): continue
            c = {"ad": x.get("name") or x["id"], "surucu": "tuya", "tur": "isik" if "light" in (x.get("category") or "") or
                 x.get("category") == "dj" else "priz", "ayar": {"id": x["id"], **({"ip": x["ip"]} if x.get("ip") else {}),
                 **({"surum": str(x["version"])} if x.get("version") else {}), **({"bolge": bolge} if bolge else {})}}
            c["kimlik"] = kimlik_yap(x["id"])
            if x.get("key"): gizli_yaz(gizli_adi(c, "YEREL"), x["key"])
            yeni.append(c)
    else: raise Hata("kaynak: ewelink, hue, smartthings, homeassistant ya da tuya")
    eklenen = [ekle(c) for c in yeni]
    return f"{len(eklenen)} cihaz listeye eklendi/güncellendi: " + ", ".join(c["ad"] for c in eklenen[:30])


def ekle(c):
    if c.get("surucu") not in SURUCULER: raise Hata(f"sürücü şunlardan biri olmalı: {', '.join(SURUCULER)}")
    c.setdefault("kimlik", kimlik_yap(c["ad"])); c.setdefault("tur", "diger"); c.setdefault("ayar", {})
    liste = cihazlar()
    for i, x in enumerate(liste):
        if _sade(x["ad"]) == _sade(c["ad"]) or (x.get("surucu") == c["surucu"] and x.get("ayar") == c["ayar"]):
            c["kimlik"] = x.get("kimlik", c["kimlik"])
            for k in ("oda", "takma"):
                if x.get(k) and not c.get(k): c[k] = x[k]
            liste[i] = c; break
    else: liste.append(c)
    cihazlari_yaz(liste)
    return c


# ------------------------------------------------------------------ sistem istemi notu (pasam.py çağırır)

def istem_notu() -> str:
    """Paşam'ın sistem talimatına eklenecek kısa not: bağlı cihazlar ya da bir kerelik 'bağlayalım mı' teklifi."""
    liste = cihazlar()
    if liste:
        satir = "; ".join(f"{c['ad']}" + (f" ({c['oda']})" if c.get("oda") else "") + f" [{c.get('tur', 'diger')}]"
                          for c in liste[:40])
        return f"\n\n# AKILLI EV: BAĞLI CİHAZLAR (akilli_ev.py ile kontrol edilir)\n{satir}"
    tercih = (yapilandirma.al("AKILLI_EV") if yapilandirma else "").lower()
    try: teklif = json.loads(TEKLIF_DOSYA.read_text()).get("durum")
    except (OSError, ValueError): teklif = None
    if tercih == "hayir" or teklif in ("soruldu", "istemiyor"): return ""
    return ("\n\n# AKILLI EV TEKLİFİ (bir kerelik)\nHenüz bağlı akıllı ev cihazı yok. Bu sohbette kullanıcının ilk isteğini "
            "bitirdikten sonra (CarPlay ve Siri kaynağında DEĞİL) bir kez sor: \"Akıllı ev aletlerini ve TV'ni de bağlamak "
            "ister misin?\" [[SECENEK: Evet | Sonra | Hayır]]. Sorduğun anda \"{KOK}/akilli_ev.py\" teklif soruldu çalıştır; "
            "\"Hayır\" derse teklif istemiyor. \"Evet\" derse AKILLI EV KURULUMU kuralını uygula."
            ).replace("{KOK}", str(Path(__file__).resolve().parent))


# ------------------------------------------------------------------ komut satırı

def main():
    ap = argparse.ArgumentParser(description="Paşam akıllı ev", formatter_class=argparse.RawDescriptionHelpFormatter)
    alt = ap.add_subparsers(dest="k", required=True)
    alt.add_parser("liste"); alt.add_parser("surucular")
    p = alt.add_parser("yap"); p.add_argument("cihaz"); p.add_argument("eylem"); p.add_argument("deger", nargs="?")
    p = alt.add_parser("durum"); p.add_argument("cihaz", nargs="?", default="hepsi")
    p = alt.add_parser("kesfet"); p.add_argument("--sure", type=float, default=4)
    p = alt.add_parser("ekle"); p.add_argument("--ad", required=True); p.add_argument("--surucu", required=True)
    p.add_argument("--tur", default="diger"); p.add_argument("--oda", default=""); p.add_argument("--takma", default="")
    p.add_argument("--ayar", nargs="*", default=[])
    p = alt.add_parser("cikar"); p.add_argument("cihaz")
    p = alt.add_parser("esle"); p.add_argument("cihaz")
    p = alt.add_parser("giris"); p.add_argument("hizmet", choices=["ewelink"]); p.add_argument("--sifre", action="store_true")
    p = alt.add_parser("ice-aktar"); p.add_argument("kaynak"); p.add_argument("dosya", nargs="?")
    p = alt.add_parser("gizli-yaz"); p.add_argument("ad"); p.add_argument("--panodan", action="store_true")
    p = alt.add_parser("gizli-var"); p.add_argument("ad")
    p = alt.add_parser("paket"); p.add_argument("ad", choices=sorted(PAKETLER))
    p = alt.add_parser("teklif"); p.add_argument("durum", choices=["soruldu", "istemiyor", "sifirla"])
    a = ap.parse_args()

    if a.k == "liste":
        liste = cihazlar()
        if not liste: return print("Bağlı akıllı ev cihazı yok. Kurulum: belgeler/akilli-ev.md")
        for c in liste:
            print(f"- {c['ad']}" + (f" ({c['oda']})" if c.get("oda") else "") + f" · {c.get('tur')} · {c['surucu']}"
                  + f" · kimlik {c.get('kimlik', '')}"
                  + (f" · takma: {', '.join(c['takma'])}" if c.get("takma") else ""))
    elif a.k == "surucular":
        for s in SURUCULER.values():
            print(f"{s.ad}: {s.aciklama}\n   ayar: {s.ayarlar}\n   anahtar: {s.anahtarlar}"
                  + (f"\n   kütüphane: {s.paket}" if s.paket else ""))
    elif a.k in ("yap", "durum"):
        bulunan = bul(a.cihaz)
        if not bulunan:
            adlar = ", ".join(c["ad"] for c in cihazlar()) or "liste boş"
            return sys.exit(f"'{a.cihaz}' adlı cihaz bulunamadı. Bağlı cihazlar: {adlar}")
        eylem, deger = ("durum", None) if a.k == "durum" else eylem_coz(a.eylem, a.deger)
        hata = 0
        for c in bulunan:
            try: print(f"{c['ad']}: {calistir(c, eylem, deger)}")
            except Hata as h: hata += 1; print(f"{c['ad']}: YAPILAMADI: {h}")
            except Exception as h: hata += 1; print(f"{c['ad']}: YAPILAMADI: {type(h).__name__}: {h}")
        if hata == len(bulunan): sys.exit(1)
    elif a.k == "kesfet":
        b = kesfet(a.sure)
        if not b: print("Yerel ağda tanıdık bir cihaz bulunamadı (Mac aynı Wi-Fi'da mı?).")
        for ip, t in b.items(): print(f"{ip}: {t}")
    elif a.k == "ekle":
        ayar = {}
        for x in a.ayar:
            k, _, v = x.partition("=")
            if not v: sys.exit(f"ayar biçimi anahtar=değer olmalı: {x}")
            ayar[k.strip()] = v.strip()
        if any(re.search(r"(anahtar|key|token|jeton|sifre|secret|parola)$", k, re.I) for k in ayar):
            sys.exit("Anahtar/jeton ayara yazılmaz: akilli_ev.py gizli-yaz <AD> --panodan kullan.")
        c = ekle({"ad": a.ad, "surucu": a.surucu, "tur": a.tur, "oda": a.oda,
                  "takma": [t.strip() for t in a.takma.split(",") if t.strip()], "ayar": ayar})
        print(f"eklendi: {c['ad']} ({c['surucu']})")
    elif a.k == "cikar":
        liste = cihazlar(); kalan = [c for c in liste if _sade(c["ad"]) != _sade(a.cihaz)]
        if len(kalan) == len(liste): sys.exit("bu adla cihaz yok")
        cihazlari_yaz(kalan); print("listeden çıkarıldı")
    elif a.k == "esle":
        c = (bul(a.cihaz) or [None])[0]
        if not c: sys.exit("cihaz bulunamadı; önce akilli_ev.py ekle")
        s = SURUCULER[c["surucu"]](c)
        if not hasattr(s, "esle"): sys.exit(f"{c['surucu']} eşleştirme istemez")
        print(s.esle())
    elif a.k == "giris": print(ewelink_giris(a.sifre))
    elif a.k == "ice-aktar": print(ice_aktar(a.kaynak, a.dosya))
    elif a.k == "gizli-yaz":
        if a.panodan:
            deger = subprocess.run(["pbpaste"], capture_output=True).stdout.decode().strip() if shutil.which("pbpaste") else ""
        elif sys.stdin.isatty(): deger = getpass.getpass(f"{a.ad} (ekranda görünmez): ").strip()
        else: deger = sys.stdin.read().strip()
        if not deger: sys.exit("boş değer: yazılmadı")
        gizli_yaz(a.ad, deger)
        if a.panodan and shutil.which("pbcopy"): subprocess.run(["pbcopy"], input=b"")   # pano temizlensin
        print(f"{a.ad} kaydedildi (değer gösterilmez).")
    elif a.k == "gizli-var": print("evet" if gizli(a.ad, zorunlu=False) else "hayır")
    elif a.k == "paket":
        paket = PAKETLER[a.ad]
        komut = (["uv", "pip", "install", "--python", sys.executable, paket] if shutil.which("uv")
                 else [sys.executable, "-m", "pip", "install", paket])
        sys.exit(subprocess.run(komut).returncode)
    elif a.k == "teklif":
        _klasor()
        if a.durum == "sifirla": TEKLIF_DOSYA.unlink(missing_ok=True)
        else: TEKLIF_DOSYA.write_text(json.dumps({"durum": a.durum, "zaman": time.strftime("%Y-%m-%d %H:%M")}))
        print("tamam")


if __name__ == "__main__":
    try: main()
    except Hata as h: sys.exit(f"YAPILAMADI: {h}")
    except KeyboardInterrupt: sys.exit(130)
