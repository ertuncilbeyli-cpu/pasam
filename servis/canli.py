"""Telefondaki Canlı Etkinlik (kilit ekranı + Dynamic Island) — APNs "liveactivity" push'u ile.

Telefon (PasamCanli.swift) token'ları HTTP ile bildirir (/medya/canli):
  {"tur": "baslat", "token"}        → push-to-start token'ı (iOS 17.2+): etkinliği uzaktan açmak için
  {"tur": "etkinlik", "id", "token"} → açık etkinliğin güncelleme token'ı
  {"tur": "bitti", "id"}            → etkinlik telefonda kapandı
  {"tur": "ayar", "acik", "izin", "kalici"} → uygulamadaki aç/kapa ayarı, iOS izni, "kilit ekranında hep göster"
Kural: Paşam iş yaparken (durum bekliyor değilken) ya da en az bir ajan çalışırken etkinlik açık; hepsi bitince
"bitti" gösterip birkaç saniye sonra kapanır. Güncellemeler sınırlı: durum değişince en çok 12 sn'de bir,
yalnız Mac ölçümü değişince 45 sn'de bir (düşük öncelik), değişiklik yoksa 4 dk'da bir nabız (bayat tarihini uzatır).
Kalıcı mod ("hep göster"): iş olmasa da etkinlik açık kalır (boşta + Mac durumu). iOS bir etkinliği en çok ~8 saat
günceller, 12 saatte kaldırır; bu yüzden YENILE süresi dolunca eskisi kapatılıp push-to-start ile yenisi açılır
(uygulama kapalı olsa da). Telefonda kapatılırsa (kaydırma, iOS sonlandırması) YENIDEN_BEKLE sonra yeniden açılır.
Widget'lar için: durum() → GET /medya/durum (kilit ekranı araç takımı zaman çizelgesi).
Deneme: python canli.py --dene  (sahte token'la APNs kimlik sınaması; gerçek gönderim yok)."""
import json, shutil, subprocess, threading, time, traceback
from pathlib import Path

import apns

DOSYA = Path(__file__).resolve().parent / "gizli" / "canli.json"
KONU = apns.KONU + ".push-type.liveactivity"
BASLAT_GECIKME = 2.0       # bu kadar süre iş sürmezse etkinlik açılmaz (anlık tepkiler için açılmasın)
BITIS_GECIKME = 5.0        # iş bitince bu kadar bekle (turlar arası kısa boşlukta kapanıp açılmasın)
GOSTER_BITTI = 6           # "bitti" kaç saniye görünsün
DURUM_ARALIK = 12.0        # durum değişikliği güncellemeleri arası en az
OLCUM_ARALIK = 45.0        # yalnız Mac ölçümü değişince
NABIZ = 240.0              # hiçbir şey değişmese de (bayat tarihi uzasın)
BAYAT = 360                # bu kadar sn haber gelmezse telefonda "Mac'e ulaşılamıyor"
YENILE = 4 * 3600   # kalıcı modda etkinlik bu yaşa gelince yenisiyle değiştir (iOS sınırı ~8 sa)
YENIDEN_BEKLE = 60.0      # kalıcı modda etkinlik telefonda kapanırsa/başlatma tutmazsa yeniden açma aralığı

_kilit = threading.RLock()
_v = {"acik": True, "izin": True, "kalici": False, "etk_basla": 0.0, "baslat": {}, "etkinlik": {}}   # token → {"ortam": "prod"|"sandbox"}
try: _v.update(json.loads(DOSYA.read_text()))
except Exception: pass

_s = {"calisiyor": False, "aktif_ilk": 0.0, "aktif_son": 0.0, "basla": 0.0, "son_gonderim": 0.0,
      "son_durum": None, "son_olcum": None, "bekleyen": False, "arac": ("", 0.0), "olcum": None, "olcum_t": 0.0}


