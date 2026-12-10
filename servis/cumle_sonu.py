"""Cümle sonu temizliği (Pocket TTS).

Sorun: model "cümle bitti" işaretini (EOS) verdikten sonra kısa bir sessizlik bırakıp yeni bir hece
üretmeye başlıyor ("…veririm. de"). Kütüphane EOS'tan sonra 3-5 kare (0,24-0,4 sn) daha ürettiği için
o hecenin başı sese giriyordu. Bazen de EOS kelime bitmeden geliyor; sabit bir yerden kesmek son heceyi
yutar. Bu yüzden: EOS'tan sonra 6 kare üret, EOS'un 0,2 sn öncesinden ileriye doğru ilk gerçek
sessizliği bul, oradan kes, kısa bir sönümle kapat. Sessizlik bulunamazsa sese dokunma (yalnız sönüm).
"""
import numpy as np

KARE_SN = 0.08            # Pocket TTS: 12,5 kare/sn
EOS_SONRASI_KARE = 6      # EOS'tan sonra üretilecek kare (0,48 sn): sessizliği görmeye yeter
MIN_KARE = 6              # kütüphane EOS'u ilk 6 adımda saymıyor
PENCERE_SN = 0.02
ESIK_DB = -50.0
SESSIZ_SN = 0.10          # en az bu kadar sürmeli ki kelime içi kısa duraklama sanılmasın
PAY_SN = 0.06             # kesimi sessizliğin başından biraz sonra yap: son sessiz harfin kuyruğu kalsın
SONUM_SN = 0.03


class EosKaydi:
    """Modelin adım fonksiyonunu sarar; her üretim parçasının (chunk) EOS bilgisini kaydeder."""

    def __init__(self, model):
        self.parcalar = []                     # her parça: [metin adımı, üretim adımları...] için bool listesi
        orj = model._run_flow_lm_and_increment_step

        def sar(*a, **k):
            out, eos = orj(*a, **k)
            if k.get("text_tokens") is not None or not self.parcalar:
                self.parcalar.append([])       # yeni metin parçası başladı
            try: self.parcalar[-1].append(bool(eos.reshape(-1)[0].item()))
            except Exception: self.parcalar[-1].append(False)
            return out, eos

        model._run_flow_lm_and_increment_step = sar

    def sifirla(self):
        self.parcalar = []

    def son_eos_sondan_sn(self):
        """Son parçada EOS'un, üretilen sesin sonundan kaç sn önce olduğu (yoksa None)."""
        if not self.parcalar: return None
        k = self.parcalar[-1]
        j = next((i for i, e in enumerate(k) if e and i >= MIN_KARE), None)
        if j is None: return None
        # k[0] metin adımı; k[i] (i>=1) i-1. üretim adımı. Son adım (break) sese girmez → ses len(k)-2 kare.
        # EOS'lu kare sesin j*0,08. saniyesinde biter (ölçüldü) → sondan (len(k)-2-j) kare.
        return (len(k) - 2 - j) * KARE_SN


def kirp(a, sr, eos_sondan_sn):
    """a: 1-B float32 ses. EOS'un sesin sonundan kaç sn önce olduğu verilir; kırpılmış ses döner."""
    if a.size == 0: return a
    son = a
    if eos_sondan_sn is not None:
        pen = max(1, int(sr * PENCERE_SN))
        n = len(a) // pen
        if n > 0:
            rms = np.sqrt(np.mean(a[:n * pen].reshape(n, pen) ** 2, axis=1) + 1e-12)
            db = 20 * np.log10(rms)
            bas = max(0, int((len(a) / sr - eos_sondan_sn - 0.2) / PENCERE_SN))
            gerek = max(1, int(round(SESSIZ_SN / PENCERE_SN)))
            say = 0
            for i in range(bas, n):
                say = say + 1 if db[i] < ESIK_DB else 0
                if say >= gerek:
                    kes = int(((i - gerek + 1) * PENCERE_SN + PAY_SN) * sr)
                    son = a[:min(len(a), kes)]
                    break
    son = son.copy()
    s = min(len(son), int(sr * SONUM_SN))
    if s > 0: son[-s:] *= np.linspace(1, 0, s, dtype=np.float32)
    return son
