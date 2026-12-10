// Kilit ekranı / Denetim Merkezi kontrolü ve Kestirmeler için: Paşam'ı açıp hemen dinlemeye başlatır.
// Hem uygulamada hem PasamKontrol uzantısında derlenir.
import AppIntents
import Foundation

@available(iOS 18.0, *)
struct PasamDinleIntent: AppIntent {
  static var title: LocalizedStringResource = "Paşam'ı dinlet"
  static var description = IntentDescription("Paşam uygulamasını açar ve hemen sesli soru kaydına başlar.")
  static var openAppWhenRun: Bool = false

  func perform() async throws -> some IntentResult & OpensIntent {
    .result(opensIntent: OpenURLIntent(URL(string: "com.ornek.pasam://dinle")!))
  }
}
