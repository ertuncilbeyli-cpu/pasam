// Paşam'ın kafası: Mac'teki 3B robotun (uygulama/main.swift, Robot sınıfı) BİREBİR aynısı.
// Aynı SceneKit sahnesi, aynı kamera/ışıklar/malzemeler, aynı ölçüler, aynı jest ve ifade mantığı.
// Mac'te NSColor(calibratedRed:) kullanılıyor (Generic RGB); burada aynı renklerin sRGB karşılıkları var,
// ekranda aynı tonu verir. JS tarafı: mobil/Kafa.tsx (requireNativeComponent("PasamKafa")).
import SceneKit
import UIKit

private func srgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> UIColor { UIColor(red: r, green: g, blue: b, alpha: 1) }

/// Mac'teki durumRengi(_:) — sRGB'ye çevrilmiş değerler.
func pasamDurumRengi(_ d: String) -> UIColor {
  switch d {
  case "dinliyor": return srgb(0.2850, 0.8765, 1.0)
  case "dusunuyor", "yaziya_ceviriyor": return srgb(1.0, 0.8133, 0.1908)
  case "konusuyor": return srgb(1.0, 0.3940, 0.1523)
  case "baglaniyor": return srgb(0.6188, 0.6188, 0.6188)
  default: return srgb(1.0, 0.5325, 0.1516)
  }
}

final class PasamRobot {
  let scene = SCNScene()
  let kafa = SCNNode()
  var gozler: [SCNNode] = []
  var gozYeri: [SCNVector3] = []
  var kaslar: [SCNNode] = []
  var agiz: [SCNNode] = []
  let antenTopu = SCNNode()
  var isiklar: [SCNMaterial] = []
  var yumusak: Double = 0
  var kirpmaBas = -10.0, sonrakiKirpma = 2.0
  private var sonRenk = ""

  init() {
    scene.background.contents = UIColor.clear
    let kam = SCNNode()
    kam.camera = SCNCamera()
    kam.camera!.fieldOfView = 32
    kam.position = SCNVector3(0, 0.2, 5.2)
    scene.rootNode.addChildNode(kam)

    func isik(_ tur: SCNLight.LightType, _ renk: UIColor, _ guc: CGFloat, _ yer: SCNVector3) {
      let n = SCNNode(); n.light = SCNLight(); n.light!.type = tur
      n.light!.color = renk; n.light!.intensity = guc; n.position = yer
      scene.rootNode.addChildNode(n)
    }
    isik(.omni, .white, 900, SCNVector3(2.5, 3, 4))
    isik(.omni, srgb(0.4705, 0.6758, 1.0), 500, SCNVector3(-3, 1, -1.5))
    isik(.ambient, .white, 260, SCNVector3(0, 0, 0))

    let metal = SCNMaterial()
    metal.lightingModel = .blinn
    metal.diffuse.contents = srgb(0.3397, 0.3630, 0.4045)
    metal.specular.contents = UIColor(white: 0.95, alpha: 1)
    metal.shininess = 0.6
    let siyah = SCNMaterial()
    siyah.lightingModel = .blinn
    siyah.diffuse.contents = UIColor(white: 0.03, alpha: 1)
    siyah.specular.contents = UIColor(white: 0.6, alpha: 1)
    siyah.shininess = 0.9

    func parlak() -> SCNMaterial {
      let m = SCNMaterial(); m.lightingModel = .constant
      m.diffuse.contents = pasamDurumRengi("bekliyor"); isiklar.append(m); return m
    }
    func kutu(_ w: CGFloat, _ h: CGFloat, _ l: CGFloat, _ r: CGFloat, _ m: SCNMaterial, _ p: SCNVector3) -> SCNNode {
      let g = SCNBox(width: w, height: h, length: l, chamferRadius: r); g.materials = [m]
      let n = SCNNode(geometry: g); n.position = p; kafa.addChildNode(n); return n
    }

    scene.rootNode.addChildNode(kafa)
    _ = kutu(1.7, 1.35, 1.3, 0.32, metal, SCNVector3(0, 0, 0))               // kafa
    _ = kutu(1.38, 0.98, 0.08, 0.22, siyah, SCNVector3(0, -0.02, 0.62))     // yüz camı
    _ = kutu(0.9, 0.08, 0.9, 0.04, metal, SCNVector3(0, 0.7, 0))            // tepe plakası
    for x: Float in [-0.32, 0.32] {                                          // gözler
      let p = SCNVector3(x, 0.08, 0.68)
      gozler.append(kutu(0.34, 0.2, 0.03, 0.09, parlak(), p)); gozYeri.append(p)
    }
    for x: Float in [-0.32, 0.32] {                                          // kaşlar
      kaslar.append(kutu(0.4, 0.07, 0.03, 0.03, parlak(), SCNVector3(x, 0.34, 0.68)))
    }
    for i in 0..<7 {                                                         // LED ağız
      agiz.append(kutu(0.075, 0.055, 0.03, 0.02, parlak(), SCNVector3(Float(i - 3) * 0.1, -0.3, 0.68)))
    }
    for x: Float in [-0.88, 0.88] {                                          // kulaklar
      let g = SCNCylinder(radius: 0.22, height: 0.14); g.materials = [metal]
      let n = SCNNode(geometry: g); n.eulerAngles.z = .pi / 2; n.position = SCNVector3(x, 0, 0)
      kafa.addChildNode(n)
      let h = SCNCylinder(radius: 0.1, height: 0.16); h.materials = [parlak()]
      let hn = SCNNode(geometry: h); hn.eulerAngles.z = .pi / 2; hn.position = SCNVector3(x * 1.02, 0, 0)
      kafa.addChildNode(hn)
    }
    let cubuk = SCNCylinder(radius: 0.03, height: 0.38); cubuk.materials = [metal]
    let cn = SCNNode(geometry: cubuk); cn.position = SCNVector3(0, 0.9, 0); kafa.addChildNode(cn)
    let top = SCNSphere(radius: 0.085); top.materials = [parlak()]
    antenTopu.geometry = top; antenTopu.position = SCNVector3(0, 1.1, 0); kafa.addChildNode(antenTopu)
  }

