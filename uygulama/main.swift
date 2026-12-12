// Paşam — çentik/pencere arayüzü. Arka plandaki servise (servis/pasam.py, ws://127.0.0.1:47800) bağlanır,
// yoksa kendisi başlatır. Robot kafası SceneKit ile çiziliyor.
import AppKit
import SwiftUI
import SceneKit
import Combine
import UniformTypeIdentifiers

/// Paşam'ın kurulum yeri (kur.sh: PASAM_EV). Geliştirirken PASAM_KOK ortam değişkeniyle değiştirilebilir.
let PASAM: URL = {
    if let k = ProcessInfo.processInfo.environment["PASAM_KOK"], !k.isEmpty { return URL(fileURLWithPath: k) }
    return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Pasam")
}()
let PENCERE = CGSize(width: 240, height: 262)
let SOHBET = CGSize(width: 330, height: 400)

enum Mod { case pencere, centik }

/// Ajanlar listesindeki bir ajan (servis: ajan_kayit.ozet_liste). Tek sohbet var; sohbet listesi yok.
struct AjanOzet: Identifiable, Equatable {
    var id: String          // ajanın en son çalışmasının kimliği
    var ad: String
    var klasor: String
    var aktif: Bool
    var son: Double         // son kullanım
    var konu: String
    var ozet: String        // son görevin sonuç özeti
    var adVerildi: Bool
    var arsiv: Bool
    var kilitli: Bool
    var modelEfor: String

    init?(_ d: [String: Any]) {
        guard let id = d["id"] as? String else { return nil }
        self.id = id
        modelEfor = d["model_efor"] as? String ?? ""
        ad = d["ad"] as? String ?? "ajan"
        klasor = d["klasor"] as? String ?? ""
        aktif = d["aktif"] as? Bool ?? false
        son = d["son"] as? Double ?? (d["son"] as? Int).map(Double.init) ?? 0
        konu = d["konu"] as? String ?? ""
        ozet = d["ozet"] as? String ?? ""
        adVerildi = d["ad_verildi"] as? Bool ?? false
        arsiv = d["arsiv"] as? Bool ?? false
        kilitli = d["kilitli"] as? Bool ?? false
    }
}

struct Mesaj: Identifiable {
    let id = UUID()
    var tur: String   // ben | o | bilgi | hata | medya
    var metin: String
    var medya: MedyaOge? = nil   // tur == "medya": resim/video/ses/dosya (medya.swift)
    var secenek: [SecenekGrup] = []   // Paşam'ın [[SECENEK]] soruları: her soru ayrı grup, bu balonun altında
}

/// Seçenekli soru grubu (telefondaki gibi): cevap doluysa cevaplanmış, düğmeler işaretli ve kapalı
struct SecenekGrup {
    var soru: String
    var secenekler: [String]
    var cevap: String? = nil
    init(soru: String, secenekler: [String], cevap: String? = nil) { self.soru = soru; self.secenekler = secenekler; self.cevap = cevap }
    init?(_ d: [String: Any]) {
        guard let l = d["secenekler"] as? [String], !l.isEmpty else { return nil }
        soru = d["soru"] as? String ?? ""; secenekler = l
        cevap = (d["cevap"] as? String).flatMap { $0.isEmpty ? nil : $0 }
    }
}

func sadeMetin(_ t: String) -> String {
    t.replacingOccurrences(of: "[*_`#>]+", with: "", options: .regularExpression)
        .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines).lowercased(with: Locale(identifier: "tr_TR"))
}

/// serviste sırada bekleyen kullanıcı mesajı (Paşam meşgulken gönderildi)
struct SiraOge: Identifiable, Equatable {
    let id: String
    var metin: String
    var kaynak: String   // telefon | carplay | mac
}

func durumRengi(_ d: String) -> NSColor {
    switch d {
    case "dinliyor": return NSColor(calibratedRed: 0.25, green: 0.85, blue: 1.0, alpha: 1)
    case "dusunuyor", "yaziya_ceviriyor": return NSColor(calibratedRed: 1.0, green: 0.78, blue: 0.15, alpha: 1)
    case "konusuyor": return NSColor(calibratedRed: 1.0, green: 0.30, blue: 0.12, alpha: 1)
    case "baglaniyor": return NSColor(calibratedWhite: 0.55, alpha: 1)
    default: return NSColor(calibratedRed: 1.0, green: 0.45, blue: 0.12, alpha: 1)
    }
}

// MARK: - Model + servis bağlantısı
@MainActor final class Model: ObservableObject {
    @Published var durum = "baglaniyor"
    @Published var seviye: CGFloat = 0
    @Published var bilgi = ""
    @Published var mesajlar: [Mesaj] = []
    @Published var mod: Mod = .pencere
    @Published var hover = false
    @Published var ekranKontrol = false   // Paşam/ajan ekranı fareyle yönetiyor: çentiğe küçülür, sade kalır
    @Published var sohbetAcik = false
    @Published var okunmamisOturumlar: [OkunmamisOturum] = []   // buton çubuğunun altındaki bağlantılar
    @Published var okunmamisYazi = ""
    @Published var islem = false    // servis: Paşam iş yapıyor (ses beklemesi hariç); küçük durdur yalnız bunda görünür
    @Published var sessiz = false   // sessiz kip: Paşam bu Mac'te konuşmaz, yalnız yazar
    @Published var ozetleniyor = Set<String>()   // özeti beklenen oturum başlıkları  // okunmamış Claude oturumları (çubukta gösterilir)
    @Published var disarida = false   // robot bedeniyle ekranda geziyor
    @Published var ajanlar: [String] = []          // arka planda çalışan ajanların adları
    @Published var faz = "bekliyor"                // servisin anlık fazı (sohbetin altındaki durum satırı)
    @Published var fazYazi = "Hazır"
    @Published var secimler: [UUID: [Int: String]] = [:]   // çok sorulu mesajda henüz gönderilmemiş seçimler
    var benimYanitlar = Set<String>()                      // bu Mac'in gönderdiği seçenek cevapları (yankısı atlanır)
    @Published var sira: [SiraOge] = []            // meşgulken gönderilip serviste sırada bekleyen mesajlar
    @Published var ajanListesi: [AjanOzet] = []    // tüm ajanlar (çalışan + biten), arşivdekiler hariç
    @Published var arsivdekiler: [AjanOzet] = []
    @Published var ajanlarAcik = false
    @Published var okunanId: String? = nil       // "sesli oku" ile okunan mesaj
    @Published var kotaYuzde: Int? = nil          // haftalık kullanım %
    @Published var kotaSifirlanma: Double? = nil
    @Published var medyaAcik = false             // sohbet panelinde Medya arşivi
    @Published var medyaListesi: [MedyaOge]? = nil
    @Published var ekler: [GidenEk] = []         // yüklenen, bir sonraki mesajla gidecek dosyalar
    var centikYuksekligi: CGFloat = 32
    var baglantiKoptu: () -> Void = {}
    var surukleniyor: () -> Void = {}
    var suruklemeBitti: () -> Void = {}

    private var ws: URLSessionWebSocketTask?
    private var cevapIndeks: Int?
    private var cevapOfset = 0
    private var sonCevap = ""
    private var bilgiSilme: DispatchWorkItem?

    var renk: Color { Color(nsColor: durumRengi(durum)) }
    var mesgul: Bool { ["dinliyor", "yaziya_ceviriyor", "dusunuyor", "konusuyor"].contains(durum) }

    var durumYazisi: String {
        if !bilgi.isEmpty { return bilgi }
        switch durum {
        case "baglaniyor": return "Uyanıyor…"
        case "dinliyor": return "Dinliyorum"
        case "yaziya_ceviriyor", "dusunuyor": return "Düşünüyorum"
        case "konusuyor": return "Konuşuyor"
        default: return "Tıkla, konuş"
        }
    }

    func baglan() {
        let t = URLSession.shared.webSocketTask(with: URL(string: "ws://127.0.0.1:47800")!)
        t.maximumMessageSize = 16 << 20
        ws = t
        t.resume()
        dinle(t)
    }

    private func dinle(_ t: URLSessionWebSocketTask) {
        t.receive { [weak self] sonuc in
            Task { @MainActor in
                guard let self, self.ws === t else { return }
                switch sonuc {
                case .success(let m):
                    if case .string(let s) = m { self.isle(s) }
                    self.dinle(t)
                case .failure:
                    self.durum = "baglaniyor"
                    self.faz = "bekliyor"; self.fazYazi = "Hazır"
                    self.baglantiKoptu()
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    self.baglan()
                }
            }
        }
    }

    private func isle(_ s: String) {
        guard let d = s.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
              let tip = o["tip"] as? String else { return }
        switch tip {
        case "durum":
            durum = o["durum"] as? String ?? durum
            if durum == "dinliyor" { bilgiGoster("") }
        case "kota":
            if let y = o["haftalik"] as? Int { kotaYuzde = y } else if let y = o["haftalik"] as? Double { kotaYuzde = Int(y) }
            kotaSifirlanma = o["sifirlanma"] as? Double ?? (o["sifirlanma"] as? Int).map(Double.init)
        case "islem":
            islem = o["acik"] as? Bool ?? false
        case "faz":
            faz = o["faz"] as? String ?? "bekliyor"
            fazYazi = o["metin"] as? String ?? ""
        case "sessiz":
            sessiz = o["acik"] as? Bool ?? false
        case "okuma_bitti":
            if okunanId == (o["id"] as? String) { okunanId = nil }
        case "seviye":
            seviye = CGFloat(o["deger"] as? Double ?? 0)
        case "secenekler":
            // her soru ayrı grup, sorunun geçtiği balona yerleşir; boş liste (eski uygulamalar için) düğmeleri silmez
            var gr = (o["gruplar"] as? [[String: Any]] ?? []).compactMap(SecenekGrup.init)
            if gr.isEmpty, o["gruplar"] == nil, let l = o["secenekler"] as? [String], !l.isEmpty { gr = [SecenekGrup(soru: "", secenekler: l)] }
            if !gr.isEmpty { gruplariYerlestir(gr) }
        case "secenek_cevap":
            if let k = o["kimlik"] as? String, benimYanitlar.contains(k) { break }
            for y in o["yanitlar"] as? [[String: Any]] ?? [] {
                secenekIsaretle(soru: y["soru"] as? String ?? "", cevap: y["cevap"] as? String ?? "", mesaj: y["mesaj"] as? String ?? "")
            }
        case "sira":
            sira = (o["liste"] as? [[String: Any]] ?? []).compactMap { x in
                guard let id = x["id"] as? String else { return nil }
                return SiraOge(id: id, metin: x["metin"] as? String ?? "", kaynak: x["kaynak"] as? String ?? "")
            }
        case "kullanici":
            // seçenek düğmesi cevabı (gizli: true): Paşam'a gider ama sohbette balon olmaz
            if (o["gizli"] as? Bool) != true { mesajlar.append(Mesaj(tur: "ben", metin: o["metin"] as? String ?? "")) }
            cevapIndeks = nil; cevapOfset = 0; sonCevap = ""
        case "cevap":
            let tam = o["metin"] as? String ?? ""
            sonCevap = tam
            let parca = String(tam.dropFirst(cevapOfset)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !parca.isEmpty else { return }
            if let i = cevapIndeks, i < mesajlar.count { mesajlar[i].metin = parca }
            else { mesajlar.append(Mesaj(tur: "o", metin: parca)); cevapIndeks = mesajlar.count - 1 }
        case "bilgi":
            let m = o["metin"] as? String ?? ""
            bilgiGoster(m)
            mesajlar.append(Mesaj(tur: "bilgi", metin: m))
            // araç kullanımı araya girdi: sonraki cevap metni yeni balonda başlasın
            cevapIndeks = nil; cevapOfset = sonCevap.count
        case "bitti":
            cevapIndeks = nil; cevapOfset = 0; sonCevap = ""
        case "gecmis":
            // servis açılınca kayıtlı sohbeti gönderir: Paşam kapanıp açılsa da konuşmalar ekranda kalır
            let liste = (o["mesajlar"] as? [[String: Any]] ?? []).map { x -> Mesaj in
                let tur = x["tur"] as? String ?? "o"
                if tur == "medya", let oge = MedyaOge(x["medya"] as? [String: Any]) {
                    return Mesaj(tur: "medya", metin: x["metin"] as? String ?? "", medya: oge)
                }
                return Mesaj(tur: tur == "medya" ? "o" : tur, metin: x["metin"] as? String ?? "",
                             secenek: (x["secenekler"] as? [[String: Any]] ?? []).compactMap(SecenekGrup.init))
            }
            mesajlar = liste; cevapIndeks = nil; cevapOfset = 0; sonCevap = ""; secimler = [:]
        case "medya":
            // sohbette resim/video/ses/dosya balonu (telefondaki gibi); arşiv açıksa en üste eklenir
            if let oge = MedyaOge(o["oge"] as? [String: Any]) {
                mesajlar.append(Mesaj(tur: "medya", metin: "📎 \(oge.ad)", medya: oge))
                if let l = medyaListesi { medyaListesi = [oge] + l.filter { $0.id != oge.id } }
            }
        case "medya_listesi":
            medyaListesi = (o["liste"] as? [[String: Any]] ?? []).compactMap { MedyaOge($0) }
        case "ajanlar":
            ajanlar = o["adlar"] as? [String] ?? []
        case "ajan_listesi":
            ajanListesi = (o["liste"] as? [[String: Any]] ?? []).compactMap(AjanOzet.init)
            arsivdekiler = (o["arsivdekiler"] as? [[String: Any]] ?? []).compactMap(AjanOzet.init)
        case "ortam":
            bilgiGoster(o["metin"] as? String ?? "")
        case "ortam_yorum":
            let y = o["metin"] as? String ?? ""
            mesajlar.append(Mesaj(tur: "o", metin: y))
            bilgiGoster(y)
        case "ozet":
            let b = o["baslik"] as? String ?? "Oturum", y = o["metin"] as? String ?? ""
            ozetleniyor.remove(b)
            mesajlar.append(Mesaj(tur: "o", metin: "📋 \(b): \(y)"))
            bilgiGoster(y)
            sohbetAcik = true
        case "hata":
            ozetleniyor.removeAll()
            mesajlar.append(Mesaj(tur: "hata", metin: o["metin"] as? String ?? ""))
        default: break
        }
    }

    func bilgiGoster(_ m: String) {
        bilgi = m
        bilgiSilme?.cancel()
        guard !m.isEmpty else { return }
        let is_ = DispatchWorkItem { [weak self] in self?.bilgi = "" }
        bilgiSilme = is_
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: is_)
    }

