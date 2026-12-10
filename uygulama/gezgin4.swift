// Gezgin'in sakin halleri: çay molası (sehpa kurar, çay demler, içer) ve skeçsiz boş takılma.
import AppKit
import SceneKit

extension Gezgin {
    func buhar(_ p: SCNVector3, boy: CGFloat = 4) {
        let g = SCNSphere(radius: boy)
        let m = SCNMaterial(); m.lightingModel = .constant; m.diffuse.contents = NSColor(white: 1, alpha: 0.35); g.materials = [m]
        let n = SCNNode(geometry: g); n.position = p
        ucur(n, hiz: SCNVector3(rnd(-8, 8), rnd(25, 45), 0), donus: SCNVector3(0, 0, 0), yercekimi: false, omur: 1.6)
        n.runAction(.scale(to: 2.5, duration: 1.6))
    }

    func cizgi(_ n: SCNNode, _ a: SCNVector3, _ b: SCNVector3) {
        let dx = b.x - a.x, dy = b.y - a.y
        (n.geometry as? SCNCylinder)?.height = max(sqrt(dx * dx + dy * dy), 0.5)
        n.position = SCNVector3((a.x + b.x) / 2, (a.y + b.y) / 2, (a.z + b.z) / 2)
        n.eulerAngles = SCNVector3(0, 0, atan2(dy, dx) - .pi / 2)
    }

    func dugum(_ g: SCNGeometry, _ m: SCNMaterial, _ p: SCNVector3, _ ust: SCNNode) -> SCNNode {
        g.materials = [m]
        let n = SCNNode(geometry: g); n.position = p; ust.addChildNode(n); return n
    }

