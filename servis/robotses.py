# Robot ses efekti: konuşma akışına parça parça (gerçek zamanlı) uygulanır.
#   halka modülasyonu (metalik vızıltı) + geri beslemeli tarak süzgeci (teneke yankı) + hafif bit bozma.
import numpy as np

AYARLAR = {
    "hafif": dict(frekans=40, halka=0.30, gecikme_ms=3.0, geri=0.35, bit=0),
    "orta":  dict(frekans=55, halka=0.55, gecikme_ms=4.0, geri=0.50, bit=8),
    "agir":  dict(frekans=70, halka=0.85, gecikme_ms=5.5, geri=0.62, bit=6),
}


class RobotSes:
    def __init__(self, ayar="orta", sr=24000):
        a = AYARLAR.get(ayar, AYARLAR["orta"]) if isinstance(ayar, str) else ayar
        self.sr, self.a = sr, a
        self.faz = 0.0
        self.D = max(1, int(sr * a["gecikme_ms"] / 1000))
        self.gecmis = np.zeros(self.D, np.float32)   # tarak süzgecinin son D çıkışı

    def isle(self, x):
        a = self.a
        n = len(x)
        t = self.faz + np.arange(n) / self.sr
        self.faz = (self.faz + n / self.sr) % 1.0
        y = x * (1 - a["halka"]) + x * np.sin(2 * np.pi * a["frekans"] * t) * a["halka"] * 1.6
        # geri beslemeli tarak: y[i] += g * y[i-D]  (D'lik dilimlerle vektörel)
        cikis = np.empty(n, np.float32)
        onceki = self.gecmis
        for i in range(0, n, self.D):
            dilim = y[i:i + self.D] + a["geri"] * onceki[:min(self.D, n - i)]
            cikis[i:i + self.D] = dilim
            onceki = np.concatenate([onceki[len(dilim):], dilim]) if len(dilim) < self.D else dilim
        self.gecmis = onceki.astype(np.float32)
        if a["bit"]:
            q = 2 ** (a["bit"] - 1)
            cikis = np.round(cikis * q) / q
        return np.clip(cikis * (1 - a["geri"] * 0.5), -1, 1).astype(np.float32)
