#!/usr/bin/env python3
"""Bir kişiyle son WhatsApp konuşmasını SALT OKUNUR gösterir (mesaj yazmadan önce bağlam için).
kullanım: whatsapp_gecmis.py "<kişi adı | numara>" [--adet N]   (varsayılan 15, en çok 40)
WhatsApp Desktop'un (Mac) yerel veritabanını salt okuma kipinde açar; ekrana dokunmaz, hiçbir şey göndermez.
Kişi bulma whatsapp_taslak.py ile aynı (Mac Kişiler → numara); bulunamazsa sohbet adına (WhatsApp'taki ad) bakar.
GİZLİLİK: mesaj içerikleri yalnız ekrana (stdout) yazılır; hiçbir dosyaya, günlüğe, iş defterine kaydedilmez."""
import argparse, difflib, re, sqlite3, sys, time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from whatsapp_taslak import kisiler_al, kisi_bul, numara_duzelt, sade

DB_ADAYLARI = [Path.home() / "Library/Group Containers/group.net.whatsapp.WhatsApp.shared/ChatStorage.sqlite",
               Path.home() / "Library/Group Containers/group.net.whatsapp.WhatsAppSMB.shared/ChatStorage.sqlite"]
APPLE_EPOK = 978307200   # Core Data tarihleri 2001-01-01'den saniye
MEDYA = {1: "fotoğraf", 2: "video", 3: "sesli mesaj", 4: "kişi kartı", 5: "konum", 7: "bağlantı", 8: "belge",
         11: "GIF", 15: "çıkartma"}


def _db():
    for d in DB_ADAYLARI:
        if d.exists():
            return sqlite3.connect(f"file:{d}?mode=ro", uri=True, timeout=5)
    sys.exit("WhatsApp Desktop veritabanı bulunamadı (WhatsApp Mac uygulaması kurulu ve giriş yapılmış olmalı).")


def _once(t):
    s = time.time() - t
    if s < 3600: return f"{max(1, int(s // 60))} dk önce"
    if s < 86400: return f"{int(s // 3600)} saat önce"
    return f"{int(s // 86400)} gün önce"


def oturum_bul(c, sorgu):
    """(oturum pk, sohbet adı, açıklama) — önce Kişiler'den numara, sonra WhatsApp sohbet adı."""
    numara, kisi_adi, not_ = "", "", ""
    if re.fullmatch(r"[\d\s+()\-]{10,}", sorgu.strip()):
        numara = numara_duzelt(sorgu)
    else:
        try:
            kisi_adi, ham, _ = kisi_bul(sorgu, kisiler_al())
            numara = numara_duzelt(ham)
        except Exception as e:
            not_ = f"Kişiler'e bakılamadı ({e}); sohbet adına göre arandı."
    satirlar = c.execute("SELECT Z_PK, ZCONTACTJID, ZPARTNERNAME, ZLASTMESSAGEDATE FROM ZWACHATSESSION "
                         "WHERE ZSESSIONTYPE = 0 AND IFNULL(ZREMOVED,0) = 0").fetchall()
    if numara:
        for pk, jid, ad, _ in satirlar:
            if (jid or "").split("@")[0] == numara: return pk, ad or kisi_adi, not_
    # sohbet adına göre (LID'li sohbetler numara taşımaz)
    hedefler = [sade(x) for x in (kisi_adi, sorgu) if x]
    en, puan = None, 0.0
    for pk, jid, ad, son in satirlar:
        a = sade(ad)
        if not a: continue
        for q in hedefler:
            p = 3 if a == q else 2.5 if all(w in a.split() for w in q.split()) else difflib.SequenceMatcher(None, q, a).ratio()
            if p > puan or (p == puan and en and (son or 0) > en[3]): en, puan = (pk, jid, ad, son or 0), p
    if en and puan >= 0.8: return en[0], en[2], not_
    return None, kisi_adi, not_


def main():
    a = argparse.ArgumentParser()
    a.add_argument("kisi"); a.add_argument("--adet", type=int, default=15)
    g = a.parse_args()
    adet = max(1, min(g.adet, 40))
    c = _db()
    pk, ad, not_ = oturum_bul(c, g.kisi)
    if not_: print(not_)
    if not pk:
        print(f"'{g.kisi}' ile WhatsApp sohbeti bulunamadı (hiç konuşulmamış olabilir): yeni konuşma gibi yaz.")
        return
    mesajlar = c.execute("SELECT ZISFROMME, ZMESSAGEDATE, ZTEXT, ZMESSAGETYPE FROM ZWAMESSAGE WHERE ZCHATSESSION = ? "
                         "AND ZMESSAGEDATE IS NOT NULL ORDER BY ZMESSAGEDATE DESC LIMIT ?", (pk, adet)).fetchall()
    if not mesajlar:
        print(f"{ad}: sohbette mesaj yok."); return
    son = mesajlar[0][1] + APPLE_EPOK
    print(f"{ad} ile son {len(mesajlar)} mesaj (en son: {_once(son)}, {time.strftime('%d.%m %H:%M', time.localtime(son))}):")
    for benden, t, metin, tur in reversed(mesajlar):
        z = time.strftime("%d.%m %H:%M", time.localtime(t + APPLE_EPOK))
        govde = (metin or "").strip().replace("\n", " ") or f"[{MEDYA.get(tur, 'medya')}]"
        print(f"{z} {'Ben' if benden else ad}: {govde[:300]}")
    saat = (time.time() - son) / 3600
    print("Not: " + ("az önce konuşulmuş, selamlaşmadan konuşmanın devamı gibi yaz." if saat < 6 else
                     "bugün/yakın zamanda konuşulmuş, bağlama uygun yaz." if saat < 72 else
                     "son konuşma eski, kısa bir selamla başlayabilirsin."))


if __name__ == "__main__":
    main()
