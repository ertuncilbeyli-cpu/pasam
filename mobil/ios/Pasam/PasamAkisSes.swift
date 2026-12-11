// Akışlı ses (servis ayarı canli_akisli_ses): Mac'teki servis cümlenin sesini üretirken 16 bit PCM parçalarını
// {"tip":"ses_parca", nesil, cumle, sira, sr, veri(base64), son, metinler?} olarak yollar. Bu oynatıcı ilk parçayı
// alır almaz çalar, kalanları arkasına ekler (AVAudioEngine + AVAudioPlayerNode). JS çalarken durum() ile yoklar
// (olay yayıcı yerine: yeni mimaride en sağlam yol): {caliyor, basladi: [[yazılar]]}
//   basladi: son yoklamadan beri hoparlörden çıkmaya başlayan cümlelerin yazıları (yazı o an açılır)
//   caliyor false: çalınacak parça kalmadı (son parça geldi ya da 1,5 sn yeni parça gelmedi)
// Servis bu yeteneği "yetenek" mesajındaki akis:true'dan öğrenir; bu modül yoksa uygulama eski wav yolunu kullanır.
import AVFoundation
import Foundation
import React

final class PasamAkisCalar {
  static let ortak = PasamAkisCalar()
  private var basladiListesi: [[String]] = []

  /// JS yoklaması: çalıyor mu + son yoklamadan beri başlayan cümleler (okununca boşalır)
  func durum() -> [String: Any] {
    q.sync {
      let b = basladiListesi; basladiListesi = []
      return ["caliyor": caliyor, "basladi": b]
    }
  }

  private func olay(_ ad: String, _ govde: [String: Any]) {
    if ad == "akisBasladi", let m = govde["metinler"] as? [String] { basladiListesi.append(m) }
  }

  private let q = DispatchQueue(label: "pasam.akis-ses")
  /// yankı süzgeci: kaydedici, oynatıcı çalarken mikrofon örneklerini susturur (Paşam'ın sesi kayda karışmasın).
  /// Başka kuyruktan okunur; kilitle korunur.
  private let durumKilidi = NSLock()
  private var _sesVar = false
  var sesVar: Bool { durumKilidi.lock(); defer { durumKilidi.unlock() }; return _sesVar }
  private var caliyor = false {
    didSet { durumKilidi.lock(); _sesVar = caliyor; durumKilidi.unlock() }
  }
  private let motor = AVAudioEngine()
  private let oynatici = AVAudioPlayerNode()
  private var bicim: AVAudioFormat?
  private var nesil = -1.0
  private var susturulanNesil = -1.0     // kullanıcı susturduysa bu nesilden yolda kalan parçalar çalmaz
  private var kusak = 0                   // sustur() sonrası eski tamamlanma bildirimleri sayılmasın
  private var bekleyen = 0                // sıraya konmuş, henüz çalınıp bitmemiş parça sayısı
  private var sayac = 0                   // parça sıra numarası (cümle başı işaretleri için)
  private var baslangiclar: [Int: [String]] = [:]   // parça no → o parçayla başlayan cümlenin yazıları
  private var cumleBitti = true
  private var sonParca = Date.distantPast

  func ekle(veri: String, nesil: Double, sr: Double, son: Bool, metinler: [String]?) {
    q.async { self._ekle(veri: veri, nesil: nesil, sr: sr, son: son, metinler: metinler) }
  }

  func sustur() {
    q.async {
      self.kusak += 1
      self.susturulanNesil = self.nesil
      self.temizle()
    }
  }

  private func temizle() {
    oynatici.stop()
    bekleyen = 0; baslangiclar = [:]; cumleBitti = true
    if caliyor { caliyor = false; olay("akisBitti", [:]) }
  }

