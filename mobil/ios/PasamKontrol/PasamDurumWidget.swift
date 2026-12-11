// Kilit ekranı (ve ana ekran) araç takımları: Paşam'ın durumu + Mac ölçümü (CPU, bellek, boş disk).
// Veri: servisten GET /medya/durum (canli.py durum()); adres+jeton uygulamanın paylaştığı anahtar zincirinden (PasamOrtak).
// iOS widget'ları canlı değildir: zaman çizelgesi ~15 dk'da bir yenilenmek ister, sıklığı iOS bütçesi belirler;
// uygulama öne gelince de yenilenir. Anlık durum için Canlı Etkinlik var. Dokununca uygulama açılır.
import AppIntents
import SwiftUI
import WidgetKit

// Açık kağıt teması (mobil/tema.ts ile aynı)
private let turuncu = Color(red: 0.953, green: 0.388, blue: 0.094)
private let murekkep = Color(red: 0.165, green: 0.133, blue: 0.118)

// MARK: veri
struct PasamDurum: Codable {
  var durum: String = "bosta"
  var aciklama: String = ""
  var ajanSayi: Int = 0
  var ajanlar: [String] = []
  var cpu: Int = 0
  var bellek: Int = 0
  var pil: Int = -1
  var sarj: Bool = false
  var disk: Int? = nil
  var zaman: Double? = nil

