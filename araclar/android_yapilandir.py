#!/usr/bin/env python3
"""Android uygulamasını pasam.config'e göre ayarlar (mobil/app.json). Ayrıntı: belgeler/android.md
Kullanım:  python3 araclar/android_yapilandir.py [pasam.config]   (--kuru: yalnız ne değişeceğini göster)

  - paket adı: ANDROID_PAKET (boşsa IOS_BUNDLE_ID) → expo.android.package ve URL şeması (karekodla bağlanma)
  - Firebase: mobil/google-services.json varsa expo.android.googleServicesFile (bildirimler için; dosya repoya girmez)
Sonra:  cd mobil && npx expo prebuild --platform android && cd android && ./gradlew assembleRelease"""
import json, re, shlex, sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
MOBIL = REPO / "mobil"
KURU = "--kuru" in sys.argv
arg = [a for a in sys.argv[1:] if not a.startswith("--")]
CONFIG = Path(arg[0]) if arg else REPO / "pasam.config"
if not CONFIG.exists(): CONFIG = REPO / "pasam.config.ornek"

c = {}
for s in CONFIG.read_text(encoding="utf-8").splitlines():
    s = s.strip()
    if s and not s.startswith("#") and "=" in s:
        k, v = s.split("=", 1)
        try: c[k.strip()] = shlex.split(v, comments=True)[0] if v.strip() else ""
        except (ValueError, IndexError): c[k.strip()] = ""

paket = (c.get("ANDROID_PAKET") or c.get("IOS_BUNDLE_ID") or "com.ornek.pasam").strip()
if not re.fullmatch(r"[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z][a-zA-Z0-9_]*)+", paket):
    sys.exit(f"Android paket adı geçersiz: {paket!r} (ör. com.adin.pasam; tire kullanılamaz)")

yol = MOBIL / "app.json"
aj = json.loads(yol.read_text(encoding="utf-8"))
e = aj["expo"]
eski = json.dumps(aj, ensure_ascii=False)
e.setdefault("android", {})["package"] = paket
e["scheme"] = e.get("scheme") or e.get("ios", {}).get("bundleIdentifier") or paket
gs = MOBIL / "google-services.json"
if gs.exists(): e["android"]["googleServicesFile"] = "./google-services.json"
else: e["android"].pop("googleServicesFile", None)
yeni = json.dumps(aj, ensure_ascii=False, indent=2) + "\n"
degisti = json.dumps(aj, ensure_ascii=False) != eski
if degisti and not KURU: yol.write_text(yeni, encoding="utf-8")
print(("[kuru] " if KURU else "") + ("app.json güncellendi" if degisti else "değişiklik yok"))
print(f"paket: {paket};  URL şeması: {e['scheme']};  Firebase (bildirim): {'var' if gs.exists() else 'YOK (mobil/google-services.json koyarsan açılır)'}")
