"""Ajan geçmişi ve canlı akış: telefondaki 'ajanlar' ekranı için.
Kalıcı liste: servis/ajan-gecmisi.json (çalışan + bitmiş ajanlar). Ajanın yaptıkları, Claude Code'un konuşma
kaydından (~/.claude/projects/<klasör>/<oturum>.jsonl) okunur: bu dosya canlı yazıldığı için hem anlık akış hem
geçmiş buradan gelir."""
import json, re, time, traceback
from datetime import datetime
from pathlib import Path

KOK = Path(__file__).resolve().parent
DOSYA = KOK / "ajan-gecmisi.json"
SILINEN = KOK / "ajan-silinen.json"   # kullanıcının sildiği ajan kayıtları (kalıcı silinmez, buraya taşınır)
CIKTI = KOK / "ajanlar" / "cikti"
PROJELER = Path.home() / ".claude" / "projects"
SINIR = 400   # en çok bu kadar ajan çalışması hatırlanır
BITEN_SAAT = 6   # biten (bitti/hata/yerine geçildi), kilitli olmayan ajan bu kadar saat kullanılmazsa doğrudan silinir (Çöp Kutusu; arşiv yok)
SIL_GUN = 7   # arşivde bu kadar gün hiç kullanılmayan (sürdürülmez, açılmaz, kilitlenmez) ajan Çöp Kutusu'na taşınır
ARSIV_GUN = 3   # bu kadar gün kullanılmayan, adı kullanıcıca verilmemiş ajan otomatik arşivlenir
# Bir "ajan" = bir Claude Code oturumu: aynı oturumu sürdüren her çalışma (ajan.py --oturum / --surdur) aynı ajandır.


def slug(yol):
    return re.sub(r"[^A-Za-z0-9]", "-", str(yol))


def _yukle():
    try: return json.loads(DOSYA.read_text())
    except Exception: return None


def _kaydet(liste):
    try: DOSYA.write_text(json.dumps(liste[-SINIR:], ensure_ascii=False, indent=0))
    except Exception: traceback.print_exc()


def _kimlik(a):
    c = a.get("cikti") or ""
    return Path(c).stem if c else f"pid{a.get('pid')}-{a.get('basla', 0)}"


def kayit_dosyasi(oturum):
    if not oturum: return None
    return next(PROJELER.glob(f"*/{oturum}.jsonl"), None)


def _dogum(f):
    st = f.stat()
    return getattr(st, "st_birthtime", st.st_mtime)


def oturum_tahmin(a):
    """Kimliği bilinmeyen (eski / kayıt dışı) ajanın konuşma kaydını tahmin eder: klasöre ait proje dizininde,
    ajan başladıktan hemen sonra oluşan; yoksa ajanın çalıştığı süre içinde yazılan kayıt."""
    bas, bit = a.get("basla", 0), a.get("bitis") or time.time()
    if a.get("klasor"):
        dizinler = [PROJELER / slug(a["klasor"])]
    else:
        ad = slug(re.sub(r"-\d{8}-\d{6}$", "", _kimlik(a)))
        dizinler = [d for d in PROJELER.iterdir() if d.is_dir() and d.name.endswith("-" + ad)]
    adaylar = [f for d in dizinler if d.is_dir() for f in d.glob("*.jsonl")]
    yeni = [f for f in adaylar if bas - 5 <= _dogum(f) <= bas + 180]
    if yeni: return min(yeni, key=lambda f: abs(_dogum(f) - bas)).stem
    # var olan bir oturumu sürdüren ajan: o süre içinde zaman damgalı satır yazılmış kaydı seç
    surdu = sorted((f for f in adaylar if f.stat().st_mtime >= bas), key=lambda f: -f.stat().st_mtime)[:12]
    puan = {}
    for f in surdu:
        try: veri = f.read_bytes()
        except Exception: continue
        n = 0
        for m in re.finditer(rb'"timestamp":"([0-9T:.\-]+)Z"', veri):
            try: z = datetime.fromisoformat(m.group(1).decode() + "+00:00").timestamp()
            except ValueError: continue
            if bas - 5 <= z <= bit + 30: n += 1
        if n: puan[f] = n
    if puan: return max(puan, key=puan.get).stem
    return None


