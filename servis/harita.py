#!/usr/bin/env python3
"""Proje haritası: projeler klasöründeki her proje için tek satırlık açıklama (servis/projeler.md).
Paşam bunu sistem talimatına koyar; böylece "X projesi ne?" sorusunda körlemesine dosya aramaz.

YALNIZ KULLANICI İZİN VERİRSE çalışır (kurulum sorar; sonradan "projeleri tara" denince Paşam --izin-ver ile açar).
İzin ve klasör servis/ayar.json'da durur: proje_tarama (true/false), projeler_klasoru.

Gizlilik:
  - Her projede YALNIZ şu dosyalar okunur: CLAUDE.md, AGENTS.md, README.md, readme.md, package.json (ad/açıklama/bağımlılık
    adları) ve üst düzey dosya ADLARI. .env, .secrets, anahtar/sertifika/kimlik dosyaları ASLA açılmaz, adları bile listelenmez.
  - Okunan metindeki anahtar benzeri dizgiler (sk-…, AKIA…, uzun onaltılık/base64) özetten önce silinir.
  - Harita yalnız bu bilgisayarda (servis/projeler.md) durur; hiçbir yere yüklenmez. Özet satırları, Paşam'ın zaten
    kullandığı Claude hesabınla ucuz modelle (haiku) yazılır; istersen ayar.json'da "harita_modeli": "yerel" yap,
    o zaman hiçbir model çağrılmaz, özet dosyalardan kurallarla çıkarılır.

Komutlar:
  harita.py                    izin varsa haritayı üret (yoksa bir şey yapmaz)
  harita.py --izin-ver [--klasor K] [--yerel]   izni aç (klasörü kaydet) ve hemen tara  ← "projeleri tara"
  harita.py --yenile           izin varsa hemen yeniden tara
  harita.py --izni-kaldir      izni kapat, haritayı sil
  harita.py --durum            izin, klasör, son tarama
  harita.py --kuru [--klasor K] hiçbir şey yazmadan/göndermeden hangi klasörlerin hangi dosyalarının okunacağını göster
Haritayı servis 7 günden eskiyse yeni sohbet açılırken kendiliğinden yeniler (izin varsa)."""
import argparse, fnmatch, json, re, subprocess, sys, time
from pathlib import Path

EV = Path.home()
KOK = Path(__file__).resolve().parent
import yapilandirma
CIKTI = KOK / "projeler.md"
AYAR = KOK / "ayar.json"
ATLA = {"yedekler", "node_modules", "Library", "Applications"}
OKUNAN = ("CLAUDE.md", "AGENTS.md", "README.md", "readme.md")
# adı bile listelenmeyen / asla açılmayan dosyalar
GIZLI_DESEN = (".env", ".env.*", "*.env", ".secrets", "secrets*", "*secret*", "*credential*", "*.pem", "*.key", "*.p8",
               "*.p12", "*.pfx", "*.keystore", "*.jks", "id_rsa*", "id_ed25519*", "*.mobileprovision", "*token*",
               "*anahtar*", "*sifre*", "*password*", "service-account*.json", "*hizmet-hesabi*.json",
               "google-services.json", "GoogleService-Info.plist", "*.kdbx")
ANAHTAR_RE = re.compile(r"(sk-[A-Za-z0-9_\-]{16,}|AKIA[0-9A-Z]{16}|gh[pousr]_[A-Za-z0-9]{20,}|xox[abpr]-[A-Za-z0-9\-]{10,}"
                        r"|AIza[0-9A-Za-z_\-]{30,}|eyJ[A-Za-z0-9_\-]{20,}\.[A-Za-z0-9_\-]+|[A-Fa-f0-9]{32,}|[A-Za-z0-9+/=_\-]{40,})")
YENILEME = 7 * 86400


# ---------------------------------------------------------------- izin ve ayar
def _ayar() -> dict:
    try: return json.loads(AYAR.read_text(encoding="utf-8"))
    except Exception: return {}


def _ayar_yaz(**degisen):
    a = _ayar(); a.update(degisen)
    AYAR.write_text(json.dumps(a, ensure_ascii=False, indent=2), encoding="utf-8")


def izin_var() -> bool:
    return _ayar().get("proje_tarama") is True


def klasor() -> Path:
    k = _ayar().get("projeler_klasoru")
    return Path(k).expanduser() if k else yapilandirma.PROJELER


# ---------------------------------------------------------------- okuma
def gizli_mi(ad: str) -> bool:
    a = ad.lower()
    return any(fnmatch.fnmatch(a, d.lower()) for d in GIZLI_DESEN)


