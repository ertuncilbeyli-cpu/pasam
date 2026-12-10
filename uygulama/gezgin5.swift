// Masaüstü skeci: Paşam masaüstündeki ikonlarla oynuyormuş gibi yapar — YALNIZ GÖRSEL.
// Finder'a hiçbir komut gitmez, dosyalar yerinden oynamaz. İkonların ve duvar kâğıdının görüntüsü
// ScreenCaptureKit ile alınır; ikonun gerçek yeri duvar kâğıdı parçasıyla örtülür, kopyası taşınır.
// Kullanıcı fareye/klavyeye dokunduğu an (eveDon) bütün örtüler kalkar, masaüstü olduğu gibi görünür.
// Test: --skec 11 [--masa N]  (N: 0 kule, 1 değiş tokuş, 2 futbol, 3 deprem)
//       --masaustu-dokum <klasör>  (yakalanan görüntüleri ve bulunan ikon kutularını yazar, çıkar)
import AppKit
import SceneKit
import ScreenCaptureKit

struct MasaustuGoruntu {
    let ikonlar: [NSRect]    // yerel nokta (sol-alt köken)
    let ikonResmi: CGImage   // yalnız Finder masaüstü ikon penceresi (şeffaf zemin)
    let duvar: CGImage       // yalnız duvar kâğıdı
    let olcek: CGFloat
    let H: CGFloat
    let zaman: Date

    func kirp(_ r: NSRect, _ resim: CGImage) -> CGImage? {
        resim.cropping(to: CGRect(x: r.minX * olcek, y: (H - r.maxY) * olcek, width: r.width * olcek, height: r.height * olcek).integral)
    }
}

final class MasaOge {
    let yama = CALayer(), ikon = CALayer()
    let ilk: NSRect
    var p: CGPoint
    var aci: CGFloat = 0
    var v = CGVector.zero, w: CGFloat = 0
    var fizik = false, yerde = false, tasiniyor = false, gitti = false
    var boy: CGSize { ilk.size }
    init(_ r: NSRect) { ilk = r; p = CGPoint(x: r.midX, y: r.midY) }
}

/// ekrandaki masaüstü ikonlarını ve duvar kâğıdını yakalar; masaüstü görünmüyorsa (tam ekran uygulama vb.) nil
func masaustuYakala(_ e: NSScreen) async -> MasaustuGoruntu? {
    guard CGPreflightScreenCaptureAccess() else { return nil }
    let no = (e.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? CGMainDisplayID()
    guard let icerik = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
          let d = icerik.displays.first(where: { $0.displayID == no }) else { return nil }
    let ikonSeviye = Int(CGWindowLevelForKey(.desktopIconWindow))
    guard let ikonP = icerik.windows.first(where: {
        $0.windowLayer == ikonSeviye && $0.owningApplication?.bundleIdentifier == "com.apple.finder" && $0.frame.intersects(d.frame)
    }) else { return nil }
    let duvarlar = icerik.windows.filter { ($0.title ?? "").hasPrefix("Wallpaper") && $0.frame.intersects(d.frame) }
    guard !duvarlar.isEmpty else { return nil }
    let s = e.backingScaleFactor
    let c = SCStreamConfiguration()
    c.width = Int(CGFloat(d.width) * s); c.height = Int(CGFloat(d.height) * s)
    c.showsCursor = false
    c.backgroundColor = .clear
    c.shouldBeOpaque = false
    guard let ikonR = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: d, including: [ikonP]), configuration: c),
          let duvarR = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: d, including: duvarlar), configuration: c)
    else { return nil }
    let H = CGFloat(d.height)
    return MasaustuGoruntu(ikonlar: ikonKutulari(ikonR, olcek: s, H: H), ikonResmi: ikonR, duvar: duvarR, olcek: s, H: H, zaman: Date())
}

