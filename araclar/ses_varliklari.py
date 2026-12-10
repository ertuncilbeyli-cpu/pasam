#!/usr/bin/env python3
"""Uygulamalara gömülen kısa sesleri Paşam'ın kendi ses motoruyla üretir (repoya ses dosyası konmaz).
  - CarPlay uyarıları: mobil/ios/Pasam/arac-dinliyorum.m4a, arac-ilgileniyorum.m4a
  - Kafaya dokununca söylenen tepkiler: servis/dokunma_sesleri.py (Mac + iPhone uygulamasına)
Kullanım (kur.sh çağırır):  <venv>/bin/python araclar/ses_varliklari.py <ses.wav> [<ayar.json>] [--hepsi]
Ses tercihi değişince --hepsi ile yeniden üret, sonra uygulamaları yeniden derle."""
import os, subprocess, sys, tempfile, wave
from pathlib import Path

import numpy as np

REPO = Path(__file__).resolve().parent.parent
arg = [a for a in sys.argv[1:] if not a.startswith("--")]
ses = Path(arg[0]) if arg else None
ayar = Path(arg[1]) if len(arg) > 1 else None
hepsi = "--hepsi" in sys.argv
if not ses or not ses.exists():
    sys.exit("kullanım: ses_varliklari.py <referans ses.wav> [--hepsi]")

CARPLAY = {"arac-dinliyorum": "Dinliyorum.", "arac-ilgileniyorum": "İlgileniyorum."}
hedefler = {ad: REPO / "mobil/ios/Pasam" / f"{ad}.m4a" for ad in CARPLAY}
eksik = [ad for ad, y in hedefler.items() if hepsi or not y.exists()]
if eksik:
    from pocket_tts import TTSModel
    m = TTSModel.load_model(config=str(REPO / "servis/pocket-tr.yaml"), temp=0.45, sampler_decode_steps=8)
    durum = m.get_state_for_audio_prompt(str(ses))
    for ad in eksik:
        a = m.generate_audio(durum, CARPLAY[ad]).detach().cpu().numpy().astype(np.float32).reshape(-1)
        with tempfile.TemporaryDirectory() as g:
            w = Path(g) / "s.wav"
            with wave.open(str(w), "wb") as f:
                f.setnchannels(1); f.setsampwidth(2); f.setframerate(m.sample_rate)
                f.writeframes((np.clip(a, -1, 1) * 32767).astype("<i2").tobytes())
            subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(w), "-ar", "44100", "-c:a", "aac", "-b:a", "96k",
                            str(hedefler[ad])], check=True)
        print("üretildi:", hedefler[ad].relative_to(REPO))

# Dokunma tepkileri (varsa): servis/dokunma_sesleri.py repo düzeninde (servis/../mobil, servis/../uygulama) yazar
ds = REPO / "servis/dokunma_sesleri.py"
if ds.exists():
    env = {**os.environ, "PASAM_SES_DOSYASI": str(ses), **({"PASAM_AYAR_DOSYASI": str(ayar)} if ayar else {})}
    subprocess.run([sys.executable, str(ds)] + (["--hepsi"] if hepsi else []), cwd=str(ds.parent), env=env, check=True)
print("ses varlıkları hazır")
