// CarPlay sesli sohbeti: uygulamanın JS tarafından bağımsız, yerel çalışır (telefon kilitliyken de).
// Mac'teki Paşam servisine telefonun kullandığı aynı WebSocket'ten bağlanır:
//   kayıt (m4a) → {"tip":"ses_kaydi"} → servis yazıya çevirip Paşam'a sorar → cevap Paşam'ın sesiyle (wav) gelir.
// Bağlanınca {"tip":"arac","acik":true} der: servis o sırada sesi yalnız arabaya yollar (telefon da çalıp ikilemesin).
import AVFoundation
import Foundation

@MainActor
final class PasamArac: NSObject {
  static let ortak = PasamArac()

  /// CarPlay ekranındaki durum: bekliyor | dinliyor | dusunuyor | konusuyor | baglaniyor
  var durumDegisti: ((String) -> Void)?
  private(set) var durum = "baglaniyor" { didSet { if durum != oldValue { durumDegisti?(durum) } } }

  /// Servisin sohbet listesi (Mac'teki ve telefondaki sohbetlerin aynısı); ilk öğe açık olan sohbet.
  private(set) var sohbetler: [[String: Any]] = []
  var sohbetlerDegisti: (() -> Void)?

  private var ws: URLSessionWebSocketTask?
  private var oturum: URLSession?
  private var bagli = false
  private var aktif = false                 // CarPlay ekranı bağlı mı
  private var servisDurumu = "bekliyor"
  private var yenidenDene: Task<Void, Never>?

  private var kaydedici: AVAudioRecorder?
  private var olcer: Timer?
  private var kayitBas = Date()
  private var konustuMu = false
  private var sessizSure = 0.0
  private var zemin: Float = -50
  private var sonrakiTurDinle = false       // Paşam cevabı bitirince yeniden dinle (sohbet sürsün)

  private var calici: AVAudioPlayer?
  private var uyariCalici: AVAudioPlayer?   // "Dinliyorum" / "İlgileniyorum" (Paşam'ın sesiyle, uygulamada hazır)
  private var uyaridanSonra: (() -> Void)?
  private var sesKuyrugu: [Data] = []
  private let okuyucu = AVSpeechSynthesizer()

  // MARK: yaşam döngüsü
  func basla() {
    aktif = true
    sesOturumu()
    baglan()
  }

  func bitir() {
    aktif = false
    kayitIptal(); susKendin()
    gonder(["tip": "arac", "acik": false])
    yenidenDene?.cancel()
    ws?.cancel(with: .goingAway, reason: nil); ws = nil; bagli = false
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }

  /// "Konuş" düğmesi (ya da ekran açılınca): Paşam konuşuyorsa susturup dinlemeye geçer.
  func konus() {
    NSLog("[PasamArac] konus aktif=\(aktif) bagli=\(bagli) kayit=\(kaydedici != nil)")
    guard aktif else { return }
    if !bagli { baglan(); return }
    if kaydedici != nil { kayitBitir(); return }   // ikinci dokunuş: bitti, gönder
    susKendin()
    dinle()
  }

  /// Sohbet listesini servisten tazeler (cevap "sohbetler" mesajıyla gelir).
  func sohbetleriIste() { gonder(["tip": "sohbetler"]) }

  /// Listeden seçilen sohbete geçer (oturum nil/boş: yeni sohbet) ve hemen dinlemeye başlar.
  func sohbeteGec(_ oturum: String?) {
    guard aktif else { return }
    sonrakiTurDinle = false
    kayitIptal(); susKendin()
    if let o = oturum, !o.isEmpty { gonder(["tip": "sohbet_ac", "oturum": o]) }
    else { gonder(["tip": "yeni_sohbet"]) }
    durum = bagli ? "bekliyor" : "baglaniyor"
    Task { @MainActor in
      try? await Task.sleep(nanoseconds: 700_000_000)   // geçiş mesajları gelsin, sonra dinle
      if self.aktif && self.bagli && self.kaydedici == nil { self.dinle() }
    }
  }

  /// "Dur" düğmesi: dinlemeyi/konuşmayı keser.
  func dur() {
    sonrakiTurDinle = false
    kayitIptal()
    susKendin()
    if servisDurumu != "bekliyor" { gonder(["tip": "iptal"]) }
    durum = bagli ? "bekliyor" : "baglaniyor"
  }

  // MARK: bağlantı
  private func adres() -> URL? {
    guard let belgeler = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
          let veri = try? Data(contentsOf: belgeler.appendingPathComponent("baglanti.json")),
          let json = try? JSONSerialization.jsonObject(with: veri) as? [String: Any],
          let a = json["adres"] as? String else { return nil }
    return URL(string: a)
  }

