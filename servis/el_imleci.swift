// Paşam'ın eli: asistan ya da ajanlar ekranı fare/klavyeyle kullanırken (servis/fare sarmalayıcısı üzerinden)
// gerçek imlecin üstünde huysuz bir el çizer; kullanıcı kimin fareyi oynattığını anlar.
// - Tıklamayı geçiren (ignoresMouseEvents), en üstte duran küçük şeffaf bir pencere imleci izler (her ekranda, Retina dahil).
// - Sinyaller Darwin bildirimi (notifyutil -p, CFNotificationCenterGetDarwinNotifyCenter ile dinlenir):
//   .goster (fare komutu başladı) | .tik / .yaz / .son (komut bitti) | .cekim (ekran.sh: çekim süresince kısa gizlen,
//   el görüntüdeki içeriği örtmesin) | .bitti (servis: Paşam'ın turu bitti, sahip beyinse) | .gizle (hemen kapan).
// - Ekran oturumu: el komut aralarında da (bakarken, düşünürken) görünür kalır. Biter: sahip süreç (fareyi çalıştıran
//   claude, /tmp/pasam-el-sahip) ölünce, .bitti/.gizle gelince, kullanıcı fareyi kendisi oynatınca ya da OTURUM sn
//   komut gelmezse. Bitince com.pasam.el.kapandi yollar (Paşam.app çentikten eski hâline döner).
// - Görünmezken zamanlayıcı yok (CPU yemez); 30 dk sinyal gelmezse süreç kendini kapatır. Tek örnek: flock kilidi.
// Derleme: servis/fare kaynak daha yeniyse kendisi derler (xcrun swiftc -O el_imleci.swift -o el-imleci).
// Deneme: ./el-imleci --deneme  (5 sn boyunca el görünür, ortada bir tık animasyonu)
import AppKit
import Darwin

let kilit = open(NSTemporaryDirectory() + "pasam-el-imleci.lock", O_CREAT | O_RDWR, 0o644)
if kilit < 0 || flock(kilit, LOCK_EX | LOCK_NB) != 0 { exit(0) }

// Sistem imlecini gizleme: arka plan süreci CGDisplayHideCursor'ı ancak bu özel bağlantı özelliğiyle kullanabilir.
// Gizleme tutmazsa (CGCursorIsVisible) el imlecin altına kayar, parmak ucu imlecin ucunu gösterir; üst üste binmez.
// İmleç el kaybolunca, SIGTERM/SIGINT/SIGHUP'ta ve çıkışta MUTLAKA geri gösterilir (süreç ölse de WindowServer
// bağlantıyla birlikte gizlemeyi bırakır).
typealias CGSBaglanti = Int32
@_silgen_name("_CGSDefaultConnection") func _CGSDefaultConnection() -> CGSBaglanti
@_silgen_name("CGSSetConnectionProperty")
func CGSSetConnectionProperty(_ c: CGSBaglanti, _ hedef: CGSBaglanti, _ anahtar: CFString, _ deger: CFTypeRef) -> CGError
@_silgen_name("CGCursorIsVisible") func CGCursorIsVisible() -> Bool

var imlecGizli = false
func imleciGizle() -> Bool {
    if !imlecGizli { CGDisplayHideCursor(CGMainDisplayID()); imlecGizli = true }
    return !CGCursorIsVisible()
}
func imleciGoster() {
    if imlecGizli { CGDisplayShowCursor(CGMainDisplayID()); imlecGizli = false }
}
atexit { imleciGoster() }
for sg in [SIGTERM, SIGINT, SIGHUP, SIGQUIT] { signal(sg) { _ in imleciGoster(); exit(0) } }

let PENCERE: CGFloat = 120
let UC = CGPoint(x: 34, y: 30)          // parmak ucu (pencere içinde, üstten) = imlecin sıcak noktası
let OTURUM = 120.0                       // son fare/ekran sinyalinden sonra en çok bu kadar görünür kalır (sn)
let SOLMA = 0.3

