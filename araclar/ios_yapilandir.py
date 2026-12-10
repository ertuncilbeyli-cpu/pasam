#!/usr/bin/env python3
"""iPhone uygulamasını pasam.config'teki KENDİ Apple kimliklerine göre ayarlar.
Kullanım:  python3 araclar/ios_yapilandir.py [pasam.config]   (--kuru: yalnız ne değişeceğini göster)

Değiştirdiği yerler (mobil/ altında): app.json, ios/Pasam/Info.plist, ios/Pasam.xcodeproj/project.pbxproj,
ios/Pasam/*.entitlements, uygulama içi URL şeması (dinle/bağlan bağlantıları) ve kilit ekranı kontrolünün kimliği.
Tekrar tekrar çalıştırılabilir: o anki paket kimliğini app.json'dan okur ve yenisiyle değiştirir.
Bu dosyalar git'te "değişmiş" görünür; kendi kimliklerini repoya geri gönderme (PR açarken dikkat)."""
import json, re, shlex, sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
MOBIL = REPO / "mobil"
KURU = "--kuru" in sys.argv
arg = [a for a in sys.argv[1:] if not a.startswith("--")]
CONFIG = Path(arg[0]) if arg else REPO / "pasam.config"


def config_oku(yol: Path) -> dict:
    d = {}
    for satir in yol.read_text().splitlines():
        s = satir.strip()
        if not s or s.startswith("#") or "=" not in s: continue
        k, v = s.split("=", 1)
        try: v = shlex.split(v, comments=True)[0] if v.strip() else ""
        except (ValueError, IndexError): v = ""
        d[k.strip()] = v
    return d


c = config_oku(CONFIG)
yeni_id = c.get("IOS_BUNDLE_ID", "").strip()
takim = c.get("IOS_TAKIM_KIMLIGI", "").strip()
ad = c.get("IOS_UYGULAMA_ADI", "").strip() or "Paşam"
carplay = c.get("CARPLAY_ACIK", "hayir").strip().lower() == "evet"
if not re.fullmatch(r"[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+", yeni_id):
    sys.exit(f"IOS_BUNDLE_ID geçersiz: {yeni_id!r} (ör. com.adin.pasam)")
if takim and not re.fullmatch(r"[A-Z0-9]{10}", takim):
    sys.exit("IOS_TAKIM_KIMLIGI 10 karakterli olmalı (developer.apple.com > Membership).")

app_json = MOBIL / "app.json"
aj = json.loads(app_json.read_text())
eski_id = aj["expo"]["ios"]["bundleIdentifier"]

degisen = []


def yaz(yol: Path, yeni: str):
    if yol.read_text() != yeni:
        degisen.append(str(yol.relative_to(REPO)))
        if not KURU: yol.write_text(yeni)


# 1) Paket kimliği her yerde (uzantı kimliği ve URL şeması dahil: eski_id ile başlayan her şey)
hedefler = [app_json, MOBIL / "App.tsx", MOBIL / "ios/Pasam/Info.plist", MOBIL / "ios/Pasam.xcodeproj/project.pbxproj"]
hedefler += sorted((MOBIL / "ios/Pasam").glob("*.swift")) + sorted((MOBIL / "ios/PasamKontrol").glob("*.swift"))
for y in hedefler:
    if y.exists():
        yaz(y, y.read_text().replace(eski_id, yeni_id))

# 2) app.json: takım, ad
aj = json.loads(app_json.read_text()) if not KURU else aj
aj["expo"]["name"] = ad
aj["expo"]["ios"]["bundleIdentifier"] = yeni_id
aj["expo"]["scheme"] = yeni_id
if takim: aj["expo"]["ios"]["appleTeamId"] = takim
else: aj["expo"]["ios"].pop("appleTeamId", None)
if "android" in aj["expo"]: aj["expo"]["android"]["package"] = yeni_id
yaz(app_json, json.dumps(aj, ensure_ascii=False, indent=2) + "\n")

# 3) Xcode projesi: takım kimliği
pbx = MOBIL / "ios/Pasam.xcodeproj/project.pbxproj"
t = pbx.read_text() if not KURU else pbx.read_text().replace(eski_id, yeni_id)
t = re.sub(r"DEVELOPMENT_TEAM = [^;]*;", f'DEVELOPMENT_TEAM = "{takim}";' if takim else 'DEVELOPMENT_TEAM = "";', t)
yaz(pbx, t)

# 4) Görünen ad
ip = MOBIL / "ios/Pasam/Info.plist"
t = ip.read_text()
t = re.sub(r"(<key>CFBundleDisplayName</key>\s*<string>)[^<]*(</string>)", rf"\g<1>{ad}\g<2>", t)
yaz(ip, t)

# 5) CarPlay yetkisi: yalnız Apple onay verdiyse (yoksa imzalama başarısız olur)
CP = "    <key>com.apple.developer.carplay-voice-based-conversation</key>\n    <true/>\n"
for ent in sorted((MOBIL / "ios/Pasam").glob("*.entitlements")):
    t = ent.read_text()
    var = "carplay-voice-based-conversation" in t
    if var and not carplay:
        t = re.sub(r"\s*<key>com\.apple\.developer\.carplay-voice-based-conversation</key>\s*<true/>", "", t)
    elif carplay and not var:
        t = t.replace("</dict>", CP + "</dict>", 1)
    yaz(ent, t)

print(("[kuru] değişecek: " if KURU else "güncellendi: ") + (", ".join(degisen) or "değişiklik yok"))
print(f"paket kimliği: {eski_id} → {yeni_id};  takım: {takim or '(boş: yalnız simülatör)'};  CarPlay: {'açık' if carplay else 'kapalı'}")
