#!/usr/bin/env python3
"""Fare ve klavye (Windows; Mac'te cliclick'e aktarır). cliclick ile AYNI sözdizimi, böylece talimat değişmez:
  c:x,y   tıkla          dc:x,y  çift tık        rc:x,y  sağ tık        m:x,y   fareyi götür
  dd:x,y  basılı tut     du:x,y  bırak (sürükle)  t:"metin" yaz          kp:tuş  tuşa bas (enter, esc, tab…)
  kd:ctrl,shift  basılı tut   ku:ctrl,shift  bırak   w:500  bekle (ms)
Koordinatlar ekran.py görüntüsündeki piksellerdir (ölçek otomatik uygulanır).
Örnek: fare.py c:640,400 t:"merhaba" kp:enter     kısayol: fare.py kd:ctrl t:c ku:ctrl"""
import json, shutil, subprocess, sys, time
from pathlib import Path

if sys.platform == "darwin":
    c = shutil.which("cliclick") or "/opt/homebrew/bin/cliclick"
    sys.exit(subprocess.call([c, *sys.argv[1:]]))

try:
    import ctypes
    ctypes.windll.shcore.SetProcessDpiAwareness(2)
except Exception:
    pass
import pyautogui

pyautogui.FAILSAFE = True          # fare sol üst köşeye götürülürse durur (acil fren)
pyautogui.PAUSE = 0.05
OLCEK_DOSYASI = Path(__file__).resolve().parent / "ekran" / "olcek.json"
try: O = json.loads(OLCEK_DOSYASI.read_text())
except Exception: O = {"olcek": 1.0, "sol": 0, "ust": 0}

TUS = {"return": "enter", "enter": "enter", "esc": "esc", "escape": "esc", "tab": "tab", "space": "space",
       "delete": "backspace", "fwd-delete": "delete", "arrow-up": "up", "arrow-down": "down", "arrow-left": "left",
       "arrow-right": "right", "home": "home", "end": "end", "page-up": "pageup", "page-down": "pagedown"}
MOD = {"cmd": "ctrl", "command": "ctrl", "ctrl": "ctrl", "control": "ctrl", "alt": "alt", "option": "alt",
       "shift": "shift", "fn": "fn", "win": "win"}


def nokta(s):
    x, y = (float(v) for v in s.split(",")[:2])
    return round(O["sol"] + x * O["olcek"]), round(O["ust"] + y * O["olcek"])


def yaz(metin):
    """Türkçe karakterler dahil her harfi Unicode olarak yazar (pyautogui.write yalnız ASCII yazar)."""
    import ctypes
    from ctypes import wintypes
    ULONG_PTR = ctypes.c_size_t

    class KEYBDINPUT(ctypes.Structure):
        _fields_ = [("wVk", wintypes.WORD), ("wScan", wintypes.WORD), ("dwFlags", wintypes.DWORD),
                    ("time", wintypes.DWORD), ("dwExtraInfo", ULONG_PTR)]

    class INPUT(ctypes.Structure):
        class _U(ctypes.Union):
            _fields_ = [("ki", KEYBDINPUT), ("pad", ctypes.c_byte * 32)]
        _anonymous_ = ("u",)
        _fields_ = [("type", wintypes.DWORD), ("u", _U)]

    for ch in metin:
        if ch == "\n":
            pyautogui.press("enter"); continue
        b = ch.encode("utf-16-le")                               # emoji vb. iki birimlik karakterler dahil
        for kod in (int.from_bytes(b[i:i + 2], "little") for i in range(0, len(b), 2)):
            for bayrak in (0x0004, 0x0004 | 0x0002):            # KEYEVENTF_UNICODE, + KEYEVENTF_KEYUP
                i = INPUT(type=1)
                i.ki = KEYBDINPUT(0, kod, bayrak, 0, 0)
                ctypes.windll.user32.SendInput(1, ctypes.byref(i), ctypes.sizeof(INPUT))
        time.sleep(0.005)


for arg in sys.argv[1:]:
    komut, _, deger = arg.partition(":")
    deger = deger.strip('"')
    if komut == "c": pyautogui.click(*nokta(deger))
    elif komut == "dc": pyautogui.doubleClick(*nokta(deger))
    elif komut == "rc": pyautogui.rightClick(*nokta(deger))
    elif komut == "m": pyautogui.moveTo(*nokta(deger), duration=0.15)
    elif komut == "dd": pyautogui.mouseDown(*nokta(deger))
    elif komut == "du": pyautogui.mouseUp(*nokta(deger))
    elif komut == "t": yaz(deger)
    elif komut == "kp": pyautogui.press(TUS.get(deger, deger))
    elif komut == "kd": [pyautogui.keyDown(MOD.get(k, k)) for k in deger.split(",")]
    elif komut == "ku": [pyautogui.keyUp(MOD.get(k, k)) for k in deger.split(",")]
    elif komut == "w": time.sleep(float(deger) / 1000)
    else: sys.exit(f"bilinmeyen komut: {arg}")
print("tamam")
