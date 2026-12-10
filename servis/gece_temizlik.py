#!/usr/bin/env python3
"""Gece temizliği: Paşam ve ajanlarının bıraktığı artıkları Çöp Kutusu'na taşır. KALICI SİLME YOK.
kullanım: gece_temizlik.py [--kuru]     (--kuru: yalnız neyin taşınacağını listeler)

Kurallar (11 Ara 2026, kullanıcının o gün onayladığı temizlikle aynı mantık):
  1. /tmp'deki eski geçici görev dosyaları (Paşam'ın yazdığı *.md görevleri, pasam-* dosyaları): 3 günden eski.
  2. servis/ajanlar/ altındaki eski görev dosyaları ve gorevler/ çıktıları, md_gorevler/: 7 günden eski.
  3. servis/ajanlar/cikti/ içinde hiçbir ajan kaydına bağlı olmayan (sahipsiz) çıktılar: 7 günden eski.
     (Kayıtlı ajanların çıktıları ajan_kayit arşiv kuralıyla zaten Çöp'e gider.)
  4. servis/rutin/gece/ (gece bakımının konuşma dökümleri): 7 günden eski.
  5. Ajan çalışma kopyaları (~/Projects/*.noindex): içindeki yeniden üretilebilir klasörler (node_modules, Pods,
     .expo, .gradle, .next, android/app/build, ios/build) — kopya 3 gündür değişmediyse ve içinde ajan çalışmıyorsa.
     Kod ve git'e dokunulmaz.
  6. Büyük önbellekler (Xcode DerivedData > 30 GB, ~/.gradle/caches > 20 GB, ~/.npm/_cacache > 10 GB) — derleme
     sürmüyorsa.
  7. Asılı ajan süreçleri: 24 saatten uzun çalışan ve çıktısı 6 saattir değişmeyen, kilitsiz kayıtlı ajan → SIGTERM.
Dokunulmayanlar: kilitli ya da çalışan ajanların görev/çıktı/klasörleri, proje klasörlerinin kendisi, kullanıcı dosyaları,
Google Drive (CloudStorage), sembolik bağlar, Claude oturum kayıtları (jsonl)."""
import argparse, json, os, re, shutil, signal, subprocess, sys, time
from pathlib import Path

S = Path(__file__).resolve().parent
sys.path.insert(0, str(S))
import ajan_kayit

EV = Path.home()
GUN = 86400
COP = EV / ".Trash"
YENIDEN_URETILIR = ("node_modules", "Pods", ".expo", ".gradle", ".next")
YENIDEN_URETILIR_YOL = ("android/app/build", "ios/build")
ONBELLEKLER = [(EV / "Library/Developer/Xcode/DerivedData", 30), (EV / ".gradle/caches", 20), (EV / ".npm/_cacache", 10)]


def _yas(p):
    try: return time.time() - p.lstat().st_mtime
    except OSError: return 0


def _boyut(p):
    try:
        r = subprocess.run(["du", "-sk", str(p)], capture_output=True, text=True, timeout=600)
        return int(r.stdout.split()[0]) * 1024
    except Exception: return 0


def _gb(b): return f"{b / 1e9:.1f} GB" if b >= 1e9 else f"{b / 1e6:.0f} MB"


def _guvenli(p):
    """Drive, sembolik bağ ve ev dizini dışındaki (ör. sistem) yollara asla dokunma."""
    s = str(p)
    if "CloudStorage" in s or "GoogleDrive" in s or p.is_symlink(): return False
    return s.startswith(("/tmp/", "/private/tmp/", str(EV) + "/"))


