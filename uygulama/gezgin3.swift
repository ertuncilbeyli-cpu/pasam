// Gezgin'in çeşit paketi: rastgele kaza sonları, giriş yürüyüşleri, ara hareketler
// ve eski skeçlerin (tırmanma, akrobasi, arşiv, pencere, uyku) çok dallı halleri.
import AppKit
import SceneKit

/// test: --kaza N  (her düşüşte bu kaza sonu; --kaza N --skec 99 sadece kazayı tekrar tekrar oynatır)
let ZORLA_KAZA: Int? = {
    let a = CommandLine.arguments
    if let i = a.firstIndex(of: "--kaza"), i + 1 < a.count { return Int(a[i + 1]) }
    return nil
}()

extension Gezgin {
    // MARK: küçük yardımcılar
    func tek(_ f: @escaping () -> Void) -> Adim { Adim(0, basla: { _ in f() }) }

    /// oturma pozu (q: 0 ayakta … 1 oturmuş)
    func otur(_ q: CGFloat) {
        iskelet.position.y = MERKEZ - 1.05 * q
        bacakSol.eulerAngles.x = -1.5 * q; bacakSag.eulerAngles.x = -1.5 * q
    }

    /// yan yatma (q: 0 ayakta … 1 yerde boylu boyunca)
    func yat(_ q: CGFloat, yon: CGFloat) {
        iskelet.eulerAngles.z = yon * .pi / 2 * q
        iskelet.position.y = MERKEZ - (MERKEZ - 1.0) * q
    }

    func tada() -> Adim {
        bekle(1.1) { p, _ in
            let k = CGFloat(sin(min(p * 2, 1) * .pi / 2)) * 2.6
            self.kolSol.eulerAngles.z = -k; self.kolSag.eulerAngles.z = k
            if p >= 1 { self.duzDur() }
        }
    }

    func kafaUstu() -> Adim {
        bekle(0.8) { _, el in
            self.iskelet.eulerAngles.z = .pi + CGFloat(sin(el * 14) * 0.12)
            self.bacakSol.eulerAngles.z = CGFloat(sin(el * 10) * 0.6); self.bacakSag.eulerAngles.z = CGFloat(-sin(el * 10) * 0.6)
        }
    }

    func kafaCikar() {
        let k = robot.kafa
        guard k.parent === boyun else { return }
        let wp = k.worldPosition
        k.removeFromParentNode(); sahne.rootNode.addChildNode(k)
        k.scale = SCNVector3(k.scale.x * S, k.scale.y * S, k.scale.z * S)
        k.position = wp
    }

    func kafaTak() {
        let k = robot.kafa
        guard k.parent !== boyun else { return }
        k.removeFromParentNode(); boyun.addChildNode(k)
        k.scale = SCNVector3(k.scale.x / S, k.scale.y / S, k.scale.z / S)
        k.position = SCNVector3(0, 0.75, 0)
    }

    func duman() {
        let g = SCNSphere(radius: rnd(6, 11))
        let m = SCNMaterial(); m.lightingModel = .constant; m.diffuse.contents = NSColor(white: 0.35, alpha: 0.55); g.materials = [m]
        let n = SCNNode(geometry: g)
        let k = robot.kafa.worldPosition
        n.position = SCNVector3(k.x + rnd(-12, 12), k.y + 20, 120)
        ucur(n, hiz: SCNVector3(rnd(-20, 20), rnd(50, 90), 0), donus: SCNVector3(0, 0, 0), yercekimi: false, omur: 2.0)
        n.runAction(.scale(to: 2.4, duration: 2))
    }

    // MARK: kaza sonları — her düşüşten sonra rastgele biri
    func kaza(_ secim: Int? = nil) -> [Adim] {
        switch secim ?? ZORLA_KAZA ?? Int.random(in: 0..<9) {
        case 0, 1: return [parcalan(), toparlan(), silkin()]
        case 2: return ezilme()
        case 3: return sersemleme()
        case 4: return kafaKopma()
        case 5: return carpilma()
        case 6: return sekme()
        case 7: return yuzustu()
        default: return sendele()
        }
    }

    func ezilme() -> [Adim] {
        [tek {
            self.duzDur(); self.yuz = "baglaniyor"
            self.iskelet.scale = SCNVector3(1.4, 0.2, 1); self.iskelet.position.y = self.MERKEZ * 0.2
            self.kivilcim(SCNVector3(self.kok.position.x, self.zemin + 15, 0), adet: 160, renk: .white) },
         bekle(Double.random(in: 0.8...1.4)) { _, el in self.kafaEk = SCNVector3(0, CGFloat(sin(el * 7)) * 0.3, 0) },
         kabar(), silkin()]
    }

    /// yassı halden pıt diye eski haline döner
    func kabar() -> Adim {
        bekle(0.5) { p, _ in
            let q = CGFloat(yumusat(p))
            let sy = 0.2 + 0.8 * q + CGFloat(sin(p * .pi)) * 0.25
            self.iskelet.scale = SCNVector3(1.4 - 0.4 * q, sy, 1)
            self.iskelet.position.y = self.MERKEZ * sy
            if p >= 1 { self.duzDur(); self.yuz = "bekliyor"; self.kafaEk = SCNVector3(0, 0, 0) }
        }
    }

    /// yere oturur, kafasının etrafında yıldızlar döner
    func sersemleme() -> [Adim] {
        var yildizlar: [SCNNode] = []
        return [
            Adim(0.35, basla: { _ in
                self.duzDur(); self.yuz = "baglaniyor"
                for _ in 0..<4 {
                    let g = SCNText(string: "★", extrusionDepth: 1); g.font = NSFont.systemFont(ofSize: 18, weight: .bold)
                    let m = SCNMaterial(); m.lightingModel = .constant; m.diffuse.contents = NSColor.systemYellow; g.materials = [m]
                    let n = SCNNode(geometry: g); n.pivot = SCNMatrix4MakeTranslation(7, 9, 0)
                    self.esyaEkle(n); yildizlar.append(n)
                }
            }) { p, _ in self.otur(CGFloat(yumusat(p))) },
            bekle(Double.random(in: 1.8...2.8)) { _, el in
                self.kafaEk = SCNVector3(CGFloat(sin(el * 3)) * 0.15, 0, CGFloat(sin(el * 4)) * 0.3)
                self.iskelet.eulerAngles.z = CGFloat(sin(el * 4 + 1)) * 0.12
                let k = self.robot.kafa.worldPosition
                for (i, n) in yildizlar.enumerated() {
                    let a = el * 5 + Double(i) * .pi / 2
                    n.position = SCNVector3(k.x + CGFloat(cos(a)) * 38, k.y + 30 + CGFloat(sin(a)) * 9, k.z + CGFloat(sin(a)) * 40)
                }
            },
            Adim(0.5, basla: { _ in
                for n in yildizlar { n.removeFromParentNode() }
                self.esyalar.removeAll { yildizlar.contains($0) }
                self.yuz = "bekliyor"; self.kafaEk = SCNVector3(0, 0, 0); self.iskelet.eulerAngles.z = 0
            }) { p, _ in self.otur(1 - CGFloat(yumusat(p))); if p >= 1 { self.duzDur() } },
            silkin(),
        ]
    }

