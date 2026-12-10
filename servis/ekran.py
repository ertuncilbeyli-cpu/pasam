#!/usr/bin/env python3
"""Paşam'ın gözü (Windows ve Mac): ana ekranın görüntüsünü alır.
Windows: mss ile; görüntü en çok 1600 piksel genişliğe küçültülür ve ölçek fare.py için kaydedilir, böylece
görüntüdeki (x,y) piksel = fare.py koordinatı olur. Mac'te ekran.sh'yi çağırır (screencapture).
  ekran.py            → servis/ekran/ekran.png yolunu ve boyutunu yazar
  ekran.py --tam      → küçültmeden (ince yazıları okumak için)"""
import json, subprocess, sys
from pathlib import Path

KOK = Path(__file__).resolve().parent
D = KOK / "ekran"
D.mkdir(exist_ok=True)
CIKTI = D / "ekran.png"
OLCEK = D / "olcek.json"
EN_FAZLA = 1600

if sys.platform == "darwin":
    sys.exit(subprocess.call(["/bin/zsh", str(KOK / "ekran.sh")]))

try:
    import ctypes
    ctypes.windll.shcore.SetProcessDpiAwareness(2)   # gerçek piksel (fare.py de aynısını yapar)
except Exception:
    pass
try:
    import mss
    from PIL import Image
except ImportError:
    sys.exit("ekran.py: mss ve Pillow gerekli (kur.ps1 kurar)")

with mss.mss() as s:
    m = s.monitors[1]                     # ana ekran
    g = s.grab(m)
    im = Image.frombytes("RGB", g.size, g.rgb)
olcek = 1.0
if "--tam" not in sys.argv and im.width > EN_FAZLA:
    olcek = im.width / EN_FAZLA
    im = im.resize((EN_FAZLA, round(im.height / olcek)), Image.LANCZOS)
im.save(CIKTI)
OLCEK.write_text(json.dumps({"olcek": olcek, "sol": m["left"], "ust": m["top"]}))
print(f"{CIKTI} {im.width}x{im.height} — görüntüdeki piksel koordinatı doğrudan fare.py koordinatıdır")
