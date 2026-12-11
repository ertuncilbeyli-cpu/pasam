#!/usr/bin/env python3
"""Uygulamalara gömülen kısa sesleri Paşam'ın kendi ses motoruyla üretir (repoya ses dosyası konmaz).
  - Kafaya dokununca söylenen tepkiler: servis/dokunma_sesleri.py (Mac + iPhone uygulamasına)
Kullanım (kur.sh çağırır):  <venv>/bin/python araclar/ses_varliklari.py <ses.wav> [<ayar.json>] [--hepsi]
Ses tercihi değişince --hepsi ile yeniden üret, sonra uygulamaları yeniden derle."""
import os, subprocess, sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
arg = [a for a in sys.argv[1:] if not a.startswith("--")]
ses = Path(arg[0]) if arg else None
ayar = Path(arg[1]) if len(arg) > 1 else None
hepsi = "--hepsi" in sys.argv
if not ses or not ses.exists():
    sys.exit("kullanım: ses_varliklari.py <referans ses.wav> [--hepsi]")

# CarPlay dinleme/bitiş sesleri artık konuşma değil, koddan üretilmiş kısa zil sesleri (araclar/carplay-sesler-uret.py);
# dosyalar repoda hazır: mobil/ios/Pasam/arac-dinliyorum.m4a, arac-ilgileniyorum.m4a

# Dokunma tepkileri (varsa): servis/dokunma_sesleri.py repo düzeninde (servis/../mobil, servis/../uygulama) yazar
ds = REPO / "servis/dokunma_sesleri.py"
if ds.exists():
    env = {**os.environ, "PASAM_SES_DOSYASI": str(ses), **({"PASAM_AYAR_DOSYASI": str(ayar)} if ayar else {})}
    subprocess.run([sys.executable, str(ds)] + (["--hepsi"] if hepsi else []), cwd=str(ds.parent), env=env, check=True)
print("ses varlıkları hazır")