def korunanlar():
    """Kilitli ya da hâlâ çalışan ajanların görev, çıktı dosyaları ve çalışma klasörleri + tüm kayıtlı çıktılar."""
    korunan, klasorler, kayitli_cikti = set(), set(), set()
    for x in ajan_kayit.liste_al():
        if x.get("cikti"): kayitli_cikti.add(str(Path(x["cikti"]).resolve()))
        if x.get("kilitli") or x.get("bitis") is None:
            for alan in ("gorev", "cikti"):
                if x.get(alan): korunan.add(str(Path(x[alan]).resolve()))
            if x.get("klasor"): klasorler.add(str(Path(x["klasor"]).resolve()))
    # servisin henüz işlemediği yeni kayıtlar (ajanlar/<pid>.json)
    for f in (S / "ajanlar").glob("*.json"):
        try:
            a = json.loads(f.read_text())
            for alan in ("gorev", "cikti"):
                if a.get(alan): korunan.add(str(Path(a[alan]).resolve()))
            if a.get("klasor"): klasorler.add(str(Path(a["klasor"]).resolve()))
        except Exception: pass
    return korunan, klasorler, kayitli_cikti


def calisan_klasorler():
    """Şu an çalışan claude/derleme süreçlerinin çalışma klasörleri (lsof cwd)."""
    try:
        r = subprocess.run(["lsof", "-a", "-d", "cwd", "-c", "claude", "-c", "node", "-c", "xcodebuild", "-c", "java",
                            "-c", "gradle", "-Fn"], capture_output=True, text=True, timeout=60)
        return {l[1:] for l in r.stdout.splitlines() if l.startswith("n/")}
    except Exception: return set()


def derleme_suruyor():
    r = subprocess.run(["pgrep", "-f", "xcodebuild|GradleDaemon|gradlew|fastlane"], capture_output=True)
    return r.returncode == 0


def adaylar():
    korunan, ajan_klasor, kayitli_cikti = korunanlar()
    sec = []   # (yol, neden)

    def ekle(p, neden):
        if _guvenli(p) and str(p.resolve()) not in korunan: sec.append((p, neden))

    # 1. /tmp geçici görev dosyaları (yalnız kullanıcının kendi dosyaları, en üst düzey)
    for p in Path("/private/tmp").iterdir():
        try:
            if p.is_symlink() or p.lstat().st_uid != os.getuid() or _yas(p) < 3 * GUN: continue
        except OSError: continue
        # .md görevleri + pasam-* geçici klasörleri; durum dosyalarına (/tmp/pasam-el-sahip gibi) dokunma
        if (p.is_file() and (p.suffix == ".md" or (p.suffix == ".txt" and "gorev" in p.name))) or \
                (p.is_dir() and p.name.startswith(("pasam-", "pasam_"))):
            ekle(p, "eski geçici görev dosyası (/tmp)")
    # 2. eski görev dosyaları
    for d, desen in ((S / "ajanlar", "*.md"), (S / "ajanlar", "*.txt"), (S / "ajanlar" / "gorevler", "*"),
                     (S / "md_gorevler", "*")):
        if d.is_dir():
            for p in d.glob(desen):
                if p.is_file() and _yas(p) > 7 * GUN: ekle(p, "eski ajan görev dosyası")
    # 3. sahipsiz ajan çıktıları
    for p in (S / "ajanlar" / "cikti").glob("*"):
        if p.is_file() and _yas(p) > 7 * GUN and str(p.resolve()) not in kayitli_cikti:
            ekle(p, "sahipsiz eski ajan çıktısı")
    # 4. gece bakımı dökümleri
    for p in (S / "rutin" / "gece").glob("*"):
        if _yas(p) > 7 * GUN: ekle(p, "eski gece bakımı dökümü")
    # 5. ajan çalışma kopyaları (*.noindex)
    meşgul = calisan_klasorler() | ajan_klasor
    for kopya in sorted((EV / "Projects").glob("*.noindex")):
        if not kopya.is_dir() or kopya.is_symlink(): continue
        if any(m == str(kopya) or m.startswith(str(kopya) + "/") for m in meşgul): continue
        git_idx = kopya / ".git" / "index"
        son = min(_yas(kopya), _yas(git_idx) if git_idx.exists() else _yas(kopya))   # en son ne zaman değişti
        if son < 3 * GUN: continue
        for kok, dizinler, _ in os.walk(kopya, followlinks=False):
            derinlik = kok[len(str(kopya)):].count(os.sep)
            for dd in list(dizinler):
                tam = Path(kok) / dd
                goreli = str(tam.relative_to(kopya))
                if dd in YENIDEN_URETILIR or any(goreli.endswith(y) for y in YENIDEN_URETILIR_YOL):
                    if not tam.is_symlink(): ekle(tam, f"ajan çalışma kopyası artığı ({kopya.name})")
                    dizinler.remove(dd)
                elif dd == ".git" or derinlik >= 4:
                    dizinler.remove(dd)
    # 6. büyük önbellekler
    if not derleme_suruyor():
        for p, sinir_gb in ONBELLEKLER:
            if p.is_dir() and not p.is_symlink():
                b = _boyut(p)
                if b > sinir_gb * 1e9: sec.append((p, f"büyük önbellek ({_gb(b)} > {sinir_gb} GB)"))
    return sec