    /// kafası kopup seke seke yuvarlanır; gövde el yordamıyla bulup geri takar
    func kafaKopma() -> [Adim] {
        var hx: CGFloat = 0, hy: CGFloat = 0, vy: CGFloat = 0, hedefX: CGFloat = 0, yon: CGFloat = 1, sonEl = 0.0, x0: CGFloat = 0
        let taban = { self.zemin + 0.7 * self.S }
        return [
            tek {
                self.duzDur(); self.yuz = "dinliyor"
                let bp = self.boyun.worldPosition
                self.kafaCikar()
                hx = self.robot.kafa.position.x; hy = self.robot.kafa.position.y
                yon = Bool.random() ? 1 : -1
                if hx + yon * 260 > self.W - 60 || hx + yon * 260 < 60 { yon = -yon }
                hedefX = hx + yon * rnd(150, 240)
                vy = 560; sonEl = 0
                self.kivilcim(bp, adet: 140, renk: .orange)
            },
            bekle(1.5) { p, el in
                let dt = CGFloat(el - sonEl); sonEl = el
                vy -= 1700 * dt; hy += vy * dt
                if hy < taban() { hy = taban(); vy = -vy * 0.45 }
                let x = hx + (hedefX - hx) * CGFloat(yumusat(p))
                self.robot.kafa.position = SCNVector3(x, hy, 60)
                self.kafaEk = SCNVector3(0, 0, -yon * (x - hx) / (0.75 * self.S))
                let s = CGFloat(sin(el * 20))
                self.kolSol.eulerAngles.z = -2.2 + s * 0.5; self.kolSag.eulerAngles.z = 2.2 + s * 0.5
            },
            tek { self.duzDur(); x0 = self.kok.position.x },
            korYuru({ x0 - yon * 70 }),                                   // önce yanlış yöne
            bekle(0.7) { _, el in
                self.kok.eulerAngles.y = CGFloat(sin(el * 6)) * 0.9
                self.kolSol.eulerAngles.x = -1.5; self.kolSag.eulerAngles.x = -1.5 },
            korYuru({ hedefX - yon * 30 }),
            Adim(0.7, basla: { _ in
                hx = self.robot.kafa.position.x; hy = self.robot.kafa.position.y
                self.kafaEk = SCNVector3(0, 0, 0)
            }) { p, _ in
                let q = CGFloat(yumusat(p))
                let b = self.boyun.convertPosition(SCNVector3(0, 0.75, 0), to: nil)
                self.robot.kafa.position = SCNVector3(hx + (b.x - hx) * q, hy + (b.y - hy) * q + 60 * CGFloat(sin(p * .pi)), 60 * (1 - q) + b.z * q)
                self.kolSol.eulerAngles.z = -2.6 * CGFloat(sin(p * .pi)); self.kolSag.eulerAngles.z = 2.6 * CGFloat(sin(p * .pi))
                if p >= 1 { self.kafaTak() }
            },
            bekle(0.6) { p, _ in   // vida gibi sıkıştırır
                self.kafaEk = SCNVector3(0, CGFloat(p) * 4 * .pi, 0)
                if p >= 1 { self.kafaEk = SCNVector3(0, 0, 0); self.yuz = "bekliyor"; self.duzDur() } },
            silkin(),
        ]
    }

    /// kör yürüyüş, kollar önde
    func korYuru(_ hedef: @escaping () -> CGFloat) -> Adim {
        var x0: CGFloat = 0, x1: CGFloat = 0
        return Adim(1, basla: { a in
            x0 = self.kok.position.x; x1 = min(max(hedef(), 40), self.W - 40)
            a.sure = Double(max(abs(x1 - x0) / 80, 0.4))
        }) { p, el in
            self.kok.position.x = x0 + (x1 - x0) * CGFloat(p)
            self.kok.eulerAngles.y = x1 > x0 ? 0.9 : -0.9
            self.yurumeAdimi(el, 0.6, frekans: 6)
            let s = CGFloat(sin(el * 5))
            self.kolSol.eulerAngles.x = -1.5 + s * 0.3; self.kolSag.eulerAngles.x = -1.5 - s * 0.3
        }
    }

    /// elektrik çarpar: titrer, kıvılcım saçar, sonra tüter ve öksürür
    func carpilma() -> [Adim] {
        var son = 0.0
        return [
            tek { self.duzDur(); self.yuz = "baglaniyor"; son = 0 },
            bekle(1.3) { _, el in
                self.iskelet.position = SCNVector3(rnd(-0.08, 0.08), self.MERKEZ + rnd(-0.06, 0.06), 0)
                self.kolSol.eulerAngles.z = -rnd(0.8, 2.8); self.kolSag.eulerAngles.z = rnd(0.8, 2.8)
                self.bacakSol.eulerAngles.z = -rnd(0, 0.5); self.bacakSag.eulerAngles.z = rnd(0, 0.5)
                self.kok.opacity = rnd(0.45, 1)
                if el - son > 0.12 {
                    son = el
                    self.kivilcim(self.govde.worldPosition, adet: 40, renk: NSColor(calibratedRed: 0.5, green: 0.8, blue: 1, alpha: 1))
                }
            },
            tek { self.duzDur(); self.kok.opacity = 1; son = 0 },
            bekle(1.8) { _, el in
                self.iskelet.eulerAngles.z = CGFloat(sin(el * 2)) * 0.06
                self.kafaEk = SCNVector3(CGFloat(max(0, sin(el * 9))) * 0.35, 0, 0)
                if el - son > 0.25 { son = el; self.duman() }
            },
            tek { self.kafaEk = SCNVector3(0, 0, 0); self.yuz = "bekliyor"; self.duzDur() },
            silkin(),
        ]
    }