def _kaydet():
    try:
        DOSYA.parent.mkdir(exist_ok=True)
        DOSYA.write_text(json.dumps(_v))
    except Exception:
        traceback.print_exc()


def _log(*a): print("[canli]", *a, flush=True)


# ---------------- telefondan gelen kayıtlar ----------------
def kaydet(m):
    tur = m.get("tur")
    with _kilit:
        if tur == "baslat" and m.get("token"):
            if m["token"] not in _v["baslat"]:
                _v["baslat"] = {m["token"]: {}}   # tek telefon: yenisi eskisinin yerine
                _kaydet(); _log("başlatma token'ı alındı")
                if _v.get("kalici") and _s.get("ilk_bitti"):
                    # yeni token = uygulama güncellendi/yeniden kuruldu: eski etkinlik ölü, sıfırdan başlat
                    _s["calisiyor"] = False; _s["son_start"] = 0.0
                    _log("yeni başlatma token'ı: canlı etkinlik yeniden başlatılacak")
        elif tur == "etkinlik" and m.get("token") and m.get("id"):
            yeni = m["token"] not in _v["etkinlik"]
            _v["etkinlik"] = {t: b for t, b in _v["etkinlik"].items() if b.get("id") != m["id"]}
            _v["etkinlik"][m["token"]] = {"id": m["id"]}
            _kaydet()
            if yeni:
                _log("etkinlik token'ı alındı")
                if _s["calisiyor"]: _s["bekleyen"] = True; _s["son_gonderim"] = 0.0   # hemen güncel hâli yolla
                else: threading.Thread(target=_gonder_tek, args=(m["token"], "end", _icerik(bitti=True), 0), daemon=True).start()
        elif tur == "bitti" and m.get("id"):
            onceki = len(_v["etkinlik"])
            _v["etkinlik"] = {t: b for t, b in _v["etkinlik"].items() if b.get("id") != m["id"]}
            _kaydet()
            if onceki and not _v["etkinlik"] and _v.get("kalici") and _s["calisiyor"]:
                # kalıcı modda etkinlik telefonda kapandı: döngü YENIDEN_BEKLE sonra yeniden açar
                _s["calisiyor"] = False; _log("etkinlik telefonda kapandı (kalıcı mod: yeniden açılacak)")
        elif tur == "ayar":
            acik = bool(m.get("acik", True)); izin = bool(m.get("izin", True))
            kalici = bool(m.get("kalici", _v.get("kalici", False)))
            if (acik, izin, kalici) != (_v["acik"], _v["izin"], _v.get("kalici", False)):
                _v["acik"], _v["izin"], _v["kalici"] = acik, izin, kalici
                _kaydet(); _log(f"ayar: açık={acik} izin={izin} kalıcı={kalici}")
                if not (acik and izin):
                    _v["etkinlik"] = {}; _kaydet(); _s["calisiyor"] = False
    return {"ok": True}


def arac_bilgisi(metin):
    """Paşam'ın o an kullandığı araç ("dosya okunuyor", "Bash" …)."""
    _s["arac"] = ((metin or "").strip()[:60], time.time())


# ---------------- Mac ölçümü ----------------
def _komut(*a):
    try: return subprocess.run(a, capture_output=True, text=True, timeout=5).stdout
    except Exception: return ""


