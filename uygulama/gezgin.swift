// Gezgin: kullanıcı 15 sn boşta kalınca Paşam bedeniyle ekranda dolaşır, sakar ve huysuz skeçler yapar.
// Tam ekran, tıklamaları geçiren (ignoresMouseEvents) şeffaf bir katmanda SceneKit ile çizilir.
// Koordinatlar ekran noktası (ortografik kamera); robot S kadar ölçeklenir, kökü ayak hizasıdır.
import AppKit
import SceneKit

final class Adim {
    var sure: Double
    let basla: (Adim) -> Void
    let guncelle: (Double, Double) -> Void   // ilerleme 0...1, geçen saniye
    init(_ sure: Double, basla: @escaping (Adim) -> Void = { _ in }, _ guncelle: @escaping (Double, Double) -> Void = { _, _ in }) {
        self.sure = sure; self.basla = basla; self.guncelle = guncelle
    }
}

final class Ucan {
    let dugum: SCNNode
    var hiz: SCNVector3
    var donus: SCNVector3
    var yercekimi: Bool
    var omur: Double
    var yerde = false
    init(_ d: SCNNode, hiz: SCNVector3, donus: SCNVector3, yercekimi: Bool = true, omur: Double = 8) {
        dugum = d; self.hiz = hiz; self.donus = donus; self.yercekimi = yercekimi; self.omur = omur
    }
}

func rnd(_ a: CGFloat, _ b: CGFloat) -> CGFloat { CGFloat.random(in: a...b) }
func yumusat(_ p: Double) -> Double { 1 - pow(1 - p, 3) }

@MainActor final class Gezgin {
    let panel: Panel
    let gorunum: SCNView
    let sahne: SCNScene
    let robot = Robot()
    let kamera: SCNNode
    let kok = SCNNode(), iskelet = SCNNode()
    let govde = SCNNode(), boyun = SCNNode(), kolSol = SCNNode(), kolSag = SCNNode(), bacakSol = SCNNode(), bacakSag = SCNNode()
    var parcalar: [SCNNode] { [boyun, govde, kolSol, kolSag, bacakSol, bacakSag] }
    var dinlenme: [(SCNVector3, SCNVector3)] = []
    var S: CGFloat { misafir ? 19 : 34 }   // Paşam belirgin büyük, ajan robotları küçük
    let MERKEZ: CGFloat = 2.1   // iskeletin dönme merkezi (gövde ortası), birim
    var W: CGFloat = 0, H: CGFloat = 0, zemin: CGFloat = 0, cerceve = NSRect.zero

    var aktif = false, donuyor = false
    var adimlar: [Adim] = []
    var simdiki: Adim?
    var adimBas = 0.0
    var yuz = "bekliyor"
    var kafaEk = SCNVector3(0, 0, 0)
    var konus: (String) -> Void = { _ in }
    var sonKonusma = -100.0
    var t = 0.0, sonT = 0.0
    var ucanlar: [Ucan] = []
    var parcaHiz: [SCNVector3] = [], parcaDonus: [SCNVector3] = []
    var dolap: SCNNode?, cekmece: SCNNode?
    var sonSkec = -1
    var sonSkecler: [Int] = []   // son oynananlar tekrar gelmesin
    var zorlaSkec: Int?   // test: --skec N
    var esyalar: [SCNNode] = []   // raflar, havuz vb. geçici sahne eşyaları
    let ip = SCNNode()
    var uyariModu = false          // okunmamış mesaj uyarısı: cama vurup biter, gezmeye devam etmez
    var uyariBitti: () -> Void = {}
    // masaüstü skeci (gezgin5.swift): yalnız görsel örtüler
    let masaKatman = NSView()
    let ikonKatmani = CALayer()
    var masaustu: MasaustuGoruntu?
    var masaustuYakalaniyor = false
    var masaOgeler: [MasaOge] = []
    var masaustuOynandi = false
    var zorlaMasa: Int?
    var sarsinti: CGFloat = 0
    var sonEkran: NSScreen?
    var etiket: SCNNode?
    var etiketYazi = ""
    var misafir = false   // ajan robotu: masaüstü skeci ve uyarı yapmaz

    /// okunmamış Claude mesajı: dışarı çıkıp ekrana "tık tık tık" vurur
    func uyar(ekran e: NSScreen, kafaNoktasi p: NSPoint) {
        guard !donuyor else { return }
        let bitis = Adim(0, basla: { _ in self.uyariModu = false; self.uyariBitti() })
        uyariModu = true
        if aktif {
            simdiki = nil
            duzDur(); kok.scale = SCNVector3(S, S, S); temizle()
            adimlar = camaVurmaSkeci() + [bitis]
        } else {
            basla(ekran: e, kafaNoktasi: p)
            adimlar += camaVurmaSkeci() + [bitis]
        }
    }

    var metal: SCNMaterial {
        let m = SCNMaterial(); m.lightingModel = .blinn
        m.diffuse.contents = NSColor(calibratedRed: 0.27, green: 0.29, blue: 0.33, alpha: 1)
        m.specular.contents = NSColor(white: 0.95, alpha: 1); m.shininess = 0.6; return m
    }
    func parlak() -> SCNMaterial {
        let m = SCNMaterial(); m.lightingModel = .constant
        m.diffuse.contents = durumRengi("bekliyor"); robot.isiklar.append(m); return m
    }
    func duz(_ c: NSColor) -> SCNMaterial {
        let m = SCNMaterial(); m.lightingModel = .blinn; m.diffuse.contents = c
        m.specular.contents = NSColor(white: 0.5, alpha: 1); return m
    }