    func gonder(_ d: [String: Any]) {
        guard let veri = try? JSONSerialization.data(withJSONObject: d),
              let s = String(data: veri, encoding: .utf8) else { return }
        ws?.send(.string(s)) { _ in }
    }

    func mikrofon() {
        dokunmaSesi.sustur()
        if durum == "dinliyor" { gonder(["tip": "dinle_bitir"]) }
        else if durum == "dusunuyor" || durum == "yaziya_ceviriyor" { bilgiGoster("Daha bitirmedim patron, bekle ya da iptal et.") }
        else { gonder(["tip": "dinle_basla"]) }
    }
    func iptal() { okunanId = nil; gonder(["tip": "iptal"]) }
    /// yalnız işi durdurur (cevap üretimi / araç); ses bundan bağımsız, onu mesajın hoparlör düğmesi keser
    func islemiDurdur() { gonder(["tip": "iptal", "sadece_islem": true]) }
    func sesAcKapa() { sessiz.toggle(); gonder(["tip": "sessiz", "acik": sessiz]) }
    /// mesajın yanındaki hoparlör: basınca okur, tekrar basınca durdurur
    /// Paşam cevabı sesli okurken (ya da sesi hazırlanırken) son cevabın düğmesi de durdur olur
    func okuyor(_ s: Mesaj) -> Bool {
        let id = s.id.uuidString
        if okunanId == id { return true }
        return okunanId == nil && durum == "konusuyor" && !sessiz && mesajlar.last(where: { $0.tur == "o" })?.id == s.id
    }
    func sesliOku(_ s: Mesaj) {
        let id = s.id.uuidString
        if okuyor(s) { okunanId = nil; gonder(["tip": "sesli_oku_dur"]); return }
        okunanId = id
        gonder(["tip": "sesli_oku", "metin": s.metin, "id": id])
    }
    var dokunuldu: () -> Void = {}
    /// kafaya dokunma tepkileri: paketteki hazır sesler, servise gitmeden anında çalar (dokunma.swift)
    let dokunmaSesi = DokunmaSesi()
    /// kafaya tıklandı: irkilir ve sıradaki huysuz tepkiyi söyler (sessiz kipte yalnız yazar)
    func dokun() {
        dokunuldu()
        if durum == "bekliyor" {
            dokunmaSesi.seviye = { [weak self] s in self?.seviye = s }
            let t = dokunmaSesi.dokun(sesli: !sessiz)
            if !t.isEmpty { bilgiGoster(t) }
        }
        // servis artık söylemez; yalnız o an süren ortam konuşmasını keser
        gonder(["tip": "dokun", "yerel": true])
    }
    /// meşgulken de gönderilir: servis mesajı sıraya alır, sırası gelince sorar
    func yaz(_ metin: String) { gonder(["tip": "yaz", "metin": metin, "kaynak": "mac"]) }
    /// ekli mesaj: dosyalar önceden /medya/yukle ile yüklenir, kimlikleri "ekler" ile gider (telefonla aynı)
    func yaz(_ metin: String, ekler ids: [String]) {
        if ids.isEmpty { yaz(metin); return }
        gonder(["tip": "yaz", "metin": metin, "kaynak": "mac", "ekler": ids])
    }
    var eklerHazir: Bool { !ekler.isEmpty && ekler.allSatisfy { $0.oge != nil || $0.hata } && ekler.contains { $0.oge != nil } }
    var eklerYukleniyor: Bool { ekler.contains { $0.oge == nil && !$0.hata } }
    func ekYukle(_ dosya: URL) {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dosya.path, isDirectory: &isDir), !isDir.boolValue else {
            bilgiGoster("Klasör gönderilemez, dosya seç."); return
        }
        let e = GidenEk(dosya: dosya)
        ekler.append(e)
        Task { @MainActor in
            do {
                let oge = try await MedyaAg.yukle(dosya)
                if let i = ekler.firstIndex(where: { $0.id == e.id }) { ekler[i].oge = oge }
            } catch {
                if let i = ekler.firstIndex(where: { $0.id == e.id }) { ekler[i].hata = true }
                bilgiGoster("Yüklenemedi: \(dosya.lastPathComponent)")
            }
        }
    }
    func medyaArsiviAc() {
        medyaAcik.toggle()
        if medyaAcik { ajanlarAcik = false; gonder(["tip": "medya_listesi"]) }
    }
    func medyaSil(_ id: String) {
        medyaListesi?.removeAll { $0.id == id }
        gonder(["tip": "medya_sil", "id": id])
    }
    func siraIptal(_ id: String) { sira.removeAll { $0.id == id }; gonder(["tip": "sira_iptal", "id": id]) }
    /// seçenek gruplarını son kullanıcı mesajından sonraki Paşam balonlarına yerleştir (soru geçen balona, yoksa sonuncusuna)
    func gruplariYerlestir(_ gruplar: [SecenekGrup]) {
        let bas = (mesajlar.lastIndex { $0.tur == "ben" } ?? -1) + 1
        var adaylar = mesajlar.indices.filter { $0 >= bas && mesajlar[$0].tur == "o" }
        if adaylar.isEmpty, let son = mesajlar.lastIndex(where: { $0.tur == "o" }) { adaylar = [son] }
        guard let sonAday = adaylar.last else { return }
        for g in gruplar {
            let soru = sadeMetin(g.soru)
            if adaylar.contains(where: { i in mesajlar[i].secenek.contains { sadeMetin($0.soru) == soru && $0.secenekler == g.secenekler } }) { continue }
            let hedef = adaylar.last { !soru.isEmpty && sadeMetin(mesajlar[$0].metin).contains(soru) } ?? sonAday
            mesajlar[hedef].secenek.append(SecenekGrup(soru: g.soru, secenekler: g.secenekler))
        }
    }
    func secenekIsaretle(soru: String, cevap: String, mesaj: String) {
        let s = sadeMetin(soru), b = sadeMetin(mesaj)
        let acik: (Int) -> Int? = { i in self.mesajlar[i].secenek.firstIndex { sadeMetin($0.soru) == s && $0.cevap == nil } }
        let i = mesajlar.indices.reversed().first { !b.isEmpty && sadeMetin(mesajlar[$0].metin).hasPrefix(b) && acik($0) != nil }
            ?? mesajlar.indices.reversed().first { acik($0) != nil }
        if let i, let gi = acik(i) { mesajlar[i].secenek[gi].cevap = cevap }
    }
    /// tek açık soruda dokununca gider; çok soruda hepsi seçilince cevaplar "soru → cevap" biçiminde birlikte gider
    /// son kullanıcı mesajından sonraki (aynı tur) tüm cevaplanmamış seçenek grupları: tek mesajda birlikte cevaplanır
    func turAcik() -> [(UUID, Int)] {
        let bas = (mesajlar.lastIndex { $0.tur == "ben" } ?? -1) + 1
        var l: [(UUID, Int)] = []
        for i in mesajlar.indices where i >= bas {
            for gi in mesajlar[i].secenek.indices where mesajlar[i].secenek[gi].cevap == nil { l.append((mesajlar[i].id, gi)) }
        }
        return l
    }
    func secenekSec(_ mesajId: UUID, _ gi: Int, _ cevap: String) {
        let acik = turAcik()
        if acik.count <= 1 { secenekGonder([(mesajId, gi, cevap)]); return }
        var sec = secimler[mesajId] ?? [:]
        sec[gi] = cevap
        secimler[mesajId] = sec
        if acik.allSatisfy({ secimler[$0.0]?[$0.1] != nil }) {
            secenekGonder(acik.map { ($0.0, $0.1, secimler[$0.0]![$0.1]!) })
        }
    }
    func secenekGonder(_ yanitlar: [(UUID, Int, String)]) {
        guard !yanitlar.isEmpty else { return }
        let sonBen = mesajlar.lastIndex { $0.tur == "ben" } ?? -1
        let kisa: (String) -> String = { $0.count > 90 ? String($0.prefix(88)) + "…" : $0 }
        func soruOf(_ y: (UUID, Int, String)) -> String {
            guard let i = mesajlar.firstIndex(where: { $0.id == y.0 }), y.1 < mesajlar[i].secenek.count else { return "" }
            return mesajlar[i].secenek[y.1].soru
        }
        var tek = false
        if yanitlar.count == 1, let i = mesajlar.firstIndex(where: { $0.id == yanitlar[0].0 }) { tek = mesajlar[i].secenek.count == 1 && i > sonBen }
        let metin: String
        if tek { metin = yanitlar[0].2 }
        else {
            let satirlar = yanitlar.map { y -> String in
                let soru = soruOf(y)
                return (yanitlar.count > 1 ? "• " : "") + (soru.isEmpty ? "" : "\"\(kisa(soru))\" → ") + y.2
            }
            metin = (yanitlar.count > 1 ? "Sorularına cevaplarım:\n" : "") + satirlar.joined(separator: "\n")
        }
        let govde: [[String: String]] = yanitlar.map { y in
            let bas = mesajlar.first { $0.id == y.0 }.map { String($0.metin.prefix(80)) } ?? ""
            return ["soru": soruOf(y), "cevap": y.2, "mesaj": bas]
        }
        for y in yanitlar {
            if let i = mesajlar.firstIndex(where: { $0.id == y.0 }), y.1 < mesajlar[i].secenek.count { mesajlar[i].secenek[y.1].cevap = y.2 }
            secimler[y.0] = nil
        }
        let kimlik = UUID().uuidString
        benimYanitlar.insert(kimlik)
        gonder(["tip": "yaz", "metin": metin, "kaynak": "mac", "secenek_kimlik": kimlik, "secenek_yanit": govde])
    }
    func ajanlariYenile() { gonder(["tip": "ajan_listesi"]) }
    func ajanAdlandir(_ id: String, _ ad: String) {
        let temiz = ad.trimmingCharacters(in: .whitespacesAndNewlines)
        if let i = ajanListesi.firstIndex(where: { $0.id == id }), !temiz.isEmpty { ajanListesi[i].ad = temiz; ajanListesi[i].adVerildi = true }
        gonder(["tip": "ajan_adlandir", "id": id, "ad": temiz])
    }
    /// silme kalıcı değil: servis kaydı ajan-silinen.json'a, çıktıyı Çöp Kutusu'na taşır
    func ajanSil(_ id: String) {
        ajanListesi.removeAll { $0.id == id }; arsivdekiler.removeAll { $0.id == id }
        gonder(["tip": "ajan_sil", "id": id])
    }
    func ajanArsiv(_ id: String, _ arsiv: Bool) { gonder(["tip": "ajan_arsiv", "id": id, "arsiv": arsiv]) }
    /// kilitli ajan 2 saat sonra otomatik temizlenmez
    func ajanKilit(_ id: String, _ kilitli: Bool) {
        if let i = ajanListesi.firstIndex(where: { $0.id == id }) { ajanListesi[i].kilitli = kilitli }
        if kilitli { arsivdekiler.removeAll { $0.id == id } }
        gonder(["tip": "ajan_kilit", "id": id, "kilitli": kilitli])
    }
}