def _temizle(metin: str) -> str:
    return ANAHTAR_RE.sub("[gizlendi]", metin)


def okunacaklar(d: Path) -> list:
    """Bu projede açılacak dosyalar (yalnız izinli adlar; sembolik bağ ve gizli adlar hariç)."""
    try: gercek = {p.name for p in d.iterdir()}   # büyük/küçük harf duyarsız disklerde README.md iki kez okunmasın
    except OSError: return []
    return [d / ad for ad in OKUNAN + ("package.json",)
            if ad in gercek and (d / ad).is_file() and not (d / ad).is_symlink() and not gizli_mi(ad)]


def ozet_kaynagi(d: Path) -> str:
    parca = []
    for f in okunacaklar(d):
        if f.name == "package.json":
            try:
                j = json.loads(f.read_text(errors="ignore"))
                parca.append(f"[package.json] name={j.get('name')} description={j.get('description')} "
                             f"deps={list((j.get('dependencies') or {}))[:12]}")
            except Exception:
                pass
        else:
            parca.append(f"[{f.name}]\n" + f.read_text(errors="ignore")[:1500])
    try:
        dosyalar = sorted(p.name for p in d.iterdir() if not p.name.startswith(".") and not gizli_mi(p.name))[:30]
    except OSError:
        dosyalar = []
    parca.append("[dosyalar] " + ", ".join(dosyalar))
    return _temizle("\n".join(parca))[:3000]


def projeler(k: Path) -> list:
    if not k.is_dir(): return []
    return [d for d in sorted(k.iterdir())
            if d.is_dir() and not d.is_symlink() and not d.name.startswith(".") and not d.name.endswith(".noindex")
            and d.name not in ATLA]


def son_degisiklik(d: Path) -> str:
    """Claude Code oturumlarına göre son çalışma tarihi (yoksa klasör tarihi)."""
    anahtar = "-" + str(d).strip("/").replace("/", "-").replace(" ", "-").replace(".", "-")
    en = d.stat().st_mtime
    for kl in (EV / ".claude/projects").glob("*"):
        if kl.name.startswith(anahtar[:60]):
            for j in kl.glob("*.jsonl"):
                en = max(en, j.stat().st_mtime)
    return time.strftime("%d.%m.%Y", time.localtime(en))


# ---------------------------------------------------------------- üretim
def _yerel_satir(d: Path) -> str:
    """Model çağırmadan: package.json açıklaması ya da README/CLAUDE.md'nin ilk anlamlı satırı."""
    pj = d / "package.json"
    if pj in okunacaklar(d):
        try:
            acik = (json.loads(pj.read_text(errors="ignore")).get("description") or "").strip()
            if acik: return f"{d.name} — {_temizle(acik)[:160]}"
        except Exception:
            pass
    for f in okunacaklar(d):
        if f.name == "package.json": continue
        for s in f.read_text(errors="ignore").splitlines():
            s = s.strip().lstrip("#>*- ").strip()
            if len(s) > 15 and not s.startswith(("```", "<", "[!", "!", "http")):
                return f"{d.name} — {_temizle(s)[:160]}"
    tur = "Node/JS projesi" if pj.exists() else ("Python projesi" if any(d.glob("*.py")) else "klasör")
    return f"{d.name} — {tur} (tahmin)"


def uret(yerel=None) -> Path:
    k = klasor(); liste = projeler(k)
    if not liste:
        CIKTI.write_text("", encoding="utf-8"); return CIKTI
    if yerel is None: yerel = _ayar().get("harita_modeli") == "yerel"
    if yerel:
        CIKTI.write_text("\n".join(_yerel_satir(d) for d in liste) + "\n", encoding="utf-8"); return CIKTI
    metin = "\n\n".join(f"### {d.name}\n{ozet_kaynagi(d)}" for d in liste)
    istem = ("Aşağıda kullanıcının proje klasörleri var. Her biri için TEK satır yaz: `klasör adı — ne olduğu (Türkçe, en fazla 20 kelime, "
             "teknoloji ve amaç)`. Emin değilsen klasör adından ve dosyalardan makul tahmin et ve '(tahmin)' ekle. Başka hiçbir şey yazma.\n\n" + metin)
    import platform_uyum
    try:
        r = subprocess.run([platform_uyum.CLAUDE, "-p", "--model", _ayar().get("harita_modeli") or "haiku", "--tools", ""],
                           input=istem, capture_output=True, text=True, encoding="utf-8", cwd=str(EV), timeout=300)
        satirlar = [s.strip("-* `").strip() for s in r.stdout.splitlines() if "—" in s]
    except Exception as e:
        r, satirlar = None, []
        print("harita: model çağrılamadı:", e, flush=True)
    if len(satirlar) < len(liste) // 2:   # model yoksa/başarısızsa kurallarla yerel özet
        print("harita: model özeti alınamadı, yerel özet yazılıyor" + (f" ({(r.stderr or '')[-200:]})" if r else ""), flush=True)
        satirlar = [_yerel_satir(d) for d in liste]
    CIKTI.write_text("\n".join(satirlar) + "\n", encoding="utf-8")
    return CIKTI