    /// top gibi sekerek yuvarlanır, popo üstü oturur
    func sekme() -> [Adim] {
        var x0: CGFloat = 0, yon: CGFloat = 1
        return [
            tek { self.duzDur(); x0 = self.kok.position.x; yon = x0 < self.W / 2 ? 1 : -1; self.yuz = "dinliyor" },
            bekle(1.8) { p, _ in
                let t3 = p * 3, i = floor(t3), f = t3 - i
                let yuk = 170 * pow(0.45, i)
                self.kok.position = SCNVector3(x0 + yon * 220 * CGFloat(yumusat(p)), self.zemin + CGFloat(yuk * 4 * f * (1 - f)), 0)
                self.iskelet.eulerAngles.z = -yon * CGFloat(p) * 4 * .pi
                self.kolSol.eulerAngles.z = -1.4; self.kolSag.eulerAngles.z = 1.4
                self.bacakSol.eulerAngles.x = -1.3; self.bacakSag.eulerAngles.x = -1.3
                if p >= 1 { self.duzDur() }
            },
            Adim(0.3) { p, _ in self.otur(CGFloat(yumusat(p))) },
            bekle(0.9) { _, el in self.kafaEk = SCNVector3(0, CGFloat(sin(el * 6)) * 0.5, 0) },
            Adim(0.4) { p, _ in
                self.otur(1 - CGFloat(p))
                if p >= 1 { self.duzDur(); self.kafaEk = SCNVector3(0, 0, 0); self.yuz = "bekliyor" } },
        ]
    }

    /// yüzüstü kapaklanır, çırpınır, kalkar
    func yuzustu() -> [Adim] {
        let yon: CGFloat = Bool.random() ? 1 : -1
        return [
            tek { self.duzDur(); self.yuz = "baglaniyor" },
            Adim(0.3) { p, _ in self.yat(CGFloat(p * p), yon: yon) },
            tek { self.kivilcim(SCNVector3(self.kok.position.x, self.zemin + 10, 0), adet: 90, renk: .gray) },
            bekle(Double.random(in: 1.0...1.8)) { _, el in
                let s = CGFloat(sin(el * 14))
                self.bacakSol.eulerAngles.z = s * 0.6; self.bacakSag.eulerAngles.z = -s * 0.6
                self.kolSol.eulerAngles.z = -s * 0.7; self.kolSag.eulerAngles.z = s * 0.7 },
            Adim(0.5) { p, _ in
                self.yat(1 - CGFloat(yumusat(p)), yon: yon)
                if p >= 1 { self.duzDur(); self.yuz = "bekliyor" } },
            silkin(),
        ]
    }

    /// sendeleyip toparlanır: "bir şey olmadı"
    func sendele() -> [Adim] {
        var x0: CGFloat = 0
        return [
            tek { self.duzDur(); x0 = self.kok.position.x },
            bekle(1.4) { p, el in
                self.iskelet.eulerAngles.z = CGFloat(sin(el * 5)) * 0.3 * CGFloat(1 - p)
                self.kok.position.x = x0 + CGFloat(sin(el * 5)) * 25 * CGFloat(1 - p)
                self.kolSol.eulerAngles.z = -1.6 - CGFloat(sin(el * 7)) * 0.5; self.kolSag.eulerAngles.z = 1.6 - CGFloat(sin(el * 7)) * 0.5
                if p >= 1 { self.duzDur() } },
            tada(),
        ]
    }

    // MARK: girişler — skeçten önce farklı yürüyüşler
    func giris() -> [Adim] {
        let hedef = rnd(120, max(130, W - 120))
        var plan: [Adim]
        switch Int.random(in: 0..<7) {
        case 0: plan = [yuru({ hedef })]
        case 1: plan = [yuru({ hedef }, hiz: 330, frekans: 17), nefes()]
        case 2: plan = [sinsi({ hedef })]
        case 3: plan = [geriGeri({ hedef })]
        case 4: plan = sekerek(hedef)
        case 5: plan = [cember({ hedef })]
        default: plan = [yuru({ hedef }, hiz: 70, frekans: 4)]   // ağır aksak
        }
        plan.append(bakin())
        if Double.random(in: 0...1) < 0.55 { plan += araBit() }
        return plan
    }

    func bakin() -> Adim {
        let tur = Int.random(in: 0..<3)
        return bekle(Double.random(in: 0.8...1.6)) { p, el in
            switch tur {
            case 0: self.kafaEk.y = CGFloat(sin(p * .pi * 2) * 0.7)
            case 1: self.kafaEk = SCNVector3(-0.35 * CGFloat(sin(p * .pi)), 0, 0)
            default: self.kafaEk = SCNVector3(0, 0, CGFloat(sin(el * 3)) * 0.3)
            }
            if p >= 1 { self.kafaEk = SCNVector3(0, 0, 0) }
        }
    }

    func nefes() -> Adim {
        bekle(1.2) { p, el in
            self.iskelet.position.y = self.MERKEZ - 0.1 + CGFloat(sin(el * 14)) * 0.05
            self.kolSol.eulerAngles.z = -0.3; self.kolSag.eulerAngles.z = 0.3
            self.kafaEk = SCNVector3(0.3, 0, 0)
            if p >= 1 { self.duzDur(); self.kafaEk = SCNVector3(0, 0, 0) }
        }
    }

    func sinsi(_ hedef: @escaping () -> CGFloat) -> Adim {
        var x0: CGFloat = 0, x1: CGFloat = 0
        return Adim(1, basla: { a in
            x0 = self.kok.position.x; x1 = min(max(hedef(), 40), self.W - 40)
            a.sure = Double(max(abs(x1 - x0) / 65, 0.5)); self.duzDur()
        }) { p, el in
            self.kok.position.x = x0 + (x1 - x0) * CGFloat(p)
            self.kok.eulerAngles.y = x1 > x0 ? 0.9 : -0.9
            let s = CGFloat(sin(el * 5))
            self.bacakSol.eulerAngles.x = s * 0.7 - 0.3; self.bacakSag.eulerAngles.x = -s * 0.7 - 0.3
            self.iskelet.position.y = self.MERKEZ - 0.2 + abs(s) * 0.12
            self.kolSol.eulerAngles = SCNVector3(-1.3, 0, -0.3); self.kolSag.eulerAngles = SCNVector3(-1.6, 0, 0.3)
            self.kafaEk = SCNVector3(0, CGFloat(sin(el * 1.7)) * 0.6, 0)
            if p >= 1 { self.duzDur(); self.kafaEk = SCNVector3(0, 0, 0) }
        }
    }

    /// geri geri kayarak yürür (ay yürüyüşü)
    func geriGeri(_ hedef: @escaping () -> CGFloat, sinirsiz: Bool = false) -> Adim {
        var x0: CGFloat = 0, x1: CGFloat = 0
        return Adim(1, basla: { a in
            x0 = self.kok.position.x; x1 = sinirsiz ? hedef() : min(max(hedef(), 40), self.W - 40)
            a.sure = Double(max(abs(x1 - x0) / 110, 0.4)); self.duzDur()
        }) { p, el in
            self.kok.position.x = x0 + (x1 - x0) * CGFloat(p)
            self.kok.eulerAngles.y = x1 > x0 ? -0.9 : 0.9
            let s = CGFloat(sin(el * 7))
            self.bacakSol.eulerAngles.x = max(0, s) * 0.6; self.bacakSag.eulerAngles.x = max(0, -s) * 0.6
            self.kolSol.eulerAngles.x = s * 0.4; self.kolSag.eulerAngles.x = -s * 0.4
            if p >= 1 { self.duzDur() }
        }
    }

