// Paşam "Mac Ekranı" yardımcısı: ana ekranı ScreenCaptureKit ile JPEG kare olarak yakalar,
// telefondan gelen dokunma / klavye komutlarını Quartz (CGEvent) olaylarına çevirir,
// odaktaki öğenin metin alanı olup olmadığını Erişilebilirlik API'siyle izler.
//
// mac_ekran.py bunu alt süreç olarak çalıştırır:
//   stdin  ← satır başına bir JSON komut   {"k":"tik","u":0.5,"v":0.5,"n":1} …
//   stdout → satır başına bir JSON olay    {"tip":"ekran_kare",…} {"tip":"ekran_odak",…} {"tip":"ekran_bilgi",…}
// stdin kapanınca (servis öldü / akış durdu) kendini kapatır.
//
// Deneme kipleri (betikle test için):
//   mac-ekran-yardimci --bilgi            ekran boyutları (nokta / piksel / ölçek)
//   mac-ekran-yardimci --kare <yol.jpg>   tek kare yakalayıp dosyaya yazar
//   mac-ekran-yardimci --esle <u> <v>     normalize koordinatı Mac nokta koordinatına çevirir
//   mac-ekran-yardimci --odak             odaktaki öğe bilgisi
//   mac-ekran-yardimci --imlec <u> <v>    imleci oraya götürür, okunan konumu yazar, eski yerine geri koyar (tıklamaz)
import AppKit
import ApplicationServices
import CoreGraphics
import CoreImage
import CoreMedia
import Foundation
import ScreenCaptureKit

// ---------------- çıktı ----------------
let yazmaKuyrugu = DispatchQueue(label: "yaz")
// Yazılmayı bekleyen kare sayısı: okuyan taraf (servis) yavaşlarsa kareler bellekte birikmesin, yenisi atlanır.
let kareSayacKilidi = NSLock()
var yazilmayiBekleyenKare = 0
func yay(_ s: [String: Any]) {
    guard let d = try? JSONSerialization.data(withJSONObject: s) else { return }
    yazmaKuyrugu.async {
        FileHandle.standardOutput.write(d + Data([0x0A]))
    }
}
/// Kare yayını: önceki kareler hâlâ yazılmayı bekliyorsa bunu at (en çok 2 bekleyen).
func kareYay(_ s: [String: Any]) -> Bool {
    kareSayacKilidi.lock()
    if yazilmayiBekleyenKare >= 2 { kareSayacKilidi.unlock(); return false }
    yazilmayiBekleyenKare += 1
    kareSayacKilidi.unlock()
    guard let d = try? JSONSerialization.data(withJSONObject: s) else {
        kareSayacKilidi.lock(); yazilmayiBekleyenKare -= 1; kareSayacKilidi.unlock(); return false
    }
    yazmaKuyrugu.async {
        FileHandle.standardOutput.write(d + Data([0x0A]))
        kareSayacKilidi.lock(); yazilmayiBekleyenKare -= 1; kareSayacKilidi.unlock()
    }
    return true
}

// ---------------- ekran / koordinat ----------------
func anaEkran() -> CGDirectDisplayID { CGMainDisplayID() }

/// Telefondan gelen normalize (0…1) koordinatı Mac'in küresel nokta (point) koordinatına çevirir.
/// Kare piksel boyutundan bağımsızdır: Retina'da piksel = 2 × nokta, ama CGEvent noktayla çalışır.
func esle(_ u: Double, _ v: Double) -> CGPoint {
    let b = CGDisplayBounds(anaEkran())
    let uu = min(max(u, 0), 1), vv = min(max(v, 0), 1)
    // kenarda tam dışarı taşmasın (son piksel = genişlik - 1)
    return CGPoint(x: b.minX + min(uu * b.width, b.width - 1), y: b.minY + min(vv * b.height, b.height - 1))
}