def harita_metni() -> str:
    """Sistem talimatı için: açıklamalar + son çalışma tarihleri (izin yoksa kısa not)."""
    if not izin_var():
        return ("(Proje haritası KAPALI: kullanıcı proje taramasına izin vermedi; projeleri kendiliğinden tarama. "
                "Kullanıcı \"projeleri tara\" derse çalıştır: \"" + str(KOK / "harita.py") + "\" --izin-ver "
                "[--klasor <klasör>] — klasörü söylemediyse varsayılanı kullan.)")
    if not CIKTI.exists() or time.time() - CIKTI.stat().st_mtime > YENILEME:
        try: uret()
        except Exception as e: print("harita:", e, flush=True)
    satirlar = CIKTI.read_text(encoding="utf-8").splitlines() if CIKTI.exists() else []
    tarih = {}
    for d in projeler(klasor()):
        try: tarih[d.name.strip()] = son_degisiklik(d)
        except Exception: pass
    cikti = []
    for s in satirlar:
        ad = s.split("—")[0].strip()
        cikti.append(f"- {s}" + (f" (son çalışma {tarih[ad]})" if ad in tarih else ""))
    return "\n".join(cikti) or "(harita boş: klasörde proje yok)"


# ---------------------------------------------------------------- komut satırı
def main(argv=None):
    a = argparse.ArgumentParser(description="Paşam proje haritası (yalnız izinle, yerel)")
    g = a.add_mutually_exclusive_group()
    g.add_argument("--izin-ver", action="store_true"); g.add_argument("--izni-kaldir", action="store_true")
    g.add_argument("--yenile", action="store_true"); g.add_argument("--durum", action="store_true")
    g.add_argument("--kuru", action="store_true")
    a.add_argument("--klasor"); a.add_argument("--yerel", action="store_true", help="model çağırmadan kurallarla özet")
    o = a.parse_args(argv)

    if o.kuru:
        k = Path(o.klasor).expanduser() if o.klasor else klasor()
        print(f"[kuru] izin: {'var' if izin_var() else 'YOK'} · klasör: {k} · hiçbir şey yazılmayacak, hiçbir model çağrılmayacak")
        liste = projeler(k)
        if not liste: print("[kuru] klasör yok ya da boş"); return
        for d in liste:
            okunan = [f.name for f in okunacaklar(d)]
            try: gizli = sorted(p.name for p in d.iterdir() if gizli_mi(p.name))
            except OSError: gizli = []
            print(f"  {d.name}: okunacak → {', '.join(okunan) or '(yalnız dosya adları)'}"
                  + (f"  | atlanacak gizli: {len(gizli)} dosya" if gizli else ""))
        print(f"[kuru] {len(liste)} proje")
        return
    if o.izni_kaldir:
        _ayar_yaz(proje_tarama=False)
        if CIKTI.exists(): CIKTI.unlink()
        print("Proje taraması kapatıldı, harita silindi."); return
    if o.durum:
        print(json.dumps({"izin": izin_var(), "klasor": str(klasor()), "harita": CIKTI.exists(),
                          "son_tarama": time.strftime("%d.%m.%Y %H:%M", time.localtime(CIKTI.stat().st_mtime)) if CIKTI.exists() else None},
                         ensure_ascii=False)); return
    if o.izin_ver:
        degisen = {"proje_tarama": True}
        if o.klasor: degisen["projeler_klasoru"] = str(Path(o.klasor).expanduser())
        _ayar_yaz(**degisen)
    if not izin_var():
        print("Proje taraması kapalı (izin yok). Açmak için: harita.py --izin-ver"); return
    if not klasor().is_dir():
        print(f"Klasör bulunamadı: {klasor()}"); return
    print(uret(yerel=True if o.yerel else None).read_text(encoding="utf-8"))
    print("Harita güncellendi; Paşam yeni sohbette kullanır.")


if __name__ == "__main__":
    main()