def _ilk_kurulum():
    """Geçmiş dosyası yoksa eski ajan çıktılarından doldur."""
    liste = []
    for f in sorted(CIKTI.glob("*.txt")):
        m = re.search(r"-(\d{8}-\d{6})$", f.stem)
        if not m: continue
        try: bas = int(time.mktime(time.strptime(m.group(1), "%Y%m%d-%H%M%S")))
        except ValueError: continue
        liste.append({"id": f.stem, "ad": f.stem[:m.start()], "klasor": "", "cikti": str(f), "basla": bas,
                      "bitis": int(f.stat().st_mtime), "oturum": None, "pid": None})
    return liste


def liste_al():
    liste = _yukle()
    if liste is None:
        liste = _ilk_kurulum(); _kaydet(liste)
    return liste


def _grup(x):
    return x.get("oturum") or x["id"]


def gorev_ozeti(yol, sinir=160):
    """Görev dosyasının başından tek satırlık konu (kalıp başlıklar atılır)."""
    try: t = Path(yol).read_text(errors="ignore")[:2000]
    except Exception: return ""
    t = re.sub(r"^\s*Kullanıcı isteği\s*(\([^)\n]*\))?\s*:\s*", "", t)
    return " ".join(t.split())[:sinir]


def ekle(a):
    """İzlemeye yeni giren ajanı geçmişe ekler (zaten varsa bilgilerini tazeler). Aynı oturumu sürdüren çalışma
    o ajanın kullanıcının verdiği adını alır; ajan arşivdeyse geri gelir."""
    liste = liste_al()
    k = _kimlik(a)
    var = next((x for x in liste if x["id"] == k), None)
    if var is None:
        var = {"id": k, "bitis": None}; liste.append(var)
    for alan in ("ad", "klasor", "cikti", "basla", "pid", "oturum", "gorev", "sohbet", "konu", "model", "efor", "kilitli", "sessiz"):
        if a.get(alan) is not None: var[alan] = a[alan]
    if not var.get("konu") and var.get("gorev"): var["konu"] = gorev_ozeti(var["gorev"])
    var["bitis"] = None
    g = _grup(var)
    adli = next((x for x in reversed(liste) if x is not var and x.get("ad_verildi") and _grup(x) == g), None)
    if adli: var["ad"], var["ad_verildi"] = adli["ad"], True
    for x in liste:
        if _grup(x) == g: x.pop("arsiv", None)
    _kaydet(liste)
    return k


def sonuc_yaz(kimlik, metin):
    """Ajan bitince Paşam'ın çıkardığı kısa sonuç özeti (listede 'son görev özeti' olarak görünür)."""
    liste = liste_al()
    for x in liste:
        if x["id"] == kimlik: x["sonuc"] = " ".join((metin or "").split())[:300]
    _kaydet(liste)


def bitir(a):
    liste = liste_al()
    k = _kimlik(a)
    for x in liste:
        if x["id"] == k:
            x["bitis"] = int(time.time())
            if not x.get("oturum"): x["oturum"] = oturum_tahmin(x)
    _kaydet(liste)


def aktifleri_duzelt(yasayan_pidler):
    """Servis kapalıyken biten ajanlar 'çalışıyor' görünmesin."""
    liste = liste_al(); degisti = False
    for x in liste:
        if x.get("bitis") is None and x.get("pid") not in yasayan_pidler:
            c = Path(x.get("cikti") or "")
            x["bitis"] = int(c.stat().st_mtime) if c.is_file() else int(time.time()); degisti = True
    if degisti: _kaydet(liste)


def _oturum(x, liste=None):
    """Ajanın konuşma kaydı; kimlik yoksa tahmin eder (bitmişse sonucu saklar)."""
    f = kayit_dosyasi(x.get("oturum"))
    if f is None and not x.get("oturum_arandi"):
        o = oturum_tahmin(x)
        if o: x["oturum"] = o; f = kayit_dosyasi(o)
        if x.get("bitis") and liste is not None:
            x["oturum_arandi"] = True; _kaydet(liste)
    return f


