#!/usr/bin/env python3
"""Paşam'ın kalıcı kullanıcı hafızası: servis/hakkimda.md (kişisel; açık kaynak depoya girmez).
Her Paşam turunda sistem istemine yüklenir. Kısa tutulur (~2,5k token); sınır aşılınca gece bakımı özetler.
GİZLİ BİLGİ (anahtar, şifre, jeton, .env değeri, kart/IBAN) yazılmaz: araç reddeder.

kullanım:
  hakkimda.py ekle "<tek satır bilgi>" [--bolum Kim|Çalışma tarzı|Araçlar|Tercihler|Kişiler|Kararlar|Notlar]
      Benzer satır varsa (aynı "konu:" başlığı ya da çok benzer metin) onu GÜNCELLER, yoksa ekler.
  hakkimda.py goster        dosyanın tamamı
  hakkimda.py ara "<kelime>"
  hakkimda.py boyut         karakter / yaklaşık token, sınır durumu"""
import argparse, difflib, re, sys, time
from pathlib import Path
try: import fcntl   # Windows'ta yok: kilit atlanır (tek kullanıcı, nadir çakışma)
except ImportError: fcntl = None

KOK = Path(__file__).resolve().parent
DOSYA = KOK / "hakkimda.md"
ORNEK = KOK / "hakkimda.ornek.md"
KILIT = KOK / ".hakkimda.kilit"
SINIR = 9000            # karakter (~2,5k token)
BOLUMLER = ["Kim", "Çalışma tarzı", "Araçlar", "Tercihler", "Kişiler", "Kararlar", "Notlar"]
GIZLI = re.compile(
    r"(sk-[A-Za-z0-9_-]{10,}|AKIA[0-9A-Z]{12,}|ghp_[A-Za-z0-9]{20,}|xox[abp]-|AIza[0-9A-Za-z_-]{20,}|EAA[A-Za-z0-9]{20,}"
    r"|-----BEGIN|\b(şifre|sifre|parola|password|passwd|token|jeton|api[ _-]?key|secret|anahtar(ı|i)?)\s*[:=]\s*\S+"
    r"|\bTR\d{2}[ ]?(\d{4}[ ]?){5}\d{2}\b|\b(?:\d[ -]?){15,16}\b|(?<![/\w.-])[A-Za-z0-9+=_-]{40,})", re.I)


def _oku():
    if DOSYA.exists(): return DOSYA.read_text()
    if ORNEK.exists(): return ORNEK.read_text()
    return "# Hakkımda (Paşam'ın kalıcı kullanıcı hafızası)\n\n" + "\n\n".join(f"## {b}" for b in BOLUMLER) + "\n"


def metin():
    """Sistem istemine giren içerik (dosya yoksa boş)."""
    try: return DOSYA.read_text().strip()
    except OSError: return ""


def _norm(s):
    return re.sub(r"[^\wçğıöşü ]", " ", s.casefold()).split()


def _baslik(s):
    m = re.match(r"\s*([^:]{2,40}):", s)
    return m.group(1).strip().casefold() if m else None


def ekle(bilgi, bolum="Notlar"):
    bilgi = " ".join(bilgi.split()).lstrip("-• ").strip()
    if not bilgi: return "boş bilgi", False
    if GIZLI.search(bilgi): return "REDDEDİLDİ: gizli bilgi gibi görünüyor (anahtar/şifre/jeton/kart yazılmaz)", False
    bolum = next((b for b in BOLUMLER if b.casefold() == bolum.casefold()), bolum.strip() or "Notlar")
    with open(KILIT, "a") as k:
        fcntl and fcntl.flock(k, fcntl.LOCK_EX)
        satirlar = _oku().splitlines()
        # yinelenen: aynı "konu:" başlığı ya da çok benzer metin → o satırı güncelle
        yeni_b, yeni_k = _baslik(bilgi), " ".join(_norm(bilgi))
        for i, s in enumerate(satirlar):
            if not s.startswith("- "): continue
            eski = s[2:]
            if (yeni_b and _baslik(eski) == yeni_b) or difflib.SequenceMatcher(None, " ".join(_norm(eski)), yeni_k).ratio() > 0.8:
                if eski.strip() == bilgi: return "zaten kayıtlı", True
                satirlar[i] = f"- {bilgi}"
                DOSYA.write_text("\n".join(satirlar).rstrip() + "\n")
                return f"güncellendi (eski: {eski[:80]})" + _sinir_notu(), True
        # bölüme ekle (yoksa bölüm aç)
        bas = next((i for i, s in enumerate(satirlar) if s.strip().casefold() == f"## {bolum}".casefold()), None)
        if bas is None:
            satirlar += ["", f"## {bolum}", f"- {bilgi}"]
        else:
            son = bas + 1
            while son < len(satirlar) and not satirlar[son].startswith("## "): son += 1
            while son > bas + 1 and not satirlar[son - 1].strip(): son -= 1
            satirlar.insert(son, f"- {bilgi}")
        DOSYA.write_text("\n".join(satirlar).rstrip() + "\n")
        return f"eklendi ({bolum})" + _sinir_notu(), True


def _sinir_notu():
    n = len(DOSYA.read_text())
    return f" — UYARI: hakkımda {n} karakter, sınır {SINIR}; gece bakımı özetleyecek" if n > SINIR else ""


def main():
    a = argparse.ArgumentParser(description="Paşam kalıcı kullanıcı hafızası")
    alt = a.add_subparsers(dest="k", required=True)
    e = alt.add_parser("ekle"); e.add_argument("bilgi"); e.add_argument("--bolum", default="Notlar")
    alt.add_parser("goster")
    r = alt.add_parser("ara"); r.add_argument("kelime")
    alt.add_parser("boyut")
    g = a.parse_args()
    if g.k == "ekle":
        sonuc, ok = ekle(g.bilgi, g.bolum); print(sonuc); sys.exit(0 if ok else 1)
    elif g.k == "goster": print(_oku())
    elif g.k == "ara":
        k = g.kelime.casefold()
        print("\n".join(s for s in _oku().splitlines() if k in s.casefold()) or "bulunamadı")
    elif g.k == "boyut":
        n = len(_oku()); print(f"{n} karakter (~{n // 3.6:.0f} token), sınır {SINIR}: {'AŞILDI' if n > SINIR else 'tamam'}")


if __name__ == "__main__":
    main()
