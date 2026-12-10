#!/usr/bin/env python3
"""Paşam'ın video/ses araçları (ffmpeg). Mac ve Windows'ta aynı.
Çıktı belirtilmezse girişin yanına "<ad>-<iş>.<uzantı>" yazılır; sonda çıktı yolu basılır
(telefona göndermek için: medya.py <çıktı>).

  video.py bilgi <dosya>                                   süre, çözünürlük, ses var mı
  video.py kes <giriş> <başla> <bitir> [-o çıktı]          ör. kes a.mp4 00:01:10 00:01:45 (ya da saniye: 70 105)
  video.py birlestir <d1> <d2> [...] [-o çıktı]            hepsini ilkinin boyutuna getirip uç uca ekler
  video.py altyazi <video> <altyazı.srt|.vtt> [-o çıktı]    altyazıyı görüntüye gömer
  video.py muzik <video> <müzik> [--seviye 0.25] [--orijinal 1.0] [-o çıktı]
                                                            arka plan müziği (döngülü, sonda 2 sn kısılır)
  video.py boyut <giriş> <en> <boy> [--kirp] [-o çıktı]    ör. 1080 1920 (dikey). --kirp: doldur ve kırp;
                                                            yoksa siyah boşlukla sığdırır
  video.py cevir <giriş> <çıktı.uzantı>                     mp4, webm, mov, gif, mp3, m4a, wav…
  video.py sikistir <giriş> [--kalite 28] [-o çıktı]       H.264, web/telefon için küçültür
  video.py kare <video> <saniye> [-o kare.jpg]             tek kare (kapak/önizleme)
  video.py sessiz <giriş> [-o çıktı]                        sesi kaldırır
  video.py ekran [-o çıktı.png]                             ekran görüntüsü (Mac: ekran.sh, Windows: ekran.py)"""
import argparse, json, shutil, subprocess, sys, tempfile
from pathlib import Path

KOK = Path(__file__).resolve().parent
FF = shutil.which("ffmpeg") or "ffmpeg"
FP = shutil.which("ffprobe") or "ffprobe"


