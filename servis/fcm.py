"""Android bildirimleri: doğrudan Firebase Cloud Messaging (HTTP v1). Expo push proxy'si yok.
Gerekenler (bkz. belgeler/android.md):
  - Firebase projesinin HİZMET HESABI anahtarı (JSON) → <Paşam>/servis/gizli/firebase-hizmet-hesabi.json
    (ya da pasam.config: FCM_HIZMET_HESABI=<yol>). Bu dosya gizlidir: repoya, sohbete, hiçbir yere koyma.
  - Android uygulaması google-services.json ile derlenmiş olmalı (mobil/google-services.json, repoya girmez).
Telefon token'ı servise "fcm:<token>" olarak gelir; apns.gonder bu önekli token'ları buraya yönlendirir.
gonder(token, baslik, govde, veri) → "ok" | "dead" (token geçersiz: silinmeli) | "hata"."""
import base64, json, time, urllib.error, urllib.parse, urllib.request
from pathlib import Path

import yapilandirma

GIZLI = Path(__file__).resolve().parent / "gizli"
HESAP = Path(yapilandirma.al("FCM_HIZMET_HESABI", str(GIZLI / "firebase-hizmet-hesabi.json")))
_erisim = {"t": 0.0, "v": ""}


def hazir() -> bool:
    return HESAP.is_file()


def _b64(b: bytes) -> str:
    return base64.urlsafe_b64encode(b).rstrip(b"=").decode()


def _erisim_jetonu(h: dict) -> str:
    """Hizmet hesabıyla imzalı JWT → OAuth erişim jetonu (55 dk önbellek)."""
    if time.time() - _erisim["t"] < 55 * 60 and _erisim["v"]:
        return _erisim["v"]
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import padding
    simdi = int(time.time())
    bas = _b64(json.dumps({"alg": "RS256", "typ": "JWT"}).encode())
    yuk = _b64(json.dumps({"iss": h["client_email"], "scope": "https://www.googleapis.com/auth/firebase.messaging",
                           "aud": h.get("token_uri", "https://oauth2.googleapis.com/token"),
                           "iat": simdi, "exp": simdi + 3600}).encode())
    anahtar = serialization.load_pem_private_key(h["private_key"].encode(), password=None)
    imza = anahtar.sign(f"{bas}.{yuk}".encode(), padding.PKCS1v15(), hashes.SHA256())
    govde = urllib.parse.urlencode({"grant_type": "urn:ietf:params:oauth:grant-type:jwt-bearer",
                                    "assertion": f"{bas}.{yuk}.{_b64(imza)}"}).encode()
    with urllib.request.urlopen(urllib.request.Request(h.get("token_uri", "https://oauth2.googleapis.com/token"),
                                                       data=govde), timeout=15) as r:
        _erisim.update(t=time.time(), v=json.loads(r.read())["access_token"])
    return _erisim["v"]


def gonder(token, baslik, govde, veri=None):
    if not hazir():
        return "hata"   # Firebase hizmet hesabı yok: Android bildirimi kapalı
    try:
        h = json.loads(HESAP.read_text())
        mesaj = {"message": {
            "token": token,
            "notification": {"title": baslik, "body": govde[:900]},
            "data": {k: v if isinstance(v, str) else json.dumps(v, ensure_ascii=False) for k, v in (veri or {}).items()},
            "android": {"priority": "high", "notification": {"sound": "default"}},
        }}
        istek = urllib.request.Request(
            f"https://fcm.googleapis.com/v1/projects/{h['project_id']}/messages:send",
            data=json.dumps(mesaj, ensure_ascii=False).encode(),
            headers={"Authorization": f"Bearer {_erisim_jetonu(h)}", "Content-Type": "application/json; charset=utf-8"})
        with urllib.request.urlopen(istek, timeout=15):
            return "ok"
    except urllib.error.HTTPError as e:
        try: durum = json.loads(e.read()).get("error", {}).get("status", "")
        except Exception: durum = ""
        if e.code == 404 or durum in ("NOT_FOUND", "UNREGISTERED"):
            return "dead"
        return "hata"
    except Exception:
        return "hata"

