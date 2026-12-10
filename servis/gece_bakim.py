#!/usr/bin/env python3
"""Gece bakımı (her gece 03:30, launchd com.pasam.gece-bakim):
  1. gece_temizlik.py: ajan artıklarını Çöp Kutusu'na taşır (kalıcı silme yok), iş defterine tek satır yazar.
  2. Son 24 saatin Paşam konuşmalarını ve ajan çıktılarını kısa bir döküme çıkarır (servis/rutin/gece/, kişisel;
     7 gün sonra temizlik Çöp'e taşır) ve ucuz modelle (sonnet, düşük efor) sessiz bir ajan başlatır: ajan kaçan
     kalıcı bilgiyi HAKKIMDA'ya, kaçan işleri iş defterine işler, bitenleri kapatır, yinelenenleri birleştirir.
     Ajan --sessiz başlar: bitince Paşam gece konuşmaz, yalnız iş defterine yazılır.
kullanım: gece_bakim.py [--kuru] [--saat 24]"""
import argparse, json, subprocess, sys, time
from pathlib import Path

S = Path(__file__).resolve().parent
sys.path.insert(0, str(S))
import gece_temizlik, isler, hakkimda

EV = Path.home()
GECE = S / "rutin" / "gece"
MODEL, EFOR = "claude-sonnet-5-5", "low"


def pasam_kayit_dizini():
    """Paşam beyni ev dizininde çalışır: oturum kayıtları ~/.claude/projects/<ev dizini slug>/*.jsonl"""
    import re
    return EV / ".claude" / "projects" / re.sub(r"[^A-Za-z0-9]", "-", str(EV))


def _metin(c):
    if isinstance(c, str): return c
    if isinstance(c, list): return "\n".join(b.get("text", "") for b in c if isinstance(b, dict) and b.get("type") == "text")
    return ""


def konusma_dokumu(saat=24, sinir=120_000):
    """Son `saat` saatteki kullanıcı/Paşam mesajları (araç çıktıları hariç), en yeniler korunur."""
    from datetime import datetime, timezone
    bas = time.time() - saat * 3600
    satirlar = []
    for f in pasam_kayit_dizini().glob("*.jsonl"):
        if f.stat().st_mtime < bas: continue
        with open(f, errors="ignore") as fp:
            for line in fp:
                if '"text"' not in line and '"content":"' not in line: continue
                try: o = json.loads(line)
                except Exception: continue
                m = o.get("message") or {}
                rol = m.get("role")
                if rol not in ("user", "assistant") or o.get("isSidechain"): continue
                try: t = datetime.fromisoformat(o["timestamp"].replace("Z", "+00:00")).timestamp()
                except Exception: continue
                if t < bas: continue
                yazi = _metin(m.get("content")).strip()
                if not yazi or yazi.startswith("<"): continue
                kim = "KULLANICI" if rol == "user" else "PAŞAM"
                if yazi.startswith("[Sistem notu"): kim = "SİSTEM"
                satirlar.append((t, f"{time.strftime('%d.%m %H:%M', time.localtime(t))} {kim}: {yazi[:1500]}"))
    satirlar.sort()
    metin = "\n\n".join(s for _, s in satirlar)
    return metin[-sinir:]


def ajan_dokumu(saat=24, sinir=60_000):
    bas = time.time() - saat * 3600
    parcalar = []
    for f in sorted((S / "ajanlar" / "cikti").glob("*.txt"), key=lambda f: f.stat().st_mtime):
        if f.stat().st_mtime < bas: continue
        t = f.read_text(errors="ignore").strip()
        if t: parcalar.append(f"=== {f.name}\n{t[-2500:]}")
    return "\n\n".join(parcalar)[-sinir:]