def _olc():
    """CPU (tüm süreçlerin %cpu toplamı / çekirdek), bellek (etkin+kablolu+sıkıştırılmış), pil (varsa)."""
    try: cekirdek = int(_komut("sysctl", "-n", "hw.ncpu").strip() or 1)
    except Exception: cekirdek = 1
    try: cpu = sum(float(x) for x in _komut("ps", "-A", "-o", "%cpu=").split()) / max(cekirdek, 1)
    except Exception: cpu = 0
    bellek = 0
    try:
        toplam = int(_komut("sysctl", "-n", "hw.memsize").strip())
        vm = _komut("vm_stat")
        sayfa = int(vm.split("page size of ")[1].split()[0]) if "page size of " in vm else 16384
        d = {}
        for satir in vm.splitlines():
            if ":" in satir:
                k, v = satir.split(":", 1)
                try: d[k.strip()] = int(v.strip().rstrip("."))
                except ValueError: pass
        kullanilan = (d.get("Anonymous pages", d.get("Pages active", 0)) - d.get("Pages purgeable", 0)
                      + d.get("Pages wired down", 0) + d.get("Pages occupied by compressor", 0)) * sayfa
        bellek = round(100 * kullanilan / toplam)
    except Exception:
        pass
    pil, sarj = -1, False
    io = _komut("ioreg", "-rc", "AppleSmartBattery", "-d", "1")
    if '"CurrentCapacity"' in io:
        def al(ad):
            for satir in io.splitlines():
                if f'"{ad}" =' in satir: return satir.split("=", 1)[1].strip()
            return ""
        try:
            pil = int(al("CurrentCapacity")); en = int(al("MaxCapacity") or 100)
            if en > 100: pil = round(100 * pil / en)   # eski Mac'ler mAh verir
        except ValueError: pil = -1
        sarj = al("IsCharging") == "Yes" or (al("ExternalConnected") == "Yes" and pil >= 95)
    try: disk = int(shutil.disk_usage("/").free / 1e9)   # boş alan, GB (macOS'un gösterdiği ondalık GB)
    except Exception: disk = -1
    return {"cpu": max(0, min(100, round(cpu))), "bellek": max(0, min(100, bellek)), "pil": pil, "sarj": sarj, "disk": disk}


def _olcum():
    if time.time() - _s["olcum_t"] > 10 or _s["olcum"] is None:
        _s["olcum"] = _olc(); _s["olcum_t"] = time.time()
    return _s["olcum"]


# ---------------- içerik ----------------
_durum_ad, _ajanlar = ["bekliyor"], [[]]


def _icerik(bitti=False):
    ad = _durum_ad[0]
    bitis = time.time()
    if not bitti and _s.get("bitti_t") and ad == "bekliyor" and not _ajanlar[0] and time.time() - _s["bitti_t"] < 60:
        bitti, bitis = True, _s["bitti_t"]   # kalıcı mod: iş az önce bitti

    arac, arac_t = _s["arac"]
    if bitti: d, ac = "bitti", "İş bitti"
    elif ad == "dinliyor": d, ac = "dinliyor", "Seni dinliyor"
    elif ad == "yaziya_ceviriyor": d, ac = "yaziya", "Sesi yazıya çeviriyor"
    elif ad == "konusuyor": d, ac = "konusuyor", "Cevap veriyor"
    elif ad == "dusunuyor" and arac and arac_t > _s.get("durum_t", 0): d, ac = "arac", arac
    elif ad == "dusunuyor": d, ac = "dusunuyor", "Düşünüyor…"
    elif ad != "bekliyor": d, ac = "dusunuyor", ad.replace("_", " ")
    else:
        n = len(_ajanlar[0])
        d, ac = "bosta", (f"{n} ajan çalışıyor" if n else "")
    adlar = [a for a in _ajanlar[0]]
    o = _olcum()
    basla = _s["basla"] or time.time()
    return {"durum": d, "aciklama": ac, "ajanSayi": len(adlar), "ajanlar": [x[:24] for x in adlar[:3]],
            "cpu": o["cpu"], "bellek": o["bellek"], "pil": o["pil"], "sarj": o["sarj"], "disk": o.get("disk", -1), "cevrimici": True,
            "basla": float(int(basla)), "sure": float(int(bitis - basla)) if bitti else 0.0}


def durum():
    """Kilit ekranı araç takımı (widget) için anlık özet: GET /medya/durum."""
    ic = _icerik()
    ic.update({"zaman": int(time.time()), "kalici": bool(_v.get("kalici")), "canli": _s["calisiyor"]})
    return ic


