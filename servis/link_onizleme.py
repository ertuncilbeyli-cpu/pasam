#!/usr/bin/env python3
"""Sohbetteki bağlantılar için WhatsApp benzeri önizleme: sayfanın og:/twitter: etiketlerinden başlık, açıklama,
görsel ve site adı çıkarır; sonucu diske önbellekler. Görsel Mac'te küçültülüp saklanır ve medya sunucusundan
(/medya/link_gorsel/<anahtar>) verilir: telefon dış siteye gitmez, http görseller de çalışır.

Güvenlik: yalnız http/https; yerel ağ / loopback / özel adreslere (yönlendirme dahil) gidilmez; gövde en çok 768 KB.
Elle deneme: python3 link_onizleme.py <url>"""
import hashlib, html, ipaddress, json, socket, subprocess, sys, threading, time, urllib.error, urllib.request
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import urljoin, urlparse

KOK = Path(__file__).resolve().parent
DIZIN = KOK / "medya" / "link"
ONBELLEK = DIZIN / "onbellek.json"
GORSEL = DIZIN / "gorsel"
BASARI_SURE = 3 * 86400      # başarılı önizleme 3 gün geçerli
HATA_SURE = 3600             # olmayan/başarısız 1 saat sonra yeniden denenir
EN_COK = 600                 # önbellekteki kayıt sınırı
GOVDE_SINIR = 768 * 1024
UA_TARAYICI = ("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 "
               "(KHTML, like Gecko) Version/18.0 Safari/605.1.15")
UA_ONIZLEYICI = "WhatsApp/2.24 i"   # bazı siteler (Instagram, X) og etiketlerini yalnız önizleyicilere verir

_kilit = threading.Lock()
_bellek: dict | None = None
_suruyor: dict[str, threading.Event] = {}


def _yukle():
    global _bellek
    if _bellek is None:
        try: _bellek = json.loads(ONBELLEK.read_text())
        except Exception: _bellek = {}
    return _bellek


def _kaydet():
    b = _yukle()
    if len(b) > EN_COK:
        for k in sorted(b, key=lambda k: b[k].get("zaman", 0))[: len(b) - EN_COK]:
            b.pop(k, None)
    DIZIN.mkdir(parents=True, exist_ok=True)
    gecici = ONBELLEK.with_suffix(".tmp")
    gecici.write_text(json.dumps(b, ensure_ascii=False))
    gecici.replace(ONBELLEK)


def anahtar(url: str) -> str:
    return hashlib.sha1(url.encode()).hexdigest()[:16]


def _adres_guvenli(host: str) -> bool:
    """Host'un çözüldüğü bütün adresler genel internet adresi mi (yerel ağ / Mac'in kendisi değil)?"""
    if not host or host.endswith((".local", ".internal", ".ts.net", "localhost")):
        return False
    try: bilgiler = socket.getaddrinfo(host, None)
    except OSError: return False
    for b in bilgiler:
        try: ip = ipaddress.ip_address(b[4][0].split("%")[0])
        except ValueError: return False
        if not ip.is_global or ip.is_multicast:
            return False
    return bool(bilgiler)


def url_gecerli(url: str) -> bool:
    try: u = urlparse(url)
    except ValueError: return False
    return u.scheme in ("http", "https") and bool(u.hostname) and len(url) <= 2048 and _adres_guvenli(u.hostname)