// MARK: - 3D robot kafası
final class Robot {
    let scene = SCNScene()
    let kafa = SCNNode()
    var gozler: [SCNNode] = []
    var gozYeri: [SCNVector3] = []
    var kaslar: [SCNNode] = []
    var agiz: [SCNNode] = []
    let antenTopu = SCNNode()
    var isiklar: [SCNMaterial] = []
    var yumusak: CGFloat = 0
    var kirpmaBas = -10.0, sonrakiKirpma = 2.0

    init() {
        scene.background.contents = NSColor.clear
        let kam = SCNNode()
        kam.camera = SCNCamera()
        kam.camera!.fieldOfView = 32
        kam.position = SCNVector3(0, 0.2, 5.2)
        scene.rootNode.addChildNode(kam)

        func isik(_ tur: SCNLight.LightType, _ renk: NSColor, _ guc: CGFloat, _ yer: SCNVector3) {
            let n = SCNNode(); n.light = SCNLight(); n.light!.type = tur
            n.light!.color = renk; n.light!.intensity = guc; n.position = yer
            scene.rootNode.addChildNode(n)
        }
        isik(.omni, .white, 900, SCNVector3(2.5, 3, 4))
        isik(.omni, NSColor(calibratedRed: 0.4, green: 0.6, blue: 1, alpha: 1), 500, SCNVector3(-3, 1, -1.5))
        isik(.ambient, .white, 260, SCNVector3(0, 0, 0))

        let metal = SCNMaterial()
        metal.lightingModel = .blinn
        metal.diffuse.contents = NSColor(calibratedRed: 0.27, green: 0.29, blue: 0.33, alpha: 1)
        metal.specular.contents = NSColor(white: 0.95, alpha: 1)
        metal.shininess = 0.6
        let siyah = SCNMaterial()
        siyah.lightingModel = .blinn
        siyah.diffuse.contents = NSColor(white: 0.03, alpha: 1)
        siyah.specular.contents = NSColor(white: 0.6, alpha: 1)
        siyah.shininess = 0.9

        func parlak() -> SCNMaterial {
            let m = SCNMaterial(); m.lightingModel = .constant
            m.diffuse.contents = durumRengi("bekliyor"); isiklar.append(m); return m
        }
        func kutu(_ w: CGFloat, _ h: CGFloat, _ l: CGFloat, _ r: CGFloat, _ m: SCNMaterial, _ p: SCNVector3) -> SCNNode {
            let g = SCNBox(width: w, height: h, length: l, chamferRadius: r); g.materials = [m]
            let n = SCNNode(geometry: g); n.position = p; kafa.addChildNode(n); return n
        }

        scene.rootNode.addChildNode(kafa)
        _ = kutu(1.7, 1.35, 1.3, 0.32, metal, SCNVector3(0, 0, 0))               // kafa
        _ = kutu(1.38, 0.98, 0.08, 0.22, siyah, SCNVector3(0, -0.02, 0.62))     // yüz camı
        _ = kutu(0.9, 0.08, 0.9, 0.04, metal, SCNVector3(0, 0.7, 0))            // tepe plakası
        for x in [-0.32, 0.32] as [CGFloat] {                                    // gözler
            let p = SCNVector3(x, 0.08, 0.68)
            gozler.append(kutu(0.34, 0.2, 0.03, 0.09, parlak(), p)); gozYeri.append(p)
        }
        for x in [-0.32, 0.32] as [CGFloat] {                                    // kaşlar
            kaslar.append(kutu(0.4, 0.07, 0.03, 0.03, parlak(), SCNVector3(x, 0.34, 0.68)))
        }
        for i in 0..<7 {                                                         // LED ağız
            agiz.append(kutu(0.075, 0.055, 0.03, 0.02, parlak(), SCNVector3(CGFloat(i - 3) * 0.1, -0.3, 0.68)))
        }
        for x in [-0.88, 0.88] as [CGFloat] {                                    // kulaklar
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
    var irkilme = -10.0   // kafaya tıklanınca irkilme anı
    var ek = (0.0, 0.0, 0.0)
    var anaRenk: NSColor?   // misafir robotların kendi ışık rengi (nil: duruma göre)   // gezgin skeçlerinin ek kafa açısı (yumuşatmaya dahil: titremesin)

    /// bakis: fareye doğru normalize yön (x sağ, y yukarı; -1...1). nil ise kendi kendine takılır.
    func guncelle(durum: String, seviye: CGFloat, t: Double, bakis: CGPoint? = nil) {
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        let renk = anaRenk ?? durumRengi(durum)
        for m in isiklar { m.diffuse.contents = renk }
        yumusak += (seviye - yumusak) * 0.35
        let s = Double(yumusak)

        var rx = 0.0, ry = 0.0, rz = 0.0, kasAci = 0.38, kasY = 0.0, gozO = 1.0, gozX = 0.0, gozY = 0.0
        var anten = 1.0, esneme = 0.0
        let bx = Double(bakis?.x ?? 0), by = Double(bakis?.y ?? 0)
        switch durum {
        case "dinliyor":
            rz = 0.13 + sin(t * 1.5) * 0.03; rx = -0.06 - by * 0.2; ry = bx * 0.3
            kasAci = 0.12; kasY = 0.07; gozO = 1.05 + s * 0.6
        case "dusunuyor", "yaziya_ceviriyor":
            ry = sin(t * 1.3) * 0.32; rx = -0.2 + sin(t * 0.9) * 0.05; gozX = sin(t * 2.2) * 0.06; gozY = 0.06
            kasAci = 0.25 + sin(t * 3) * 0.12; anten = 1 + 0.35 * abs(sin(t * 5))
        case "konusuyor":
            ry = sin(t * 0.8) * 0.13 + bx * 0.3; rx = s * 0.14 - 0.03 - by * 0.2; kasAci = 0.42 + s * 0.22; kasY = -s * 0.03
            gozX = bx * 0.05
        case "baglaniyor":
            rx = 0.28; ry = sin(t * 0.5) * 0.1; gozO = 0.35; kasAci = 0.05
        default:
            if bakis != nil {
                // fareyi takip: kafa ve gözler fareye döner, kaşlar şüpheli
                ry = bx * 0.6; rx = -by * 0.45; gozX = bx * 0.08; gozY = by * 0.06
                kasAci = 0.42 + 0.06 * sin(t * 2)
            } else {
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
                case 5: anten = 1 + 0.7 * e * abs(sin(jt * 14))                            // anten seğirmesi (sadece anten)
                case 6: let yon = cos(min(jt / 1.8, 1) * .pi)                            // sağa sola bakış (sıçramadan)
                        ry += e * 0.7 * yon; gozX += e * 0.09 * yon
                default: rz = e * 0.14 * sin(jt * 4.5); kasY = 0.05 * e                  // yavaşça kafa sallayıp söylenme
                }
            }
        }
        // irkilme: kafa sarsılır, gözler kısılır, kaşlar çatılır, anten zıplar
        // kafa hedef açıya yumuşakça döner (fare takibine geçiş, jest değişimi, kare atlaması sıçrama yapmasın)
        let dt = min(max(t - sonKareT, 0), 0.1); sonKareT = t
        let a = 1 - exp(-dt * 11)
        rx += ek.0; ry += ek.1; rz += ek.2
        kafaAci = (kafaAci.0 + (rx - kafaAci.0) * a, kafaAci.1 + (ry - kafaAci.1) * a, kafaAci.2 + (rz - kafaAci.2) * a)
        var irX = 0.0, irZ = 0.0
        let ir = t - irkilme
        if ir >= 0 && ir < 0.8 {   // irkilme bilerek keskin: yumuşatmanın üstüne eklenir
            let e = 1 - ir / 0.8
            irZ = sin(ir * 38) * 0.28 * e; irX = -0.22 * e
            gozO *= 1 - 0.55 * e; kasAci += 0.35 * e; anten += 0.8 * e
        }
        kafa.eulerAngles = SCNVector3(CGFloat(kafaAci.0 + irX), CGFloat(kafaAci.1), CGFloat(kafaAci.2 + irZ))

        if t > sonrakiKirpma { kirpmaBas = t; sonrakiKirpma = t + Double.random(in: 2.5...5.5) }
        let kirp = (t - kirpmaBas) < 0.14 && durum != "baglaniyor" ? 0.1 : 1.0
        for (i, g) in gozler.enumerated() {
            let p = gozYeri[i]
            g.position = SCNVector3(p.x + CGFloat(gozX), p.y + CGFloat(gozY), p.z)
            g.scale = SCNVector3(CGFloat(gozO), CGFloat(max(0.08, gozO * kirp)), 1)
        }
        kaslar[0].eulerAngles.z = CGFloat(-kasAci); kaslar[1].eulerAngles.z = CGFloat(kasAci)
        for k in kaslar { k.position.y = CGFloat(0.34 + kasY) }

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
            b.scale = SCNVector3(1, CGFloat(h), 1)
            // dinlenirken asık surat: köşeler aşağıda
            let kavis = durum == "konusuyor" || s > 0.05 ? 0 : -0.018 * Double(abs(i - 3))
            b.position.y = CGFloat(-0.3 + kavis)
        }
        antenTopu.scale = SCNVector3(CGFloat(anten), CGFloat(anten), CGFloat(anten))
        SCNTransaction.commit()
    }
}

// MARK: - SwiftUI parçaları
struct RobotGorunum: NSViewRepresentable {
    let robot: Robot
    func makeNSView(context: Context) -> SCNView {
        let v = SCNView()
        v.scene = robot.scene
        v.backgroundColor = .clear
        v.antialiasingMode = .multisampling4X
        v.rendersContinuously = true
        v.preferredFramesPerSecond = 60
        return v
    }
    func updateNSView(_ v: SCNView, context: Context) {}
}

struct GorselEfekt: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .underWindowBackground; v.blendingMode = .behindWindow; v.state = .active
        v.appearance = NSAppearance(named: .aqua)
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

/// Haftalık kullanım yüzdesi, Claude'daki gibi renkli: yeşil < %50, turuncu %50–79, kırmızı ≥ %80
struct KotaRozeti: View {
    @ObservedObject var m: Model
    var body: some View {
        if let y = m.kotaYuzde {
            let r: Color = y >= 80 ? TR.hata : y >= 50 ? TR.uyari : TR.basari
            Text("%\(y)").font(.system(size: 10, weight: .bold).monospacedDigit()).foregroundColor(r)
                .padding(.horizontal, 5).padding(.vertical, 1)
                .overlay(Capsule().stroke(r, lineWidth: 1))
                .fixedSize()
                .help(m.kotaSifirlanma.map { "Haftalık kullanım · sıfırlanma: " + Date(timeIntervalSince1970: $0).formatted(.dateTime.weekday(.wide).day().month(.wide).hour().minute().locale(Locale(identifier: "tr_TR"))) } ?? "Haftalık kullanım")
        }
    }
}

