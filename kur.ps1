<#
  Paşam — Windows kurulumu (tek komut).  DENEYSEL: gerçek bir Windows makinesinde test edilmedi.
  Repo klasöründe PowerShell'de:
    powershell -ExecutionPolicy Bypass -File .\kur.ps1                 # tam kurulum
    powershell -ExecutionPolicy Bypass -File .\kur.ps1 -KuruCalistir   # hiçbir şeyi değiştirmeden adımları göster
    powershell -ExecutionPolicy Bypass -File .\kur.ps1 -Adim ses       # tek adım
  Seçenekler: -Sessiz (sesli anlatım yok)  -Evet (soruları varsayılanla geç)
  Her adımı Türkçe sesli anlatır: Windows'un Türkçe sesi (varsa), ses motoru kurulunca Paşam'ın kendi sesi.
#>
param([switch]$KuruCalistir, [switch]$Sessiz, [switch]$Evet, [string]$Adim = "")

# Windows PowerShell 5.1'de "Stop" + yerel programın stderr'i yönlendirilince sahte hata fırlatır: hatalar elle denetlenir
$ErrorActionPreference = "Continue"
$ProgressPreference = "SilentlyContinue"
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}
$REPO = $PSScriptRoot
$ADIMLAR = @("denetim", "paketler", "claude", "claude_giris", "python", "ses", "servis", "ses_varliklari", "harita",
             "arayuz", "baslangic", "tailscale", "ac")