def calistir(arg, cwd=None):
    r = subprocess.run([FF, "-y", "-hide_banner", "-loglevel", "error", *arg], cwd=cwd, capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit("ffmpeg hatası: " + (r.stderr.strip()[-800:] or "bilinmiyor"))


def filtre_var(ad):
    r = subprocess.run([FF, "-hide_banner", "-filters"], capture_output=True, text=True)
    return any(s.split()[1:2] == [ad] for s in r.stdout.splitlines() if len(s.split()) > 1)


def bilgi(yol):
    r = subprocess.run([FP, "-v", "error", "-show_entries", "format=duration:stream=codec_type,width,height,r_frame_rate",
                        "-of", "json", str(yol)], capture_output=True, text=True)
    if r.returncode != 0: sys.exit(f"okunamadı: {yol}")
    j = json.loads(r.stdout)
    v = next((s for s in j.get("streams", []) if s.get("codec_type") == "video"), None)
    a = any(s.get("codec_type") == "audio" for s in j.get("streams", []))
    return {"sure": round(float(j.get("format", {}).get("duration") or 0), 2),
            "en": v and v.get("width"), "boy": v and v.get("height"), "ses": a}


def cikti(giris, ek, uzanti=None, o=None):
    if o: return Path(o).expanduser().resolve()
    g = Path(giris).expanduser().resolve()
    return g.with_name(f"{g.stem}-{ek}{uzanti or g.suffix}")


def bitti(yol):
    print(f"çıktı: {yol}")


def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument("is_")
    a.add_argument("dosyalar", nargs="*")
    a.add_argument("-o", "--cikti")
    a.add_argument("--seviye", type=float, default=0.25)
    a.add_argument("--orijinal", type=float, default=1.0)
    a.add_argument("--kirp", action="store_true")
    a.add_argument("--kalite", type=int, default=28)
    g = a.parse_args()
    d, is_ = g.dosyalar, g.is_
    H264 = ["-c:v", "libx264", "-preset", "medium", "-crf", "20", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "160k",
            "-movflags", "+faststart"]

    if is_ == "bilgi":
        print(json.dumps(bilgi(d[0]), ensure_ascii=False))
    elif is_ == "kes":
        giris, bas, son = d[0], d[1], d[2]
        c = cikti(giris, "kesit", o=g.cikti)
        calistir(["-i", giris, "-ss", bas, "-to", son, *H264, str(c)])   # yeniden kodlar: kesim kareye tam oturur
        bitti(c)
    elif is_ == "birlestir":
        if len(d) < 2: sys.exit("en az iki dosya ver")
        b0 = bilgi(d[0]); en, boy = b0["en"] or 1280, b0["boy"] or 720
        girisler, parca = [], []
        for i, f in enumerate(d):
            girisler += ["-i", f]
            parca.append(f"[{i}:v]scale={en}:{boy}:force_original_aspect_ratio=decrease,pad={en}:{boy}:(ow-iw)/2:(oh-ih)/2,"
                         f"setsar=1,fps=30,format=yuv420p[v{i}]")
        bilgiler = [bilgi(f) for f in d]
        sesli = any(b["ses"] for b in bilgiler)      # sesi olmayan parçaya sessizlik eklenir
        for i, b in enumerate(bilgiler):
            if not sesli: break
            parca.append(f"[{i}:a]aresample=48000,aformat=channel_layouts=stereo[a{i}]" if b["ses"] else
                         f"anullsrc=r=48000:cl=stereo,atrim=0:{b['sure']}[a{i}]")
        akis = "".join(f"[v{i}]" + (f"[a{i}]" if sesli else "") for i in range(len(d)))
        parca.append(f"{akis}concat=n={len(d)}:v=1:a={1 if sesli else 0}[v]" + ("[a]" if sesli else ""))
        c = cikti(d[0], "birlesik", ".mp4", g.cikti)
        calistir([*girisler, "-filter_complex", ";".join(parca), "-map", "[v]", *(["-map", "[a]"] if sesli else []), *H264, str(c)])
        bitti(c)
    elif is_ == "altyazi":
        video, alt = Path(d[0]).resolve(), Path(d[1]).resolve()
        c = cikti(video, "altyazili", ".mp4", g.cikti)
        if filtre_var("subtitles"):
            # altyazı yolu filtre içinde kaçış derdi çıkarmasın (Windows'ta C:\…): geçici klasöre kopyala, göreli ver
            with tempfile.TemporaryDirectory() as t:
                shutil.copy(alt, Path(t) / ("a" + alt.suffix.lower()))
                calistir(["-i", str(video), "-vf", f"subtitles=filename=a{alt.suffix.lower()}:force_style='FontSize=18,Outline=2'",
                          *H264, str(c)], cwd=t)
        else:
            # bu ffmpeg libass'sız (ör. Homebrew'un varsayılanı): altyazı görüntüye gömülemez, ayrı iz olarak eklenir
            calistir(["-i", str(video), "-i", str(alt), "-map", "0", "-map", "1", "-c:v", "copy", "-c:a", "copy",
                      "-c:s", "mov_text", "-metadata:s:s:0", "language=tur", str(c)])
            print("not: bu ffmpeg'de altyazı gömme (libass) yok; altyazı videoya ayrı iz olarak eklendi "
                  "(oynatıcıda altyazıyı açınca görünür).")
        bitti(c)
    elif is_ == "muzik":
        video, muzik = d[0], d[1]
        b = bilgi(video); sure = b["sure"] or 0
        c = cikti(video, "muzikli", ".mp4", g.cikti)
        sonu = max(sure - 2, 0)
        m = f"[1:a]volume={g.seviye},afade=t=out:st={sonu}:d=2[m]"
        if b["ses"]:
            f = f"{m};[0:a]volume={g.orijinal}[o];[o][m]amix=inputs=2:duration=first:dropout_transition=0[a]"
        else:
            f = f"{m};[m]atrim=0:{sure}[a]"
        calistir(["-i", video, "-stream_loop", "-1", "-i", muzik, "-filter_complex", f, "-map", "0:v", "-map", "[a]",
                  "-c:v", "copy", "-c:a", "aac", "-b:a", "192k", "-shortest", "-movflags", "+faststart", str(c)])
        bitti(c)
    elif is_ == "boyut":
        giris, en, boy = d[0], int(d[1]), int(d[2])
        c = cikti(giris, f"{en}x{boy}" + ("-kirpik" if g.kirp else ""), ".mp4", g.cikti)
        vf = (f"scale={en}:{boy}:force_original_aspect_ratio=increase,crop={en}:{boy}" if g.kirp else
              f"scale={en}:{boy}:force_original_aspect_ratio=decrease,pad={en}:{boy}:(ow-iw)/2:(oh-ih)/2")
        calistir(["-i", giris, "-vf", vf + ",setsar=1", *H264, str(c)])
        bitti(c)
    elif is_ == "cevir":
        giris, hedef = d[0], Path(d[1]).expanduser().resolve()
        uz = hedef.suffix.lower()
        if uz == ".gif":
            calistir(["-i", giris, "-vf", "fps=12,scale=480:-1:flags=lanczos,split[s0][s1];[s0]palettegen[p];[s1][p]paletteuse",
                      str(hedef)])
        elif uz in (".mp3", ".m4a", ".wav", ".aac", ".ogg"):
            calistir(["-i", giris, "-vn", str(hedef)])
        elif uz == ".webm":
            calistir(["-i", giris, "-c:v", "libvpx-vp9", "-crf", "33", "-b:v", "0", "-c:a", "libopus", str(hedef)])
        else:
            calistir(["-i", giris, *H264, str(hedef)])
        bitti(hedef)
    elif is_ == "sikistir":
        giris = d[0]
        c = cikti(giris, "kucuk", ".mp4", g.cikti)
        calistir(["-i", giris, "-vf", "scale='min(1280,iw)':-2", "-c:v", "libx264", "-preset", "slow", "-crf", str(g.kalite),
                  "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "128k", "-movflags", "+faststart", str(c)])
        bitti(c)
    elif is_ == "kare":
        video, sn = d[0], d[1]
        c = cikti(video, "kare", ".jpg", g.cikti)
        calistir(["-ss", sn, "-i", video, "-frames:v", "1", "-q:v", "2", str(c)])
        bitti(c)
    elif is_ == "sessiz":
        giris = d[0]
        c = cikti(giris, "sessiz", o=g.cikti)
        calistir(["-i", giris, "-an", "-c:v", "copy", str(c)])
        bitti(c)
    elif is_ == "ekran":
        if sys.platform == "darwin":
            r = subprocess.run(["/bin/zsh", str(KOK / "ekran.sh")], capture_output=True, text=True)
        else:
            r = subprocess.run([sys.executable, str(KOK / "ekran.py")], capture_output=True, text=True)
        if r.returncode != 0: sys.exit(r.stdout + r.stderr)
        kaynak = KOK / "ekran" / "ekran.png"
        hedef = Path(g.cikti).expanduser().resolve() if g.cikti else kaynak
        if hedef != kaynak: shutil.copy(kaynak, hedef)
        bitti(hedef)
    else:
        sys.exit(f"bilinmeyen iş: {is_}\n\n{__doc__}")


if __name__ == "__main__":
    main()