struct Dugme: View {
    let simge: String
    var aktif = false
    var aktifRenk: Color = TR.hata
    let is_: () -> Void
    var body: some View {
        Button(action: is_) {
            Image(systemName: simge)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(aktif ? TR.ustuneMetin : TR.metin)
                .frame(width: 34, height: 30)
                .background(RoundedRectangle(cornerRadius: 9).fill(aktif ? aktifRenk : TR.yuzey2))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(aktif ? Color.clear : TR.kenar, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

struct OkunmamisOturum: Identifiable, Equatable {
    let id: String
    let ad: String
}

/// Buton çubuğunun altında: okunmamış oturumların bağlantıları; tıklayınca Claude'da o oturum açılır
struct BaglantiGorunum: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(m.okunmamisOturumlar.prefix(4)) { o in
              HStack(spacing: 3) {
                Button {
                    if let u = URL(string: "claude://code/continue?session=\(o.id)&source=pasam") { NSWorkspace.shared.open(u) }
                } label: {
                    HStack(spacing: 5) {
                        Circle().fill(TR.vurgu).frame(width: 6, height: 6)
                        Text(o.ad).font(.system(size: 11, weight: .medium)).lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: 2)
                        Image(systemName: "arrow.up.forward").font(.system(size: 9, weight: .bold))
                    }
                    .foregroundColor(TR.metin)
                    .padding(.horizontal, 9).frame(height: 22)
                    .background(RoundedRectangle(cornerRadius: 11).fill(TR.yuzey)
                        .overlay(RoundedRectangle(cornerRadius: 11).stroke(TR.vurgu.opacity(0.6), lineWidth: 1)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Claude'da \(o.ad) oturumunu aç")
                Button {
                    m.ozetleniyor.insert(o.ad)
                    m.gonder(["tip": "ozetle", "oturum": o.id])
                } label: {
                    Group {
                        if m.ozetleniyor.contains(o.ad) { ProgressView().controlSize(.mini).scaleEffect(0.7) }
                        else { Text("Özetle").font(.system(size: 10, weight: .semibold)) }
                    }
                    .foregroundColor(TR.vurguMetin)
                    .frame(width: 46, height: 22)
                    .background(RoundedRectangle(cornerRadius: 11).fill(TR.yuzey)
                        .overlay(RoundedRectangle(cornerRadius: 11).stroke(m.renk.opacity(0.6), lineWidth: 1)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(m.ozetleniyor.contains(o.ad))
                .help("Son mesajı özetleyip sesli söyle")
              }
            }
        }
        .padding(.horizontal, 14)
        .frame(width: PENCERE.width, alignment: .top)
    }
}

struct PencereGorunum: View {
    @ObservedObject var m: Model
    let robot: Robot

    @ViewBuilder var menu: some View {
        Button("Konumu sıfırla") { UserDefaults.standard.removeObject(forKey: "konum"); m.mod = .pencere }
        Button("Çentiğe küçült") { m.mod = .centik }
        Divider()
        Button("Paşam'dan çık") { NSApp.terminate(nil) }
    }

    var body: some View {
        VStack(spacing: 2) {
            // kafa: pencerenin dışında, arka plansız
            ZStack {
                if !m.disarida {
                    RobotGorunum(robot: robot)
                    Color.clear.contentShape(Rectangle()).onTapGesture { m.dokun() }
                }
            }
            .frame(height: 158)
            .contextMenu { menu }
            // pencere: sadece düğme çubuğu (buradan tutulup taşınır)
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Text(!m.okunmamisYazi.isEmpty && !m.mesgul ? m.okunmamisYazi : m.disarida ? "Paşam gezmeye çıktı…" : m.durumYazisi)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(TR.metin2)
                        .lineLimit(1).truncationMode(.tail)
                        .help(m.durumYazisi)
                    KotaRozeti(m: m)
                }
                .padding(.horizontal, 8)
                HStack(spacing: 8) {
                    Dugme(simge: m.durum == "dinliyor" ? "mic.fill" : "mic", aktif: m.durum == "dinliyor") { m.mikrofon() }
                        .help("Dinle / bitir")
                    Dugme(simge: "xmark", aktif: m.mesgul, aktifRenk: TR.vurgu) { m.iptal() }
                        .help("İptal")
                    Dugme(simge: m.sessiz ? "speaker.slash.fill" : "speaker.wave.2", aktif: m.sessiz,
                          aktifRenk: TR.metin2) { m.sesAcKapa() }
                        .help(m.sessiz ? "Sessiz: yalnız yazıyor (sesi aç)" : "Sessize al: konuşmasın, yalnız yazsın")
                    Dugme(simge: "text.bubble", aktif: m.sohbetAcik, aktifRenk: TR.vurgu) { m.sohbetAcik.toggle() }
                        .help("Sohbet")
                    Dugme(simge: "arrow.up.to.line") { m.sohbetAcik = false; m.mod = .centik }
                        .help("Çentiğe küçült")
                }
            }
            .padding(.vertical, 14).padding(.horizontal, 18)
            .background(
                RoundedRectangle(cornerRadius: 18)
                    .fill(TR.zemin)
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(TR.kenarKoyu, lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.12), radius: 6, y: 2)
            )
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .global)
                    .onChanged { _ in m.surukleniyor() }
                    .onEnded { _ in m.suruklemeBitti() }
            )
            .contextMenu { menu }
            Spacer(minLength: 0)
        }
        .frame(width: PENCERE.width, height: PENCERE.height)
    }
}

/// Çentikteki mini gözler: arada kırpar, şüpheyle kısılır, fareyi izler
struct IzleyenGozler: View {
    let renk: Color
    let uyuyor: Bool
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let faz = t.truncatingRemainder(dividingBy: 3.4)
            let kirp = faz < 0.2 ? max(0.1, abs(faz - 0.1) / 0.1) : 1.0
            let kisik = 0.6 + 0.4 * (0.5 + 0.5 * sin(t * 0.7))          // yavaşça kısılıp açılır
            let fare = NSEvent.mouseLocation
            let orta = (NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main)?.frame.midX ?? 0
            let dx = max(-1, min(1, (fare.x - orta) / 450))
            HStack(spacing: 4) {
                ForEach(0..<2, id: \.self) { _ in
                    ZStack {
                        RoundedRectangle(cornerRadius: 2.5).fill(renk.opacity(0.22)).frame(width: 11, height: 7)
                        RoundedRectangle(cornerRadius: 1.5).fill(renk)
                            .frame(width: 5, height: uyuyor ? 1.5 : max(1, 6 * kirp * kisik))
                            .offset(x: dx * 3)
                    }
                }
            }
        }
    }
}

struct CentikGorunum: View {
    @ObservedObject var m: Model
    let robot: Robot
    var body: some View {
        ZStack(alignment: .top) {
            UnevenRoundedRectangle(bottomLeadingRadius: m.hover ? 22 : 12, bottomTrailingRadius: m.hover ? 22 : 12)
                .fill(Color.black)
            VStack(spacing: 0) {
                if m.ekranKontrol { Color.clear.frame(height: m.centikYuksekligi) }   // sade çentik: göz/skeç yok
                else { HStack {
                    IzleyenGozler(renk: m.renk, uyuyor: m.durum == "baglaniyor")
                    Spacer()
                    HStack(spacing: 2) {   // mini seviye
                        ForEach(0..<3, id: \.self) { i in
                            Capsule().fill(m.renk.opacity(m.mesgul ? 1 : 0.35))
                                .frame(width: 3, height: 4 + m.seviye * CGFloat([8, 13, 8][i]))
                        }
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: m.centikYuksekligi) }
                if m.hover && !m.ekranKontrol {
                    RobotGorunum(robot: robot).frame(height: 86)
                    Text(m.mesgul ? m.durumYazisi : "Tıkla, çıkayım")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.white.opacity(0.6))
                        .lineLimit(1)
                        .padding(.bottom, 8).padding(.horizontal, 10)
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { guard !m.ekranKontrol else { return }; m.hover = false; m.mod = .pencere }
    }
}

struct KokGorunum: View {
    @ObservedObject var m: Model
    let robot: Robot
    var body: some View {
        Group {
            if m.mod == .pencere { PencereGorunum(m: m, robot: robot) }
            else { CentikGorunum(m: m, robot: robot) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

struct SohbetGorunum: View {
    @ObservedObject var m: Model
    @State private var yazi = ""
    @FocusState private var odak: Bool

    @State private var surukleniyor = false
    func gonder() {
        let t = yazi.trimmingCharacters(in: .whitespacesAndNewlines)
        if m.eklerYukleniyor { m.bilgiGoster("Dosyalar yükleniyor, birazdan gönder."); return }
        let ids = m.ekler.compactMap { $0.oge?.id }
        guard !t.isEmpty || !ids.isEmpty else { return }
        m.yaz(t, ekler: ids); yazi = ""; m.ekler = []
    }
    func birak(_ saglayicilar: [NSItemProvider]) -> Bool {
        var var_ = false
        for s in saglayicilar where s.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            var_ = true
            _ = s.loadObject(ofClass: URL.self) { u, _ in
                guard let u else { return }
                Task { @MainActor in m.ekYukle(u) }
            }
        }
        return var_
    }

    @ViewBuilder func balon(_ s: Mesaj) -> some View {
        switch s.tur {
        case "ben":
            HStack { Spacer(minLength: 40)
                Text(s.metin).font(.system(size: 12.5)).foregroundColor(TR.ustuneMetin)
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 12).fill(TR.kullaniciBalon))
                    .textSelection(.enabled)
            }
            if ilkLink(s.metin) != nil { HStack { Spacer(minLength: 40); LinkKarti(metin: s.metin) } }
        case "medya":
            if let o = s.medya {
                HStack { if o.kimden == "ben" { Spacer(minLength: 40) }
                    MedyaBalonu(oge: o)
                    if o.kimden != "ben" { Spacer(minLength: 28) } }
            }
        case "o":
            HStack(alignment: .bottom, spacing: 5) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(s.metin).font(.system(size: 12.5)).foregroundColor(TR.metin)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 12).fill(TR.yuzey)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(TR.kenar, lineWidth: 1))
                            .shadow(color: TR.golge, radius: 3, y: 1))
                        .textSelection(.enabled)
                    if ilkLink(s.metin) != nil { LinkKarti(metin: s.metin) }
                    if !s.secenek.isEmpty { SecenekGruplari(m: m, mesaj: s) }
                }
                Button { m.sesliOku(s) } label: {
                    Image(systemName: m.okuyor(s) ? "stop.fill" : "speaker.wave.2")
                        .font(.system(size: 10.5))
                }
                .buttonStyle(.plain).foregroundColor(TR.vurguMetin)
                .help(m.okuyor(s) ? "Okumayı durdur" : "Sesli oku")
                .padding(.bottom, 6)
                Spacer(minLength: 28)
            }
        case "hata":
            Text(s.metin).font(.system(size: 11)).foregroundColor(TR.hata)
                .textSelection(.enabled)
        default:
            Text("· " + s.metin).font(.system(size: 10.5)).foregroundColor(TR.metin3)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Circle().fill(m.renk).frame(width: 7, height: 7)
                Text("Paşam").font(.system(size: 12, weight: .semibold)).foregroundColor(TR.metin)
                Spacer()
                Button { m.medyaArsiviAc() } label: {
                    Label("Medya", systemImage: "photo.on.rectangle").font(.system(size: 11))
                }.buttonStyle(.plain).foregroundColor(m.medyaAcik ? TR.vurguMetin : TR.metin2).padding(.trailing, 4)
                .help("Medya arşivi")
                Button { m.ajanlarAcik.toggle(); if m.ajanlarAcik { m.medyaAcik = false; m.ajanlariYenile() } } label: {
                    Label("Ajanlar", systemImage: "cpu").font(.system(size: 11))
                }.buttonStyle(.plain).foregroundColor(m.ajanlarAcik ? TR.vurguMetin : TR.metin2)
                Button { m.sohbetAcik = false } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)) }
                    .buttonStyle(.plain).foregroundColor(TR.metin2).padding(.leading, 6)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            Divider().opacity(0.3)
            if m.ajanlarAcik {
                AjanListesi(m: m)
            } else if m.medyaAcik {
                MedyaArsiviGorunum(m: m)
            } else {
            ScrollViewReader { p in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        if m.mesajlar.isEmpty {
                            Text("Ne var? Yaz bakalım.").font(.system(size: 12)).foregroundColor(TR.metin3)
                        }
                        ForEach(m.mesajlar) { balon($0).id($0.id) }
                        ForEach(m.sira) { x in
                            HStack(spacing: 6) { Spacer(minLength: 40)
                                Button { m.siraIptal(x.id) } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 12)) }
                                    .buttonStyle(.plain).foregroundColor(TR.metin3).help("Sıradan çıkar")
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(x.metin).font(.system(size: 12.5)).foregroundColor(TR.metin2)
                                        .padding(.horizontal, 10).padding(.vertical, 7)
                                        .background(RoundedRectangle(cornerRadius: 12).fill(TR.kullaniciBalon.opacity(0.10)))
                                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(TR.vurgu.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                                    Text(x.kaynak == "telefon" ? "⏳ sırada · telefondan" : x.kaynak == "carplay" ? "⏳ sırada · CarPlay'den" : "⏳ sırada")
                                        .font(.system(size: 10)).foregroundColor(TR.uyari)
                                }
                            }.id("sira-" + x.id)
                        }
                    }
                    .padding(12)
                }
                .onChange(of: m.mesajlar.last?.metin) { _, _ in
                    if let id = m.mesajlar.last?.id { withAnimation(.easeOut(duration: 0.15)) { p.scrollTo(id, anchor: .bottom) } }
                }
                .onChange(of: m.sira.count) { _, _ in
                    if let x = m.sira.last { withAnimation(.easeOut(duration: 0.15)) { p.scrollTo("sira-" + x.id, anchor: .bottom) } }
                }
                .onAppear { if let id = m.mesajlar.last?.id { p.scrollTo(id, anchor: .bottom) } }
            }
            }
            if m.faz != "bekliyor" && !m.fazYazi.isEmpty && !m.ajanlarAcik {
                FazSatiri(faz: m.faz, metin: m.fazYazi)
            }
            if !m.ajanlar.isEmpty && !m.ajanlarAcik {
                AjanSeridi(adlar: m.ajanlar)
                    .contentShape(Rectangle())
                    .onTapGesture { m.ajanlarAcik = true; m.ajanlariYenile() }
                    .help("Ajanları göster")
            }
            if !m.ekler.isEmpty { EkSeridi(m: m) }
            HStack(spacing: 8) {
                Button { MedyaIslem.dosyaSec(m) } label: { Image(systemName: "paperclip").font(.system(size: 13)) }
                    .buttonStyle(.plain).foregroundColor(TR.metin2).help("Dosya ekle (ya da sohbete sürükle-bırak)")
                TextField("Yaz bakalım…", text: $yazi, axis: .vertical)
                    .textFieldStyle(.plain).font(.system(size: 12.5)).foregroundColor(TR.metin)
                    .lineLimit(1...4)
                    .focused($odak)
                    .onSubmit(gonder)
                // durdur ayrı küçük düğme; gönder meşgulken de çalışır (mesaj serviste sıraya girer)
                if m.islem || m.durum == "yaziya_ceviriyor" {
                    Button { m.islemiDurdur() } label: { Image(systemName: "stop.circle").font(.system(size: 14)) }
                        .buttonStyle(.plain).foregroundColor(TR.vurgu).help("Durdur")
                }
                Button(action: gonder) { Image(systemName: "arrow.up.circle.fill").font(.system(size: 18)) }
                    .buttonStyle(.plain).foregroundColor(TR.vurgu.opacity(yazi.isEmpty && !m.eklerHazir ? 0.35 : 1))
                    .help(m.mesgul ? "Gönder (sıraya girer)" : "Gönder")
            }
            .padding(10)
            .background(TR.yuzey)
            .overlay(alignment: .top) { Rectangle().fill(TR.kenar).frame(height: 1) }
        }
        .frame(width: SOHBET.width, height: SOHBET.height)
        .background(TR.zemin)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(TR.kenarKoyu, lineWidth: 1))
        .overlay {
            if surukleniyor {
                RoundedRectangle(cornerRadius: 18).stroke(TR.vurgu, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .background(RoundedRectangle(cornerRadius: 18).fill(TR.zemin.opacity(0.85)))
                    .overlay(Label("Bırak, Paşam'a gönderilecek", systemImage: "tray.and.arrow.down")
                        .font(.system(size: 13, weight: .semibold)).foregroundColor(TR.vurguMetin))
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $surukleniyor) { birak($0) }
        .onAppear { odak = true }
    }
}