    /// misafir robot: ev sahibinin penceresini ve sahnesini paylaşır (tek tam ekran çizim; ayrı pencere GPU'yu yoruyordu)
    init(ev: Gezgin) {
        panel = ev.panel; gorunum = ev.gorunum; sahne = ev.sahne; kamera = ev.kamera
        misafir = true
        iskeletKur()
    }

    init() {
        gorunum = SCNView(); sahne = SCNScene(); kamera = SCNNode()
        panel = panelYap(NSRect(x: 0, y: 0, width: 10, height: 10))
        panel.ignoresMouseEvents = true
        panel.hasShadow = false
        panel.level = .statusBar
        gorunum.scene = sahne
        gorunum.backgroundColor = .clear
        gorunum.antialiasingMode = .multisampling4X
        gorunum.rendersContinuously = true
        sahne.background.contents = NSColor.clear
        // altta masaüstü örtüleri (CALayer: renkler duvar kâğıdıyla birebir), üstte robot (SceneKit)
        let kap = NSView(); kap.wantsLayer = true
        masaKatman.wantsLayer = true
        masaKatman.layer?.addSublayer(ikonKatmani)
        ikonKatmani.zPosition = 10
        masaKatman.autoresizingMask = [.width, .height]; gorunum.autoresizingMask = [.width, .height]
        kap.addSubview(masaKatman); kap.addSubview(gorunum)
        panel.contentView = kap

        kamera.camera = SCNCamera()
        kamera.camera!.usesOrthographicProjection = true
        kamera.camera!.zNear = 1; kamera.camera!.zFar = 5000
        sahne.rootNode.addChildNode(kamera)
        gorunum.pointOfView = kamera
        isiklar()
        iskeletKur()
    }

    func isiklar() {
        func ekle(_ tur: SCNLight.LightType, _ c: NSColor, _ g: CGFloat, _ p: SCNVector3) -> SCNNode {
            let n = SCNNode(); n.light = SCNLight(); n.light!.type = tur; n.light!.color = c; n.light!.intensity = g
            n.position = p; kamera.addChildNode(n); return n
        }
        _ = ekle(.directional, .white, 1000, SCNVector3(0, 0, 0))
        let d = ekle(.directional, NSColor(calibratedRed: 0.5, green: 0.65, blue: 1, alpha: 1), 450, SCNVector3(0, 0, 0))
        d.eulerAngles = SCNVector3(0, CGFloat.pi * 0.6, 0)
        kamera.childNodes.first?.eulerAngles = SCNVector3(-0.5, -0.4, 0)
        _ = ekle(.ambient, .white, 300, SCNVector3(0, 0, 0))
    }

    func iskeletKur() {
        sahne.rootNode.addChildNode(kok)
        kok.addChildNode(iskelet)
        iskelet.pivot = SCNMatrix4MakeTranslation(0, MERKEZ, 0)
        iskelet.position = SCNVector3(0, MERKEZ, 0)

        func parca(_ ust: SCNNode, _ g: SCNGeometry, _ p: SCNVector3) -> SCNNode {
            let n = SCNNode(geometry: g); n.position = p; ust.addChildNode(n); return n
        }
        // gövde
        let gb = SCNBox(width: 1.25, height: 1.15, length: 0.85, chamferRadius: 0.25); gb.materials = [metal]
        govde.geometry = gb; govde.position = SCNVector3(0, 1.95, 0); iskelet.addChildNode(govde)
        let isik = SCNBox(width: 0.45, height: 0.14, length: 0.02, chamferRadius: 0.05); isik.materials = [parlak()]
        _ = parca(govde, isik, SCNVector3(0, 0.2, 0.43))
        let vida = SCNBox(width: 0.7, height: 0.32, length: 0.02, chamferRadius: 0.08); vida.materials = [duz(NSColor(white: 0.05, alpha: 1))]
        _ = parca(govde, vida, SCNVector3(0, -0.2, 0.43))
        // boyun + kafa
        boyun.position = SCNVector3(0, 2.55, 0); iskelet.addChildNode(boyun)
        let bg = SCNCylinder(radius: 0.15, height: 0.25); bg.materials = [metal]
        _ = parca(boyun, bg, SCNVector3(0, 0.05, 0))
        robot.kafa.removeFromParentNode()
        boyun.addChildNode(robot.kafa)
        robot.kafa.position = SCNVector3(0, 0.75, 0)
        // kollar (omuzdan döner)
        for (k, x) in [(kolSol, -0.82), (kolSag, 0.82)] as [(SCNNode, CGFloat)] {
            k.position = SCNVector3(x, 2.4, 0); iskelet.addChildNode(k)
            let o = SCNSphere(radius: 0.2); o.materials = [metal]; _ = parca(k, o, SCNVector3(0, 0, 0))
            let c = SCNCapsule(capRadius: 0.13, height: 1.0); c.materials = [metal]; _ = parca(k, c, SCNVector3(0, -0.5, 0))
            let e = SCNSphere(radius: 0.19); e.materials = [duz(NSColor(white: 0.12, alpha: 1))]; _ = parca(k, e, SCNVector3(0, -1.05, 0))
        }
        // bacaklar (kalçadan döner)
        for (b, x) in [(bacakSol, -0.33), (bacakSag, 0.33)] as [(SCNNode, CGFloat)] {
            b.position = SCNVector3(x, 1.4, 0); iskelet.addChildNode(b)
            let c = SCNCapsule(capRadius: 0.16, height: 1.1); c.materials = [metal]; _ = parca(b, c, SCNVector3(0, -0.55, 0))
            let a = SCNBox(width: 0.42, height: 0.18, length: 0.55, chamferRadius: 0.06); a.materials = [duz(NSColor(white: 0.1, alpha: 1))]
            _ = parca(b, a, SCNVector3(0, -1.22, 0.08))
        }
        dinlenme = parcalar.map { ($0.position, $0.eulerAngles) }
        kok.scale = SCNVector3(S, S, S)
    }

