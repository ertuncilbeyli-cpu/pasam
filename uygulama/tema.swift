import AppKit
import SwiftUI

/// "Açık kağıt" teması: Paşam'ın tüm Mac arayüz renkleri tek yerde.
/// Renkler "açık kağıt" tema önerisi görsellerinden alındı.
/// Robot kafası (SceneKit) ve çentik (donanım çentiğiyle birleşen siyah alan) bu temanın dışında.
enum Tema {
    static func hex(_ v: UInt32, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                blue: CGFloat(v & 0xFF) / 255, alpha: a)
    }
    static let zemin = hex(0xF6EEE5)          // ana arka plan (sıcak kağıt)
    static let yuzey = hex(0xFDFBF9)          // kart / Paşam balonu / giriş kutusu
    static let yuzey2 = hex(0xF0E8DC)         // basılı / ikincil zemin, pasif düğme
    static let kenar = hex(0xE6DCCD)          // ince kenar çizgisi
    static let kenarKoyu = hex(0xD8CCBA)      // belirgin kenar
    static let metin = hex(0x2A221E)          // ana yazı (zeminde ~14:1)
    static let metin2 = hex(0x5E554C)         // ikincil yazı (~6.5:1)
    static let metin3 = hex(0x857B70)         // üçüncül yazı, zaman/ipucu (~3.9:1)
    static let vurgu = hex(0xF36318)          // turuncu vurgu: düğme, ikon
    static let vurguMetin = hex(0xB8480C)     // açık zeminde turuncu yazı (~4.9:1)
    static let kullaniciBalon = hex(0xD4500C) // kullanıcı balonu (üstünde beyaz yazı ~4.3:1)
    static let ustuneMetin = NSColor.white    // renkli zeminin üstündeki yazı
    static let basari = hex(0x15803D)
    static let basariAcik = hex(0x22C55E)
    static let hata = hex(0xDC2626)
    static let uyari = hex(0xB45309)
    static let uyariAcik = hex(0xF59E0B)
    static let bilgi = hex(0x2563EB)
    static let mor = hex(0x7C3AED)
    static let golge = NSColor(white: 0, alpha: 0.08)
}

/// SwiftUI karşılıkları (Tema'nın aynası)
enum TR {
    static let zemin = Color(nsColor: Tema.zemin)
    static let yuzey = Color(nsColor: Tema.yuzey)
    static let yuzey2 = Color(nsColor: Tema.yuzey2)
    static let kenar = Color(nsColor: Tema.kenar)
    static let kenarKoyu = Color(nsColor: Tema.kenarKoyu)
    static let metin = Color(nsColor: Tema.metin)
    static let metin2 = Color(nsColor: Tema.metin2)
    static let metin3 = Color(nsColor: Tema.metin3)
    static let vurgu = Color(nsColor: Tema.vurgu)
    static let vurguMetin = Color(nsColor: Tema.vurguMetin)
    static let kullaniciBalon = Color(nsColor: Tema.kullaniciBalon)
    static let ustuneMetin = Color.white
    static let basari = Color(nsColor: Tema.basari)
    static let basariAcik = Color(nsColor: Tema.basariAcik)
    static let hata = Color(nsColor: Tema.hata)
    static let uyari = Color(nsColor: Tema.uyari)
    static let uyariAcik = Color(nsColor: Tema.uyariAcik)
    static let bilgi = Color(nsColor: Tema.bilgi)
    static let mor = Color(nsColor: Tema.mor)
    static let golge = Color(nsColor: Tema.golge)
}
