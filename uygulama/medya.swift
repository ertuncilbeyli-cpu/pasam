// Paşam Mac — medya: sohbette resim/video/ses/dosya balonları (kendi en-boy oranıyla), tam görüntüleyici penceresi
// (video/ses oynatma, kaydetme, açma), Medya arşivi, dosya gönderme (seç / sürükle-bırak) ve bağlantı önizleme kartı.
// Telefonla aynı API: servisin medya sunucusu (http://127.0.0.1:<medya_port>/medya/…?jeton=…, servis/pasam.py),
// yükleme POST /medya/yukle, gönderme WebSocket "yaz" + "ekler", arşiv "medya_listesi" / "medya_sil".
import AppKit
import SwiftUI
import AVKit
import UniformTypeIdentifiers

struct MedyaOge: Identifiable, Equatable {
    let id: String
    var ad: String
    var tur: String          // resim | video | ses | dosya
    var mime: String
    var boyut: Int
    var sure: Double
    var aciklama: String
    var kimden: String       // "ben": kullanıcı gönderdi (telefondan ya da Mac'ten)
    var en: Double
    var boy: Double

    init?(_ d: [String: Any]?) {
        guard let d, let id = d["id"] as? String else { return nil }
        self.id = id
        ad = d["ad"] as? String ?? "dosya"
        tur = d["tur"] as? String ?? "dosya"
        mime = d["mime"] as? String ?? ""
        boyut = (d["boyut"] as? Int) ?? Int(d["boyut"] as? Double ?? 0)
        sure = (d["sure"] as? Double) ?? Double(d["sure"] as? Int ?? 0)
        aciklama = d["aciklama"] as? String ?? ""
        kimden = d["kimden"] as? String ?? ""
        en = (d["en"] as? Double) ?? Double(d["en"] as? Int ?? 0)
        boy = (d["boy"] as? Double) ?? Double(d["boy"] as? Int ?? 0)
    }
    var gorsel: Bool { tur == "resim" || tur == "video" }
    var oran: CGFloat? { en > 0 && boy > 0 ? CGFloat(en / boy) : nil }
    var ikon: String {
        switch tur { case "resim": return "photo"; case "video": return "film"; case "ses": return "music.note"; default: return "doc" }
    }
}

func boyutYazi(_ b: Int) -> String {
    if b <= 0 { return "" }
    if b > 1 << 30 { return String(format: "%.1f GB", Double(b) / Double(1 << 30)) }
    if b > 1 << 20 { return String(format: "%.1f MB", Double(b) / Double(1 << 20)) }
    return "\(max(1, b / 1024)) KB"
}
func sureYazi(_ s: Double) -> String { s > 0 ? String(format: "%d:%02d", Int(s) / 60, Int(s.rounded()) % 60) : "" }