    // MARK: ekran
    func ekranaYerles(_ e: NSScreen) {
        cerceve = e.frame
        W = e.frame.width; H = e.frame.height
        zemin = e.visibleFrame.minY - e.frame.minY + 2
        if misafir { return }
        panel.setFrame(e.frame, display: false)
        sonEkran = e
        let b = panel.contentView?.bounds ?? .zero
        masaKatman.frame = b; gorunum.frame = b; ikonKatmani.frame = b
        kamera.position = SCNVector3(W / 2, H / 2, 2000)
        kamera.camera!.orthographicScale = Double(H / 2)
    }

    func yerel(_ p: NSPoint) -> SCNVector3 { SCNVector3(p.x - cerceve.minX, p.y - cerceve.minY, 0) }

    // MARK: başla / dön
    func basla(ekran e: NSScreen, kafaNoktasi p: NSPoint) {
        ekranaYerles(e)
        aktif = true; donuyor = false
        adimlar = []; simdiki = nil
        temizle()
        duzDur()
        let y = yerel(p)
        kok.position = SCNVector3(y.x, y.y - 3.3 * S, 0)   // kafa, pencerede durduğu yerde başlasın
        kok.opacity = 1; kok.isHidden = false
        kok.scale = SCNVector3(S, S, S)
        yuz = "bekliyor"
        panel.orderFrontRegardless()
        masaustuOynandi = false
        if !misafir { gorunum.rendersContinuously = true; masaustuHazirla() }
        let hedefX = min(max(y.x + (y.x > W / 2 ? -220 : 220), 80), W - 80)
        adimlar = [
            konusAdim(["Of, sıkıldım patron. Ben biraz dolaşacağım.", "Kimse yok mu? İyi, ben de kendi kendime takılırım.",
                       "Hadi bakalım, biraz bacak açayım."], 0.9),
            zipla({ CGPoint(x: hedefX, y: self.zemin) }, sure: 0.9, takla: 1, yukseklik: 140),
            bekle(0.5) { p, _ in self.kafaEk.y = CGFloat(sin(p * .pi * 2) * 0.6) },
        ]
    }

    func eveDon(ekranNoktasi p: NSPoint, bitince: @escaping () -> Void) {
        guard aktif, !donuyor else { return }
        donuyor = true
        uyariModu = false
        masaustuTemizle()   // kullanıcı döndü: masaüstü anında olduğu gibi
        simdiki = nil
        kafaTak(); kok.opacity = 1
        let parcalanmis = parcalar.enumerated().contains { i, n in
            abs(n.position.x - dinlenme[i].0.x) + abs(n.position.y - dinlenme[i].0.y) > 0.05 }
        let hedef = yerel(p)
        var x0 = SCNVector3(0, 0, 0), s0 = S
        adimlar = (parcalanmis ? [toparlan(0.35)] : []) + [
            konusAdim(["Ha, geldin mi? Ben de bir şey yapmıyordum zaten.", "Tamam tamam, yerime geçiyorum, bağırma.",
                       "Geldi işte patron. Hiçbir şey olmadı burada."], 0.8),
            Adim(0.6, basla: { _ in x0 = self.kok.position; s0 = self.kok.scale.x; self.duzDur(); self.dolapKaldir() }) { p, _ in
                let q = CGFloat(p)
                self.kok.position = SCNVector3(x0.x + (hedef.x - x0.x) * q,
                                               x0.y + (hedef.y - 3.3 * self.S - x0.y) * q + 160 * 4 * q * (1 - q), 0)
                let s = s0 + (self.S * 0.4 - s0) * q   // cama vururken büyükse de yumuşakça küçülür
                self.kok.scale = SCNVector3(s, s, s)
                self.kok.opacity = 1 - q
                self.iskelet.eulerAngles.z = -2 * .pi * q
                if p >= 1 {
                    self.aktif = false; self.donuyor = false
                    self.temizle()
                    if !self.misafir { self.panel.orderOut(nil); self.gorunum.rendersContinuously = false }
                    // misafir ortak pencerede: temizle() görünür yaptığı bedeni gizle (yoksa yukarıda kalıyordu)
                    self.kok.isHidden = self.misafir
                    bitince()
                }
            },
        ]
    }