    func sekerek(_ hedef: CGFloat) -> [Adim] {
        var x0: CGFloat = 0
        var plan: [Adim] = [tek { x0 = self.kok.position.x }]
        let x1 = min(max(hedef, 40), W - 40)
        for i in 1...4 {
            plan.append(zipla({ CGPoint(x: x0 + (x1 - x0) * CGFloat(i) / 4, y: self.zemin) }, sure: 0.42, takla: 0, yukseklik: 45))
        }
        return plan
    }

    /// yan takla (çember) atarak ilerler
    func cember(_ hedef: @escaping () -> CGFloat, sinirsiz: Bool = false) -> Adim {
        var x0: CGFloat = 0, x1: CGFloat = 0
        return Adim(1, basla: { a in
            x0 = self.kok.position.x; x1 = sinirsiz ? hedef() : min(max(hedef(), 40), self.W - 40)
            a.sure = Double(max(abs(x1 - x0) / 210, 0.7)); self.duzDur()
        }) { p, _ in
            let yon: CGFloat = x1 > x0 ? 1 : -1
            self.kok.position.x = x0 + (x1 - x0) * CGFloat(p)
            let tur = max(1, CGFloat(round(abs(x1 - x0) / 140)))
            let aci = 2 * .pi * tur * CGFloat(p)
            self.iskelet.eulerAngles.z = -yon * aci
            self.iskelet.position.y = self.MERKEZ - (self.MERKEZ - 1.1) * (1 - cos(aci)) / 2
            self.kolSol.eulerAngles.z = -2.4; self.kolSag.eulerAngles.z = 2.4
            self.bacakSol.eulerAngles.z = -0.5; self.bacakSag.eulerAngles.z = 0.5
            if p >= 1 { self.duzDur() }
        }
    }

    // MARK: ara hareketler — skeçlerin arasına serpiştirilir
    func araBit() -> [Adim] {
        switch Int.random(in: 0..<7) {
        case 0:   // gerinme
            return [bekle(1.6) { p, _ in
                let q = CGFloat(sin(p * .pi))
                self.kolSol.eulerAngles.z = -2.8 * q; self.kolSag.eulerAngles.z = 2.8 * q
                self.iskelet.scale = SCNVector3(1, 1 + 0.08 * q, 1)
                self.kafaEk = SCNVector3(-0.3 * q, 0, 0)
                if p >= 1 { self.duzDur(); self.kafaEk = SCNVector3(0, 0, 0) } }]
        case 1:   // kafa kaşıma
            return [bekle(1.5) { p, el in
                self.kolSag.eulerAngles = SCNVector3(0, 0, 2.6 + CGFloat(sin(el * 25)) * 0.15)
                self.kafaEk = SCNVector3(0, 0, -0.25)
                if p >= 1 { self.duzDur(); self.kafaEk = SCNVector3(0, 0, 0) } }]
        case 2:   // dans
            return [bekle(Double.random(in: 2.0...3.4)) { p, el in
                let s = CGFloat(sin(el * 8))
                self.iskelet.eulerAngles.z = s * 0.18
                self.kolSol.eulerAngles.z = -1.2 - s * 1.0; self.kolSag.eulerAngles.z = 1.2 - s * 1.0
                self.bacakSol.eulerAngles.z = -max(0, s) * 0.5; self.bacakSag.eulerAngles.z = max(0, -s) * 0.5
                self.iskelet.position.y = self.MERKEZ + abs(s) * 0.12
                self.kok.eulerAngles.y = CGFloat(sin(el * 4)) * 0.6
                self.kafaEk = SCNVector3(0, 0, -s * 0.2)
                if p >= 1 { self.duzDur(); self.kafaEk = SCNVector3(0, 0, 0) } }]
        case 3:   // gölge boksu
            return [bekle(1.8) { p, el in
                let a = CGFloat(max(0, sin(el * 14))), b = CGFloat(max(0, -sin(el * 14)))
                self.kok.eulerAngles.y = 1.1
                self.kolSol.eulerAngles.x = -0.6 - 1.0 * a; self.kolSag.eulerAngles.x = -0.6 - 1.0 * b
                self.iskelet.position.y = self.MERKEZ + CGFloat(abs(sin(el * 7))) * 0.08
                if p >= 1 { self.duzDur() } }]
        case 4:   // hapşırma
            return [bekle(1.0) { p, _ in self.kafaEk = SCNVector3(-0.5 * CGFloat(p), 0, 0) },
                    Adim(0.4, basla: { _ in self.kivilcim(self.robot.kafa.worldPosition, adet: 70, renk: .white) }) { p, _ in
                        self.kafaEk = SCNVector3(0.5 * CGFloat(1 - p), 0, 0)
                        self.iskelet.position.y = self.MERKEZ + 0.3 * CGFloat(sin(p * .pi)) },
                    tek { self.duzDur(); self.kafaEk = SCNVector3(0, 0, 0) }]
        case 5:   // sana bakıp parmakla gösterir
            return [bekle(1.8) { p, el in
                self.kok.eulerAngles.y = 0
                self.kolSag.eulerAngles = SCNVector3(-1.4, 0, 0.6)
                self.kafaEk = SCNVector3(-0.1, 0, CGFloat(sin(el * 2)) * 0.1)
                self.yuz = "dinliyor"
                if p >= 1 { self.duzDur(); self.yuz = "bekliyor"; self.kafaEk = SCNVector3(0, 0, 0) } }]
        default:  // sinirli tepinme
            return [bekle(1.4) { p, el in
                self.bacakSol.eulerAngles.x = -CGFloat(max(0, sin(el * 16))) * 0.7
                self.bacakSag.eulerAngles.x = -CGFloat(max(0, -sin(el * 16))) * 0.7
                self.kolSol.eulerAngles.z = -0.5; self.kolSag.eulerAngles.z = 0.5
                self.kafaEk = SCNVector3(0.15, CGFloat(sin(el * 10)) * 0.25, 0)
                if p >= 1 { self.duzDur(); self.kafaEk = SCNVector3(0, 0, 0) } }]
        }
    }

