"""Paşam — Windows masaüstü uygulaması (DENEYSEL: gerçek bir Windows'ta test edilmedi).

Mac'teki çentik uygulamasının (uygulama/main.swift) karşılığı:
  - ekranın tepesinden sarkan küçük panel: aynı 3B kafa (three.js), durum rengi, mikrofon, sohbet
  - ilk açılışta kurulum penceresi: model/efor, mikrofon, bildirim, Tailscale + telefon karekodu
  - bildirim alanı (tepsi) simgesi; servisi (servis/pasam.py) başlatır, kapanınca durdurur
Çalıştırma (kur.ps1 başlangıca ekler):  <Paşam>\\.venv\\Scripts\\pythonw.exe <Paşam>\\windows\\masaustu.py [--kurulum]
"""
import json, os, re, shutil, socket, subprocess, sys, threading, time, webbrowser
from pathlib import Path

import webview

KOK = Path(__file__).resolve().parent                     # <Paşam>\windows
EV = Path(os.environ.get("PASAM_KOK") or KOK.parent)      # <Paşam> (kur.ps1: %LOCALAPPDATA%\Pasam)
SERVIS = EV / "servis"
AYAR = SERVIS / "ayar.json"
GIZLI = SERVIS / "gizli"
DURUM = KOK / "kurulum.json"
PY = EV / ".venv" / "Scripts" / "python.exe"
YENI_KONSOL, PENCERESIZ = 0x00000010, 0x08000000
KAPALI, ACIK = (380, 60), (460, 640)


def config(anahtar, varsayilan=""):
    """<Paşam>\\pasam.config (KEY="değer")."""
    try:
        for s in (EV / "pasam.config").read_text(encoding="utf-8").splitlines():
            k, _, v = s.partition("=")
            if k.strip() == anahtar: return v.split(" #")[0].strip().strip('"\'') or varsayilan
    except OSError:
        pass
    return varsayilan


def json_oku(yol, varsayilan=None):
    try: return json.loads(Path(yol).read_text(encoding="utf-8"))
    except Exception: return {} if varsayilan is None else varsayilan


def json_yaz(yol, veri):
    Path(yol).parent.mkdir(parents=True, exist_ok=True)
    gecici = Path(str(yol) + ".yeni")
    gecici.write_text(json.dumps(veri, ensure_ascii=False, indent=2), encoding="utf-8")
    os.replace(gecici, yol)


def port_acik(port=47800):
    with socket.socket() as s:
        s.settimeout(0.3)
        return s.connect_ex(("127.0.0.1", port)) == 0


# ---------------- servis ----------------
def servis_baslat():
    if port_acik(): return
    env = {**os.environ, "PYTHONUNBUFFERED": "1", "PYTHONUTF8": "1", "PYTHONIOENCODING": "utf-8"}
    log = open(SERVIS / "log.txt", "ab")
    subprocess.Popen([str(PY), str(SERVIS / "pasam.py")], cwd=str(EV), stdout=log, stderr=subprocess.STDOUT,
                     stdin=subprocess.DEVNULL, env=env, creationflags=PENCERESIZ)


def servis_durdur():
    import psutil
    hedef = str(SERVIS / "pasam.py").lower()
    for p in psutil.process_iter(["cmdline"]):
        try:
            if any(hedef == str(a).lower() for a in (p.info["cmdline"] or [])):
                p.terminate()
        except (psutil.NoSuchProcess, psutil.AccessDenied):
            pass


# ---------------- Tailscale ----------------
def ts_cli():
    for y in (Path(os.environ.get("ProgramFiles", r"C:\Program Files")) / "Tailscale" / "tailscale.exe",):
        if y.exists(): return str(y)
    return shutil.which("tailscale")


def ts(arg, zaman=20):
    c = ts_cli()
    if not c: return 1, "Tailscale kurulu değil."
    try:
        r = subprocess.run([c, *arg], capture_output=True, text=True, timeout=zaman, creationflags=PENCERESIZ)
        return r.returncode, (r.stdout + r.stderr)
    except Exception as e:
        return 1, str(e)