    func temizle() {
        for u in ucanlar { u.dugum.removeFromParentNode() }
        ucanlar = []
        for e in esyalar { e.removeFromParentNode() }
        esyalar = []
        ip.removeFromParentNode()
        kafaTak(); kafaEk = SCNVector3(0, 0, 0)
        kok.opacity = 1
        dolap?.removeFromParentNode(); dolap = nil; cekmece = nil
        masaustuTemizle()
    }

    // MARK: kare
    func tick(_ now: Double, seviye: CGFloat) {
        let dt = min(max(now - sonT, 0.001), 0.05)
        sonT = now; t = now
        guard aktif else { return }
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        if simdiki == nil, !adimlar.isEmpty {
            let a = adimlar.removeFirst()
            simdiki = a; adimBas = t; a.basla(a)
        }
        if let a = simdiki {
            let el = t - adimBas
            let p = a.sure > 0 ? min(1, el / a.sure) : 1
            a.guncelle(p, el)
            if p >= 1 && simdiki === a { simdiki = nil }
        }
        if simdiki == nil && adimlar.isEmpty && !donuyor && aktif && !uyariModu { planla() }
        ucanlariIlerlet(dt)
        masaustuIlerlet(dt)
        SCNTransaction.commit()

        let konusuyor = seviye > 0.03
        robot.ek = (Double(kafaEk.x), Double(kafaEk.y), Double(kafaEk.z))
        robot.guncelle(durum: konusuyor && yuz == "bekliyor" ? "konusuyor" : yuz, seviye: seviye, t: t, bakis: nil)
    }

    // MARK: skeç seçimi
    func planla() {
        kafaEk = SCNVector3(0, 0, 0); yuz = "bekliyor"
        // 5 (cama vurma) sadece okunmamış mesaj uyarısında
        var secenek = [0, 1, 2, 3, 4, 6, 7, 8].filter { !sonSkecler.contains($0) }
        if onPencere() == nil { secenek.removeAll { $0 == 3 } }
        if !fareUygun() { secenek.removeAll { $0 == 6 } }
        if secenek.isEmpty { secenek = [0, 1, 2, 4, 7, 8].filter { $0 != sonSkec } }
        // her seferinde skeç şart değil: bazen çay molası (9), bazen sakin takılma (10)
        var s: Int
        let zar = Double.random(in: 0...1)
        if let z = zorlaSkec { s = z }
        else if masaustuOynanabilir() && zar < 0.4 { s = 11 }   // masaüstü görünüyorsa sık gelsin (gezintide bir kez)
        else if zar < 0.3 && sonSkec != 10 { s = 10 }
        else if zar < 0.47 && !sonSkecler.contains(9) { s = 9 }
        else { s = secenek.randomElement() ?? 0 }
        sonSkec = s
        sonSkecler.append(s); if sonSkecler.count > 3 { sonSkecler.removeFirst() }
        if s == 99 { adimlar = [yuru({ self.W * 0.4 }), bekle(0.5)] + kaza(); return }   // test
        if s == 10 { adimlar = bosTakil(); return }
        var plan: [Adim] = s == 9 ? [] : giris()
        switch s {
        case 9: plan += cayMolasi()
        case 0: plan += tirmanmaSkeci()
        case 1: plan += akrobasiSkeci()
        case 2: plan += arsivSkeci()
        case 3: plan += pencereSkeci()
        case 11: plan += masaustuSkeci()
        case 5: plan += camaVurmaSkeci()
        case 6: plan += ipSkeci()
        case 7: plan += kenarSkeci()
        case 8: plan += parkurSkeci()
        default: plan += uykuSkeci()
        }
        adimlar = plan
    }

    // MARK: temel hareketler
    func duzDur() {
        for (i, n) in parcalar.enumerated() { n.position = dinlenme[i].0; n.eulerAngles = dinlenme[i].1 }
        iskelet.eulerAngles = SCNVector3(0, 0, 0)
        iskelet.position = SCNVector3(0, MERKEZ, 0)
        iskelet.scale = SCNVector3(1, 1, 1)
        kok.eulerAngles = SCNVector3(0, 0, 0)
    }

    func yurumeAdimi(_ el: Double, _ siddet: Double = 1, frekans: Double = 9) {
        let s = CGFloat(sin(el * frekans) * siddet)
        bacakSol.eulerAngles.x = s * 0.6; bacakSag.eulerAngles.x = -s * 0.6
        kolSol.eulerAngles.x = -s * 0.5; kolSag.eulerAngles.x = s * 0.5
        iskelet.position.y = MERKEZ + abs(s) * 0.08
    }

    func bekle(_ sure: Double, _ g: @escaping (Double, Double) -> Void = { _, _ in }) -> Adim { Adim(sure, g) }

    func konusAdim(_ liste: [String], _ olasilik: Double = 1) -> Adim {
        Adim(0, basla: { _ in self.soylet(liste, olasilik) })
    }

    func soylet(_ liste: [String], _ olasilik: Double = 1) {
        guard t - sonKonusma > 7, Double.random(in: 0...1) < olasilik, let s = liste.randomElement() else { return }
        sonKonusma = t
        konus(s)
    }

