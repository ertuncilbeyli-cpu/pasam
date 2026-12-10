#!/usr/bin/env python3
"""Paşam'ın Claude Code oturumları aracı (kullanıcının masaüstü uygulamasındaki / terminaldeki oturumlar).
  oturumlar.py liste [--gun 14]            son oturumlar: kimlik, başlık, proje, son hareket, ÇALIŞIYOR mu
  oturumlar.py ara "<ad>"                  ada en çok benzeyen 5 oturum (puanlı) — "şunu mu demek istedin" için
  oturumlar.py ozet <kimlik> [--son 30]    son mesajlar (kullanıcı + Claude metinleri, araç adları) → sen özetle
  oturumlar.py yaz <kimlik> "<mesaj>"      [KAPALI: ekranla yazılır] o oturuma mesaj yazar: oturum kaldığı yerden, kendi klasöründe devam eder.
                                           Ajan olarak çalışır (sayılır, bitince haber gelir). Oturum o an
                                           çalışıyorsa mesajı SIRAYA ALIR: boşa çıkınca kendiliğinden gönderir
                                           (aynı kayda iki yazar olmasın).
Kimlik yerine benzersiz ilk 8 karakter de olur."""
import argparse, difflib, json, os, re, subprocess, sys, time, unicodedata
from pathlib import Path

PROJ = Path.home() / ".claude" / "projects"
S = Path(__file__).resolve().parent
HARIC = {"-Users-" + Path.home().name}   # Paşam'ın kendi oturumları (cwd = ev dizini)
CALISIYOR_SN = 90


def sade(s):
    s = unicodedata.normalize("NFKD", s.lower().replace("ı", "i"))
    return "".join(c for c in s if not unicodedata.combining(c))


def bilgi(f: Path):
    baslik = ilk = cwd = model = ""
    try:
        with open(f, "rb") as d:
            for satir in d:
                if b'"custom-title"' in satir:
                    try: baslik = json.loads(satir).get("customTitle") or baslik
                    except Exception: pass
                elif not cwd and b'"cwd"' in satir:
                    try: cwd = json.loads(satir).get("cwd", "")
                    except Exception: pass
                if not ilk and b'"type":"user"' in satir.replace(b" ", b""):
                    try:
                        m = json.loads(satir).get("message", {}).get("content")
                        if isinstance(m, str) and not m.startswith("<"): ilk = m
                        elif isinstance(m, list):
                            ilk = next((x.get("text", "") for x in m if x.get("type") == "text"
                                        and not x.get("text", "").startswith("<")), "")
                    except Exception: pass
                if b'"model"' in satir and b'"assistant"' in satir:
                    r = re.search(rb'"model":"([^"]+)"', satir)
                    if r: model = r.group(1).decode()
    except OSError:
        pass
    yas = time.time() - f.stat().st_mtime
    if cwd and (cwd.startswith(str(S)) or "/scratchpad" in cwd or "/claude-501/" in cwd):
        return None   # Paşam'ın / araçların kendi geçici oturumları
    return {"id": f.stem, "baslik": baslik or " ".join(ilk.split())[:70] or "(başlıksız)",
            "proje": Path(cwd).name if cwd else f.parent.name, "cwd": cwd, "model": model,
            "son": f.stat().st_mtime, "calisiyor": yas < CALISIYOR_SN, "dosya": str(f)}


def oturumlar(gun):
    sinir = time.time() - gun * 86400
    for k in PROJ.iterdir():
        if not k.is_dir() or k.name in HARIC: continue
        for f in k.glob("*.jsonl"):
            try:
                if f.stat().st_mtime >= sinir: yield f
            except OSError: pass


def zaman(t):
    fark = time.time() - t
    if fark < 120: return "az önce"
    if fark < 3600: return f"{int(fark // 60)} dk önce"
    if fark < 86400: return f"{int(fark // 3600)} sa önce"
    return time.strftime("%d.%m %H:%M", time.localtime(t))


def bul(kimlik):
    eslesen = [f for k in PROJ.iterdir() if k.is_dir() for f in k.glob(f"{kimlik}*.jsonl")]
    if len(eslesen) != 1:
        sys.exit(f"'{kimlik}' için {len(eslesen)} oturum bulundu; tam kimliği ver (liste/ara ile bak).")
    return eslesen[0]


def yazdir(b):
    durum = "ÇALIŞIYOR" if b["calisiyor"] else zaman(b["son"])
    print(f"{b['id'][:8]}  {b['baslik']}  [{b['proje']}]  {durum}")


a = argparse.ArgumentParser()
alt = a.add_subparsers(dest="komut", required=True)
l = alt.add_parser("liste"); l.add_argument("--gun", type=int, default=14)
r = alt.add_parser("ara"); r.add_argument("ad"); r.add_argument("--gun", type=int, default=60)
o = alt.add_parser("ozet"); o.add_argument("kimlik"); o.add_argument("--son", type=int, default=30)
y = alt.add_parser("yaz"); y.add_argument("kimlik"); y.add_argument("mesaj")
y.add_argument("--efor", default="medium")
w = alt.add_parser("_bekle"); w.add_argument("kimlik"); w.add_argument("gorev"); w.add_argument("--efor", default="medium")
g = a.parse_args()