    // MARK: çay molası
    func cayMolasi() -> [Adim] {
        var x: CGFloat = 0, sx: CGFloat = 0
        var sehpa: SCNNode?, demlik: SCNNode?, ustDemlik: SCNNode?, bardak: SCNNode?, cay: SCNNode?, akis: SCNNode?
        var elde = false, seviye: CGFloat = 0, son = 0.0
        let ust: CGFloat = 30                       // sehpa yüksekliği
        let yudum = Int.random(in: 3...5)
        let sicak = Double.random(in: 0...1) < 0.4  // ilk yudumda dili yanar
        let ikinci = Bool.random()                  // ikinci bardak

        let metalM = metal
        let porselen = duz(NSColor(calibratedRed: 0.85, green: 0.15, blue: 0.12, alpha: 1))
        let ahsap = duz(NSColor(calibratedRed: 0.5, green: 0.32, blue: 0.18, alpha: 1))
        let cam = SCNMaterial(); cam.lightingModel = .blinn
        cam.diffuse.contents = NSColor(white: 1, alpha: 0.28); cam.specular.contents = NSColor.white; cam.transparencyMode = .dualLayer
        let cayM = SCNMaterial(); cayM.lightingModel = .constant
        cayM.diffuse.contents = NSColor(calibratedRed: 0.72, green: 0.16, blue: 0.04, alpha: 0.95)

        func bardakTakip() {
            guard elde, let b = bardak else { return }
            let h = kolSag.convertPosition(SCNVector3(0, -1.15, 0), to: nil)
            b.position = SCNVector3(h.x, h.y - 7, h.z + 30)
        }
        func bardakYeri() -> SCNVector3 { SCNVector3(sx - 26, zemin + ust, 70) }
        func dolumSeviyesi(_ q: CGFloat) { seviye = q; cay?.scale = SCNVector3(1, max(0.01, q), 1) }
        // kol pozları: masaya uzanmak / bardağı tutmak / ağza götürmek
        func kol(_ a: SCNVector3, _ b: SCNVector3, _ q: CGFloat) {
            kolSag.eulerAngles = SCNVector3(a.x + (b.x - a.x) * q, a.y + (b.y - a.y) * q, a.z + (b.z - a.z) * q)
        }
        let dinlen = SCNVector3(0, 0, 0.15), uzan = SCNVector3(0, 0, 1.3), tut = SCNVector3(-1.25, 0, 0.5), agiz = SCNVector3(-2.3, 0, 0.2)

        func doldur() -> [Adim] {
            [Adim(0.6, basla: { _ in son = 0 }) { p, _ in kol(dinlen, uzan, CGFloat(yumusat(p)))
                self.kafaEk = SCNVector3(0.2, 0.5 * CGFloat(p), 0) },
             Adim(2.4) { p, el in
                let egim: CGFloat = p < 0.15 ? CGFloat(p / 0.15) : (p > 0.85 ? CGFloat((1 - p) / 0.15) : 1)
                ustDemlik?.eulerAngles.z = 1.1 * egim
                if p > 0.2 && p < 0.85, let u = ustDemlik, let a = akis {
                    let uc = u.convertPosition(SCNVector3(-15, 12, 0), to: nil)
                    let b = bardakYeri()
                    a.isHidden = false
                    self.cizgi(a, SCNVector3(uc.x, uc.y, 75), SCNVector3(b.x, b.y + 22, 75))
                    dolumSeviyesi(min(0.92, CGFloat((p - 0.2) / 0.6) * 0.92))
                } else { akis?.isHidden = true }
                if el - son > 0.4 { son = el; self.buhar(SCNVector3(sx + 18, self.zemin + ust + 52, 90), boy: 3) } },
             Adim(0.5) { p, _ in kol(uzan, dinlen, CGFloat(yumusat(p))); self.kafaEk = SCNVector3(0, 0, 0) }]
        }
        func al() -> Adim {
            Adim(0.8) { p, _ in
                let q = CGFloat(yumusat(p))
                if p < 0.5 { kol(dinlen, SCNVector3(0, 0, 1.15), CGFloat(yumusat(p * 2))) }
                else { elde = true; kol(SCNVector3(0, 0, 1.15), tut, CGFloat(yumusat((p - 0.5) * 2))) }
                _ = q; bardakTakip() }
        }
        func koy() -> Adim {
            Adim(0.8) { p, _ in
                if p < 0.5 { kol(tut, SCNVector3(0, 0, 1.15), CGFloat(yumusat(p * 2))); bardakTakip() }
                else { if elde { elde = false; bardak?.position = bardakYeri() }
                       kol(SCNVector3(0, 0, 1.15), dinlen, CGFloat(yumusat((p - 0.5) * 2))) } }
        }
        func yudumla(_ i: Int, toplam: Int, yansin: Bool) -> [Adim] {
            var plan: [Adim] = [
                Adim(0.6) { p, _ in kol(tut, agiz, CGFloat(yumusat(p))); self.kafaEk = SCNVector3(-0.15 * CGFloat(p), 0, 0); bardakTakip() },
                bekle(Double.random(in: 0.8...1.3)) { p, _ in
                    bardakTakip()
                    self.kafaEk = SCNVector3(-0.15 - 0.1 * CGFloat(sin(p * .pi)), 0, 0)
                    dolumSeviyesi(max(0.06, seviye - 0.0035)) },
            ]
            if yansin {
                plan.append(bekle(1.6) { _, el in   // dili yandı: zıplar, eliyle ağzını yelpazeler
                    bardakTakip()
                    self.yuz = "dinliyor"
                    kol(agiz, tut, 1)
                    self.iskelet.position.y = self.MERKEZ - 1.05 + abs(CGFloat(sin(el * 10))) * 0.25
                    self.kolSol.eulerAngles = SCNVector3(-2.1 + CGFloat(sin(el * 25)) * 0.35, 0, -0.2)
                    self.kafaEk = SCNVector3(0, CGFloat(sin(el * 12)) * 0.4, 0)
                    if el - son > 0.3 || el < son { son = el; self.buhar(self.robot.kafa.worldPosition, boy: 3) } })
                plan.append(tek { self.otur(1); self.kolSol.eulerAngles = SCNVector3(0, 0, -0.3); self.yuz = "bekliyor"; son = 0 })
            } else {
                plan.append(Adim(0.6) { p, _ in kol(agiz, tut, CGFloat(yumusat(p))); self.kafaEk = SCNVector3(-0.15 * CGFloat(1 - p), 0, 0); bardakTakip() })
            }
            // keyif: bardak elde, gözler kapalı, hafif sallanır; bardaktan buhar tüter
            let tur = Int.random(in: 0..<3)
            plan.append(bekle(Double.random(in: 2.5...5.5)) { _, el in
                bardakTakip()
                switch tur {
                case 0: self.kafaEk = SCNVector3(0.1, 0, CGFloat(sin(el * 0.8)) * 0.12); self.yuz = "bekliyor"
                case 1: self.kafaEk = SCNVector3(-0.05, CGFloat(sin(el * 0.5)) * 0.7, 0)   // etrafı seyreder
                default: self.kafaEk = SCNVector3(0.05, 0.6, 0)                                // bardağa bakar
                }
                self.iskelet.eulerAngles.z = CGFloat(sin(el * 0.9)) * 0.03
                if el - son > 0.7 || el < son, let b = bardak, seviye > 0.15 {
                    son = el; self.buhar(SCNVector3(b.position.x, b.position.y + 30, b.position.z + 5), boy: 2.5) } })
            return plan
        }

        var plan: [Adim] = [
            tek {
                x = min(max(self.kok.position.x, 90), self.W - 190)
                sx = x + 78
            },
            yuru({ x }, hiz: 110),
            // sehpa, çaydanlık ve ince belli bardak belirir
            Adim(0.7, basla: { _ in
                let s = SCNNode(); s.position = SCNVector3(sx, self.zemin, 40)
                _ = self.dugum(SCNBox(width: 100, height: 6, length: 46, chamferRadius: 2), ahsap, SCNVector3(0, ust - 3, 0), s)
                for (lx, lz) in [(-42, -17), (42, -17), (-42, 17), (42, 17)] as [(CGFloat, CGFloat)] {
                    _ = self.dugum(SCNBox(width: 5, height: ust - 6, length: 5, chamferRadius: 1), ahsap, SCNVector3(lx, (ust - 6) / 2, lz), s)
                }
                self.esyaEkle(s); sehpa = s

                let d = SCNNode(); d.position = SCNVector3(sx + 18, self.zemin + ust, 60)
                _ = self.dugum(SCNCylinder(radius: 15, height: 22), metalM, SCNVector3(0, 11, 0), d)        // altta su ısıtan
                _ = self.dugum(SCNCylinder(radius: 6, height: 3), metalM, SCNVector3(0, 23.5, 0), d)
                let u = SCNNode(); u.position = SCNVector3(0, 25, 0); d.addChildNode(u)                      // üstte demlik
                _ = self.dugum(SCNCylinder(radius: 10, height: 14), porselen, SCNVector3(0, 7, 0), u)
                _ = self.dugum(SCNSphere(radius: 3), porselen, SCNVector3(0, 15, 0), u)
                let ag = self.dugum(SCNCylinder(radius: 1.8, height: 11), porselen, SCNVector3(-12, 9, 0), u)  // emzik
                ag.eulerAngles.z = 0.9
                self.esyaEkle(d); demlik = d; ustDemlik = u

                let b = SCNNode(); b.position = bardakYeri()
                _ = self.dugum(SCNCylinder(radius: 11, height: 2), porselen, SCNVector3(0, 1, 0), b)          // tabak
                let ic = SCNNode(); ic.position = SCNVector3(0, 3, 0); b.addChildNode(ic)
                let c = self.dugum(SCNCylinder(radius: 4.6, height: 20), cayM, SCNVector3(0, 0, 0), ic)
                c.pivot = SCNMatrix4MakeTranslation(0, -10, 0); c.scale = SCNVector3(1, 0.01, 1); cay = c
                _ = self.dugum(SCNCone(topRadius: 4, bottomRadius: 6.5, height: 9), cam, SCNVector3(0, 7.5, 1), b)  // ince bel
                _ = self.dugum(SCNCone(topRadius: 8, bottomRadius: 4, height: 13), cam, SCNVector3(0, 18.5, 1), b)
                self.esyaEkle(b); bardak = b

                let a = SCNNode(geometry: SCNCylinder(radius: 1.4, height: 10)); a.geometry?.materials = [cayM]
                a.isHidden = true; self.esyaEkle(a); akis = a

                for n in [s, d, b] { n.scale = SCNVector3(0.01, 0.01, 0.01) }
            }) { p, _ in
                let q = CGFloat(yumusat(p))
                for n in [sehpa, demlik, bardak] { n?.scale = SCNVector3(q, q, q) }
            },
            // bağdaş kurup oturur
            Adim(0.6) { p, _ in self.otur(CGFloat(yumusat(p))); self.kolSol.eulerAngles.z = -0.3 * CGFloat(p); self.kolSag.eulerAngles.z = 0.15 * CGFloat(p) },
            // demlenmesini bekler: parmaklarıyla dizine vurur, çaydanlıktan buhar tüter
            bekle(Double.random(in: 4...7)) { _, el in
                self.kolSol.eulerAngles.z = -0.3 + CGFloat(max(0, sin(el * 9))) * 0.15
                self.kafaEk = SCNVector3(0.1, 0.55 + CGFloat(sin(el * 0.7)) * 0.2, 0)
                if el - son > 0.35 || el < son { son = el; self.buhar(SCNVector3(sx + 18, self.zemin + ust + 50, 90), boy: 3.5) }
            },
        ]
        plan += doldur()
        plan.append(al())
        for i in 0..<yudum { plan += yudumla(i, toplam: yudum, yansin: sicak && i == 0) }
        if ikinci {
            plan += [koy()] + doldur() + [al()]
            for i in 0..<Int.random(in: 2...3) { plan += yudumla(i, toplam: 3, yansin: false) }
        }
        plan += [
            koy(),
            bekle(1.2) { p, _ in self.kafaEk = SCNVector3(0.15 * CGFloat(sin(p * .pi)), 0, 0) },   // "ohh"
            Adim(0.6) { p, _ in self.otur(1 - CGFloat(yumusat(p))); if p >= 1 { self.duzDur(); self.kafaEk = SCNVector3(0, 0, 0) } },
            bekle(1.4) { p, _ in   // gerinir
                let q = CGFloat(sin(p * .pi))
                self.kolSol.eulerAngles.z = -2.8 * q; self.kolSag.eulerAngles.z = 2.8 * q
                if p >= 1 { self.duzDur() } },
            Adim(0.6) { p, _ in for e in self.esyalar { e.opacity = 1 - CGFloat(p) }
                if p >= 1 { for e in self.esyalar { e.removeFromParentNode() }; self.esyalar = [] } },
        ]
        return plan
    }