    func yuru(_ hedef: @escaping () -> CGFloat, hiz: CGFloat = 150, frekans: Double = 9, sinirsiz: Bool = false) -> Adim {
        var x0: CGFloat = 0, x1: CGFloat = 0
        return Adim(1, basla: { a in
            x0 = self.kok.position.x
            x1 = sinirsiz ? hedef() : min(max(hedef(), 40), self.W - 40)
            a.sure = Double(max(abs(x1 - x0) / hiz, 0.25))
            self.duzDur()
        }) { p, el in
            self.kok.position.x = x0 + (x1 - x0) * CGFloat(p)
            self.kok.eulerAngles.y = x1 > x0 ? 0.9 : -0.9
            self.yurumeAdimi(el, 1, frekans: frekans)
            if p >= 1 { self.duzDur() }
        }
    }

    /// parabolik zıplama; takla > 0 ise havada döner
    func zipla(_ hedef: @escaping () -> CGPoint, sure: Double, takla: Int, yukseklik: CGFloat, basAsagi: Bool = false) -> Adim {
        var p0 = CGPoint.zero, p1 = CGPoint.zero, yon: CGFloat = 1
        return Adim(sure, basla: { _ in
            p0 = CGPoint(x: self.kok.position.x, y: self.kok.position.y); p1 = hedef()
            yon = p1.x >= p0.x ? 1 : -1
            self.duzDur()
        }) { p, _ in
            let q = CGFloat(p)
            let x = p0.x + (p1.x - p0.x) * q
            let y = p0.y + (p1.y - p0.y) * q + yukseklik * 4 * q * (1 - q)
            self.kok.position = SCNVector3(x, y, 0)
            let son: CGFloat = basAsagi ? .pi : 0
            self.iskelet.eulerAngles.z = -yon * (2 * .pi * CGFloat(takla) + son) * CGFloat(yumusat(p))
            let kol = CGFloat(sin(p * .pi)) * 2.3
            self.kolSol.eulerAngles.z = -kol; self.kolSag.eulerAngles.z = kol
            self.bacakSol.eulerAngles.x = -CGFloat(sin(p * .pi)) * 1.2; self.bacakSag.eulerAngles.x = -CGFloat(sin(p * .pi)) * 1.2
            if p >= 1 && !basAsagi { self.duzDur() }
        }
    }

    func dus(_ hedefY: @escaping () -> CGFloat, kayma: CGFloat = 0) -> Adim {
        var y0: CGFloat = 0, x0: CGFloat = 0, y1: CGFloat = 0
        let g: CGFloat = 1900
        return Adim(1, basla: { a in
            y0 = self.kok.position.y; x0 = self.kok.position.x; y1 = hedefY()
            a.sure = Double(sqrt(max(2 * (y0 - y1) / g, 0.01)))
            self.yuz = "dinliyor"   // gözler fal taşı
        }) { p, el in
            let e = CGFloat(el)
            self.kok.position = SCNVector3(x0 + kayma * CGFloat(p), max(y1, y0 - 0.5 * g * e * e), 0)
            let s = CGFloat(sin(el * 28))
            self.kolSol.eulerAngles.z = -2.5 + s * 0.6; self.kolSag.eulerAngles.z = 2.5 + s * 0.6
            self.bacakSol.eulerAngles.x = s * 0.8; self.bacakSag.eulerAngles.x = -s * 0.8
            self.iskelet.eulerAngles.z = CGFloat(sin(el * 6)) * 0.4
        }
    }

    func tirman(_ hedefY: @escaping () -> CGFloat, sol: Bool) -> Adim {
        var y0: CGFloat = 0, y1: CGFloat = 0
        return Adim(1, basla: { a in
            y0 = self.kok.position.y; y1 = hedefY()
            a.sure = Double(max((y1 - y0) / 85, 0.5))
            self.duzDur()
            self.kok.eulerAngles.y = sol ? -.pi / 2 : .pi / 2
        }) { p, el in
            self.kok.position.y = y0 + (y1 - y0) * CGFloat(p)
            let s = CGFloat(sin(el * 6))
            self.kolSol.eulerAngles.x = -2.4 + s * 0.5; self.kolSag.eulerAngles.x = -2.4 - s * 0.5
            self.bacakSol.eulerAngles.x = -0.4 - s * 0.5; self.bacakSag.eulerAngles.x = -0.4 + s * 0.5
            self.kafaEk.x = -0.25
        }
    }

