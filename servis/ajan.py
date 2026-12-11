#!/usr/bin/env python3
"""Paşam'ın arka plan ajanı başlatıcısı.
kullanım: ajan.py "<kısa ad>" <çalışma klasörü> <görev dosyası> [--model M] [--efor E] [--devam] [--surdur] [--kilitli]
  --sessiz: bitince Paşam tur açıp konuşmaz (gece bakımı gibi rutinler); iş defterine yine yazılır.
  --kilitli: kalıcı ajan; biten ajanlar 6 saat kullanılmazsa otomatik silinir (Çöp Kutusu), kilitli olan kalır (kullanıcı kilidi listeden açabilir).
  --devam: aynı klasördeki son ajan konuşmasını sürdürür (claude --continue).
  --surdur: aynı adlı son ajanın konuşmasını sürdürür (yoksa yeni ajan açar; klasörü o ajanınki olur).
  --oturum <kimlik>: belirli bir konuşmayı sürdürür (o oturumun hâlâ çalışan süreci varsa düzgünce durdurulup
    "yerine geçildi" diye işaretlenir; eski çalışma için "ajanı bitti" turu açılmaz, elle kill gerekmez).  --konu "...": listede görünecek kısa konu.
  ajan.py --son [saat]: son ajanlar (varsayılan 24 saat, en çok 15): ad, klasör, son kullanım, durum, bağlam, oturum, konu.
Ajanı ayrı süreç olarak başlatır, servis/ajanlar/<pid>.json'a kaydeder: Paşam durumunu izler,
bitince çıktıyı özetleyip kullanıcıya haber verir."""
import argparse, json, os, re, subprocess, sys, time, uuid
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
from yasak import YASAK_KOMUTLAR
import ajan_kayit

S = Path(__file__).resolve().parent

if len(sys.argv) > 1 and sys.argv[1] == "--son":
    # Paşam yeni ajan açmadan önce bakar: aynı konunun ajanı yakın zamanda çalıştıysa onu sürdürür
    saat = float(sys.argv[2]) if len(sys.argv) > 2 else 24
    sinir = time.time() - saat * 3600
    satirlar = [x for x in ajan_kayit.ozet_liste() + ajan_kayit.ozet_liste(arsiv=True) if x["son"] >= sinir]
    if not satirlar: print(f"son {saat:g} saatte ajan yok")
    for x in sorted(satirlar, key=lambda x: -x["son"])[:15]:
        k = next((a for a in ajan_kayit.liste_al() if a["id"] == x["id"]), {})
        b = ajan_kayit.baglam(k.get("oturum"))
        once = int((time.time() - x["son"]) / 3600)
        print(f'{x["ad"]} | {x.get("model_efor") or "model ?"} | klasör {k.get("klasor") or "?"} | {once} saat önce | '
              f'{"çalışıyor" if x["aktif"] else "bitti"}{" (arşivde)" if x["arsiv"] else ""} | '
              f'bağlam {f"{b // 1000}k token" if b else "?"} | oturum {k.get("oturum") or "?"} | {(x["konu"] or "")[:100]}')
    sys.exit(0)
a = argparse.ArgumentParser()
a.add_argument("ad"); a.add_argument("klasor"); a.add_argument("gorev")
a.add_argument("--model", default="sonnet"); a.add_argument("--efor", default="medium")
a.add_argument("--devam", action="store_true")
a.add_argument("--oturum", help="belirli bir Claude Code oturumunu sürdür (claude --resume)")
a.add_argument("--surdur", action="store_true", help="aynı adlı son ajanı sürdür")
a.add_argument("--konu", help="listede görünecek kısa konu")
a.add_argument("--kilitli", action="store_true", help="kalıcı ajan: biten ajanlar gibi 6 saat sonra otomatik silinmez")
a.add_argument("--add-dir", action="append", default=[])
a.add_argument("--sessiz", action="store_true", help="bitince Paşam tur açıp konuşmaz (gece bakımı gibi); yalnız iş defterine yazılır")
g = a.parse_args()
klasor = Path(g.klasor).expanduser().resolve()
gorev = Path(g.gorev).expanduser()
if not gorev.is_absolute(): gorev = klasor / gorev
if g.surdur and not g.oturum:
    onceki = ajan_kayit.ada_gore(g.ad)
    if onceki:
        g.oturum = onceki["oturum"]
        if onceki.get("klasor") and Path(onceki["klasor"]) != klasor:
            # --resume yalnız konuşmanın açıldığı klasörde bulur
            print(f"not: '{g.ad}' ajanı {onceki['klasor']} klasöründe çalışmıştı; orada sürdürülüyor")
            klasor = Path(onceki["klasor"])
        print(f"'{g.ad}' adlı son ajan sürdürülüyor (oturum {g.oturum})")
    else:
        print(f"'{g.ad}' adlı önceki ajan yok; yeni ajan açılıyor")