# ---------------------------------------------------------------- yapılandırma
$CONFIG = Join-Path $REPO "pasam.config"
if (-not (Test-Path $CONFIG)) {
  if ($KuruCalistir) { $CONFIG = Join-Path $REPO "pasam.config.ornek" } else { Copy-Item (Join-Path $REPO "pasam.config.ornek") $CONFIG }
}
$C = @{}
foreach ($s in Get-Content $CONFIG -Encoding UTF8) {
  if ($s -match '^\s*([A-Z_]+)\s*=\s*"?([^"#]*)"?') { $C[$Matches[1]] = $Matches[2].Trim().Replace('$HOME', $env:USERPROFILE) }
}
function Ayar($k, $v) { if ($C[$k]) { $C[$k] } else { $v } }
$EV = Join-Path $env:LOCALAPPDATA "Pasam"                       # Windows'ta kurulum yeri hep burası
$PROJELER = (Ayar "PROJELER_KLASORU" (Join-Path $env:USERPROFILE "Projects")).Replace("/", "\")
$GIRIS = Ayar "CLAUDE_GIRIS" "abonelik"
$SES = Ayar "PASAM_SES" "varsayilan-erkek"
$PY = Join-Path $EV ".venv\Scripts\python.exe"
$PYW = Join-Path $EV ".venv\Scripts\pythonw.exe"
$env:HF_HOME = Join-Path $EV "modeller\hf"; $env:HF_HUB_DISABLE_XET = "1"; $env:HF_HUB_DISABLE_TELEMETRY = "1"
$env:PYTHONUTF8 = "1"; $env:PYTHONIOENCODING = "utf-8"

# ---------------------------------------------------------------- yardımcılar
$script:no = 0
function Baslik($m) { $script:no++; Write-Host ""; Write-Host "-- $($script:no). $m" -ForegroundColor Cyan }
function Bilgi($m) { Write-Host "   $m" }
function Tamam($m) { Write-Host "   [tamam] $m" -ForegroundColor Green }
function Uyari($m) { Write-Host "   [!] $m" -ForegroundColor Yellow }
function Hata($m) { Write-Host "   [hata] $m" -ForegroundColor Red }
function Yap([string]$aciklama, [scriptblock]$is) { if ($KuruCalistir) { Write-Host "   [kuru] $aciklama" } else { & $is } }
function Sor($soru, $varsayilan = "e") {
  if ($Evet -or $KuruCalistir) { return $varsayilan -eq "e" }
  $c = Read-Host "   $soru [$(if ($varsayilan -eq 'e') {'E/h'} else {'e/H'})]"
  if (-not $c) { return $varsayilan -eq "e" }
  return $c.Trim().ToLower().StartsWith("e")
}
function PortAcik($port = 47800) {
  $t = New-Object Net.Sockets.TcpClient
  try { return $t.ConnectAsync("127.0.0.1", $port).Wait(300) } catch { return $false } finally { $t.Dispose() }
}
function YolTazele {
  $env:Path = [Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [Environment]::GetEnvironmentVariable("Path", "User") +
              ";" + (Join-Path $env:USERPROFILE ".local\bin")
}
function Mevcut($komut) { [bool](Get-Command $komut -ErrorAction SilentlyContinue) }
function Calistir([string]$ad, [string[]]$arg) {   # yerel program; hata kodunda durur
  & $ad @arg
  if ($LASTEXITCODE -ne 0) { throw "$ad çıkış kodu $LASTEXITCODE" }
}

# Sesli anlatım: servis ayaktaysa Paşam'ın sesi, değilse Windows'un Türkçe sesi (yüklü değilse yalnız yazı)
$script:ses = $null
try {
  Add-Type -AssemblyName System.Speech
  $s = New-Object System.Speech.Synthesis.SpeechSynthesizer
  $tr = $s.GetInstalledVoices() | Where-Object { $_.VoiceInfo.Culture.Name -eq "tr-TR" } | Select-Object -First 1
  if ($tr) { $s.SelectVoice($tr.VoiceInfo.Name); $script:ses = $s }
} catch {}
function Soyle($metin) {
  if ($Sessiz -or $KuruCalistir) { return }
  if ((PortAcik) -and (Test-Path $PY)) {
    & $PY (Join-Path $REPO "araclar\soyle.py") $metin 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0) { return }
  }
  if ($script:ses) { $script:ses.SpeakAsyncCancelAll(); [void]$script:ses.SpeakAsync($metin) }
}

# ---------------------------------------------------------------- adımlar
function Adim-denetim {
  Baslik "Ön denetim"
  Soyle "Merhaba patron, ben Paşam. Seni bu bilgisayara kuruyorum. Her adımı söyleyeceğim."
  $v = [Environment]::OSVersion.Version
  if ($v.Major -lt 10 -or ($v.Major -eq 10 -and $v.Build -lt 19041)) { Hata "Windows 10 (2004) ya da üstü gerekli."; exit 1 }
  if (-not [Environment]::Is64BitOperatingSystem) { Hata "64 bit Windows gerekli."; exit 1 }
  $bos = (Get-PSDrive ($env:LOCALAPPDATA.Substring(0, 1))).Free / 1GB
  if ($bos -lt 8) { Uyari ("Boş disk {0:N1} GB; en az 8 GB önerilir." -f $bos) } else { Tamam ("Windows {0}, boş disk {1:N0} GB" -f $v.Build, $bos) }
  if (-not $script:ses) { Uyari "Türkçe Windows sesi yok: anlatım yalnız yazıyla (Ayarlar > Saat ve dil > Konuşma'dan Türkçe ses ekleyebilirsin)." }
  if (-not (Mevcut "winget")) { Hata "winget yok. Microsoft Store'dan 'Uygulama Yükleyicisi'ni (App Installer) kur, sonra tekrar çalıştır."; exit 1 }
}

function Adim-paketler {
  Baslik "Python 3.12, Git, ffmpeg"
  Soyle "Gereken programları kuruyorum: Python, Git ve video araçları."
  $paketler = [ordered]@{ "Python.Python.3.12" = "py"; "Git.Git" = "git"; "Gyan.FFmpeg" = "ffmpeg" }
  foreach ($p in $paketler.Keys) {
    $hazir = if ($p -eq "Python.Python.3.12") { (Mevcut "py") -and ((& py -3.12 -c "print(1)" 2>$null) -eq "1") } else { Mevcut $paketler[$p] }
    if ($hazir) { Tamam "$p zaten var"; continue }
    Yap "winget install $p" { Calistir "winget" @("install", "--id", $p, "-e", "--accept-source-agreements", "--accept-package-agreements") }
  }
  YolTazele
}

function Adim-claude {
  Baslik "Claude Code"
  if (Mevcut "claude") { Tamam "Claude Code kurulu"; return }
  Soyle "Claude Code'u kuruyorum. Beynim senin kendi Claude hesabın olacak."
  Yap "Claude Code resmi kurulum betiği (claude.ai/install.ps1)" { Invoke-RestMethod https://claude.ai/install.ps1 | Invoke-Expression }
  YolTazele
  if (-not $KuruCalistir -and -not (Mevcut "claude")) { Hata "claude bulunamadı; yeni bir PowerShell penceresinde kur.ps1'i tekrar çalıştır."; exit 1 }
}

function Adim-claude_giris {
  Baslik "Claude girişi ($GIRIS)"
  $gizli = Join-Path $EV "servis\gizli"
  if ($GIRIS -eq "api_anahtari") {
    $env_ = Join-Path $gizli "anthropic.env"
    if (Test-Path $env_) { Tamam "API anahtarı kayıtlı"; return }
    if ($KuruCalistir) { Bilgi "[kuru] API anahtarı sorulacak, $env_ dosyasına yazılacak"; return }
    Soyle "Anthropic API anahtarını yapıştır. Ekranda görünmeyecek."
    $g = Read-Host "   Anthropic API anahtarı" -AsSecureString
    $duz = [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($g))
    New-Item -ItemType Directory -Force $gizli -ErrorAction Stop | Out-Null
    [IO.File]::WriteAllText($env_, "ANTHROPIC_API_KEY=$duz`n", (New-Object Text.UTF8Encoding $false))
    $duz = $null
    icacls $env_ /inheritance:r /grant:r "$($env:USERNAME):F" | Out-Null
    Tamam "anahtar yalnız bu bilgisayarda, gizli klasörde"
    return
  }
  if ($KuruCalistir) { Bilgi "[kuru] claude girişi denetlenecek"; return }
  $cikti = & claude -p "Sadece tamam yaz." --max-turns 1 2>&1 | Out-String
  if ($LASTEXITCODE -eq 0 -and $cikti -match "tamam") { Tamam "Claude hesabınla giriş yapılmış"; return }
  Soyle "Şimdi Claude hesabına giriş yapman gerekiyor. Açılan pencerede slash login yaz ve tarayıcıda onayla."
  Bilgi "Yeni pencerede 'claude' açılacak: /login yaz, tarayıcıda giriş yap, sonra o pencereyi kapat."
  Start-Process powershell -ArgumentList "-NoExit", "-Command", "claude"
  Read-Host "   Giriş bitince Enter'a bas" | Out-Null
}

function Adim-python {
  Baslik "Paşam'ın Python ortamı"
  Soyle "Kendi Python ortamımı hazırlıyorum."
  Yap "py -3.12 -m venv $EV\.venv; pip install -r servis\gereksinimler-windows.txt" {
    New-Item -ItemType Directory -Force $EV | Out-Null
    if (-not (Test-Path $PY)) { Calistir "py" @("-3.12", "-m", "venv", (Join-Path $EV ".venv")) }
    Calistir $PY @("-m", "pip", "install", "--upgrade", "pip", "-q")
    Calistir $PY @("-m", "pip", "install", "-q", "-r", (Join-Path $REPO "servis\gereksinimler-windows.txt"))
  }
  Tamam "Python ortamı hazır"
}

function Adim-ses {
  Baslik "Ses motoru (Türkçe konuşma + ses tanıma)"
  Soyle "Ses motorunu indiriyorum. Bu birkaç dakika sürebilir, yaklaşık iki buçuk gigabayt."
  Bilgi "Konuşma: kaanhgunay/pocket-tts-tr (CC-BY-4.0)   Tanıma: faster-whisper large-v3-turbo (MIT)"
  $wav = Join-Path $EV "servis\sesler\varsayilan-erkek.wav"
  Yap "modeller Hugging Face'ten indirilecek; varsayılan ses → $wav" {
    Calistir $PY @((Join-Path $REPO "araclar\kurulum_yardimci.py"), "modeller", $wav)
    $deneme = Join-Path $EV "deneme.wav"
    & $PY (Join-Path $REPO "araclar\ses_dene.py") (Join-Path $REPO "servis\pocket-tr.yaml") $wav "Merhaba patron, ses motorum hazır. Artık kendi sesimle konuşuyorum." $deneme 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0 -and (Test-Path $deneme)) { Tamam "ses motoru çalışıyor"; if (-not $Sessiz) { (New-Object Media.SoundPlayer $deneme).PlaySync() } }
    else { Uyari "Deneme cümlesi üretilemedi; servis açılınca yeniden denenecek." }
  }
}

function Adim-servis {
  Baslik "Servis"
  Soyle "Servisi kuruyorum. Sohbet geçmişin ve notların korunur."
  $hedef = Join-Path $EV "servis"
  Yap "robocopy servis → $hedef (kullanıcı verisi korunur)" {
    robocopy (Join-Path $REPO "servis") $hedef /E /NFL /NDL /NJH /NJS /NP `
      /XD gizli medya ajanlar ekran sesler baglantilar __pycache__ `
      /XF ayar.json "*.log" log.txt gecmis.json oturum.json "notlar*.json" projeler.md "*.json.kilit" "ajan-*.json" `
          kota.json sessiz.json uyaninca.json okunus.json dokunma-sira.json mac-ekran-yardimci | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy hata $LASTEXITCODE" }
    if (-not (Test-Path (Join-Path $hedef "okunus.json"))) { Copy-Item (Join-Path $REPO "servis\okunus.json") $hedef }
    New-Item -ItemType Directory -Force (Join-Path $hedef "sesler"), (Join-Path $hedef "gizli") | Out-Null
    Calistir $PY @((Join-Path $REPO "araclar\kurulum_yardimci.py"), "ayar", (Join-Path $hedef "ayar.json"),
                   "--model", (Ayar "PASAM_MODEL" ""), "--efor", (Ayar "PASAM_EFOR" ""), "--ses", $SES,
                   "--islem", (Ayar "ISLEM_YETKISI" "evet"))
    Calistir $PY @((Join-Path $REPO "araclar\kurulum_yardimci.py"), "config", $CONFIG, (Join-Path $EV "pasam.config"),
                   "PASAM_EV=$EV", "PROJELER_KLASORU=$PROJELER")
  }
  Tamam "servis: $hedef"
}

function Adim-ses_varliklari {
  Baslik "Uygulama sesleri (dokunma tepkileri)"
  Soyle "Kafama dokununca söyleyeceğim kısa sesleri kendi ses motorumla üretiyorum."
  $wav = Join-Path $EV "servis\sesler\$SES.wav"
  if (-not (Test-Path $wav)) { $wav = Join-Path $EV "servis\sesler\varsayilan-erkek.wav" }
  Yap "araclar\ses_varliklari.py → uygulama\dokunma" {
    & $PY (Join-Path $REPO "araclar\ses_varliklari.py") $wav (Join-Path $EV "servis\ayar.json")
    if ($LASTEXITCODE -ne 0) { Uyari "sesler üretilemedi (kafaya dokununca yalnız yazı çıkar)" } else { Tamam "sesler hazır" }
  }
}

function Adim-harita {
  # Yalnız AÇIK ONAYLA: projeleri tarayıp her biri için tek satırlık yerel harita
  Baslik "Proje haritası (isteğe bağlı)"
  $harita = Join-Path $EV "servis\harita.py"
  Bilgi "Projelerini tanımam için proje klasöründeki her alt klasörden kısa bir özet çıkarabilirim."
  Bilgi "Yalnız README, CLAUDE.md ve package.json okunur. .env, .secrets ve anahtar/sertifika dosyaları ASLA okunmaz."
  Bilgi "Harita yalnız bu bilgisayarda durur, hiçbir yere yüklenmez. Özet satırlarını kendi Claude hesabınla ucuz model (Haiku) yazar."
  Soyle "Projelerini tarayıp her biri hakkında kısa bilgi edineyim mi? Şifre ve anahtar dosyalarını asla açmam. Harita bu bilgisayarda kalır."
  $tercih = Ayar "PROJE_TARAMA" ""
  if ($KuruCalistir) {
    Write-Host "   [kuru] soru: Projelerini tarayıp her biri hakkında kısa bilgi edineyim mi? (varsayılan: Hayır)"
    Write-Host "   [kuru] evet → klasör sorulur (varsayılan $PROJELER), harita.py --izin-ver --klasor <klasör>; hayır → taranmaz"
    return
  }
  if ($tercih -eq "evet") { $onay = $true } elseif ($tercih -eq "hayir" -or $Evet) { $onay = $false }
  else { $onay = Sor "Projelerini tarayıp her biri hakkında kısa bilgi edineyim mi?" "h" }
  if (-not $onay) {
    & $PY $harita --izni-kaldir | Out-Null
    Tamam "taranmadı. İstediğinde Paşam'a ""projeleri tara"" de."
    return
  }
  $klasor = $PROJELER
  if (-not $tercih) { $c = Read-Host "   Projelerin hangi klasörde? [$PROJELER]"; if ($c) { $klasor = $c.Trim().Trim('"') } }
  if (-not (Test-Path $klasor)) { Uyari "$klasor bulunamadı; izin kaydedildi, klasör oluşunca ""projeleri tara"" de." }
  & $PY $harita --izin-ver --klasor $klasor | Out-Null
  Tamam "harita: $(Join-Path $EV 'servis\projeler.md') (haftada bir kendiliğinden yenilenir)"
}

function Adim-arayuz {
  Baslik "Masaüstü paneli"
  Soyle "Ekranın tepesinde duracak paneli kuruyorum."
  $hedef = Join-Path $EV "windows"
  Yap "robocopy windows → $hedef; three.js indirilecek" {
    robocopy (Join-Path $REPO "windows") $hedef /E /NFL /NDL /NJH /NJS /NP /XF kurulum.json | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy hata $LASTEXITCODE" }
    $dok = Join-Path $REPO "uygulama\dokunma"
    if (Test-Path $dok) { robocopy $dok (Join-Path $hedef "arayuz\dokunma") /E /NFL /NDL /NJH /NJS /NP | Out-Null }
    Calistir $PY @((Join-Path $REPO "araclar\kurulum_yardimci.py"), "three", (Join-Path $hedef "arayuz\vendor"))
  }
  Tamam "panel: $hedef"
}

function Adim-baslangic {
  Baslik "Oturum açılınca başlatma"
  $kisayol = { param($yol)
    $w = New-Object -ComObject WScript.Shell
    $k = $w.CreateShortcut($yol)
    $k.TargetPath = $PYW
    $k.Arguments = '"' + (Join-Path $EV "windows\masaustu.py") + '"'
    $k.WorkingDirectory = Join-Path $EV "windows"
    $k.Description = "Paşam"
    $k.Save()
  }
  $menu = Join-Path ([Environment]::GetFolderPath("Programs")) "Paşam.lnk"
  Yap "Başlat menüsü kısayolu: $menu" { & $kisayol $menu }
  if ((Ayar "BASLANGICTA_AC" "evet") -eq "evet") {
    $bas = Join-Path ([Environment]::GetFolderPath("Startup")) "Paşam.lnk"
    Yap "Başlangıç kısayolu: $bas" { & $kisayol $bas }
  }
  Tamam "kısayollar hazır"
}

function Adim-tailscale {
  Baslik "Tailscale (telefon bağlantısı, isteğe bağlı)"
  if (Test-Path (Join-Path $env:ProgramFiles "Tailscale\tailscale.exe")) { Tamam "Tailscale kurulu"; return }
  if (-not (Sor "Telefondan bağlanmak için Tailscale kurulsun mu?" "e")) { Bilgi "atlandı (sonra kurulum penceresinden kurabilirsin)"; return }
  Yap "winget install tailscale.tailscale" { Calistir "winget" @("install", "--id", "tailscale.tailscale", "-e", "--accept-source-agreements", "--accept-package-agreements") }
}

function Adim-ac {
  Baslik "Paşam açılıyor"
  Yap "eski panel kapatılır; masaustu.py --kurulum" {
    Get-CimInstance Win32_Process -Filter "Name like 'python%'" | Where-Object { $_.CommandLine -match 'masaustu\.py|servis\\pasam\.py' } |
      ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    Start-Process $PYW -ArgumentList ('"' + (Join-Path $EV "windows\masaustu.py") + '"'), "--kurulum" -WorkingDirectory (Join-Path $EV "windows")
  }
  Soyle "Kurulum bitti. Şimdi açılan pencerede beynimi seçeceğiz ve mikrofonu deneyeceğiz."
  Tamam "Ekranın tepesindeki panelden bana tıklayıp konuşabilirsin."
}

# ---------------------------------------------------------------- çalıştır
Write-Host "Paşam kurulumu (Windows, deneysel)  —  kurulum yeri: $EV" -ForegroundColor Cyan
if ($KuruCalistir) { Write-Host "KURU ÇALIŞTIRMA: hiçbir şey değiştirilmeyecek." -ForegroundColor Yellow }
if ($Adim -and ($ADIMLAR -notcontains $Adim)) { Hata "Bilinmeyen adım: $Adim  (adımlar: $($ADIMLAR -join ', '))"; exit 1 }
try {
  foreach ($a in $ADIMLAR) { if (-not $Adim -or $Adim -eq $a) { & "Adim-$a" } }
} catch {
  Hata $_.Exception.Message
  Soyle "Bir adımda takıldım patron. Hatayı ekrana yazdım."
  exit 1
}
