# Kafaya dokununca söylenen tepkileri (dokunma.txt) bir kez seslendirip uygulamalara gömülecek dosyalara yazar.
# Eskiden her dokunuşta servis cümleyi o an üretip çalıyordu (gecikmeli); artık mobil ve Mac uygulaması bu
# hazır dosyaları yerelden çalıyor. dokunma.txt değişirse bunu yeniden çalıştırıp iki uygulamayı da yeniden derle:
# Kurulumda araclar/ses_varliklari.py çağırır. Elle (repo kökünden):
#   <Paşam python> araclar/ses_varliklari.py <ses.wav> [--hepsi]
#   ../.venv/bin/python dokunma_sesleri.py            (eksikleri üretir)
#   ../.venv/bin/python dokunma_sesleri.py --zorla=14,72   (yalnız bu numaraları cümle cümle yeniden üretir)
#   ../.venv/bin/python dokunma_sesleri.py --hepsi    (hepsini baştan üretir)
# Çıktı:
#   mobil/assets/dokunma/NNN.m4a + mobil/dokunmaSesleri.ts   (Expo paketine girer)
#   uygulama/dokunma/NNN.m4a + uygulama/dokunma/liste.json  (yap.sh Paşam.app/Contents/Resources/dokunma'ya kopyalar)
# Ses, servisin dokunma yolundakiyle aynı üretilir: pocket-tts (aynı ses, temp, adım), sesli_metin() temizliği,
# cümle sonu kırpma; iyileştirme yok (dokunma "hızlı" yoldu). ayar.json'da robot_ses açıksa efekt de uygulanır.
import ast, json, re, subprocess, sys, tempfile, traceback, wave
from pathlib import Path

import numpy as np

KOK = Path(__file__).resolve().parent
PROJE = KOK.parent
MOBIL = PROJE / "mobil"
MAC = PROJE / "uygulama" / "dokunma"
MOBIL_SES = MOBIL / "assets" / "dokunma"
SR = 24000
import os
_AYAR_YOLU = Path(os.environ.get("PASAM_AYAR_DOSYASI") or KOK / "ayar.json")
AYAR = json.loads(_AYAR_YOLU.read_text()) if _AYAR_YOLU.exists() else {}

# pasam.py'deki seslendirme metni temizliğini (sesli_metin + yardımcıları) olduğu gibi al: servisi import
# etmeden (import edince bağlantılar/iş parçacıkları açılıyor), yalnız bu tanımları çalıştır.
_kaynak = (KOK / "pasam.py").read_text()
_agac = ast.parse(_kaynak)
_ADLAR = {"BIR", "ON", "_OKUNUS", "sayi_yazi", "okunus_cevir", "sesli_metin"}
_parcalar = []
for d in _agac.body:
    if isinstance(d, ast.FunctionDef) and d.name in _ADLAR:
        _parcalar.append(d)
    elif isinstance(d, ast.Assign) and any(isinstance(t, ast.Name) and t.id in _ADLAR for t in d.targets):
        _parcalar.append(d)
_ortam = {"re": re, "json": json, "traceback": traceback, "KOK": KOK}
exec(compile(ast.Module(body=_parcalar, type_ignores=[]), "pasam.py", "exec"), _ortam)
sesli_metin = _ortam["sesli_metin"]


def m4a_yaz(a, yol):
    yol.parent.mkdir(parents=True, exist_ok=True)
    r = subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(SR), "-ac", "1", "-i", "pipe:",
                        "-c:a", "aac", "-b:a", "48k", "-movflags", "+faststart", str(yol)],
                       input=np.clip(a, -1, 1).astype("<f4").tobytes(), capture_output=True)
    if r.returncode != 0:
        raise RuntimeError(r.stderr.decode(errors="ignore"))