def ts_durum():
    kod, cikti = ts(["status", "--json"], 8)
    if kod != 0: return False, None
    try: j = json.loads(cikti)
    except ValueError: return False, None
    ad = ((j.get("Self") or {}).get("DNSName") or "").rstrip(".") or None
    return j.get("BackendState") == "Running", ad


def telefon_kodu(ad):
    jeton = json_oku(AYAR).get("telefon_jeton")
    return f"wss://{ad}/?jeton={jeton}" if ad and jeton else None


def karekod_svg(metin):
    import qrcode, qrcode.image.svg
    return qrcode.make(metin, image_factory=qrcode.image.svg.SvgPathImage, box_size=8).to_string(encoding="unicode")


# ---------------- sesli anlatım (servis yoksa Windows'un Türkçe sesi) ----------------
_sapi = {"p": None}
SAPI = ("Add-Type -AssemblyName System.Speech; $s = New-Object System.Speech.Synthesis.SpeechSynthesizer; "
        "$v = $s.GetInstalledVoices() | Where-Object { $_.VoiceInfo.Culture.Name -eq 'tr-TR' } | Select-Object -First 1; "
        "if ($v) { $s.SelectVoice($v.VoiceInfo.Name); $s.Speak([Console]::In.ReadToEnd()) }")


def soyle(metin):
    if port_acik():
        try:
            from websockets.sync.client import connect
            with connect("ws://127.0.0.1:47800", open_timeout=3) as w:
                w.send(json.dumps({"tip": "soyle", "metin": metin}, ensure_ascii=False)); time.sleep(0.2)
            return
        except Exception:
            pass
    try:
        if _sapi["p"] and _sapi["p"].poll() is None: _sapi["p"].kill()
        _sapi["p"] = subprocess.Popen(["powershell", "-NoProfile", "-Command", SAPI], stdin=subprocess.PIPE,
                                      creationflags=PENCERESIZ)
        _sapi["p"].stdin.write(metin.encode("utf-8")); _sapi["p"].stdin.close()
    except Exception:
        pass