  private func _ekle(veri: String, nesil: Double, sr: Double, son: Bool, metinler: [String]?) {
    // susturulan turun yolda kalan parçaları çalmaz (eşitlik: servis yeniden başlayınca nesil 0'dan sayar)
    if nesil == susturulanNesil { return }
    if nesil != self.nesil {
      // yeni tur (servis sus dedi): öncekinden kalan ses atılır
      if self.nesil >= 0 { kusak += 1; temizle() }
      self.nesil = nesil
    }
    guard let ham = Data(base64Encoded: veri) else { return }
    let n = ham.count / 2
    if bicim == nil || bicim!.sampleRate != sr {
      guard let b = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sr, channels: 1, interleaved: false) else { return }
      if bicim != nil { motor.disconnectNodeOutput(oynatici) } else { motor.attach(oynatici) }
      motor.connect(oynatici, to: motor.mainMixerNode, format: b)
      bicim = b
    }
    guard n > 0, let buf = AVAudioPCMBuffer(pcmFormat: bicim!, frameCapacity: AVAudioFrameCount(n)),
          let kanal = buf.floatChannelData?[0] else {
      if son { cumleBitti = true; kontrol() }
      return
    }
    buf.frameLength = AVAudioFrameCount(n)
    ham.withUnsafeBytes { (p: UnsafeRawBufferPointer) in
      let s = p.bindMemory(to: Int16.self)
      for i in 0..<n { kanal[i] = Float(Int16(littleEndian: s[i])) / 32768 }
    }
    if !motor.isRunning {
      do { motor.prepare(); try motor.start() } catch { NSLog("[PasamAkis] motor başlamadı: \(error)"); return }
    }
    sayac += 1
    let no = sayac
    let bosta = bekleyen == 0
    if let m = metinler { if bosta { baslangiclar.removeAll() } else { baslangiclar[no] = m } }
    bekleyen += 1
    let k = kusak
    oynatici.scheduleBuffer(buf, completionCallbackType: .dataPlayedBack) { [weak self] _ in
      guard let self else { return }
      self.q.async {
        guard k == self.kusak else { return }
        self.bekleyen = max(0, self.bekleyen - 1)
        if let m = self.baslangiclar.removeValue(forKey: no + 1) { self.olay("akisBasladi", ["metinler": m]) }
        self.kontrol()
      }
    }
    if !oynatici.isPlaying { oynatici.play() }
    caliyor = true
    if bosta, let m = metinler { olay("akisBasladi", ["metinler": m]) }
    cumleBitti = son
    sonParca = Date()
    if !son { gecikmeliKontrol(1.6) }
  }

  private func gecikmeliKontrol(_ sn: Double) {
    let k = kusak
    q.asyncAfter(deadline: .now() + sn) { [weak self] in
      guard let self, k == self.kusak else { return }
      self.kontrol()
    }
  }

  /// Parça kalmadıysa "bitti": cümle bittiyse kısa bir bekleyişten sonra (sıradaki cümle hemen gelebilir),
  /// cümle yarım kaldıysa (servis sustu, bağlantı koptu) 1,5 sn yeni parça gelmezse.
  private func kontrol() {
    guard caliyor, bekleyen == 0 else { return }
    let gecen = Date().timeIntervalSince(sonParca)
    let sinir = cumleBitti ? 0.35 : 1.5
    if gecen >= sinir {
      caliyor = false
      oynatici.stop()
      olay("akisBitti", [:])
    } else {
      gecikmeliKontrol(sinir - gecen + 0.05)
    }
  }
}


// MARK: akışlı kayıt (canlı ses adım 4)
// Telefon kaydı AVAudioEngine girişinden alır, 16 kHz mono'ya çevirir:
//  - 250 ms'lik 16 bit PCM parçaları (base64) JS'e verilir, JS "ses_akis" ile servise yollar (canlı yazı).
//  - Aynı ses yanda m4a dosyasına da yazılır: akış bozulursa eski "ses_kaydi" (m4a) yolu bu dosyayla çalışır.
//  - Konuşma bitti algılama CarPlay'deki (PasamArac.olc) ile aynı mantık: taban son 4 sn'nin alt %10'u;
//    konuşmadan sonra `sessizEsik` sn sessizlik (ya da 2,5 sn konuşma düzeyinde ses yok) → bitsin=true.
// JS al() ile yoklar (olay yayıcı yok, AkisSes'teki gibi): {parcalar, seviye, konustu, bitsin, sure}
final class PasamAkisKaydedici {
  static let ortak = PasamAkisKaydedici()
  private let q = DispatchQueue(label: "pasam.akis-kayit")
  private var motor: AVAudioEngine?
  private var donusturucu: AVAudioConverter?
  private let hedef = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
  private var dosya: AVAudioFile?
  private var yol: URL?
  private var pcm = Data()             // henüz parçaya bölünmemiş 16 bit örnekler
  private var parcalar: [String] = []  // JS'in henüz almadığı parçalar
  private var kare: [Float] = []       // 100 ms'lik ölçüm penceresi (1600 örnek)
  private let parcaBayt = 8000         // 250 ms × 16000 × 2 bayt
  // konuşma bitti algılama
  private var gecen = 0.0, sessizSure = 0.0, sonKonusma = 0.0
  private var pencere: [Float] = []
  private var tepe: Float = -120, ilkTepe: Float = -120, seviyeDb: Float = -120
  private var konustuMu = false, bitsin = false
  private var yankiVardi = false
  var sessizEsik = 1.0

