# Proje haritası: projeler klasöründeki (pasam.config: PROJELER_KLASORU) her proje için tek satırlık açıklama (servis/projeler.md).
# Paşam bunu sistem talimatına koyar; böylece "X projesi ne?" sorusunda körlemesine dosya aramaz.
# Haiku ile tek çağrıda üretilir; 7 günden eskiyse servis açılırken yenilenir. Elle: python harita.py
import json, subprocess, time
from pathlib import Path

EV = Path.home()
import yapilandirma
PROJELER = yapilandirma.PROJELER
CIKTI = Path(__file__).resolve().parent / "projeler.md"
ATLA = {"yedekler"}


def ozet_kaynagi(d: Path) -> str:
    parca = []
    for ad in ("CLAUDE.md", "AGENTS.md", "README.md", "readme.md"):
        f = d / ad
        if f.is_file():
            parca.append(f"[{ad}]\n" + f.read_text(errors="ignore")[:1500])
    pj = d / "package.json"
    if pj.is_file():
        try:
            j = json.loads(pj.read_text())
            parca.append(f"[package.json] name={j.get('name')} description={j.get('description')} deps={list((j.get('dependencies') or {}))[:12]}")
        except Exception:
            pass
    dosyalar = sorted(p.name for p in d.iterdir() if not p.name.startswith("."))[:30]
    parca.append("[dosyalar] " + ", ".join(dosyalar))
    return "\n".join(parca)[:3000]


def son_degisiklik(d: Path) -> str:
    """Claude Code oturumlarına göre son çalışma tarihi (yoksa klasör tarihi)."""
    anahtar = "-" + str(d).strip("/").replace("/", "-").replace(" ", "-").replace(".", "-")
    en = d.stat().st_mtime
    for k in (EV / ".claude/projects").glob("*"):
        if k.name.startswith(anahtar[:60]):
            for j in k.glob("*.jsonl"):
                en = max(en, j.stat().st_mtime)
    return time.strftime("%d.%m.%Y", time.localtime(en))


def uret():
    if not PROJELER.is_dir(): CIKTI.write_text(""); return CIKTI
    projeler = [d for d in sorted((PROJELER).iterdir())
                if d.is_dir() and not d.name.endswith(".noindex") and d.name not in ATLA]
    metin = "\n\n".join(f"### {d.name}\n{ozet_kaynagi(d)}" for d in projeler)
    istem = ("Aşağıda kullanıcının proje klasörleri var. Her biri için TEK satır yaz: `klasör adı — ne olduğu (Türkçe, en fazla 20 kelime, "
             "teknoloji ve amaç)`. Emin değilsen klasör adından ve dosyalardan makul tahmin et ve '(tahmin)' ekle. Başka hiçbir şey yazma.\n\n" + metin)
    r = subprocess.run(["claude", "-p", "--model", "haiku", "--tools", ""], input=istem, capture_output=True, text=True,
                       cwd=str(EV), timeout=300)
    satirlar = [s.strip("-* `").strip() for s in r.stdout.splitlines() if "—" in s]
    if len(satirlar) < len(projeler) // 2:
        raise RuntimeError("harita üretilemedi: " + (r.stderr or r.stdout)[-400:])
    CIKTI.write_text("\n".join(satirlar) + "\n")
    return CIKTI


def harita_metni():
    """Sistem talimatı için: açıklamalar + son çalışma tarihleri."""
    if not CIKTI.exists() or time.time() - CIKTI.stat().st_mtime > 7 * 86400:
        try:
            uret()
        except Exception as e:
            print("harita:", e, flush=True)
    satirlar = CIKTI.read_text().splitlines() if CIKTI.exists() else []
    tarih = {}
    for d in (PROJELER.iterdir() if PROJELER.is_dir() else []):
        if d.is_dir():
            try: tarih[d.name.strip()] = son_degisiklik(d)
            except Exception: pass
    cikti = []
    for s in satirlar:
        ad = s.split("—")[0].strip()
        cikti.append(f"- {s}" + (f" (son çalışma {tarih[ad]})" if ad in tarih else ""))
    return "\n".join(cikti)


if __name__ == "__main__":
    print(uret().read_text())
