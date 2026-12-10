"""Paşam yapılandırması: kurulumun yazdığı pasam.config'i okur (KEY="değer" satırları) ve ortamı hazırlar.

Kurulum yeri (PASAM_EV; Mac: ~/Library/Application Support/Pasam, Windows: %LOCALAPPDATA%\\Pasam) yapısı:
  pasam.config        kur.sh'nin ürettiği, değişkenleri açılmış yapılandırma
  .venv/              Paşam'a özel Python ortamı
  modeller/hf/        Hugging Face önbelleği (ses motoru + ses tanıma modelleri)
  servis/             bu klasör (kod + kullanıcı verisi)
  servis/gizli/       anahtarlar (API anahtarı, APNs .p8, telefon jetonları) — izin 700
Hiçbir gizli değer burada yazılmaz; yalnız dosyadan ortama yüklenir."""
import os, shlex
from pathlib import Path

KOK = Path(__file__).resolve().parent
EV_KLASORU = KOK.parent
GIZLI = KOK / "gizli"


def _oku(yol: Path) -> dict:
    d = {}
    try:
        for satir in yol.read_text().splitlines():
            s = satir.strip()
            if not s or s.startswith("#") or "=" not in s: continue
            k, v = s.split("=", 1)
            try: v = shlex.split(v, comments=True)[0] if v.strip() else ""
            except (ValueError, IndexError): v = ""
            d[k.strip()] = os.path.expandvars(os.path.expanduser(v))
    except OSError:
        pass
    return d


AYAR = _oku(EV_KLASORU / "pasam.config")


def al(anahtar: str, varsayilan: str = "") -> str:
    return (AYAR.get(anahtar) or "").strip() or varsayilan


PROJELER = Path(al("PROJELER_KLASORU", str(Path.home() / "Projects")))
BUNDLE_ID = al("IOS_BUNDLE_ID", "com.ornek.pasam")
TAKIM = al("IOS_TAKIM_KIMLIGI")
APNS_KIMLIK = al("APNS_ANAHTAR_KIMLIGI")


def telefondan_gelen_klasoru() -> Path:
    """Telefondan gönderilen dosyaların klasörü (pasam.config: TELEFONDAN_GELEN_KLASOR)."""
    d = Path(al("TELEFONDAN_GELEN_KLASOR", str(KOK / "medya" / "telefondan")))
    d.mkdir(parents=True, exist_ok=True)
    return d


def medya_kopya_klasoru() -> Path:
    """Telefona gönderilen dosyaların kalıcı kopyası."""
    d = KOK / "medya" / "dosyalar"
    d.mkdir(parents=True, exist_ok=True)
    return d


def ortami_hazirla():
    """Model önbelleği Paşam'ın klasöründe; API anahtarı seçildiyse Claude'a (ve ajanlara) ortamdan geçer."""
    os.environ.setdefault("HF_HOME", str(EV_KLASORU / "modeller" / "hf"))
    os.environ.setdefault("HF_HUB_DISABLE_XET", "1")
    os.environ.setdefault("HF_HUB_DISABLE_TELEMETRY", "1")
    # Paşam'ın araçları (#!/usr/bin/env python3) Paşam'ın kendi Python ortamıyla çalışsın; Homebrew araçları da bulunsun
    import sys
    yollar = [str(Path(sys.executable).parent)]
    if sys.platform == "darwin": yollar += ["/opt/homebrew/bin", "/usr/local/bin"]
    mevcut = os.environ.get("PATH", "/usr/bin:/bin:/usr/sbin:/sbin").split(os.pathsep)
    os.environ["PATH"] = os.pathsep.join(dict.fromkeys(yollar + mevcut))
    # Kendi API anahtarın (kur.sh ya da kurulum penceresi yazar): Claude Code bu değişkenleri okur
    env = GIZLI / "anthropic.env"
    if env.is_file():
        for satir in env.read_text().splitlines():
            k, _, v = satir.partition("=")
            if k in ("ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "ANTHROPIC_BASE_URL") and v.strip():
                os.environ[k] = v.strip()


ortami_hazirla()