func ekranBilgisi() -> [String: Any] {
    let id = anaEkran()
    let b = CGDisplayBounds(id)
    let pg = CGDisplayPixelsWide(id), py = CGDisplayPixelsHigh(id)
    var pikselG = pg, pikselY = py
    if let mod = CGDisplayCopyDisplayMode(id) { pikselG = mod.pixelWidth; pikselY = mod.pixelHeight }
    return ["tip": "ekran_bilgi", "nokta_g": b.width, "nokta_y": b.height, "x": b.minX, "y": b.minY,
            "piksel_g": pikselG, "piksel_y": pikselY, "olcek": b.width > 0 ? Double(pikselG) / b.width : 1,
            "ekran_sayisi": ekranSayisi()]
}

func ekranSayisi() -> Int {
    var n: UInt32 = 0
    CGGetActiveDisplayList(0, nil, &n)
    return Int(n)
}

// ---------------- fare / klavye ----------------
let kaynak = CGEventSource(stateID: .hidSystemState)

func gonder(_ e: CGEvent?) { e?.post(tap: .cghidEventTap) }

func fareOlay(_ tur: CGEventType, _ p: CGPoint, _ dugme: CGMouseButton = .left, tik: Int64 = 1) {
    let e = CGEvent(mouseEventSource: kaynak, mouseType: tur, mouseCursorPosition: p, mouseButton: dugme)
    e?.setIntegerValueField(.mouseEventClickState, value: tik)
    gonder(e)
}

func tikla(_ p: CGPoint, adet: Int) {
    fareOlay(.mouseMoved, p)
    usleep(15_000)
    for i in 1...max(1, min(adet, 3)) {
        fareOlay(.leftMouseDown, p, tik: Int64(i))
        usleep(8_000)
        fareOlay(.leftMouseUp, p, tik: Int64(i))
        if i < adet { usleep(40_000) }
    }
}

func sagTikla(_ p: CGPoint) {
    fareOlay(.mouseMoved, p)
    usleep(15_000)
    fareOlay(.rightMouseDown, p, .right)
    usleep(8_000)
    fareOlay(.rightMouseUp, p, .right)
}

var surukluyor = false
var sonSurukleNokta = CGPoint.zero
var sonSurukleZaman = Date()
// Telefondan ~30-60/sn nokta gelir; aradaki boşluğu küçük adımlarla doldur (doğrulama kaydırıcıları gibi
// hareketi izleyen sayfalar "ışınlanma" görmesin, akıcı sürüklensin).
func surukleAra(_ p: CGPoint) {
    let a = sonSurukleNokta
    let d = hypot(p.x - a.x, p.y - a.y)
    let adim = min(12, Int(d / 6))
    if adim > 1 {
        for i in 1..<adim {
            let t = CGFloat(i) / CGFloat(adim)
            fareOlay(.leftMouseDragged, CGPoint(x: a.x + (p.x - a.x) * t, y: a.y + (p.y - a.y) * t))
            usleep(1_500)
        }
    }
    fareOlay(.leftMouseDragged, p)
    sonSurukleNokta = p
}
func surukle(_ faz: String, _ p: CGPoint) {
    sonSurukleZaman = Date()
    switch faz {
    case "bas":
        if surukluyor { fareOlay(.leftMouseUp, sonSurukleNokta); usleep(8_000) }
        fareOlay(.mouseMoved, p); usleep(10_000)
        fareOlay(.leftMouseDown, p); surukluyor = true; sonSurukleNokta = p
    case "hareket":
        if surukluyor { surukleAra(p) } else { fareOlay(.mouseMoved, p) }
    default:  // "birak"
        if surukluyor { surukleAra(p); usleep(8_000); fareOlay(.leftMouseUp, p) }
        surukluyor = false
    }
}
// güvenlik: bırakma hiç gelmezse (bağlantı koptu, akış kapandı) tuş Mac'te basılı kalmasın
func surukleyiKapat() {
    if surukluyor { fareOlay(.leftMouseUp, sonSurukleNokta); surukluyor = false }
}