def _son_zaman(x, f=None):
    zamanlar = [x.get("basla") or 0, x.get("bitis") or 0]
    if x.get("bitis") is None:
        c = Path(x.get("cikti") or "")
        if f: zamanlar.append(f.stat().st_mtime)
        elif c.is_file(): zamanlar.append(c.stat().st_mtime)
    return int(max(zamanlar))


def _gruplar(liste):
    """oturum -> çalışmalar (eskiden yeniye)."""
    g = {}
    for x in sorted(liste, key=lambda x: x.get("basla") or 0):
        g.setdefault(_grup(x), []).append(x)
    return g


def model_efor(x):
    """Kısa etiket: 'claude-opus-5-5' + 'medium' -> 'Opus 5.5 · medium'. Eski kayıtlarda alan yoksa ''."""
    m, e = x.get("model"), x.get("efor")
    if not m and not e: return ""
    if m:
        p = re.sub(r"^claude-", "", str(m)).split("-")
        m = (p[0].capitalize() + (" " + ".".join(q for q in p[1:] if q.isdigit()) if len(p) > 1 else "")).strip()
        if any(not q.isdigit() for q in p[1:]): m = " ".join(p).capitalize()
    return " · ".join(v for v in (m, e) if v)


# ---------------- ilerleme: ajanın konuşma kaydından son adım + görev listesi ----------------
# Claude Code'un görev listesi (TaskCreate/TaskUpdate ya da eski TodoWrite) varsa gerçek sayaç: tamamlanan/toplam ve
# o an "in_progress" olan adım. Yoksa yüzde UYDURULMAZ: yalnız son adım yazısı + atılan adım (araç) sayısı döner,
# telefon belirsiz çubuk gösterir. Kayıt artımlı okunur (dosya başına kalınan bayt), 5 sn'lik yoklama ucuz kalır.
_ilerleme_onbellek = {}   # yol -> durum sözlüğü
ONAY_KALIP = re.compile(r"\b(onay(ın|ını|layın|larsan|lıyor musun|ınla| bekli\w*)|dersen|izin ver(irsen|ir misin)|söylersen|"
                        r"ister misin|bekliyorum|gönder(eyim mi| dersen))\b", re.I)


def _adim_yazisi(ad, g):
    """Araç çağrısından kısa, okunur adım yazısı."""
    g = g or {}
    if g.get("description"): return " ".join(str(g["description"]).split())[:90]
    dosya = Path(str(g.get("file_path") or g.get("path") or "")).name
    if ad == "Read": return f"Okuyor: {dosya}" if dosya else "Dosya okuyor"
    if ad in ("Edit", "MultiEdit"): return f"Düzenliyor: {dosya}" if dosya else "Dosya düzenliyor"
    if ad == "Write": return f"Yazıyor: {dosya}" if dosya else "Dosya yazıyor"
    if ad in ("Grep", "Glob"): return "Kodda arıyor"
    if ad in ("WebSearch", "WebFetch"): return "Webde arıyor"
    if ad == "Bash": return "Komut çalıştırıyor"
    if ad.startswith("mcp__claude-in-chrome"): return "Tarayıcıda çalışıyor"
    if ad in ("Agent", "Task"): return "Alt ajan çalışıyor"
    if ad == "Skill": return f"Beceri: {g.get('skill') or ''}".strip(": ")
    return ad.replace("mcp__", "").replace("__", " · ")[:60]


