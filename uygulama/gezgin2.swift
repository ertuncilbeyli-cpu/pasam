// Gezgin'in ikinci skeç paketi: fareden ip, kenardan geçiş, raf parkuru (her biri çok dallı).
import AppKit
import SceneKit

extension Gezgin {
    // MARK: yardımcılar
    func fareYerel() -> CGPoint {
        let f = NSEvent.mouseLocation
        return CGPoint(x: f.x - cerceve.minX, y: f.y - cerceve.minY)
    }

    /// ip skeci için fare ekranın üst yarısında ve kenarlardan uzak olmalı
    func fareUygun() -> Bool {
        let f = fareYerel()
        return f.y > H * 0.55 && f.y < H - 40 && f.x > 160 && f.x < W - 160
    }

    func ipCiz(_ a: CGPoint, _ b: CGPoint) {
        if ip.parent == nil {
            let g = SCNCylinder(radius: 1.6, height: 10)
            g.materials = [duz(NSColor(calibratedRed: 0.85, green: 0.75, blue: 0.55, alpha: 1))]
            ip.geometry = g
            sahne.rootNode.addChildNode(ip)
        }
        let dx = b.x - a.x, dy = b.y - a.y
        (ip.geometry as? SCNCylinder)?.height = max(sqrt(dx * dx + dy * dy), 0.5)
        ip.position = SCNVector3((a.x + b.x) / 2, (a.y + b.y) / 2, 40)
        ip.eulerAngles = SCNVector3(0, 0, atan2(dy, dx) - .pi / 2)
    }

    /// P noktasından (fare) sarkan ipin ucunda, eller yukarıda asılı durur. aci: dikeyden sapma (sağa +)
    func asil(_ P: CGPoint, aci: CGFloat, uzunluk: CGFloat) {
        let E = CGPoint(x: P.x + sin(aci) * uzunluk, y: P.y - cos(aci) * uzunluk)
        ipCiz(P, E)
        let el = 3.5 * S   // ayaktan ellere
        kok.eulerAngles = SCNVector3(0, 0, aci)
        kok.position = SCNVector3(E.x + sin(aci) * el, E.y - cos(aci) * el, 0)
        kolSol.eulerAngles = SCNVector3(0, 0, -2.95); kolSag.eulerAngles = SCNVector3(0, 0, 2.95)
    }

    func esyaEkle(_ n: SCNNode) { sahne.rootNode.addChildNode(n); esyalar.append(n) }

    func raf(_ x: CGFloat, _ y: CGFloat) -> SCNNode {
        let g = SCNBox(width: 130, height: 12, length: 40, chamferRadius: 3)
        g.materials = [duz(NSColor(calibratedRed: 0.55, green: 0.38, blue: 0.22, alpha: 1))]
        let n = SCNNode(geometry: g)
        n.position = SCNVector3(x, y - 6, -30)   // üst yüzeyi y'de
        n.scale = SCNVector3(0.01, 1, 1)
        esyaEkle(n)
        return n
    }

    func belir(_ n: @escaping () -> SCNNode?, sure: Double = 0.35) -> Adim {
        Adim(sure) { p, _ in
            let q = CGFloat(yumusat(p))
            n()?.scale = SCNVector3(max(0.01, q), 1, 1)
        }
    }