    /// parçalara ayrılıp etrafa saçılır
    func parcalan(_ sure: Double = 1.8) -> Adim {
        Adim(sure, basla: { _ in
            let dunya = self.parcalar.map { $0.worldPosition }
            self.kok.eulerAngles = SCNVector3(0, 0, 0)
            self.iskelet.eulerAngles = SCNVector3(0, 0, 0)
            self.iskelet.position = SCNVector3(0, self.MERKEZ, 0)
            for (i, n) in self.parcalar.enumerated() { n.worldPosition = dunya[i] }
            self.parcaHiz = self.parcalar.map { _ in SCNVector3(rnd(-7, 7), rnd(5, 11), rnd(-1.5, 1.5)) }
            self.parcaDonus = self.parcalar.map { _ in SCNVector3(rnd(-10, 10), rnd(-10, 10), rnd(-12, 12)) }
            self.yuz = "baglaniyor"; self.kafaEk = SCNVector3(0, 0, 0)
            self.kivilcim(self.govde.worldPosition, adet: 260, renk: .orange)
        }) { _, _ in
            let dt: CGFloat = 1.0 / 60
            let tabanY = (self.zemin - self.kok.position.y) / self.S
            let solX = -self.kok.position.x / self.S, sagX = (self.W - self.kok.position.x) / self.S
            for (i, n) in self.parcalar.enumerated() {
                var v = self.parcaHiz[i]
                v.y -= 32 * dt
                var p = n.position
                p.x += v.x * dt; p.y += v.y * dt; p.z += v.z * dt
                if p.y < tabanY + 0.3 { p.y = tabanY + 0.3; v.y = -v.y * 0.35; v.x *= 0.7; self.parcaDonus[i].x *= 0.6
                    self.parcaDonus[i].y *= 0.6; self.parcaDonus[i].z *= 0.6 }
                if p.x < solX + 0.5 || p.x > sagX - 0.5 { v.x = -v.x * 0.5; p.x = min(max(p.x, solX + 0.5), sagX - 0.5) }
                n.position = p
                self.parcaHiz[i] = v
                let d = self.parcaDonus[i]
                n.eulerAngles = SCNVector3(n.eulerAngles.x + d.x * dt, n.eulerAngles.y + d.y * dt, n.eulerAngles.z + d.z * dt)
            }
        }
    }

    /// saçılan parçalar yerine uçar, robot silkinir
    func toparlan(_ sure: Double = 1.0) -> Adim {
        var bas: [(SCNVector3, SCNVector3)] = []
        return Adim(sure, basla: { _ in
            bas = self.parcalar.map { ($0.position, $0.eulerAngles) }
            self.iskelet.scale = SCNVector3(1, 1, 1)
        }) { p, _ in
            let q = CGFloat(yumusat(p))
            for (i, n) in self.parcalar.enumerated() {
                let (p0, e0) = bas[i], (p1, e1) = self.dinlenme[i]
                n.position = SCNVector3(p0.x + (p1.x - p0.x) * q, p0.y + (p1.y - p0.y) * q + 1.5 * q * (1 - q) * 4, p0.z + (p1.z - p0.z) * q)
                n.eulerAngles = SCNVector3(e0.x + (e1.x - e0.x) * q, e0.y + (e1.y - e0.y) * q, e0.z + (e1.z - e0.z) * q)
            }
            if p >= 1 { self.duzDur(); self.yuz = "bekliyor" }
        }
    }

    func silkin(_ sure: Double = 0.6) -> Adim {
        bekle(sure) { p, el in
            self.iskelet.eulerAngles.z = CGFloat(sin(el * 30) * 0.12 * (1 - p))
            if p >= 1 { self.duzDur() }
        }
    }

    // MARK: efektler
    func kivilcim(_ p: SCNVector3, adet: CGFloat = 120, renk: NSColor = .yellow) {
        let ps = SCNParticleSystem()
        ps.birthRate = adet / 0.08
        ps.emissionDuration = 0.08
        ps.loops = false
        ps.particleLifeSpan = 0.55
        ps.particleLifeSpanVariation = 0.2
        ps.particleVelocity = 320; ps.particleVelocityVariation = 180
        ps.spreadingAngle = 80
        ps.particleSize = 3.5; ps.particleSizeVariation = 2
        ps.particleColor = renk
        ps.acceleration = SCNVector3(0, -1200, 0)
        ps.blendMode = .additive
        ps.isLightingEnabled = false
        let n = SCNNode(); n.position = SCNVector3(p.x, p.y, 200)
        sahne.rootNode.addChildNode(n)
        n.addParticleSystem(ps)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { n.removeFromParentNode() }
    }

    func ucur(_ d: SCNNode, hiz: SCNVector3, donus: SCNVector3, yercekimi: Bool = true, omur: Double = 8) {
        sahne.rootNode.addChildNode(d)
        ucanlar.append(Ucan(d, hiz: hiz, donus: donus, yercekimi: yercekimi, omur: omur))
    }

    func ucanlariIlerlet(_ dt: Double) {
        let d = CGFloat(dt)
        for u in ucanlar {
            u.omur -= dt
            if u.omur < 0.6 { u.dugum.opacity = CGFloat(max(0, u.omur / 0.6)) }
            if u.yerde { continue }
            if u.yercekimi {
                u.hiz.y -= 900 * d
                u.hiz.x *= 0.985; u.hiz.y = max(u.hiz.y, -260)   // kağıt gibi süzülsün
            }
            var p = u.dugum.position
            p.x += u.hiz.x * d; p.y += u.hiz.y * d
            if u.yercekimi && p.y <= zemin + 2 {
                p.y = zemin + 2; u.yerde = true
                u.dugum.eulerAngles = SCNVector3(.pi / 2, 0, rnd(0, 6))
            } else {
                u.dugum.eulerAngles = SCNVector3(u.dugum.eulerAngles.x + u.donus.x * d, u.dugum.eulerAngles.y + u.donus.y * d,
                                                 u.dugum.eulerAngles.z + u.donus.z * d)
            }
            u.dugum.position = p
        }
        ucanlar.removeAll { u in
            if u.omur <= 0 { u.dugum.removeFromParentNode(); return true }
            return false
        }
    }

