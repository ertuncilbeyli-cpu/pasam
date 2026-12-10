#!/usr/bin/env python3
"""Kurulum betiğinin sesli bilgilendirmesi: çalışan Paşam servisine "şunu söyle" der (Claude'a gitmez).
Kullanım: soyle.py "metin"   — servis yoksa 1 ile çıkar (kur.sh o zaman macOS 'say' kullanır)."""
import asyncio, json, sys

import websockets


async def ana(metin):
    async with websockets.connect("ws://127.0.0.1:47800", open_timeout=3) as ws:
        await ws.send(json.dumps({"tip": "soyle", "metin": metin}, ensure_ascii=False))
        await asyncio.sleep(0.3)

try:
    asyncio.run(ana(" ".join(sys.argv[1:])))
except Exception:
    sys.exit(1)