    // MARK: skeçsiz boş takılma
    func bosTakil() -> [Adim] {
        switch Int.random(in: 0..<3) {
        case 0:   // ayakta dikilip etrafı seyreder
            return [bekle(Double.random(in: 8...16)) { p, el in
                self.iskelet.position.y = self.MERKEZ + CGFloat(sin(el * 1.5)) * 0.02
                self.kafaEk = SCNVector3(CGFloat(sin(el * 0.4)) * 0.12, CGFloat(sin(el * 0.27)) * 0.6, 0)
                if p >= 1 { self.duzDur(); self.kafaEk = SCNVector3(0, 0, 0) } }]
        case 1:   // yere oturup dinlenir, arada uyuklar
            return [
                Adim(0.6) { p, _ in self.otur(CGFloat(yumusat(p))); self.kolSol.eulerAngles.z = -0.3 * CGFloat(p); self.kolSag.eulerAngles.z = 0.3 * CGFloat(p) },
                bekle(Double.random(in: 8...18)) { _, el in
                    let uyku = max(0, sin(el * 0.35))
                    self.kafaEk = SCNVector3(CGFloat(uyku) * 0.3, CGFloat(sin(el * 0.3)) * 0.4 * CGFloat(1 - uyku), 0)
                    self.iskelet.position.y = self.MERKEZ - 1.05 + CGFloat(sin(el * 1.4)) * 0.02 },
                Adim(0.5) { p, _ in self.otur(1 - CGFloat(p)); if p >= 1 { self.duzDur(); self.kafaEk = SCNVector3(0, 0, 0) } },
            ]
        default:  // ağır ağır volta atar
            return [yuru({ rnd(120, self.W - 120) }, hiz: 55, frekans: 4), bakin(),
                    yuru({ rnd(120, self.W - 120) }, hiz: 55, frekans: 4),
                    bekle(Double.random(in: 2...4)) { _, el in self.kafaEk = SCNVector3(0, CGFloat(sin(el * 0.6)) * 0.4, 0) },
                    tek { self.kafaEk = SCNVector3(0, 0, 0) }]
        }
    }
}