  // boşta kendi kendine takılma: rastgele kısa jestler
  var jest = 0, jestBas = -10.0, sonrakiJest = 3.0
  var kafaAci = (0.0, 0.0, 0.0), sonKareT = 0.0
  var irkilme = -10.0   // kafaya dokununca irkilme anı

  /// Mac'teki Robot.guncelle(durum:seviye:t:bakis: nil) ile aynı.
  func guncelle(durum: String, seviye: Double, t: Double) {
    SCNTransaction.begin()
    SCNTransaction.disableActions = true
    if durum != sonRenk {
      let renk = pasamDurumRengi(durum)
      for m in isiklar { m.diffuse.contents = renk }
      sonRenk = durum
    }
    yumusak += (seviye - yumusak) * 0.35
    let s = yumusak

    var rx = 0.0, ry = 0.0, rz = 0.0, kasAci = 0.38, kasY = 0.0, gozO = 1.0, gozX = 0.0, gozY = 0.0
    var anten = 1.0, esneme = 0.0
    switch durum {
    case "dinliyor":
      rz = 0.13 + sin(t * 1.5) * 0.03; rx = -0.06
      kasAci = 0.12; kasY = 0.07; gozO = 1.05 + s * 0.6
    case "dusunuyor", "yaziya_ceviriyor":
      ry = sin(t * 1.3) * 0.32; rx = -0.2 + sin(t * 0.9) * 0.05; gozX = sin(t * 2.2) * 0.06; gozY = 0.06
      kasAci = 0.25 + sin(t * 3) * 0.12; anten = 1 + 0.35 * abs(sin(t * 5))
    case "konusuyor":
      ry = sin(t * 0.8) * 0.13; rx = s * 0.14 - 0.03; kasAci = 0.42 + s * 0.22; kasY = -s * 0.03
    case "baglaniyor":
      rx = 0.28; ry = sin(t * 0.5) * 0.1; gozO = 0.35; kasAci = 0.05
    default:
      ry = sin(t * 0.6) * 0.2; rx = sin(t * 0.45) * 0.05
      if t > sonrakiJest { jest = Int.random(in: 0...7); jestBas = t; sonrakiJest = t + Double.random(in: 2.2...4.2) }
      let jt = t - jestBas
      let e = jt < 1.8 ? sin(min(jt / 1.8, 1) * .pi) : 0
      switch jest {
      case 0: ry += e * 0.7 * sin(jt * 2.6)                                    // etrafa bakınma
      case 1: gozY += e * 0.1; gozX += e * 0.08 * cos(jt * 5); rx -= e * 0.15  // göz devirme
      case 2: gozO *= 1 - 0.55 * e; kasAci += 0.3 * e                          // kısık, sinirli bakış
      case 3: rx -= 0.4 * e; esneme = e; gozO *= 1 - 0.7 * e                   // esneme
      case 4: rx += 0.3 * e; ry += 0.2 * e                                     // iç çekip kafa düşürme
      case 5: anten = 1 + 0.7 * e * abs(sin(jt * 14))                          // anten seğirmesi
      case 6: let yon = cos(min(jt / 1.8, 1) * .pi)                            // sağa sola bakış
              ry += e * 0.7 * yon; gozX += e * 0.09 * yon
      default: rz = e * 0.14 * sin(jt * 4.5); kasY = 0.05 * e                  // kafa sallayıp söylenme
      }
    }
    // kafa hedef açıya yumuşakça döner; irkilme bilerek keskin, yumuşatmanın üstüne eklenir
    let dt = min(max(t - sonKareT, 0), 0.1); sonKareT = t
    let a = 1 - exp(-dt * 11)
    kafaAci = (kafaAci.0 + (rx - kafaAci.0) * a, kafaAci.1 + (ry - kafaAci.1) * a, kafaAci.2 + (rz - kafaAci.2) * a)
    var irX = 0.0, irZ = 0.0
    let ir = t - irkilme
    if ir >= 0 && ir < 0.8 {
      let e = 1 - ir / 0.8
      irZ = sin(ir * 38) * 0.28 * e; irX = -0.22 * e
      gozO *= 1 - 0.55 * e; kasAci += 0.35 * e; anten += 0.8 * e
    }
    kafa.eulerAngles = SCNVector3(Float(kafaAci.0 + irX), Float(kafaAci.1), Float(kafaAci.2 + irZ))

    if t > sonrakiKirpma { kirpmaBas = t; sonrakiKirpma = t + Double.random(in: 2.5...5.5) }
    let kirp = (t - kirpmaBas) < 0.14 && durum != "baglaniyor" ? 0.1 : 1.0
    for (i, g) in gozler.enumerated() {
      let p = gozYeri[i]
      g.position = SCNVector3(p.x + Float(gozX), p.y + Float(gozY), p.z)
      g.scale = SCNVector3(Float(gozO), Float(max(0.08, gozO * kirp)), 1)
    }
    kaslar[0].eulerAngles.z = Float(-kasAci); kaslar[1].eulerAngles.z = Float(kasAci)
    for k in kaslar { k.position.y = Float(0.34 + kasY) }

    let agirlik = [0.45, 0.75, 1, 1, 1, 0.75, 0.45]
    for (i, b) in agiz.enumerated() {
      let w = agirlik[i]
      var h = 1.0
      switch durum {
      case "konusuyor": h = 1 + s * 7 * w * (0.65 + 0.35 * sin(t * 19 + Double(i) * 1.7))
      case "dinliyor": h = 1 + s * 3 * w
      case "dusunuyor", "yaziya_ceviriyor": h = 1 + 1.2 * max(0, sin(t * 6 - Double(i) * 0.9))
      default: h = 1 + esneme * 6 * w + s * 7 * w * (0.65 + 0.35 * sin(t * 19 + Double(i) * 1.7))
      }
      b.scale = SCNVector3(1, Float(h), 1)
      // dinlenirken asık surat: köşeler aşağıda
      let kavis = durum == "konusuyor" || s > 0.05 ? 0 : -0.018 * Double(abs(i - 3))
      b.position.y = Float(-0.3 + kavis)
    }
    antenTopu.scale = SCNVector3(Float(anten), Float(anten), Float(anten))
    SCNTransaction.commit()
  }
}