    // MARK: tırmanma — 4 dal
    func tirmanmaSkeci() -> [Adim] {
        let sol = Bool.random()
        let kenarX: CGFloat = sol ? 42 : W - 42
        let tepe = min(H - 230, zemin + H * rnd(0.3, 0.62))
        let disari: CGFloat = sol ? 1 : -1
        var plan: [Adim] = [yuru({ kenarX }, hiz: rnd(140, 280), frekans: 11)]
        switch Int.random(in: 0..<4) {
        case 0:   // tepede paniğe kapılır, düşer
            plan += [tirman({ tepe }, sol: sol),
                     bekle(1.0) { _, el in self.kafaEk.x = 0.55; self.yuz = "dinliyor"
                         self.iskelet.eulerAngles.z = CGFloat(sin(el * 18) * 0.05) },
                     bekle(0.7) { _, el in
                         self.kolSol.eulerAngles.z = CGFloat(-2.6 + sin(el * 22) * 0.5); self.kolSag.eulerAngles.z = CGFloat(2.6 + sin(el * 22) * 0.5)
                         self.kolSol.eulerAngles.x = 0; self.kolSag.eulerAngles.x = 0 },
                     dus({ self.zemin }, kayma: disari * 60)] + kaza()
        case 1:   // yarı yolda eli kayar, sürtünerek iner
            plan += [tirman({ (tepe + self.zemin) / 2 + 40 }, sol: sol), kayarakIn()] + (Bool.random() ? kaza() : sendele())
        case 2:   // tepeye çıkar, zafer, salto ile atlar (iner ya da kafa üstü çakılır)
            let basarili = Bool.random()
            plan += [tirman({ tepe }, sol: sol), zafer(),
                     zipla({ CGPoint(x: kenarX + disari * rnd(180, 320), y: self.zemin) }, sure: 1.2,
                           takla: Int.random(in: 1...2), yukseklik: 120, basAsagi: !basarili)]
            plan += basarili ? [tada()] : [kafaUstu()] + kaza()
        default:  // tek elle asılı kalıp el sallar, eli kayar
            plan += [tirman({ tepe }, sol: sol), tekEl(), dus({ self.zemin }, kayma: disari * 40)] + kaza()
        }
        return plan
    }

    func kayarakIn() -> Adim {
        var y0: CGFloat = 0, son = 0.0
        return Adim(1, basla: { a in
            y0 = self.kok.position.y; a.sure = Double(max((y0 - self.zemin) / 260, 0.4)); son = 0; self.yuz = "dinliyor"
        }) { p, el in
            self.kok.position.y = y0 + (self.zemin - y0) * CGFloat(p * p)
            self.kolSol.eulerAngles.x = -2.6; self.kolSag.eulerAngles.x = -2.6
            self.bacakSol.eulerAngles.x = 0.3; self.bacakSag.eulerAngles.x = -0.2
            if el - son > 0.08 {
                son = el
                let e = self.kolSag.convertPosition(SCNVector3(0, -1.05, 0), to: nil)
                self.kivilcim(e, adet: 25, renk: NSColor(calibratedRed: 1, green: 0.7, blue: 0.2, alpha: 1))
            }
            if p >= 1 { self.duzDur(); self.yuz = "bekliyor" }
        }
    }

    func zafer() -> Adim {
        bekle(1.3) { _, el in
            self.kolSol.eulerAngles.x = -2.5
            self.kolSag.eulerAngles.x = -2.9 + CGFloat(sin(el * 12)) * 0.35
            self.kafaEk = SCNVector3(-0.3, 0, 0)
        }
    }

    func tekEl() -> Adim {
        bekle(1.8) { p, el in
            self.kolSol.eulerAngles.x = -2.6
            self.kolSag.eulerAngles.x = -1.2 + CGFloat(sin(el * 10)) * 0.6
            self.iskelet.eulerAngles.x = CGFloat(sin(el * 3)) * 0.15
            self.bacakSol.eulerAngles.x = CGFloat(sin(el * 4)) * 0.4; self.bacakSag.eulerAngles.x = -CGFloat(sin(el * 4)) * 0.4
            if p > 0.75 { self.yuz = "dinliyor"; self.kolSag.eulerAngles.x = -2.6 + CGFloat(sin(el * 30)) * 0.4 }
        }
    }

    // MARK: akrobasi — 5 dal
    func akrobasiSkeci() -> [Adim] {
        let yon: CGFloat = kok.position.x > W / 2 ? -1 : 1
        var inis: CGFloat = 0
        switch Int.random(in: 0..<5) {
        case 0:   // salto: takla sayısı ve iniş rastgele
            let takla = Int.random(in: 1...4)
            let sonuc = Int.random(in: 0..<3)
            var plan: [Adim] = [
                yuru({ self.kok.position.x + yon * 160 }, hiz: 330, frekans: 16),
                tek { inis = min(max(self.kok.position.x + yon * rnd(180, 320), 80), self.W - 80) },
                zipla({ CGPoint(x: inis, y: self.zemin) }, sure: 0.7 + 0.25 * Double(takla), takla: takla,
                      yukseklik: 140 + 70 * CGFloat(takla), basAsagi: sonuc == 1)]
            if sonuc == 0 { plan.append(tada()) } else if sonuc == 1 { plan += [kafaUstu()] + kaza() } else { plan += kaza() }
            return plan
        case 1:   // yerinde seri geri salto, sonuncusu bozulur
            let n = Int.random(in: 2...4)
            var plan: [Adim] = []
            for i in 0..<n {
                plan.append(zipla({ CGPoint(x: self.kok.position.x, y: self.zemin) }, sure: 0.75, takla: 1,
                                  yukseklik: 130 + CGFloat(i) * 25, basAsagi: i == n - 1))
            }
            return plan + [kafaUstu()] + kaza()
        case 2:
            return amuda(yon: yon)
        case 3:   // çember serisi, başı döner
            return [cember({ self.kok.position.x + yon * rnd(280, 440) })] + (Bool.random() ? sendele() : kaza())
        default:  // uçmaya çalışır
            return [
                yuru({ self.kok.position.x + yon * 180 }, hiz: 360, frekans: 18),
                tek { inis = min(max(self.kok.position.x + yon * 200, 80), self.W - 80) },
                zipla({ CGPoint(x: inis, y: self.zemin + 230) }, sure: 0.7, takla: 0, yukseklik: 60),
                kanatCirp(1.4),
                dus({ self.zemin }, kayma: yon * 50),
            ] + kaza()
        }
    }

    func kanatCirp(_ sure: Double) -> Adim {
        var y0: CGFloat = 0
        return Adim(sure, basla: { _ in y0 = self.kok.position.y; self.yuz = "bekliyor" }) { p, el in
            let s = CGFloat(sin(el * 22))
            self.kolSol.eulerAngles.z = -1.6 - s * 0.9; self.kolSag.eulerAngles.z = 1.6 + s * 0.9
            self.kok.position.y = y0 + CGFloat(sin(el * 11)) * 8 - CGFloat(p * p) * 40
            self.bacakSol.eulerAngles.x = s * 0.4; self.bacakSag.eulerAngles.x = -s * 0.4
            if p > 0.7 { self.yuz = "dinliyor"; self.kafaEk = SCNVector3(0.5, 0, 0) }
        }
    }

