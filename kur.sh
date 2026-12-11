#!/bin/zsh
# Paşam kurulum betiği — repo klonlandıktan sonra:  ./kur.sh
#
# Seçenekler:
#   --kuru-calistir   hiçbir şeyi değiştirmeden, hangi adımda ne yapılacağını sırayla gösterir
#   --sessiz          sesli bilgilendirme yapma (yalnız yazı)
#   --adim <ad>       yalnız tek bir adımı çalıştır (ör. --adim ses, --adim uygulama)
#   --ios             iPhone uygulamasını da hazırla (Xcode + Apple Developer hesabı gerekir)
#   --evet            soruları varsayılan cevapla geç (otomatik kurulum)
#
# Adımlar: denetim → xcode_araclari → homebrew → paketler → claude → claude_giris → python → ses → servis
#          → ses_varliklari → harita → uygulama → baslangic → tailscale → ac → (ios)
set -u
setopt pipefail 2>/dev/null

REPO="${0:A:h}"
KURU=0; SESSIZ=0; TEK_ADIM=""; IOS=0; EVET=0
while (( $# )); do
  case "$1" in
    --kuru-calistir|--kuru) KURU=1 ;;
    --sessiz) SESSIZ=1 ;;
    --adim) shift; TEK_ADIM="${1:-}" ;;
    --ios) IOS=1 ;;
    --evet|-y) EVET=1 ;;
    -h|--yardim|--help) sed -n '2,13p' "$0"; exit 0 ;;
    *) echo "Bilinmeyen seçenek: $1"; exit 2 ;;
  esac
  shift
done

# ------------------------------------------------------------------ yapılandırma
if [[ ! -f "$REPO/pasam.config" ]]; then
  if (( KURU )); then
    echo "[kuru] pasam.config yok: pasam.config.ornek'ten kopyalanacak"
  else
    cp "$REPO/pasam.config.ornek" "$REPO/pasam.config"
    echo "pasam.config oluşturuldu (pasam.config.ornek'ten). İstersen düzenleyip betiği yeniden çalıştır."
  fi
fi
CONFIG="$REPO/pasam.config"; [[ -f "$CONFIG" ]] || CONFIG="$REPO/pasam.config.ornek"
source "$CONFIG"
: ${PASAM_EV:="$HOME/Library/Application Support/Pasam"}
: ${PROJELER_KLASORU:="$HOME/Projects"}
: ${CLAUDE_GIRIS:=abonelik}
: ${PASAM_MODEL:=}; : ${PASAM_EFOR:=}   # boşsa kurulum penceresinde sorulur (varsayılan sonnet / low)
: ${ISLEM_YETKISI:=evet}; : ${BASLANGICTA_AC:=evet}; : ${MAC_IMZA_KIMLIGI:=}
: ${PASAM_SES:=varsayilan-erkek}; : ${TELEFONDAN_GELEN_KLASOR:=}
: ${IOS_BUNDLE_ID:=com.ornek.pasam}; : ${APNS_ANAHTAR_KIMLIGI:=}; : ${APNS_ANAHTAR_DOSYASI:=}
VENV="$PASAM_EV/.venv"
PY="$VENV/bin/python"
HF_HOME="$PASAM_EV/modeller/hf"; export HF_HOME HF_HUB_DISABLE_XET=1
export PATH="/opt/homebrew/bin:/usr/local/bin:$HOME/.local/bin:$PATH"

# Ses motoru modelleri (resmi kaynaklar, sabit sürüm)
TTS_DEPO="kaanhgunay/pocket-tts-tr"          # CC-BY-4.0 — Türkçe Pocket TTS (Kyutai Pocket TTS tabanlı)
STT_DEPO="mlx-community/whisper-large-v3-turbo"   # MIT — OpenAI Whisper large-v3-turbo (MLX)
SES_DEPO="erkamk/yazgi-tts-1"                # Apache-2.0 — yazgı-tts-1 örnek sesi (sentetik ses)
SES_DOSYA="samples/male-01-dates.wav"

