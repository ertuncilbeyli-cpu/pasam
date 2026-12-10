// Canlı Etkinlik (Live Activity) verisi — uygulama ve PasamKontrol (widget) hedeflerinde ortak.
// Servis (servis/canli.py) APNs "liveactivity" push'u ile başlatır/günceller/kapatır; JSON anahtarları
// buradaki alan adlarıyla birebir aynı olmalı. Tarihler Unix saniyesi (Double): ActivityKit'in JSONDecoder'ı
// Date'i 2001 referanslı okuyor, karışmasın diye Date kullanılmıyor.
import ActivityKit
import Foundation

struct PasamEtkinlikAttributes: ActivityAttributes {
  public struct ContentState: Codable, Hashable {
    /// bosta | dinliyor | yaziya | dusunuyor | arac | konusuyor | bitti
    var durum: String
    /// kısa açıklama (ör. "dosya okunuyor", "Bash")
    var aciklama: String
    var ajanSayi: Int
    /// en fazla 3 ajan adı
    var ajanlar: [String]
    var cpu: Int
    var bellek: Int
    /// -1: pil yok (masaüstü Mac)
    var pil: Int
    var sarj: Bool
    /// Mac'in boş disk alanı (GB); -1 ya da yok: bilinmiyor
    var disk: Int?
    var cevrimici: Bool
    /// işin başladığı an (Unix sn)
    var basla: Double
    /// bitti ise toplam süre (sn)
    var sure: Double
  }

  var baslik: String
}

extension PasamEtkinlikAttributes.ContentState {
  var baslaTarihi: Date { Date(timeIntervalSince1970: basla) }
  var bittiMi: Bool { durum == "bitti" }

  var durumYazisi: String {
    switch durum {
    case "dinliyor": return "Dinliyor"
    case "yaziya": return "Sesi yazıya çeviriyor"
    case "dusunuyor": return "Düşünüyor"
    case "arac": return "Araç çalıştırıyor"
    case "konusuyor": return "Konuşuyor"
    case "bitti": return "Bitti"
    default: return ajanSayi > 0 ? "Ajanlar çalışıyor" : "Boşta"
    }
  }

  var simge: String {
    switch durum {
    case "dinliyor": return "mic.fill"
    case "yaziya": return "text.bubble.fill"
    case "dusunuyor": return "brain.head.profile"
    case "arac": return "hammer.fill"
    case "konusuyor": return "waveform"
    case "bitti": return "checkmark.circle.fill"
    default: return ajanSayi > 0 ? "person.2.fill" : "moon.zzz.fill"
    }
  }
}
