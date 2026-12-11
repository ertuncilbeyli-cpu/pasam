#!/usr/bin/env python3
"""TestFlight işleme izleyicisi: yüklenen build'i App Store Connect API ile yoklar; Apple işleyip indirilebilir
yapınca (VALID) ya da INVALID/FAILED/zaman aşımında kullanıcıya haber verir (Not defteri + APNs push, araba.py ile aynı yol).
kullanım: tf_izle.py <build> [--bildirme]   (derleme.py temizle --build N bunu arka planda başlatır)
Anahtar ~/.ios-testflight/config.env içindeki ASC_* değerlerinden okunur; hiçbir değer yazdırılmaz."""
import base64, json, os, subprocess, sys, time
from pathlib import Path

S = Path(__file__).resolve().parent
sys.path.insert(0, str(S))
DURUM = S / "tf-izle.json"
def _bundle():
    try: return json.loads((S.parent / "mobil" / "app.json").read_text())["expo"]["ios"]["bundleIdentifier"]
    except Exception: return os.environ.get("PASAM_BUNDLE", "")
BUNDLE = _bundle()
ARALIK, ZAMAN_ASIMI = 180, 60 * 60


def _b64(b): return base64.urlsafe_b64encode(b).rstrip(b"=").decode()


def _der_to_raw(der):
    i = 2 if der[1] < 0x80 else 2 + (der[1] & 0x7F); out = b""
    for _ in range(2):
        n = der[i + 1]; v = der[i + 2:i + 2 + n]; i += 2 + n
        out += v.lstrip(b"\x00").rjust(32, b"\x00")
    return out


def ortam():
    e = {}
    for s in (Path.home() / ".ios-testflight" / "config.env").read_text().splitlines():
        if "=" in s and not s.strip().startswith("#"):
            k, v = s.split("=", 1); e[k.strip()] = v.strip().strip('"\'')
    return e


def jeton(e):
    bas = _b64(json.dumps({"alg": "ES256", "kid": e["ASC_KEY_ID"], "typ": "JWT"}).encode())
    now = int(time.time())
    yuk = _b64(json.dumps({"iss": e["ASC_ISSUER_ID"], "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"}).encode())
    r = subprocess.run(["openssl", "dgst", "-sha256", "-sign", os.path.expanduser(os.path.expandvars(e["ASC_KEY_P8"]))],
                       input=f"{bas}.{yuk}".encode(), capture_output=True, check=True)
    return f"{bas}.{yuk}.{_b64(_der_to_raw(r.stdout))}"


def api(e, yol):
    r = subprocess.run(["curl", "-s", "-g", "--max-time", "30", "-H", f"Authorization: Bearer {jeton(e)}",
                        "https://api.appstoreconnect.apple.com" + yol], capture_output=True, text=True)
    return json.loads(r.stdout)


def build_durumu(e, build):
    app = api(e, f"/v1/apps?filter[bundleId]={BUNDLE}")["data"][0]["id"]
    j = api(e, f"/v1/builds?filter[app]={app}&filter[version]={build}&include=buildBetaDetail&limit=5")
    if not j.get("data"): return None, None
    ps = j["data"][0]["attributes"].get("processingState")
    bd = next((x for x in j.get("included", []) if x["type"] == "buildBetaDetails"), None)
    if not bd:  # include bazen boş dönüyor; doğrudan sor
        bd = api(e, f"/v1/builds/{j['data'][0]['id']}/buildBetaDetail").get("data")
    return ps, (bd or {}).get("attributes", {}).get("internalBuildState")


def bildir(metin):
    # not defterine yazılmaz; yalnız telefona bildirim
    try:
        import apns
        for t in json.loads((S / "gizli" / "push.json").read_text()):
            apns.gonder(t, "Paşam · TestFlight", metin[:880], None)
    except Exception as ex: print("HATA push:", type(ex).__name__, file=sys.stderr)


def kayit(build, **kw):
    try: d = json.loads(DURUM.read_text())
    except Exception: d = {}
    d.setdefault(str(build), {}).update(kw)
    DURUM.write_text(json.dumps(d, ensure_ascii=False, indent=1))


def izle(build, sessiz=False):
    e = ortam(); bas = time.time(); son = None; valid_t = None
    kayit(build, basla=int(bas), durum="izleniyor")
    while True:
        try: ps, bs = build_durumu(e, build)
        except Exception as ex: ps, bs = "API-HATA", type(ex).__name__
        if (ps, bs) != son: print(time.strftime("%H:%M:%S"), build, ps, bs, flush=True); son = (ps, bs)
        metin = None
        if ps == "VALID":
            valid_t = valid_t or time.time()
            # iç test için hazır olunca (ya da VALID'den 10 dk sonra yine de) haber ver
            if bs in ("READY_FOR_BETA_TESTING", "IN_BETA_TESTING") or time.time() - valid_t > 600:
                metin = f"Build {build} TestFlight'ta indirilebilir."; kayit(build, durum="hazir")
        elif ps in ("INVALID", "FAILED"):
            metin = f"Build {build} Apple tarafında işlenemedi ({ps}). TestFlight'a inmeyecek."; kayit(build, durum="hata")
        elif time.time() - bas > ZAMAN_ASIMI:
            metin = f"Build {build} bir saattir hâlâ işleniyor ya da görünmüyor; TestFlight'ı kontrol etmek gerek."; kayit(build, durum="zaman-asimi")
        if metin:
            print(metin, flush=True)
            if not sessiz: bildir(metin)
            return
        time.sleep(ARALIK)


def arka_planda(build):
    """Ayrı oturumda (ajan bitse de yaşar) izleyiciyi başlatır; aynı build için çalışan varsa başlatmaz."""
    try:
        if subprocess.run(["pgrep", "-f", f"tf_izle.py {build}( |$)"], capture_output=True).stdout.strip(): return False
    except Exception: pass
    log = open(S / "rutin" / "tf-izle.log", "a")
    subprocess.Popen([sys.executable, str(S / "tf_izle.py"), str(build)], stdout=log, stderr=log,
                     stdin=subprocess.DEVNULL, start_new_session=True)
    return True


if __name__ == "__main__":
    a = sys.argv[1:]
    if not a: print(__doc__); sys.exit(1)
    izle(a[0], "--bildirme" in a)