    // MARK: 1) fareden ip — sarılma / fareye tırmanıp yumruk / bungee; sonu rastgele
    func ipSkeci() -> [Adim] {
        var P = CGPoint.zero, L0: CGFloat = 200, L: CGFloat = 200, aci: CGFloat = 0, acisalHiz: CGFloat = 0, sonEl = 0.0
        let dal = Int.random(in: 0..<3)
        let sallanma = Double.random(in: 2.8...4.6)
        var plan: [Adim] = [
            Adim(0, basla: { _ in
                P = self.fareYerel()
                L0 = min(max(P.y - (self.zemin + 3.5 * self.S + 110), 90), 420)
                L = L0
            }),
            yuru({ P.x }),
            bekle(0.8) { p, _ in
                self.kafaEk = SCNVector3(-0.5, 0, 0)
                self.ipCiz(P, CGPoint(x: P.x, y: P.y - L0 * CGFloat(yumusat(p)))) },
            bekle(0.5) { p, _ in self.iskelet.position.y = self.MERKEZ - 0.35 * CGFloat(sin(p * .pi)) },
            zipla({ CGPoint(x: P.x, y: P.y - L0 - 3.5 * self.S) }, sure: 0.55, takla: 0, yukseklik: 40),
            Adim(0, basla: { _ in self.kafaEk = SCNVector3(0, 0, 0); self.asil(P, aci: 0, uzunluk: L0) }),
            bekle(sallanma) { p, el in
                // sarılma dalında genlik büyür; diğerlerinde sallanıp yatışır
                let genlik = dal == 0 ? CGFloat(0.12 + 2.75 * p * p) : CGFloat(0.1 + 1.1 * sin(p * .pi))
                let w = 2.4 + 0.6 * p
                aci = genlik * CGFloat(sin(el * w))
                acisalHiz = genlik * CGFloat(w * cos(el * w))
                self.asil(P, aci: aci, uzunluk: L)
                let s = CGFloat(sin(el * 5))
                self.bacakSol.eulerAngles.x = s * 0.7; self.bacakSag.eulerAngles.x = s * 0.7
                self.yuz = p > 0.6 && dal == 0 ? "dinliyor" : "bekliyor"
            },
        ]
        let kopar = Adim(0, basla: { _ in
            self.kivilcim(SCNVector3(P.x, P.y - L, 0), adet: 60, renk: .white)
            self.ip.removeFromParentNode(); self.kafaEk = SCNVector3(0, 0, 0)
            self.kok.eulerAngles = SCNVector3(0, 0, 0)
        })
        let dikle = Adim(0.5) { p, _ in
            let q = CGFloat(yumusat(p))
            let hedef: CGFloat = aci > .pi ? 2 * .pi : (aci < -.pi ? -2 * .pi : 0)
            self.asil(P, aci: aci + (hedef - aci) * q, uzunluk: L)
            if p >= 1 { aci = 0 } }
        switch dal {
        case 0:   // hızını alamaz, farenin etrafında döner, ip sarılır
            let donus = Double.random(in: 2.0...3.6)
            plan += [
                Adim(donus, basla: { _ in sonEl = 0; if abs(acisalHiz) < 3 { acisalHiz = acisalHiz < 0 ? -3 : 3 } }) { p, el in
                    let dt = CGFloat(el - sonEl); sonEl = el
                    let yon: CGFloat = acisalHiz >= 0 ? 1 : -1
                    aci += yon * CGFloat(5 + 6 * p) * dt
                    L = L0 + (0.9 * self.S - L0) * CGFloat(yumusat(p))
                    self.asil(P, aci: aci, uzunluk: L)
                    self.bacakSol.eulerAngles.x = -0.3; self.bacakSag.eulerAngles.x = 0.3
                    self.yuz = "dinliyor"
                    if p >= 1 { aci = aci.truncatingRemainder(dividingBy: 2 * .pi) } },
                dikle,
                bekle(Double.random(in: 1.4...2.6)) { _, el in
                    self.yuz = "bekliyor"
                    self.asil(P, aci: CGFloat(sin(el * 7)) * 0.12, uzunluk: L)
                    self.bacakSol.eulerAngles.x = CGFloat(sin(el * 16)) * 0.9; self.bacakSag.eulerAngles.x = CGFloat(-sin(el * 16)) * 0.9
                    self.kafaEk = SCNVector3(0.1, CGFloat(sin(el * 11)) * 0.35, 0) },
            ]
            if Double.random(in: 0...1) < 0.35 {
                plan += [
                    Adim(0, basla: { _ in self.ip.removeFromParentNode(); self.kafaEk = SCNVector3(0, 0, 0)
                        self.kok.eulerAngles = SCNVector3(0, 0, 0) }),
                    zipla({ CGPoint(x: min(max(P.x + (Bool.random() ? 140 : -140), 80), self.W - 80), y: self.zemin) },
                          sure: 1.1, takla: Int.random(in: 1...3), yukseklik: 60),
                    tada(),
                ]
            } else { plan += [kopar, dus({ self.zemin })] + kaza() }
        case 1:   // ipe tırmanıp fareye yumruk atar, fare silkeler, düşer
            var son = 0.0
            plan += [
                dikle,
                Adim(2.2) { p, el in
                    L = L0 + (0.9 * self.S - L0) * CGFloat(p)
                    self.asil(P, aci: CGFloat(sin(el * 3)) * 0.05, uzunluk: L)
                    let s = CGFloat(sin(el * 9))
                    self.kolSol.eulerAngles.z = -2.95 + s * 0.25; self.kolSag.eulerAngles.z = 2.95 + s * 0.25
                    self.bacakSol.eulerAngles.x = -0.6 - s * 0.5; self.bacakSag.eulerAngles.x = -0.6 + s * 0.5 },
                bekle(1.4) { _, el in   // tek eliyle fareyi yumruklar
                    self.asil(P, aci: 0, uzunluk: L)
                    self.kolSag.eulerAngles.z = 2.95 - CGFloat(max(0, sin(el * 13))) * 0.9
                    self.kafaEk = SCNVector3(-0.4, 0, 0); self.yuz = "bekliyor"
                    if el - son > 0.48 { son = el
                        self.kivilcim(SCNVector3(P.x, P.y, 0), adet: 50, renk: .white)
                        if let ses = NSSound(named: "Tink")?.copy() as? NSSound { ses.volume = 0.5; ses.play() } } },
                bekle(0.6) { _, el in   // fare silkeler
                    self.yuz = "dinliyor"
                    self.asil(P, aci: CGFloat(sin(el * 40)) * 0.35, uzunluk: L) },
                kopar, dus({ self.zemin }),
            ] + kaza()
        default:  // bungee: ip lastik gibi esner, yere değmeden geri seker
            var Lmax: CGFloat = 0
            plan += [
                dikle,
                Adim(3.2, basla: { _ in Lmax = max(L0 + 20, P.y - self.zemin - 3.5 * self.S - 15) }) { p, el in
                    let e = (1 - cos(el * 3.6)) / 2 * exp(-el * 0.45)
                    L = L0 + (Lmax - L0) * CGFloat(e)
                    self.asil(P, aci: 0, uzunluk: L)
                    self.yuz = e > 0.7 ? "dinliyor" : "bekliyor"
                    self.bacakSol.eulerAngles.x = CGFloat(e) * -0.8; self.bacakSag.eulerAngles.x = CGFloat(e) * 0.5 },
                kopar, dus({ self.zemin }),
            ] + (Bool.random() ? sendele() : kaza())
        }
        return plan
    }

