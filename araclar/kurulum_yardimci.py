#!/usr/bin/env python3
"""Windows kurulumunun (kur.ps1) Python yardımcıları. PowerShell'den satır içi Python geçirmek tırnak derdi
çıkardığı için bu işler burada. Paşam'ın kendi Python ortamıyla çalışır.
  kurulum_yardimci.py ayar <ayar.json> --model M --efor E --ses S --islem evet|hayir
  kurulum_yardimci.py config <kaynak pasam.config> <hedef pasam.config> ANAHTAR=değer ...
  kurulum_yardimci.py modeller <ses.wav hedefi>        (TTS + faster-whisper + varsayılan ses, resmi depolardan)
  kurulum_yardimci.py three <vendor klasörü>           (three.js, npm paketinin resmi CDN kopyasından, sabit sürüm)"""
import json, os, shlex, shutil, sys, urllib.request
from pathlib import Path

TTS_DEPO = "kaanhgunay/pocket-tts-tr"            # CC-BY-4.0
SES_DEPO, SES_DOSYA = "erkamk/yazgi-tts-1", "samples/male-01-dates.wav"   # Apache-2.0
WHISPER = "large-v3-turbo"                        # faster-whisper → mobiuslabsgmbh/faster-whisper-large-v3-turbo (MIT)
THREE_SURUM = "0.170.0"                           # MIT


def ayar(argv):
    import argparse
    a = argparse.ArgumentParser(); a.add_argument("yol"); a.add_argument("--model", default="")
    a.add_argument("--efor", default=""); a.add_argument("--ses", default="varsayilan-erkek"); a.add_argument("--islem", default="evet")
    g = a.parse_args(argv)
    y = Path(g.yol)
    d = json.loads(y.read_text(encoding="utf-8")) if y.exists() else {}
    # model/efor: pasam.config'te yazılıysa o; değilse kurulum penceresinde seçilen (yoksa sonnet / low) korunur
    for k, v, vars_ in (("model", g.model, "sonnet"), ("efor", g.efor, "low")):
        if v: d[k] = v; d["model_secildi"] = True
        else: d.setdefault(k, vars_)
    d.pop("ajan_model", None)
    d.update({"ses": g.ses, "islem_yetkisi": g.islem == "evet", "robot_ses": d.get("robot_ses"), "ses_iyilestir": False,
              "ortam_dinleme": d.get("ortam_dinleme", False)})
    y.parent.mkdir(parents=True, exist_ok=True)
    y.write_text(json.dumps(d, ensure_ascii=False, indent=2), encoding="utf-8")


def config(argv):
    kaynak, hedef, *ek = argv
    d = {}
    for s in Path(kaynak).read_text(encoding="utf-8").splitlines():
        s = s.strip()
        if not s or s.startswith("#") or "=" not in s: continue
        k, v = s.split("=", 1)
        try: v = shlex.split(v, comments=True)[0] if v.strip() else ""
        except (ValueError, IndexError): v = ""
        d[k.strip()] = v.replace("$HOME", str(Path.home()))
    for e in ek:
        k, _, v = e.partition("="); d[k] = v
    satirlar = ["# kur.ps1 tarafından üretildi; değiştirmek için repodaki pasam.config'i düzenleyip kur.ps1'i yeniden çalıştır"]
    for k in ("CLAUDE_GIRIS", "PASAM_MODEL", "PASAM_EFOR", "PASAM_EV", "PROJELER_KLASORU", "ISLEM_YETKISI", "PASAM_SES",
              "TELEFONDAN_GELEN_KLASOR", "IOS_BUNDLE_ID", "IOS_TAKIM_KIMLIGI", "APNS_ANAHTAR_KIMLIGI", "WHISPER_MODELI",
              "FCM_HIZMET_HESABI", "AKILLI_EV"):
        satirlar.append(f'{k}="{d.get(k, "")}"')
    Path(hedef).write_text("\n".join(satirlar) + "\n", encoding="utf-8")


def modeller(argv):
    from huggingface_hub import hf_hub_download
    hedef = Path(argv[0])
    for f in ("model.safetensors", "tokenizer.model"):
        hf_hub_download(TTS_DEPO, f)
    from faster_whisper import WhisperModel
    WhisperModel(os.environ.get("WHISPER_MODELI") or WHISPER, device="cpu", compute_type="int8")   # indirir ve dener
    hedef.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy(hf_hub_download(SES_DEPO, SES_DOSYA), hedef)
    print("ok")


def three(argv):
    k = Path(argv[0])
    taban = f"https://cdn.jsdelivr.net/npm/three@{THREE_SURUM}"
    for uzak, yerel in (("build/three.module.min.js", "three.module.min.js"),
                        ("examples/jsm/geometries/RoundedBoxGeometry.js", "addons/geometries/RoundedBoxGeometry.js")):
        y = k / yerel
        y.parent.mkdir(parents=True, exist_ok=True)
        with urllib.request.urlopen(f"{taban}/{uzak}", timeout=60) as r:
            y.write_bytes(r.read())
    (k / "LISANS-three.txt").write_text(f"three.js {THREE_SURUM} — MIT lisansı — https://github.com/mrdoob/three.js\n", encoding="utf-8")
    print("ok")


if __name__ == "__main__":
    if len(sys.argv) < 2: sys.exit(__doc__)
    {"ayar": ayar, "config": config, "modeller": modeller, "three": three}[sys.argv[1]](sys.argv[2:])