/// Servisin medya sunucusuyla konuşur. Jeton servis/ayar.json'dan okunur (telefonla aynı jeton); hiçbir yere yazılmaz.
enum MedyaAg {
    private static var ayar: (jeton: String, port: Int)?
    private static func ayarOku() -> (jeton: String, port: Int) {
        if let a = ayar, !a.jeton.isEmpty { return a }
        let yol = PASAM.appendingPathComponent("servis/ayar.json")
        let d = (try? Data(contentsOf: yol)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        let a = (jeton: d["telefon_jeton"] as? String ?? "", port: (d["medya_port"] as? Int) ?? 47802)
        ayar = a
        return a
    }
    static func adres(_ yol: String, _ ek: [URLQueryItem] = []) -> URL? {
        let a = ayarOku()
        var c = URLComponents()
        c.scheme = "http"; c.host = "127.0.0.1"; c.port = a.port
        c.path = "/medya/" + yol
        c.queryItems = ek + [URLQueryItem(name: "jeton", value: a.jeton)]
        return c.url
    }
    static func dosya(_ id: String) -> URL? { adres(id) }
    static func onizleme(_ id: String) -> URL? { adres(id + "/onizleme") }

    /// Mac'ten dosya yükler (telefonun /medya/yukle'siyle aynı); arşive girer, dönen öğe "yaz" mesajına eklenir.
    static func yukle(_ dosya: URL) async throws -> MedyaOge {
        guard let u = adres("yukle", [URLQueryItem(name: "ad", value: dosya.lastPathComponent)]) else { throw URLError(.badURL) }
        var r = URLRequest(url: u)
        r.httpMethod = "POST"
        r.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        r.timeoutInterval = 600
        let (veri, cevap) = try await URLSession.shared.upload(for: r, fromFile: dosya)
        guard (cevap as? HTTPURLResponse)?.statusCode == 200,
              let o = (try? JSONSerialization.jsonObject(with: veri)) as? [String: Any],
              let oge = MedyaOge(o["oge"] as? [String: Any]) else { throw URLError(.badServerResponse) }
        return oge
    }

    /// Dosyayı önbellek klasörüne indirir (bir kez); açmak / kaydetmek için.
    static func indir(_ o: MedyaOge) async throws -> URL {
        let klasor = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Pasam/medya", isDirectory: true)
        try? FileManager.default.createDirectory(at: klasor, withIntermediateDirectories: true)
        let hedef = klasor.appendingPathComponent("\(o.id)-\(o.ad.replacingOccurrences(of: "/", with: "_"))")
        if let b = try? FileManager.default.attributesOfItem(atPath: hedef.path)[.size] as? Int, b > 0 { return hedef }
        guard let u = dosya(o.id) else { throw URLError(.badURL) }
        let (gecici, cevap) = try await URLSession.shared.download(from: u)
        guard (cevap as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        try? FileManager.default.removeItem(at: hedef)
        try FileManager.default.moveItem(at: gecici, to: hedef)
        return hedef
    }

    static func link(_ url: String) async -> LinkVeri? {
        guard let u = adres("link", [URLQueryItem(name: "url", value: url)]),
              let (veri, _) = try? await URLSession.shared.data(from: u),
              let d = (try? JSONSerialization.jsonObject(with: veri)) as? [String: Any], d["hata"] == nil else { return nil }
        let v = LinkVeri(url: d["url"] as? String ?? url, alan: d["alan"] as? String ?? "", baslik: d["baslik"] as? String ?? "",
                         aciklama: d["aciklama"] as? String ?? "", site: d["site"] as? String ?? "", gorsel: d["gorsel"] as? String ?? "")
        return v.baslik.isEmpty && v.aciklama.isEmpty && v.gorsel.isEmpty ? nil : v
    }
}

// MARK: - uzaktan resim (önbellekli, gerçek boyutunu bildirir)
final class ResimOnbellek {
    static let c: NSCache<NSURL, NSImage> = { let c = NSCache<NSURL, NSImage>(); c.countLimit = 300; return c }()
}

struct UzakResim: View {
    let url: URL?
    var doldur = false
    var boyut: (CGSize) -> Void = { _ in }
    @State private var resim: NSImage?
    var body: some View {
        Group {
            if let resim {
                Image(nsImage: resim).resizable().aspectRatio(contentMode: doldur ? .fill : .fit)
            } else {
                TR.yuzey2
            }
        }
        .task(id: url) {
            guard let url else { return }
            if let r = ResimOnbellek.c.object(forKey: url as NSURL) { resim = r; boyut(r.size); return }
            guard let (veri, _) = try? await URLSession.shared.data(from: url), let r = NSImage(data: veri) else { return }
            ResimOnbellek.c.setObject(r, forKey: url as NSURL)
            resim = r; boyut(r.size)
        }
    }
}

// MARK: - sohbet balonu
struct MedyaBalonu: View {
    let oge: MedyaOge
    @State private var oran: CGFloat?
    static let EN: CGFloat = 220, BOY: CGFloat = 260
    var kutu: CGSize {
        let r = min(3, max(1 / 3, oran ?? oge.oran ?? 4 / 3))
        let en = min(Self.EN, Self.BOY * r)
        return CGSize(width: en.rounded(), height: (en / r).rounded())
    }
    var body: some View {
        Button { MedyaPenceresi.goster(oge) } label: {
            VStack(alignment: .leading, spacing: 0) {
                if oge.gorsel {
                    ZStack {
                        UzakResim(url: MedyaAg.onizleme(oge.id)) { s in
                            if s.width > 0, s.height > 0, oge.oran == nil { oran = s.width / s.height }
                        }
                        if oge.tur == "video" {
                            Image(systemName: "play.fill").font(.system(size: 16)).foregroundColor(.white)
                                .frame(width: 40, height: 40).background(Circle().fill(Color.black.opacity(0.55)))
                        }
                    }
                    .frame(width: kutu.width, height: kutu.height)
                    .overlay(alignment: .bottomTrailing) {
                        if oge.tur == "video" && oge.sure > 0 {
                            Text(sureYazi(oge.sure)).font(.system(size: 10, weight: .semibold)).foregroundColor(.white)
                                .padding(.horizontal, 4).background(RoundedRectangle(cornerRadius: 3).fill(Color.black.opacity(0.55)))
                                .padding(5)
                        }
                    }
                } else {
                    HStack(spacing: 8) {
                        Image(systemName: oge.ikon).font(.system(size: 20)).foregroundColor(TR.vurgu).frame(width: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(oge.ad).font(.system(size: 12)).foregroundColor(TR.metin).lineLimit(2)
                            Text([boyutYazi(oge.boyut), sureYazi(oge.sure)].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.system(size: 10)).foregroundColor(TR.metin3)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(10).frame(width: 200)
                }
                if !oge.aciklama.isEmpty {
                    Text(oge.aciklama).font(.system(size: 11.5)).foregroundColor(TR.metin)
                        .padding(.horizontal, 9).padding(.vertical, 6)
                        .frame(width: oge.gorsel ? kutu.width : 200, alignment: .leading)
                }
            }
            .background(TR.yuzey)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(TR.kenar, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help(oge.ad)
        .contextMenu { MedyaMenusu(oge: oge) }
    }
}

/// sağ tık menüsü: aç / kaydet / İndirilenler
struct MedyaMenusu: View {
    let oge: MedyaOge
    var body: some View {
        Button("Görüntüle") { MedyaPenceresi.goster(oge) }
        Button("Varsayılan uygulamada aç") { MedyaIslem.ac(oge) }
        Button("Farklı kaydet…") { MedyaIslem.farkliKaydet(oge) }
        Button("İndirilenler'e kaydet") { MedyaIslem.indirilenlere(oge) }
    }
}

@MainActor enum MedyaIslem {
    static func hata(_ e: Error, _ baslik: String) {
        let a = NSAlert(); a.messageText = baslik; a.informativeText = e.localizedDescription; a.runModal()
    }
    static func ac(_ o: MedyaOge) {
        Task { do { NSWorkspace.shared.open(try await MedyaAg.indir(o)) } catch { hata(error, "Açılamadı") } }
    }
    static func indirilenlere(_ o: MedyaOge) {
        Task {
            do {
                let k = try await MedyaAg.indir(o)
                let ind = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
                var hedef = ind.appendingPathComponent(o.ad)
                var i = 1
                while FileManager.default.fileExists(atPath: hedef.path) {
                    let u = (o.ad as NSString).pathExtension, a = (o.ad as NSString).deletingPathExtension
                    hedef = ind.appendingPathComponent(u.isEmpty ? "\(a) \(i)" : "\(a) \(i).\(u)"); i += 1
                }
                try FileManager.default.copyItem(at: k, to: hedef)
                NSWorkspace.shared.activateFileViewerSelecting([hedef])
            } catch { hata(error, "Kaydedilemedi") }
        }
    }
    static func farkliKaydet(_ o: MedyaOge) {
        let p = NSSavePanel()
        p.nameFieldStringValue = o.ad
        p.level = .popUpMenu + 1
        NSApp.activate(ignoringOtherApps: true)
        p.begin { c in
            guard c == .OK, let hedef = p.url else { return }
            Task { @MainActor in
                do {
                    let k = try await MedyaAg.indir(o)
                    try? FileManager.default.removeItem(at: hedef)
                    try FileManager.default.copyItem(at: k, to: hedef)
                } catch { hata(error, "Kaydedilemedi") }
            }
        }
    }
    /// dosya seçici: seçilenler yüklenip bir sonraki mesaja eklenir
    static func dosyaSec(_ m: Model) {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true; p.canChooseDirectories = false; p.canChooseFiles = true
        p.message = "Paşam'a gönderilecek dosyaları seç"
        p.level = .popUpMenu + 1
        NSApp.activate(ignoringOtherApps: true)
        p.begin { c in
            guard c == .OK else { return }
            let secilen = p.urls
            Task { @MainActor in for u in secilen { m.ekYukle(u) } }
        }
    }
}

// MARK: - gönderilmeyi bekleyen ekler (mesaj kutusunun üstünde)
struct GidenEk: Identifiable {
    let id = UUID()
    let dosya: URL
    var oge: MedyaOge?
    var hata = false
}

struct EkSeridi: View {
    @ObservedObject var m: Model
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(m.ekler) { e in
                    HStack(spacing: 5) {
                        if let o = e.oge, o.gorsel {
                            UzakResim(url: MedyaAg.onizleme(o.id), doldur: true).frame(width: 22, height: 22).clipShape(RoundedRectangle(cornerRadius: 4))
                        } else if e.oge == nil && !e.hata {
                            ProgressView().controlSize(.small).scaleEffect(0.7).frame(width: 22, height: 22)
                        } else {
                            Image(systemName: e.hata ? "exclamationmark.triangle.fill" : (e.oge?.ikon ?? "doc"))
                                .font(.system(size: 12)).foregroundColor(e.hata ? TR.hata : TR.vurgu).frame(width: 22, height: 22)
                        }
                        Text(e.dosya.lastPathComponent).font(.system(size: 10.5)).foregroundColor(TR.metin)
                            .lineLimit(1).truncationMode(.middle).frame(maxWidth: 110)
                        Button { m.ekler.removeAll { $0.id == e.id } } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 11)) }
                            .buttonStyle(.plain).foregroundColor(TR.metin3).help("Çıkar")
                    }
                    .padding(.horizontal, 6).padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 8).fill(TR.yuzey)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(TR.kenar, lineWidth: 1)))
                    .help(e.hata ? "Yüklenemedi" : e.oge == nil ? "Yükleniyor…" : "Hazır: mesajla gönderilecek")
                }
            }.padding(.horizontal, 10).padding(.top, 6)
        }
    }
}