/// Mesaj kutusunun üstündeki şerit: kaç ajan çalışıyor, yanında yanıp sönen yeşil ışık
/// Paşam balonunun altındaki seçenekli sorular: çok soruda her grubun başında soru, seçilen yeşil ✓;
/// cevaplanmış grup kapalı, seçilen işaretli kalır. Hepsi seçilince birlikte gider; "Seçilenleri gönder" kısmi gönderir.
struct SecenekGruplari: View {
    @ObservedObject var m: Model
    let mesaj: Mesaj
    var body: some View {
        let gruplar = mesaj.secenek
        // yeni bir seçenekli mesaj geldiyse bu mesajdaki cevaplanmamış gruplar gizlenir (cevaplılar ✓ kayıt kalır)
        let sonBen = m.mesajlar.lastIndex { $0.tur == "ben" } ?? -1
        let eski = (m.mesajlar.firstIndex { $0.id == mesaj.id } ?? Int.max) < sonBen
        let sonSecenekli = m.mesajlar.lastIndex { !$0.secenek.isEmpty } ?? -1
        let sonMu = m.mesajlar.firstIndex { $0.id == mesaj.id } == sonSecenekli
        let tum = m.turAcik()
        let sec = m.secimler[mesaj.id] ?? [:]
        let coklu = gruplar.count > 1 || (!eski && tum.count > 1)
        let secilen = tum.filter { m.secimler[$0.0]?[$0.1] != nil }
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(gruplar.enumerated()), id: \.offset) { gi, g in
              if !(eski && g.cevap == nil) {
                VStack(alignment: .leading, spacing: 4) {
                    if coklu && !g.soru.isEmpty {
                        Text((g.cevap != nil || sec[gi] != nil ? "✓ " : "\(gi + 1). ") + g.soru)
                            .font(.system(size: 10.5, weight: .semibold)).lineLimit(2)
                            .foregroundColor(g.cevap != nil ? TR.metin3 : TR.metin2)
                    }
                    HStack(spacing: 5) {
                        ForEach(g.secenekler, id: \.self) { x in
                            let cevapli = g.cevap != nil
                            let bu = g.cevap == x || (!cevapli && sec[gi] == x)
                            Button { m.secenekSec(mesaj.id, gi, x) } label: {
                                Text((bu ? "✓ " : "") + x).font(.system(size: 11.5, weight: .semibold))
                                    .foregroundColor(bu ? TR.ustuneMetin : cevapli ? TR.metin3 : TR.vurguMetin)
                                    .padding(.horizontal, 10).padding(.vertical, 5)
                                    .background(Capsule().fill(bu ? TR.basari : cevapli ? TR.yuzey2 : TR.yuzey))
                                    .overlay(Capsule().stroke(bu ? Color.clear : cevapli ? TR.kenar : TR.vurgu, lineWidth: 1))
                            }.buttonStyle(.plain).disabled(cevapli)
                        }
                    }
                }
              }
            }
            if !eski && sonMu && coklu && !secilen.isEmpty && secilen.count < tum.count {
                Button { m.secenekGonder(secilen.map { ($0.0, $0.1, m.secimler[$0.0]![$0.1]!) }) } label: {
                    Text("Seçilenleri gönder (\(secilen.count)/\(tum.count))").font(.system(size: 11, weight: .semibold))
                        .foregroundColor(TR.ustuneMetin)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Capsule().fill(TR.vurgu))
                }.buttonStyle(.plain)
            }
        }
        .padding(.top, 2)
    }
}

/// Sohbetin altındaki ince durum satırı: servisin "faz" yayını (Dinliyor, Düşünüyor, Dosya okuyor, Konuşuyor…)
struct FazSatiri: View {
    let faz: String
    let metin: String
    var renk: Color {
        switch faz {
        case "dinliyor": return TR.bilgi
        case "arac": return TR.mor
        case "yaziyor": return TR.basariAcik
        case "konusuyor": return TR.vurgu
        default: return TR.uyariAcik
        }
    }
    var body: some View {
        HStack(spacing: 7) {
            TimelineView(.animation) { z in
                let p = 0.5 + 0.5 * sin(z.date.timeIntervalSinceReferenceDate * 5)
                Circle().fill(renk).frame(width: 6, height: 6)
                    .scaleEffect(0.8 + 0.35 * p).opacity(0.35 + 0.65 * p)
                    .shadow(color: renk.opacity(0.8 * p), radius: 3 * p)
            }.frame(width: 9, height: 9)
            Text(metin).font(.system(size: 11)).foregroundColor(TR.metin2).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 4)
        .animation(.easeOut(duration: 0.15), value: metin)
    }
}

struct AjanSeridi: View {
    let adlar: [String]
    var body: some View {
        HStack(spacing: 7) {
            TimelineView(.animation) { z in
                let t = z.date.timeIntervalSinceReferenceDate
                let p = 0.5 + 0.5 * sin(t * 4)
                Circle().fill(TR.basariAcik)
                    .frame(width: 8, height: 8)
                    .opacity(0.25 + 0.75 * p)
                    .shadow(color: Color.green.opacity(0.9 * p), radius: 4 * p)
            }.frame(width: 10, height: 10)
            Text("\(adlar.count) ajan çalışıyor")
                .font(.system(size: 11, weight: .semibold)).foregroundColor(TR.metin)
            Text(adlar.joined(separator: ", "))
                .font(.system(size: 10.5)).foregroundColor(TR.metin3).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 5)
        .background(TR.basariAcik.opacity(0.12))
    }
}