klasor.mkdir(parents=True, exist_ok=True)
# telefondan gelen dosyalar: ajan/oturum bunları okuyabilsin
import yapilandirma
GELEN = [str(yapilandirma.telefondan_gelen_klasoru())]
import platform_uyum
(S / "ajanlar" / "cikti").mkdir(parents=True, exist_ok=True)   # projelerin içine dosya bırakma
cikti = S / "ajanlar" / "cikti" / f"{klasor.name}-{time.strftime('%Y%m%d-%H%M%S')}.txt"
# Her ajana sabit kurallar (Paşam görev metnine yazmayı unutsa da geçerli)
AJAN_KURALLARI = """Paşam asistanının başlattığı bir ajansın; kullanıcı büyük ihtimalle bilgisayar başında değil, sonucu telefondan dinleyecek.
- Öncelik API: işi projenin notlarında yazan yöntemle yap; API (anahtarı .env/.secrets'ta) ya da hazır script varsa onu kullan.
  Tarayıcıya ancak API/script yolu yoksa git.
- Tarayıcı (Claude in Chrome) gerekirse ÖNCE Chrome'u başlat: Bash ile `open -a "Google Chrome"`, sonra `sleep 10` ile bekle,
  ondan sonra Chrome araçlarını kullan. Araç yine "Chrome'a ulaşılamadı" derse 10 sn daha bekleyip bir kez daha dene;
  olmazsa bunu raporla, döngüye girme.
- Gizli bilgi: .env/.secrets/anahtar değerlerini kullanabilirsin ama çıktına, rapora ya da herhangi bir mesaja ASLA yazma (kısmen bile).
- Görevde açıkça izin verilmeyen hiçbir değişikliği yapma (yayınlama, gönderme, silme, bütçe/ayar değiştirme, deploy).
- Mac ekranında fare/klavye gerekirse cliclick yerine {FARE} kullan (aynı argümanlar,
  ör. fare c:640,400 / fare t:"metin" kp:return): kullanıcı ekranda Paşam'ın elini görür, ekranı kimin kullandığını anlar.
- Başka ajanların bitmesini BEKLEME, bekleme döngüsüne girme: aynı dosyada başka ajan çalışıyor olabilir; dosyayı yazmadan hemen önce güncel hâlini oku, küçük hedefli düzenleme yap, başkasının değişikliğini ezme."""
AJAN_KURALLARI = AJAN_KURALLARI.replace("{FARE}", str(S / "fare"))

# Projede, masaüstündeki bir Claude Code oturumu gibi çalışır: projenin CLAUDE.md'si, notları, becerileri (skill),
# .env/.secrets dosyaları (API anahtarları) ve gerekirse kullanıcının Chrome'u (Claude in Chrome) elinin altında.
komut = [platform_uyum.CLAUDE, "-p", gorev.read_text(), "--model", g.model, "--effort", g.efor,
         "--permission-mode", "acceptEdits", "--chrome",
         "--allowedTools", "Bash", "Read", "Edit", "Write", "Glob", "Grep", "WebFetch", "WebSearch", "Skill",
         "mcp__claude-in-chrome", "mcp__claude_ai_higgsfield",
         "--append-system-prompt", AJAN_KURALLARI,
         "--disallowedTools", *YASAK_KOMUTLAR,
         "--add-dir", str(klasor), str(S / "ekran"), "/tmp", "/private/tmp", *GELEN,
         *[str(Path(d).expanduser()) for d in g.add_dir]]
