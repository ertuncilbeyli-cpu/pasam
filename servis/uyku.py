#!/usr/bin/env python3
"""Paşam'ın uyku aracı: bilgisayarı uyutur, belirtilen saatte (ya da Claude kotası açılınca) uyandırır,
uyanınca yarım kalan işe devam edilir.
  uyku.py uyu --saat "2026-12-07 09:00" [--gorev "uyanınca ne yapılacak"]
  uyku.py uyu --kota [--gorev "..."]            haftalık kota sıfırlanınca (+3 dk) uyan
  uyku.py uyu --saat ... --hemen-degil           yalnız uyanma planı kur, uyutma
  uyku.py durum                                  kurulu plan
  uyku.py iptal                                  planı ve uyanma saatini iptal et
Uyanma saatini kurmak yönetici yetkisi ister: /etc/sudoers.d/pasam-uyanma yalnız
`pmset schedule wake` ve `pmset schedule cancel wake` komutlarına şifresiz izin verir."""
import argparse, datetime as dt, json, subprocess, sys, time
if sys.platform != "darwin":
    sys.exit("Planlı uyku ve uyanma yalnız Mac'te var (pmset).")
from pathlib import Path

S = Path(__file__).resolve().parent
PLAN = S / "uyaninca.json"
KOTA = S / "kota.json"
PMSET = "/usr/bin/pmset"


def pm_tarih(t: dt.datetime):
    return t.strftime("%m/%d/%y %H:%M:%S")


def uyanma_kur(t: dt.datetime):
    r = subprocess.run(["sudo", "-n", PMSET, "schedule", "wake", pm_tarih(t)], capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit("Uyanma saati kurulamadı: yönetici izni yok. Kullanıcı bir kez şu kurulumu yapmalı "
                 "(Paşam'ın uyku izni). Hata: " + (r.stderr or r.stdout).strip()[:200])


def uyanma_iptal(t: dt.datetime):
    subprocess.run(["sudo", "-n", PMSET, "schedule", "cancel", "wake", pm_tarih(t)], capture_output=True)


a = argparse.ArgumentParser()
alt = a.add_subparsers(dest="k", required=True)
u = alt.add_parser("uyu")
u.add_argument("--saat"); u.add_argument("--kota", action="store_true")
u.add_argument("--gorev", default=""); u.add_argument("--hemen-degil", action="store_true")
alt.add_parser("durum"); alt.add_parser("iptal")
g = a.parse_args()

if g.k == "durum":
    if not PLAN.exists(): print("Kurulu uyanma planı yok.")
    else:
        p = json.loads(PLAN.read_text())
        print(f"Uyanma: {p['saat']}  görev: {p.get('gorev') or '(yok)'}")
    sys.exit(0)

if g.k == "iptal":
    if PLAN.exists():
        p = json.loads(PLAN.read_text())
        uyanma_iptal(dt.datetime.fromisoformat(p["saat"]))
        PLAN.unlink()
        print("Uyanma planı iptal edildi.")
    else:
        print("Kurulu plan yoktu.")
    sys.exit(0)

if g.kota:
    try: sifir = json.loads(KOTA.read_text())["sifirlanma"]
    except Exception: sys.exit("Kotanın sıfırlanma saati bilinmiyor; --saat ile saat ver.")
    t = dt.datetime.fromtimestamp(sifir) + dt.timedelta(minutes=3)
elif g.saat:
    try: t = dt.datetime.fromisoformat(g.saat)
    except ValueError: sys.exit("Saat biçimi: 'YYYY-AA-GG SS:DD' (ör. 2026-12-07 09:00)")
else:
    sys.exit("--saat ya da --kota ver.")
simdi = dt.datetime.now()
if t <= simdi + dt.timedelta(minutes=2):
    sys.exit(f"Uyanma saati ({t:%d.%m %H:%M}) çok yakın ya da geçmiş; uyutmaya gerek yok.")

uyanma_kur(t)
PLAN.write_text(json.dumps({"saat": t.isoformat(timespec="minutes"), "gorev": g.gorev,
                            "kuruldu": simdi.isoformat(timespec="minutes")}, ensure_ascii=False))
print(f"Uyanma kuruldu: {t:%d.%m.%Y %H:%M}" + (f" — uyanınca: {g.gorev}" if g.gorev else ""))
if not g.hemen_degil:
    # cevabını bitirebilsin diye 25 sn sonra uyu (ayrık süreç: bu komut hemen döner)
    subprocess.Popen(["/bin/sh", "-c", f"sleep 25; {PMSET} sleepnow"], start_new_session=True,
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL)
    print("Bilgisayar ~25 sn sonra uyuyacak.")