# ---------------- APNs ----------------
def _post(sunucu, token, govde, oncelik):
    r = subprocess.run(["curl", "-s", "--http2", "-o", "-", "-w", "\n%{http_code}", "--max-time", "15",
                        "-H", f"authorization: bearer {apns.jeton()}", "-H", f"apns-topic: {KONU}",
                        "-H", "apns-push-type: liveactivity", "-H", f"apns-priority: {oncelik}",
                        "--data-binary", "@-", f"https://{sunucu}/3/device/{token}"],
                       input=govde.encode(), capture_output=True)
    cikti = r.stdout.decode(errors="replace").rsplit("\n", 1)
    kod = int(cikti[-1]) if cikti[-1].strip().isdigit() else 0
    neden = ""
    try: neden = json.loads(cikti[0]).get("reason", "") if cikti[0].strip() else ""
    except Exception: pass
    return kod, neden


def _yuk(olay, icerik, hemen=False):
    simdi = int(time.time())
    aps = {"timestamp": simdi, "event": olay, "content-state": icerik}
    if olay == "start":
        is_var = icerik["durum"] not in ("bosta", "bitti") or icerik["ajanSayi"]
        aps.update({"attributes-type": "PasamEtkinlikAttributes", "attributes": {"baslik": "Paşam"},
                    "alert": {"title": "Paşam çalışıyor" if is_var else "Paşam",
                              "body": icerik["aciklama"] or ("İş başladı" if is_var else "Mac durumu kilit ekranında")}})
    if olay == "end":
        aps["dismissal-date"] = simdi + (0 if hemen else GOSTER_BITTI)
    else:
        aps["stale-date"] = simdi + BAYAT
    return json.dumps({"aps": aps}, ensure_ascii=False)


def _gonder_tek(token, olay, icerik, oncelik, hemen=False):
    """Tek token'a gönder; ortamı (production/sandbox) token'a göre öğrenir. Ölü token'ı siler."""
    sozluk = "baslat" if olay == "start" else "etkinlik"
    bilgi = _v[sozluk].get(token, {})
    sunucular = ["api.sandbox.push.apple.com", "api.push.apple.com"] if bilgi.get("ortam") == "sandbox" \
        else ["api.push.apple.com", "api.sandbox.push.apple.com"]
    govde = _yuk(olay, icerik, hemen)
    try:
        for i, sunucu in enumerate(sunucular):
            kod, neden = _post(sunucu, token, govde, oncelik or (10 if olay != "update" else 5))
            if kod == 200:
                if i == 1:
                    with _kilit:
                        if token in _v[sozluk]: _v[sozluk][token]["ortam"] = "sandbox" if "sandbox" in sunucu else "prod"; _kaydet()
                _log(f"{olay} → ok ({icerik['durum']}, {icerik['ajanSayi']} ajan)")
                return "ok"
            if neden in ("BadDeviceToken", "DeviceTokenNotForTopic") and i == 0:
                continue
            if neden in ("BadDeviceToken", "Unregistered", "ExpiredToken") or kod == 410:
                with _kilit:
                    _v[sozluk].pop(token, None); _kaydet()
                _log(f"{olay}: token geçersiz ({neden or kod}), silindi")
                return "dead"
            _log(f"{olay}: APNs {kod} {neden}")
            return "hata"
        return "hata"
    except Exception as e:
        _log(f"{olay} hata: {e}")
        return "hata"


def _hepsine(olay, icerik, oncelik=0, hemen=False):
    if not apns.HAZIR: return False   # APNs anahtarı yok: Canlı Etkinlik kapalı
    tokenlar = list((_v["baslat"] if olay == "start" else _v["etkinlik"]).keys())
    for t in tokenlar:
        _gonder_tek(t, olay, icerik, oncelik, hemen)
    return bool(tokenlar)


