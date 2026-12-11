"""Yankı süzgeci: Paşam'ın kendi sesi (TTS) mikrofona karışıp yazıya çevrilen kullanıcı mesajının başına/sonuna
eklenirse (ör. "... bunu yap. Patron mobilde seçenek var") o kısmı ayıklar.

Konusucu her seslendirdiği cümleyi kaydet() ile bildirir; ayikla(metin) son YANKI_SN saniyede okunan cümlelerle
kelime kelime (bulanık) örtüşen baş/son kısmı çıkarır. En az ESIK kelimelik örtüşme gerekir: kullanıcının kendi
söylediği tek tük ortak kelime silinmesin. Metnin tamamı örtüşüyorsa yalnız TAM_ESIK kelimeden uzunsa silinir
(kullanıcı hiç konuşmamış, kayıtta yalnız Paşam'ın sesi var).
"""
import re
import threading
import time
from collections import deque
from difflib import SequenceMatcher

YANKI_SN = 180      # bu kadar saniye içinde okunan cümleler aday
ESIK = 3            # baş/son kırpma için en az bu kadar kelime örtüşmeli
TAM_ESIK = 4        # metnin tamamı yankıysa en az bu kadar kelime olmalı

_okunanlar = deque(maxlen=40)   # (zaman, metin)
_kilit = threading.Lock()

_TR = str.maketrans({"I": "ı", "İ": "i"})
_KELIME = re.compile(r"\w+", re.U)


def kaydet(metin):
    metin = (metin or "").strip()
    if not metin: return
    with _kilit:
        _okunanlar.append((time.time(), metin))


def _kelimeler(metin):
    """[(normal kelime, başlangıç, bitiş)]"""
    return [(m.group().translate(_TR).lower(), m.start(), m.end()) for m in _KELIME.finditer(metin)]


def _esit(a, b):
    if a == b: return True
    if min(len(a), len(b)) < 4: return False
    return SequenceMatcher(None, a, b).ratio() >= 0.8


def _ortusur(parca, okunan):
    """parca (kelime listesi) okunanın içinde art arda (bulanık) geçiyor mu: kelimelerin ≥%80'i, ilk ve son kelime eşit."""
    k = len(parca)
    gerek = max(ESIK, -(-k * 4 // 5))
    for j in range(0, len(okunan) - k + 1):
        if not (_esit(parca[0], okunan[j]) and _esit(parca[-1], okunan[j + k - 1])): continue
        if sum(_esit(parca[i], okunan[j + i]) for i in range(k)) >= gerek: return True
    return False


def ayikla(metin, simdi=None):
    """Dönüş: (temiz metin, ayıklanan kısım ya da "")."""
    if not metin: return metin, ""
    simdi = simdi or time.time()
    with _kilit:
        adaylar = [m for z, m in _okunanlar if simdi - z <= YANKI_SN]
    if not adaylar: return metin, ""
    kel = _kelimeler(metin)
    if len(kel) < ESIK: return metin, ""
    t = [k[0] for k in kel]
    okunan = [k[0] for m in adaylar for k in _kelimeler(m)]   # cümleler art arda: sınırı aşan yankı da yakalanır
    n = len(t)
    # tamamı yankı mı
    if n >= TAM_ESIK and _ortusur(t, okunan):
        return "", metin
    # yankı ayrı bir cümle/söz öbeği olarak gelir: kesim yeri noktalama sınırında olmalı (kullanıcının kendi
    # cümlesinde Paşam'ın kelimelerini tekrarlaması silinmesin)
    def sinir(konum):
        return bool(re.match(r"\s*[.?!,;…:]", metin[konum:])) or bool(re.search(r"[.?!,;…:]\s*$", metin[:konum]))
    # sondan en uzun örtüşme
    son = 0
    for k in range(n - 1, ESIK - 1, -1):
        if sinir(kel[n - k][1]) and _ortusur(t[-k:], okunan): son = k; break
    bas = 0
    for k in range(n - son - 1, ESIK - 1, -1):
        if sinir(kel[k - 1][2]) and _ortusur(t[:k], okunan): bas = k; break
    if not son and not bas: return metin, ""
    i = kel[bas][1] if bas else 0
    j = kel[n - son - 1][2] if son else len(metin)
    temiz = metin[i:j].strip(" ,;:-—…")
    if son and temiz and temiz[-1] not in ".?!": temiz += "." if metin[j:j + 1] in ".?!" else ""
    ayiklanan = " / ".join(x for x in (metin[:i].strip(" ,;:") if bas else "", metin[j:].strip(" .,;:") if son else "") if x)
    return temiz, ayiklanan


if __name__ == "__main__":
    kaydet("Tamam, hallettim. Patron, mobilde seçenek var, bakmak ister misin?")
    for s in ["Şu dosyayı aç ve son değişikliği kontrol et. Patron mobilde seçenek var.",
              "Patron mobilde seçenek var. Bir de hava nasıl?",
              "Mobilde seçenek var mı bak bakalım",
              "Patron mobilde seçenek var",
              "Evet tamam",
              "Hava nasıl bugün İstanbul'da"]:
        print(repr(s), "→", ayikla(s))