# ------------------------------------------------------------------ yardımcılar
R=$'\e[0m'; K=$'\e[1m'; Y=$'\e[32m'; S=$'\e[33m'; KR=$'\e[31m'
ADIM_NO=0
baslik() { ADIM_NO=$((ADIM_NO+1)); print -r -- ""; print -r -- "${K}── ${ADIM_NO}. $1${R}"; }
bilgi()  { print -r -- "   $1"; }
tamam()  { print -r -- "   ${Y}✓${R} $1"; }
uyari()  { print -r -- "   ${S}!${R} $1"; }
hata()   { print -r -- "   ${KR}✗ $1${R}"; }

servis_ayakta() { nc -z 127.0.0.1 47800 >/dev/null 2>&1; }

# Sesli bilgilendirme: Paşam'ın servisi ayaktaysa kendi sesiyle, değilse macOS 'say' (Türkçe ses varsa onunla)
soyle() {
  (( SESSIZ || KURU )) && return 0
  if servis_ayakta && [[ -x "$PY" ]]; then
    "$PY" "$REPO/araclar/soyle.py" "$1" >/dev/null 2>&1 && return 0
  fi
  local ses=""
  say -v '?' 2>/dev/null | grep -q '^Yelda ' && ses="Yelda"
  if [[ -n "$ses" ]]; then say -v "$ses" "$1" &! else say "$1" &! fi
}

# Değişiklik yapan komutlar bundan geçer: kuru çalıştırmada yalnız gösterilir
yap() {
  if (( KURU )); then print -r -- "   [kuru] $*"; return 0; fi
  "$@"
}

sor() {  # sor "Soru" varsayılan(e/h) → 0 evet
  local v="${2:-e}" c
  if (( EVET || KURU )); then [[ "$v" == e ]]; return; fi
  read "c?   $1 [$( [[ $v == e ]] && echo 'E/h' || echo 'e/H')] "
  c="${c:-$v}"; [[ "$c" == [eEyY]* ]]
}

bekle_enter() { (( EVET || KURU )) && return 0; read "?   Hazır olunca Enter'a bas… "; }

adim_calissin_mi() { [[ -z "$TEK_ADIM" || "$TEK_ADIM" == "$1" ]]; }

# ------------------------------------------------------------------ adımlar
adim_denetim() {
  baslik "Ön denetim"
  soyle "Merhaba, ben Paşam. Kuruluma başlıyorum. Her adımda ne yaptığımı söyleyeceğim."
  [[ "$(uname -s)" == Darwin ]] || { hata "Paşam yalnız macOS'ta çalışır."; exit 1; }
  local surum; surum="$(sw_vers -productVersion)"
  [[ "${surum%%.*}" -ge 14 ]] && tamam "macOS $surum" || { hata "macOS 14 (Sonoma) ya da üstü gerekli (sende $surum)."; exit 1; }
  if [[ "$(uname -m)" == arm64 ]]; then tamam "Apple Silicon (M serisi) işlemci"
  else hata "Ses tanıma (MLX Whisper) Apple Silicon ister; Intel Mac desteklenmiyor."; exit 1; fi
  local bos; bos=$(df -g "$HOME" | awk 'NR==2{print $4}')
  (( bos >= 8 )) && tamam "Boş disk: ${bos} GB" || uyari "Boş disk az (${bos} GB). Modeller için ~4 GB gerekir."
  bilgi "Kurulum yeri: $PASAM_EV"
  (( KURU )) && uyari "KURU ÇALIŞTIRMA: hiçbir şey değiştirilmeyecek, yalnız adımlar gösterilecek."
}

