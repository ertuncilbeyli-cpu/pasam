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
  private var aracOturumu = ""              // CarPlay sahnesi başına bir kimlik: soket kopup bağlansa da aynı kalır
  private var servisDurumu = "bekliyor"
  private var yenidenDene: Task<Void, Never>?

  private var kaydedici: AVAudioRecorder?
  private var olcer: Timer?
  private var kayitBas = Date()
  private var konustuMu = false
  private var sessizSure = 0.0
  private var pencere: [Float] = []         // son 4 sn'nin ses düzeyleri: ortam gürültüsü (taban) buradan izlenir
  private var tepe: Float = -120            // konuşmanın en yüksek düzeyi
  private var ilkTepe: Float = -120         // kaydın ilk saniyesindeki en yüksek düzey
  private var sonKonusma = Date()           // en son konuşma düzeyinde ses duyulan an
  private var belirsizSes = 0               // konuşma sayılmayan ama tabanın belirgin üstündeki ölçüm sayısı
  private var sonOlcum = Date()
  private var uyariBas = Date()
  private var bekci: Task<Void, Never>?     // "Dinliyorum"da takılı kalmayı önleyen bekçi
  private var sonrakiTurDinle = false       // Paşam cevabı bitirince yeniden dinle (sohbet sürsün)

  /// Gönderilen ses kaydı servisin onayına ("alindi") kadar burada durur; onay gelmezse yeniden bağlanıp tekrar yollanır.
  private var gidenSes: (id: String, veri: Data, deneme: Int)?
  private var onayBekci: Task<Void, Never>?

  private var calici: AVAudioPlayer?
  private var uyariCalici: AVAudioPlayer?   // dinleme başı (yükselen) / gönderim sonu (alçalan) kısa zil sesleri; konuşma yok
  private var uyaridanSonra: (() -> Void)?
  private var sesKuyrugu: [Data] = []
  private let okuyucu = AVSpeechSynthesizer()

  // MARK: yaşam döngüsü
  func basla() {
    aktif = true
    aracOturumu = UUID().uuidString   // servis yeni CarPlay oturumunu bundan anlar (günün özeti sorusu)
    sesOturumu()
    baglan()
  }

  func bitir() {
    aktif = false
    kayitIptal(); susKendin(); gidenSesiBirak()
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

  /// "Gönder" düğmesi (dinlerken): konuşmanın bittiği algılanmasa da o ana kadar kaydedileni hemen yollar.
  func simdiGonder() {
    NSLog("[PasamArac] simdiGonder kayit=\(kaydedici != nil)")
    guard kaydedici != nil else { return }
    konustuMu = true
    kayitBitir()
  }

  /// Sohbet listesini servisten tazeler (cevap "sohbetler" mesajıyla gelir).
  func sohbetleriIste() { gonder(["tip": "sohbetler"]) }

  /// Listeden seçilen sohbete geçer (oturum nil/boş: yeni sohbet) ve hemen dinlemeye başlar.
  func sohbeteGec(_ oturum: String?) {
    guard aktif else { return }
    sonrakiTurDinle = false
    kayitIptal(); susKendin(); gidenSesiBirak()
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
    gidenSesiBirak()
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
    gonder(["tip": "arac", "acik": true, "oturum": aracOturumu])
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
      if gidenSes != nil, kaydedici == nil { durum = "dusunuyor"; sesGonder() }   // onaysız kalan kayıt yeniden
    }
    switch tip {
    case "alindi":
      guard let id = m["id"] as? String, let g = gidenSes, g.id == id else { break }
      onayBekci?.cancel(); onayBekci = nil
      let sonuc = m["sonuc"] as? String ?? "alindi"
      NSLog("[PasamArac] onay \(sonuc) deneme=\(g.deneme)")
      if sonuc == "alinamadi" || sonuc == "dolu" {
        // servis o an alamıyor (başka kaydı yazıya çeviriyor vb.): biraz sonra yeniden dene
        onayBekci = Task { @MainActor [weak self] in
          try? await Task.sleep(nanoseconds: 2_000_000_000)
          guard let self, !Task.isCancelled, self.gidenSes?.id == id else { return }
          self.yenidenGonder(baglantiyiYenile: false)
        }
      } else {
        gidenSes = nil
        // servis hemen ardından "yaziya_ceviriyor" yollar; o gelene dek eski "bekliyor" ile yeniden dinlemeye geçilmesin
        if servisDurumu == "bekliyor" || servisDurumu == "konusuyor" { servisDurumu = "yaziya_ceviriyor" }
      }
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
    case "bitti":
      // servis cevabın karşılık bekleyip beklemediğini söyler (soru / seçenek): bekliyorsa cevap bitince dinle,
      // beklemiyorsa "Konuş" düğmesine dön. Alan yoksa (eski servis) eski davranış: dinle.
      if let bekleniyor = m["cevap_bekleniyor"] as? Bool, !bekleniyor { sonrakiTurDinle = false }
    case "arac_dinle":
      // servisin kendiliğinden sorduğu soru (CarPlay'e binince "günün özetini geçeyim mi?"): cevap bitince dinle
      if kaydedici == nil { sonrakiTurDinle = true }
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
    bekciBaslat()
    uyariCal("arac-dinliyorum") { [weak self] in self?.kaydaBasla() }
  }

  private func kaydaBasla() {
    guard aktif, bagli, kaydedici == nil else {
      // kayıt açılamadı: ekran "Dinliyorum"da kalmasın
      NSLog("[PasamArac] kaydaBasla atlandi aktif=\(aktif) bagli=\(bagli)")
      if kaydedici == nil && durum == "dinliyor" { durum = bagli ? "bekliyor" : "baglaniyor" }
      return
    }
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
    kayitBas = Date(); sonOlcum = kayitBas; sonKonusma = kayitBas
    konustuMu = false; belirsizSes = 0; sessizSure = 0; pencere = []; tepe = -120; ilkTepe = -120
    durum = "dinliyor"
    // .common kipinde: CarPlay/arayüz olayları sürerken de ölçüm aksamasın
    let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.olc() }
    }
    RunLoop.main.add(t, forMode: .common)
    olcer = t
  }

  /// Konuşma bitti algılama. Eskiden ortam gürültüsü ilk 0,5 sn'de bir kez ölçülüp sabit kalıyordu; o an
  /// "Dinliyorum" sesinin hemen ardından yankı bastırma mikrofonu kıstığı için taban fazla düşük çıkabiliyor,
  /// yol/klima sesi de "sessizlik" sayılmadığından kayıt hiç bitmiyor, ekran "Dinliyorum"da takılıyordu.
  /// Artık taban son 4 sn'den sürekli izlenir; ayrıca konuşma düzeyinde ses 3 sn gelmezse kayıt yine biter.
  private func olc() {
    guard let k = kaydedici else { return }
    let simdi = Date()
    sonOlcum = simdi
    k.updateMeters()
    let db = min(max(k.averagePower(forChannel: 0), -120), 0)
    let gecen = simdi.timeIntervalSince(kayitBas)
    if gecen < 0.3 { return }                                    // kayıt açılışı
    if gecen < 1.0 {
      // ilk an: yankı bastırma mikrofonu kısabilir, tabana katma; yalnız erken konuşma için sakla
      ilkTepe = max(ilkTepe, db); sonKonusma = simdi
      return
    }
    pencere.append(db)
    if pencere.count > 40 { pencere.removeFirst(pencere.count - 40) }
    let sirali = pencere.sorted()
    let taban = min(max(sirali[sirali.count / 10], -70), -25)   // ortam gürültüsü: son 4 sn'nin alt %10'u
    if !konustuMu, gecen < 3, ilkTepe > taban + 12 {
      // kayıt açılır açılmaz konuşmaya başlamış ("Evet" gibi kısa cevaplar)
      NSLog("[PasamArac] erken konusma ilkTepe=\(ilkTepe) taban=\(taban)")
      konustuMu = true; tepe = ilkTepe; sonKonusma = simdi
    }
    // tepeye yakın ses de konuşmadır: aralıksız konuşmada taban konuşma düzeyine çıksa bile
    let konusma = db > taban + 9 || (konustuMu && db > tepe - 10)
    if konusma {
      if !konustuMu { NSLog("[PasamArac] konusma basladi db=\(db) taban=\(taban)") }
      konustuMu = true; sonKonusma = simdi; tepe = max(tepe, db)
    } else if db > taban + 7 {
      belirsizSes += 1
    }
    if !konustuMu {
      if gecen > 8 {
        // kimse konuşmadı: sessiz beklemeye dön; belirsiz bir ses olduysa "anlayamadım" de
        NSLog("[PasamArac] 8 sn konusma yok taban=\(taban) belirsiz=\(belirsizSes)")
        let belirsiz = belirsizSes >= 4   // en az ~0,4 sn anlaşılmayan ses
        kayitIptal()
        if belirsiz { sonrakiTurDinle = false; oku("Seni anlayamadım patron, Konuş'a basıp tekrar söyle.") }
        else { durum = bagli ? "bekliyor" : "baglaniyor" }
      }
      return
    }
    let sessiz = !konusma && (db < taban + 5 || db < tepe - 20)
    sessizSure = sessiz ? sessizSure + 0.1 : 0
    let konusmasiz = simdi.timeIntervalSince(sonKonusma)
    if sessizSure >= 1.0 || konusmasiz >= 3 || gecen > 45 {   // 1,4 → 1,0 (canlı ses adım 4, benzetimle)
      NSLog("[PasamArac] kayit bitti sessiz=\(sessizSure) konusmasiz=\(konusmasiz) gecen=\(gecen) taban=\(taban) tepe=\(tepe)")
      kayitBitir()
    }
  }

  // MARK: bekçi: hangi aksaklık olursa olsun "Dinliyorum"da sonsuza dek kalınmaz
  private func bekciBaslat() {
    bekci?.cancel()
    bekci = Task { @MainActor [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(nanoseconds: 500_000_000)
        guard let self, !Task.isCancelled, self.bekciKontrol() else { return }
      }
    }
  }

  /// false: dinleme bitti, bekçi durabilir.
  private func bekciKontrol() -> Bool {
    guard aktif, durum == "dinliyor" else { return false }
    let simdi = Date()
    if let u = uyariCalici {
      // Dinleme zili ~0,4 sn sürer; bitti haberi gelmediyse (ses kesintisi, yol değişimi) kayda geç
      let sure = simdi.timeIntervalSince(uyariBas)
      if sure > 4 || (!u.isPlaying && sure > 1.5) {
        NSLog("[PasamArac] bekci: uyari sesi takildi (\(sure) sn)")
        u.stop(); uyariBitti()
      }
      return true
    }
    guard let k = kaydedici else {
      NSLog("[PasamArac] bekci: dinliyor ama kayit yok")
      durum = bagli ? "bekliyor" : "baglaniyor"
      return false
    }
    if !k.isRecording {
      // kesinti (arama, Siri) kaydı durdurdu: elde ne varsa gönder
      NSLog("[PasamArac] bekci: kayit durmus")
      kayitBitir()
      return false
    }
    if simdi.timeIntervalSince(sonOlcum) > 1 { NSLog("[PasamArac] bekci: olcer islemiyor"); olc() }
    if kaydedici != nil && simdi.timeIntervalSince(kayitBas) > 50 { kayitBitir() }
    return durum == "dinliyor"
  }

  private func kayitBitir() {
    guard let k = kaydedici else { return }
    olcer?.invalidate(); olcer = nil
    bekci?.cancel(); bekci = nil
    k.stop(); kaydedici = nil
    guard konustuMu, let veri = try? Data(contentsOf: k.url), !veri.isEmpty else {
      durum = bagli ? "bekliyor" : "baglaniyor"; return
    }
    sonrakiTurDinle = true
    durum = "dusunuyor"
    gidenSes = (UUID().uuidString, veri, 0)
    sesGonder()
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
    uyariBas = Date()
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
    bekci?.cancel(); bekci = nil
    olcer?.invalidate(); olcer = nil
    kaydedici?.stop(); kaydedici?.deleteRecording(); kaydedici = nil
  }

  // MARK: kaydı servise ulaştırma (onaylı)
  private func sesGonder() {
    guard let g = gidenSes else { return }
    let id = g.id
    NSLog("[PasamArac] ses_kaydi gonderiliyor deneme=\(g.deneme) bayt=\(g.veri.count)")
    gonder(["tip": "ses_kaydi", "id": id, "veri": g.veri.base64EncodedString(), "bicim": "m4a", "kaynak": "carplay"])
    onayBekci?.cancel()
    onayBekci = Task { @MainActor [weak self] in
      try? await Task.sleep(nanoseconds: 10_000_000_000)
      guard let self, !Task.isCancelled, self.gidenSes?.id == id else { return }
      NSLog("[PasamArac] onay gelmedi: baglanti yenileniyor")
      self.yenidenGonder(baglantiyiYenile: true)
    }
  }

  /// Onay gelmedi (yarı açık bağlantı) ya da servis o an alamadı: en çok 3 kez yeniden dener, sonra söyler.
  private func yenidenGonder(baglantiyiYenile: Bool) {
    guard var g = gidenSes else { return }
    g.deneme += 1
    gidenSes = g
    if g.deneme > 3 {
      gidenSesiBirak()
      sonrakiTurDinle = false
      if kaydedici == nil { susKendin(); oku("Patron, mesajını iletemedim. Konuş'a basıp tekrar söyler misin?") }
      return
    }
    if baglantiyiYenile {
      // eski soketi bırak; yeni bağlantı ilk mesajı alınca kayıt yeniden yollanır (servis aynı kimliği iki kez işlemez)
      ws?.cancel(with: .goingAway, reason: nil); ws = nil; bagli = false
      baglan()
    } else {
      sesGonder()
    }
  }

  private func gidenSesiBirak() {
    onayBekci?.cancel(); onayBekci = nil
    gidenSes = nil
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
    // kayıt servise ulaştığı onaylanmadan "bekliyor" (eski durum) görüp yeniden dinlemeye geçme
    if gidenSes != nil { durum = "dusunuyor"; return }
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
      // eski (bekçinin durdurduğu) bir uyarı sesinin geç gelen haberi kuyruğu karıştırmasın
      if player === self.uyariCalici { self.uyariBitti() } else if player === self.calici { self.siradakiniCal() }
    }
  }

  nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
    Task { @MainActor in self.gonder(["tip": "konusma_bitti"]); self.bittiMi() }
  }
}
