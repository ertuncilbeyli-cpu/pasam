// Canlı Etkinlik görünümü: kilit ekranı + Dynamic Island. Veri: PasamEtkinlikAttributes (Pasam/PasamEtkinlik.swift).
import ActivityKit
import SwiftUI
import WidgetKit

private let turuncu = Color(red: 1.0, green: 0.62, blue: 0.2)

private func renk(_ d: PasamEtkinlikAttributes.ContentState) -> Color {
  switch d.durum {
  case "dinliyor": return .red
  case "yaziya", "dusunuyor": return turuncu
  case "arac": return .yellow
  case "konusuyor": return .cyan
  case "bitti": return .green
  default: return d.ajanSayi > 0 ? .purple : .gray
  }
}

private func sureYazisi(_ sn: Double) -> String {
  let s = max(0, Int(sn))
  return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}

/// Geçen süre: çalışırken canlı sayaç, bitince sabit toplam.
private struct Sure: View {
  let d: PasamEtkinlikAttributes.ContentState
  var body: some View {
    if d.bittiMi {
      Text(sureYazisi(d.sure))
    } else if d.durum == "bosta" && d.ajanSayi == 0 {
      EmptyView()   // kalıcı modda boşta: sayaç yok
    } else {
      Text(timerInterval: d.baslaTarihi...Date.distantFuture, countsDown: false)
    }
  }
}

private struct AjanSatiri: View {
  let d: PasamEtkinlikAttributes.ContentState
  var body: some View {
    if d.ajanSayi > 0 {
      HStack(spacing: 4) {
        Image(systemName: "person.2.fill").foregroundStyle(.purple)
        Text("\(d.ajanSayi) ajan").bold()
        Text(d.ajanlar.prefix(3).joined(separator: ", ") + (d.ajanSayi > 3 ? "…" : ""))
          .foregroundStyle(.secondary).lineLimit(1)
      }
      .font(.caption)
    }
  }
}

private struct MacSatiri: View {
  let d: PasamEtkinlikAttributes.ContentState
  let bayat: Bool
  var body: some View {
    HStack(spacing: 8) {
      if bayat || !d.cevrimici {
        Label("Mac'e ulaşılamıyor", systemImage: "wifi.slash").foregroundStyle(.red)
      } else {
        Label("CPU %\(d.cpu)", systemImage: "cpu")
        Label("Bellek %\(d.bellek)", systemImage: "memorychip")
        if d.pil >= 0 {
          Label("%\(d.pil)", systemImage: d.sarj ? "battery.100.bolt" : (d.pil < 20 ? "battery.25" : "battery.75"))
        }
        if let g = d.disk, g >= 0 { Label("\(g) GB boş", systemImage: "internaldrive") }
        Spacer(minLength: 0)
        Circle().fill(.green).frame(width: 6, height: 6)
      }
    }
    .font(.caption2)
    .foregroundStyle(.secondary)
    .labelStyle(SikiEtiket())
  }
}

private struct SikiEtiket: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 2) { configuration.icon; configuration.title }
  }
}

private struct KilitEkrani: View {
  let d: PasamEtkinlikAttributes.ContentState
  let bayat: Bool
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .firstTextBaseline) {
        Image(systemName: d.simge).foregroundStyle(renk(d))
        Text("Paşam").bold()
        Text("· " + d.durumYazisi).foregroundStyle(renk(d))
        Spacer()
        Sure(d: d).font(.subheadline.monospacedDigit()).multilineTextAlignment(.trailing).frame(maxWidth: 80)
      }
      .font(.headline)
      if !d.aciklama.isEmpty {
        Text(d.aciklama).font(.subheadline).lineLimit(1).foregroundStyle(.primary.opacity(0.85))
      }
      AjanSatiri(d: d)
      MacSatiri(d: d, bayat: bayat)
    }
    .padding(14)
  }
}

struct PasamCanliEtkinlik: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: PasamEtkinlikAttributes.self) { ctx in
      KilitEkrani(d: ctx.state, bayat: ctx.isStale)
        .activityBackgroundTint(Color.black.opacity(0.75))
        .activitySystemActionForegroundColor(.white)
    } dynamicIsland: { ctx in
      let d = ctx.state
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Label(d.durumYazisi, systemImage: d.simge).font(.caption.bold()).foregroundStyle(renk(d)).lineLimit(1)
        }
        DynamicIslandExpandedRegion(.trailing) {
          Sure(d: d).font(.caption.monospacedDigit()).multilineTextAlignment(.trailing).frame(maxWidth: 64)
        }
        DynamicIslandExpandedRegion(.bottom) {
          VStack(alignment: .leading, spacing: 4) {
            if !d.aciklama.isEmpty { Text(d.aciklama).font(.caption).lineLimit(1) }
            AjanSatiri(d: d)
            MacSatiri(d: d, bayat: ctx.isStale)
          }
        }
      } compactLeading: {
        Image(systemName: d.simge).foregroundStyle(renk(d))
      } compactTrailing: {
        if d.ajanSayi > 0 && !d.bittiMi {
          Text("\(d.ajanSayi)").font(.caption.bold()).foregroundStyle(.purple)
        } else if d.durum == "bosta" {
          Text("%\(d.cpu)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
        } else {
          Sure(d: d).font(.caption2.monospacedDigit()).frame(maxWidth: 40)
        }
      } minimal: {
        Image(systemName: d.simge).foregroundStyle(renk(d))
      }
      .keylineTint(renk(d))
    }
  }
}