/// Ajanlar: ad, son kullanım, durum, son görev özeti. Kalem: yeniden adlandır (adı verilen ajan otomatik arşive
/// girmez); çöp kutusu: sil (ikinci tıkta onaylar; kalıcı değil). Altta arşiv: geri getirilebilir.
struct AjanListesi: View {
    @ObservedObject var m: Model
    @State private var silinecek: String?
    @State private var duzenlenen: String?
    @State private var yeniAd = ""
    @State private var arsivAcik = false
    @FocusState private var odak: Bool
    let tazele = Timer.publish(every: 5, on: .main, in: .common).autoconnect()
    func kaydet(_ id: String) { m.ajanAdlandir(id, yeniAd); duzenlenen = nil }
    func duzenle(_ a: AjanOzet) { silinecek = nil; yeniAd = a.ad; duzenlenen = a.id; odak = true }
    static let bicim: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "tr_TR"); f.dateFormat = "d MMM HH:mm"; return f
    }()

    @ViewBuilder func satir(_ a: AjanOzet) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Circle().fill(a.aktif ? TR.basariAcik : TR.kenarKoyu)
                .frame(width: 7, height: 7).padding(.top, 4)
            if duzenlenen == a.id {
                TextField("Ajan adı", text: $yeniAd)
                    .textFieldStyle(.roundedBorder).font(.system(size: 12))
                    .focused($odak)
                    .onSubmit { kaydet(a.id) }
                    .onExitCommand { duzenlenen = nil }
                Button { kaydet(a.id) } label: { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)) }
                    .buttonStyle(.plain).foregroundColor(TR.basari).help("Kaydet")
                Button { duzenlenen = nil } label: { Image(systemName: "xmark").font(.system(size: 11)) }
                    .buttonStyle(.plain).foregroundColor(TR.metin2).help("Vazgeç")
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(a.ad).font(.system(size: 12, weight: a.adVerildi ? .semibold : .regular))
                            .foregroundColor(TR.metin).lineLimit(1)
                        if a.adVerildi { Image(systemName: "pin.fill").font(.system(size: 8)).foregroundColor(TR.vurgu) }
                    }
                    Text("\(a.aktif ? "çalışıyor" : "bitti") · \(Self.bicim.string(from: Date(timeIntervalSince1970: a.son)))\(a.klasor.isEmpty ? "" : " · \(a.klasor)")\(a.modelEfor.isEmpty ? "" : " · \(a.modelEfor)")")
                        .font(.system(size: 10)).foregroundColor(a.aktif ? TR.basari : TR.metin3)
                    let ozet = a.ozet.isEmpty ? a.konu : a.ozet
                    if !ozet.isEmpty {
                        Text(ozet).font(.system(size: 10.5)).foregroundColor(TR.metin2).lineLimit(2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contextMenu {
                    Button("Yeniden adlandır") { duzenle(a) }
                    if a.arsiv { Button("Arşivden geri getir") { m.ajanArsiv(a.id, false) } }
                    else if !a.aktif { Button("Arşive al") { m.ajanArsiv(a.id, true) } }
                }
                if silinecek == a.id {
                    Button("Sil") { m.ajanSil(a.id); silinecek = nil }.buttonStyle(.plain)
                        .font(.system(size: 11, weight: .bold)).foregroundColor(TR.hata)
                    Button("Vazgeç") { silinecek = nil }.buttonStyle(.plain)
                        .font(.system(size: 11)).foregroundColor(TR.metin2)
                } else {
                    if a.arsiv {
                        Button { m.ajanArsiv(a.id, false) } label: { Image(systemName: "arrow.uturn.backward").font(.system(size: 11)) }
                            .buttonStyle(.plain).foregroundColor(TR.metin2).help("Arşivden geri getir")
                    }
                    Button { m.ajanKilit(a.id, !a.kilitli) } label: { Image(systemName: a.kilitli ? "lock.fill" : "lock.open").font(.system(size: 11)) }
                        .buttonStyle(.plain).foregroundColor(a.kilitli ? TR.vurgu : TR.metin3)
                        .help(a.kilitli ? "Kilidi aç" : "Kilitle (otomatik temizlenmesin)")
                    Button { duzenle(a) } label: { Image(systemName: "pencil").font(.system(size: 11)) }
                        .buttonStyle(.plain).foregroundColor(TR.metin3).help("Yeniden adlandır")
                    if !a.aktif {
                        Button { silinecek = a.id } label: { Image(systemName: "trash").font(.system(size: 11)) }
                            .buttonStyle(.plain).foregroundColor(TR.metin3).help("Sil (Çöp Kutusu'na)")
                    }
                }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10).fill(TR.yuzey)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(a.aktif ? TR.basariAcik.opacity(0.6) : TR.kenar, lineWidth: 1)))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text("Ajanlar · en son kullanılan üstte")
                    .font(.system(size: 11, weight: .semibold)).foregroundColor(TR.metin3)
                if m.ajanListesi.isEmpty {
                    Text("Henüz ajan yok.").font(.system(size: 11)).foregroundColor(TR.metin3)
                }
                ForEach(m.ajanListesi) { satir($0) }
                if !m.arsivdekiler.isEmpty {
                    Button { arsivAcik.toggle() } label: {
                        Label("Arşiv (\(m.arsivdekiler.count))", systemImage: arsivAcik ? "chevron.down" : "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                    }.buttonStyle(.plain).foregroundColor(TR.metin2).padding(.top, 6)
                    .help("3 günden uzun kullanılmayan, adı verilmemiş ajanlar")
                    if arsivAcik { ForEach(m.arsivdekiler) { satir($0) } }
                }
            }.padding(12)
        }
        .onReceive(tazele) { _ in m.ajanlariYenile() }
    }
}

// MARK: - Pencereler
final class Panel: NSPanel {
    override var canBecomeKey: Bool { true }
    /// Uygulama .accessory (menü çubuğu yok) ve panel etkin olmayabilir: Cmd+V/C/X/A/Z menüden gelmiyor,
    /// yazı kutusunda yapıştırma çalışmıyordu. Standart düzenleme eylemlerini yanıtlayıcı zincirine doğrudan yollar.
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        let b = e.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
        if e.type == .keyDown, b == .command || b == [.command, .shift], let k = e.charactersIgnoringModifiers?.lowercased() {
            let eylem: Selector? = switch (k, b.contains(.shift)) {
            case ("x", false): #selector(NSText.cut(_:))
            case ("c", false): #selector(NSText.copy(_:))
            case ("v", false): #selector(NSText.paste(_:))
            case ("a", false): #selector(NSResponder.selectAll(_:))
            case ("z", false): Selector(("undo:"))
            case ("z", true): Selector(("redo:"))
            default: nil
            }
            if let eylem, NSApp.sendAction(eylem, to: nil, from: self) { return true }
        }
        return super.performKeyEquivalent(with: e)
    }
}