class _Yonlendirme(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        if not url_gecerli(newurl):
            raise urllib.error.URLError("güvensiz yönlendirme")
        return super().redirect_request(req, fp, code, msg, headers, newurl)


_acici = urllib.request.build_opener(_Yonlendirme)


def _getir(url: str, ua: str, sinir=GOVDE_SINIR):
    req = urllib.request.Request(url, headers={"User-Agent": ua, "Accept-Language": "tr-TR,tr;q=0.9,en;q=0.7",
                                               "Accept": "text/html,application/xhtml+xml,image/*;q=0.8,*/*;q=0.5"})
    with _acici.open(req, timeout=8) as r:
        return r.geturl(), (r.headers.get("Content-Type") or "").lower(), r.read(sinir), r.headers.get_content_charset()


class _Etiketler(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.meta: dict[str, str] = {}
        self.baslik = ""
        self._baslikta = False
        self.ikon = ""

    def handle_starttag(self, tag, attrs):
        a = {k.lower(): (v or "") for k, v in attrs}
        if tag == "meta":
            ad = (a.get("property") or a.get("name") or a.get("itemprop") or "").lower().strip()
            if ad and a.get("content") and ad not in self.meta:
                self.meta[ad] = a["content"].strip()
        elif tag == "title":
            self._baslikta = True
        elif tag == "link" and not self.ikon and "icon" in a.get("rel", "").lower() and a.get("href"):
            self.ikon = a["href"]

    def handle_endtag(self, tag):
        if tag == "title": self._baslikta = False
        if tag == "head": raise StopIteration

    def handle_data(self, data):
        if self._baslikta and len(self.baslik) < 300: self.baslik += data


def _cozumle(govde: bytes, charset: str | None) -> _Etiketler:
    metin = None
    for kod in filter(None, (charset, "utf-8")):
        try: metin = govde.decode(kod); break
        except (LookupError, UnicodeDecodeError): pass
    if metin is None: metin = govde.decode("latin-1", "replace")
    p = _Etiketler()
    try: p.feed(metin)
    except StopIteration: pass
    except Exception: pass
    return p


def _kisalt(s: str, n: int) -> str:
    s = " ".join(html.unescape(s or "").split())
    return s if len(s) <= n else s[: n - 1].rstrip() + "…"


def _gorsel_indir(url: str, k: str) -> bool:
    """og:image'ı indirir, 600 px JPEG'e küçültüp saklar."""
    if not url_gecerli(url): return False
    GORSEL.mkdir(parents=True, exist_ok=True)
    hedef = GORSEL / f"{k}.jpg"
    ham = GORSEL / f".{k}.ham"
    try:
        _, tur, veri, _ = _getir(url, UA_TARAYICI, 12 << 20)
        if not veri or ("html" in tur): return False
        ham.write_bytes(veri)
        try:
            r = subprocess.run(["sips", "-s", "format", "jpeg", "-s", "formatOptions", "80", "-Z", "600", str(ham),
                                "--out", str(hedef)], capture_output=True, timeout=30)
            if r.returncode == 0 and hedef.exists(): return True
        except (OSError, subprocess.SubprocessError): pass
        if len(veri) <= 3 << 20 and veri[:4] in (b"\xff\xd8\xff\xe0", b"\xff\xd8\xff\xe1", b"\x89PNG", b"RIFF", b"GIF8") \
                or veri[:3] == b"\xff\xd8\xff":
            ham.replace(hedef); return True   # sips yoksa (Windows) küçültmeden sakla
        return False
    except Exception:
        return False
    finally:
        ham.unlink(missing_ok=True)


def _uret(url: str) -> dict:
    alan = (urlparse(url).hostname or "").removeprefix("www.")
    sonuc = {"url": url, "alan": alan, "baslik": "", "aciklama": "", "site": "", "gorsel": "", "zaman": int(time.time())}
    if not url_gecerli(url):
        sonuc["hata"] = "geçersiz"; return sonuc
    p = None
    son_url, tur = url, ""
    for ua in (UA_TARAYICI, UA_ONIZLEYICI):
        try:
            son_url, tur, govde, cs = _getir(url, ua)
        except Exception as e:
            sonuc["hata"] = type(e).__name__; continue
        if tur.startswith("image/"):
            k = anahtar(url)
            if _gorsel_indir(son_url, k): sonuc["gorsel"] = k
            sonuc["baslik"] = Path(urlparse(son_url).path).name or alan
            sonuc.pop("hata", None)
            return sonuc
        if "html" not in tur and "xml" not in tur:
            sonuc["hata"] = "html değil"; break
        p = _cozumle(govde, cs)
        sonuc.pop("hata", None)
        if p.meta.get("og:title") or p.meta.get("twitter:title"): break
    if p is None:
        return sonuc
    m = p.meta
    sonuc["baslik"] = _kisalt(m.get("og:title") or m.get("twitter:title") or p.baslik, 200)
    sonuc["aciklama"] = _kisalt(m.get("og:description") or m.get("twitter:description") or m.get("description"), 300)
    sonuc["site"] = _kisalt(m.get("og:site_name") or m.get("application-name"), 60)
    resim = m.get("og:image:secure_url") or m.get("og:image") or m.get("og:image:url") or m.get("twitter:image") \
        or m.get("twitter:image:src") or m.get("image")
    if resim:
        k = anahtar(url)
        if _gorsel_indir(urljoin(son_url, html.unescape(resim)), k): sonuc["gorsel"] = k
    if not sonuc["baslik"] and not sonuc["aciklama"] and not sonuc["gorsel"]:
        sonuc["hata"] = "etiket yok"
    return sonuc


def onizleme(url: str) -> dict:
    """Önbellekten ya da sayfadan önizleme. Aynı URL aynı anda bir kez çekilir."""
    url = (url or "").strip()
    with _kilit:
        b = _yukle()
        v = b.get(url)
        if v and time.time() - v.get("zaman", 0) < (HATA_SURE if v.get("hata") else BASARI_SURE):
            return v
        ev = _suruyor.get(url)
        sahip = ev is None
        if sahip:
            ev = _suruyor[url] = threading.Event()
    if not sahip:
        ev.wait(25)
        with _kilit: return _yukle().get(url) or {"url": url, "hata": "zaman aşımı"}
    try:
        v = _uret(url)
        with _kilit:
            _yukle()[url] = v
            try: _kaydet()
            except Exception: pass
        return v
    finally:
        with _kilit: _suruyor.pop(url, None)
        ev.set()


def gorsel_yolu(k: str) -> Path | None:
    if not k.isalnum() or len(k) > 40: return None
    y = GORSEL / f"{k}.jpg"
    return y if y.exists() else None


if __name__ == "__main__":
    print(json.dumps(_uret(sys.argv[1]), ensure_ascii=False, indent=2))
