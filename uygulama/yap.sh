#!/bin/zsh
# Paşam.app'i derler: ./yap.sh  (çıktı: ./Paşam.app; /Applications'a kopyalamak için: ./yap.sh kur)
set -e
cd "$(dirname "$0")"
APP="Paşam.app"
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -swift-version 5 -target arm64-apple-macos14.0 main.swift kurulum.swift gezgin.swift gezgin2.swift gezgin3.swift gezgin4.swift gezgin5.swift dokunma.swift medya.swift tema.swift -o "$APP/Contents/MacOS/Pasam"
cp Info.plist "$APP/Contents/"
[[ -f Pasam.icns ]] && cp Pasam.icns "$APP/Contents/Resources/"
# kafaya dokunma tepki sesleri (servis/dokunma_sesleri.py üretir): pakete gömülü, anında yerelden çalar
[[ -f dokunma/liste.json ]] && cp -R dokunma "$APP/Contents/Resources/"
# Sabit sertifikayla imzala: geçici (-) imza her derlemede değişiyor, macOS da Ekran Kaydı / Erişilebilirlik
# iznini düşürüyordu. Sertifika yoksa geçici imzaya döner.
KIMLIK="${PASAM_KIMLIK:-}"   # pasam.config: MAC_IMZA_KIMLIGI (boşsa geçici imza)
[[ -n "$KIMLIK" ]] && codesign --force --deep -s "$KIMLIK" "$APP" 2>/dev/null || { echo "geçici (ad-hoc) imza kullanılıyor"; codesign --force --deep -s - "$APP"; }
if [[ "$1" == "kur" ]]; then rm -rf "/Applications/$APP"; cp -R "$APP" /Applications/; echo "kuruldu: /Applications/$APP"; fi