/// React Native görünümü. Props: durum, caliyor, dokunma (her artışta irkilir). Ses seviyesi tüm kafalar için
/// ortak: PasamKafaManager.seviye(x) ile gelir (her karede prop göndermemek için).
@objc(PasamKafaView)
final class PasamKafaView: UIView {
  nonisolated(unsafe) static var seviye: Double = 0
  @objc nonisolated static func seviyeAyarla(_ s: Double) { seviye = s }

  private let robot = PasamRobot()
  private let sahne = SCNView()
  private var baglanti: CADisplayLink?
  private let t0 = CACurrentMediaTime()

  @objc var durum: NSString = "bekliyor"
  @objc var caliyor: Bool = false
  @objc var dokunma: Double = 0 {
    didSet { if dokunma != oldValue { robot.irkilme = CACurrentMediaTime() - t0 } }
  }

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .clear
    isUserInteractionEnabled = false   // dokunmayı JS'teki Pressable yakalar
    sahne.scene = robot.scene
    sahne.backgroundColor = .clear
    sahne.isOpaque = false
    sahne.antialiasingMode = .multisampling4X
    sahne.preferredFramesPerSecond = 60
    sahne.rendersContinuously = true
    sahne.isUserInteractionEnabled = false
    // dinlerken kafa JS'te 2,1 kat büyütülüyor: bulanıklaşmasın diye çözünürlüğü baştan yüksek tut
    sahne.contentScaleFactor = min(UIScreen.main.scale * 2, 6)
    sahne.frame = bounds
    sahne.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    addSubview(sahne)
    robot.guncelle(durum: "bekliyor", seviye: 0, t: 0)
  }
  required init?(coder: NSCoder) { fatalError() }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    baglanti?.invalidate(); baglanti = nil
    sahne.isPlaying = window != nil
    if window != nil {
      let b = CADisplayLink(target: self, selector: #selector(kare))
      b.add(to: .main, forMode: .common)
      baglanti = b
    }
  }

  @objc private func kare() {
    let t = CACurrentMediaTime() - t0
    let d = durum as String
    let gercek = caliyor ? "konusuyor" : d == "kopuk" ? "baglaniyor" : d
    // ses telefonda çalarken seviye gelmez: ağız kendi oynar
    let s = caliyor ? 0.25 + 0.55 * abs(sin(t * 7.3) * sin(t * 3.1 + 1)) : Self.seviye
    robot.guncelle(durum: gercek, seviye: s, t: t)
  }
}
