"""Platform farkları (macOS / Windows) tek yerde.

Paşam ilk olarak Mac için yazıldı; servis Windows'ta da çalışsın diye Mac'e özgü çağrılar (caffeinate, sips, ps,
lsof, mlx-whisper, cliclick, screencapture…) buradan geçer. Mac'te davranış birebir aynıdır.
Windows desteği DENEYSELDİR: gerçek bir Windows makinesinde test edilmedi (bkz. README, "Windows").
"""
import os, re, shutil, subprocess, sys
from pathlib import Path

MAC = sys.platform == "darwin"
WINDOWS = os.name == "nt"
KOK = Path(__file__).resolve().parent
CLAUDE = shutil.which("claude") or ("claude.exe" if WINDOWS else "/usr/local/bin/claude")
PY = sys.executable

# Windows: konsol penceresi açmadan, Paşam kapansa da süren ayrı süreç
_CREATE_NO_WINDOW = 0x08000000
_CREATE_NEW_PROCESS_GROUP = 0x00000200
_CREATE_BREAKAWAY_FROM_JOB = 0x01000000


def ayrik(**kw):
    """subprocess.Popen için 'ayrı oturum' bayrakları (Mac: start_new_session, Windows: creationflags)."""
    if WINDOWS:
        kw["creationflags"] = kw.get("creationflags", 0) | _CREATE_NO_WINDOW | _CREATE_NEW_PROCESS_GROUP
    else:
        kw["start_new_session"] = True
    return kw


def ayrik_baslat(komut, **kw):
    """Arka planda bağımsız süreç başlatır. Windows'ta üst sürecin iş nesnesinden (job) ayrılmayı dener:
    böylece onu başlatan komut satırı kapansa da süreç yaşar."""
    if WINDOWS:
        try:
            return subprocess.Popen(komut, **ayrik(creationflags=_CREATE_BREAKAWAY_FROM_JOB, **kw))
        except OSError:
            pass
    return subprocess.Popen(komut, **ayrik(**kw))


def pid_yasiyor(pid: int) -> bool:
    if WINDOWS:
        try:
            import psutil
            return psutil.pid_exists(pid)
        except ImportError:
            r = subprocess.run(["tasklist", "/FI", f"PID eq {pid}", "/NH"], capture_output=True, text=True)
            return str(pid) in r.stdout
    try:
        os.kill(pid, 0); return True        # Windows'ta os.kill(pid, 0) süreci ÖLDÜRÜR: yalnız POSIX'te
    except ProcessLookupError:
        return False
    except PermissionError:
        return True


_UYANIK_WIN = r"""
import ctypes, sys, time
k = ctypes.windll.kernel32
k.SetThreadExecutionState(0x80000001)          # ES_CONTINUOUS | ES_SYSTEM_REQUIRED
pid, son = int(sys.argv[1]), time.time() + float(sys.argv[2])
while time.time() < son:
    if pid:
        h = k.OpenProcess(0x1000, False, pid)  # PROCESS_QUERY_LIMITED_INFORMATION
        if not h: break
        c = ctypes.c_ulong(); k.GetExitCodeProcess(h, ctypes.byref(c)); k.CloseHandle(h)
        if c.value != 259: break                 # STILL_ACTIVE değil
    time.sleep(20)
"""


def uyanik_tut(saniye: int = 7200, pid: int | None = None):
    """Bilgisayar uyumasın: belirli süre ya da verilen süreç yaşadıkça (Mac: caffeinate)."""
    try:
        if MAC:
            arg = ["caffeinate", "-i"] + (["-w", str(pid)] if pid else ["-t", str(saniye)])
            subprocess.Popen(arg, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, **ayrik())
        elif WINDOWS:
            subprocess.Popen([PY, "-c", _UYANIK_WIN, str(pid or 0), str(saniye if not pid else 48 * 3600)],
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, **ayrik())
    except Exception:
        pass


def kucuk_resim(kaynak: str, hedef: str, boy: int = 480):
    """Küçük JPEG önizleme (Mac: sips; diğerleri: Pillow)."""
    if MAC:
        subprocess.run(["sips", "-s", "format", "jpeg", "-Z", str(boy), kaynak, "--out", hedef],
                       capture_output=True, timeout=30)
        return
    from PIL import Image
    with Image.open(kaynak) as im:
        im.thumbnail((boy, boy))
        im.convert("RGB").save(hedef, "JPEG", quality=82)