  func basla() throws -> Bool {
    try q.sync {
      _durdur()
      let m = AVAudioEngine()
      let giris = m.inputNode
      let gf = giris.outputFormat(forBus: 0)
      guard gf.sampleRate > 0, gf.channelCount > 0 else {
        throw NSError(domain: "PasamAkisKayit", code: 1, userInfo: [NSLocalizedDescriptionKey: "mikrofon biçimi yok"])
      }
      guard let d = AVAudioConverter(from: gf, to: hedef) else {
        throw NSError(domain: "PasamAkisKayit", code: 2, userInfo: [NSLocalizedDescriptionKey: "dönüştürücü yok"])
      }
      let url = FileManager.default.temporaryDirectory.appendingPathComponent("akis-kayit-\(UUID().uuidString).m4a")
      let ayar: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 16000,
                                 AVNumberOfChannelsKey: 1, AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue]
      let f = try AVAudioFile(forWriting: url, settings: ayar, commonFormat: .pcmFormatFloat32, interleaved: false)
      donusturucu = d; dosya = f; yol = url
      pcm = Data(); parcalar = []; kare = []
      gecen = 0; sessizSure = 0; sonKonusma = 0; pencere = []; tepe = -120; ilkTepe = -120; seviyeDb = -120
      konustuMu = false; bitsin = false
      giris.installTap(onBus: 0, bufferSize: 4096, format: gf) { [weak self] buf, _ in
        guard let self else { return }
        self.q.async { self.isle(buf) }
      }
      m.prepare()
      try m.start()
      motor = m
      return true
    }
  }

  private func isle(_ buf: AVAudioPCMBuffer) {
    guard motor != nil, let d = donusturucu else { return }
    let oran = hedef.sampleRate / buf.format.sampleRate
    guard let cikis = AVAudioPCMBuffer(pcmFormat: hedef, frameCapacity: AVAudioFrameCount(Double(buf.frameLength) * oran + 64)) else { return }
    var verildi = false
    var hata: NSError?
    d.convert(to: cikis, error: &hata) { _, durum in
      if verildi { durum.pointee = .noDataNow; return nil }
      verildi = true; durum.pointee = .haveData; return buf
    }
    let n = Int(cikis.frameLength)
    guard hata == nil, n > 0, let k = cikis.floatChannelData?[0] else { return }
    // yankı süzgeci: Paşam'ın sesi çalıyorsa (kayıt başlarken susturulmadan yetişen parça) mikrofon sessiz sayılır;
    // konuşma bitti ölçümü de bu sürede ilerlemez (sessizlik sanıp erken göndermesin)
    let yanki = PasamAkisCalar.ortak.sesVar
    if yanki {
      for i in 0..<n { k[i] = 0 }
      if !yankiVardi { NSLog("[PasamAkisKayit] Paşam konuşuyor: mikrofon susturuldu") }
    }
    yankiVardi = yanki
    try? dosya?.write(from: cikis)
    var ham = [Int16](repeating: 0, count: n)
    for i in 0..<n {
      let v = max(-1, min(1, k[i]))
      ham[i] = Int16(v * 32767)
      if yanki { continue }
      kare.append(v)
      if kare.count >= 1600 { olc(); kare.removeAll(keepingCapacity: true) }
    }
    ham.withUnsafeBufferPointer { pcm.append(Data(buffer: $0)) }
    while pcm.count >= parcaBayt {
      parcalar.append(pcm.prefix(parcaBayt).base64EncodedString())
      pcm = Data(pcm.dropFirst(parcaBayt))
    }
  }

  /// 100 ms'lik pencere: PasamArac.olc() ile aynı kurallar (orada 0,1 sn'lik ölçer zamanlayıcısı)
  private func olc() {
    var t: Float = 0
    for v in kare { t += v * v }
    let db = min(max(10 * log10(t / Float(kare.count) + 1e-12), -120), 0)
    seviyeDb = db
    gecen += 0.1
    if gecen < 0.3 { return }
    if gecen < 1.0 { ilkTepe = max(ilkTepe, db); sonKonusma = gecen; return }
    pencere.append(db)
    if pencere.count > 40 { pencere.removeFirst(pencere.count - 40) }
    let sirali = pencere.sorted()
    let taban = min(max(sirali[sirali.count / 10], -70), -25)
    if !konustuMu, gecen < 3, ilkTepe > taban + 12 { konustuMu = true; tepe = ilkTepe; sonKonusma = gecen }
    let konusma = db > taban + 9 || (konustuMu && db > tepe - 10)
    if konusma { konustuMu = true; sonKonusma = gecen; tepe = max(tepe, db) }
    guard konustuMu, !bitsin else { return }
    let sessiz = !konusma && (db < taban + 5 || db < tepe - 20)
    sessizSure = sessiz ? sessizSure + 0.1 : 0
    if sessizSure >= sessizEsik - 0.001 || gecen - sonKonusma >= 2.5 {
      bitsin = true
      NSLog("[PasamAkisKayit] sessizlik: bitsin sessiz=\(sessizSure) taban=\(taban) tepe=\(tepe) gecen=\(gecen)")
    }
  }

  /// JS yoklaması: yeni parçalar + seviye (0-1, kafa ağzı için) + konuşma bitti mi
  func al() -> [String: Any] {
    q.sync {
      let p = parcalar; parcalar = []
      return ["parcalar": p, "seviye": Double(max(0, min(1, (seviyeDb + 50) / 45))), "konustu": konustuMu,
              "bitsin": bitsin, "sure": gecen]
    }
  }

  /// Kaydı bitirir: kalan sesi son parça olarak verir, m4a dosyasının yolunu döndürür (akış bozulursa gönderilir)
  func bitir() -> [String: Any] {
    // önce girişi kapat: kuyruğa düşmüş son tamponlar işlensin (seri kuyruk), sonra kalanı son parça yap
    let m: AVAudioEngine? = q.sync { motor }
    m?.inputNode.removeTap(onBus: 0); m?.stop()
    return q.sync {
      if !pcm.isEmpty { parcalar.append(pcm.base64EncodedString()); pcm = Data() }
      let p = parcalar; parcalar = []
      let u = yol
      _durdur()
      return ["parcalar": p, "uri": u?.absoluteString ?? ""]
    }
  }

  func iptal() {
    q.sync {
      let u = yol
      _durdur()
      if let u { try? FileManager.default.removeItem(at: u) }
    }
  }

  private func _durdur() {
    if let m = motor { m.inputNode.removeTap(onBus: 0); if m.isRunning { m.stop() } }
    motor = nil; donusturucu = nil; dosya = nil; yol = nil   // dosya nil: AVAudioFile kapanır, m4a tamamlanır
  }
}