def _ilerleme_isle(d, j):
    if j.get("isSidechain") or j.get("type") != "assistant": return
    for b in (j.get("message") or {}).get("content") or []:
        if not isinstance(b, dict): continue
        if b.get("type") == "text" and b.get("text", "").strip():
            d["son_metin"] = b["text"].strip()[-1500:]; d["son_tur"] = "metin"
        elif b.get("type") == "tool_use":
            ad, g = b.get("name") or "", b.get("input") or {}
            d["son_tur"] = "arac"
            if ad == "TaskCreate":
                d["sayac"] += 1
                d["gorevler"][str(d["sayac"])] = {"ad": g.get("subject") or "", "aktif": g.get("activeForm") or "", "durum": "pending"}
            elif ad == "TaskUpdate":
                t = d["gorevler"].get(str(g.get("taskId")))
                if t is not None:
                    if g.get("status") == "deleted": d["gorevler"].pop(str(g.get("taskId")), None)
                    elif g.get("status"): t["durum"] = g["status"]
                    if g.get("subject"): t["ad"] = g["subject"]
                    if g.get("activeForm"): t["aktif"] = g["activeForm"]
            elif ad == "TodoWrite" and isinstance(g.get("todos"), list):
                d["gorevler"] = {str(i): {"ad": t.get("content") or "", "aktif": t.get("activeForm") or "", "durum": t.get("status") or "pending"}
                                 for i, t in enumerate(g["todos"]) if isinstance(t, dict)}
                d["sayac"] = len(d["gorevler"])
            else:
                d["arac"] += 1
                d["son_adim"] = _adim_yazisi(ad, g)


def ilerleme(f):
    """Konuşma kaydından: {adim, tamam, toplam, arac, son_metin, son_tur}. tamam/toplam yalnız görev listesi varsa."""
    if f is None: return None
    yol = str(f)
    try: boy = f.stat().st_size
    except Exception: return None
    d = _ilerleme_onbellek.get(yol)
    if d is None or boy < d["ofset"]:
        d = _ilerleme_onbellek[yol] = {"ofset": 0, "gorevler": {}, "sayac": 0, "arac": 0, "son_adim": "", "son_metin": "", "son_tur": ""}
    if boy > d["ofset"]:
        with open(f, "rb") as h:
            h.seek(d["ofset"]); veri = h.read()
        son = veri.rfind(b"\n")
        if son >= 0:
            for satir in veri[:son].splitlines():
                if b'"assistant"' not in satir: continue
                try: _ilerleme_isle(d, json.loads(satir))
                except Exception: continue
            d["ofset"] += son + 1
    gorevler = list(d["gorevler"].values())
    out = {"adim": d["son_adim"], "arac": d["arac"], "son_metin": d["son_metin"], "son_tur": d["son_tur"]}
    if gorevler:
        tamam = sum(1 for t in gorevler if t["durum"] == "completed")
        simdi = next((t for t in gorevler if t["durum"] == "in_progress"), None)
        out.update(tamam=tamam, toplam=len(gorevler))
        if simdi: out["adim"] = simdi["aktif"] or simdi["ad"]
    return out


def _onay_sorusu(metin):
    """Ajanın son sözü kullanıcıdan onay/karar istiyor mu? Son paragrafa bakar; alıntıyı döner (yoksa '')."""
    t = (metin or "").strip()
    if not t: return ""
    parca = [p.strip() for p in re.split(r"\n\s*\n", t) if p.strip()]
    son = parca[-1] if parca else t
    son = re.sub(r"\[\[SECENEK[^\]]*\]\]", "", son).strip()
    if "?" in son[-200:] or ONAY_KALIP.search(son[-300:]):
        temiz = " ".join(re.sub(r"[*_`#>]+", "", son).split())
        return temiz[-220:] if len(temiz) > 220 else temiz
    return ""


def onay_yanitla(kimlik):
    """Kullanıcı onay bekleyen ajana telefondan cevap verdi (ya da kartı kapattı): bir daha 'onay bekliyor' görünmez."""
    liste = liste_al()
    for x in liste:
        if x["id"] == kimlik: x["onay_yanit"] = int(time.time())
    _kaydet(liste)