/// Gizli ana menüdeki Düzen menüsü: klavye kısayolları her durumda bağlı olsun (menü çubuğu görünmez)
@MainActor func duzenMenusuKur() {
    let ana = NSMenu(), uygulama = NSMenuItem(), duzen = NSMenuItem()
    ana.addItem(uygulama); ana.addItem(duzen)
    let um = NSMenu(); um.addItem(withTitle: "Paşam'dan çık", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    uygulama.submenu = um
    let d = NSMenu(title: "Düzen")
    d.addItem(withTitle: "Geri al", action: Selector(("undo:")), keyEquivalent: "z")
    let yinele = d.addItem(withTitle: "Yinele", action: Selector(("redo:")), keyEquivalent: "z")
    yinele.keyEquivalentModifierMask = [.command, .shift]
    d.addItem(.separator())
    d.addItem(withTitle: "Kes", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    d.addItem(withTitle: "Kopyala", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    d.addItem(withTitle: "Yapıştır", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    d.addItem(withTitle: "Tümünü seç", action: #selector(NSResponder.selectAll(_:)), keyEquivalent: "a")
    duzen.submenu = d
    NSApp.mainMenu = ana
}

final class IlkTiklama<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Fare girip çıkınca haber veren kap (uygulama etkin değilken de çalışsın diye .activeAlways)
final class IzleyenKap: NSView {
    var degisti: (Bool) -> Void = { _ in }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }
    override func mouseEntered(with event: NSEvent) { degisti(true) }
    override func mouseExited(with event: NSEvent) { degisti(false) }
}

func panelYap(_ r: NSRect) -> Panel {
    let p = Panel(contentRect: r, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    p.isOpaque = false
    p.backgroundColor = .clear
    p.appearance = NSAppearance(named: .aqua)   // açık kağıt teması: sistem karanlık olsa da kontroller açık
    p.hasShadow = true
    p.level = .popUpMenu
    p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    p.hidesOnDeactivate = false
    p.isReleasedWhenClosed = false
    return p
}

// MARK: - Uygulama
/// Claude oturum kayıtlarını okur; yalnız değişen dosyaları yeniden ayrıştırır (arka planda çağrılır)
final class OturumOkuyucu: @unchecked Sendable {
    private var onbellek: [String: (Date, [String: Any])] = [:]
    let kuyruk = DispatchQueue(label: "pasam.okunmamis", qos: .utility)
    func oku() -> [[String: Any]] {
        let kok = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support/Claude/claude-code-sessions")
        guard let e = FileManager.default.enumerator(at: kok, includingPropertiesForKeys: [.contentModificationDateKey]) else { return [] }
        var kayitlar: [[String: Any]] = [], gorulen = Set<String>()
        for case let u as URL in e where u.lastPathComponent.hasPrefix("local_") && u.pathExtension == "json" {
            let tarih = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            gorulen.insert(u.path)
            if let (t, o) = onbellek[u.path], t == tarih { kayitlar.append(o); continue }
            if let d = try? Data(contentsOf: u), let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
                // yalnız gereken alanlar tutulur (dosyalar büyük)
                var k: [String: Any] = [:]
                for a in ["sessionId", "title", "isArchived", "lastFocusedAt", "lastTurnEdgeAt", "turnOpenAt"] { k[a] = o[a] }
                onbellek[u.path] = (tarih, k); kayitlar.append(k)
            }
        }
        onbellek = onbellek.filter { gorulen.contains($0.key) }
        return kayitlar
    }

    /// Paşam'ın kendi başlattığı, hâlâ çalışan ajanlar (ajan-gecmisi.json: bitişi yok, süreci canlı)
    func pasamAjanlari() -> [String] {
        let u = PASAM.appendingPathComponent("servis/ajan-gecmisi.json")
        guard let d = try? Data(contentsOf: u), let l = (try? JSONSerialization.jsonObject(with: d)) as? [[String: Any]] else { return [] }
        return l.filter { a in
            guard a["bitis"] == nil || a["bitis"] is NSNull, let pid = (a["pid"] as? NSNumber)?.int32Value, pid > 0 else { return false }
            return kill(pid, 0) == 0
        }.map { ($0["konu"] as? String) ?? ($0["ad"] as? String) ?? "Ajan" }
    }
}

@MainActor final class Denetci: NSObject, NSApplicationDelegate {
    let oturumOkuyucu = OturumOkuyucu()
    var taraniyor = false
    let m = Model()
    let robot = Robot()
    var ana: Panel!
    var sohbet: Panel!
    var servis: Process?
    var kurulum: KurulumPenceresi?
    var abonelikler = Set<AnyCancellable>()
    var kapatma: DispatchWorkItem?
    let baslangic = Date()
    lazy var gezgin = Gezgin()
    // o an çalışan her Claude ajanı için bir misafir robot (kendi renginde), Paşam gezerken onunla takılır
    var misafirler: [Gezgin] = []
    var calisanAjan = 0
    var ajanAdlari: [String] = []   // çalışan ajanların adları: misafir robotların başında "… ajanı" yazar
    var canliEtkinlik: NSObjectProtocol?
    var sonMisafirCikis = -100.0
    static let MISAFIR_RENK: [NSColor] = [
        NSColor(calibratedRed: 0.2, green: 0.85, blue: 1.0, alpha: 1),    // camgöbeği
        NSColor(calibratedRed: 0.35, green: 1.0, blue: 0.4, alpha: 1),    // yeşil
        NSColor(calibratedRed: 1.0, green: 0.3, blue: 0.85, alpha: 1),    // pembe
        NSColor(calibratedRed: 0.55, green: 0.45, blue: 1.0, alpha: 1),   // mor
        NSColor(calibratedRed: 1.0, green: 0.92, blue: 0.25, alpha: 1),   // sarı
        NSColor(calibratedRed: 0.25, green: 0.5, blue: 1.0, alpha: 1),    // mavi
        NSColor(calibratedRed: 0.95, green: 0.95, blue: 1.0, alpha: 1),   // beyaz
        NSColor(calibratedRed: 1.0, green: 0.2, blue: 0.3, alpha: 1),     // kırmızı
    ]

    func misafirleriYonet(_ simdi: Double) {
        var sayi = calisanAjan
        if let i = CommandLine.arguments.firstIndex(of: "--misafir"), i + 1 < CommandLine.arguments.count { sayi = Int(CommandLine.arguments[i + 1]) ?? 0 }
        let hedef = gezgin.aktif && !gezgin.donuyor && !gezgin.uyariModu && !m.ekranKontrol ? min(sayi, 8) : 0
        let disarida = misafirler.filter { $0.aktif && !$0.donuyor }
        if disarida.count < hedef && simdi - sonMisafirCikis > 0.9 {
            let g: Gezgin
            if let bos = misafirler.first(where: { !$0.aktif }) { g = bos }
            else {
                g = Gezgin(ev: gezgin)   // Paşam'ın penceresini/sahnesini paylaşır
                g.robot.anaRenk = Denetci.MISAFIR_RENK[misafirler.count % Denetci.MISAFIR_RENK.count]
                misafirler.append(g)
            }
            g.basla(ekran: ekran(), kafaNoktasi: kafaNoktasi())
            sonMisafirCikis = simdi
        } else if disarida.count > hedef, let g = disarida.last {
            g.eveDon(ekranNoktasi: kafaNoktasi()) {}
        }
        for (i, g) in misafirler.enumerated() {
            g.adYaz(i < ajanAdlari.count ? ajanAdlari[i] : "")
            g.tick(simdi, seviye: 0)
        }
    }
    var okunmamis: [String] = []          // okunmamış Claude oturumlarının başlıkları
    var okunmamisAnahtar: [String: String] = [:]   // "oturum:cevapZamanı" -> başlık
    var gorulme: [String: Double] = UserDefaults.standard.dictionary(forKey: "gorulme") as? [String: Double] ?? [:]
    var acikOturum: String?               // şu an Claude'da açık olan oturum (son taramada)
    var duyurulan = Set<String>()         // adı bir kez sesli okunmuş cevaplar; sonra sadece vurur
    var sonUyari = -1000.0
    let UYARI_ARALIK = 60.0               // okunmamış durdukça dakikada bir vurur
    var sonTarama = -1000.0
    var baglantiPaneli: Panel!

    /// Claude uygulamasının oturum kayıtlarından okunmamış cevapları bulur (salt okuma).
    /// Okunmamış = cevap, sen o oturuma en son baktıktan sonra bitmiş; son 12 saat; çalışmıyor;
    /// şu an ekranda açık olan oturum (en son odaklanılan) hariç.
    func okunmamislariTara(_ kayitlar: [[String: Any]]) -> [String] {
        okunmamisAnahtar = [:]
        var liste: [OkunmamisOturum] = []
        defer {
            if CommandLine.arguments.contains("--baglanti-test") {   // test: görünümü sahte kayıtla göster
                liste = [OkunmamisOturum(id: "x", ad: "Gereksiz dosyaları temizle"), OkunmamisOturum(id: "y", ad: "Meta reklam")]
            }
            if m.okunmamisOturumlar != liste { m.okunmamisOturumlar = liste }
        }
        guard !kayitlar.isEmpty else { return [] }
        func ms(_ o: [String: Any], _ k: String) -> Double { (o[k] as? NSNumber)?.doubleValue ?? 0 }
        let simdi = Date().timeIntervalSince1970 * 1000
        if !UserDefaults.standard.bool(forKey: "gorulmeTohum") {   // ilk kurulum: eldeki cevaplar okunmuş sayılır
            for o in kayitlar { if let id = o["sessionId"] as? String { gorulme[id] = simdi } }
            UserDefaults.standard.set(true, forKey: "gorulmeTohum")
        }
        let acik = kayitlar.max { ms($0, "lastFocusedAt") < ms($1, "lastFocusedAt") }
        let acikId = acik?["sessionId"] as? String
        // Claude sadece oturuma tıklandığı anı yazar; açık kaldığı süreyi biz tutarız:
        // açık olan oturum (ve az önce bırakılan) "şu ana kadar görüldü" sayılır.
        if let o = acikOturum, o != acikId { gorulme[o] = simdi }
        if let a = acikId { gorulme[a] = simdi }
        acikOturum = acikId
        let canli = Set(kayitlar.compactMap { $0["sessionId"] as? String })
        gorulme = gorulme.filter { canli.contains($0.key) && simdi - $0.value < 3 * 86400 * 1000 }
        UserDefaults.standard.set(gorulme, forKey: "gorulme")
        return kayitlar.compactMap { o in
            let bitti = ms(o, "lastTurnEdgeAt"), tur = ms(o, "turnOpenAt")
            let id = o["sessionId"] as? String ?? ""
            let odak = max(ms(o, "lastFocusedAt"), gorulme[id] ?? 0)
            guard (o["isArchived"] as? Bool) != true, id != acikId,
                  bitti > odak, bitti > tur - 1, simdi - bitti < 12 * 3600 * 1000 else { return nil }
            let ad = o["title"] as? String ?? "Claude"
            okunmamisAnahtar["\(o["sessionId"] as? String ?? ad):\(Int(bitti))"] = ad
            liste.append(OkunmamisOturum(id: id, ad: ad))
            return ad
        }
    }
    var sonFare = NSPoint.zero
    var sonFareZamani = 0.0

    /// kullanıcının son girdisinden bu yana geçen süre (fare, klavye, tıklama, kaydırma)
    func bostaSure() -> Double {
        let turler: [CGEventType] = [.mouseMoved, .keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel, .leftMouseDragged, .flagsChanged]
        return turler.map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min() ?? 0
    }

    /// kafanın ekrandaki merkezi (pencere modunda kafa alanı, çentik modunda çentiğin altı)
    func kafaNoktasi() -> NSPoint {
        m.mod == .pencere ? NSPoint(x: ana.frame.midX, y: ana.frame.maxY - 80) : NSPoint(x: centik().midX, y: centik().minY - 30)
    }

    var sonKareOlc = 0.0
    func kare() {
        // bütün kare tek SceneKit işlemi: her commit çizim kilidini bekliyor; karede birden çok commit
        // (robot başına 2) kare hızını 20'ye, misafirlerle 7'ye düşürüyordu. İç içe işlemler en dışta bir kez akar.
        SCNTransaction.begin(); SCNTransaction.disableActions = true
        defer { SCNTransaction.commit() }
        let simdi = Date().timeIntervalSince(baslangic)
        if CommandLine.arguments.contains("--kare-olc") {   // test: 40 ms'den uzun kare aralıklarını yazar
            if sonKareOlc > 0 && simdi - sonKareOlc > 0.04 { FileHandle.standardError.write(String(format: "takilma %.0f ms @%.1f\n", (simdi - sonKareOlc) * 1000, simdi).data(using: .utf8)!) }
            sonKareOlc = simdi
        }
        let fare = NSEvent.mouseLocation
        if fare != sonFare { sonFare = fare; sonFareZamani = simdi }
        // fare son 2 sn içinde oynadıysa ona bak; yoksa kendi kendine takılsın
        var bakis: CGPoint? = nil
        if simdi - sonFareZamani < 2 && m.mod == .pencere {
            let k = kafaNoktasi()
            bakis = CGPoint(x: max(-1, min(1, (fare.x - k.x) / 420)), y: max(-1, min(1, (fare.y - k.y) / 320)))
        }
        robot.guncelle(durum: m.durum, seviye: m.disarida ? 0 : m.seviye, t: simdi, bakis: bakis)

        // okunmamış Claude mesajı: 4 sn'de bir tara, varsa dakikada bir ekrana vur
        if simdi - sonTarama > 4 && !taraniyor {
            sonTarama = simdi; taraniyor = true
            let okuyucu = oturumOkuyucu
            okuyucu.kuyruk.async {
                let kayitlar = okuyucu.oku(), pasamAjan = okuyucu.pasamAjanlari()
                DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated {
                    guard let self else { return }
                    self.taraniyor = false
                        let yeni = self.okunmamislariTara(kayitlar)
                        // çalışan ajanlar: turu açık Claude oturumları + Paşam'ın kendi ajanları
                        let simdiMs = Date().timeIntervalSince1970 * 1000
                        func ms(_ o: [String: Any], _ k: String) -> Double { (o[k] as? NSNumber)?.doubleValue ?? 0 }
                        let acikOturumlar = kayitlar.filter { o in
                            (o["isArchived"] as? Bool) != true && ms(o, "turnOpenAt") > ms(o, "lastTurnEdgeAt")
                                && simdiMs - ms(o, "turnOpenAt") < 12 * 3600 * 1000
                        }
                        self.ajanAdlari = pasamAjan + acikOturumlar.map { ($0["title"] as? String) ?? "Claude" }
                        self.calisanAjan = self.ajanAdlari.count
                        if !yeni.isEmpty && self.okunmamis.isEmpty { self.sonUyari = -1000 }   // yeni geldi: hemen uyar
                        self.okunmamis = yeni
                        let yazi = yeni.isEmpty ? "" : "Okunmamış: " + yeni.prefix(2).joined(separator: ", ") + (yeni.count > 2 ? " +\(yeni.count - 2)" : "")
                        if self.m.okunmamisYazi != yazi { self.m.okunmamisYazi = yazi }
                } }
            }
        }
        // sen aktifken (fare/klavye son 15 sn içinde) ekrana çıkmaz; kenarda durur, bağlantılar çubuğun altında görünür
        if !okunmamis.isEmpty && !m.ekranKontrol && !CommandLine.arguments.contains("--skec") && bostaSure() > 15 && simdi - sonUyari > UYARI_ARALIK && m.durum == "bekliyor" && !gezgin.donuyor && !gezgin.uyariModu {
            sonUyari = simdi
            m.disarida = true
            gezgin.uyar(ekran: ekran(), kafaNoktasi: kafaNoktasi())
            // yeni okunmamışların adını bir kez söyler; sonraki uyarılarda sadece cama vurur
            let yeniler = okunmamisAnahtar.filter { !duyurulan.contains($0.key) }
            if !yeniler.isEmpty {
                duyurulan.formUnion(yeniler.keys)
                let adlar = Array(Set(yeniler.values)).sorted()
                let metin = adlar.count == 1
                    ? "Hey! \(adlar[0]) oturumunda okunmamış mesajın var, bak şuna."
                    : "Hey! " + adlar.dropLast().joined(separator: ", ") + " ve \(adlar.last!) oturumlarında okunmamış mesajların var."
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
                    self?.m.gonder(["tip": "soyle", "metin": metin])
                }
            }
        }

        // 15 sn boşta: bedeniyle ekranda gezmeye çıkar; kullanıcı dönünce yerine döner
        var bos = bostaSure()
        if let i = CommandLine.arguments.firstIndex(of: "--skec"), i + 1 < CommandLine.arguments.count {
            gezgin.zorlaSkec = Int(CommandLine.arguments[i + 1]); bos = 100
            if let j = CommandLine.arguments.firstIndex(of: "--masa"), j + 1 < CommandLine.arguments.count {
                gezgin.zorlaMasa = Int(CommandLine.arguments[j + 1]); gezgin.masaustuOynandi = false
            }   // test: hemen gezmeye çık, dönme
        }
        if m.ekranKontrol && gezgin.aktif && !gezgin.donuyor {
            gezgin.eveDon(ekranNoktasi: kafaNoktasi()) { [weak self] in self?.m.disarida = false }
        } else if !gezgin.aktif && !m.disarida && !m.ekranKontrol && bos > 15 && m.durum == "bekliyor" && !m.sohbetAcik && !m.hover {
            m.disarida = true
            gezgin.basla(ekran: ekran(), kafaNoktasi: kafaNoktasi())
        } else if gezgin.aktif && !gezgin.donuyor && (bos < 0.5 || (m.durum != "bekliyor" && m.durum != "konusuyor")) {
            gezgin.eveDon(ekranNoktasi: kafaNoktasi()) { [weak self] in self?.m.disarida = false }
        }
        gezgin.tick(simdi, seviye: m.seviye)
        misafirleriYonet(simdi)
        // gezerken App Nap zamanlayıcıyı kısmasın
        if gezgin.aktif && canliEtkinlik == nil {
            canliEtkinlik = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
                                                                  reason: "Paşam ekranda geziyor")
        } else if !gezgin.aktif, let e = canliEtkinlik { ProcessInfo.processInfo.endActivity(e); canliEtkinlik = nil }
        baglantilariYerlestir()
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        if let i = CommandLine.arguments.firstIndex(of: "--masaustu-dokum"), i + 1 < CommandLine.arguments.count {
            let klasor = CommandLine.arguments[i + 1], e = ekran()
            Task { @MainActor in await masaustuDokum(e, klasor); exit(0) }
            return
        }
        servisiBaslat()
        duzenMenusuKur()
        ekranKontrolunuDinle()
        m.centikYuksekligi = centik().height

        ana = panelYap(hedef())
        ana.hasShadow = false
        ana.contentView?.wantsLayer = true
        ana.contentView?.layer?.borderWidth = 0
        ana.invalidateShadow()
        let kap = IzleyenKap(frame: ana.contentView!.bounds)
        kap.autoresizingMask = [.width, .height]
        let h = IlkTiklama(rootView: KokGorunum(m: m, robot: robot))
        h.frame = kap.bounds; h.autoresizingMask = [.width, .height]
        kap.addSubview(h)
        kap.degisti = { [weak self] icinde in MainActor.assumeIsolated { self?.fareDegisti(icinde) } }
        ana.contentView = kap
        ana.orderFrontRegardless()

        sohbet = panelYap(NSRect(origin: .zero, size: SOHBET))
        baglantiPaneli = panelYap(NSRect(x: 0, y: 0, width: PENCERE.width, height: 10))
        baglantiPaneli.hasShadow = false
        baglantiPaneli.contentView = IlkTiklama(rootView: BaglantiGorunum(m: m))
        sohbet.contentView = IlkTiklama(rootView: SohbetGorunum(m: m))

        m.$mod.dropFirst().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.yerlestir() } }.store(in: &abonelikler)
        m.$hover.dropFirst().removeDuplicates().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.yerlestir() } }.store(in: &abonelikler)
        m.$sohbetAcik.dropFirst().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.sohbetiYerlestir() } }.store(in: &abonelikler)
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.m.centikYuksekligi = self?.centik().height ?? 32; self?.yerlestir() }
        }

        // kare zamanlayıcısı: her döngü kipinde ve gecikme payı olmadan çalışsın
        let zamanlayici = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.kare()
            }
        }
        zamanlayici.tolerance = 0
        RunLoop.main.add(zamanlayici, forMode: .common)
        gezgin.konus = { _ in }
        gezgin.uyariBitti = { [weak self] in
            guard let self else { return }
            if self.bostaSure() < 15 { self.gezgin.eveDon(ekranNoktasi: self.kafaNoktasi()) { [weak self] in self?.m.disarida = false } }
        }   // senaryolu replikler kapalı; yerine servis ortamı dinleyip yorum yapıyor
        m.baglantiKoptu = { [weak self] in self?.servisiBaslat() }
        m.surukleniyor = { [weak self] in self?.surukle() }
        m.dokunuldu = { [weak self] in
            guard let self else { return }
            self.robot.irkilme = Date().timeIntervalSince(self.baslangic)
        }
        m.suruklemeBitti = { [weak self] in self?.surukleBitir() }
        m.baglan()
        // İlk açılış sihirbazı (izinler, Tailscale, telefon): ilk kez ya da --kurulum ile
        if !Sihirbaz.tamamlandi || CommandLine.arguments.contains("--kurulum") {
            kurulum = KurulumPenceresi(model: m)
            kurulum?.goster()
        }
    }

    func applicationWillTerminate(_ n: Notification) {
        servis?.terminate()
    }

    // Çentikli ekran (yoksa ana ekran)
    func ekran() -> NSScreen {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    func centik() -> NSRect {
        let e = ekran()
        let h = max(e.safeAreaInsets.top, NSStatusBar.system.thickness)
        if let l = e.auxiliaryTopLeftArea, let r = e.auxiliaryTopRightArea {
            return NSRect(x: e.frame.minX + l.maxX, y: e.frame.maxY - h, width: r.minX - l.maxX, height: h)
        }
        return NSRect(x: e.frame.midX - 100, y: e.frame.maxY - h, width: 200, height: h)
    }

    func hedef() -> NSRect {
        let e = ekran()
        switch m.mod {
        case .pencere:
            var o = NSPoint(x: e.frame.maxX - PENCERE.width - 14, y: e.visibleFrame.maxY - PENCERE.height - 10)
            if let k = UserDefaults.standard.array(forKey: "konum") as? [Double], k.count == 2 {
                o = NSPoint(x: k[0], y: k[1])
            }
            return NSRect(origin: sinirla(o), size: PENCERE)
        case .centik:
            let c = centik()
            let gen = m.hover ? max(c.width + 120, 300) : c.width + 70
            let yuk = m.hover ? c.height + 116 : c.height
            return NSRect(x: c.midX - gen / 2, y: e.frame.maxY - yuk, width: gen, height: yuk)
        }
    }

    func yerlestir() {
        ana.hasShadow = false
        let f = hedef()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = m.mod == .centik && m.hover ? 0.22 : 0.38
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            ana.animator().setFrame(f, display: true)
        }
        if m.mod == .centik && m.sohbetAcik { m.sohbetAcik = false }
        sohbetiYerlestir()
    }

    // MARK: ekran kontrolü — servis/fare (cliclick sarmalayıcısı) Darwin bildirimleri: com.pasam.el.goster|tik|yaz|son
    // eylemi, .cekim bakışı (ekran.sh) oturumu uzatır; el-imleci oturumu bitirince .kapandi yollar (sahip bitti,
    // tur bitti, kullanıcı fareyi aldı ya da 2 dk boşluk). Bu sürede sohbet paneli/kart çentiğe küçülür, tıklamaları
    // geçirir (ignoresMouseEvents) ve skeç oynamaz; bitince eski hâline döner.
    var oncekiMod: Mod = .pencere, oncekiSohbet = false
    var sonEkranSinyali = 0.0
    var ekranBekci: Timer?

    func ekranKontrolunuDinle() {
        let merkez = CFNotificationCenterGetDarwinNotifyCenter()
        for tur in ["goster", "tik", "yaz", "son", "cekim", "kapandi", "gizle"] {
            CFNotificationCenterAddObserver(merkez, Unmanaged.passUnretained(self).toOpaque(), { _, gozlemci, ad, _, _ in
                guard let gozlemci, let ad = ad?.rawValue as String? else { return }
                let d = Unmanaged<Denetci>.fromOpaque(gozlemci).takeUnretainedValue()
                let tur = String(ad.split(separator: ".").last ?? "")
                DispatchQueue.main.async { MainActor.assumeIsolated { d.ekranSinyali(tur) } }
            }, "com.pasam.el.\(tur)" as CFString, nil, .deliverImmediately)
        }
    }

    func ekranSinyali(_ tur: String) {
        if tur == "kapandi" || tur == "gizle" { ekranKontrolBitti(); return }
        if tur == "cekim" { if m.ekranKontrol { sonEkranSinyali = CACurrentMediaTime() }; return }
        sonEkranSinyali = CACurrentMediaTime()
        guard !m.ekranKontrol else { return }
        oncekiMod = m.mod; oncekiSohbet = m.sohbetAcik
        kapatma?.cancel()
        m.ekranKontrol = true
        m.hover = false
        m.sohbetAcik = false
        ana.ignoresMouseEvents = true
        if m.mod != .centik { m.mod = .centik } else { yerlestir() }
        // yedek: el-imleci kapanış sinyalini kaçırırsa (ölürse) 150 sn sessizlikten sonra kendimiz dönelim
        ekranBekci?.invalidate()
        ekranBekci = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if CACurrentMediaTime() - self.sonEkranSinyali > 150 { self.ekranKontrolBitti() }
            }
        }
    }

    func ekranKontrolBitti() {
        ekranBekci?.invalidate(); ekranBekci = nil
        guard m.ekranKontrol else { return }
        m.ekranKontrol = false
        ana.ignoresMouseEvents = false
        if m.mod != oncekiMod { m.mod = oncekiMod }
        if oncekiSohbet && oncekiMod == .pencere {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.m.sohbetAcik = true }
        }
    }

    func fareDegisti(_ icinde: Bool) {
        guard m.mod == .centik, !m.ekranKontrol else { return }
        kapatma?.cancel()
        if icinde { m.hover = true; return }
        let is_ = DispatchWorkItem { [weak self] in self?.m.hover = false }
        kapatma = is_
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: is_)
    }

    /// Pencere kökenini ekranın görünür alanı içinde tutar
    func sinirla(_ o: NSPoint) -> NSPoint {
        let v = ekran().visibleFrame
        return NSPoint(x: min(max(o.x, v.minX), v.maxX - PENCERE.width),
                       y: min(max(o.y, v.minY), v.maxY - PENCERE.height))
    }

    func sohbetCercevesi(_ a: NSRect) -> NSRect {
        let v = ekran().visibleFrame
        var x = a.maxX - SOHBET.width
        if x < v.minX { x = a.minX }                       // sol kenardaysa sola hizala
        x = min(max(x, v.minX), v.maxX - SOHBET.width)
        var y = a.minY - 8 - SOHBET.height                  // önce alta
        if y < v.minY { y = a.maxY + 8 }                    // sığmıyorsa üste
        if y + SOHBET.height > v.maxY { y = max(v.minY, a.minY - SOHBET.height - 8) }
        return NSRect(x: x, y: y, width: SOHBET.width, height: SOHBET.height)
    }

    var suruklemeBasi: (fare: NSPoint, koken: NSPoint)?

    func surukle() {
        guard m.mod == .pencere else { return }
        let fare = NSEvent.mouseLocation
        if suruklemeBasi == nil { suruklemeBasi = (fare, ana.frame.origin) }
        guard let b = suruklemeBasi else { return }
        let o = sinirla(NSPoint(x: b.koken.x + fare.x - b.fare.x, y: b.koken.y + fare.y - b.fare.y))
        ana.setFrameOrigin(o)
        if sohbet.isVisible { sohbet.setFrame(sohbetCercevesi(ana.frame), display: true) }
    }

    /// bağlantı paneli ana pencerenin buton çubuğunun hemen altına yapışık durur
    func baglantilariYerlestir() {
        let n = min(m.okunmamisOturumlar.count, 4)
        guard n > 0, m.mod == .pencere, ana.isVisible else {
            if baglantiPaneli.isVisible { baglantiPaneli.orderOut(nil) }
            return
        }
        let yuk = CGFloat(n) * 25
        let f = NSRect(x: ana.frame.minX, y: ana.frame.minY + 18 - yuk, width: PENCERE.width, height: yuk)
        if baglantiPaneli.frame != f { baglantiPaneli.setFrame(f, display: true) }
        if !baglantiPaneli.isVisible { baglantiPaneli.orderFrontRegardless() }
    }

    func surukleBitir() {
        suruklemeBasi = nil
        guard m.mod == .pencere else { return }
        UserDefaults.standard.set([Double(ana.frame.minX), Double(ana.frame.minY)], forKey: "konum")
    }

    func sohbetiYerlestir() {
        guard m.sohbetAcik && m.mod == .pencere else { sohbet.orderOut(nil); return }
        let a = hedef()
        sohbet.setFrame(sohbetCercevesi(a), display: true)
        NSApp.activate(ignoringOtherApps: true)
        sohbet.makeKeyAndOrderFront(nil)
    }

    // Servis ayakta değilse başlat (mikrofon izni bu uygulamaya sorulur)
    func servisiBaslat() {
        if servis?.isRunning == true || portAcik(47800) { return }
        let p = Process()
        p.executableURL = PASAM.appendingPathComponent(".venv/bin/python")
        p.arguments = [PASAM.appendingPathComponent("servis/pasam.py").path]
        p.currentDirectoryURL = PASAM
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin:" + (env["PATH"] ?? "")
        env["PYTHONUNBUFFERED"] = "1"
        p.environment = env
        let log = PASAM.appendingPathComponent("servis/log.txt")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        if let fh = try? FileHandle(forWritingTo: log) { p.standardOutput = fh; p.standardError = fh }
        do { try p.run(); servis = p } catch { m.bilgi = "Servis başlamadı: \(error.localizedDescription)" }
    }

    func portAcik(_ port: UInt16) -> Bool {
        let s = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(s) }
        var a = sockaddr_in()
        a.sin_family = sa_family_t(AF_INET)
        a.sin_port = port.bigEndian
        a.sin_addr.s_addr = inet_addr("127.0.0.1")
        let r = withUnsafePointer(to: &a) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        return r == 0
    }
}