// MARK: - Medya arşivi
struct MedyaArsiviGorunum: View {
    @ObservedObject var m: Model
    @State private var cikarilacak: MedyaOge?
    let sutun = [GridItem(.adaptive(minimum: 92, maximum: 110), spacing: 4)]
    var body: some View {
        VStack(spacing: 0) {
            if let c = cikarilacak {
                HStack(spacing: 8) {
                    Text("“\(c.ad)” arşivden çıkarılsın mı? Asıl dosyaya dokunulmaz.")
                        .font(.system(size: 10.5)).foregroundColor(TR.metin).lineLimit(2)
                    Spacer(minLength: 0)
                    Button("Çıkar") { m.medyaSil(c.id); cikarilacak = nil }.buttonStyle(.plain)
                        .font(.system(size: 11, weight: .bold)).foregroundColor(TR.hata)
                    Button("Vazgeç") { cikarilacak = nil }.buttonStyle(.plain)
                        .font(.system(size: 11)).foregroundColor(TR.metin2)
                }.padding(.horizontal, 12).padding(.vertical, 6).background(TR.hata.opacity(0.10))
            }
            if let liste = m.medyaListesi {
                if liste.isEmpty {
                    Text("Arşiv boş. Paşam'a \"masaüstündeki resmi gönder\" de ya da buraya dosya sürükle.")
                        .font(.system(size: 11.5)).foregroundColor(TR.metin3).multilineTextAlignment(.center)
                        .padding(24).frame(maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVGrid(columns: sutun, spacing: 4) {
                            ForEach(liste) { o in hucre(o) }
                        }.padding(6)
                    }
                }
            } else {
                ProgressView().controlSize(.small).frame(maxHeight: .infinity)
            }
        }
    }
    @ViewBuilder func hucre(_ o: MedyaOge) -> some View {
        Button { MedyaPenceresi.goster(o) } label: {
            ZStack {
                if o.gorsel {
                    UzakResim(url: MedyaAg.onizleme(o.id), doldur: true)
                } else {
                    VStack(spacing: 4) {
                        Image(systemName: o.ikon).font(.system(size: 22)).foregroundColor(TR.vurgu)
                        Text(o.ad).font(.system(size: 9.5)).foregroundColor(TR.metin2).lineLimit(2)
                            .multilineTextAlignment(.center).padding(.horizontal, 4)
                    }
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity).frame(height: 96)
            .background(TR.yuzey2)
            .clipped()
            .overlay(alignment: .bottomTrailing) {
                if o.tur == "video" {
                    Text(sureYazi(o.sure).isEmpty ? "▶︎" : sureYazi(o.sure)).font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(.white).padding(.horizontal, 3)
                        .background(RoundedRectangle(cornerRadius: 3).fill(Color.black.opacity(0.55))).padding(4)
                }
            }
            .overlay(alignment: .topLeading) {
                if o.kimden == "ben" {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 10)).symbolRenderingMode(.palette).foregroundStyle(TR.ustuneMetin, TR.vurgu)
                        .padding(4).help("Senin gönderdiğin")
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(o.ad) · \(boyutYazi(o.boyut))")
        .contextMenu {
            MedyaMenusu(oge: o)
            Divider()
            Button("Arşivden çıkar…") { cikarilacak = o }
        }
    }
}

// MARK: - tam görüntüleyici penceresi
struct MedyaGoruntuleyici: View {
    let oge: MedyaOge
    @State private var oyuncu: AVPlayer?
    @State private var buyutme: CGFloat = 1
    @State private var sonBuyutme: CGFloat = 1
    @State private var isleniyor = false
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Text(oge.ad).font(.system(size: 12)).foregroundColor(TR.metin).lineLimit(1).truncationMode(.middle)
                Text(boyutYazi(oge.boyut)).font(.system(size: 11)).foregroundColor(TR.metin3)
                Spacer()
                if isleniyor { ProgressView().controlSize(.small) }
                Button { MedyaIslem.ac(oge) } label: { Label("Aç", systemImage: "arrow.up.forward.app") }
                    .help("Varsayılan uygulamada aç")
                Button { MedyaIslem.indirilenlere(oge) } label: { Label("İndir", systemImage: "arrow.down.circle") }
                    .help("İndirilenler klasörüne kaydet")
                Button { MedyaIslem.farkliKaydet(oge) } label: { Label("Kaydet…", systemImage: "square.and.arrow.down") }
            }
            .buttonStyle(.borderless).font(.system(size: 12)).foregroundColor(TR.vurguMetin)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(TR.yuzey)
            ZStack {
                TR.yuzey2
                switch oge.tur {
                case "resim":
                    UzakResim(url: MedyaAg.dosya(oge.id))
                        .scaleEffect(buyutme)
                        .gesture(MagnificationGesture()
                            .onChanged { buyutme = max(1, min(6, sonBuyutme * $0)) }
                            .onEnded { _ in sonBuyutme = buyutme })
                        .onTapGesture(count: 2) { withAnimation { buyutme = buyutme > 1 ? 1 : 2.5; sonBuyutme = buyutme } }
                case "video", "ses":
                    ZStack {
                        if oge.tur == "ses" {
                            VStack(spacing: 10) {
                                Image(systemName: "music.note").font(.system(size: 54)).foregroundColor(TR.vurgu)
                                Text(oge.ad).font(.system(size: 13)).foregroundColor(TR.metin2)
                            }.offset(y: -30)
                        }
                        if let oyuncu { VideoPlayer(player: oyuncu) }
                    }
                default:
                    VStack(spacing: 10) {
                        Image(systemName: "doc").font(.system(size: 54)).foregroundColor(TR.vurgu)
                        Text(oge.ad).font(.system(size: 13)).foregroundColor(TR.metin)
                        Text(boyutYazi(oge.boyut)).font(.system(size: 11)).foregroundColor(TR.metin3)
                        Button("Varsayılan uygulamada aç") { MedyaIslem.ac(oge) }.padding(.top, 8)
                    }
                }
            }
            if !oge.aciklama.isEmpty {
                Text(oge.aciklama).font(.system(size: 12)).foregroundColor(TR.metin)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(10).background(TR.yuzey)
            }
        }
        .background(TR.zemin)
        .onAppear {
            if oge.tur == "video" || oge.tur == "ses", let u = MedyaAg.dosya(oge.id) {
                let p = AVPlayer(url: u); oyuncu = p; p.play()
            }
        }
        .onDisappear { oyuncu?.pause(); oyuncu = nil }
    }
}