def ozet_liste(arsiv=False):
    """Telefona / Mac'e: her ajan (oturum) bir satır; en son etkinliğe göre yeniden eskiye.
    arsiv=True: yalnız arşivdekiler. id = ajanın en son çalışması (canlı akış onun kaydından gelir).
    Çalışan ajanda 'ilerleme' (son adım, varsa görev sayacı); son 24 saatte biten ve son sözü soru/onay isteği olan
    ajanda 'onay' (alıntı)."""
    liste = liste_al()
    out = []
    simdi = time.time()
    for calismalar in _gruplar(liste).values():
        if bool(calismalar[-1].get("arsiv")) != arsiv: continue
        x = calismalar[-1]
        f = _oturum(x, liste)
        aktif = any(c.get("bitis") is None for c in calismalar)
        ek = {}
        if not arsiv and f is not None and (aktif or (x.get("bitis") or 0) > simdi - 86400):
            try: il = ilerleme(f)
            except Exception: il = None; traceback.print_exc()
            if il and aktif:
                ek["ilerleme"] = {k: il[k] for k in ("adim", "arac", "tamam", "toplam") if k in il}
            elif il and not x.get("sessiz") and (x.get("onay_yanit") or 0) < (x.get("bitis") or 0) and il["son_tur"] == "metin":
                q = _onay_sorusu(il["son_metin"])
                if q: ek["onay"] = q
        out.append({**ek, "id": x["id"], "ad": x.get("ad") or "ajan", "klasor": Path(x.get("klasor") or "").name,
                    "model": x.get("model"), "efor": x.get("efor"), "oturum": x.get("oturum"),
                    "basla": x.get("basla"), "bitis": x.get("bitis"), "aktif": aktif,
                    "son": max(_son_zaman(c, f if c is x else None) for c in calismalar), "kayit": bool(f),
                    "konu": x.get("konu") or gorev_ozeti(x.get("gorev") or ""), "ozet": x.get("sonuc") or "", "calisma": len(calismalar),
                    "ad_verildi": bool(x.get("ad_verildi")), "arsiv": bool(x.get("arsiv")),
                    "kilitli": any(c.get("kilitli") for c in calismalar),
                    "model_efor": model_efor(x)})
    out.sort(key=lambda a: -a["son"])
    return out


def _grup_bul(liste, kimlik):
    x = next((a for a in liste if a["id"] == kimlik), None)
    if x is None: return None, []
    g = _grup(x)
    return g, [a for a in liste if _grup(a) == g]


def adlandir(kimlik, ad):
    """Kullanıcının verdiği ad: ajanın tüm çalışmalarına yazılır, otomatik arşivden korur. Boş ad: korumayı kaldırır."""
    liste = liste_al()
    _, grup = _grup_bul(liste, kimlik)
    ad = " ".join((ad or "").split())[:60]
    for x in grup:
        if ad: x["ad"], x["ad_verildi"] = ad, True
        else: x.pop("ad_verildi", None)
        x.pop("arsiv", None)
    _kaydet(liste)
    return bool(grup)


def arsivle(kimlik, deger=True):
    """Elle arşive al / arşivden geri getir (silmez)."""
    liste = liste_al()
    _, grup = _grup_bul(liste, kimlik)
    for x in grup:
        if deger: x["arsiv"] = int(time.time())
        else: x.pop("arsiv", None)
    _kaydet(liste)
    return bool(grup)


def kilitle(kimlik, deger=True):
    """Ajanı kilitler / kilidini açar: kilitli ajan otomatik temizlenmez (otomatik arşive de girmez).
    Kilitlenen arşivdeki ajan listeye geri döner. Ajanın tüm çalışmalarına yazılır."""
    liste = liste_al()
    _, grup = _grup_bul(liste, kimlik)
    for x in grup:
        if deger: x["kilitli"] = True; x.pop("arsiv", None)
        else: x.pop("kilitli", None)
    _kaydet(liste)
    return bool(grup)


def acildi(kimlik):
    """Kullanıcı ajanı açtı (akışına baktı): arşivdeyse 1 haftalık silme sayacı sıfırlanır."""
    liste = liste_al()
    _, grup = _grup_bul(liste, kimlik)
    simdi = int(time.time())
    for x in grup: x["son_acilis"] = simdi
    if grup: _kaydet(liste)