final class ElGorunum: NSView {
    var olcek: CGFloat = 1, saydamlik: CGFloat = 1, basma: CGFloat = 0, sicrama: CGFloat = 0
    var halka: CGFloat = -1              // 0…1 tık dalgası, <0 yok
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    private static let cizgi = NSColor(calibratedRed: 0.13, green: 0.12, blue: 0.16, alpha: 1)
    private static let ten = NSColor(calibratedRed: 0.98, green: 0.94, blue: 0.86, alpha: 1)
    private static let turuncu = NSColor(calibratedRed: 1.0, green: 0.42, blue: 0.13, alpha: 1)
    private static let koyuTuruncu = NSColor(calibratedRed: 0.80, green: 0.27, blue: 0.06, alpha: 1)

    private func yuvarlak(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ r: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: NSRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0), xRadius: r, yRadius: r)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.clear(bounds)
        g.setAlpha(saydamlik)

        if halka >= 0 {   // tık dalgası: parmak ucunda genişleyen turuncu halka
            let r = 5 + 20 * halka
            let h = NSBezierPath(ovalIn: NSRect(x: UC.x - r, y: UC.y - r, width: 2 * r, height: 2 * r))
            h.lineWidth = 3 * (1 - halka) + 0.5
            ElGorunum.turuncu.withAlphaComponent(1 - halka).setStroke(); h.stroke()
        }

        // yerel koordinat: parmak ucu (0,0), el aşağı-sağa uzanır; basınca uca doğru küçülür
        g.saveGState()
        g.translateBy(x: UC.x, y: UC.y - sicrama)
        g.rotate(by: -0.42)
        let s = 0.95 * olcek * (1 - 0.16 * basma)
        g.scaleBy(x: s, y: s)
        g.translateBy(x: 0, y: 1.5 + 4 * basma)   // basarken parmak biraz "gömülür"

        var bas = AffineTransform(translationByX: 3, byY: -34)   // başparmak, kökü etrafında biraz döner
        bas.append(AffineTransform(rotationByDegrees: -22)); bas.append(AffineTransform(translationByX: -3, byY: 34))
        let bashParmak = yuvarlak(-18, 29, -2, 39, 5); bashParmak.transform(using: bas)
        let avuc = yuvarlak(-7.5, 17, 25, 52, 10)
        let k1 = yuvarlak(4, 16, 13, 28, 4.5), k2 = yuvarlak(12, 18, 21, 29.5, 4.5), k3 = yuvarlak(19.5, 21, 26.5, 31, 3.5)
        let isaret = yuvarlak(-5.5, 0, 5.5, 28, 5.5)
        let kol = yuvarlak(-9.5, 50, 26.5, 61, 3.5)
        let parcalar = [bashParmak, avuc, k1, k2, k3, isaret, kol]

        // gölge + kalın dış çizgi (önce hepsi), sonra dolgu: tek parça siluet çıkar
        g.saveGState()
        g.setShadow(offset: CGSize(width: 1.5, height: 3), blur: 4, color: NSColor.black.withAlphaComponent(0.35).cgColor)
        ElGorunum.cizgi.setStroke()
        for p in parcalar { p.lineWidth = 4.2; p.lineJoinStyle = .round; p.stroke() }
        g.restoreGState()
        ElGorunum.ten.setFill()
        for p in parcalar.dropLast() { p.fill() }
        ElGorunum.turuncu.setFill(); kol.fill()
        ElGorunum.koyuTuruncu.setFill(); yuvarlak(-9.5, 57, 26.5, 61, 2).fill()   // kolluğun alt bandı

        // iç çizgiler: kıvrık parmak ayrımları, işaret parmağı, tırnak
        ElGorunum.cizgi.setStroke()
        for p in [k1, k2, k3, isaret, kol] { p.lineWidth = 1.5; p.stroke() }
        let tirnak = yuvarlak(-3, 2.2, 3, 7.5, 2.5); tirnak.lineWidth = 1.1; tirnak.stroke()

        // huysuz surat (elin sırtında): çatık kaşlar, küçük gözler, aşağı kıvrık ağız
        ElGorunum.cizgi.setFill()
        NSBezierPath(ovalIn: NSRect(x: 3.6, y: 37, width: 3.8, height: 4.8)).fill()
        NSBezierPath(ovalIn: NSRect(x: 13.6, y: 37, width: 3.8, height: 4.8)).fill()
        let kas = NSBezierPath(); kas.lineWidth = 2.1; kas.lineCapStyle = .round
        kas.move(to: NSPoint(x: 1.6, y: 32.6)); kas.line(to: NSPoint(x: 8.4, y: 35.8))
        kas.move(to: NSPoint(x: 19.4, y: 32.6)); kas.line(to: NSPoint(x: 12.6, y: 35.8))
        kas.stroke()
        let agiz = NSBezierPath(); agiz.lineWidth = 1.6; agiz.lineCapStyle = .round
        agiz.move(to: NSPoint(x: 6.5, y: 47.6)); agiz.curve(to: NSPoint(x: 14.5, y: 47.6),
                                                         controlPoint1: NSPoint(x: 8.5, y: 44.6), controlPoint2: NSPoint(x: 12.5, y: 44.6))
        agiz.stroke()
        g.restoreGState()
    }
}