@MainActor final class MedyaPenceresi: NSObject, NSWindowDelegate {
    static let ortak = MedyaPenceresi()
    private var pencere: NSWindow?

    static func goster(_ o: MedyaOge) { ortak.goster(o) }

    func goster(_ o: MedyaOge) {
        let w: NSWindow
        if let p = pencere { w = p; w.contentView = nil } else {
            // sohbet paneli .popUpMenu katında: görüntüleyici de aynı katta, öne gelir
            w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 560),
                         styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.titlebarAppearsTransparent = true
            w.appearance = NSAppearance(named: .aqua)
            w.backgroundColor = Tema.zemin
            w.level = .popUpMenu
            w.collectionBehavior = [.fullScreenPrimary, .canJoinAllSpaces]
            w.delegate = self
            w.minSize = NSSize(width: 360, height: 260)
            pencere = w
        }
        w.title = o.ad
        // pencere boyu medyanın oranına yakın olsun (dikey video dikey pencere)
        if let r = o.oran, let ekran = NSScreen.main?.visibleFrame {
            let enCok = CGSize(width: ekran.width * 0.7, height: ekran.height * 0.8)
            var boy = min(enCok.height, 720), en = boy * r
            if en > enCok.width { en = enCok.width; boy = en / r }
            w.setContentSize(NSSize(width: max(360, en), height: max(260, boy + 44)))
        }
        w.contentView = NSHostingView(rootView: MedyaGoruntuleyici(oge: o).id(o.id))
        if !w.isVisible { w.center() }
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        pencere?.contentView = nil   // oynatıcıyı durdurur (onDisappear)
    }
}