if g.komut == "liste":
    liste = sorted(filter(None, (bilgi(f) for f in oturumlar(g.gun))), key=lambda b: -b["son"])[:40]
    for b in liste: yazdir(b)
    if not liste: print("Son günlerde oturum yok.")

elif g.komut == "ara":
    hedef = sade(g.ad)
    puanli = []
    for f in oturumlar(g.gun):
        b = bilgi(f)
        if not b: continue
        metin = sade(f"{b['baslik']} {b['proje']}")
        p = max(difflib.SequenceMatcher(None, hedef, sade(b["baslik"])).ratio(),
                difflib.SequenceMatcher(None, hedef, sade(b["proje"])).ratio(),
                1.0 if hedef in metin else 0,
                sum(1 for k in hedef.split() if k in metin) / max(1, len(hedef.split())) * 0.9)
        puanli.append((p, b))
    puanli.sort(key=lambda x: (-x[0], -x[1]["son"]))
    for p, b in puanli[:5]:
        print(f"puan {p:.2f}  ", end=""); yazdir(b)
    if puanli and (puanli[0][0] < 0.8 or (len(puanli) > 1 and puanli[1][0] >= puanli[0][0] - 0.05)):
        print("NOT: eşleşme net değil — kullanıcıya hangisini kastettiğini sor.")

elif g.komut == "ozet":
    f = bul(g.kimlik); b = bilgi(f)
    print(f"Oturum: {b['baslik']}  [{b['proje']}]  son hareket: {zaman(b['son'])}"
          f"{'  (ŞU AN ÇALIŞIYOR)' if b['calisiyor'] else ''}")
    olaylar = []
    for satir in open(f, "rb"):
        try: x = json.loads(satir)
        except Exception: continue
        if x.get("type") not in ("user", "assistant") or x.get("isSidechain"): continue
        icerik = x.get("message", {}).get("content")
        if isinstance(icerik, str):
            if not icerik.startswith("<"): olaylar.append(("KULLANICI" if x["type"] == "user" else "CLAUDE", icerik))
            continue
        for p in icerik or []:
            if p.get("type") == "text" and p.get("text", "").strip() and not p["text"].startswith("<"):
                olaylar.append(("KULLANICI" if x["type"] == "user" else "CLAUDE", p["text"]))
            elif p.get("type") == "tool_use":
                girdi = p.get("input", {})
                ne = girdi.get("description") or girdi.get("command") or girdi.get("file_path") or ""
                olaylar.append(("ARAÇ", f"{p.get('name')}: {str(ne)[:120]}"))
    for kim, metin in olaylar[-g.son:]:
        metin = " ".join(metin.split())
        print(f"- {kim}: {metin[:700]}{'…' if len(metin) > 700 else ''}")

elif g.komut == "yaz":
    sys.exit("yaz artık kapalı: bu oturuma Claude uygulamasından ekranla yaz "
             "(open -a Claude, ekran.sh ile bak, servis/fare ile oturumu seçip mesajı yaz ve gönder).")

elif g.komut in ("yaz", "_bekle"):
    f = bul(g.kimlik); b = bilgi(f)
    if not b["cwd"] or not Path(b["cwd"]).is_dir():
        sys.exit(f"Oturumun klasörü bulunamadı: {b['cwd'] or '?'}")
    gd = S / "ajanlar" / "gorevler"; gd.mkdir(parents=True, exist_ok=True)
    if g.komut == "yaz":
        gorev = gd / f"{b['id'][:8]}-{time.strftime('%H%M%S')}.txt"
        gorev.write_text(g.mesaj)
    else:
        gorev = Path(g.gorev)
    if b["calisiyor"]:
        if g.komut == "yaz":
            # meşgul: arka planda bekleyici başlat; oturum boşa çıkınca (son 90 sn yazmamışsa) mesajı gönderir
            log = gd / f"{gorev.stem}-bekleyici.log"
            subprocess.Popen([sys.executable, __file__, "_bekle", b["id"], str(gorev), "--efor", g.efor],
                             stdout=open(log, "w"), stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL,
                             start_new_session=True)
            print(f"'{b['baslik']}' şu an çalışıyor; mesaj SIRAYA ALINDI. Oturum boşa çıkınca (en çok 12 saat beklenir) "
                  "otomatik gönderilecek, iş bitince servis haber verecek.")
            sys.exit(0)
        bas = time.time()
        while bilgi(f)["calisiyor"]:
            if time.time() - bas > 12 * 3600: sys.exit("12 saat beklendi, oturum boşa çıkmadı; mesaj gönderilmedi.")
            time.sleep(20)
        b = bilgi(f)
    komut = [sys.executable, str(S / "ajan.py"), f"→ {b['baslik'][:30]}", b["cwd"], str(gorev),
             "--oturum", b["id"], "--efor", g.efor]
    if b["model"]: komut += ["--model", b["model"]]
    r = subprocess.run(komut, capture_output=True, text=True)
    print(r.stdout or r.stderr)
    print("Not: masaüstü uygulamasında o oturum açıksa yeni mesajları görmek için oturumu yeniden açmak gerekebilir.")