func kaydir(dx: Double, dy: Double, p: CGPoint?) {
    if let p { fareOlay(.mouseMoved, p) }
    let e = CGEvent(scrollWheelEvent2Source: kaynak, units: .pixel, wheelCount: 2,
                    wheel1: Int32(max(-2000, min(2000, dy))), wheel2: Int32(max(-2000, min(2000, dx))), wheel3: 0)
    gonder(e)
}

func tusBas(_ kod: CGKeyCode, bayrak: CGEventFlags = []) {
    let a = CGEvent(keyboardEventSource: kaynak, virtualKey: kod, keyDown: true)
    a?.flags = bayrak
    gonder(a)
    usleep(5_000)
    let b = CGEvent(keyboardEventSource: kaynak, virtualKey: kod, keyDown: false)
    b?.flags = bayrak
    gonder(b)
}

let TUSLAR: [String: CGKeyCode] = [
    "sil": 51, "enter": 36, "esc": 53, "tab": 48, "bosluk": 49, "ileri_sil": 117,
    "sol": 123, "sag": 124, "asagi": 125, "yukari": 126,
]
let OK_TUSLARI: Set<CGKeyCode> = [123, 124, 125, 126]

func tus(_ ad: String) {
    guard let kod = TUSLAR[ad] else { return }
    tusBas(kod, bayrak: OK_TUSLARI.contains(kod) ? [.maskSecondaryFn, .maskNumericPad] : [])
}

/// Metni klavye düzeninden bağımsız yazar (Türkçe karakterler dahil): olayın Unicode dizesi doğrudan verilir.
func yaz(_ metin: String) {
    var parca: [UniChar] = []
    func bosalt() {
        guard !parca.isEmpty else { return }
        for asagi in [true, false] {
            let e = CGEvent(keyboardEventSource: kaynak, virtualKey: 0, keyDown: asagi)
            e?.flags = []
            parca.withUnsafeBufferPointer { e?.keyboardSetUnicodeString(stringLength: parca.count, unicodeString: $0.baseAddress) }
            gonder(e)
        }
        parca.removeAll()
        usleep(4_000)
    }
    for ch in metin {
        if ch == "\n" || ch == "\r" { bosalt(); tus("enter"); continue }
        if ch == "\t" { bosalt(); tus("tab"); continue }
        let birimler = Array(String(ch).utf16)
        if parca.count + birimler.count > 16 { bosalt() }
        parca.append(contentsOf: birimler)
    }
    bosalt()
}

/// Masaüstleri (Spaces) arası geçiş: ctrl + sol/sağ ok (Mission Control kısayolu).
func masaustu(_ yon: String) {
    let ok: CGKeyCode = yon == "sol" ? 123 : 124
    let ctrl: CGKeyCode = 59
    let c1 = CGEvent(keyboardEventSource: kaynak, virtualKey: ctrl, keyDown: true); c1?.flags = .maskControl; gonder(c1)
    usleep(10_000)
    tusBas(ok, bayrak: [.maskControl, .maskSecondaryFn, .maskNumericPad])
    usleep(10_000)
    let c2 = CGEvent(keyboardEventSource: kaynak, virtualKey: ctrl, keyDown: false); c2?.flags = []; gonder(c2)
}

// ---------------- odak (Erişilebilirlik) ----------------
let METIN_ROLLERI: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField", "AXSecureTextField"]

func axDeger(_ e: AXUIElement, _ ad: String) -> AnyObject? {
    var v: AnyObject?
    return AXUIElementCopyAttributeValue(e, ad as CFString, &v) == .success ? v : nil
}

/// (metin alanı mı, rol, alt rol, erişilebilirlik izni var mı)
func odakBilgisi() -> (Bool, String, String, Bool) {
    guard AXIsProcessTrusted() else { return (false, "", "", false) }
    let sistem = AXUIElementCreateSystemWide()
    AXUIElementSetMessagingTimeout(sistem, 0.3)
    guard let o = axDeger(sistem, kAXFocusedUIElementAttribute as String) else { return (false, "", "", true) }
    let oge = o as! AXUIElement
    AXUIElementSetMessagingTimeout(oge, 0.3)
    let rol = axDeger(oge, kAXRoleAttribute as String) as? String ?? ""
    let alt = axDeger(oge, kAXSubroleAttribute as String) as? String ?? ""
    var metin = METIN_ROLLERI.contains(rol) || alt == "AXSearchField" || alt == "AXSecureTextField"
    if !metin {
        // web sayfalarındaki contenteditable (Chrome/Safari): öğe ya da atası düzenlenebilir
        if axDeger(oge, "AXEditableAncestor") != nil { metin = true }
    }
    return (metin, rol, alt, true)
}

