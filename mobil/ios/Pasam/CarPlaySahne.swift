// CarPlay ekranı: Apple'ın sesli asistan uygulamaları için ayırdığı şablon (CPVoiceControlTemplate).
// Açılınca hemen dinlemeye başlar; durum değiştikçe Paşam'ın kafası (hareketli resim) ve yazı değişir.
// Ses akışı PasamArac'ta. Bu sahne yalnız "CarPlay Voice-Based Conversation" izni (entitlement) olan
// uygulamalarda açılır.
import CarPlay
import UIKit

@objc(CarPlaySahne)
final class CarPlaySahne: UIResponder, CPTemplateApplicationSceneDelegate {
  private var arayuz: CPInterfaceController?
  private var sablon: CPVoiceControlTemplate?

  private static let durumlar: [(String, [String])] = [
    ("baglaniyor", ["Bağlanıyor"]),
    ("dinliyor", ["Dinliyorum"]),
    ("dusunuyor", ["Düşünüyorum"]),
    ("konusuyor", ["Konuşuyorum"]),
    ("bekliyor", ["Hazırım"]),
  ]

  func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                didConnect interfaceController: CPInterfaceController) {
    arayuz = interfaceController
    var ekran = templateApplicationScene.carWindow.bounds.size
    if ekran.width < 100 { ekran = templateApplicationScene.carWindow.screen.bounds.size }
    if ekran.width < 100 { ekran = CGSize(width: 800, height: 480) }
    NSLog("[PasamArac] arac ekrani: \(ekran.width)x\(ekran.height)")
    let bas = Date()
    let durumlar = Self.durumlar.map { (kimlik, yazilar) -> CPVoiceControlState in
      let d: CPVoiceControlState
      if #available(iOS 27.0, *) {
        d = CPVoiceControlState(identifier: kimlik, titleVariants: yazilar, image: CarPlayKafa.hazirAnimasyon(kimlik),
                                backgroundImage: CarPlayKafa.hazirArkaPlan(kimlik, boyut: ekran), repeats: true)
      } else {
        d = CPVoiceControlState(identifier: kimlik, titleVariants: yazilar, image: CarPlayKafa.hazirAnimasyon(kimlik), repeats: true)
      }
      if #available(iOS 26.4, *) { d.actionButtons = dugmeler(kimlik) }
      return d
    }
    NSLog("[PasamArac] resimler \(Date().timeIntervalSince(bas)) sn")
    let s = CPVoiceControlTemplate(voiceControlStates: durumlar)
    sablon = s
    interfaceController.setRootTemplate(s, animated: false) { _, _ in
      Task { @MainActor in
        PasamArac.ortak.durumDegisti = { [weak self] d in self?.sablon?.activateVoiceControlState(withIdentifier: d) }
        PasamArac.ortak.basla()
      }
    }
  }

  func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                didDisconnectInterfaceController interfaceController: CPInterfaceController) {
    Task { @MainActor in
      PasamArac.ortak.durumDegisti = nil
      PasamArac.ortak.bitir()
    }
    arayuz = nil; sablon = nil
  }

  @available(iOS 26.4, *)
  /// CarPlay bu şablonda en çok 2 düğme gösteriyor: beklerken [Konuş, Sohbetler], dinlerken [Dur, Gönder],
  /// düşünürken/konuşurken [Dur, Sohbetler] (Dur: dinlemeyi ya da Paşam'ın cevabını keser, Mac'teki Paşam'ın durdurma tuşu gibi).
  private func dugmeler(_ durum: String) -> [CPButton] {
    let mesgul = ["dinliyor", "dusunuyor", "konusuyor"].contains(durum)
    let konus: CPButton
    if mesgul {
      konus = CPButton(image: CarPlayKafa.simge("stop.fill", renk: UIColor(red: 1, green: 0.27, blue: 0.23, alpha: 1))) { _ in Task { @MainActor in PasamArac.ortak.dur() } }
      konus.title = "Dur"
    } else {
      konus = CPButton(image: CarPlayKafa.simge("mic.fill")) { _ in Task { @MainActor in PasamArac.ortak.konus() } }
      konus.title = "Konuş"
    }
    if durum == "dinliyor" {
      // dinlerken: konuşmanın bittiği algılanmasa da elle gönderilebilsin
      let gonder = CPButton(image: CarPlayKafa.simge("paperplane.fill")) { _ in Task { @MainActor in PasamArac.ortak.simdiGonder() } }
      gonder.title = "Gönder"
      return [konus, gonder]
    }
    let liste = CPButton(image: CarPlayKafa.simge("list.bullet")) { [weak self] _ in
      Task { @MainActor in self?.sohbetListesiniAc() }
    }
    liste.title = "Sohbetler"
    return [konus, liste]
  }

  // MARK: sohbet listesi (hangi Paşam sohbetiyle konuşulacağı seçilir)
  private var listeSablonu: CPListTemplate?

  @MainActor private func sohbetListesiniAc() {
    let t = CPListTemplate(title: "Sohbetler", sections: listeBolumleri())
    listeSablonu = t
    PasamArac.ortak.sohbetlerDegisti = { [weak self] in
      guard let self, let t = self.listeSablonu else { return }
      t.updateSections(self.listeBolumleri())
    }
    PasamArac.ortak.sohbetleriIste()
    arayuz?.pushTemplate(t, animated: true) { _, _ in }
  }

  @MainActor private func listeBolumleri() -> [CPListSection] {
    let yeni = CPListItem(text: "Yeni sohbet", detailText: nil, image: CarPlayKafa.simge("plus.bubble"))
    yeni.handler = { [weak self] _, bitti in
      Task { @MainActor in self?.sohbetSecildi(nil) }
      bitti()
    }
    let zamanci = RelativeDateTimeFormatter()
    zamanci.locale = Locale(identifier: "tr_TR"); zamanci.unitsStyle = .short
    let sinir = max(1, Int(CPListTemplate.maximumItemCount) - 1)
    let ogeler: [CPListItem] = PasamArac.ortak.sohbetler.prefix(sinir).map { s in
      let oturum = s["oturum"] as? String ?? ""
      let baslik = (s["baslik"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Sohbet"
      let acik = s["acik"] as? Bool ?? false
      var ayrinti: String
      if acik { ayrinti = "Şu an açık" }
      else if let z = s["zaman"] as? Double, z > 0 {
        ayrinti = zamanci.localizedString(for: Date(timeIntervalSince1970: z), relativeTo: Date())
      } else { ayrinti = "" }
      if s["okunmamis"] as? Bool == true { ayrinti = "Yeni cevap · " + ayrinti }
      if s["calisiyor"] as? Bool == true { ayrinti = "Çalışıyor · " + ayrinti }
      let o = CPListItem(text: baslik, detailText: ayrinti.isEmpty ? nil : ayrinti)
      if acik { o.accessoryType = .none; o.isPlaying = true }
      o.handler = { [weak self] _, bitti in
        Task { @MainActor in self?.sohbetSecildi(acik ? "" : oturum, zatenAcik: acik) }
        bitti()
      }
      return o
    }
    return [CPListSection(items: [yeni] + ogeler)]
  }

  @MainActor private func sohbetSecildi(_ oturum: String?, zatenAcik: Bool = false) {
    PasamArac.ortak.sohbetlerDegisti = nil
    listeSablonu = nil
    arayuz?.popToRootTemplate(animated: true) { _, _ in }
    if zatenAcik { PasamArac.ortak.konus() } else { PasamArac.ortak.sohbeteGec(oturum) }
  }
}