def sil(kimlik):
    """Ajanı listeden kaldırır, kalıcı silmez: kayıtlar ajan-silinen.json'a, çıktı dosyaları Çöp Kutusu'na gider.
    Çalışan ajan silinmez. Claude Code konuşma kaydına (jsonl) dokunulmaz."""
    import shutil
    liste = liste_al()
    _, grup = _grup_bul(liste, kimlik)
    if not grup or any(x.get("bitis") is None for x in grup): return False
    if any(x.get("kilitli") for x in grup): return False   # kilitli ajan silinmez (önce kilidi açılmalı)
    cop = Path.home() / ".Trash"
    for x in grup:
        c = Path(x.get("cikti") or "")
        if c.is_file():
            try: shutil.move(str(c), str(cop / f"pasam-ajan-{c.name}"))
            except Exception: traceback.print_exc()
    try: silinen = json.loads(SILINEN.read_text())
    except Exception: silinen = []
    simdi = int(time.time())
    silinen += [{**x, "silinme": simdi} for x in grup]
    SILINEN.write_text(json.dumps(silinen, ensure_ascii=False, indent=0))
    _kaydet([x for x in liste if x not in grup])
    return True


def biten_temizle(saat=BITEN_SAAT):
    """Biteli/kullanılmayalı `saat` saatten fazla olan, kilitli olmayan ajanları SİLER (arşiv yok): sil() ile çıktı
    dosyaları ~/.Trash'e, kayıtlar ajan-silinen.json'a gider; Claude oturum kaydına dokunulmaz. Arşivde kalmış eskiler
    de silinir. Çalışan ve kilitli ajana dokunulmaz. Dönüş: silinen ajan sayısı."""
    liste = liste_al()
    sinir, n = time.time() - saat * 3600, 0
    for calismalar in _gruplar(liste).values():
        if any(x.get("kilitli") or x.get("bitis") is None for x in calismalar): continue
        if max(max(_son_zaman(x), int(x.get("son_acilis") or 0)) for x in calismalar) >= sinir: continue
        if sil(calismalar[-1]["id"]): n += 1
    return n


def arsiv_temizle(gun=SIL_GUN):
    """Arşive alınalı `gun` günden fazla olan ve o süre içinde açılmamış/sürdürülmemiş/kilitlenmemiş ajanları siler:
    kalıcı değil, sil() gibi çıktı dosyaları ~/.Trash'e, kayıtlar ajan-silinen.json'a taşınır; Claude oturum kaydına
    (jsonl) dokunulmaz. Kilitli ve çalışan ajan asla silinmez. Dönüş: silinen ajan sayısı."""
    liste = liste_al()
    sinir, n = time.time() - gun * 86400, 0
    for calismalar in _gruplar(liste).values():
        if any(x.get("kilitli") or x.get("bitis") is None or not x.get("arsiv") for x in calismalar): continue
        if max(max(int(x.get("arsiv") or 0), int(x.get("son_acilis") or 0)) for x in calismalar) >= sinir: continue
        if sil(calismalar[-1]["id"]): n += 1
    return n


def otomatik_arsivle(gun=ARSIV_GUN):
    """ARSIV_GUN günden uzun kullanılmamış, adı kullanıcıca verilmemiş, çalışmayan ajanları arşive alır.
    Dönüş: arşive alınan ajan (oturum) sayısı."""
    liste = liste_al()
    sinir, n = time.time() - gun * 86400, 0
    for calismalar in _gruplar(liste).values():
        if any(x.get("arsiv") or x.get("kilitli") or x.get("ad_verildi") or x.get("bitis") is None for x in calismalar): continue
        if max(_son_zaman(x) for x in calismalar) >= sinir: continue
        for x in calismalar: x["arsiv"] = int(time.time())
        n += 1
    if n: _kaydet(liste)
    return n