// ---------------- yakalama (ScreenCaptureKit) ----------------
final class Yakalayici: NSObject, SCStreamOutput, SCStreamDelegate {
    var akis: SCStream?
    var genislik = 1024
    var kalite = 0.5
    var fps = 8
    let ci = CIContext(options: [.useSoftwareRenderer: false])
    let kuyruk = DispatchQueue(label: "kare", qos: .userInitiated)
    var sonUzunluk = -1
    var sonOrnek = Data()
    var sira = 0
    var tekKare: ((Data, Int, Int) -> Void)?
    var ekranG = 1.0, ekranY = 1.0

    func ayar() -> SCStreamConfiguration {
        let c = SCStreamConfiguration()
        let g = max(320, min(genislik, Int(ekranG * 2)))
        c.width = g
        c.height = Int((Double(g) * ekranY / ekranG).rounded())
        c.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(fps))
        c.queueDepth = 3
        c.showsCursor = true
        c.pixelFormat = kCVPixelFormatType_32BGRA
        c.scalesToFit = true
        return c
    }

    func basla() async throws {
        let icerik = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let ekran = icerik.displays.first(where: { $0.displayID == anaEkran() }) ?? icerik.displays.first else {
            throw NSError(domain: "pasam", code: 1, userInfo: [NSLocalizedDescriptionKey: "ekran bulunamadı"])
        }
        ekranG = Double(ekran.width); ekranY = Double(ekran.height)
        let filtre = SCContentFilter(display: ekran, excludingWindows: [])
        let a = SCStream(filter: filtre, configuration: ayar(), delegate: self)
        try a.addStreamOutput(self, type: .screen, sampleHandlerQueue: kuyruk)
        try await a.startCapture()
        akis = a
    }

    func guncelle() {
        guard let a = akis else { return }
        sonUzunluk = -1   // yeni boyutta ilk kare atlanmasın
        a.updateConfiguration(ayar()) { h in if let h { yay(["tip": "ekran_hata", "metin": "ayar: \(h.localizedDescription)"]) } }
    }

    func dur() {
        akis?.stopCapture { _ in }
        akis = nil
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        yay(["tip": "ekran_hata", "metin": "yakalama durdu: \(error.localizedDescription)"])
        exit(3)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        // sürekli çalışan kuyrukta geçici nesneler (JPEG verisi, CIImage) birikmesin
        autoreleasepool { kareIsle(sb, type) }
    }

    func kareIsle(_ sb: CMSampleBuffer, _ type: SCStreamOutputType) {
        guard type == .screen, sb.isValid else { return }
        // yalnız yeni içerikli kareler: ekran değişmezse ScreenCaptureKit "idle" bildirir → atla
        if let ekler = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
           let ham = ekler.first?[.status] as? Int, let durum = SCFrameStatus(rawValue: ham), durum != .complete {
            return
        }
        guard let pb = sb.imageBuffer else { return }
        let resim = CIImage(cvPixelBuffer: pb)
        let renk = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let jpeg = ci.jpegRepresentation(of: resim, colorSpace: renk,
                                               options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): kalite])
        else { return }
        let g = CVPixelBufferGetWidth(pb), y = CVPixelBufferGetHeight(pb)
        if let t = tekKare { tekKare = nil; t(jpeg, g, y); return }
        // imleç kıpırtısı dışında aynı kalan kareleri de at (boyut + örnek baytlar aynıysa)
        let ornek = jpeg.count > 4096 ? jpeg.subdata(in: (jpeg.count / 2)..<(jpeg.count / 2 + 2048)) : jpeg
        if jpeg.count == sonUzunluk && ornek == sonOrnek { return }
        sira += 1
        // atlanırsa "son kare" sayılmasın: ekran sonra durursa en yeni hâli yine gitsin
        if kareYay(["tip": "ekran_kare", "veri": jpeg.base64EncodedString(), "g": g, "y": y, "n": sira]) {
            sonUzunluk = jpeg.count; sonOrnek = ornek
        }
    }
}