    // MARK: 2) bir kenardan çıkıp karşıdan girer — koşu/takla/geri geri; bazen yukarıdan düşer
    func kenarSkeci() -> [Adim] {
        let sola = kok.position.x < W / 2
        let cik: CGFloat = sola ? -90 : W + 90
        let gir: CGFloat = sola ? W + 90 : -90
        let tur = Int.random(in: 1...3)
        let stil = Int.random(in: 0..<4)
        func git(_ hedef: @escaping () -> CGFloat, hizli: CGFloat) -> Adim {
            switch stil {
            case 1: return cember(hedef, sinirsiz: true)
            case 2: return geriGeri(hedef, sinirsiz: true)
            case 3: return yuru(hedef, hiz: 120 * hizli, frekans: 7, sinirsiz: true)
            default: return yuru(hedef, hiz: 260 * hizli, frekans: 14, sinirsiz: true)
            }
        }
        var plan: [Adim] = []
        for i in 0..<tur {
            let hizli = 1 + CGFloat(i) * 0.4
            plan.append(git({ cik }, hizli: hizli))
            if i == tur - 1 && Bool.random() {
                // son turda yukarıdan düşer
                plan += [bekle(0.5), tek { self.duzDur(); self.kok.position = SCNVector3(rnd(0.25, 0.75) * self.W, self.H + 60, 0) },
                         dus({ self.zemin })]
                plan += Bool.random() ? kaza() : [
                    bekle(1.0) { p, _ in   // süper kahraman inişi
                        let q = CGFloat(min(1, (1 - p) * 3))
                        self.otur(0.45 * q); self.kolSag.eulerAngles.z = 0.3 * q; self.kolSol.eulerAngles.z = -1.4 * q
                        if p >= 1 { self.duzDur() } }, tada()]
                return plan
            }
            plan += [Adim(0.35, basla: { _ in self.kok.position.x = gir }),
                     git({ sola ? self.W * rnd(0.5, 0.7) : self.W * rnd(0.3, 0.5) }, hizli: hizli)]
        }
        plan += [
            bekle(1.6) { p, el in
                self.kafaEk = SCNVector3(0, CGFloat(sin(el * 4)) * 0.8, CGFloat(sin(el * 2)) * 0.15)
                self.iskelet.eulerAngles.z = CGFloat(sin(el * 3) * 0.08 * (1 - p)) },
            tek { self.kafaEk = SCNVector3(0, 0, 0); self.duzDur() },
        ]
        return plan
    }

