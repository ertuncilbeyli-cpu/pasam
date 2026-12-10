#!/usr/bin/env python3
"""Paşam'ın medya gönderici aracı: bir dosyayı telefondaki Paşam uygulamasına (ve Mac sohbetine) gönderir.
kullanım: medya.py <dosya> [<dosya> ...] [--aciklama "kısa not"]
Dosya medya arşivine girer: telefonda sohbet içinde görünür, Medya ekranında hep durur.
Geçici yerdeki dosyalar (/tmp, ekran görüntüleri) Drive'daki arşiv klasörüne kopyalanır; diğerleri yerinde kalır,
arşiv yalnız yolunu tutar (kopya yok, disk dolmaz)."""
import argparse, json, mimetypes, shutil, subprocess, sys, time, uuid
from pathlib import Path

S = Path(__file__).resolve().parent
YENI = S / "medya" / "yeni"
GECICI = ("/tmp/", "/private/tmp/", "/private/var/folders/", "/var/folders/", str(S / "ekran") + "/")


def drive_klasoru():
    """Gönderilen dosyaların kalıcı kopyası (Paşam klasöründe)."""
    import yapilandirma
    return yapilandirma.medya_kopya_klasoru()


def tur_bul(yol: Path):
    mt = mimetypes.guess_type(yol.name)[0] or ""
    uz = yol.suffix.lower()
    if mt.startswith("image/") or uz in (".heic", ".webp"): return "resim", mt or "image/" + uz[1:]
    if mt.startswith("video/") or uz in (".mov", ".m4v", ".mkv"): return "video", mt or "video/quicktime"
    if mt.startswith("audio/") or uz in (".m4a", ".aac", ".flac", ".opus"): return "ses", mt or "audio/mp4"
    return "dosya", mt or "application/octet-stream"


a = argparse.ArgumentParser()
a.add_argument("dosyalar", nargs="+")
a.add_argument("--aciklama", default="")
g = a.parse_args()
YENI.mkdir(parents=True, exist_ok=True)
hata = 0
for d in g.dosyalar:
    yol = Path(d).expanduser().resolve()
    if not yol.is_file():
        print(f"yok ya da dosya değil: {yol}"); hata = 1; continue
    kimlik = uuid.uuid4().hex[:12]
    if str(yol).startswith(GECICI):
        hedef = drive_klasoru() / f"{time.strftime('%Y%m%d-%H%M%S')}-{yol.name}"
        if subprocess.run(["cp", "-c", str(yol), str(hedef)], capture_output=True).returncode != 0:
            shutil.copy2(yol, hedef)
        yol = hedef
    tur, mime = tur_bul(yol)
    kayit = {"id": kimlik, "yol": str(yol), "ad": yol.name, "tur": tur, "mime": mime,
             "boyut": yol.stat().st_size, "zaman": int(time.time()), "aciklama": g.aciklama}
    gecici = YENI / f".{kimlik}.json"
    gecici.write_text(json.dumps(kayit, ensure_ascii=False))
    gecici.rename(YENI / f"{kimlik}.json")
    print(f"gönderildi: {yol.name} ({tur}, {kayit['boyut'] // 1024} KB)")
sys.exit(hata)