def baglam(oturum):
    """Ajan konuşmasının son bağlam büyüklüğü (token): kaydın sonundaki son model cevabının kullanım bilgisi."""
    f = kayit_dosyasi(oturum)
    if f is None: return None
    with open(f, "rb") as d:
        boy = d.seek(0, 2); d.seek(max(0, boy - 2 * 1024 * 1024)); veri = d.read()
    for satir in reversed(veri.splitlines()):
        if b'"usage"' not in satir: continue
        try: j = json.loads(satir)
        except Exception: continue
        if j.get("isSidechain"): continue
        u = (j.get("message") or {}).get("usage") or {}
        t = sum(u.get(k) or 0 for k in ("input_tokens", "cache_read_input_tokens", "cache_creation_input_tokens"))
        if t: return t
    return None


def ada_gore(ad):
    """Aynı adlı (büyük/küçük harf duyarsız) en son ajan çalışması; arşivdekiler dahil, silinenler hariç."""
    ad = " ".join((ad or "").split()).casefold()
    adaylar = [x for x in liste_al() if (x.get("ad") or "").casefold() == ad and x.get("oturum")]
    return max(adaylar, key=lambda x: x.get("basla") or 0, default=None)


def _zaman(j):
    try: return int(datetime.fromisoformat(j["timestamp"].replace("Z", "+00:00")).timestamp())
    except Exception: return None


def _arac_ozeti(ad, g):
    g = g or {}
    for alan in ("description", "command", "file_path", "pattern", "url", "query", "prompt", "skill", "path"):
        if g.get(alan):
            v = " ".join(str(g[alan]).split())
            return f"{ad}: {v[:160]}"
    return ad


def _metin(c):
    if isinstance(c, str): return c
    if isinstance(c, list):
        return "\n".join(b.get("text", "") for b in c if isinstance(b, dict) and b.get("type") == "text")
    return ""


def _satir_olaylari(j):
    if j.get("isSidechain"): return []
    t, z = j.get("type"), _zaman(j)
    if t == "system" and j.get("subtype") == "compact_boundary":
        return [{"tur": "bilgi", "metin": "Bağlam sıkıştırıldı", "zaman": z}]
    if t not in ("user", "assistant"): return []
    if j.get("isCompactSummary"):
        return [{"tur": "bilgi", "metin": "Önceki konuşmanın özeti yüklendi", "zaman": z}]
    if j.get("isMeta"): return []
    c = (j.get("message") or {}).get("content")
    olaylar = []
    if t == "user":
        if isinstance(c, str): c = [{"type": "text", "text": c}]
        for b in c or []:
            if not isinstance(b, dict): continue
            if b.get("type") == "text":
                x = b.get("text", "").strip()
                if not x or x.startswith(("<system-reminder>", "<local-command", "<command-")): continue
                olaylar.append({"tur": "ben", "metin": x[:4000], "zaman": z})
            elif b.get("type") == "tool_result":
                x = " ".join(_metin(b.get("content")).split())
                olaylar.append({"tur": "sonuc", "metin": x[:300], "hata": bool(b.get("is_error")), "zaman": z})
    else:
        for b in c or []:
            if not isinstance(b, dict): continue
            if b.get("type") == "text" and b.get("text", "").strip():
                olaylar.append({"tur": "o", "metin": b["text"].strip()[:6000], "zaman": z})
            elif b.get("type") == "tool_use":
                olaylar.append({"tur": "arac", "metin": _arac_ozeti(b.get("name", "araç"), b.get("input")), "zaman": z})
    return olaylar