// ---------------- komutlar ----------------
let yakalayici = Yakalayici()
var sonOdak: (Bool, String) = (false, "?")
// Fare/klavye komutları kendi seri kuyruğunda; odak yoklaması (Erişilebilirlik çağrıları, meşgul uygulamada
// her biri 0,3 sn'ye kadar bekleyebilir) ayrı kuyrukta. Eskiden ikisi de ana iş parçacığındaydı: odak yoklaması
// takılınca tıklamalar sıraya girip gecikiyor / topluca gidiyordu.
let girdiKuyrugu = DispatchQueue(label: "girdi", qos: .userInteractive)
let odakKuyrugu = DispatchQueue(label: "odak", qos: .utility)

func odakYokla(zorla: Bool = false) {
    let (metin, rol, alt, izin) = odakBilgisi()
    if zorla || metin != sonOdak.0 || rol != sonOdak.1 {
        sonOdak = (metin, rol)
        yay(["tip": "ekran_odak", "metin": metin, "rol": rol, "alt_rol": alt, "izin": izin])
    }
}

func komut(_ m: [String: Any]) {
    let k = m["k"] as? String ?? ""
    let u = (m["u"] as? NSNumber)?.doubleValue ?? 0.5
    let v = (m["v"] as? NSNumber)?.doubleValue ?? 0.5
    switch k {
    case "tik": tikla(esle(u, v), adet: (m["n"] as? NSNumber)?.intValue ?? 1)
    case "sag": sagTikla(esle(u, v))
    case "surukle": surukle(m["faz"] as? String ?? "birak", esle(u, v))
    case "kaydir":
        kaydir(dx: (m["dx"] as? NSNumber)?.doubleValue ?? 0, dy: (m["dy"] as? NSNumber)?.doubleValue ?? 0,
               p: m["u"] != nil ? esle(u, v) : nil)
    case "yaz": yaz(m["metin"] as? String ?? "")
    case "tus": tus(m["ad"] as? String ?? "")
    case "masaustu": masaustu(m["yon"] as? String ?? "sag")
    case "ayar":
        if let g = (m["genislik"] as? NSNumber)?.intValue { yakalayici.genislik = max(320, min(g, 4096)) }
        if let q = (m["kalite"] as? NSNumber)?.doubleValue { yakalayici.kalite = max(0.2, min(q, 0.9)) }
        if let f = (m["fps"] as? NSNumber)?.intValue { yakalayici.fps = max(1, min(f, 15)) }
        yakalayici.guncelle()
    case "bilgi": yay(ekranBilgisi())
    default: break
    }
    if ["tik", "sag", "tus", "yaz"].contains(k) {
        // tıklama/tuştan hemen sonra odak değişmiş olabilir: kısa gecikmeyle yokla
        odakKuyrugu.asyncAfter(deadline: .now() + 0.25) { odakYokla() }
    }
}

// ---------------- giriş noktası ----------------
_ = NSApplication.shared   // WindowServer bağlantısı (ScreenCaptureKit komut satırında bunu ister)
let arg = CommandLine.arguments

func bekleVeCik(_ kod: Int32 = 0) { yazmaKuyrugu.sync {}; exit(kod) }