  var durumYazisi: String {
    switch durum {
    case "dinliyor": return "Dinliyor"
    case "yaziya": return "Yazıya çeviriyor"
    case "dusunuyor": return "Düşünüyor"
    case "arac": return "Çalışıyor"
    case "konusuyor": return "Konuşuyor"
    case "bitti": return "Bitti"
    default: return ajanSayi > 0 ? "\(ajanSayi) ajan çalışıyor" : "Boşta"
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

  var renk: Color {
    switch durum {
    case "dinliyor": return .red
    case "yaziya", "dusunuyor": return turuncu
    case "arac": return .yellow
    case "konusuyor": return .cyan
    case "bitti": return .green
    default: return ajanSayi > 0 ? .purple : .gray
    }
  }

  static let ornek = PasamDurum(durum: "dusunuyor", aciklama: "Düşünüyor…", ajanSayi: 2, ajanlar: ["tema-ikon", "paket"],
                                cpu: 23, bellek: 61, disk: 182)

  init(durum: String = "bosta", aciklama: String = "", ajanSayi: Int = 0, ajanlar: [String] = [], cpu: Int = 0,
       bellek: Int = 0, disk: Int? = nil) {
    self.durum = durum; self.aciklama = aciklama; self.ajanSayi = ajanSayi; self.ajanlar = ajanlar
    self.cpu = cpu; self.bellek = bellek; self.disk = disk
  }

  init(from decoder: Decoder) throws {   // servis alan eklese/çıkarsa da çözülsün
    let c = try decoder.container(keyedBy: CodingKeys.self)
    durum = (try? c.decode(String.self, forKey: .durum)) ?? "bosta"
    aciklama = (try? c.decode(String.self, forKey: .aciklama)) ?? ""
    ajanSayi = (try? c.decode(Int.self, forKey: .ajanSayi)) ?? 0
    ajanlar = (try? c.decode([String].self, forKey: .ajanlar)) ?? []
    cpu = (try? c.decode(Int.self, forKey: .cpu)) ?? 0
    bellek = (try? c.decode(Int.self, forKey: .bellek)) ?? 0
    pil = (try? c.decode(Int.self, forKey: .pil)) ?? -1
    sarj = (try? c.decode(Bool.self, forKey: .sarj)) ?? false
    disk = try? c.decode(Int.self, forKey: .disk)
    zaman = try? c.decode(Double.self, forKey: .zaman)
  }
}

struct PasamGiris: TimelineEntry {
  let date: Date
  let veri: PasamDurum?
  /// son başarılı alım (servise ulaşılamazsa eski veriyle "x dk önce" gösterilir)
  let alindi: Date?
  let ulasilamadi: Bool
  var olcu: MacOlcu = .cpu
}

enum PasamCekici {
  private static let onbellek = "pasam_widget_son"
  private static let onbellekZaman = "pasam_widget_son_t"

  static func cek() async -> PasamGiris {
    let simdi = Date()
    if let adres = PasamOrtak.adresOku(), let url = PasamOrtak.servisURL(adres: adres, yol: "durum") {
      var istek = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
      istek.httpMethod = "GET"
      if let (veri, cevap) = try? await URLSession.shared.data(for: istek),
         (cevap as? HTTPURLResponse)?.statusCode == 200,
         let d = try? JSONDecoder().decode(PasamDurum.self, from: veri) {
        UserDefaults.standard.set(veri, forKey: onbellek)
        UserDefaults.standard.set(simdi.timeIntervalSince1970, forKey: onbellekZaman)
        return PasamGiris(date: simdi, veri: d, alindi: simdi, ulasilamadi: false)
      }
    }
    let eski = UserDefaults.standard.data(forKey: onbellek).flatMap { try? JSONDecoder().decode(PasamDurum.self, from: $0) }
    let t = UserDefaults.standard.double(forKey: onbellekZaman)
    return PasamGiris(date: simdi, veri: eski, alindi: t > 0 ? Date(timeIntervalSince1970: t) : nil, ulasilamadi: true)
  }

  /// Bir sonraki yenileme: iş sürüyorsa daha sık iste (iOS yine de bütçeye göre karar verir).
  static func sonraki(_ g: PasamGiris) -> Date {
    let dk: Double = g.ulasilamadi ? 20 : ((g.veri?.durum ?? "bosta") == "bosta" && (g.veri?.ajanSayi ?? 0) == 0 ? 15 : 5)
    return Date().addingTimeInterval(dk * 60)
  }
}

// MARK: Paşam durumu (kilit ekranı: dikdörtgen, yuvarlak, satır içi; ana ekran: küçük)
struct PasamDurumSaglayici: TimelineProvider {
  func placeholder(in context: Context) -> PasamGiris {
    PasamGiris(date: Date(), veri: .ornek, alindi: Date(), ulasilamadi: false)
  }
  func getSnapshot(in context: Context, completion: @escaping (PasamGiris) -> Void) {
    if context.isPreview { return completion(placeholder(in: context)) }
    Task { completion(await PasamCekici.cek()) }
  }
  func getTimeline(in context: Context, completion: @escaping (Timeline<PasamGiris>) -> Void) {
    Task {
      let g = await PasamCekici.cek()
      completion(Timeline(entries: [g], policy: .after(PasamCekici.sonraki(g))))
    }
  }
}

private func eskilik(_ g: PasamGiris) -> String? {
  guard g.ulasilamadi else { return nil }
  guard let t = g.alindi else { return "Uygulamayı bir kez aç" }
  let dk = Int(Date().timeIntervalSince(t) / 60)
  return dk < 60 ? "\(dk) dk önce" : "\(dk / 60) sa önce"
}

struct PasamDurumGorunum: View {
  @Environment(\.widgetFamily) var aile
  let g: PasamGiris

  var body: some View {
    switch aile {
    case .accessoryInline: satirIci
    case .accessoryCircular: yuvarlak
    case .accessoryRectangular: dikdortgen
    default: kucuk
    }
  }

  private var satirIci: some View {
    if let d = g.veri, !g.ulasilamadi {
      return Label("Paşam: \(d.durumYazisi) · CPU %\(d.cpu)", systemImage: d.simge)
    }
    return Label("Paşam: Mac'e ulaşılamıyor", systemImage: "wifi.slash")
  }

  private var yuvarlak: some View {
    ZStack {
      AccessoryWidgetBackground()
      if let d = g.veri {
        Gauge(value: Double(d.cpu), in: 0...100) {
          Image(systemName: d.simge)
        } currentValueLabel: {
          Image(systemName: g.ulasilamadi ? "wifi.slash" : d.simge).font(.system(size: 16, weight: .semibold))
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .widgetAccentable()
      } else {
        Image(systemName: "wifi.slash")
      }
    }
  }

  private var dikdortgen: some View {
    VStack(alignment: .leading, spacing: 1) {
      HStack(spacing: 4) {
        Image(systemName: g.veri?.simge ?? "desktopcomputer")
        Text("Paşam").bold()
        Text("· " + (g.veri?.durumYazisi ?? "—")).lineLimit(1)
      }
      .font(.headline)
      .widgetAccentable()
      if let d = g.veri {
        if !d.aciklama.isEmpty && d.durum != "bosta" {
          Text(d.aciklama).font(.caption).lineLimit(1)
        }
        HStack(spacing: 6) {
          Label("%\(d.cpu)", systemImage: "cpu")
          Label("%\(d.bellek)", systemImage: "memorychip")
          if let disk = d.disk, disk >= 0 { Label("\(disk) GB", systemImage: "internaldrive") }
        }
        .font(.caption)
        .labelStyle(SikiEtiket2())
      }
      if let e = eskilik(g) {
        Label(e, systemImage: "wifi.slash").font(.caption2).labelStyle(SikiEtiket2()).foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var kucuk: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 6) {
        Image(systemName: g.veri?.simge ?? "desktopcomputer").foregroundStyle(g.veri?.renk ?? .gray)
        Text("Paşam").font(.headline).foregroundStyle(turuncu)
        Spacer(minLength: 0)
      }
      Text(g.veri?.durumYazisi ?? "Bağlantı yok").font(.subheadline.bold()).foregroundStyle(murekkep).lineLimit(2)
      Spacer(minLength: 0)
      if let d = g.veri {
        OlcuCubugu(ad: "CPU", deger: d.cpu, simge: "cpu")
        OlcuCubugu(ad: "Bellek", deger: d.bellek, simge: "memorychip")
        if let disk = d.disk, disk >= 0 {
          Label("\(disk) GB boş", systemImage: "internaldrive").font(.caption2).foregroundStyle(murekkep.opacity(0.65))
            .labelStyle(SikiEtiket2())
        }
      }
      if let e = eskilik(g) {
        Label(e, systemImage: "wifi.slash").font(.caption2).foregroundStyle(.red.opacity(0.9)).labelStyle(SikiEtiket2())
      }
    }
  }
}

private struct OlcuCubugu: View {
  let ad: String
  let deger: Int
  let simge: String
  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack {
        Label(ad, systemImage: simge).labelStyle(SikiEtiket2())
        Spacer(minLength: 0)
        Text("%\(deger)").monospacedDigit()
      }
      .font(.caption2)
      .foregroundStyle(murekkep.opacity(0.7))
      GeometryReader { geo in
        ZStack(alignment: .leading) {
          Capsule().fill(murekkep.opacity(0.10))
          Capsule().fill(deger >= 85 ? .red : turuncu).frame(width: geo.size.width * CGFloat(min(max(deger, 0), 100)) / 100)
        }
      }
      .frame(height: 4)
    }
  }
}

private struct SikiEtiket2: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 2) { configuration.icon; configuration.title }
  }
}