# ---------------- JS'e açılan işlevler (alt çizgili adlar JS'e açılmaz) ----------------
class Api:
    def __init__(self):
        self._panel = None
        self._kurulum = None
        self._tepsi = None
        self._acik = False
        self._gizli = False

    # panel
    def boyut(self, acik):
        self._acik = bool(acik)
        w, h = ACIK if acik else KAPALI
        try:
            ekran = webview.screens[0]
            self._panel.resize(w, h)
            self._panel.move(ekran.x + (ekran.width - w) // 2, ekran.y)
        except Exception:
            pass

    def servis_baslat(self):
        servis_baslat()

    def bildir(self, baslik, metin):
        try: self._tepsi.notify(str(metin)[:250], str(baslik))
        except Exception: pass

    def kurulum_ac(self):
        if self._kurulum is not None:
            try: self._kurulum.show(); self._kurulum.restore(); return
            except Exception: self._kurulum = None
        self._kurulum = webview.create_window("Paşam Kurulumu", "arayuz/kurulum.html", js_api=self, width=600, height=720,
                                              background_color="#161618")
        self._kurulum.events.closed += lambda: setattr(self, "_kurulum", None)

    def soyle(self, metin):
        threading.Thread(target=soyle, args=(str(metin),), daemon=True).start()

    # kurulum durumu
    def kurulum_sira(self, yeni=None):
        d = json_oku(DURUM)
        if yeni is not None:
            d["sira"] = int(yeni); json_yaz(DURUM, d)
        return int(d.get("sira", 0))

    def kurulum_bitti(self):
        json_yaz(DURUM, {**json_oku(DURUM), "tamam": True, "sira": 0})

    # model / efor
    def ayar_oku(self):
        a = json_oku(AYAR)
        m = str(a.get("model", "sonnet")).lower()
        secim = next((k for k in ("opus", "sonnet", "haiku") if m == k or m.startswith(f"claude-{k}")), "ozel")
        return {"secim": secim, "ozel": a.get("model", "") if secim == "ozel" else "", "efor": a.get("efor", "low"),
                "model_secildi": bool(a.get("model_secildi"))}

    def model_kaydet(self, secim, efor, ozel="", anahtar="", adres=""):
        ad = (ozel or "").strip() if secim == "ozel" else secim
        if not ad or not re.fullmatch(r"[A-Za-z0-9._:/@\[\]-]+", ad):
            return {"ok": False, "mesaj": "Model adını yaz (ör. claude-sonnet-5-5 ya da sunucunun verdiği ad)."}
        if efor not in ("low", "medium", "high"): efor = "low"
        if secim == "ozel" and (anahtar or "").strip():
            GIZLI.mkdir(parents=True, exist_ok=True)
            satir = f"ANTHROPIC_API_KEY={anahtar.strip()}\n" + (f"ANTHROPIC_BASE_URL={adres.strip()}\n" if (adres or "").strip() else "")
            yol = GIZLI / "anthropic.env"
            yol.write_text(satir, encoding="utf-8")
            # yalnız bu kullanıcı okuyabilsin (miras izinleri kaldır)
            subprocess.run(["icacls", str(yol), "/inheritance:r", "/grant:r", f"{os.environ.get('USERNAME', '')}:F"],
                           capture_output=True, creationflags=PENCERESIZ)
        a = json_oku(AYAR)
        a.update(model=ad, efor=efor, model_secildi=True)
        json_yaz(AYAR, a)
        servis_durdur()
        threading.Timer(2.0, servis_baslat).start()
        adlar = {"opus": "Opus", "sonnet": "Sonnet", "haiku": "Haiku"}
        eforlar = {"low": "düşük", "medium": "orta", "high": "yüksek"}
        return {"ok": True, "mesaj": f"Kaydedildi: {adlar.get(ad, ad)}, efor {eforlar[efor]}. Paşam yeniden başlıyor.",
                "soz": f"Tamam patron, {adlar.get(ad, 'seçtiğin model')} ve {eforlar[efor]} eforla çalışacağım."}

    # mikrofon
    def mikrofon_dene(self):
        izin = ""
        try:
            import winreg
            with winreg.OpenKey(winreg.HKEY_CURRENT_USER,
                                r"Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone") as k:
                izin = winreg.QueryValueEx(k, "Value")[0]
        except OSError:
            pass
        if izin == "Deny":
            return {"ok": False, "mesaj": "Windows mikrofon erişimi kapalı: Ayarlar > Gizlilik > Mikrofon'dan aç."}
        try:
            import numpy as np, sounddevice as sd
            kayit = sd.rec(int(2 * 16000), samplerate=16000, channels=1, dtype="float32"); sd.wait()
            duzey = float(np.sqrt(np.mean(np.square(kayit))))
        except Exception as e:
            return {"ok": False, "mesaj": f"Mikrofon açılamadı: {e}"}
        if duzey < 0.002:
            return {"ok": False, "mesaj": "Ses gelmedi. Mikrofon takılı mı, Windows'ta doğru giriş aygıtı seçili mi? "
                                          "Gizlilik > Mikrofon > 'Masaüstü uygulamalarının erişimine izin ver' açık olmalı."}
        return {"ok": True, "mesaj": f"Mikrofon çalışıyor (ses düzeyi {duzey:.3f})."}

    def ayarlari_ac(self, sayfa):
        if sayfa and str(sayfa).startswith("ms-settings:"): os.startfile(sayfa)

    # Tailscale + telefon
    def tailscale_durum(self):
        if not ts_cli(): return {"kurulu": False}
        calisiyor, ad = ts_durum()
        d = {"kurulu": True, "calisiyor": calisiyor, "ad": ad}
        if calisiyor:
            kod, cikti = ts(["serve", "status", "--json"], 8)
            if kod == 0 and "127.0.0.1:47801" in cikti:
                tk = telefon_kodu(ad)
                if tk:
                    from urllib.parse import quote
                    sema = config("IOS_BUNDLE_ID", "pasam").lower()
                    d["svg"] = karekod_svg(f"{sema}://baglan?kod={quote(tk, safe='')}")
        return d

    def tailscale_kur(self):
        subprocess.Popen(["powershell", "-NoProfile", "-Command",
                          "winget install --id tailscale.tailscale -e --accept-source-agreements --accept-package-agreements; "
                          "Write-Host ''; Read-Host 'Bitti. Pencereyi kapatmak için Enter'"], creationflags=YENI_KONSOL)

    def tailscale_ac(self):
        gui = Path(os.environ.get("ProgramFiles", r"C:\Program Files")) / "Tailscale" / "tailscale-ipn.exe"
        if gui.exists(): subprocess.Popen([str(gui)], creationflags=PENCERESIZ)
        threading.Thread(target=lambda: ts(["up"], 120), daemon=True).start()   # giriş sayfasını tarayıcıda açar

    def kapilari_ac(self):
        k1, c1 = ts(["serve", "--bg", "--https=443", "http://127.0.0.1:47801"], 25)
        k2, c2 = ts(["serve", "--bg", "--https=443", "--set-path=/medya", "http://127.0.0.1:47802"], 25)
        if k1 == 0 and k2 == 0:
            return {"ok": True, "mesaj": "Kapı açık. Telefonda Paşam uygulamasını aç ve karekodu okut."}
        cikti = c1 + "\n" + c2
        m = re.search(r"https://login\.tailscale\.com\S*", cikti)
        if m: webbrowser.open(m.group(0))
        return {"ok": False, "sayfa": bool(m),
                "mesaj": "Tailscale yönetim sayfasında HTTPS'i etkinleştir, sonra tekrar bas.\n" + cikti.strip()[:300]}

    def kodu_kopyala(self):
        calisiyor, ad = ts_durum()
        kod = telefon_kodu(ad) if calisiyor else None
        if kod: subprocess.run("clip", input=kod.encode("ascii"), shell=True, creationflags=PENCERESIZ)
        return bool(kod)


# ---------------- tepsi simgesi ----------------
def tepsi_simgesi(api, kapat):
    import pystray
    from PIL import Image, ImageDraw
    im = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.rounded_rectangle((6, 12, 58, 54), radius=12, fill=(70, 74, 84, 255))
    d.rounded_rectangle((12, 20, 52, 46), radius=8, fill=(8, 8, 8, 255))
    for x in (20, 36): d.rounded_rectangle((x, 27, x + 9, 33), radius=2, fill=(255, 115, 32, 255))
    d.line((32, 4, 32, 12), fill=(110, 114, 124, 255), width=3)
    d.ellipse((28, 1, 36, 9), fill=(255, 115, 32, 255))

    def goster_gizle(*_):
        try:
            if api._gizli: api._panel.show()
            else: api._panel.hide()
            api._gizli = not api._gizli
        except Exception:
            pass

    menu = pystray.Menu(
        pystray.MenuItem("Paneli göster / gizle", goster_gizle, default=True),
        pystray.MenuItem("Kurulum", lambda *_: api.kurulum_ac()),
        pystray.MenuItem("Servisi yeniden başlat", lambda *_: (servis_durdur(), threading.Timer(2, servis_baslat).start())),
        pystray.MenuItem("Çıkış", lambda *_: kapat()),
    )
    t = pystray.Icon("pasam", im, "Paşam", menu)
    t.run_detached()
    return t


def main():
    os.chdir(KOK)
    servis_baslat()
    api = Api()
    try: ekran = webview.screens[0]; x, y = ekran.x + (ekran.width - KAPALI[0]) // 2, ekran.y
    except Exception: x, y = None, 0
    api._panel = webview.create_window("Paşam", "arayuz/index.html", js_api=api, width=KAPALI[0], height=KAPALI[1],
                                       x=x, y=y, frameless=True, on_top=True, resizable=False, easy_drag=False,
                                       background_color="#0b0b0d")

    def kapat():
        servis_durdur()
        try: api._tepsi.stop()
        except Exception: pass
        for w in list(webview.windows): w.destroy()

    api._panel.events.closed += lambda: (servis_durdur(), api._tepsi and api._tepsi.stop())

    def basladi():
        api._tepsi = tepsi_simgesi(api, kapat)
        if not json_oku(DURUM).get("tamam") or "--kurulum" in sys.argv:
            api.kurulum_ac()

    webview.start(basladi, http_server=True, private_mode=False)


if __name__ == "__main__":
    main()
