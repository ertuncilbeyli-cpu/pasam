// Siri / Kestirmeler / Eylem Düğmesi: "Paşam'a sor".
// Uygulama açılmadan çalışır: soruyu Mac'teki Paşam servisine (Tailscale üzerinden /medya/siri) yollar,
// cevabı Siri sesli okur. Paşam 18 sn içinde bitiremezse "bakıyorum" der; sonuç bildirimle gelir.
import AppIntents
import Foundation

enum PasamBaglanti {
  /// Uygulamanın kaydettiği bağlantı kodundan (Documents/baglanti.json: wss://<adres>/?jeton=<jeton>) Siri adresi.
  static func siriAdresi() -> URL? {
    guard let belgeler = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
          let veri = try? Data(contentsOf: belgeler.appendingPathComponent("baglanti.json")),
          let json = try? JSONSerialization.jsonObject(with: veri) as? [String: Any],
          let adres = json["adres"] as? String else { return nil }
    let desen = try! NSRegularExpression(pattern: "^(wss?)://([^/?#\\s]+)/?\\?(?:.*&)?jeton=([\\w-]+)")
    let ns = adres as NSString
    guard let m = desen.firstMatch(in: adres, range: NSRange(location: 0, length: ns.length)) else { return nil }
    let sema = ns.substring(with: m.range(at: 1)) == "wss" ? "https" : "http"
    return URL(string: "\(sema)://\(ns.substring(with: m.range(at: 2)))/medya/siri?jeton=\(ns.substring(with: m.range(at: 3)))")
  }
}

@available(iOS 16.0, *)
struct PasamaSorIntent: AppIntent {
  static var title: LocalizedStringResource = "Paşam'a sor"
  static var description = IntentDescription("Paşam'a sesli soru sorar; cevabı uygulamayı açmadan okur. Uzun işlerde sonuç bildirimle gelir.")
  static var openAppWhenRun: Bool = false
  // Paşam Mac'te iş yapabildiği için kilitliyken önce kilit açılsın (Face ID / kod)
  static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

  @Parameter(title: "Soru", requestValueDialog: IntentDialog("Ne soracaksın patron?"))
  var soru: String

  func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
    guard let url = PasamBaglanti.siriAdresi() else {
      let t = "Önce Paşam uygulamasını açıp bağlantı kodunu girmen lazım."
      return .result(value: t, dialog: IntentDialog(stringLiteral: t))
    }
    var istek = URLRequest(url: url, timeoutInterval: 28)
    istek.httpMethod = "POST"
    istek.setValue("application/json", forHTTPHeaderField: "Content-Type")
    istek.httpBody = try JSONSerialization.data(withJSONObject: ["soru": soru])
    let cevap: String
    do {
      let (veri, yanit) = try await URLSession.shared.data(for: istek)
      let kod = (yanit as? HTTPURLResponse)?.statusCode ?? 0
      let json = (try? JSONSerialization.jsonObject(with: veri) as? [String: Any]) ?? [:]
      if kod == 401 { cevap = "Bağlantı kodu geçersiz; Paşam uygulamasında yeniden gir." }
      else { cevap = (json["cevap"] as? String) ?? "Paşam'dan anlaşılır bir cevap gelmedi (kod \(kod))." }
    } catch {
      cevap = "Paşam'a ulaşamadım. Mac kapalı ya da uykuda olabilir, ya da Tailscale bağlı değil."
    }
    return .result(value: cevap, dialog: IntentDialog(stringLiteral: cevap))
  }
}

@available(iOS 16.4, *)
struct PasamKisayollari: AppShortcutsProvider {
  // Türkçe söyleyişler tr.lproj/AppShortcuts.strings içinde ("Paşam'a sor", "Paşam ile konuş" ...)
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: PasamaSorIntent(),
      phrases: [
        "Ask \(.applicationName)",
        "Talk to \(.applicationName)",
        "Question for \(.applicationName)",
        "Ask \(.applicationName) something",
      ],
      shortTitle: "Paşam'a sor",
      systemImageName: "bubble.left.and.text.bubble.right.fill")
  }
}