struct PasamDurumWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "com.ornek.pasam.durum", provider: PasamDurumSaglayici()) { g in
      PasamDurumGorunum(g: g)
        .containerBackground(for: .widget) {
          LinearGradient(colors: [Color(red: 0.992, green: 0.984, blue: 0.976), Color(red: 0.965, green: 0.933, blue: 0.898)], startPoint: .top, endPoint: .bottom)
        }
    }
    .configurationDisplayName("Paşam")
    .description("Paşam'ın durumu ve Mac'in CPU, bellek, disk bilgisi. Dokununca Paşam açılır.")
    .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryInline, .systemSmall])
  }
}

// MARK: Mac ölçümü (yuvarlak, seçilebilir: CPU / bellek / boş disk)
enum MacOlcu: String, AppEnum {
  case cpu, bellek, disk
  static var typeDisplayRepresentation: TypeDisplayRepresentation { "Ölçüm" }
  static var caseDisplayRepresentations: [MacOlcu: DisplayRepresentation] {
    [.cpu: "CPU", .bellek: "Bellek", .disk: "Boş disk"]
  }
}

struct MacOlcuSecimi: WidgetConfigurationIntent {
  static var title: LocalizedStringResource { "Mac ölçümü" }
  static var description: IntentDescription { "Kilit ekranında hangi Mac ölçümü görünsün." }
  @Parameter(title: "Ölçüm", default: .cpu) var olcu: MacOlcu
  init() {}
}

struct MacSaglayici: AppIntentTimelineProvider {
  func placeholder(in context: Context) -> PasamGiris {
    PasamGiris(date: Date(), veri: .ornek, alindi: Date(), ulasilamadi: false)
  }
  func snapshot(for configuration: MacOlcuSecimi, in context: Context) async -> PasamGiris {
    var g = context.isPreview ? placeholder(in: context) : await PasamCekici.cek()
    g.olcu = configuration.olcu
    return g
  }
  func timeline(for configuration: MacOlcuSecimi, in context: Context) async -> Timeline<PasamGiris> {
    var g = await PasamCekici.cek()
    g.olcu = configuration.olcu
    return Timeline(entries: [g], policy: .after(PasamCekici.sonraki(g)))
  }
}

struct MacOlcuGorunum: View {
  let g: PasamGiris
  var body: some View {
    ZStack {
      AccessoryWidgetBackground()
      if let d = g.veri {
        switch g.olcu {
        case .cpu: halka(Double(d.cpu), simge: "cpu", yazi: "\(d.cpu)")
        case .bellek: halka(Double(d.bellek), simge: "memorychip", yazi: "\(d.bellek)")
        case .disk:
          VStack(spacing: 0) {
            Image(systemName: "internaldrive").font(.system(size: 11))
            Text(d.disk.map { $0 >= 0 ? "\($0)" : "—" } ?? "—").font(.system(size: 17, weight: .bold)).minimumScaleFactor(0.6)
            Text("GB").font(.system(size: 9))
          }
          .widgetAccentable()
        }
      } else {
        Image(systemName: "wifi.slash")
      }
    }
    .opacity(g.ulasilamadi ? 0.55 : 1)
  }

  private func halka(_ v: Double, simge: String, yazi: String) -> some View {
    Gauge(value: v, in: 0...100) {
      Image(systemName: simge)
    } currentValueLabel: {
      Text(yazi).font(.system(size: 15, weight: .bold)).monospacedDigit()
    }
    .gaugeStyle(.accessoryCircular)
    .widgetAccentable()
  }
}

struct PasamMacWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(kind: "com.ornek.pasam.mac", intent: MacOlcuSecimi.self, provider: MacSaglayici()) { g in
      MacOlcuGorunum(g: g).containerBackground(for: .widget) { Color.clear }
    }
    .configurationDisplayName("Mac ölçümü")
    .description("Mac'in CPU, bellek ya da boş disk alanı. Dokunup düzenleyerek ölçümü seç.")
    .supportedFamilies([.accessoryCircular])
  }
}