GOREV = """# Paşam gece bakımı ({tarih})
Sen Paşam'ın gece bakım ajanısın. Kullanıcı uyuyor; kimseye mesaj atma, hiçbir şeyi yayınlama/gönderme/silme.
Yalnız şu iki dosyayı araçlarıyla güncelleyeceksin: HAKKIMDA ({kok}/hakkimda.md) ve iş defteri ({kok}/isler.json, YALNIZ
isler.py ile). Başka dosya değiştirme.

Girdiler (son {saat} saat):
- Paşam konuşmaları: {konusma}
- Ajan çıktılarının sonları: {ajanlar}
- Şu anki HAKKIMDA: {kok}/hakkimda.md ({hboyut} karakter, sınır {hsinir})
- Açık işler: python3 {kok}/isler.py acik   ·   son gün: python3 {kok}/isler.py rapor --gun 1

Yapılacaklar:
1. HAKKIMDA: konuşmalarda kullanıcı hakkında KALICI yeni bilgi (kim olduğu, çalışma/düşünce tarzı, kullandığı araçlar,
   tercihleri, kişiler, kalıcı kararlar) varsa ve dosyada yoksa ekle:
   python3 {kok}/hakkimda.py ekle "<tek satır>" --bolum "<Kim|Çalışma tarzı|Araçlar|Tercihler|Kişiler|Kararlar|Notlar>"
   Geçici şeyler (bugünkü iş, tek seferlik istek) HAKKIMDA'ya değil, iş defterine. GİZLİ BİLGİ (anahtar, şifre, jeton,
   .env değeri, kart/IBAN, kimlik no) ASLA yazma. Dosya {hsinir} karakteri aşıyorsa Edit ile özetle: yinelenenleri birleştir,
   eskimiş/çelişenleri güncelle, anlamı kaybetme; başlık yapısını (## bölümler, "- " satırlar) koru.
2. İŞ DEFTERİ: konuşmalarda/ajan çıktılarında yapılmış ya da başlatılmış ama defterde OLMAYAN işleri ekle
   (isler.py ekle "<kısa açıklama>" --proje <proje> --durum bitti|bekliyor|onay). Biten ama hâlâ açık görünenleri kapat
   (isler.py durum <id> bitti), kullanıcı onayı bekleyenleri "onay" yap, aynı işin yinelenen kayıtlarını birleştir
   (isler.py birlestir <kalan> <yinelenen>). Emin olmadığın kaydı kapatma.
3. Sonunda yalnız 2-3 cümlelik düz rapor yaz: kaç bilgi eklendi/güncellendi, kaç iş eklendi/kapandı/birleşti.
"""


def main():
    a = argparse.ArgumentParser(); a.add_argument("--kuru", action="store_true"); a.add_argument("--saat", type=float, default=24)
    g = a.parse_args()
    print(time.strftime("%Y-%m-%d %H:%M"), "gece bakımı başladı", flush=True)
    # 1) temizlik
    try:
        ozet, _ = gece_temizlik.calistir(kuru=g.kuru)
        print("temizlik:", ozet, flush=True)
        if not g.kuru: isler.ekle(f"Gece temizliği: {ozet}", proje="pasam", durum="bitti", kaynak="gece")
    except Exception as e:
        print("temizlik hatası:", e, flush=True)
        if not g.kuru: isler.ekle(f"Gece temizliği hata verdi: {e}", proje="pasam", durum="bekliyor", kaynak="gece")
    # 2) döküm + hafıza/defter ajanı
    GECE.mkdir(parents=True, exist_ok=True)
    tarih = time.strftime("%Y%m%d")
    konusma, ajanlar = GECE / f"{tarih}-konusmalar.txt", GECE / f"{tarih}-ajanlar.txt"
    konusma.write_text(konusma_dokumu(g.saat) or "(konuşma yok)")
    ajanlar.write_text(ajan_dokumu(g.saat) or "(ajan çıktısı yok)")
    gorev = GECE / f"{tarih}-gorev.md"
    gorev.write_text(GOREV.format(tarih=time.strftime("%d.%m.%Y"), kok=S, saat=int(g.saat), konusma=konusma,
                                  ajanlar=ajanlar, hboyut=len(hakkimda.metin()), hsinir=hakkimda.SINIR))
    print(f"döküm: {konusma.stat().st_size} + {ajanlar.stat().st_size} bayt", flush=True)
    if g.kuru:
        print("KURU: ajan başlatılmadı; görev:", gorev); return
    r = subprocess.run([sys.executable, str(S / "ajan.py"), "gece-bakimi", str(S), str(gorev), "--model", MODEL,
                        "--efor", EFOR, "--sessiz", "--konu", "gece bakımı: hafıza + iş defteri", "--add-dir", str(GECE)],
                       capture_output=True, text=True)
    print(r.stdout.strip(), r.stderr.strip(), flush=True)


if __name__ == "__main__":
    main()