// MARK: - bağlantı önizleme kartı
struct LinkVeri: Equatable {
    var url: String, alan: String, baslik: String, aciklama: String, site: String, gorsel: String
}

@MainActor final class LinkOnbellek {
    static var hazir: [String: LinkVeri] = [:]
    static var yok = Set<String>()
}

private let linkDesen = try! NSRegularExpression(pattern: #"(https?://[^\s<>"'`]+|www\.[^\s<>"'`]+\.[a-z]{2,}[^\s<>"'`]*)"#,
                                                 options: [.caseInsensitive])

/// metindeki ilk bağlantı (sondaki noktalama atılır)
func ilkLink(_ metin: String) -> String? {
    let ns = metin as NSString
    guard let m = linkDesen.firstMatch(in: metin, range: NSRange(location: 0, length: ns.length)) else { return nil }
    var u = ns.substring(with: m.range)
    while let s = u.last, ".,;:!?)]}»\"'".contains(s) {
        if s == ")" && u.filter({ $0 == "(" }).count >= u.filter({ $0 == ")" }).count { break }
        u.removeLast()
    }
    if !u.lowercased().hasPrefix("http") { u = "https://" + u }
    return u.count > 10 ? u : nil
}

struct LinkKarti: View {
    let metin: String
    @State private var veri: LinkVeri?
    @State private var oran: CGFloat = 1.91
    var body: some View {
        let url = ilkLink(metin)
        Group {
            if let v = veri, url != nil {
                Button { if let u = URL(string: v.url) { NSWorkspace.shared.open(u) } } label: { kart(v) }
                    .buttonStyle(.plain).help(v.url)
                    .contextMenu {
                        Button("Bağlantıyı aç") { if let u = URL(string: v.url) { NSWorkspace.shared.open(u) } }
                        Button("Bağlantıyı kopyala") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(v.url, forType: .string) }
                    }
            }
        }
        .task(id: url) {
            guard let url else { veri = nil; return }
            if let h = LinkOnbellek.hazir[url] { veri = h; return }
            veri = nil
            if LinkOnbellek.yok.contains(url) { return }
            try? await Task.sleep(nanoseconds: 900_000_000)   // Paşam yazarken bağlantı parça parça gelir
            if Task.isCancelled { return }
            if let v = await MedyaAg.link(url) { LinkOnbellek.hazir[url] = v; veri = v } else { LinkOnbellek.yok.insert(url) }
        }
    }
    @ViewBuilder func kart(_ v: LinkVeri) -> some View {
        let gorsel = v.gorsel.isEmpty ? nil : MedyaAg.adres("link_gorsel/" + v.gorsel)
        let genis = oran >= 1.3
        VStack(alignment: .leading, spacing: 0) {
            if let gorsel, genis {
                UzakResim(url: gorsel, doldur: true) { s in if s.height > 0 { oran = s.width / s.height } }
                    .frame(width: 236, height: 236 / min(2.6, max(1.3, oran))).clipped()
            }
            HStack(alignment: .top, spacing: 7) {
                if let gorsel, !genis {
                    UzakResim(url: gorsel, doldur: true).frame(width: 46, height: 46).clipShape(RoundedRectangle(cornerRadius: 5))
                }
                VStack(alignment: .leading, spacing: 2) {
                    if !v.baslik.isEmpty { Text(v.baslik).font(.system(size: 12, weight: .semibold)).foregroundColor(TR.metin).lineLimit(2) }
                    if !v.aciklama.isEmpty { Text(v.aciklama).font(.system(size: 11)).foregroundColor(TR.metin2).lineLimit(3) }
                    Text(!v.site.isEmpty && v.site.lowercased() != v.alan ? "\(v.site) · \(v.alan)" : v.alan)
                        .font(.system(size: 10)).foregroundColor(TR.metin3).lineLimit(1)
                }
                Spacer(minLength: 0)
            }.padding(8)
        }
        .frame(width: 236)
        .background(TR.yuzey)
        .overlay(alignment: .leading) { Rectangle().fill(TR.vurgu).frame(width: 3) }
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(TR.kenar, lineWidth: 1))
    }
}