@objc(PasamAkisSes)
final class PasamAkisSes: NSObject {
  @objc static func requiresMainQueueSetup() -> Bool { false }

  @objc(ekle:nesil:sr:son:metinler:)
  func ekle(_ veri: String, nesil: Double, sr: Double, son: Bool, metinler: [String]?) {
    PasamAkisCalar.ortak.ekle(veri: veri, nesil: nesil, sr: sr, son: son, metinler: metinler)
  }

  @objc func sustur() { PasamAkisCalar.ortak.sustur() }

  @objc(durum:reddet:)
  func durum(_ coz: RCTPromiseResolveBlock, reddet: RCTPromiseRejectBlock) {
    coz(PasamAkisCalar.ortak.durum())
  }

  // akışlı kayıt (PasamAkisKaydedici)
  @objc(kayitBasla:coz:reddet:)
  func kayitBasla(_ sessizEsik: Double, coz: RCTPromiseResolveBlock, reddet: RCTPromiseRejectBlock) {
    do {
      PasamAkisKaydedici.ortak.sessizEsik = sessizEsik > 0 ? sessizEsik : 1.0
      coz(try PasamAkisKaydedici.ortak.basla())
    } catch { reddet("kayit", error.localizedDescription, error) }
  }

  @objc(kayitAl:reddet:)
  func kayitAl(_ coz: RCTPromiseResolveBlock, reddet: RCTPromiseRejectBlock) { coz(PasamAkisKaydedici.ortak.al()) }

  @objc(kayitBitir:reddet:)
  func kayitBitir(_ coz: RCTPromiseResolveBlock, reddet: RCTPromiseRejectBlock) { coz(PasamAkisKaydedici.ortak.bitir()) }

  @objc func kayitIptal() { PasamAkisKaydedici.ortak.iptal() }
}