def asili_ajanlar():
    out = []
    for x in ajan_kayit.liste_al():
        pid = x.get("pid")
        if x.get("bitis") is not None or x.get("kilitli") or not pid: continue
        try: os.kill(pid, 0)
        except OSError: continue
        c = Path(x.get("cikti") or "")
        if time.time() - (x.get("basla") or time.time()) > GUN and (not c.exists() or _yas(c) > 6 * 3600):
            # pid gerçekten o ajan mı (pid yeniden kullanılmış olabilir)?
            r = subprocess.run(["ps", "-o", "command=", "-p", str(pid)], capture_output=True, text=True)
            if re.match(r"^(\S*/)?claude -p ", r.stdout.strip()) and "stream-json" not in r.stdout:
                out.append((pid, x.get("ad") or "ajan"))
    return out


def calistir(kuru=False):
    sec = adaylar()
    hedef = COP / f"pasam-gece-temizlik-{time.strftime('%Y%m%d-%H%M')}"
    tasinan, boyut, hatalar = [], 0, 0
    for p, neden in sec:
        if kuru:
            tasinan.append((p, neden)); continue
        try:
            b = _boyut(p) if p.is_dir() else p.lstat().st_size
            hedef.mkdir(parents=True, exist_ok=True)
            ad = str(p).replace(str(EV), "~").strip("/").replace("/", "_")[:200]
            shutil.move(str(p), str(hedef / ad))
            tasinan.append((p, neden)); boyut += b
        except Exception as e:
            hatalar += 1; print(f"taşınamadı: {p} ({e})", file=sys.stderr)
    if tasinan and not kuru:
        (hedef / "_liste.txt").write_text("\n".join(f"{p}\t{n}" for p, n in tasinan) + "\n")
    durdurulan = []
    for pid, ad in asili_ajanlar():
        if not kuru:
            try: os.kill(pid, signal.SIGTERM)
            except OSError: continue
        durdurulan.append(ad)
    gruplar = {}
    for _, n in tasinan: gruplar[re.sub(r" \(.*\)$", "", n)] = gruplar.get(re.sub(r" \(.*\)$", "", n), 0) + 1
    ozet = (", ".join(f"{k}: {v}" for k, v in gruplar.items()) or "taşınacak artık yok")
    if not kuru and boyut: ozet += f"; toplam {_gb(boyut)} Çöp Kutusu'na"
    if durdurulan: ozet += f"; asılı ajan {'durdurulacak' if kuru else 'durduruldu'}: {', '.join(durdurulan)}"
    if hatalar: ozet += f"; {hatalar} öğe taşınamadı"
    return ozet, tasinan


if __name__ == "__main__":
    a = argparse.ArgumentParser(); a.add_argument("--kuru", action="store_true"); a.add_argument("--ayrinti", action="store_true")
    g = a.parse_args()
    ozet, liste = calistir(g.kuru)
    if g.ayrinti or g.kuru:
        for p, n in liste: print(f"  {p}  [{n}]")
    print(("KURU: " if g.kuru else "") + ozet)