def _baslat(icerik):
    """push-to-start ile yeni etkinlik aç; yaşını (kalıcı modda yenileme için) kaydet."""
    _s["son_start"] = time.time()
    tamam = _hepsine("start", icerik)
    if tamam:
        with _kilit:
            _v["etk_basla"] = time.time(); _kaydet()
    return tamam


# ---------------- döngü ----------------
def _anlamli(icerik):
    return (icerik["durum"], icerik["aciklama"], icerik["ajanSayi"], tuple(icerik["ajanlar"]))


def _olcum_farki(a, b):
    if not a or not b: return True
    return abs(a["cpu"] - b["cpu"]) >= 15 or abs(a["bellek"] - b["bellek"]) >= 8 or a["sarj"] != b["sarj"] or abs(a.get("disk", 0) - b.get("disk", 0)) >= 5 or \
        (a["pil"] >= 0 and abs(a["pil"] - b["pil"]) >= 5)


def durum_degisti(ad):
    """Paşam'ın durumu değişti (araç açıklaması bundan sonra gelirse 'araç çalıştırıyor' sayılır)."""
    if ad != _durum_ad[0]:
        _s["durum_t"] = time.time(); _durum_ad[0] = ad


def adim(durum_ad, ajan_adlari):
    """2 sn'de bir çağrılır (iş parçacığında): kararı verir, gerekirse push yollar."""
    simdi = time.time()
    if durum_ad != _durum_ad[0]: _s["durum_t"] = simdi
    _durum_ad[0], _ajanlar[0] = durum_ad, list(ajan_adlari)
    aktif = durum_ad != "bekliyor" or bool(ajan_adlari)
    izinli = _v["acik"] and _v["izin"]
    kalici = izinli and bool(_v.get("kalici"))
    tut = aktif or kalici   # etkinlik açık tutulsun mu
    if not _s.get("ilk_bitti"):
        _s["ilk_bitti"] = True
        if not tut and _v["etkinlik"]:   # servis kapanırken açık kalmış etkinlik: kapat
            _hepsine("end", _icerik(bitti=True), 10)
            with _kilit:
                _v["etkinlik"] = {}; _kaydet()
    if aktif:
        if not _s["aktif_ilk"]: _s["aktif_ilk"] = simdi
        _s["aktif_son"] = simdi
    else:
        _s["aktif_ilk"] = 0.0
    if aktif: _s["bitti_t"] = 0.0

    if not _s["calisiyor"]:
        hazir = (aktif and simdi - _s["aktif_ilk"] >= BASLAT_GECIKME) or \
                (kalici and (_v["etkinlik"] or simdi - _s.get("son_start", 0.0) >= YENIDEN_BEKLE))
        if tut and izinli and hazir:
            _s["basla"] = _s["aktif_ilk"] if aktif else simdi
            _s["is_var"] = aktif
            _s["calisiyor"] = True
            ic = _icerik()
            if _v["etkinlik"]:   # servis yeniden başladı: eski etkinliği kapat, tazesini aç (sıfırla)
                _log("servis açıldı: canlı etkinlik sıfırlanıyor")
                _hepsine("end", _icerik(), 10, hemen=True)
                with _kilit:
                    _v["etkinlik"] = {}; _kaydet()
                _s["start_yollandi"] = _baslat(ic)
            else:
                _s["start_yollandi"] = _baslat(ic)
                if not _s["start_yollandi"]: _log("başlatma token'ı yok (uygulama bir kez açılmalı / iOS 17.2+ gerekli)")
            _s["son_gonderim"], _s["son_durum"], _s["son_olcum"] = simdi, _anlamli(ic), dict(_s["olcum"] or {})
            _s["bekleyen"] = False
        return

    if not izinli:
        _s["calisiyor"] = False
        return
    if kalici and _v["etkinlik"] and not _v.get("etk_basla"):
        with _kilit: _v["etk_basla"] = simdi; _kaydet()   # yaşı bilinmeyen etkinlik: şimdiden say
    if kalici and simdi - (_v.get("etk_basla") or simdi) >= YENILE and simdi - _s.get("son_start", 0.0) >= YENIDEN_BEKLE:
        # iOS ~8 saatte etkinliği dondurur: eskisini kapat, push-to-start ile tazesini aç
        _log("kalıcı mod: etkinlik yenileniyor")
        if _v["etkinlik"]:
            _hepsine("end", _icerik(), 10, hemen=True)
            with _kilit:
                _v["etkinlik"] = {}; _kaydet()
        ic = _icerik()
        _s["start_yollandi"] = _baslat(ic)
        _s["son_gonderim"], _s["son_durum"], _s["son_olcum"] = simdi, _anlamli(ic), dict(_s["olcum"] or {})
        return
    if not tut and simdi - _s["aktif_son"] >= BITIS_GECIKME:
        _s["calisiyor"] = False
        _hepsine("end", _icerik(bitti=True), 10)
        with _kilit:
            _v["etkinlik"] = {}; _kaydet()   # bitti: token'lar artık işe yaramaz
        _s["basla"] = 0.0
        return
    if not tut:
        return   # bitişi bekliyor: arada güncelleme yollama
    if kalici:
        # kalıcı modda etkinlik kapanmaz: iş başlayınca sayaç o işten başlar, bitince 1 dk "bitti", sonra "boşta"
        if aktif and not _s.get("is_var"):
            _s["is_var"], _s["bitti_t"] = True, 0.0
            _s["basla"] = _s["aktif_ilk"] or simdi
        elif not aktif and _s.get("is_var") and simdi - _s["aktif_son"] >= BITIS_GECIKME:
            _s["is_var"], _s["bitti_t"] = False, simdi
        elif not aktif and _s.get("is_var"):
            return   # bitişi bekliyor (kısa boşlukta "boşta"ya dönüp geri gelmesin)
    ic = _icerik()
    if not _s.get("start_yollandi") and not _v["etkinlik"] and _v["baslat"]:
        # iş sürerken başlatma token'ı yeni geldi (ör. uygulama yeni kuruldu/açıldı): şimdi aç
        _s["start_yollandi"] = _baslat(ic)
        _s["son_gonderim"], _s["son_durum"], _s["son_olcum"] = simdi, _anlamli(ic), dict(_s["olcum"] or {})
        return
    gecen = simdi - _s["son_gonderim"]
    if _anlamli(ic) != _s["son_durum"] or _s["bekleyen"]:
        if gecen >= DURUM_ARALIK:
            _hepsine("update", ic, 10)
            _s["son_gonderim"], _s["son_durum"], _s["son_olcum"] = simdi, _anlamli(ic), dict(_s["olcum"] or {})
            _s["bekleyen"] = False
        else:
            _s["bekleyen"] = True
    elif (gecen >= OLCUM_ARALIK and _olcum_farki(_s["olcum"], _s["son_olcum"])) or gecen >= NABIZ:
        _hepsine("update", ic, 5)
        _s["son_gonderim"], _s["son_olcum"] = simdi, dict(_s["olcum"] or {})


def durum_ozeti():
    return {"calisiyor": _s["calisiyor"], "acik": _v["acik"], "izin": _v["izin"], "kalici": _v.get("kalici"),
            "etk_yas_dk": int((time.time() - _v["etk_basla"]) / 60) if _v.get("etk_basla") else None,
            "baslat_token": len(_v["baslat"]), "etkinlik_token": len(_v["etkinlik"])}


if __name__ == "__main__":
    import sys
    if "--dene" in sys.argv:
        print("ölçüm:", _olc())
        print("içerik:", _icerik())
        govde = _yuk("update", _icerik())
        print("yük boyu:", len(govde.encode()), "bayt")
        for s in ("api.push.apple.com", "api.sandbox.push.apple.com"):
            print(s, _post(s, "ab" * 32, govde, 5))   # beklenen: 400 BadDeviceToken (kimlik/konu doğru)
        print("durum:", durum_ozeti())