# ---------------- ses tanıma: Mac'te mlx-whisper, Windows'ta faster-whisper (aynı arayüz) ----------------
class _Whisper:
    _fw = None

    def _model(self):
        if self._fw is None:
            from faster_whisper import WhisperModel
            import yapilandirma
            ad = yapilandirma.al("WHISPER_MODELI", "large-v3-turbo")
            self._fw = WhisperModel(ad, device="auto", compute_type="int8")
        return self._fw

    def transcribe(self, ses, path_or_hf_repo=None, language="tr", condition_on_previous_text=False, **kw):
        if MAC:
            import mlx_whisper
            return mlx_whisper.transcribe(ses, path_or_hf_repo=path_or_hf_repo, language=language,
                                          condition_on_previous_text=condition_on_previous_text, **kw)
        parcalar, _ = self._model().transcribe(ses, language=language, beam_size=5,
                                               condition_on_previous_text=condition_on_previous_text)
        seg = [{"text": p.text, "no_speech_prob": p.no_speech_prob} for p in parcalar]
        return {"text": "".join(s["text"] for s in seg), "segments": seg}


whisper = _Whisper()


# ---------------- sistem talimatını platforma uyarla ----------------
WINDOWS_NOTU = """
- BU BİLGİSAYAR WINDOWS (Mac değil). Yukarıdaki Mac'e özgü şeylerin karşılığı:
  * Araçları her zaman Paşam'ın Python'uyla çalıştır: "{py}" "{kok}/<araç>.py" … (yukarıdaki komutlar böyle yazıldı).
  * Komutlar Git Bash'te çalışır; Windows komutu gerekiyorsa: powershell -NoProfile -Command "…".
  * Ekrana bakmak: "{py}" "{kok}/ekran.py" (yazdığı PNG'yi Read ile aç). Fare/klavye: "{py}" "{kok}/fare.py"
    (cliclick ile AYNI sözdizimi: c:x,y dc:x,y rc:x,y m:x,y dd:x,y du:x,y t:"metin" kp:enter kd:ctrl ku:ctrl w:500).
    Mac'teki cmd kısayolları Windows'ta ctrl'dir (kd:ctrl t:c ku:ctrl = kopyala).
  * Uygulama açmak: powershell -NoProfile -Command "Start-Process 'uygulama-adı-ya-da-yol'".
  * Program kurmak: winget install --id <Kimlik> -e (Homebrew yok).
  * "Mac (çentik uygulaması)" kaynağı burada Windows'taki masaüstü panelidir.
  * Bu bilgisayarda OLMAYANLAR: uyku.py (planlı uyanma), Mac Ekranı canlı izleme, WhatsApp taslağında rehberden
    numara bulma, AppleScript/osascript. İstenirse "Windows'ta bu yok patron" de.
"""


def istemi_uyarla(istem: str) -> str:
    """Mac için yazılmış sistem talimatını Windows'ta uyarlar (Mac'te dokunmaz)."""
    if not WINDOWS:
        return istem
    kok, kokp, py = str(KOK), KOK.as_posix(), Path(PY).as_posix()
    istem = istem.replace(kok, kokp)
    istem = re.sub(r'"' + re.escape(kokp) + r'/ekran\.sh"', f'"{py}" "{kokp}/ekran.py"', istem)
    istem = re.sub(r'(?<!" )"' + re.escape(kokp) + r'/([A-Za-z_]+\.py)"', f'"{py}" "{kokp}/\\1"', istem)
    istem = re.sub(r"\bekran\.sh\b", "ekran.py", istem)
    istem = re.sub(r"\bcliclick\b", f'"{py}" "{kokp}/fare.py"', istem)
    istem = istem.replace("open -a \"Uygulama\"", "powershell -NoProfile -Command \"Start-Process 'Uygulama'\"")
    istem = istem.replace("Homebrew: brew install / brew install --cask", "winget install --id <Kimlik> -e")
    return istem + WINDOWS_NOTU.format(py=py, kok=kokp)