    /// amuda kalkar, elleri üstünde yürür, devrilir
    func amuda(yon: CGFloat) -> [Adim] {
        var x0: CGFloat = 0
        let P: CGFloat = 1.85
        return [
            Adim(0.7, basla: { _ in self.duzDur() }) { p, _ in
                let q = CGFloat(yumusat(p))
                self.iskelet.eulerAngles.z = -yon * .pi * q
                self.iskelet.position.y = self.MERKEZ + (P - self.MERKEZ) * q + 0.8 * CGFloat(sin(p * .pi))
                self.kolSol.eulerAngles.z = -3.0 * q; self.kolSag.eulerAngles.z = 3.0 * q },
            Adim(Double.random(in: 1.6...2.8), basla: { _ in x0 = self.kok.position.x }) { p, el in
                let s = CGFloat(sin(el * 8))
                self.kok.position.x = min(max(x0 + yon * 120 * CGFloat(p), 40), self.W - 40)
                self.kolSol.eulerAngles.z = -3.0 + s * 0.25; self.kolSag.eulerAngles.z = 3.0 + s * 0.25
                self.iskelet.eulerAngles.z = -yon * .pi + CGFloat(sin(el * 3)) * 0.12 * CGFloat(1 + p * 2)
                self.bacakSol.eulerAngles.z = -0.3 + s * 0.3; self.bacakSag.eulerAngles.z = 0.3 + s * 0.3 },
            Adim(0.45, basla: { _ in self.yuz = "dinliyor" }) { p, _ in
                self.iskelet.eulerAngles.z = -yon * (.pi + .pi / 2 * CGFloat(p * p))
                self.iskelet.position.y = P + (1.0 - P) * CGFloat(p) },
            tek { self.kivilcim(SCNVector3(self.kok.position.x, self.zemin + 10, 0), adet: 80, renk: .gray) },
            bekle(0.7) { _, el in
                self.bacakSol.eulerAngles.z = CGFloat(sin(el * 14)) * 0.5; self.bacakSag.eulerAngles.z = -CGFloat(sin(el * 14)) * 0.5 },
            Adim(0.5) { p, _ in
                let q = CGFloat(yumusat(p))
                self.iskelet.eulerAngles.z = -yon * (1.5 * .pi + .pi / 2 * q)
                self.iskelet.position.y = 1.0 + (self.MERKEZ - 1.0) * q
                if p >= 1 { self.duzDur(); self.yuz = "bekliyor" } },
            silkin(),
        ]
    }

    // MARK: arşiv — 4 dal
    func arsivSkeci() -> [Adim] {
        let x = rnd(260, max(270, W - 320))
        var plan: [Adim] = [
            Adim(0.6, basla: { _ in self.dolapKur(x) }) { p, _ in
                let q = CGFloat(p)
                self.dolap?.position.y = self.zemin + (1 - q * q) * 500
                if p >= 1 { self.dolap?.position.y = self.zemin; self.kivilcim(SCNVector3(x - 1.1 * self.S, self.zemin, 0), adet: 80, renk: .gray) }
            },
            yuru({ x + 1.6 * self.S }),
            Adim(0.3, basla: { _ in self.kok.eulerAngles.y = -0.9 }),
        ]
        let sonuc = Int.random(in: 0..<4)
        if sonuc != 2 {
            plan += [bekle(0.5) { p, _ in
                        self.cekmece?.position.z = 0.62 + CGFloat(p) * 0.7
                        self.kolSol.eulerAngles.x = -1.4 * CGFloat(p); self.kolSag.eulerAngles.x = -1.2 * CGFloat(p) },
                     kagitSac(Double.random(in: 1.5...3.5))]
        }
        switch sonuc {
        case 0: plan += dolapDevrilir()
        case 1: plan += cekmeceCarpar()
        case 2: plan += dolabaTekme()
        default: plan += elSikisir()
        }
        plan.append(Adim(0.4) { p, _ in self.dolap?.opacity = 1 - CGFloat(p); if p >= 1 { self.dolapKaldir() } })
        return plan
    }

    func dolapDevrilir() -> [Adim] {
        [Adim(0.45) { p, _ in self.dolap?.eulerAngles.z = -CGFloat.pi / 2 * CGFloat(p * p) },
         tek {
            self.duzDur()
            self.iskelet.scale = SCNVector3(1.35, 0.18, 1); self.iskelet.position.y = self.MERKEZ * 0.18
            self.yuz = "baglaniyor"
            self.kivilcim(SCNVector3(self.kok.position.x, self.zemin + 20, 0), adet: 200, renk: .white) },
         bekle(1.2),
         Adim(0.4) { p, _ in self.dolap?.opacity = 1 - CGFloat(p); if p >= 1 { self.dolapKaldir() } },
         kabar(), silkin()]
    }

    func cekmeceCarpar() -> [Adim] {
        [bekle(0.5) { _, el in
            self.cekmece?.position.x = -1.1 + CGFloat(sin(el * 40)) * 0.05
            self.kafaEk = SCNVector3(0, 0.3, 0) },
         Adim(0.15) { p, _ in self.cekmece?.position.x = -1.1 + 1.7 * CGFloat(p) },
         tek { self.kivilcim(self.robot.kafa.worldPosition, adet: 120, renk: .white); self.kafaEk = SCNVector3(0, 0, 0) },
         zipla({ CGPoint(x: min(self.kok.position.x + 220, self.W - 60), y: self.zemin) }, sure: 0.8, takla: 1, yukseklik: 90,
               basAsagi: Bool.random()),
         Adim(0.3) { p, _ in self.cekmece?.position.x = 0.6 - 1.7 * CGFloat(p) }] + kaza()
    }

    func dolabaTekme() -> [Adim] {
        var plan: [Adim] = [
            bekle(0.9) { _, el in   // çekmece açılmıyor, asılır
                self.kolSol.eulerAngles.x = -1.4 + CGFloat(sin(el * 20)) * 0.2; self.kolSag.eulerAngles.x = -1.4 - CGFloat(sin(el * 20)) * 0.2
                self.iskelet.eulerAngles.z = -0.15 },
            Adim(0.35, basla: { _ in self.duzDur(); self.kok.eulerAngles.y = -0.9 }) { p, _ in
                self.bacakSag.eulerAngles.x = -1.6 * CGFloat(sin(p * .pi))
                if p > 0.45 { self.dolap?.eulerAngles.z = CGFloat(sin(p * 30)) * 0.05 } },
            tek { self.kivilcim(SCNVector3(self.kok.position.x - 30, self.zemin + 20, 0), adet: 60, renk: .gray) },
            bekle(1.6) { _, el in   // ayağını tutup tek ayak zıplar
                self.yuz = "dinliyor"
                self.kok.position.y = self.zemin + abs(CGFloat(sin(el * 9))) * 25
                self.bacakSag.eulerAngles.x = -1.3; self.kolSag.eulerAngles.x = -1.0; self.kolSol.eulerAngles.z = -1.2
                self.kafaEk = SCNVector3(0.2, 0, CGFloat(sin(el * 5)) * 0.3)
                self.dolap?.eulerAngles.z = CGFloat(sin(el * 12)) * 0.05 * CGFloat(max(0, 1 - el)) },
            tek { self.kok.position.y = self.zemin; self.duzDur(); self.kafaEk = SCNVector3(0, 0, 0); self.yuz = "bekliyor"
                self.kok.eulerAngles.y = -0.9; self.dolap?.eulerAngles.z = 0 },
        ]
        if Bool.random() { plan += dolapDevrilir() }
        else {
            plan += [bekle(0.4) { p, _ in self.cekmece?.position.z = 0.62 + CGFloat(p) * 0.7 },   // kendiliğinden açılır
                     kagitSac(1.6), tada()]
        }
        return plan
    }