def main():
    hepsi = "--hepsi" in sys.argv
    ZORLA = {f"{int(x):03d}.m4a" for a in sys.argv if a.startswith("--zorla=") for x in a[8:].split(",") if x}
    cumleler = [c.strip() for c in (KOK / "dokunma.txt").read_text().splitlines() if c.strip()]
    eski = {}
    try:
        eski = {o["metin"]: o for o in json.loads((MAC / "liste.json").read_text())["tepkiler"]}
    except Exception:
        pass

    model = ses = eos = efekt = None
    liste = []
    for i, metin in enumerate(cumleler):
        ad = f"{i:03d}.m4a"
        e = eski.get(metin)
        if ad not in ZORLA and not hepsi and e and e.get("dosya") == ad and (MOBIL_SES / ad).exists() and (MAC / ad).exists():
            liste.append(e); continue
        if model is None:
            from pocket_tts import TTSModel
            from cumle_sonu import EosKaydi
            model = TTSModel.load_model(config=str(KOK / "pocket-tr.yaml"), temp=0.45, sampler_decode_steps=8)
            ref = Path(os.environ.get("PASAM_SES_DOSYASI") or KOK / "sesler" / f"{AYAR.get('ses', 'varsayilan-erkek')}.wav")
            ses = model.get_state_for_audio_prompt(str(ref if ref.exists() else KOK / "sesler" / "varsayilan-erkek.wav"))
            eos = EosKaydi(model)
            if AYAR.get("robot_ses", "orta"):
                from robotses import RobotSes
                efekt = RobotSes(AYAR.get("robot_ses", "orta"), sr=SR)
        from cumle_sonu import kirp, EOS_SONRASI_KARE
        def uret(m, kirpma=True):
            eos.sifirla()
            a = np.concatenate([p.detach().cpu().numpy().astype(np.float32).reshape(-1)
                                for p in model.generate_audio_stream(ses, sesli_metin(m), frames_after_eos=EOS_SONRASI_KARE)])
            if kirpma:
                try: a = kirp(a, SR, eos.son_eos_sondan_sn())
                except Exception: traceback.print_exc()
            return a
        if ad in ZORLA:
            # kısa cümlelerde cümle sonu kırpması sesi yutuyordu: cümleleri ayrı üretip birleştir, kırpma yok
            ps = [c.strip() for c in re.split(r"(?<=[.!?…])\s+|(?<=^Off,)\s+", metin) if c.strip()]
            a = np.concatenate([x for c in ps for x in (uret(c, False), np.zeros(int(SR * 0.2), np.float32))][:-1])
        else:
            a = uret(metin)
        if efekt is not None: a = efekt.isle(a)
        a = np.concatenate([a, np.zeros(int(SR * 0.5), np.float32)])   # sessizlik payı: oynatıcı "bitti"yi erken verip oturumu kapatınca son hece yutulmasın
        m4a_yaz(a, MOBIL_SES / ad)
        m4a_yaz(a, MAC / ad)
        sure = round(len(a) / SR, 2)
        liste.append({"metin": metin, "dosya": ad, "sure": sure})
        print(f"{ad} {sure:.2f} sn  {metin}", flush=True)

    # artık listede olmayan eski dosyaları temizle
    gecerli = {o["dosya"] for o in liste}
    for klasor in (MOBIL_SES, MAC):
        for f in klasor.glob("*.m4a"):
            if f.name not in gecerli: f.unlink()

    (MAC / "liste.json").write_text(json.dumps({"tepkiler": liste}, ensure_ascii=False, indent=1))
    satirlar = ["// OTOMATİK ÜRETİLDİ: servis/dokunma_sesleri.py (elle düzenleme; dokunma.txt değişince betiği çalıştır)",
                "// Kafaya dokununca yerelden çalınan hazır tepki sesleri.",
                "export const DOKUNMA_SESLERI: { metin: string; ses: number; sure: number }[] = ["]
    for o in liste:
        satirlar.append(f"  {{ metin: {json.dumps(o['metin'], ensure_ascii=False)}, "
                        f"ses: require('./assets/dokunma/{o['dosya']}'), sure: {o['sure']} }},")
    satirlar.append("];\n")
    (MOBIL / "dokunmaSesleri.ts").write_text("\n".join(satirlar))
    print(f"tamam: {len(liste)} tepki", flush=True)


if __name__ == "__main__":
    main()
