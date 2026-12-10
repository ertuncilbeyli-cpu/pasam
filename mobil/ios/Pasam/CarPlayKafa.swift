// CarPlay ekranı için Paşam'ın kafası: telefondaki Kafa.tsx'in (o da Mac'teki 3B robotun) önden görünüşü.
// CarPlay serbest çizime izin vermez; sesli asistan şablonu (CPVoiceControlTemplate) her durum için
// hareketli bir resim (en çok 150×150 nokta, döngü 0,3–5 sn) alır. Kareleri burada Core Graphics ile üretiyoruz.
import UIKit

enum CarPlayKafa {
  static let boyut = CGSize(width: 150, height: 150)

  static func renk(_ durum: String) -> UIColor {
    switch durum {
    case "dinliyor": return UIColor(red: 0.25, green: 0.85, blue: 1.0, alpha: 1)
    case "dusunuyor": return UIColor(red: 1.0, green: 0.78, blue: 0.15, alpha: 1)
    case "konusuyor": return UIColor(red: 1.0, green: 0.30, blue: 0.12, alpha: 1)
    case "baglaniyor": return UIColor(white: 0.55, alpha: 1)
    default: return UIColor(red: 1.0, green: 0.45, blue: 0.13, alpha: 1)
    }
  }

  // CarPlay bağlanınca resimleri o anda çizmek uzun sürüyor (sahne zaman aşımına düşüyordu): bir kez çizilip saklanır,
  // uygulama açılışında arka planda önceden hazırlanır.
  private static let kilit = NSLock()
  nonisolated(unsafe) private static var animasyonlar: [String: UIImage] = [:]
  nonisolated(unsafe) private static var arkaPlanlar: [String: UIImage] = [:]
  static let durumAdlari = ["baglaniyor", "dinliyor", "dusunuyor", "konusuyor", "bekliyor"]

  static func hazirAnimasyon(_ d: String) -> UIImage {
    kilit.lock(); defer { kilit.unlock() }
    if let r = animasyonlar[d] { return r }
    let r = animasyon(d); animasyonlar[d] = r; return r
  }

  static func hazirArkaPlan(_ d: String, boyut: CGSize) -> UIImage {
    let k = "\(d)-\(Int(boyut.width))x\(Int(boyut.height))"
    kilit.lock(); defer { kilit.unlock() }
    if let r = arkaPlanlar[k] { return r }
    let r = arkaPlan(d, boyut: boyut); arkaPlanlar[k] = r; return r
  }

  /// Uygulama açılışında çağrılır: CarPlay bağlandığında resimler hazır olsun.
  static func onceden() {
    DispatchQueue.global(qos: .utility).async {
      for d in durumAdlari { _ = hazirAnimasyon(d); _ = hazirArkaPlan(d, boyut: CGSize(width: 800, height: 480)) }
    }
  }

  /// Bir durumun döngüsel animasyonu (süre: döngü uzunluğu).
  static func animasyon(_ durum: String) -> UIImage {
    let (kare, sure): (Int, Double) = {
      switch durum {
      case "konusuyor": return (12, 1.6)
      case "dinliyor": return (12, 2.0)
      case "dusunuyor": return (12, 2.0)
      case "baglaniyor": return (8, 2.4)
      default: return (16, 4.8)
      }
    }()
    let resimler = (0..<kare).map { i in ciz(durum, faz: Double(i) / Double(kare)) }
    return UIImage.animatedImage(with: resimler, duration: sure) ?? resimler[0]
  }

  /// iOS 27+: şablonun tamamını kaplayan arka plan (sistem bulanıklaştırır). iOS 26+ tasarımında durum resmi
  /// küçük bir simge olarak gösteriliyor; durumu ekran boyu renkli ışımayla belli ediyoruz.
  static func arkaPlan(_ durum: String, boyut ekran: CGSize) -> UIImage {
    let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true   // sistem zaten bulanıklaştırıyor
    return UIGraphicsImageRenderer(size: ekran, format: f).image { c in
      let g = c.cgContext
      let uzay = CGColorSpaceCreateDeviceRGB()
      let ust = UIColor(red: 0.10, green: 0.11, blue: 0.14, alpha: 1).cgColor
      let alt = UIColor(red: 0.04, green: 0.04, blue: 0.06, alpha: 1).cgColor
      if let gr = CGGradient(colorsSpace: uzay, colors: [ust, alt] as CFArray, locations: [0, 1]) {
        g.drawLinearGradient(gr, start: .zero, end: CGPoint(x: 0, y: ekran.height), options: [])
      }
      // CarPlay arka planı buzlu camla bulanıklaştırıyor: keskin çizim yerine durum renginde geniş bir ışıma.
      // Merkez, şablonun ortadaki küçük durum simgesinin arkası (kenar çubuğu solda ~%12 yer kaplar).
      let m = CGPoint(x: ekran.width * 0.56, y: ekran.height * 0.50)
      for (alfa, yaricap) in [(0.55, ekran.height * 0.55), (0.35, ekran.height * 0.95)] {
        if let isik = CGGradient(colorsSpace: uzay, colors: [renk(durum).withAlphaComponent(alfa).cgColor,
                                                              renk(durum).withAlphaComponent(0).cgColor] as CFArray,
                                 locations: [0, 1]) {
          g.drawRadialGradient(isik, startCenter: m, startRadius: 0, endCenter: m, endRadius: yaricap, options: [])
        }
      }
    }
  }