    // MARK: skeçler
    /// büyüyüp ekranın içinden cama vurur: "tık tık tık, orda mısın?"
    func camaVurmaSkeci() -> [Adim] {
        let buyuk: CGFloat = 5
        var y0: CGFloat = 0, x0: CGFloat = 0
        let hedefX = W / 2
        let hedefY = { self.H * 0.42 - 3.3 * self.S * buyuk }   // kafa ekranın ortasına gelsin
        return [
            yuru({ hedefX }),
            // kameraya doğru büyür
            Adim(1.1, basla: { _ in y0 = self.kok.position.y; x0 = self.kok.position.x; self.duzDur() }) { p, el in
                let q = CGFloat(yumusat(p))
                let s = self.S * (1 + (buyuk - 1) * q)
                self.kok.scale = SCNVector3(s, s, s)
                self.kok.position = SCNVector3(x0 + (hedefX - x0) * q, y0 + (hedefY() - y0) * q, 300 * q)
                self.yurumeAdimi(el, Double(1 - q))
            },
            bekle(0.9) { p, el in   // camın ardından içeri bakınır
                self.kafaEk = SCNVector3(-0.05, CGFloat(sin(el * 3) * 0.35), CGFloat(sin(el * 2) * 0.12)) },
        ] + camaOrta() + [
            // tekrar küçülüp zemine döner
            Adim(0.9, basla: { _ in y0 = self.kok.position.y; self.kafaEk = SCNVector3(0, 0, 0) }) { p, _ in
                let q = CGFloat(yumusat(p))
                let s = self.S * (buyuk - (buyuk - 1) * q)
                self.kok.scale = SCNVector3(s, s, s)
                self.kok.position = SCNVector3(hedefX, y0 + (self.zemin - y0) * q, 300 * (1 - q))
                if p >= 1 { self.duzDur(); self.kok.scale = SCNVector3(self.S, self.S, self.S) }
            },
        ]
    }

    /// eklem kameraya doğru vurur; her vuruşta camda halka + tıkırtı
    func camaVur(_ adet: Int, aralik: Double, sert: Bool = false) -> Adim {
        var vurulan = 0
        return bekle(Double(adet) * aralik + 0.25) { _, el in
            let faz = (el / aralik).truncatingRemainder(dividingBy: 1)
            let darbe = faz < 0.35 ? faz / 0.35 : max(0, 1 - (faz - 0.35) / 0.65)
            let ileri: Double = sert ? 0.75 : 0.5
            self.kolSag.eulerAngles = SCNVector3(CGFloat(-1.25 - ileri * darbe), 0, 0.75)
            self.kafaEk = SCNVector3(-0.05, -0.1, CGFloat(sert ? 0.0 : 0.15))
            let sayi = Int(el / aralik)
            if sayi < adet && sayi >= vurulan && faz > 0.3 {
                vurulan = sayi + 1
                let el_ = self.kolSag.convertPosition(SCNVector3(0, -1.05, 0), to: nil)
                self.camHalkasi(SCNVector3(el_.x, el_.y, 1500), sert: sert)
                if let ses = NSSound(named: "Tink")?.copy() as? NSSound { ses.volume = sert ? 1 : 0.7; ses.play() }
            }
        }
    }

    func camHalkasi(_ p: SCNVector3, sert: Bool) {
        let g = SCNTorus(ringRadius: 10, pipeRadius: 1.2)
        let m = SCNMaterial(); m.lightingModel = .constant
        m.diffuse.contents = NSColor(white: 1, alpha: 0.85); g.materials = [m]
        let n = SCNNode(geometry: g)
        n.position = p
        n.eulerAngles.x = .pi / 2
        sahne.rootNode.addChildNode(n)
        let buyume = SCNAction.scale(to: sert ? 6 : 4.5, duration: 0.45)
        buyume.timingMode = .easeOut
        n.runAction(.sequence([.group([buyume, .fadeOut(duration: 0.45)]), .removeFromParentNode()]))
    }

    func cekic(_ sure: Double) -> Adim {
        var sonVurus = -1.0
        return bekle(sure) { _, el in
            let faz: Double = (el * 3.2).truncatingRemainder(dividingBy: 1)
            let inis: Double = faz < 0.7 ? faz / 0.7 : 1 - (faz - 0.7) / 0.3
            let aci: Double = -2.9 + 2.5 * inis
            self.kolSag.eulerAngles.x = CGFloat(aci)
            self.kolSol.eulerAngles.z = -0.4
            self.kafaEk.x = 0.35
            if faz > 0.68 && faz < 0.75 && el - sonVurus > 0.2 {
                sonVurus = el
                let el_ = self.kolSag.convertPosition(SCNVector3(0, -1.05, 0), to: nil)
                self.kivilcim(el_, adet: 90, renk: NSColor(calibratedRed: 1, green: 0.8, blue: 0.3, alpha: 1))
            }
        }
    }