  private func baglan() {
    guard aktif, ws == nil else { return }
    durum = "baglaniyor"
    guard let url = adres() else { return }     // bağlantı kodu yok: telefonda uygulamayı açıp girmeli
    let o = URLSession(configuration: .default)
    oturum = o
    let t = o.webSocketTask(with: url)
    t.maximumMessageSize = 32 << 20             // cümle sesleri base64 wav (birkaç MB olabilir)
    ws = t
    t.resume()
    gonder(["tip": "yetenek", "wav": true, "iphone_sesi": true])
    gonder(["tip": "arac", "acik": true])
    gonder(["tip": "uygulama_durumu", "onde": true])
    oku(t)
  }

  private func koptu() {
    ws = nil; bagli = false
    guard aktif else { return }
    durum = "baglaniyor"
    yenidenDene?.cancel()
    yenidenDene = Task { [weak self] in
      try? await Task.sleep(nanoseconds: 3_000_000_000)
      self?.baglan()
    }
  }

  private func oku(_ t: URLSessionWebSocketTask) {
    t.receive { [weak self] sonuc in
      Task { @MainActor in
        guard let self, self.ws === t else { return }
        switch sonuc {
        case .failure: self.koptu()
        case .success(let mesaj):
          if case .string(let s) = mesaj, let d = s.data(using: .utf8),
             let m = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            self.isle(m)
          }
          self.oku(t)
        }
      }
    }
  }

  private func gonder(_ m: [String: Any]) {
    guard let ws, let d = try? JSONSerialization.data(withJSONObject: m), let s = String(data: d, encoding: .utf8) else { return }
    ws.send(.string(s)) { _ in }
  }

  private func isle(_ m: [String: Any]) {
    let tip = m["tip"] as? String ?? ""
    if !bagli {
      bagli = true
      if durum == "baglaniyor" { durum = "bekliyor" }   // açılışta dinleme yok: kullanıcı düğmeye basınca dinler
    }
    switch tip {
    case "durum":
      servisDurumu = m["durum"] as? String ?? "bekliyor"
      if kaydedici == nil && calici == nil && uyariCalici == nil && !okuyucu.isSpeaking {
        switch servisDurumu {
        case "yaziya_ceviriyor", "dusunuyor": durum = "dusunuyor"
        case "bekliyor": bittiMi()
        default: break
        }
      }
    case "ses":
      guard let b64 = m["veri"] as? String, let veri = Data(base64Encoded: b64) else { return }
      sesKuyrugu.append(veri)
      if calici == nil { siradakiniCal() }
    case "sohbetler":
      sohbetler = m["liste"] as? [[String: Any]] ?? []
      sohbetlerDegisti?()
    case "konus":
      if let metin = m["metin"] as? String, !metin.isEmpty { oku(metin) }
    case "bilgi", "hata":
      // "Bir şey duyamadım" vb.: kısa söyle, beklemeye dön
      if let metin = m["metin"] as? String, !metin.isEmpty, kaydedici == nil { sonrakiTurDinle = false; oku(metin) }
    default: break
    }
  }

  // MARK: ses oturumu
  private func sesOturumu() {
    let s = AVAudioSession.sharedInstance()
    do { try s.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetoothHFP, .duckOthers]) }
    catch { NSLog("[PasamArac] setCategory hata: \(error)") }
    do { try s.setActive(true) } catch { NSLog("[PasamArac] setActive hata: \(error)") }
    NSLog("[PasamArac] ses oturumu: mikrofon izni=\(s.recordPermission.rawValue) giris=\(s.isInputAvailable)")
  }

  // MARK: dinleme (sessizlikle kendiliğinden biter)
  private func dinle() {
    guard bagli, kaydedici == nil, uyariCalici == nil else { return }
    sesOturumu()
    durum = "dinliyor"
    uyariCal("arac-dinliyorum") { [weak self] in self?.kaydaBasla() }
  }

  private func kaydaBasla() {
    guard aktif, bagli, kaydedici == nil else { return }
    let yol = FileManager.default.temporaryDirectory.appendingPathComponent("arac-kayit.m4a")
    try? FileManager.default.removeItem(at: yol)
    let ayar: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 16000,
                               AVNumberOfChannelsKey: 1, AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue]
    let k: AVAudioRecorder
    do { k = try AVAudioRecorder(url: yol, settings: ayar) }
    catch { NSLog("[PasamArac] kaydedici hata: \(error)"); durum = "bekliyor"; return }
    k.isMeteringEnabled = true
    guard k.record() else { NSLog("[PasamArac] record() false"); durum = "bekliyor"; return }
    NSLog("[PasamArac] dinliyor")
    kaydedici = k
    kayitBas = Date(); konustuMu = false; sessizSure = 0; zemin = -50
    durum = "dinliyor"
    olcer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.olc() }
    }
  }

  private func olc() {
    guard let k = kaydedici else { return }
    k.updateMeters()
    let db = k.averagePower(forChannel: 0)
    let gecen = Date().timeIntervalSince(kayitBas)
    if gecen < 0.5 { zemin = max(zemin, db); return }           // ortam gürültüsü (yol sesi) ölçülür
    if !konustuMu {
      if db > zemin + 9 { konustuMu = true; sessizSure = 0 }
      else if gecen > 7 { NSLog("[PasamArac] 7 sn ses yok, zemin=\(zemin)"); kayitIptal(); durum = "bekliyor"; return }   // kimse konuşmadı
    } else {
      sessizSure = db < zemin + 5 ? sessizSure + 0.1 : 0
      if sessizSure >= 1.4 || gecen > 45 { kayitBitir() }
    }
  }

  private func kayitBitir() {
    guard let k = kaydedici else { return }
    olcer?.invalidate(); olcer = nil
    k.stop(); kaydedici = nil
    guard konustuMu, let veri = try? Data(contentsOf: k.url) else { durum = "bekliyor"; return }
    sonrakiTurDinle = true
    durum = "dusunuyor"
    gonder(["tip": "ses_kaydi", "veri": veri.base64EncodedString(), "bicim": "m4a", "kaynak": "carplay"])
    uyariCal("arac-ilgileniyorum") { [weak self] in
      guard let self else { return }
      if !self.sesKuyrugu.isEmpty && self.calici == nil { self.siradakiniCal() } else { self.bittiMi() }
    }
  }

  /// Kısa hazır sesi çalar, bitince `sonra` çalışır (dosya yoksa hemen).
  private func uyariCal(_ ad: String, sonra: @escaping () -> Void) {
    guard let url = Bundle.main.url(forResource: ad, withExtension: "m4a"),
          let c = try? AVAudioPlayer(contentsOf: url) else { sonra(); return }
    uyariCalici?.stop()
    c.delegate = self
    uyariCalici = c
    uyaridanSonra = sonra
    if !c.play() { uyariCalici = nil; uyaridanSonra = nil; sonra() }
  }

  private func uyariBitti() {
    uyariCalici = nil
    let s = uyaridanSonra; uyaridanSonra = nil
    s?()
  }

  private func uyariIptal() {
    uyariCalici?.stop(); uyariCalici = nil; uyaridanSonra = nil
  }

  private func kayitIptal() {
    uyariIptal()
    olcer?.invalidate(); olcer = nil
    kaydedici?.stop(); kaydedici?.deleteRecording(); kaydedici = nil
  }

  // MARK: konuşma
  private func siradakiniCal() {
    if uyariCalici != nil { return }   // "İlgileniyorum" bitince çalmaya başlar
    guard !sesKuyrugu.isEmpty else { calici = nil; gonder(["tip": "konusma_bitti"]); bittiMi(); return }
    let veri = sesKuyrugu.removeFirst()
    guard let c = try? AVAudioPlayer(data: veri) else { siradakiniCal(); return }
    c.delegate = self
    calici = c
    durum = "konusuyor"
    c.play()
  }

  private func oku(_ metin: String) {
    let s = AVSpeechUtterance(string: metin)
    s.voice = AVSpeechSynthesisVoice(language: "tr-TR")
    okuyucu.delegate = self
    durum = "konusuyor"
    okuyucu.speak(s)
  }

  private func susKendin() {
    sesKuyrugu.removeAll()
    calici?.stop(); calici = nil
    if okuyucu.isSpeaking { okuyucu.stopSpeaking(at: .immediate) }
  }

  /// Ses bitti ve Paşam boşta: sohbet sürüyorsa yeniden dinle, değilse bekle.
  private func bittiMi() {
    guard kaydedici == nil, calici == nil, uyariCalici == nil, !okuyucu.isSpeaking else { return }
    switch servisDurumu {
    case "bekliyor":
      if sonrakiTurDinle { sonrakiTurDinle = false; dinle() } else { durum = bagli ? "bekliyor" : "baglaniyor" }
    case "konusuyor": durum = "konusuyor"      // sıradaki cümle hazırlanıyor
    default: durum = "dusunuyor"
    }
  }
}

extension PasamArac: AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
  nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
    Task { @MainActor in
      if player === self.uyariCalici { self.uyariBitti() } else { self.siradakiniCal() }
    }
  }

  nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
    Task { @MainActor in self.gonder(["tip": "konusma_bitti"]); self.bittiMi() }
  }
}