# Oturum kimliği kayda yazılır: Paşam ajanın canlı akışını/geçmişini Claude'un konuşma kaydından gösterir
oturum = g.oturum
if not oturum and g.devam:
    # --continue'nun yaptığı gibi bu klasörün en son oturumunu bul (kimliği bilinsin diye --resume ile)
    d = Path.home() / ".claude" / "projects" / re.sub(r"[^A-Za-z0-9]", "-", str(klasor))
    son = max(d.glob("*.jsonl"), key=lambda f: f.stat().st_mtime, default=None) if d.is_dir() else None
    if son: oturum = son.stem
    else: komut.append("--continue")
if oturum:
    komut += ["--resume", oturum]
elif not g.devam:
    oturum = str(uuid.uuid4())
    komut += ["--session-id", oturum]
# Ortam: arka plan alt ajanlarını cevap bittikten sonra kapatma (varsayılan 10 dk sonra öldürülüyordu);
# bağlamı ~400 bin tokende sıkıştır (Claude Code belgesi: CLAUDE_CODE_AUTO_COMPACT_WINDOW).
ORTAM = {**os.environ, "CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS": "0", "CLAUDE_CODE_AUTO_COMPACT_WINDOW": "400000",
         # düz "cliclick" de servis/fare sarmalayıcısına gitsin (ekranda Paşam'ın eli görünür)
         "PATH": f"{S / 'el-yol'}{os.pathsep}{os.environ.get('PATH', '')}"}
# Öncelik: ajan ve bütün alt süreçleri (derleme, Remotion render, npm…) nice 10 ile çalışır; Paşam'ın sesi
# (yerel TTS, CPU'da) yük altında 25-75 sn gecikiyordu. nice kalıtsaldır; taskpolicy/background kullanılmadı
# (E çekirdeğe itip derlemeleri aşırı yavaşlatır). Mutlak 10'a çeker, iç içe ajanda 20'ye kaymaz.
AJAN_NICE = 10


def _dusuk_oncelik():
    try: os.setpriority(os.PRIO_PROCESS, 0, max(os.getpriority(os.PRIO_PROCESS, 0), AJAN_NICE))
    except OSError: pass


if oturum and not os.environ.get("PASAM_KURU"):
    dur = ajan_kayit.yerine_gec(oturum)
    if dur: print(f"aynı oturumun çalışan süreci durduruldu (yerine geçildi): {dur}")
p = platform_uyum.ayrik_baslat(komut, cwd=klasor, stdout=open(cikti, "w"), stderr=subprocess.STDOUT,
                     stdin=subprocess.DEVNULL, env=ORTAM, **({} if platform_uyum.WINDOWS else {'preexec_fn': _dusuk_oncelik}))
# ajan çalışırken bilgisayar uyumasın (bitince kendiliğinden kalkar)
platform_uyum.uyanik_tut(pid=p.pid)
(S / "ajanlar").mkdir(exist_ok=True)
(S / "ajanlar" / f"{p.pid}.json").write_text(json.dumps(
    {"pid": p.pid, "ad": g.ad, "cikti": str(cikti), "klasor": str(klasor), "basla": int(time.time()), "oturum": oturum, "gorev": str(gorev),
     "beyin": os.environ.get("PASAM_BEYIN"), "model": g.model, "efor": g.efor, **({"konu": g.konu} if g.konu else {}), **({"kilitli": True} if g.kilitli else {}), **({"sessiz": True} if g.sessiz else {})},
    ensure_ascii=False))
print(f"ajan başladı: {g.ad} pid={p.pid} model={g.model} efor={g.efor} çıktı={cikti}")
print("Bitince Paşam servisi kendisi haber verecek; beklemene ya da yoklamana gerek yok.")