    func kagitSac(_ sure: Double) -> Adim {
        var son = 0.0
        return bekle(sure) { _, el in
            self.kolSol.eulerAngles.x = CGFloat(-1.4 + sin(el * 14) * 0.5)
            self.kolSag.eulerAngles.x = CGFloat(-1.2 - sin(el * 14) * 0.5)
            self.kafaEk.y = CGFloat(sin(el * 5) * 0.3)
            guard el - son > 0.13, let c = self.cekmece else { return }
            son = el
            let kag = SCNBox(width: 15, height: 20, length: 0.5, chamferRadius: 0)
            kag.materials = [self.duz(NSColor(white: 0.96, alpha: 1))]
            let n = SCNNode(geometry: kag)
            let p = c.convertPosition(SCNVector3(0, 0.3, 0.2), to: nil)
            n.position = SCNVector3(p.x, p.y, 150)
            self.ucur(n, hiz: SCNVector3(rnd(-260, 260), rnd(250, 520), 0), donus: SCNVector3(rnd(-8, 8), rnd(-8, 8), rnd(-8, 8)),
                      omur: Double.random(in: 7...10))
        }
    }

    func dolapKur(_ x: CGFloat) {
        dolapKaldir()
        let d = SCNNode()
        d.scale = SCNVector3(S, S, S)
        d.position = SCNVector3(x, zemin + 500, -60)
        let govdeG = SCNBox(width: 2.2, height: 3.2, length: 1.2, chamferRadius: 0.06)
        govdeG.materials = [duz(NSColor(calibratedRed: 0.45, green: 0.47, blue: 0.42, alpha: 1))]
        let g = SCNNode(geometry: govdeG); g.position = SCNVector3(-1.1, 1.6, 0); d.addChildNode(g)
        for i in 0..<3 {
            let c = SCNBox(width: 1.95, height: 0.9, length: 0.12, chamferRadius: 0.04)
            c.materials = [duz(NSColor(calibratedRed: 0.55, green: 0.57, blue: 0.52, alpha: 1))]
            let n = SCNNode(geometry: c); n.position = SCNVector3(-1.1, 0.55 + CGFloat(i) * 1.02, 0.62); d.addChildNode(n)
            let kulp = SCNBox(width: 0.5, height: 0.1, length: 0.1, chamferRadius: 0.03); kulp.materials = [metal]
            let k = SCNNode(geometry: kulp); k.position = SCNVector3(0, 0.15, 0.1); n.addChildNode(k)
            if i == 2 { cekmece = n }
        }
        sahne.rootNode.addChildNode(d)
        dolap = d
    }

    func dolapKaldir() { dolap?.removeFromParentNode(); dolap = nil; cekmece = nil }

    /// en öndeki başka uygulama penceresi (yerel koordinatta); izin gerektirmez
    func onPencere() -> NSRect? {
        guard let liste = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return nil }
        let benim = ProcessInfo.processInfo.processIdentifier
        let anaH = NSScreen.screens[0].frame.height
        for w in liste {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  (w[kCGWindowOwnerPID as String] as? Int32) != benim,
                  let b = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: b as CFDictionary),
                  r.width > 320, r.height > 220 else { continue }
            let yerel = NSRect(x: r.minX - cerceve.minX, y: anaH - r.maxY - cerceve.minY, width: r.width, height: r.height)
            // üstü ekranda, robot sığacak yerde olmalı
            guard yerel.maxY < H - 170, yerel.maxY > zemin + 160, yerel.minX > -50, yerel.maxX < W + 50 else { return nil }
            return yerel
        }
        return nil
    }
}

// MARK: ajan adı etiketi (misafir robotun başında "<ad> ajanı")
extension Gezgin {
    func adYaz(_ ad: String) {
        var temiz = ad.trimmingCharacters(in: .whitespacesAndNewlines)
        if temiz.count > 28 { temiz = String(temiz.prefix(27)) + "…" }
        let yazi = temiz.isEmpty ? "" : (temiz.lowercased().hasSuffix("ajanı") ? temiz : temiz + " ajanı")
        if yazi == etiketYazi { return }
        etiketYazi = yazi
        etiket?.removeFromParentNode(); etiket = nil
        if yazi.isEmpty { return }
        let font = NSFont.systemFont(ofSize: 26, weight: .semibold)
        let oz: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
        let boy = (yazi as NSString).size(withAttributes: oz)
        let w = ceil(boy.width) + 28, h = ceil(boy.height) + 12
        let resim = NSImage(size: NSSize(width: w, height: h), flipped: false) { r in
            NSColor(white: 0, alpha: 0.6).setFill()
            NSBezierPath(roundedRect: r, xRadius: h / 2, yRadius: h / 2).fill()
            (yazi as NSString).draw(at: NSPoint(x: 14, y: 6), withAttributes: oz)
            return true
        }
        let yukseklik: CGFloat = 0.8   // robot biriminde (kok S ile ölçeklenir): ekranda ≈15 nokta
        let duz = SCNPlane(width: yukseklik * w / h, height: yukseklik)
        let mat = SCNMaterial(); mat.diffuse.contents = resim; mat.lightingModel = .constant
        mat.isDoubleSided = true; mat.readsFromDepthBuffer = false
        duz.materials = [mat]
        let n = SCNNode(geometry: duz)
        n.position = SCNVector3(0, 4.3, 0)
        n.renderingOrder = 100
        n.constraints = [SCNBillboardConstraint()]
        kok.addChildNode(n)
        etiket = n
    }
}