def olaylar(kimlik, ofset=0, sinir=300):
    """Ajanın konuşma kaydından olaylar. ofset: dosyada kalınan bayt (0: baştan, son `sinir` olay döner).
    Dönüş: (olaylar, yeni_ofset, aktif, kayit_var)"""
    liste = liste_al()
    x = next((a for a in liste if a["id"] == kimlik), None)
    if x is None: return [], 0, False, False
    aktif = x.get("bitis") is None
    f = _oturum(x, liste)
    if f is None:
        # konuşma kaydı yok: ajanın çıktı dosyasını göster
        if ofset: return [], ofset, aktif, False
        try: t = Path(x.get("cikti") or "").read_text(errors="ignore")
        except Exception: t = ""
        t = "\n".join(l for l in t.splitlines() if not l.startswith(("Permission allow rule", "Warning: no stdin")))
        return ([{"tur": "o", "metin": t.strip()[-6000:], "zaman": x.get("bitis")}] if t.strip() else []), 1, aktif, False
    BUYUK = 8 * 1024 * 1024
    kesik = False
    with open(f, "rb") as d:
        boy = d.seek(0, 2)
        if ofset == 0 and boy > BUYUK:
            # çok uzun konuşma: açılışta yalnız son 8 MB (ilk yarım satır atlanır)
            d.seek(boy - BUYUK); d.readline(); ofset = d.tell(); kesik = True
        else:
            d.seek(ofset)
        veri = d.read()
    son = veri.rfind(b"\n")
    if son < 0: return [], ofset, aktif, True
    out = []
    for satir in veri[:son].splitlines():
        try: out += _satir_olaylari(json.loads(satir))
        except Exception: continue
    if kesik:
        out = [{"tur": "bilgi", "metin": "Daha eski adımlar gösterilmiyor", "zaman": None}] + out[-sinir:]
    elif ofset == 0 and len(out) > sinir:
        out = [{"tur": "bilgi", "metin": f"Daha eski {len(out) - sinir} adım gösterilmiyor", "zaman": None}] + out[-sinir:]
    return out, ofset + son + 1, aktif, True


YERINE = KOK / "ajanlar" / "yerine"   # "yerine geçildi" işaretleri: <pid> dosyası = bu çalışma bilerek değiştirildi


def yerine_gec(oturum, kendi_pid=None, bekle=8):
    """Aynı oturumu hâlâ çalıştıran süreç(ler)i düzgünce durdurur ve 'yerine geçildi' diye işaretler; servis o
    çalışma için 'ajanı bitti' turu açmaz. Yeni çalışma (--resume <oturum>) böylece elle kill gerektirmeden
    eski çalışmanın yerini alır. Dönüş: durdurulan pid listesi."""
    import os, signal, subprocess
    if not oturum: return []
    adaylar = set()
    for x in liste_al():
        if x.get("oturum") == oturum and x.get("bitis") is None and x.get("pid"): adaylar.add(int(x["pid"]))
    try:
        for f in (KOK / "ajanlar").glob("*.json"):   # servis henüz görmediği kayıtlar
            try: a = json.loads(f.read_text())
            except Exception: continue
            if a.get("oturum") == oturum and a.get("pid"): adaylar.add(int(a["pid"]))
    except Exception: pass
    durdurulan = []
    for pid in sorted(adaylar):
        if pid == kendi_pid or pid == os.getpid(): continue
        try: kom = subprocess.run(["ps", "-o", "command=", "-p", str(pid)], capture_output=True, text=True).stdout
        except Exception: continue
        if oturum not in kom or "claude" not in kom: continue   # pid başkasına geçmiş olabilir
        YERINE.mkdir(parents=True, exist_ok=True)
        (YERINE / str(pid)).write_text(str(int(time.time())))
        try: os.kill(pid, signal.SIGTERM)
        except ProcessLookupError: continue
        son = time.time() + bekle
        while time.time() < son:
            try: os.kill(pid, 0)
            except ProcessLookupError: break
            time.sleep(0.3)
        else:
            try: os.kill(pid, signal.SIGKILL)
            except ProcessLookupError: pass
        durdurulan.append(pid)
    return durdurulan


def yerine_gecildi(a):
    """Bu biten çalışma için 'bitti' bildirimi gönderilmesin mi? (işaret dosyası ya da aynı oturumda daha yeni çalışma)"""
    pid = a.get("pid")
    if pid and (YERINE / str(pid)).exists():
        (YERINE / str(pid)).unlink(missing_ok=True)
        return True
    o = a.get("oturum")
    if o:
        for x in liste_al():
            if x.get("oturum") == o and x.get("pid") != pid and (x.get("basla") or 0) > (a.get("basla") or 0):
                return True
    return False