@MainActor final class El {
    let panel: NSPanel
    let gorunum = ElGorunum(frame: NSRect(x: 0, y: 0, width: PENCERE, height: PENCERE))
    var zamanlayici: Timer?
    var sonSinyal = 0.0, acilis = 0.0, tik = -10.0, yaz = -10.0, sonKonum = CGPoint(x: -1, y: -1)
    var komutBasi = -100.0, komutSonu = -100.0   // fare komutu sürüyor mu (goster … son/tik/yaz)
    var sahip: pid_t = 0, sonSahipKontrol = 0.0
    var bitis = -1.0                     // >=0: solarak kapanıyor (başlangıç zamanı)
    var cekimSonu = -1.0                 // ekran.sh çekimi: bu zamana kadar gizli
    var ciz = true
    var cikis: DispatchWorkItem?
    var kaydir = CGPoint.zero            // imleç gizlenemezse: el imlecin altına iner, parmak ucu imlecin ucunu gösterir

    init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: PENCERE, height: PENCERE),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.cursorWindow)) - 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = gorunum
    }

    var simdi: Double { CACurrentMediaTime() }

    var acik: Bool { zamanlayici != nil }

    func sinyal(_ tur: String) {
        let t = simdi
        switch tur {
        case "gizle": kapat(); return
        case "bitti": if acik { sol(t) }; return
        case "cekim":   // ekran.sh: yalnız oturum sürüyorsa kısa gizlen, oturum da uzar
            guard acik else { return }
            cekimSonu = t + 0.6; sonSinyal = t; panel.orderOut(nil); return
        default: break
        }
        if !acik {
            acilis = t; bitis = -1
            kaydir = imleciGizle() ? .zero : CGPoint(x: -1, y: -21)
            konumla(zorla: true); panel.orderFrontRegardless(); baslat()
        } else if imlecGizli && CGCursorIsVisible() {
            // macOS imleci kendiliğinden geri getirdiyse yeniden gizle
            CGDisplayShowCursor(CGMainDisplayID()); imlecGizli = false
            kaydir = imleciGizle() ? .zero : CGPoint(x: -1, y: -21)
        }
        if bitis >= 0 { bitis = -1; acilis = t - 1; panel.orderFrontRegardless() }   // solarken yeni komut: geri gel
        sonSinyal = t
        if tur == "goster" {
            komutBasi = t
            if let y = try? String(contentsOfFile: "/tmp/pasam-el-sahip", encoding: .utf8), let p = pid_t(y.trimmingCharacters(in: .whitespacesAndNewlines)) { sahip = p }
        } else { komutSonu = t; sonKonum = NSEvent.mouseLocation }
        if tur == "tik" { tik = t } else if tur == "yaz" { yaz = t }
        ciz = true
        cikis?.cancel()
        let w = DispatchWorkItem { exit(0) }   // uzun süre sinyal yoksa kapan
        cikis = w; DispatchQueue.main.asyncAfter(deadline: .now() + 1800, execute: w)
    }

    /// oturumu bitir: el solar, imleç geri gelir
    func sol(_ t: Double) { if bitis < 0 { bitis = t; imleciGoster() } }

    func kapat() {
        let acikti = acik
        zamanlayici?.invalidate(); zamanlayici = nil; panel.orderOut(nil); imleciGoster()
        bitis = -1; sahip = 0
        if acikti { CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                                        CFNotificationName("com.pasam.el.kapandi" as CFString), nil, nil, true) }
    }

    func baslat() {
        let z = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.kare() } }
        RunLoop.main.add(z, forMode: .common); zamanlayici = z
    }

    func konumla(zorla: Bool = false) {
        var m = NSEvent.mouseLocation
        if !zorla && m == sonKonum { return }
        sonKonum = m
        m.x += kaydir.x; m.y += kaydir.y
        panel.setFrameOrigin(NSPoint(x: (m.x - UC.x).rounded(), y: (m.y - (PENCERE - UC.y)).rounded()))
    }

    var komutSuruyor: Bool { komutBasi > komutSonu && simdi - komutBasi < 15 }

    func kare() {
        let t = simdi
        let fare = NSEvent.mouseLocation
        // kullanıcı fareyi kendisi oynattı (komut sürmüyorken): el çekilir, imleç ona kalır
        if bitis < 0 && !komutSuruyor && t - komutSonu > 0.5 && t - acilis > 0.5 && fare != sonKonum && sonKonum.x >= 0
            && CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .mouseMoved) < 0.3 {
            sol(t)
        }
        konumla()
        if bitis < 0 && t - sonSahipKontrol > 1 {
            sonSahipKontrol = t
            if sahip > 1 && kill(sahip, 0) != 0 && errno == ESRCH { sol(t) }   // fareyi kullanan ajan/claude bitti
            if t - sonSinyal > OTURUM { sol(t) }
        }
        if bitis >= 0 && t - bitis > SOLMA { kapat(); return }
        if cekimSonu >= 0 && t >= cekimSonu { cekimSonu = -1; panel.orderFrontRegardless(); ciz = true }
        let a = t - acilis
        let animasyon = a < 0.3 || bitis >= 0 || t - tik < 0.5 || t - yaz < 0.55
        guard animasyon || ciz else { return }   // boşta beklerken yeniden çizme (CPU)
        ciz = animasyon
        // açılış: hafif zıplayarak büyür; kapanış: solar
        let ac = min(1, a / 0.22), c = 1.70158   // easeOutBack
        gorunum.olcek = 0.55 + 0.45 * (1 + (c + 1) * pow(ac - 1, 3) + c * pow(ac - 1, 2))
        gorunum.saydamlik = min(ac * 1.5, 1) * (bitis >= 0 ? max(0, 1 - (t - bitis) / SOLMA) : 1)
        let tp = (t - tik) / 0.28
        gorunum.basma = (0..<1).contains(tp) ? sin(.pi * tp) : 0
        let hp = (t - tik) / 0.45
        gorunum.halka = (0..<1).contains(hp) ? hp : -1
        let yp = (t - yaz) / 0.5
        gorunum.sicrama = (0..<1).contains(yp) ? 2.5 * abs(sin(3 * .pi * yp)) : 0
        gorunum.needsDisplay = true
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
// bağlantı NSApplication ile kurulur: özellik ondan SONRA ayarlanmalı, yoksa gizleme tutmaz
let baglanti = _CGSDefaultConnection()
_ = CGSSetConnectionProperty(baglanti, baglanti, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
let el = MainActor.assumeIsolated { El() }
let merkez = CFNotificationCenterGetDarwinNotifyCenter()
for tur in ["goster", "tik", "yaz", "son", "cekim", "bitti", "gizle"] {
    CFNotificationCenterAddObserver(merkez, nil, { _, _, ad, _, _ in
        guard let ad = ad?.rawValue as String? else { return }
        let tur = String(ad.split(separator: ".").last ?? "goster")
        DispatchQueue.main.async { MainActor.assumeIsolated { el.sinyal(tur) } }
    }, "com.pasam.el.\(tur)" as CFString, nil, .deliverImmediately)
}
MainActor.assumeIsolated {
    el.sinyal("goster")   // fare sarmalayıcısı başlatınca ilk sinyali kaçırmış olabilir
    if CommandLine.arguments.contains("--deneme") {
        for i in 1...8 { DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.6) { el.sinyal(i % 3 == 0 ? "tik" : "yaz") } }
    }
}
app.run()
