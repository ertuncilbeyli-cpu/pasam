#!/usr/bin/env python3
"""Ses motorunu dener: ses_dene.py <pocket-tr.yaml> <referans ses.wav> "<metin>" <çıkış.wav>
Kendi sesini eklediğinde de bununla dinleyebilirsin (belgeler/kendi-sesin.md)."""
import sys, wave

import numpy as np
from pocket_tts import TTSModel

yaml, ref, metin, cikis = sys.argv[1:5]
m = TTSModel.load_model(config=yaml, temp=0.45, sampler_decode_steps=8)
durum = m.get_state_for_audio_prompt(ref)
a = m.generate_audio(durum, metin).detach().cpu().numpy().astype(np.float32).reshape(-1)
with wave.open(cikis, "wb") as w:
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(m.sample_rate)
    w.writeframes((np.clip(a, -1, 1) * 32767).astype("<i2").tobytes())
print(cikis)
