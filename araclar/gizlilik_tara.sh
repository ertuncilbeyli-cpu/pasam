#!/bin/zsh
# Repoyu (çalışma ağacı + git geçmişi) gizli bilgi ve kişisel veri için tarar. Push'tan önce çalıştır.
#   araclar/gizlilik_tara.sh [ek-kelimeler-dosyası]
# Ek kelimeler dosyası: satır başına bir kelime/kalıp (adın, e-postan, takım kimliğin, şirket adların…).
# Bu dosyayı REPOYA KOYMA (ör. ~/.pasam-gizli-kelimeler).
set -u
cd "${0:A:h}/.."
EK="${1:-$HOME/.pasam-gizli-kelimeler}"
BULGU=0

kontrol() {  # kontrol "açıklama" "regex" [-w: tam kelime]
  local cikti w="${3:-}"
  cikti=$(git grep -n -I -i -E $w -e "$2" -- . ':!araclar/gizlilik_tara.sh' 2>/dev/null | head -20)
  if [[ -n "$cikti" ]]; then print -r -- "✗ $1:"; print -r -- "$cikti" | sed 's/^/    /'; BULGU=1; fi
  # geçmiş
  local gecmis
  gecmis=$(git log --all -p --no-color --format= 2>/dev/null | grep -i -E $w -e "$2" | grep -v 'gizlilik_tara.sh' | head -5)
  if [[ -n "$gecmis" ]]; then print -r -- "✗ $1 (git geçmişinde):"; print -r -- "$gecmis" | sed 's/^/    /'; BULGU=1; fi
}

kontrol "Ev klasörü yolu" '/User''s/[A-Za-z0-9._-]+'
kontrol "Anthropic/OpenAI anahtarı" 'sk-(ant-)?[A-Za-z0-9_-]{20,}'
kontrol "Google API anahtarı" 'AIza[0-9A-Za-z_-]{30,}'
kontrol "Özel anahtar" '-----BEGIN [A-Z ]*PRIVATE KEY-----'
kontrol "JWT" 'eyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}'
kontrol "GitHub/Slack jetonu" '(^|[^A-Za-z0-9+/])(gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,}|xox[bpar]-[A-Za-z0-9-]{10,})'
kontrol "AWS anahtarı" 'AKIA[0-9A-Z]{16}'
kontrol "Tailscale adı" '[a-z0-9-]+\.[a-z0-9-]+\.ts\.net'
kontrol "Tailscale IP" '\b100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.[0-9]{1,3}\.[0-9]{1,3}\b'
kontrol "E-posta" '[A-Za-z0-9._%+-]+@(gmail|hotmail|outlook|icloud|yahoo|yandex)\.[a-z.]+'
kontrol "Telefon numarası" '(\+90|0)[ ]?5[0-9]{2}[ ]?[0-9]{3}[ ]?[0-9]{2}[ ]?[0-9]{2}'
kontrol "Takım kimliği (sabit)" 'DEVELOPMENT_TEAM = [A-Z0-9]{10};|appleTeamId"?: *"[A-Z0-9]{10}"'
if [[ -f "$EK" ]]; then
  while IFS= read -r k; do
    [[ -z "$k" || "$k" == \#* ]] && continue
    kontrol "Kişisel kelime (ek listeden)" "$k" -w
  done < "$EK"
fi

# Repoda olmaması gereken dosya türleri
yasak=$(git ls-files | grep -E -i '\.(p8|p12|pem|key|mobileprovision|env|jsonl|sqlite|wav|mp3|m4a|mp4|mov)$|(^|/)\.env|(^|/)pasam\.config$|GoogleService-Info|google-services' | grep -v -E '^mobil/ios/Pasam/arac-(dinliyorum|ilgileniyorum)\.m4a$' )
if [[ -n "$yasak" ]]; then print -r -- "✗ Repoda olmaması gereken dosyalar:"; print -r -- "$yasak" | sed 's/^/    /'; BULGU=1; fi

if command -v gitleaks >/dev/null; then
  gitleaks git --no-banner --redact --config .gitleaks.toml . >/dev/null 2>&1 && print -r -- "✓ gitleaks: temiz" || { print -r -- "✗ gitleaks bulgu verdi: gitleaks git --redact -v ."; BULGU=1; }
fi
if command -v trufflehog >/dev/null; then
  n=$(trufflehog git "file://$PWD" --no-update --json 2>/dev/null | grep -c '"DetectorName"')
  [[ "$n" == 0 ]] && print -r -- "✓ trufflehog: temiz" || { print -r -- "✗ trufflehog $n bulgu"; BULGU=1; }
fi

(( BULGU )) && { print -r -- "GİZLİLİK TARAMASI: BULGU VAR — push etme."; exit 1; }
print -r -- "✓ Gizlilik taraması temiz."
