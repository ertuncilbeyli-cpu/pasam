"""Doğrudan APNs (Apple) bildirimi — ek kütüphane yok: imza openssl, gönderim HTTP/2'li curl.
Ortam tuzağı: Xcode'dan kurulan sürüm sandbox, TestFlight production → önce production, BadDeviceToken ise sandbox.
gonder(token, baslik, govde, veri) → "ok" | "dead" (token geçersiz: silinmeli) | "hata"."""
import base64, json, subprocess, time
from pathlib import Path

GIZLI = Path(__file__).resolve().parent / "gizli"
import yapilandirma
KEY_ID = yapilandirma.APNS_KIMLIK        # pasam.config: APNS_ANAHTAR_KIMLIGI
TEAM_ID = yapilandirma.TAKIM            # pasam.config: IOS_TAKIM_KIMLIGI
KONU = yapilandirma.BUNDLE_ID           # pasam.config: IOS_BUNDLE_ID
HAZIR = bool(KEY_ID and TEAM_ID and (GIZLI / f"AuthKey_{KEY_ID}.p8").exists())
_jwt = {"t": 0, "v": ""}


def _b64(b): return base64.urlsafe_b64encode(b).rstrip(b"=").decode()


def _der_to_raw(der: bytes) -> bytes:
    # ECDSA DER (SEQUENCE{INTEGER r, INTEGER s}) → 64 bayt r||s (ES256 JWT biçimi)
    i = 2 if der[1] < 0x80 else 2 + (der[1] & 0x7F)
    out = b""
    for _ in range(2):
        assert der[i] == 0x02
        n = der[i + 1]; v = der[i + 2:i + 2 + n]; i += 2 + n
        out += v.lstrip(b"\x00").rjust(32, b"\x00")
    return out


def jeton():
    if time.time() - _jwt["t"] < 50 * 60: return _jwt["v"]
    bas = _b64(json.dumps({"alg": "ES256", "kid": KEY_ID}).encode())
    yuk = _b64(json.dumps({"iss": TEAM_ID, "iat": int(time.time())}).encode())
    veri = f"{bas}.{yuk}".encode()
    r = subprocess.run(["openssl", "dgst", "-sha256", "-sign", str(GIZLI / f"AuthKey_{KEY_ID}.p8")],
                       input=veri, capture_output=True, check=True)
    _jwt.update(t=time.time(), v=f"{bas}.{yuk}.{_b64(_der_to_raw(r.stdout))}")
    return _jwt["v"]


def _post(sunucu, token, govde):
    r = subprocess.run(["curl", "-s", "--http2", "-o", "-", "-w", "\n%{http_code}", "--max-time", "15",
                        "-H", f"authorization: bearer {jeton()}", "-H", f"apns-topic: {KONU}",
                        "-H", "apns-push-type: alert", "-H", "apns-priority: 10",
                        "--data-binary", "@-", f"https://{sunucu}/3/device/{token}"],
                       input=govde.encode(), capture_output=True, text=False)
    cikti = r.stdout.decode(errors="replace").rsplit("\n", 1)
    kod = int(cikti[-1]) if cikti[-1].strip().isdigit() else 0
    neden = ""
    try: neden = json.loads(cikti[0]).get("reason", "") if cikti[0].strip() else ""
    except Exception: pass
    return kod, neden


def gonder(token, baslik, govde, veri=None):
    if token.startswith("fcm:"):   # Android telefon (Firebase Cloud Messaging)
        import fcm
        return fcm.gonder(token[4:], baslik, govde, veri)
    if not HAZIR: return "hata"   # APNs anahtarı yapılandırılmamış: bildirim kapalı
    yuk = json.dumps({"aps": {"alert": {"title": baslik, "body": govde[:900]}, "sound": "default"}, **(veri or {})},
                     ensure_ascii=False)
    try:
        kod, neden = _post("api.push.apple.com", token, yuk)
        if kod == 200: return "ok"
        if neden in ("BadDeviceToken", "DeviceTokenNotForTopic") or kod == 410:
            kod2, neden2 = _post("api.sandbox.push.apple.com", token, yuk)
            if kod2 == 200: return "ok"
            if neden2 in ("BadDeviceToken", "DeviceTokenNotForTopic", "Unregistered") or kod2 == 410: return "dead"
            print(f"APNs sandbox: {kod2} {neden2}", flush=True); return "hata"
        if neden == "Unregistered": return "dead"
        print(f"APNs: {kod} {neden}", flush=True); return "hata"
    except Exception as e:
        print(f"APNs hata: {e}", flush=True); return "hata"


if __name__ == "__main__":
    # kimlik sınaması: sahte token → BadDeviceToken = anahtar/takım/konu doğru
    print(_post("api.push.apple.com", "ab" * 32, json.dumps({"aps": {"alert": "deneme"}})))
    print(_post("api.sandbox.push.apple.com", "ab" * 32, json.dumps({"aps": {"alert": "deneme"}})))