    func elSikisir() -> [Adim] {
        [Adim(0.15) { p, _ in self.cekmece?.position.z = 1.32 - 0.7 * CGFloat(p) },
         tek { self.kivilcim(self.kolSag.convertPosition(SCNVector3(0, -1.05, 0), to: nil), adet: 70, renk: .white) },
         bekle(1.6) { _, el in
            self.yuz = "baglaniyor"
            self.kolSol.eulerAngles.x = -1.3; self.kolSag.eulerAngles.x = -1.3
            self.iskelet.eulerAngles.z = -0.25 + CGFloat(sin(el * 18)) * 0.06
            self.bacakSol.eulerAngles.x = 0.4; self.bacakSag.eulerAngles.x = -0.5 },
         tek { self.cekmece?.position.z = 1.32; self.yuz = "dinliyor" },
         zipla({ CGPoint(x: min(self.kok.position.x + 200, self.W - 60), y: self.zemin) }, sure: 0.7, takla: 0, yukseklik: 70)] + kaza()
    }

    // MARK: pencere — 4 iş × 3 bitiş
    func pencereSkeci() -> [Adim] {
        guard let r = onPencere() else { return tirmanmaSkeci() }
        let ust = r.maxY
        let baslX = min(max(r.minX + 70, 60), W - 60)
        var plan: [Adim] = [
            yuru({ max(r.minX - 90, 50) }),
            zipla({ CGPoint(x: baslX, y: ust) }, sure: 1.0, takla: Int.random(in: 0...1), yukseklik: 120),
            yuru({ r.minX + r.width * CGFloat.random(in: 0.3...0.65) }, hiz: 120),
        ]
        switch Int.random(in: 0..<4) {
        case 0: plan.append(cekic(Double.random(in: 1.8...3.2)))
        case 1: plan.append(matkap(Double.random(in: 1.8...3.0)))
        case 2: plan += tepin(Int.random(in: 3...5), ust: ust)
        default: plan += [yuru({ r.maxX - 25 }, hiz: 120), oturSalla(Double.random(in: 2.5...4))]
        }
        switch Int.random(in: 0..<3) {
        case 0: plan += [yuru({ r.maxX - 8 }, hiz: 170), kayma(), dus({ self.zemin }, kayma: 50)] + kaza()
        case 1: plan += [yuru({ r.maxX - 15 }, hiz: 170),
                         zipla({ CGPoint(x: min(r.maxX + 150, self.W - 60), y: self.zemin) }, sure: 1.1, takla: 2, yukseklik: 100), tada()]
        default: plan += [yuru({ r.minX + 10 }, hiz: 170), kayma(), dus({ self.zemin }, kayma: -50)] + kaza()
        }
        return plan
    }

    func kayma() -> Adim {
        bekle(0.7) { _, el in
            self.yuz = "dinliyor"
            self.kolSol.eulerAngles.x = CGFloat(el * 18); self.kolSag.eulerAngles.x = CGFloat(-el * 18)
            self.iskelet.eulerAngles.z = CGFloat(-sin(el * 9) * 0.25) }
    }

    func matkap(_ sure: Double) -> Adim {
        var son = 0.0
        return bekle(sure) { p, el in
            self.kolSag.eulerAngles.x = -0.6 + rnd(-0.05, 0.05); self.kolSol.eulerAngles.x = -0.6 + rnd(-0.05, 0.05)
            self.iskelet.position = SCNVector3(rnd(-0.04, 0.04), self.MERKEZ - 0.15 + rnd(-0.04, 0.04), 0)
            self.kafaEk = SCNVector3(0.4 + rnd(-0.05, 0.05), 0, 0); self.yuz = "baglaniyor"
            if el - son > 0.07 {
                son = el
                let e = self.kolSag.convertPosition(SCNVector3(0, -1.05, 0), to: nil)
                self.kivilcim(e, adet: 20, renk: NSColor(calibratedRed: 1, green: 0.8, blue: 0.3, alpha: 1))
            }
            if p >= 1 { self.duzDur(); self.kafaEk = SCNVector3(0, 0, 0); self.yuz = "bekliyor" }
        }
    }

    func tepin(_ n: Int, ust: CGFloat) -> [Adim] {
        var plan: [Adim] = []
        for _ in 0..<n {
            plan.append(zipla({ CGPoint(x: self.kok.position.x + rnd(-20, 20), y: ust) }, sure: 0.45, takla: 0, yukseklik: 55))
            plan.append(tek { self.kivilcim(SCNVector3(self.kok.position.x, ust + 4, 0), adet: 45, renk: .lightGray) })
        }
        return plan
    }

    func oturSalla(_ sure: Double) -> Adim {
        bekle(sure) { p, el in
            self.otur(min(1, CGFloat(p) * 6))
            let s = CGFloat(sin(el * 4))
            self.bacakSol.eulerAngles.x = -1.5 + s * 0.4; self.bacakSag.eulerAngles.x = -1.5 - s * 0.4
            self.kolSol.eulerAngles.z = -0.4; self.kolSag.eulerAngles.z = 0.4
            self.kafaEk = SCNVector3(0, CGFloat(sin(el * 0.9)) * 0.5, 0)
            if p >= 1 { self.duzDur(); self.kafaEk = SCNVector3(0, 0, 0) }
        }
    }