if arg.count > 1 {
    switch arg[1] {
    case "--bilgi":
        yay(ekranBilgisi()); bekleVeCik()
    case "--esle" where arg.count >= 4:
        let p = esle(Double(arg[2]) ?? 0, Double(arg[3]) ?? 0)
        yay(["tip": "esle", "x": p.x, "y": p.y]); bekleVeCik()
    case "--odak":
        let (metin, rol, alt, izin) = odakBilgisi()
        yay(["tip": "ekran_odak", "metin": metin, "rol": rol, "alt_rol": alt, "izin": izin]); bekleVeCik()
    case "--imlec" where arg.count >= 4:
        let eski = CGEvent(source: nil)?.location ?? .zero
        let p = esle(Double(arg[2]) ?? 0, Double(arg[3]) ?? 0)
        fareOlay(.mouseMoved, p); usleep(120_000)
        let okunan = CGEvent(source: nil)?.location ?? .zero
        fareOlay(.mouseMoved, eski); usleep(50_000)
        yay(["tip": "imlec", "hedef_x": p.x, "hedef_y": p.y, "okunan_x": okunan.x, "okunan_y": okunan.y,
             "eski_x": eski.x, "eski_y": eski.y]); bekleVeCik()
    case "--kare" where arg.count >= 3:
        let yol = arg[2]
        if arg.count >= 4, let g = Int(arg[3]) { yakalayici.genislik = g }
        let t0 = Date()
        yakalayici.tekKare = { jpeg, g, y in
            try? jpeg.write(to: URL(fileURLWithPath: yol))
            yay(["tip": "kare", "yol": yol, "g": g, "y": y, "bayt": jpeg.count, "sure_ms": Int(Date().timeIntervalSince(t0) * 1000)])
            bekleVeCik()
        }
        Task {
            do { try await yakalayici.basla() } catch { yay(["tip": "ekran_hata", "metin": error.localizedDescription]); bekleVeCik(2) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { yay(["tip": "ekran_hata", "metin": "kare gelmedi"]); bekleVeCik(4) }
        RunLoop.main.run()
    default:
        break
    }
}

// akış kipi: genişlik / kalite / fps argüman olarak verilebilir
for (i, a) in arg.enumerated() where i + 1 < arg.count {
    if a == "--genislik", let g = Int(arg[i + 1]) { yakalayici.genislik = g }
    if a == "--kalite", let q = Double(arg[i + 1]) { yakalayici.kalite = q }
    if a == "--fps", let f = Int(arg[i + 1]) { yakalayici.fps = f }
}

yay(ekranBilgisi())
Task {
    do { try await yakalayici.basla() } catch {
        yay(["tip": "ekran_hata", "metin": "Ekran yakalanamadı (Ekran Kaydı izni?): \(error.localizedDescription)"])
        bekleVeCik(2)
    }
}
// odak izleme: değişince bildir (kendi kuyruğunda; yoklama sürerken yenisi üst üste binmez)
let odakSaati = DispatchSource.makeTimerSource(queue: odakKuyrugu)
odakSaati.schedule(deadline: .now() + 0.5, repeating: 0.5, leeway: .milliseconds(100))
odakSaati.setEventHandler { odakYokla() }
odakSaati.resume()
odakKuyrugu.async { odakYokla(zorla: true) }
// sürükleme bekçisi: 20 sn'dir sürükleme komutu gelmediyse basılı tuşu bırak
let surukleSaati = DispatchSource.makeTimerSource(queue: girdiKuyrugu)
surukleSaati.schedule(deadline: .now() + 5, repeating: 5)
surukleSaati.setEventHandler { if surukluyor && Date().timeIntervalSince(sonSurukleZaman) > 20 { surukleyiKapat() } }
surukleSaati.resume()

// komut okuyucu: stdin kapanınca çık
Thread {
    while let satir = readLine(strippingNewline: true) {
        guard let d = satir.data(using: .utf8),
              let m = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
        let k = m["k"] as? String ?? ""
        if k == "odak" { odakKuyrugu.async { odakYokla(zorla: true) }; continue }
        girdiKuyrugu.async { komut(m) }
    }
    girdiKuyrugu.sync { surukleyiKapat() }
    DispatchQueue.main.async { yakalayici.dur(); bekleVeCik() }
}.start()

RunLoop.main.run()