/// şeffaf ikon penceresi görüntüsünde dolu bölgeleri (ikon + adı) kümeler
func ikonKutulari(_ r: CGImage, olcek s: CGFloat, H: CGFloat) -> [NSRect] {
    let w = r.width, h = r.height
    var buf = [UInt8](repeating: 0, count: w * h * 4)
    guard let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return [] }
    ctx.draw(r, in: CGRect(x: 0, y: 0, width: w, height: h))   // buf satırları yukarıdan aşağı
    let hucrePt: CGFloat = 3
    let hp = max(1, Int(hucrePt * s))
    let gw = (w + hp - 1) / hp, gh = (h + hp - 1) / hp
    var dolu = [Bool](repeating: false, count: gw * gh)
    for y in 0..<h {
        let satir = y * w * 4
        for x in 0..<w where buf[satir + x * 4 + 3] > 60 { dolu[(y / hp) * gw + x / hp] = true }
    }
    var gorulen = [Bool](repeating: false, count: gw * gh)
    var kutular: [NSRect] = []
    let R = 2   // 2 hücreye (≈6 pt) kadar boşluk aynı öğe sayılır (ikon ile adı birleşsin)
    for i in 0..<(gw * gh) where dolu[i] && !gorulen[i] {
        var yigin = [i]; gorulen[i] = true
        var x0 = gw, x1 = 0, y0 = gh, y1 = 0, adet = 0
        while let k = yigin.popLast() {
            let kx = k % gw, ky = k / gw
            x0 = min(x0, kx); x1 = max(x1, kx); y0 = min(y0, ky); y1 = max(y1, ky); adet += 1
            for dy in -R...R { for dx in -R...R {
                let nx = kx + dx, ny = ky + dy
                guard nx >= 0, ny >= 0, nx < gw, ny < gh else { continue }
                let n = ny * gw + nx
                if dolu[n] && !gorulen[n] { gorulen[n] = true; yigin.append(n) }
            } }
        }
        let bx = CGFloat(x0) * hucrePt, ust = CGFloat(y0) * hucrePt
        let bw = CGFloat(x1 - x0 + 1) * hucrePt, bh = CGFloat(y1 - y0 + 1) * hucrePt
        guard adet >= 3 else { continue }
        kutular.append(NSRect(x: bx - 1, y: H - ust - bh - 1, width: bw + 2, height: bh + 2))
    }
    // adı (ikonun hemen altındaki yazı) ikonuyla birleştir: yazı gibi (yatay, en çok 2 satır), yatayda ikonla
    // ortalı ve en çok 24 pt aşağıda. Her ikon tek bir ad alır (alt satırdaki ikonlar birbirine yapışmasın).
    var etiketli = [Bool](repeating: false, count: kutular.count)
    func yaziGibi(_ r: NSRect) -> Bool { r.height <= 42 && r.width >= r.height * 1.6 }
    var birlesti = true
    while birlesti {
        birlesti = false
        dis: for i in kutular.indices where !etiketli[i] && !yaziGibi(kutular[i]) {
            for j in kutular.indices where j != i && yaziGibi(kutular[j]) {
                let a = kutular[i], b = kutular[j]
                let bosluk = a.minY - b.maxY
                guard bosluk > -3, bosluk < 24, abs(b.midX - a.midX) < max(14, a.width * 0.35) else { continue }
                kutular[i] = a.union(b); etiketli[i] = true
                kutular.remove(at: j); etiketli.remove(at: j)
                birlesti = true
                break dis
            }
        }
    }
    return kutular.filter { $0.width >= 20 && $0.height >= 30 && $0.width <= 280 && $0.height <= 300 }
}