  /// faz: 0…1 arası döngü konumu
  static func ciz(_ durum: String, faz: Double) -> UIImage {
    let r = UIGraphicsImageRenderer(size: boyut, format: {
      let f = UIGraphicsImageRendererFormat(); f.scale = 2; f.opaque = false; return f
    }())
    return r.image { c in
      let g = c.cgContext
      let t = faz * 2 * .pi
      let renk = renk(durum)
      // CarPlay durum resmini küçük simge boyutuna indiriyor: kafa çerçeveyi doldursun (halka yok, kenar boşluğu az)
      let U: CGFloat = 70                     // sahne birimi
      var cx: CGFloat = 75, cy: CGFloat = 90
      var egim: CGFloat = 0, gozO: CGFloat = 1, gozX: CGFloat = 0, kasAci: CGFloat = 0.38, kasY: CGFloat = 0
      var anten: CGFloat = 1, kirp: CGFloat = 1
      cy += CGFloat(sin(t)) * 2               // havada süzülme

      switch durum {
      case "dinliyor":
        egim = 0.12 + CGFloat(sin(t)) * 0.03; kasAci = 0.12; kasY = 0.07; gozO = 1.1 + 0.15 * CGFloat(abs(sin(t * 2)))
      case "dusunuyor":
        cx += CGFloat(sin(t)) * 3; gozX = CGFloat(sin(t)) * 0.08; kasAci = 0.25 + CGFloat(sin(t * 3)) * 0.12
        anten = 1 + 0.35 * CGFloat(abs(sin(t * 4)))
      case "konusuyor":
        cx += CGFloat(sin(t)) * 2.5; kasAci = 0.45 + 0.1 * CGFloat(sin(t * 4))
      case "baglaniyor":
        gozO = 0.35; kasAci = 0.05; cy += 3
      default:
        egim = CGFloat(sin(t)) * 0.04
        if faz > 0.46 && faz < 0.5 { kirp = 0.12 }   // göz kırpma
      }

      // halka: dinlerken nabız, konuşurken dalga
      if false {   // halkalar küçük simgede okunmuyor; durum rengini arka plan ışıması veriyor
        for k in 0..<2 {
          let p = (faz * (durum == "dinliyor" ? 1 : 2) + Double(k) * 0.5).truncatingRemainder(dividingBy: 1)
          let yr = 52 + CGFloat(p) * 22
          g.setStrokeColor(renk.withAlphaComponent(CGFloat(0.55 * (1 - p))).cgColor)
          g.setLineWidth(3)
          g.strokeEllipse(in: CGRect(x: 75 - yr, y: 84 - yr * 0.92, width: yr * 2, height: yr * 1.84))
        }
      }

      g.saveGState()
      g.translateBy(x: cx, y: cy); g.rotate(by: -egim); g.translateBy(x: -cx, y: -cy)
      func R(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
        CGRect(x: cx + (x - w / 2) * U, y: cy - (y + h / 2) * U, width: w * U, height: h * U)
      }
      func dolu(_ rc: CGRect, _ yaricap: CGFloat, _ r: UIColor) {
        r.setFill(); UIBezierPath(roundedRect: rc, cornerRadius: min(yaricap * U, rc.width / 2, rc.height / 2)).fill()
      }
      // kulaklar
      for x: CGFloat in [-0.88, 0.88] {
        dolu(R(x, 0, 0.16, 0.44), 0.08, UIColor(red: 0.23, green: 0.24, blue: 0.27, alpha: 1))
        dolu(R(x + (x > 0 ? 0.03 : -0.03), 0, 0.09, 0.2), 0.045, renk)
      }
      // anten
      g.setStrokeColor(UIColor(red: 0.29, green: 0.31, blue: 0.35, alpha: 1).cgColor); g.setLineWidth(0.06 * U)
      g.setLineCap(.round)
      g.move(to: CGPoint(x: cx, y: cy - 0.71 * U)); g.addLine(to: CGPoint(x: cx, y: cy - 1.06 * U)); g.strokePath()
      let ar = 0.13 * U * anten
      renk.withAlphaComponent(0.25).setFill()
      g.fillEllipse(in: CGRect(x: cx - ar, y: cy - 1.1 * U - ar, width: ar * 2, height: ar * 2))
      let ai = 0.085 * U * anten
      renk.setFill(); g.fillEllipse(in: CGRect(x: cx - ai, y: cy - 1.1 * U - ai, width: ai * 2, height: ai * 2))
      // gövde (metal degrade)
      let govde = UIBezierPath(roundedRect: R(0, 0, 1.7, 1.35), cornerRadius: 0.32 * U)
      g.saveGState(); govde.addClip()
      let degrade = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
        UIColor(red: 0.36, green: 0.38, blue: 0.42, alpha: 1).cgColor,
        UIColor(red: 0.25, green: 0.27, blue: 0.30, alpha: 1).cgColor,
        UIColor(red: 0.14, green: 0.15, blue: 0.17, alpha: 1).cgColor] as CFArray, locations: [0, 0.45, 1])!
      let gr = R(0, 0, 1.7, 1.35)
      g.drawLinearGradient(degrade, start: CGPoint(x: gr.minX, y: gr.minY), end: CGPoint(x: gr.minX + gr.width * 0.35, y: gr.maxY), options: [])
      g.restoreGState()
      dolu(R(0, 0.69, 0.9, 0.06), 0.03, UIColor(red: 0.34, green: 0.36, blue: 0.40, alpha: 1))
      // yüz camı
      dolu(R(0, -0.02, 1.38, 0.98), 0.22, UIColor(red: 0.04, green: 0.04, blue: 0.05, alpha: 1))
      // gözler
      for x: CGFloat in [-0.32, 0.32] {
        let W = 0.34 * gozO, H = 0.2 * max(0.08, gozO * kirp)
        dolu(R(x + gozX, 0.08, W + 0.1, H + 0.1), 0.12, renk.withAlphaComponent(0.22))
        dolu(R(x + gozX, 0.08, W, H), 0.09, renk)
      }
      // kaşlar
      for (i, x) in [CGFloat(-0.32), 0.32].enumerated() {
        let rc = R(x, 0.34 + kasY, 0.4, 0.07)
        g.saveGState()
        g.translateBy(x: rc.midX, y: rc.midY); g.rotate(by: (i == 0 ? 1 : -1) * kasAci)
        renk.setFill(); UIBezierPath(roundedRect: CGRect(x: -rc.width / 2, y: -rc.height / 2, width: rc.width, height: rc.height), cornerRadius: 1.5).fill()
        g.restoreGState()
      }
      // LED ağız
      let agirlik: [CGFloat] = [0.45, 0.75, 1, 1, 1, 0.75, 0.45]
      for (i, w) in agirlik.enumerated() {
        var h: CGFloat = 1
        let fi = Double(i)
        switch durum {
        case "konusuyor": h = 1 + 5 * w * CGFloat(0.35 + 0.65 * abs(sin(t * 3 + fi * 1.7) * sin(t * 2 + 1)))
        case "dinliyor": h = 1 + 1.6 * w * CGFloat(abs(sin(t * 2 + fi * 0.6)))
        case "dusunuyor": h = 1 + 1.2 * CGFloat(max(0, sin(t * 2 - fi * 0.9)))
        default: break
        }
        let kavis: CGFloat = durum == "bekliyor" ? -0.018 * abs(CGFloat(i) - 3) : 0
        dolu(R((CGFloat(i) - 3) * 0.1, -0.3 + kavis, 0.075, 0.055 * h), 0.02, renk)
      }
      g.restoreGState()
    }
  }

  /// Düğme simgeleri (SF Symbols)
  static func simge(_ ad: String, renk: UIColor = .white) -> UIImage {
    let ayar = UIImage.SymbolConfiguration(pointSize: 30, weight: .semibold)
    return UIImage(systemName: ad, withConfiguration: ayar)?.withTintColor(renk, renderingMode: .alwaysOriginal) ?? UIImage()
  }
}

extension CarPlayKafa {
  /// Test: her durumun karelerini Documents/carplay/ altına PNG olarak yazar (--carplay-dokum).
  static func dokum() {
    guard let belgeler = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
    let dizin = belgeler.appendingPathComponent("carplay")
    try? FileManager.default.createDirectory(at: dizin, withIntermediateDirectories: true)
    for d in ["bekliyor", "dinliyor", "dusunuyor", "konusuyor", "baglaniyor"] {
      for i in 0..<24 {
        let r = ciz(d, faz: Double(i) / 24)
        try? r.pngData()?.write(to: dizin.appendingPathComponent(String(format: "%@_%02d.png", d, i)))
      }
    }
  }
}