    // MARK: 3) raf parkuru — raf sayısı, bekleme, kaçırma ve son rastgele
    func parkurSkeci() -> [Adim] {
        let n = Int.random(in: 3...5)
        let adim: CGFloat = rnd(120, 160), yukari: CGFloat = rnd(95, 125)
        let bekleI = Int.random(in: 1..<n)
        let kacirI = Int.random(in: 1..<n)
        let son = Int.random(in: 0..<5)   // 0 balıklama, 1 göbekleme, 2 trambolin, 3 raf kırılır, 4 raflar kaybolur
        var yon: CGFloat = 1, x0: CGFloat = 0
        var raflar = [SCNNode?](repeating: nil, count: n)
        func rx(_ i: Int) -> CGFloat { x0 + yon * adim * CGFloat(i + 1) }
        func ry(_ i: Int) -> CGFloat { zemin + yukari * CGFloat(i + 1) }
        func rafAc(_ i: Int) -> [Adim] { [Adim(0, basla: { _ in raflar[i] = self.raf(rx(i), ry(i)) }), belir({ raflar[i] })] }
        let temizle = Adim(0.5) { p, _ in
            for e in self.esyalar { e.opacity = 1 - CGFloat(p) }
            if p >= 1 { for e in self.esyalar { e.removeFromParentNode() }; self.esyalar = [] } }

        var plan: [Adim] = [
            Adim(0, basla: { _ in
                yon = self.kok.position.x < self.W / 2 ? 1 : -1
                x0 = min(max(self.kok.position.x, 120), self.W - 120)
                let uc = x0 + yon * (adim * CGFloat(n) + 300)
                if uc > self.W - 60 || uc < 60 { x0 = yon > 0 ? 120 : self.W - 120 }
            }),
            yuru({ x0 }),
        ] + rafAc(0) + [
            bekle(0.4) { _, _ in self.kafaEk = SCNVector3(-0.25, yon * 0.4, 0) },
            zipla({ CGPoint(x: rx(0), y: ry(0)) }, sure: 0.7, takla: 0, yukseklik: 70),
        ]
        for i in 1..<n {
            if i == bekleI {
                plan.append(bekle(Double.random(in: 1.2...2.4)) { _, el in
                    self.kafaEk = SCNVector3(-0.1, CGFloat(sin(el * 3)) * 0.6, 0)
                    self.bacakSag.eulerAngles.x = CGFloat(max(0, sin(el * 12))) * -0.5 })
                plan.append(tek { self.kafaEk = SCNVector3(0, 0, 0); self.duzDur() })
            }
            plan += rafAc(i)
            if i == kacirI {
                plan += [
                    zipla({ CGPoint(x: rx(i) - yon * 55, y: ry(i) - 3.5 * self.S) }, sure: 0.6, takla: 0, yukseklik: 60),
                    bekle(Double.random(in: 1.0...2.0)) { _, el in
                        self.yuz = "dinliyor"
                        self.kolSol.eulerAngles = SCNVector3(0, 0, -2.95); self.kolSag.eulerAngles = SCNVector3(0, 0, 2.95)
                        self.bacakSol.eulerAngles.x = CGFloat(sin(el * 14)) * 0.9; self.bacakSag.eulerAngles.x = CGFloat(-sin(el * 14)) * 0.9
                        self.iskelet.eulerAngles.z = CGFloat(sin(el * 5)) * 0.08 },
                ]
                if Double.random(in: 0...1) < 0.25 {   // eli kayar, aşağı düşer; parkur biter
                    return plan + [dus({ self.zemin })] + kaza() + [temizle]
                }
                plan += [
                    Adim(1.0, basla: { _ in self.yuz = "bekliyor" }) { p, el in
                        let q = CGFloat(yumusat(p))
                        self.kok.position = SCNVector3(rx(i) - yon * 55 * (1 - q), ry(i) - 3.5 * self.S * (1 - q), 0)
                        let s = CGFloat(sin(el * 10))
                        self.kolSol.eulerAngles.z = -2.95 * (1 - q) + s * 0.3; self.kolSag.eulerAngles.z = 2.95 * (1 - q) - s * 0.3
                        self.bacakSol.eulerAngles.x = -1.2 * CGFloat(sin(p * .pi)); self.bacakSag.eulerAngles.x = -0.6 * CGFloat(sin(p * .pi))
                        if p >= 1 { self.duzDur() } },
                    silkin(0.4),
                ]
            } else {
                plan.append(zipla({ CGPoint(x: rx(i), y: ry(i)) }, sure: Double.random(in: 0.6...0.85),
                                  takla: Double.random(in: 0...1) < 0.25 ? 1 : 0, yukseklik: 70))
            }
        }
        let tepe = n - 1
        switch son {
        case 0, 1:   // havuz: balıklama ya da göbekleme
            let gobek = son == 1
            var havuz: SCNNode?, su: SCNNode?
            plan += [
                Adim(0.6, basla: { _ in
                    let h = SCNNode(); h.position = SCNVector3(rx(tepe) + yon * 230, self.zemin, 60)
                    let kenar = SCNBox(width: 240, height: 60, length: 60, chamferRadius: 6)
                    kenar.materials = [self.duz(NSColor(white: 0.85, alpha: 1))]
                    let kn = SCNNode(geometry: kenar); kn.position = SCNVector3(0, 30, -40); h.addChildNode(kn)
                    let sg = SCNBox(width: 224, height: 48, length: 4, chamferRadius: 4)
                    let sm = SCNMaterial(); sm.lightingModel = .constant
                    sm.diffuse.contents = NSColor(calibratedRed: 0.15, green: 0.55, blue: 0.95, alpha: 0.78); sg.materials = [sm]
                    let sn = SCNNode(geometry: sg); sn.position = SCNVector3(0, 26, 0); h.addChildNode(sn)
                    h.scale = SCNVector3(0.01, 0.01, 1)
                    self.esyaEkle(h); havuz = h; su = sn
                }) { p, _ in
                    let q = CGFloat(yumusat(p)); havuz?.scale = SCNVector3(q, q, 1)
                    self.kafaEk = SCNVector3(0.45, 0, 0) },
                bekle(0.7) { p, _ in
                    self.kafaEk = SCNVector3(0, 0, 0)
                    self.kolSol.eulerAngles.z = -2.9 * CGFloat(p); self.kolSag.eulerAngles.z = 2.9 * CGFloat(p)
                    self.iskelet.position.y = self.MERKEZ - 0.3 * CGFloat(sin(p * .pi)) },
                Adim(1.0) { p, _ in
                    let q = CGFloat(p)
                    let a = rx(tepe), b = ry(tepe), hx = havuz?.position.x ?? a, hy = self.zemin + 20
                    self.kok.position = SCNVector3(a + (hx - a) * q, b + (hy - b) * q + 160 * 4 * q * (1 - q), 0)
                    self.iskelet.eulerAngles.z = -yon * (gobek ? .pi / 2 : .pi) * CGFloat(yumusat(p))
                    self.kolSol.eulerAngles.z = gobek ? -1.6 : -2.9; self.kolSag.eulerAngles.z = gobek ? 1.6 : 2.9
                    self.bacakSol.eulerAngles.x = 0; self.bacakSag.eulerAngles.x = 0 },
                Adim(0, basla: { _ in
                    let sx = havuz?.position.x ?? 0
                    self.kivilcim(SCNVector3(sx, self.zemin + 50, 0), adet: gobek ? 520 : 320,
                                  renk: NSColor(calibratedRed: 0.4, green: 0.75, blue: 1, alpha: 1))
                }),
            ]
            if gobek {   // karnının üstüne şak diye çakılır, acıyla titrer
                plan.append(bekle(0.9) { _, el in
                    self.yuz = "baglaniyor"
                    self.kolSol.eulerAngles.z = -1.6 + CGFloat(sin(el * 30)) * 0.2; self.kolSag.eulerAngles.z = 1.6 - CGFloat(sin(el * 30)) * 0.2
                    su?.position.y = 26 + CGFloat(sin(el * 14)) * 4 })
            }
            plan += [
                Adim(0.5) { p, _ in
                    self.kok.position.y = self.zemin + 20 - 60 * CGFloat(p)
                    self.kok.opacity = 1 - CGFloat(p) },
                bekle(0.9),
                Adim(0.5, basla: { _ in self.duzDur(); self.kok.position.y = self.zemin - 2.6 * self.S; self.yuz = "dinliyor" }) { p, _ in
                    self.kok.opacity = CGFloat(p)
                    self.kok.position.y = self.zemin - 2.6 * self.S + 14 * CGFloat(sin(p * .pi)) },
                bekle(1.0) { _, el in self.kafaEk = SCNVector3(0, CGFloat(sin(el * 5)) * 0.5, 0)
                    su?.position.y = 26 + CGFloat(sin(el * 9)) * 2 },
                zipla({ CGPoint(x: (havuz?.position.x ?? 0) + yon * 170, y: self.zemin) }, sure: 0.8, takla: 1, yukseklik: 120),
                Adim(0, basla: { _ in self.yuz = "bekliyor"; self.kafaEk = SCNVector3(0, 0, 0)
                    self.kivilcim(self.govde.worldPosition, adet: 120, renk: NSColor(calibratedRed: 0.5, green: 0.8, blue: 1, alpha: 1)) }),
                silkin(0.8),
            ]
        case 2:   // trambolin: sekip ekrandan uçar, yukarıdan geri düşer
            var tr: SCNNode?
            var hx: CGFloat = 0
            plan += [
                Adim(0.5, basla: { _ in
                    hx = min(max(rx(tepe) + yon * 200, 90), self.W - 90)
                    let t = SCNNode(); t.position = SCNVector3(hx, self.zemin, 50)
                    let g = SCNBox(width: 150, height: 10, length: 50, chamferRadius: 4)
                    g.materials = [self.duz(NSColor(calibratedRed: 0.1, green: 0.1, blue: 0.12, alpha: 1))]
                    let gn = SCNNode(geometry: g); gn.position = SCNVector3(0, 38, 0); t.addChildNode(gn)
                    for x in [-65, 65] as [CGFloat] {
                        let a = SCNBox(width: 8, height: 38, length: 8, chamferRadius: 2)
                        a.materials = [self.duz(NSColor(calibratedRed: 0.2, green: 0.7, blue: 0.3, alpha: 1))]
                        let an = SCNNode(geometry: a); an.position = SCNVector3(x, 19, 0); t.addChildNode(an)
                    }
                    t.scale = SCNVector3(0.01, 0.01, 1)
                    self.esyaEkle(t); tr = t
                }) { p, _ in let q = CGFloat(yumusat(p)); tr?.scale = SCNVector3(q, q, 1); self.kafaEk = SCNVector3(0.45, 0, 0) },
                tek { self.kafaEk = SCNVector3(0, 0, 0) },
                zipla({ CGPoint(x: hx, y: self.zemin + 43) }, sure: 0.9, takla: 0, yukseklik: 80),
                Adim(1.1, basla: { _ in self.yuz = "dinliyor" }) { p, _ in
                    let q = CGFloat(1 - pow(1 - p, 2))
                    self.kok.position.y = self.zemin + 43 + (self.H + 200 - self.zemin) * q
                    self.iskelet.eulerAngles.z = -yon * 4 * .pi * CGFloat(p)
                    self.kolSol.eulerAngles.z = -2.6; self.kolSag.eulerAngles.z = 2.6 },
                bekle(0.9),
                tek { self.duzDur(); self.kok.position = SCNVector3(min(max(hx + rnd(-260, 260), 80), self.W - 80), self.H + 80, 0) },
                dus({ self.zemin }),
            ] + kaza()
        case 3:   // en üst raf kırılır
            plan += [
                bekle(0.9) { _, el in
                    self.yuz = "dinliyor"
                    raflar[tepe]?.eulerAngles.z = CGFloat(sin(el * 30)) * 0.04
                    self.kafaEk = SCNVector3(0.4, 0, 0) },
                tek {
                    if let r = raflar[tepe] {
                        self.ucur(r, hiz: SCNVector3(yon * 60, 100, 0), donus: SCNVector3(0, 0, yon * 4), omur: 3)
                        self.esyalar.removeAll { $0 === r }
                    }
                    self.kivilcim(SCNVector3(rx(tepe), ry(tepe), 0), adet: 120, renk: NSColor(calibratedRed: 0.6, green: 0.4, blue: 0.2, alpha: 1))
                    self.kafaEk = SCNVector3(0, 0, 0)
                },
                dus({ self.zemin }),
            ] + kaza()
        default:  // ta-da yapar, raflar altından kaybolur, aşağı bakar, el sallar, düşer
            plan += [
                tada(),
                Adim(0.3) { p, _ in for e in self.esyalar { e.opacity = 1 - CGFloat(p) } },
                bekle(1.0) { p, _ in self.kafaEk = SCNVector3(0.55 * CGFloat(min(1, p * 3)), 0, 0); self.yuz = "dinliyor" },
                bekle(0.9) { _, el in self.kafaEk = SCNVector3(0, 0, 0)
                    self.kolSag.eulerAngles.z = 2.5 + CGFloat(sin(el * 12)) * 0.4 },
                dus({ self.zemin }),
            ] + kaza()
        }
        plan.append(temizle)
        return plan
    }
}