    // MARK: uyku — 3 poz × balon/Z
    func uykuSkeci() -> [Adim] {
        let poz = Int.random(in: 0..<3)   // 0 oturarak, 1 yatarak, 2 ayakta
        let yon: CGFloat = Bool.random() ? 1 : -1
        var plan: [Adim] = []
        switch poz {
        case 0: plan.append(Adim(0.6) { p, _ in self.otur(CGFloat(p))
            self.kolSol.eulerAngles.z = -0.3 * CGFloat(p); self.kolSag.eulerAngles.z = 0.3 * CGFloat(p) })
        case 1: plan.append(Adim(0.8) { p, _ in self.yat(CGFloat(yumusat(p)), yon: yon) })
        default: break
        }
        plan.append(horla(Double.random(in: 4...8), ayakta: poz == 2, balon: Bool.random()))
        if poz == 2 { return plan + yuzustu() }
        plan += [
            Adim(0.35, basla: { _ in self.kafaEk = SCNVector3(-0.2, 0, 0); self.yuz = "dinliyor" }) { p, _ in
                self.iskelet.position.y += CGFloat(sin(p * .pi)) * 0.04 },
            bekle(0.6) { _, el in self.kafaEk = SCNVector3(-0.2, CGFloat(sin(el * 8)) * 0.5, 0) },
            Adim(0.5) { p, _ in
                let q = CGFloat(1 - yumusat(p))
                if poz == 0 { self.otur(q) } else { self.yat(q, yon: yon) }
                if p >= 1 { self.duzDur(); self.kafaEk = SCNVector3(0, 0, 0); self.yuz = "bekliyor" } },
        ]
        if Bool.random() { plan.append(bakin()) }
        return plan
    }

    func horla(_ sure: Double, ayakta: Bool, balon: Bool) -> Adim {
        var sonZ = 0.0
        var b: SCNNode?
        return Adim(sure, basla: { _ in
            sonZ = 0
            if balon {
                let g = SCNSphere(radius: 1)
                let m = SCNMaterial(); m.lightingModel = .constant
                m.diffuse.contents = NSColor(calibratedRed: 0.6, green: 0.85, blue: 1, alpha: 0.55); g.materials = [m]
                let n = SCNNode(geometry: g); self.esyaEkle(n); b = n
            }
        }) { p, el in
            self.yuz = "baglaniyor"
            self.kafaEk.x = 0.35 + CGFloat(sin(el * 1.6)) * 0.06
            if ayakta {
                self.iskelet.eulerAngles.z = CGFloat(sin(el * 1.3)) * CGFloat(0.04 + 0.2 * p)
                self.kafaEk.x = 0.3 + 0.3 * CGFloat(p)
            }
            let k = self.robot.kafa.worldPosition
            if let b {
                let r = 6 + 16 * CGFloat(0.5 + 0.5 * sin(el * 1.6))
                b.scale = SCNVector3(r, r, r); b.position = SCNVector3(k.x + 22 + r * 0.6, k.y - 4, 200)
                if p >= 1 {
                    self.kivilcim(b.position, adet: 50, renk: .white)
                    b.removeFromParentNode(); self.esyalar.removeAll { $0 === b }
                }
            } else if el - sonZ > 1.1 {
                sonZ = el
                let z = SCNText(string: "Z", extrusionDepth: 1); z.font = NSFont.systemFont(ofSize: 22, weight: .heavy)
                z.materials = [self.parlak()]
                let n = SCNNode(geometry: z)
                n.position = SCNVector3(k.x + 25, k.y + 22, 100)
                self.ucur(n, hiz: SCNVector3(rnd(10, 30), 45, 0), donus: SCNVector3(0, 0, 0.4), yercekimi: false, omur: 2.4)
            }
        }
    }

    // MARK: cama vurma — ortası 4 çeşit
    func camaOrta() -> [Adim] {
        let ilk = Int.random(in: 2...4)
        let sinir = bekle(1.2) { _, el in   // kimse yok, sinirlenir: kafa sallar
            self.yuz = "bekliyor"
            self.kafaEk = SCNVector3(0.12, CGFloat(sin(el * 9) * 0.3), 0)
            self.kolSag.eulerAngles = SCNVector3(0, 0, 0); self.kolSol.eulerAngles = SCNVector3(0, 0, 0) }
        switch Int.random(in: 0..<4) {
        case 0:   // vur, başını eğip bekle, sert vur
            return [camaVur(ilk, aralik: 0.28),
                    bekle(1.3) { _, el in
                        self.yuz = "dinliyor"
                        self.kafaEk = SCNVector3(-0.08, 0.1, 0.32 + CGFloat(sin(el * 2.5)) * 0.04)
                        self.kolSag.eulerAngles = SCNVector3(-0.9, 0, 0.7) },
                    camaVur(Int.random(in: 3...5), aralik: 0.2, sert: true), sinir]
        case 1:   // vur, el salla, yine vur
            return [camaVur(ilk, aralik: 0.3),
                    bekle(1.6) { _, el in
                        self.yuz = "dinliyor"
                        self.kolSag.eulerAngles = SCNVector3(0, 0, 2.5 + CGFloat(sin(el * 12)) * 0.4)
                        self.kafaEk = SCNVector3(0, 0, CGFloat(sin(el * 3)) * 0.15) },
                    camaVur(Int.random(in: 2...4), aralik: 0.22), sinir]
        case 2:   // vur, kimse yok, kafa atar, sersemler
            return [camaVur(ilk, aralik: 0.25),
                    bekle(0.6) { p, _ in self.kafaEk = SCNVector3(-0.4 * CGFloat(p), 0, 0); self.yuz = "bekliyor"
                        self.kolSag.eulerAngles = SCNVector3(0, 0, 0) },
                    Adim(0.15, basla: { _ in
                        let k = self.robot.kafa.worldPosition
                        self.camHalkasi(SCNVector3(k.x, k.y, 1500), sert: true)
                        self.kivilcim(k, adet: 80, renk: .white)
                        if let ses = NSSound(named: "Tink")?.copy() as? NSSound { ses.volume = 1; ses.play() }
                    }) { p, _ in self.kafaEk = SCNVector3(-0.4 + 0.6 * CGFloat(p), 0, 0) },
                    bekle(1.4) { _, el in
                        self.yuz = "baglaniyor"
                        self.kafaEk = SCNVector3(0.1, 0, CGFloat(sin(el * 5)) * 0.3)
                        self.iskelet.eulerAngles.z = CGFloat(sin(el * 4)) * 0.08 },
                    tek { self.yuz = "bekliyor"; self.kafaEk = SCNVector3(0, 0, 0); self.iskelet.eulerAngles.z = 0 }]
        default:  // elleriyle siper yapıp içeri bakar, hızlı hızlı vurur
            return [bekle(1.5) { _, el in
                        self.yuz = "dinliyor"
                        self.kolSol.eulerAngles = SCNVector3(-0.6, 0, -2.3); self.kolSag.eulerAngles = SCNVector3(-0.6, 0, 2.3)
                        self.kafaEk = SCNVector3(-0.05, CGFloat(sin(el * 2.5)) * 0.4, 0) },
                    tek { self.kolSol.eulerAngles = SCNVector3(0, 0, 0) },
                    camaVur(Int.random(in: 4...6), aralik: 0.15), sinir]
        }
    }
}