// ./Pasam --ikon cikti.png : robotun simge görüntüsü (derleme betiği kullanır)
if let i = CommandLine.arguments.firstIndex(of: "--ikon"), i + 1 < CommandLine.arguments.count {
    let r = Robot()
    r.guncelle(durum: "bekliyor", seviye: 0, t: 0.3)
    r.kafa.eulerAngles = SCNVector3(0.08, -0.32, 0)
    let rn = SCNRenderer(device: nil, options: nil)
    rn.scene = r.scene
    let img = rn.snapshot(atTime: 0, with: CGSize(width: 1024, height: 1024), antialiasingMode: .multisampling4X)
    let son = NSImage(size: NSSize(width: 1024, height: 1024))
    son.lockFocus()
    let yol = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(starting: NSColor(calibratedWhite: 0.16, alpha: 1), ending: NSColor(calibratedWhite: 0.04, alpha: 1))!.draw(in: yol, angle: -90)
    yol.addClip()
    img.draw(in: NSRect(x: 112, y: 112, width: 800, height: 800))
    son.unlockFocus()
    if let t = son.tiffRepresentation, let b = NSBitmapImageRep(data: t), let png = b.representation(using: .png, properties: [:]) {
        try? png.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
    }
    exit(0)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let d = Denetci()
    app.delegate = d
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(d) { app.run() }
}