adim_xcode_araclari() {
  baslik "Xcode komut satırı araçları"
  if xcode-select -p >/dev/null 2>&1; then tamam "kurulu"; return; fi
  soyle "Apple'ın geliştirici araçlarını kuruyorum. Açılan pencerede Yükle'ye bas."
  yap xcode-select --install
  (( KURU )) && return
  bilgi "Pencerede kurulum bitene kadar bekliyorum…"
  until xcode-select -p >/dev/null 2>&1; do sleep 10; done
  tamam "kuruldu"
}

adim_homebrew() {
  baslik "Homebrew"
  if command -v brew >/dev/null; then tamam "kurulu ($(brew --version | head -1))"; return; fi
  soyle "Homebrew paket yöneticisini kuruyorum. Mac şifreni sorabilir, şifreyi sen gireceksin."
  bilgi "Resmi kurulum betiği: https://brew.sh"
  yap /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  (( KURU )) && return
  [[ -x /opt/homebrew/bin/brew ]] && eval "$(/opt/homebrew/bin/brew shellenv)"
  command -v brew >/dev/null && tamam "kuruldu" || { hata "Homebrew kurulamadı."; exit 1; }
}

adim_paketler() {
  baslik "Gerekli paketler (Python, uv, cliclick, ffmpeg, Node, OpenSSL)"
  soyle "Gerekli programları kuruyorum: Python, ses araçları ve fare kontrolü için cliclick."
  local eksik=()
  local -A komut=([python@3.12]=python3.12 [uv]=uv [cliclick]=cliclick [ffmpeg]=ffmpeg [node]=node [openssl@3]="")
  for p in python@3.12 uv cliclick ffmpeg node openssl@3; do
    if brew list --formula "$p" >/dev/null 2>&1; then tamam "$p"
    elif [[ -n "${komut[$p]}" ]] && command -v "${komut[$p]}" >/dev/null; then tamam "$p (sistemde var: $(command -v ${komut[$p]}))"
    else eksik+=("$p"); fi
  done
  (( ${#eksik} )) && yap brew install "${eksik[@]}"
  (( ${#eksik} )) && ! (( KURU )) && tamam "kuruldu: ${eksik[*]}"
  return 0
}

adim_claude() {
  baslik "Claude Code"
  if command -v claude >/dev/null; then tamam "kurulu ($(claude --version 2>/dev/null | head -1))"; return; fi
  soyle "Paşam'ın beyni Claude Code. Onu kuruyorum."
  yap brew install --cask claude-code
  (( KURU )) && return
  command -v claude >/dev/null && tamam "kuruldu" || { hata "Claude Code kurulamadı. https://claude.com/claude-code adresinden kurup betiği yeniden çalıştır."; exit 1; }
}

claude_calisiyor() {
  local ortam=()
  [[ -f "$PASAM_EV/servis/gizli/anthropic.env" ]] && ortam=(env $(grep -E '^ANTHROPIC_API_KEY=' "$PASAM_EV/servis/gizli/anthropic.env"))
  "${ortam[@]}" claude -p "Sadece 'tamam' yaz." --max-turns 1 >/dev/null 2>&1
}

adim_claude_giris() {
  baslik "Claude hesabı bağlama"
  yap mkdir -p "$PASAM_EV/servis/gizli"; yap chmod 700 "$PASAM_EV/servis/gizli"
  if [[ "$CLAUDE_GIRIS" == api_anahtari ]]; then
    if [[ -s "$PASAM_EV/servis/gizli/anthropic.env" ]]; then tamam "API anahtarı daha önce kaydedilmiş"; return; fi
    soyle "Anthropic API anahtarını yapıştır. Ekranda görünmeyecek, yalnız bu Mac'te saklanacak."
    (( KURU )) && { print -r -- "   [kuru] API anahtarı sorulacak → $PASAM_EV/servis/gizli/anthropic.env (izin 600)"; return; }
    local k; read -s "k?   API anahtarı (sk-ant-…): "; print
    [[ -n "$k" ]] || { hata "Anahtar girilmedi."; exit 1; }
    umask 077; print -r -- "ANTHROPIC_API_KEY=$k" > "$PASAM_EV/servis/gizli/anthropic.env"; unset k
    tamam "anahtar kaydedildi (değeri hiçbir yere yazılmadı)"
  else
    (( KURU )) && { print -r -- "   [kuru] 'claude' girişi denetlenecek; giriş yoksa kullanıcıdan 'claude' → /login istenecek"; return; }
    if claude_calisiyor; then tamam "Claude girişin hazır (kendi aboneliğin ve kotan kullanılacak)"; return; fi
    soyle "Şimdi Claude hesabınla giriş yapman gerekiyor. Yeni bir Terminal penceresinde claude yaz, sonra eğik çizgi login yaz ve tarayıcıda giriş yap. Bitince buraya dönüp Enter'a bas."
    bilgi "Yeni bir Terminal penceresinde:  claude   → içinde  /login  → tarayıcıda giriş → çık (/exit)"
    while true; do
      bekle_enter
      claude_calisiyor && { tamam "Claude girişi tamam"; break; }
      uyari "Henüz giriş görünmüyor. Bir daha dene (ya da Ctrl+C ile çık)."
    done
  fi
  claude_calisiyor && tamam "Claude cevap veriyor" || uyari "Claude şu an cevap vermedi; kotanı ya da girişini sonra kontrol et."
}

adim_python() {
  baslik "Python ortamı (Paşam'a özel)"
  soyle "Paşam'a özel Python ortamını hazırlıyorum."
  yap mkdir -p "$PASAM_EV"
  if [[ ! -x "$PY" ]]; then yap uv venv --python 3.12 "$VENV"; fi
  yap uv pip install --python "$PY" -r "$REPO/servis/gereksinimler.txt"
  (( KURU )) || tamam "ortam hazır: $VENV"
}

adim_ses() {
  baslik "Ses motoru (Türkçe konuşma + ses tanıma)"
  soyle "Ses motorunu indiriyorum. Bu birkaç dakika sürebilir, yaklaşık iki buçuk gigabayt."
  bilgi "Konuşma: $TTS_DEPO (CC-BY-4.0)   Tanıma: $STT_DEPO (MIT)"
  yap mkdir -p "$HF_HOME" "$PASAM_EV/servis/sesler"
  if (( KURU )); then
    print -r -- "   [kuru] Hugging Face'ten indirilecek: $TTS_DEPO, $STT_DEPO"
    print -r -- "   [kuru] varsayılan ses: $SES_DEPO/$SES_DOSYA → sesler/varsayilan-erkek.wav"
    return
  fi
  "$PY" - "$TTS_DEPO" "$STT_DEPO" "$SES_DEPO" "$SES_DOSYA" "$PASAM_EV/servis/sesler/varsayilan-erkek.wav" <<'PYEOF' || { hata "Modeller indirilemedi (internet?)."; exit 1; }
import sys, shutil
from huggingface_hub import hf_hub_download, snapshot_download
tts, stt, ses_depo, ses_dosya, hedef = sys.argv[1:]
for f in ("model.safetensors", "tokenizer.model"):
    hf_hub_download(tts, f)
snapshot_download(stt)
shutil.copy(hf_hub_download(ses_depo, ses_dosya), hedef)
print("ok")
PYEOF
  tamam "modeller indirildi"
  bilgi "Deneme cümlesi üretiliyor…"
  if "$PY" "$REPO/araclar/ses_dene.py" "$REPO/servis/pocket-tr.yaml" "$PASAM_EV/servis/sesler/varsayilan-erkek.wav" \
       "Merhaba patron, ses motorum hazır. Artık kendi sesimle konuşuyorum." "$PASAM_EV/deneme.wav" >/dev/null 2>&1; then
    tamam "ses motoru çalışıyor"
    (( SESSIZ )) || afplay "$PASAM_EV/deneme.wav"
  else
    uyari "Deneme cümlesi üretilemedi; servis açılınca yeniden denenecek."
  fi
}

adim_ses_varliklari() {
  baslik "Uygulama sesleri (dokunma tepkileri, CarPlay uyarıları)"
  soyle "Uygulamalara gömülecek kısa sesleri kendi ses motorumla üretiyorum."
  local ses="$PASAM_EV/servis/sesler/${PASAM_SES}.wav"
  [[ -f "$ses" ]] || ses="$PASAM_EV/servis/sesler/varsayilan-erkek.wav"
  if (( KURU )); then print -r -- "   [kuru] $PY araclar/ses_varliklari.py <ses>  → uygulama/dokunma, mobil/assets/dokunma, mobil/ios/Pasam/arac-*.m4a"; return; fi
  "$PY" "$REPO/araclar/ses_varliklari.py" "$ses" "$PASAM_EV/servis/ayar.json" || { hata "sesler üretilemedi"; return 1; }
  tamam "sesler hazır"
}

ayar_yaz() {  # servis/ayar.json: kullanıcının yapılandırmasından (varsa jeton korunur)
  "$PY" - "$PASAM_EV/servis/ayar.json" <<PYEOF
import json, sys
from pathlib import Path
y = Path(sys.argv[1])
a = json.loads(y.read_text()) if y.exists() else {}
# model/efor: pasam.config'te yazılıysa o; değilse kurulum penceresinde seçilen (yoksa sonnet / low) korunur
for k, v, vars in (("model", "$PASAM_MODEL", "sonnet"), ("efor", "$PASAM_EFOR", "low")):
    if v: a[k] = v; a["model_secildi"] = True
    else: a.setdefault(k, vars)
a.pop("ajan_model", None)   # ajanların modeli/eforu işe göre Paşam'ca seçilir
a.update({"ses": "$PASAM_SES",
          "islem_yetkisi": "$ISLEM_YETKISI" == "evet", "robot_ses": a.get("robot_ses"), "ses_iyilestir": False,
          "ortam_dinleme": a.get("ortam_dinleme", False)})
y.write_text(json.dumps(a, ensure_ascii=False, indent=2))
PYEOF
}

config_yaz() {  # $PASAM_EV/pasam.config: değişkenleri açılmış hâliyle (servis ve uygulama buradan okur)
  {
    print -r -- "# kur.sh tarafından $REPO/pasam.config'ten üretildi; değiştirmek için onu düzenleyip ./kur.sh çalıştır"
    for v in CLAUDE_GIRIS PASAM_MODEL PASAM_EFOR PASAM_EV PROJELER_KLASORU ISLEM_YETKISI PASAM_SES \
             TELEFONDAN_GELEN_KLASOR IOS_BUNDLE_ID IOS_TAKIM_KIMLIGI APNS_ANAHTAR_KIMLIGI FCM_HIZMET_HESABI AKILLI_EV; do
      print -r -- "$v=\"${(P)v:-}\""
    done
  } > "$PASAM_EV/pasam.config"
}

adim_servis() {
  baslik "Paşam servisi"
  soyle "Paşam'ın arka plan servisini yerleştiriyorum."
  # Kod güncellenir; kullanıcı verisi (sohbet geçmişi, notlar, medya, ayarlar, gizli) korunur
  yap mkdir -p "$PASAM_EV/servis"
  yap rsync -a --delete \
      --exclude 'ayar.json' --exclude '*.log' --exclude 'log.txt' --exclude 'gecmis.json' --exclude 'oturum.json' \
      --exclude 'notlar*.json' --exclude 'medya/' --exclude 'gizli/' --exclude 'ajanlar/' --exclude 'ekran/' \
      --exclude 'sesler/' --exclude 'baglantilar/' --exclude 'projeler.md' --exclude '*.json.kilit' \
      --exclude 'ajan-*.json' --exclude 'kota.json' --exclude 'sessiz.json' --exclude 'uyaninca.json' \
      --exclude 'okunus.json' --exclude 'dokunma-sira.json' --exclude 'mac-ekran-yardimci' --exclude '__pycache__/' \
      "$REPO/servis/" "$PASAM_EV/servis/"
  yap mkdir -p "$PASAM_EV/servis/sesler" "$PASAM_EV/servis/gizli"
  [[ -f "$PASAM_EV/servis/okunus.json" ]] || yap cp "$REPO/servis/okunus.json" "$PASAM_EV/servis/okunus.json"
  if (( KURU )); then print -r -- "   [kuru] ayar.json ve $PASAM_EV/pasam.config yazılacak"; else ayar_yaz; config_yaz; fi
  if [[ -n "$APNS_ANAHTAR_DOSYASI" ]]; then
    if [[ -f "${~APNS_ANAHTAR_DOSYASI}" ]]; then
      yap install -m 600 "${~APNS_ANAHTAR_DOSYASI}" "$PASAM_EV/servis/gizli/AuthKey_${APNS_ANAHTAR_KIMLIGI}.p8"
      tamam "APNs anahtarı gizli klasöre kopyalandı"
    else uyari "APNS_ANAHTAR_DOSYASI bulunamadı; telefon bildirimleri kapalı kalır."; fi
  fi
  (( KURU )) || tamam "servis yerleşti: $PASAM_EV/servis"
}

adim_harita() {  # yalnız AÇIK ONAYLA: projeleri tarayıp her biri için tek satırlık yerel harita
  baslik "Proje haritası (isteğe bağlı)"
  local harita="$PASAM_EV/servis/harita.py" klasor="$PROJELER_KLASORU" c=""
  bilgi "Projelerini tanımam için proje klasöründeki her alt klasörden kısa bir özet çıkarabilirim."
  bilgi "Yalnız README, CLAUDE.md ve package.json okunur. .env, .secrets ve anahtar/sertifika dosyaları ASLA okunmaz."
  bilgi "Harita yalnız bu Mac'te durur, hiçbir yere yüklenmez. Özet satırlarını kendi Claude hesabınla ucuz model (Haiku) yazar;"
  bilgi "istersen servis/ayar.json'a \"harita_modeli\": \"yerel\" yazarak model hiç çağrılmaz."
  soyle "Projelerini tarayıp her biri hakkında kısa bilgi edineyim mi? Yalnız README gibi tanıtım dosyalarına bakarım, şifre ve anahtar dosyalarını asla açmam. Harita bu bilgisayarda kalır."
  case "${PROJE_TARAMA:-}" in
    evet) c=e; bilgi "pasam.config: PROJE_TARAMA=evet" ;;
    hayir) c=h; bilgi "pasam.config: PROJE_TARAMA=hayir" ;;
    *) if (( EVET )) && (( ! KURU )); then c=h; bilgi "--evet: açık onay olmadan taranmaz (PROJE_TARAMA=evet ile açılır)."
       elif (( KURU )); then c=k
       elif sor "Projelerini tarayıp her biri hakkında kısa bilgi edineyim mi?" h; then c=e; else c=h; fi ;;
  esac
  if [[ "$c" == k ]]; then
    print -r -- "   [kuru] soru sorulacak: \"Projelerini tarayıp her biri hakkında kısa bilgi edineyim mi?\" (varsayılan: Hayır)"
    print -r -- "   [kuru] evet → klasör sorulur (varsayılan $klasor), harita.py --izin-ver --klasor <klasör>"
    print -r -- "   [kuru] hayır → hiçbir şey taranmaz (harita.py --izni-kaldir); sonra Paşam'a \"projeleri tara\" demen yeter"
    return
  fi
  if [[ "$c" != e ]]; then
    yap "$PY" "$harita" --izni-kaldir >/dev/null
    tamam "taranmadı. İstediğinde Paşam'a \"projeleri tara\" de (ya da: \"$PY\" \"$harita\" --izin-ver)."
    return
  fi
  if (( ! EVET )) && [[ -z "${PROJE_TARAMA:-}" ]]; then
    local cevap; read "cevap?   Projelerin hangi klasörde? [$klasor] "
    [[ -n "$cevap" ]] && klasor="${~cevap}"
  fi
  if [[ ! -d "$klasor" ]]; then uyari "$klasor bulunamadı; izin kaydedildi, klasör oluşunca \"projeleri tara\" de."; fi
  yap "$PY" "$harita" --izin-ver --klasor "$klasor" >/dev/null || uyari "harita çıkarılamadı (sonra \"projeleri tara\" de)."
  (( KURU )) || tamam "harita hazır: $PASAM_EV/servis/projeler.md (haftada bir kendiliğinden yenilenir; \"projeleri tara\" ile hemen)"
}

adim_uygulama() {
  baslik "Mac uygulaması (Paşam.app)"
  soyle "Mac uygulamasını derliyorum."
  if (( KURU )); then print -r -- "   [kuru] uygulama/yap.sh kur  (imza: ${MAC_IMZA_KIMLIGI:-geçici})"; return; fi
  PASAM_KIMLIK="$MAC_IMZA_KIMLIGI" zsh "$REPO/uygulama/yap.sh" kur || { hata "Mac uygulaması derlenemedi."; exit 1; }
  tamam "/Applications/Paşam.app kuruldu"
}

adim_baslangic() {
  baslik "Oturum açılınca başlatma"
  local plist="$HOME/Library/LaunchAgents/org.pasam.uygulama.plist"
  if [[ "$BASLANGICTA_AC" != evet ]]; then
    [[ -f "$plist" ]] && yap launchctl bootout "gui/$(id -u)" "$plist" 2>/dev/null; [[ -f "$plist" ]] && yap rm -f "$plist"
    bilgi "kapalı (pasam.config: BASLANGICTA_AC)"; return
  fi
  if (( KURU )); then print -r -- "   [kuru] $plist yazılacak (oturum açılınca Paşam.app açılır)"; return; fi
  mkdir -p "$HOME/Library/LaunchAgents"
  cat > "$plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>org.pasam.uygulama</string>
  <key>ProgramArguments</key><array><string>/usr/bin/open</string><string>-a</string><string>/Applications/Paşam.app</string></array>
  <key>RunAtLoad</key><true/>
</dict></plist>
EOF
  tamam "oturum açılınca Paşam kendiliğinden açılacak"
}

adim_tailscale() {
  baslik "Tailscale (telefondan bağlanmak için)"
  if [[ -d /Applications/Tailscale.app ]] || command -v tailscale >/dev/null; then tamam "kurulu"; return; fi
  soyle "Telefonun bu Mac'e her yerden güvenle bağlanması için Tailscale'i kurayım mı? Telefonu kullanmayacaksan atlayabilirsin."
  if sor "Tailscale kurulsun mu?" e; then
    yap brew install --cask tailscale
    (( KURU )) || tamam "kuruldu; giriş adımını Paşam'ın kurulum penceresi anlatacak"
  else bilgi "atlandı (sonra: brew install --cask tailscale)"; fi
}

adim_ac() {
  baslik "Paşam'ı açma ve izinler"
  soyle "Şimdi Paşam'ı açıyorum. İzinleri kurulum penceresinde tek tek soracağım."
  if (( KURU )); then print -r -- "   [kuru] open -a /Applications/Paşam.app --args --kurulum"; return; fi
  pgrep -x Pasam >/dev/null && { pkill -x Pasam; sleep 1; }
  open -a "/Applications/Paşam.app" --args --kurulum
  for i in {1..90}; do servis_ayakta && break; sleep 2; done
  if servis_ayakta; then tamam "servis ayakta"; sleep 3
    soyle "Kurulum betiği bitti. Gerisini kurulum penceresinde birlikte yapacağız."
  else uyari "Servis 3 dakikada açılmadı. Günlük: $PASAM_EV/servis/log.txt"; fi
}

adim_ios() {
  baslik "iPhone uygulaması (isteğe bağlı)"
  soyle "iPhone uygulamasını senin Apple geliştirici hesabına göre hazırlıyorum."
  if ! xcodebuild -version >/dev/null 2>&1; then uyari "Tam Xcode gerekli (App Store'dan). Kurup './kur.sh --adim ios' çalıştır."; return; fi
  [[ "$IOS_BUNDLE_ID" == com.ornek.pasam ]] && uyari "IOS_BUNDLE_ID hâlâ örnek değer; pasam.config'te kendi kimliğini yaz."
  [[ -z "${IOS_TAKIM_KIMLIGI:-}" ]] && uyari "IOS_TAKIM_KIMLIGI boş; cihaza derlemek için gerekli (simülatör için değil)."
  yap python3 "$REPO/araclar/ios_yapilandir.py" "$CONFIG"
  ( cd "$REPO/mobil" && yap npm ci && cd ios && yap pod install ) || { hata "bağımlılıklar kurulamadı"; return 1; }
  tamam "hazır. Ayrıntı ve cihaza kurma: belgeler/ios.md"
}

adim_gece_bakim() {  # her gece 03:30: ajan artıklarını Çöp Kutusu'na taşır, günün konuşmalarından hafıza + iş defterini tamamlar
  baslik "Gece bakımı (03:30)"
  local plist="$HOME/Library/LaunchAgents/org.pasam.gece-bakim.plist"
  if (( KURU )); then print -r -- "   [kuru] $plist yazılacak (servis/gece_bakim.py her gece 03:30)"; return; fi
  mkdir -p "$HOME/Library/LaunchAgents" "$PASAM_EV/servis/rutin"
  [[ -f "$plist" ]] && launchctl bootout "gui/$(id -u)" "$plist" 2>/dev/null
  cat > "$plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>org.pasam.gece-bakim</string>
  <key>ProgramArguments</key><array><string>$VENV/bin/python</string><string>$PASAM_EV/servis/gece_bakim.py</string></array>
  <key>WorkingDirectory</key><string>$PASAM_EV/servis</string>
  <key>EnvironmentVariables</key><dict><key>PATH</key><string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin</string></dict>
  <key>StartCalendarInterval</key><dict><key>Hour</key><integer>3</integer><key>Minute</key><integer>30</integer></dict>
  <key>StandardOutPath</key><string>$PASAM_EV/servis/rutin/gece-bakim.log</string>
  <key>StandardErrorPath</key><string>$PASAM_EV/servis/rutin/gece-bakim.log</string>
</dict></plist>
EOF
  launchctl bootstrap "gui/$(id -u)" "$plist" 2>/dev/null || true
  tamam "her gece 03:30'da artık temizliği (Çöp Kutusu'na, kalıcı silme yok) ve hafıza/iş defteri bakımı"
}

# ------------------------------------------------------------------ çalıştır
ADIMLAR=(denetim xcode_araclari homebrew paketler claude claude_giris python ses servis ses_varliklari harita uygulama baslangic gece_bakim tailscale ac)
(( IOS )) && ADIMLAR+=(ios)
[[ "$TEK_ADIM" == ios ]] && ADIMLAR+=(ios)

for a in "${ADIMLAR[@]}"; do
  adim_calissin_mi "$a" || continue
  "adim_$a" || { hata "'$a' adımı başarısız. Düzeltip './kur.sh --adim $a' ile sürdürebilirsin."; exit 1; }
done

print -r -- ""
if (( KURU )); then
  print -r -- "${K}Kuru çalıştırma bitti: ${ADIM_NO} adım sırayla gösterildi, hiçbir şey değiştirilmedi.${R}"
else
  print -r -- "${K}Kurulum bitti.${R} Paşam'ın kurulum penceresi izinleri tek tek soracak."
  print -r -- "Pencereyi yeniden açmak için:  open -a Paşam --args --kurulum"
fi
