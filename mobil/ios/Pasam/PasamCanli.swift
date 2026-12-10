// Canlı Etkinlik (kilit ekranı + Dynamic Island): ActivityKit push token'larını Mac'teki Paşam servisine bildirir.
// Etkinliği servis yönetir (servis/canli.py): iş başlayınca "push-to-start" ile açar, APNs ile günceller, bitince kapatır.
// Uygulama arkada/kapalıyken de çalışsın diye token'lar JS'e değil doğrudan servise gider:
//   POST https://<adres>/medya/canli?jeton=…  {"tur": "baslat"|"etkinlik"|"bitti"|"ayar", ...}
// Aç/kapa ayarı (varsayılan açık) UserDefaults'ta; uygulamadaki düğme PasamCanliModul.ayarla ile değiştirir.
import ActivityKit
import Foundation
import UIKit

@MainActor
final class PasamCanli {
  static let ortak = PasamCanli()
  private static let anahtar = "pasam_canli_acik"

  var acik: Bool { UserDefaults.standard.object(forKey: Self.anahtar) as? Bool ?? true }

  private var basladi = false
  private var izlenen = Set<String>()
  private var baslatToken: String?
  private var etkinlikTokenlari: [String: String] = [:]   // etkinlik id → push token

  func basla() {
    guard !basladi else { return }
    basladi = true
    NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil,
                                           queue: .main) { _ in
      Task { @MainActor in PasamCanli.ortak.tazele() }
    }
    if #available(iOS 17.2, *) {
      Task { @MainActor in
        for await veri in Activity<PasamEtkinlikAttributes>.pushToStartTokenUpdates {
          let t = Self.hex(veri)
          self.baslatToken = t
          self.bildir(["tur": "baslat", "token": t])
        }
      }
    }
    Task { @MainActor in
      for await e in Activity<PasamEtkinlikAttributes>.activityUpdates { self.izle(e) }
    }
    Task { @MainActor in
      for await _ in ActivityAuthorizationInfo().activityEnablementUpdates { self.ayarBildir() }
    }
    for e in Activity<PasamEtkinlikAttributes>.activities { izle(e) }
    ayarBildir()
  }

  /// Uygulamadaki "Canlı Etkinlik" düğmesi.
  func ayarla(_ deger: Bool) {
    let eski = acik
    UserDefaults.standard.set(deger, forKey: Self.anahtar)
    if !deger { hepsiniKapat() }
    if eski != deger || !deger { ayarBildir() }
    if deger && !eski { tazele() }
  }

  private func hepsiniKapat() {
    for e in Activity<PasamEtkinlikAttributes>.activities {
      Task { await e.end(nil, dismissalPolicy: .immediate) }
    }
  }

  private func izle(_ e: Activity<PasamEtkinlikAttributes>) {
    guard !izlenen.contains(e.id) else { return }
    izlenen.insert(e.id)
    if !acik {   // ayar kapalıyken servisten yine de gelirse kapat
      Task { await e.end(nil, dismissalPolicy: .immediate) }
      return
    }
    // tek etkinlik: daha eskiler varsa kapat (yeni gelen güncel olan)
    for d in Activity<PasamEtkinlikAttributes>.activities where d.id != e.id && d.activityState == .active {
      Task { await d.end(nil, dismissalPolicy: .immediate) }
    }
    Task { @MainActor in
      for await veri in e.pushTokenUpdates {
        let t = Self.hex(veri)
        self.etkinlikTokenlari[e.id] = t
        self.bildir(["tur": "etkinlik", "id": e.id, "token": t])
      }
    }
    Task { @MainActor in
      for await s in e.activityStateUpdates where s == .ended || s == .dismissed {
        self.etkinlikTokenlari[e.id] = nil
        self.bildir(["tur": "bitti", "id": e.id])
        break
      }
    }
  }

  /// Uygulama öne gelince bilinen token'ları yeniden yolla (servis yeniden başlamış ya da kaçırmış olabilir).
  func tazele() {
    guard basladi else { return }
    ayarBildir()
    guard acik else { return }
    if let t = baslatToken { bildir(["tur": "baslat", "token": t]) }
    for e in Activity<PasamEtkinlikAttributes>.activities {
      if let veri = e.pushToken { bildir(["tur": "etkinlik", "id": e.id, "token": Self.hex(veri)]) }
      else { izle(e) }
    }
  }

  private func ayarBildir() {
    bildir(["tur": "ayar", "acik": acik, "izin": ActivityAuthorizationInfo().areActivitiesEnabled])
  }

  private static func hex(_ d: Data) -> String { d.map { String(format: "%02x", $0) }.joined() }

  // MARK: servise gönderim
  private static func adres() -> URL? {
    guard let belgeler = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
          let veri = try? Data(contentsOf: belgeler.appendingPathComponent("baglanti.json")),
          let json = try? JSONSerialization.jsonObject(with: veri) as? [String: Any],
          let a = json["adres"] as? String else { return nil }
    let desen = try! NSRegularExpression(pattern: "^(wss?)://([^/?#\\s]+)/?\\?(?:.*&)?jeton=([\\w-]+)")
    let ns = a as NSString
    guard let m = desen.firstMatch(in: a, range: NSRange(location: 0, length: ns.length)) else { return nil }
    let sema = ns.substring(with: m.range(at: 1)) == "wss" ? "https" : "http"
    return URL(string: "\(sema)://\(ns.substring(with: m.range(at: 2)))/medya/canli?jeton=\(ns.substring(with: m.range(at: 3)))")
  }

  private func bildir(_ govde: [String: Any], deneme: Int = 0) {
    guard let url = Self.adres(), let veri = try? JSONSerialization.data(withJSONObject: govde) else { return }
    var istek = URLRequest(url: url, timeoutInterval: 15)
    istek.httpMethod = "POST"
    istek.setValue("application/json", forHTTPHeaderField: "Content-Type")
    istek.httpBody = veri
    // push-to-start ile arka planda uyandırıldığımızda gönderim yarıda kalmasın
    var arka: UIBackgroundTaskIdentifier = .invalid
    arka = UIApplication.shared.beginBackgroundTask(withName: "pasam-canli") {
      UIApplication.shared.endBackgroundTask(arka); arka = .invalid
    }
    URLSession.shared.dataTask(with: istek) { _, cevap, hata in
      let basarili = hata == nil && ((cevap as? HTTPURLResponse)?.statusCode ?? 0) == 200
      Task { @MainActor in
        if !basarili && deneme < 2 && govde["tur"] as? String != "ayar" {
          try? await Task.sleep(nanoseconds: UInt64(3 + deneme * 7) * 1_000_000_000)
          PasamCanli.ortak.bildir(govde, deneme: deneme + 1)
        }
        if arka != .invalid { UIApplication.shared.endBackgroundTask(arka); arka = .invalid }
      }
    }.resume()
  }
}

/// React Native köprüsü: NativeModules.PasamCanliModul.ayarla(true/false)
@objc(PasamCanliModul)
final class PasamCanliModul: NSObject {
  @objc static func requiresMainQueueSetup() -> Bool { false }

  @objc func ayarla(_ acik: Bool) {
    Task { @MainActor in PasamCanli.ortak.ayarla(acik) }
  }
}
