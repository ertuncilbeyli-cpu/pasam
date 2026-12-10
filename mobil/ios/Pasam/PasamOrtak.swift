// Uygulama ve PasamKontrol (widget) hedeflerinde ortak: servis adresini paylaşılan anahtar zincirinde tutar.
// Uygulama Documents/baglanti.json'daki adresi (wss://…?jeton=…) buraya yazar; kilit ekranı araç takımı
// buradan okuyup servisten GET /medya/durum ile Paşam'ın ve Mac'in durumunu çeker.
// Paylaşım: iki hedefin entitlements'ında aynı keychain-access-groups ($(AppIdentifierPrefix)com.ornek.pasam.ortak)
// ilk sırada; varsayılan erişim grubu o olduğu için grup adını kodda yazmaya gerek yok.
// Erişilebilirlik "ilk kilit açılışından sonra": kilitli ekranda widget okuyabilsin.
import Foundation
import Security

enum PasamOrtak {
  private static let servis = "com.ornek.pasam.ortak"
  private static let hesap = "servis-adresi"

  static func adresYaz(_ adres: String) {
    guard adresOku() != adres, let veri = adres.data(using: .utf8) else { return }
    let sorgu: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: servis, kSecAttrAccount as String: hesap]
    SecItemDelete(sorgu as CFDictionary)
    var ekle = sorgu
    ekle[kSecValueData as String] = veri
    ekle[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
    SecItemAdd(ekle as CFDictionary, nil)
  }

  static func adresOku() -> String? {
    let sorgu: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: servis, kSecAttrAccount as String: hesap,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
    var sonuc: AnyObject?
    guard SecItemCopyMatching(sorgu as CFDictionary, &sonuc) == errSecSuccess, let veri = sonuc as? Data else { return nil }
    return String(data: veri, encoding: .utf8)
  }

  /// wss://host/?jeton=X → https://host/medya/<yol>?jeton=X
  static func servisURL(adres: String, yol: String) -> URL? {
    let desen = try! NSRegularExpression(pattern: "^(wss?)://([^/?#\\s]+)/?\\?(?:.*&)?jeton=([\\w-]+)")
    let ns = adres as NSString
    guard let m = desen.firstMatch(in: adres, range: NSRange(location: 0, length: ns.length)) else { return nil }
    let sema = ns.substring(with: m.range(at: 1)) == "wss" ? "https" : "http"
    return URL(string: "\(sema)://\(ns.substring(with: m.range(at: 2)))/medya/\(yol)?jeton=\(ns.substring(with: m.range(at: 3)))")
  }
}
