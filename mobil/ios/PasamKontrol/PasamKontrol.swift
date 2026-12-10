// Kilit ekranı ve Denetim Merkezi kontrolü: tek dokunuşla Paşam'a sesli soru (uygulama açılır, kayıt başlar).
import AppIntents
import SwiftUI
import WidgetKit

@main
struct PasamKontrolBundle: WidgetBundle {
  var body: some Widget {
    PasamSesliSoruKontrol()
    PasamCanliEtkinlik()   // Canlı Etkinlik: kilit ekranı + Dynamic Island (PasamCanliWidget.swift)
    PasamDurumWidget()     // kilit ekranı araç takımı: Paşam durumu + Mac (PasamDurumWidget.swift)
    PasamMacWidget()       // kilit ekranı araç takımı: seçilebilir Mac ölçümü (CPU/bellek/disk)
  }
}

struct PasamSesliSoruKontrol: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "com.ornek.pasam.sesli-soru") {
      ControlWidgetButton(action: PasamDinleIntent()) {
        Label("Paşam'a sor", systemImage: "waveform.circle.fill")
      }
    }
    .displayName("Paşam'a sor")
    .description("Paşam'ı açıp hemen dinlemeye başlar.")
  }
}