/// test: yakalanan görüntüleri ve kutuları klasöre yazar
func masaustuDokum(_ e: NSScreen, _ klasor: String) async {
    let k = URL(fileURLWithPath: klasor); try? FileManager.default.createDirectory(at: k, withIntermediateDirectories: true)
    func yaz(_ r: CGImage, _ ad: String) {
        guard let d = CGImageDestinationCreateWithURL(k.appendingPathComponent(ad) as CFURL, "public.png" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(d, r, nil); CGImageDestinationFinalize(d)
    }
    guard let g = await masaustuYakala(e) else {
        try? "yakalanamadi (izin: \(CGPreflightScreenCaptureAccess()))".write(to: k.appendingPathComponent("sonuc.txt"), atomically: true, encoding: .utf8)
        return
    }
    yaz(g.ikonResmi, "ikonlar.png"); yaz(g.duvar, "duvar.png")
    for (i, r) in g.ikonlar.enumerated() { if let c = g.kirp(r, g.ikonResmi) { yaz(c, "ikon\(i).png") } }
    let satirlar = g.ikonlar.map { "\(Int($0.minX)) \(Int($0.minY)) \(Int($0.width))x\(Int($0.height))" }
    try? (["olcek \(g.olcek) H \(g.H) ikon \(g.ikonlar.count)"] + satirlar).joined(separator: "\n")
        .write(to: k.appendingPathComponent("sonuc.txt"), atomically: true, encoding: .utf8)
}

extension Gezgin {
    // MARK: yakalama / uygunluk
    func masaustuHazirla() {
        guard !masaustuYakalaniyor, let e = sonEkran else { return }
        masaustuYakalaniyor = true
        Task { @MainActor in
            let g = await masaustuYakala(e)
            self.masaustu = g
            self.masaustuYakalaniyor = false
        }
    }

    /// şu an üstü pencereyle kapalı olmayan ikonlar
    func uygunIkonlar() -> [NSRect] {
        guard let g = masaustu, Date().timeIntervalSince(g.zaman) < 600 else { return [] }
        let benim = ProcessInfo.processInfo.processIdentifier
        let anaH = NSScreen.screens[0].frame.height
        var pencereler: [NSRect] = []
        if let liste = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            for w in liste {
                guard (w[kCGWindowLayer as String] as? Int) == 0, (w[kCGWindowOwnerPID as String] as? Int32) != benim,
                      (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
                      let b = w[kCGWindowBounds as String] as? NSDictionary,
                      let r = CGRect(dictionaryRepresentation: b as CFDictionary) else { continue }
                pencereler.append(NSRect(x: r.minX - cerceve.minX, y: anaH - r.maxY - cerceve.minY, width: r.width, height: r.height))
            }
        }
        return g.ikonlar.filter { i in !pencereler.contains { $0.intersects(i) } && i.minX > 0 && i.maxX < W }
    }

    func masaustuOynanabilir() -> Bool { !misafir && !masaustuOynandi && !uygunIkonlar().isEmpty }

    // MARK: katman
    func masaOgeKur(_ r: NSRect) -> MasaOge? {
        guard let g = masaustu, let ik = g.kirp(r, g.ikonResmi), let dv = g.kirp(r, g.duvar) else { return nil }
        let o = MasaOge(r)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for (l, resim) in [(o.yama, dv), (o.ikon, ik)] {
            l.contents = resim; l.contentsScale = g.olcek; l.contentsGravity = .resize
            l.bounds = CGRect(origin: .zero, size: r.size); l.position = o.p
        }
        masaKatman.layer?.addSublayer(o.yama)
        ikonKatmani.addSublayer(o.ikon)
        CATransaction.commit()
        masaOgeler.append(o)
        return o
    }

    /// kullanıcı dönünce: masaüstü anında olduğu gibi
    func masaustuTemizle() {
        guard !masaOgeler.isEmpty else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for o in masaOgeler { o.yama.removeFromSuperlayer(); o.ikon.removeFromSuperlayer() }
        CATransaction.commit()
        masaOgeler = []; sarsinti = 0
    }

    func basUstu(_ o: MasaOge) -> CGPoint {
        CGPoint(x: kok.position.x, y: kok.position.y + 3.95 * S + o.boy.height / 2 + CGFloat(sin(t * 9)) * 1.5)
    }

    func yiginUstu(_ o: MasaOge, x: CGFloat) -> CGFloat {
        let x0 = x - o.boy.width * 0.35, x1 = x + o.boy.width * 0.35
        return masaOgeler.filter { $0 !== o && $0.yerde && !$0.gitti && $0.p.x + $0.boy.width * 0.35 > x0 && $0.p.x - $0.boy.width * 0.35 < x1 }
            .map { $0.p.y + $0.boy.height / 2 - 6 }.max() ?? zemin
    }

    /// her kare: taşınan ikon başın üstünde, düşenler yerçekimiyle, sarsıntı
    func masaustuIlerlet(_ dt: Double) {
        guard !masaOgeler.isEmpty else { return }
        let d = CGFloat(dt)
        sarsinti = max(0, sarsinti - d * 2.2)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for o in masaOgeler {
            if o.tasiniyor {
                o.p = basUstu(o)
                kolSol.eulerAngles = SCNVector3(0, 0, -2.85); kolSag.eulerAngles = SCNVector3(0, 0, 2.85)
            } else if o.fizik && !o.yerde {
                o.v.dy -= 1500 * d
                o.p.x += o.v.dx * d; o.p.y += o.v.dy * d; o.aci += o.w * d
                if o.p.x < -o.boy.width || o.p.x > W + o.boy.width { o.gitti = true; o.fizik = false; o.ikon.opacity = 0 }
                let taban = yiginUstu(o, x: o.p.x) + o.boy.height / 2
                if o.p.y <= taban && o.v.dy < 0 {
                    o.p.y = taban
                    if o.v.dy < -330 { o.v.dy *= -0.32; o.v.dx *= 0.55; o.w *= 0.4 }
                    else { o.yerde = true; o.v = .zero; o.w = 0; o.aci = rnd(-0.12, 0.12) }
                }
            } else if sarsinti > 0 && !o.yerde && !o.gitti {
                o.p = CGPoint(x: o.ilk.midX + rnd(-1, 1) * 5 * sarsinti, y: o.ilk.midY + rnd(-1, 1) * 4 * sarsinti)
                o.aci = rnd(-1, 1) * 0.08 * sarsinti
            }
            o.ikon.position = o.p
            o.ikon.setAffineTransform(CGAffineTransform(rotationAngle: o.aci))
        }
        CATransaction.commit()
    }

    // MARK: hareketler
    func xSinir(_ x: CGFloat) -> CGFloat { min(max(x, 40), W - 40) }

    /// ikonun altına gider, el kaldırıp "telekinezi" ile indirir, başının üstünde tutar
    func ikonIndir(_ o: MasaOge) -> [Adim] {
        var bas = CGPoint.zero
        return [
            yuru({ self.xSinir(o.ilk.midX) }),
            bekle(1.0) { p, el in
                self.kafaEk = SCNVector3(-0.4, 0, 0); self.yuz = "dinliyor"
                self.kolSag.eulerAngles = SCNVector3(0, 0, CGFloat(min(p * 3, 1)) * 2.7)
                o.aci = CGFloat(sin(el * 32)) * 0.14 * CGFloat(p)
                o.p = CGPoint(x: o.ilk.midX, y: o.ilk.midY + CGFloat(p) * 6)
            },
            tek { self.kivilcim(SCNVector3(o.p.x, o.p.y, 0), adet: 60, renk: .cyan) },
            Adim(0.55, basla: { _ in bas = o.p }) { p, _ in
                let q = CGFloat(p * p), h = self.basUstu(o)
                o.p = CGPoint(x: bas.x + (h.x - bas.x) * q, y: bas.y + (h.y - bas.y) * q)
                o.aci *= 1 - CGFloat(p)
                if p >= 1 { o.tasiniyor = true; o.aci = 0 }
            },
            bekle(0.35) { p, _ in
                self.iskelet.scale = SCNVector3(1, 1 - 0.14 * CGFloat(sin(p * .pi)), 1)
                self.kafaEk = SCNVector3(0, 0, 0); self.yuz = "bekliyor"
                if p >= 1 { self.iskelet.scale = SCNVector3(1, 1, 1) }
            },
        ]
    }

    /// başının üstündekini taşıyarak yürür
    func tasiYuru(_ hedef: @escaping () -> CGFloat, hiz: CGFloat = 115) -> Adim {
        var x0: CGFloat = 0, x1: CGFloat = 0
        return Adim(1, basla: { a in
            x0 = self.kok.position.x; x1 = self.xSinir(hedef())
            a.sure = Double(max(abs(x1 - x0) / hiz, 0.25))
            self.duzDur()
        }) { p, el in
            self.kok.position.x = x0 + (x1 - x0) * CGFloat(p)
            self.kok.eulerAngles.y = x1 > x0 ? 0.5 : -0.5
            self.yurumeAdimi(el, 0.8, frekans: 8)
            if p >= 1 { self.duzDur() }
        }
    }

    /// başının üstündekini yere / yığının üstüne bırakır
    func koy(_ o: MasaOge, x: @escaping () -> CGFloat) -> Adim {
        var bas = CGPoint.zero, hedef = CGPoint.zero
        return Adim(0.6, basla: { _ in
            o.tasiniyor = false; bas = o.p
            let hx = x(); hedef = CGPoint(x: hx, y: self.yiginUstu(o, x: hx) + o.boy.height / 2)
        }) { p, _ in
            let q = CGFloat(yumusat(p))
            o.p = CGPoint(x: bas.x + (hedef.x - bas.x) * q, y: bas.y + (hedef.y - bas.y) * q + 40 * 4 * q * (1 - q))
            self.kolSol.eulerAngles = SCNVector3(0, 0, -2.85 * (1 - q)); self.kolSag.eulerAngles = SCNVector3(0, 0, 2.85 * (1 - q))
            if p >= 1 { o.yerde = true; self.duzDur() }
        }
    }

    // MARK: skeç
    func masaustuSkeci() -> [Adim] {
        masaustuTemizle()
        let uygun = uygunIkonlar()
        guard !uygun.isEmpty else { return tirmanmaSkeci() }
        masaustuOynandi = true
        var tur = zorlaMasa ?? Int.random(in: 0..<4)
        if tur == 1 && uygun.count < 2 { tur = 0 }
        switch tur {
        case 1: return degisTokus(uygun)
        case 2: return futbol(uygun)
        case 3: return deprem(uygun)
        default: return kule(uygun)
        }
    }

    /// 0) 2-3 ikonu indirip yerde kule yapar; bazen kule devrilir
    func kule(_ uygun: [NSRect]) -> [Adim] {
        let secilen = Array(uygun.shuffled().prefix(Int.random(in: 2...3)))
        let ogeler = secilen.compactMap { masaOgeKur($0) }
        guard !ogeler.isEmpty else { return tirmanmaSkeci() }
        let kuleX = rnd(W * 0.3, W * 0.6)
        var plan: [Adim] = []
        for o in ogeler {
            let yan = o.boy.width / 2 + 45
            plan += ikonIndir(o)
            plan += [tasiYuru({ kuleX + yan }), koy(o, x: { kuleX + rnd(-6, 6) })]
        }
        plan += [yuru({ kuleX + 150 }, hiz: 90), Adim(0.3, basla: { _ in self.kok.eulerAngles.y = -0.9 }), tada()]
        if Bool.random() {
            plan += [
                bekle(1.3) { p, el in
                    for o in ogeler { o.aci = CGFloat(sin(el * 9)) * 0.07 * CGFloat(p) }
                    self.yuz = "dinliyor"; self.kafaEk = SCNVector3(0, 0, CGFloat(sin(el * 9)) * 0.2)
                },
                tek {
                    let yon: CGFloat = Bool.random() ? 1 : -1
                    for (i, o) in ogeler.enumerated() {
                        o.yerde = false; o.fizik = true
                        o.v = CGVector(dx: yon * (120 + CGFloat(i) * 110) + rnd(-40, 40), dy: rnd(60, 160)); o.w = -yon * rnd(3, 7)
                    }
                },
                bekle(1.6) { _, el in
                    self.kolSol.eulerAngles.z = -2.2; self.kolSag.eulerAngles.z = 2.2   // eller başında
                    self.kafaEk = SCNVector3(0.35, CGFloat(sin(el * 6)) * 0.4, 0)
                },
                tek { self.duzDur(); self.kafaEk = SCNVector3(0, 0, 0); self.yuz = "bekliyor" },
            ]
        }
        return plan
    }

    /// 1) iki ikonun yerini telekineziyle değiştirir
    func degisTokus(_ uygun: [NSRect]) -> [Adim] {
        let ikisi = Array(uygun.shuffled().prefix(2))
        guard ikisi.count == 2, let a = masaOgeKur(ikisi[0]), let b = masaOgeKur(ikisi[1]) else { return kule(uygun) }
        let orta = xSinir((a.ilk.midX + b.ilk.midX) / 2)
        let aHedef = CGPoint(x: b.ilk.midX, y: b.ilk.maxY - a.boy.height / 2)
        let bHedef = CGPoint(x: a.ilk.midX, y: a.ilk.maxY - b.boy.height / 2)
        return [
            yuru({ orta }),
            bekle(1.2) { p, el in
                self.kafaEk = SCNVector3(-0.4, 0, 0); self.yuz = "dinliyor"
                let k = CGFloat(min(p * 3, 1))
                self.kolSol.eulerAngles = SCNVector3(0, 0, -2.5 * k); self.kolSag.eulerAngles = SCNVector3(0, 0, 2.5 * k)
                for o in [a, b] { o.aci = CGFloat(sin(el * 30)) * 0.12 * CGFloat(p) }
            },
            tek { self.kivilcim(SCNVector3(a.p.x, a.p.y, 0), adet: 50, renk: .cyan); self.kivilcim(SCNVector3(b.p.x, b.p.y, 0), adet: 50, renk: .cyan) },
            Adim(1.4) { p, _ in
                let q = CGFloat(yumusat(p)), kemer = 70 * 4 * q * (1 - q)
                a.p = CGPoint(x: a.ilk.midX + (aHedef.x - a.ilk.midX) * q, y: a.ilk.midY + (aHedef.y - a.ilk.midY) * q + kemer)
                b.p = CGPoint(x: b.ilk.midX + (bHedef.x - b.ilk.midX) * q, y: b.ilk.midY + (bHedef.y - b.ilk.midY) * q - kemer * 0.6)
                a.aci = 2 * .pi * q; b.aci = -2 * .pi * q
                self.kolSol.eulerAngles.z = -2.5 + CGFloat(sin(p * 12)) * 0.3; self.kolSag.eulerAngles.z = 2.5 - CGFloat(sin(p * 12)) * 0.3
                if p >= 1 { a.aci = 0; b.aci = 0 }
            },
            tek { self.duzDur(); self.kafaEk = SCNVector3(0, 0, 0); self.yuz = "bekliyor" },
            tada(),
            bekle(1.2) { p, _ in self.kafaEk.y = CGFloat(sin(p * .pi * 2) * 0.5) },
        ]
    }

    /// 2) bir ikonu indirip yere koyar, geri çekilip şut çeker
    func futbol(_ uygun: [NSRect]) -> [Adim] {
        guard let r = uygun.randomElement(), let o = masaOgeKur(r) else { return tirmanmaSkeci() }
        let topX = rnd(W * 0.3, W * 0.65)
        let yon: CGFloat = topX < W / 2 ? 1 : -1   // geniş tarafa doğru vurur
        let yan = o.boy.width / 2 + 45
        var plan = ikonIndir(o)
        plan += [
            tasiYuru({ topX - yon * yan }),
            koy(o, x: { topX }),
            geriGeri({ topX - yon * (yan + 170) }),
            bekle(0.6) { _, el in self.iskelet.eulerAngles.z = CGFloat(sin(el * 20)) * 0.04; self.yuz = "dinliyor" },
            yuru({ topX - yon * (o.boy.width / 2 + 22) }, hiz: 340, frekans: 17),
            Adim(0.35, basla: { _ in
                self.kok.eulerAngles.y = yon > 0 ? 0.9 : -0.9
                o.yerde = false; o.fizik = true
                o.v = CGVector(dx: yon * rnd(650, 950), dy: rnd(520, 760)); o.w = -yon * rnd(6, 11)
                self.kivilcim(SCNVector3(o.p.x, o.p.y, 0), adet: 70, renk: .white)
            }) { p, _ in self.bacakSag.eulerAngles.x = -1.3 * CGFloat(sin(p * .pi)) },
            bekle(1.3) { _, _ in self.kafaEk = SCNVector3(-0.2, 0, 0) },
            tek { self.yuz = "bekliyor"; self.kafaEk = SCNVector3(0, 0, 0) },
            zafer(),
            tek { self.duzDur() },
        ]
        return plan
    }

    /// 3) yere tepinir, ikonlar titreyip hepsi aşağı dökülür; suçlu suçlu uzaklaşır
    func deprem(_ uygun: [NSRect]) -> [Adim] {
        let ogeler = uygun.prefix(24).compactMap { masaOgeKur($0) }
        guard !ogeler.isEmpty else { return tirmanmaSkeci() }
        var plan: [Adim] = [yuru({ self.W * rnd(0.35, 0.6) })]
        for i in 0..<3 {
            plan.append(zipla({ CGPoint(x: self.kok.position.x + rnd(-15, 15), y: self.zemin) }, sure: 0.5, takla: 0,
                              yukseklik: 60 + CGFloat(i) * 25))
            plan.append(tek {
                self.kivilcim(SCNVector3(self.kok.position.x, self.zemin + 4, 0), adet: 60, renk: .lightGray)
                self.sarsinti = 1 + CGFloat(i) * 0.4
            })
            plan.append(bekle(0.35))
        }
        plan += [
            tek {
                self.sarsinti = 0
                for o in ogeler {
                    o.fizik = true; o.yerde = false
                    o.v = CGVector(dx: rnd(-90, 90), dy: rnd(0, 120)); o.w = rnd(-5, 5)
                }
            },
            bekle(0.4) { _, _ in self.kafaEk = SCNVector3(-0.35, 0, 0); self.yuz = "dinliyor" },
            bekle(1.8) { _, el in self.kafaEk = SCNVector3(0, CGFloat(sin(el * 5)) * 0.6, 0) },
            tek { self.kafaEk = SCNVector3(0, 0, 0); self.yuz = "bekliyor" },
            sinsi({ self.kok.position.x > self.W / 2 ? self.W - 90 : 90 }),
        ]
        return plan
    }
}
