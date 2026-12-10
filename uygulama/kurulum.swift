// Paşam — ilk açılış sihirbazı.
// İzinleri TEK TEK, sakin bir dille ister; her adımı sesli anlatır ve doğrular.
// Yeniden açmak için:  open -a Paşam --args --kurulum
import AppKit
import SwiftUI
import AVFoundation
import ApplicationServices
import UserNotifications
import CoreImage.CIFilterBuiltins

// MARK: - Yapılandırma (pasam.config: KEY="değer" satırları)
func pasamAyari(_ anahtar: String) -> String? {
    let yol = PASAM.appendingPathComponent("pasam.config")
    guard let metin = try? String(contentsOf: yol, encoding: .utf8) else { return nil }
    for satir in metin.split(separator: "\n") {
        let s = satir.trimmingCharacters(in: .whitespaces)
        guard !s.hasPrefix("#"), let esit = s.firstIndex(of: "=") else { continue }
        let k = s[..<esit].trimmingCharacters(in: .whitespaces)
        guard k == anahtar else { continue }
        var v = String(s[s.index(after: esit)...]).trimmingCharacters(in: .whitespaces)
        if let yorum = v.range(of: " #") { v = String(v[..<yorum.lowerBound]).trimmingCharacters(in: .whitespaces) }
        return v.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
    }
    return nil
}

/// Kabuk komutu çalıştırır (çıktı + çıkış kodu). Sihirbaz yalnız okuma/denetim komutları ve kullanıcının
/// düğmeyle başlattığı işler için kullanır.
@discardableResult
func kabuk(_ yol: String, _ arg: [String], zamanAsimi: TimeInterval = 20) -> (Int32, String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: yol)
    p.arguments = arg
    var env = ProcessInfo.processInfo.environment
    env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:" + (env["PATH"] ?? "")
    p.environment = env
    let boru = Pipe()
    p.standardOutput = boru; p.standardError = boru
    do { try p.run() } catch { return (-1, error.localizedDescription) }
    let bitis = Date().addingTimeInterval(zamanAsimi)
    while p.isRunning && Date() < bitis { usleep(50_000) }
    if p.isRunning { p.terminate() }
    let veri = boru.fileHandleForReading.readDataToEndOfFile()
    return (p.terminationStatus, String(data: veri, encoding: .utf8) ?? "")
}

// MARK: - Tailscale yardımcıları
enum Tailscale {
    static var cli: String? {
        for y in ["/Applications/Tailscale.app/Contents/MacOS/Tailscale", "/opt/homebrew/bin/tailscale", "/usr/local/bin/tailscale"]
        where FileManager.default.isExecutableFile(atPath: y) { return y }
        return nil
    }
    /// (çalışıyor mu, bu Mac'in tam adı ör. "<mac-adı>.<ağ-adı>.ts.net")
    static func durum() -> (Bool, String?) {
        guard let c = cli else { return (false, nil) }
        let (kod, cikti) = kabuk(c, ["status", "--json"], zamanAsimi: 8)
        guard kod == 0, let veri = cikti.data(using: .utf8),
              let j = try? JSONSerialization.jsonObject(with: veri) as? [String: Any] else { return (false, nil) }
        let calisiyor = (j["BackendState"] as? String) == "Running"
        var ad = (j["Self"] as? [String: Any])?["DNSName"] as? String
        if ad?.hasSuffix(".") == true { ad = String(ad!.dropLast()) }
        return (calisiyor, ad)
    }
    /// Telefon kapısını (127.0.0.1:47801) ve medya kapısını (47802) tailnet'e HTTPS ile açar.
    static func kapilariAc() -> (Bool, String) {
        guard let c = cli else { return (false, "Tailscale kurulu değil.") }
        let (k1, c1) = kabuk(c, ["serve", "--bg", "--https=443", "http://127.0.0.1:47801"], zamanAsimi: 25)
        let (k2, c2) = kabuk(c, ["serve", "--bg", "--https=443", "--set-path=/medya", "http://127.0.0.1:47802"], zamanAsimi: 25)
        return (k1 == 0 && k2 == 0, (c1 + "\n" + c2).trimmingCharacters(in: .whitespacesAndNewlines))
    }
    static func kapilarAcik() -> Bool {
        guard let c = cli else { return false }
        let (kod, cikti) = kabuk(c, ["serve", "status", "--json"], zamanAsimi: 8)
        return kod == 0 && cikti.contains("127.0.0.1:47801")
    }
}

func telefonKodu() -> String? {
    guard let ad = Tailscale.durum().1,
          let veri = try? Data(contentsOf: PASAM.appendingPathComponent("servis/ayar.json")),
          let j = try? JSONSerialization.jsonObject(with: veri) as? [String: Any],
          let jeton = j["telefon_jeton"] as? String else { return nil }
    return "wss://\(ad)/?jeton=\(jeton)"
}

func karekod(_ metin: String) -> NSImage? {
    let f = CIFilter.qrCodeGenerator()
    f.message = Data(metin.utf8)
    f.correctionLevel = "M"
    guard let cikti = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)) else { return nil }
    let r = NSCIImageRep(ciImage: cikti)
    let img = NSImage(size: r.size)
    img.addRepresentation(r)
    return img
}

// MARK: - Adımlar
struct KurulumAdimi: Identifiable {
    let id: String
    let baslik: String
    let simge: String
    let anlatim: String          // ekranda ve sesli
    let neden: String            // kısa "ne işe yarar"
    let istegeBagli: Bool
    let dugme: String
    let ayarSayfasi: String?     // x-apple.systempreferences:…
}

let ADIMLAR: [KurulumAdimi] = [
    .init(id: "giris", baslik: "Merhaba patron", simge: "hand.wave",
          anlatim: "Merhaba patron, ben Paşam. Bilgisayarında senin adına iş yapabilmem için birkaç izne ihtiyacım var. Her birini tek tek soracağım ve ne işe yaradığını söyleyeceğim. İstemediğini atlayabilirsin; verdiğin her izni istediğin zaman Sistem Ayarları'ndan geri alabilirsin. Hazırsan başlayalım.",
          neden: "Hiçbir izin sen onaylamadan açılmaz. Paşam'ın beyni senin kendi Claude hesabın; sesin ve konuşman bilgisayarında işlenir.",
          istegeBagli: false, dugme: "Başlayalım", ayarSayfasi: nil),
    .init(id: "model", baslik: "Beynim: model ve efor", simge: "brain.head.profile",
          anlatim: "Önce beynimi seçelim. Sonnet dengeli seçenek: hem akıllı hem hızlı, çoğu kişiye bu yeter. Opus en akıllısı ama daha yavaş ve kotanı daha çabuk bitirir. Haiku en hızlısı ve en ucuzu, basit sorular için iyidir. Efor ne kadar düşüneceğim demek: düşük hızlı cevap verir, yüksek zor işlerde daha dikkatli olur ama yavaşlar ve daha çok harcar. Ajan açtığımda onların modelini işe göre ben seçerim, onu sormuyorum.",
          neden: "Sohbette Paşam'ın kendi modeli ve düşünme eforu. Sonradan bu pencereden değiştirebilirsin.",
          istegeBagli: false, dugme: "Kaydet", ayarSayfasi: nil),
    .init(id: "mikrofon", baslik: "Mikrofon", simge: "mic",
          anlatim: "İlk izin mikrofon. Sen bana tıklayıp konuştuğunda sesini duymam için gerekli. Sesin bu bilgisayarda yazıya çevrilir, bir yere kaydedilmez.",
          neden: "Konuşarak soru sormak için.", istegeBagli: false, dugme: "Mikrofon izni ver",
          ayarSayfasi: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"),
    .init(id: "ekran", baslik: "Ekran Kaydı", simge: "rectangle.dashed.badge.record",
          anlatim: "Sıradaki izin ekran kaydı. Ekrana bak dediğinde ekranı görebilmem ve telefondan Mac ekranını izleyebilmen için gerekli. Açılan pencerede Paşam'ın yanındaki anahtarı aç. Sonra Paşam'ı bir kez yeniden başlatmam gerekebilir.",
          neden: "\"Ekrana bak\" ve telefondaki Mac Ekranı özelliği için.", istegeBagli: true, dugme: "Ekran Kaydı iznini aç",
          ayarSayfasi: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"),
    .init(id: "erisilebilirlik", baslik: "Erişilebilirlik", simge: "accessibility",
          anlatim: "Şimdi erişilebilirlik izni. Senin isteğinle fareyi ve klavyeyi kullanabilmem için gerekli; mesela bir düğmeye tıklamam ya da bir yazı yazmam gerektiğinde. Şifre alanlarına yazmam, satın alma ve gönderme gibi işlerde hep önce sana sorarım.",
          neden: "Fare/klavye ile senin yerine tıklama ve yazma için.", istegeBagli: true, dugme: "Erişilebilirlik iznini aç",
          ayarSayfasi: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"),
    .init(id: "otomasyon", baslik: "Otomasyon", simge: "gearshape.2",
          anlatim: "Bu adım otomasyon izni. Finder gibi uygulamalara küçük sorular sorabilmem için gerekli, mesela masaüstünün boyutunu öğrenmek. Çıkan pencerede Tamam'a basman yeterli.",
          neden: "Diğer uygulamalarla (Finder) konuşabilmek için.", istegeBagli: true, dugme: "Otomasyon iznini iste",
          ayarSayfasi: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"),
    .init(id: "kisiler", baslik: "Kişiler", simge: "person.crop.circle",
          anlatim: "Şimdi kişiler. WhatsApp taslağı hazırlarken kişinin numarasını rehberinden bulabilmem için gerekli. Rehberini hiçbir yere göndermem. İstersen bu adımı atlayabilirsin.",
          neden: "WhatsApp taslağında kişinin numarasını bulmak için.", istegeBagli: true, dugme: "Kişiler iznini iste",
          ayarSayfasi: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"),
    .init(id: "bildirim", baslik: "Bildirimler", simge: "bell.badge",
          anlatim: "Bildirim izni. Uzun süren bir iş bittiğinde sana Mac'te haber verebilmem için. İstemezsen atla.",
          neden: "Mac'te haber vermek için.", istegeBagli: true, dugme: "Bildirim izni ver",
          ayarSayfasi: "x-apple.systempreferences:com.apple.preference.notifications"),
    .init(id: "tamdisk", baslik: "Tam Disk Erişimi", simge: "externaldrive",
          anlatim: "Bu izin isteğe bağlı: tam disk erişimi. Belgeler, Masaüstü ve İndirilenler gibi klasörlerde her seferinde ayrı ayrı izin sorulmasın diye. Vermezsen de çalışırım, sadece bazı klasörlerde sana tekrar sorulur. Vermek istersen açılan listede Paşam'ı açman yeterli.",
          neden: "Klasörlere tek tek izin sorulmasın diye. İsteğe bağlı.", istegeBagli: true, dugme: "Tam Disk Erişimi sayfasını aç",
          ayarSayfasi: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"),
    .init(id: "uyku", baslik: "Uyku ve planlı uyanma", simge: "moon.zzz",
          anlatim: "Şimdi uyku izni. Bilgisayarı uyutup istediğin saatte uyandırabilmem için tek bir yönetici izni gerekiyor. Bu izin yalnızca uyanma saatini kurma ve iptal etme komutlarına geçerli, başka hiçbir şeye değil. Şifreni sen kendin gireceksin, ben görmem.",
          neden: "\"Bilgisayarı uyut, 9'da uyan\" diyebilmen için. Yalnız pmset uyanma komutlarına izin verir.",
          istegeBagli: true, dugme: "Uyku iznini kur (şifre sorulur)", ayarSayfasi: nil),
    .init(id: "tailscale", baslik: "Telefon bağlantısı (Tailscale)", simge: "network",
          anlatim: "Sıra telefona geldi. Telefonun bu Mac'e her yerden güvenle bağlanabilsin diye Tailscale kullanıyoruz. Bu ücretsiz bir özel ağ. Önce Mac'te Tailscale'e giriş yap, sonra telefona App Store'dan Tailscale uygulamasını kurup aynı hesapla giriş yap. Ben bağlantıyı görünce telefon için bir karekod hazırlayacağım.",
          neden: "Telefon, CarPlay ve Canlı Etkinlik için Mac'e güvenli bağlantı.", istegeBagli: true, dugme: "Tailscale'i aç",
          ayarSayfasi: nil),
    .init(id: "bitti", baslik: "Hazırız", simge: "checkmark.seal",
          anlatim: "Tamamdır patron, kurulum bitti. Bana tıklayıp konuşabilirsin. Bu pencereyi istediğin zaman yeniden açabilirsin.",
          neden: "", istegeBagli: false, dugme: "Bitir", ayarSayfasi: nil),
]

// MARK: - Durum
@MainActor final class Sihirbaz: ObservableObject {
    @Published var sira: Int = UserDefaults.standard.integer(forKey: "kurulumSira")
    @Published var tamam: [String: Bool] = [:]
    @Published var not_ = ""
    @Published var telefonKod: String? = nil
    @Published var tsDurum: (Bool, String?) = (false, nil)
    // model/efor seçimi (servis/ayar.json: model, efor)
    @Published var secModel = "sonnet"     // opus | sonnet | haiku | ozel
    @Published var secEfor = "low"          // low | medium | high
    @Published var ozelModel = ""
    @Published var ozelAdres = ""
    @Published var ozelAnahtar = ""
    weak var model: Model?
    var kapat: () -> Void = {}
    private var yoklayici: Timer?

    var adim: KurulumAdimi { ADIMLAR[min(sira, ADIMLAR.count - 1)] }

    static var tamamlandi: Bool { UserDefaults.standard.bool(forKey: "kurulumTamam") }

    func basla() {
        if sira >= ADIMLAR.count { sira = 0 }
        modelYukle()
        tazele(); anlat()
        yoklayici = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tazele() }
        }
    }

    func durdur() { yoklayici?.invalidate(); yoklayici = nil }

    // Sesli anlatım: servis hazırsa Paşam'ın kendi sesiyle, değilse macOS'un Türkçe sesiyle
    func konus(_ metin: String) {
        if let m = model, m.durum == "bekliyor" {
            m.gonder(["tip": "soyle", "metin": metin]); return
        }
        let turkce = NSSpeechSynthesizer.availableVoices.first { $0.rawValue.lowercased().contains("tr-tr") || $0.rawValue.lowercased().contains("yelda") }
        var arg = [metin]
        if let v = turkce { arg = ["-v", NSSpeechSynthesizer.attributes(forVoice: v)[.name] as? String ?? "Yelda", metin] }
        DispatchQueue.global().async {
            kabuk("/usr/bin/pkill", ["-x", "say"], zamanAsimi: 2)   // önceki anlatım yarım kaldıysa sustur
            kabuk("/usr/bin/say", arg, zamanAsimi: 90)
        }
    }

    func anlat() { konus(adim.anlatim) }

    func ileri() {
        if adim.id == "bitti" {
            UserDefaults.standard.set(true, forKey: "kurulumTamam")
            UserDefaults.standard.set(0, forKey: "kurulumSira")
            durdur(); kapat(); return
        }
        sira += 1
        UserDefaults.standard.set(sira, forKey: "kurulumSira")
        not_ = ""
        tazele()
        anlat()
    }

    func geri() { if sira > 0 { sira -= 1; UserDefaults.standard.set(sira, forKey: "kurulumSira"); not_ = ""; anlat() } }

    func ayarlariAc() {
        if let s = adim.ayarSayfasi, let u = URL(string: s) { NSWorkspace.shared.open(u) }
    }

    // Her adımın gerçek durumunu sistemden okur (doğrulama)
    func tazele() {
        tamam["giris"] = true
        tamam["model"] = (Sihirbaz.ayarOku()["model_secildi"] as? Bool) == true
        tamam["mikrofon"] = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        tamam["ekran"] = CGPreflightScreenCaptureAccess()
        tamam["erisilebilirlik"] = AXIsProcessTrusted()
        tamam["otomasyon"] = otomasyonIzni("com.apple.finder", sor: false)
        tamam["kisiler"] = otomasyonIzni("com.apple.AddressBook", sor: false)
        tamam["tamdisk"] = tamDiskVar()
        UNUserNotificationCenter.current().getNotificationSettings { s in
            let ok = s.authorizationStatus == .authorized || s.authorizationStatus == .provisional
            DispatchQueue.main.async { self.tamam["bildirim"] = ok }
        }
        if adim.id == "uyku" || tamam["uyku"] == nil {
            DispatchQueue.global().async {
                let (kod, _) = kabuk("/usr/bin/sudo", ["-n", "-l", "/usr/bin/pmset", "schedule", "cancel", "wake", "01/01/30 00:00:00"], zamanAsimi: 5)
                DispatchQueue.main.async { self.tamam["uyku"] = kod == 0 }
            }
        }
        if adim.id == "tailscale" {
            DispatchQueue.global().async {
                let d = Tailscale.durum()
                let acik = d.0 && Tailscale.kapilarAcik()
                let kod = acik ? telefonKodu() : nil
                DispatchQueue.main.async {
                    self.tsDurum = d
                    self.telefonKod = kod
                    self.tamam["tailscale"] = kod != nil
                }
            }
        }
        tamam["bitti"] = true
    }

    func tamDiskVar() -> Bool {
        // Tam Disk Erişimi olmadan bu klasörler okunamaz
        let ev = FileManager.default.homeDirectoryForCurrentUser
        for k in ["Library/Safari", "Library/Mail", "Library/Messages"] {
            let u = ev.appendingPathComponent(k)
            if FileManager.default.fileExists(atPath: u.path) {
                return (try? FileManager.default.contentsOfDirectory(atPath: u.path)) != nil
            }
        }
        return false
    }

    func otomasyonIzni(_ paket: String, sor: Bool) -> Bool {
        var hedef = AEAddressDesc()
        let veri = Array(paket.utf8)
        guard AECreateDesc(DescType(typeApplicationBundleID), veri, veri.count, &hedef) == noErr else { return false }
        defer { AEDisposeDesc(&hedef) }
        let s = AEDeterminePermissionToAutomateTarget(&hedef, AEEventClass(typeWildCard), AEEventID(typeWildCard), sor)
        return s == noErr
    }

    // Adımın ana düğmesi
    func iste() {
        switch adim.id {
        case "giris", "bitti":
            ileri()
        case "model":
            modelKaydet()
        case "mikrofon":
            AVCaptureDevice.requestAccess(for: .audio) { ok in
                DispatchQueue.main.async {
                    self.tazele()
                    if ok { self.not_ = "Mikrofon izni tamam."; self.konus("Tamam, mikrofon izni geldi.") }
                    else { self.not_ = "İzin verilmedi. Sistem Ayarları'ndan açabilirsin."; self.ayarlariAc() }
                }
            }
        case "ekran":
            if !CGRequestScreenCaptureAccess() { ayarlariAc() }
            not_ = "Anahtarı açtıktan sonra \"Paşam'ı yeniden başlat\"a bas."
        case "erisilebilirlik":
            let s = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            if !AXIsProcessTrustedWithOptions(s) { ayarlariAc() }
            not_ = "Listede Paşam'ın anahtarını aç; ben kendim fark edeceğim."
        case "otomasyon":
            otomasyonSor("com.apple.finder", betik: "tell application \"Finder\" to get name of startup disk")
        case "kisiler":
            otomasyonSor("com.apple.AddressBook", betik: "tell application \"Contacts\" to count people")
        case "bildirim":
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
                DispatchQueue.main.async {
                    self.tazele()
                    self.not_ = ok ? "Bildirim izni tamam." : "Bildirim izni verilmedi; istersen atla."
                    if !ok { self.ayarlariAc() }
                }
            }
        case "tamdisk":
            ayarlariAc()
            not_ = "Listede Paşam yoksa + düğmesiyle Uygulamalar'dan Paşam'ı ekle. Sonra Paşam'ı yeniden başlat."
        case "uyku":
            uykuIzniKur()
        case "tailscale":
            tailscaleAdimi()
        default: break
        }
    }

    func otomasyonSor(_ paket: String, betik: String) {
        not_ = "Çıkan pencerede \"Tamam\"a bas."
        DispatchQueue.global().async {
            var hata: NSDictionary?
            _ = NSAppleScript(source: betik)?.executeAndReturnError(&hata)
            DispatchQueue.main.async {
                self.tazele()
                if self.tamam[self.adim.id] == true { self.not_ = "İzin tamam." }
                else { self.not_ = "İzin görünmüyor. Sistem Ayarları > Gizlilik ve Güvenlik > Otomasyon'dan Paşam'ı aç."; self.ayarlariAc() }
            }
        }
    }

    func uykuIzniKur() {
        let betik = PASAM.appendingPathComponent("servis/uyku-izni-kur.sh").path
        let kullanici = NSUserName()
        guard FileManager.default.fileExists(atPath: betik) else { not_ = "uyku-izni-kur.sh bulunamadı; ./kur.sh'yi yeniden çalıştır."; return }
        let tirnak: (String) -> String = { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let komut = "/bin/sh \(tirnak(betik)) \(tirnak(kullanici))"
        let kaynak = "do shell script \"\(komut.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\" with administrator privileges with prompt \"Paşam yalnız uyanma saatini kurabilmek için yönetici izni istiyor.\""
        not_ = "Şifreni macOS'un kendi penceresine gir."
        DispatchQueue.global().async {
            var hata: NSDictionary?
            _ = NSAppleScript(source: kaynak)?.executeAndReturnError(&hata)
            DispatchQueue.main.async {
                self.tamam["uyku"] = nil
                self.tazele()
                self.not_ = hata == nil ? "Uyku izni kuruldu." : "Kurulmadı (vazgeçtin ya da şifre hatalı). İstersen atla."
                if hata == nil { self.konus("Uyku izni tamam.") }
            }
        }
    }

    func tailscaleAdimi() {
        guard Tailscale.cli != nil else {
            // Kurulum Terminal'de görünür şekilde yapılsın (şifre sorabilir)
            let betik = FileManager.default.temporaryDirectory.appendingPathComponent("pasam-tailscale-kur.command")
            try? "#!/bin/zsh\nexport PATH=/opt/homebrew/bin:/usr/local/bin:$PATH\nbrew install --cask tailscale && open -a Tailscale\necho; echo 'Bitti. Bu pencereyi kapatabilirsin.'\n"
                .write(to: betik, atomically: true, encoding: .utf8)
            _ = kabuk("/bin/chmod", ["+x", betik.path])
            NSWorkspace.shared.open(betik)
            not_ = "Terminal'de Tailscale kuruluyor. Bitince menü çubuğundaki Tailscale simgesinden giriş yap."
            konus("Tailscale'i kuruyorum. Bitince menü çubuğundaki simgeden giriş yap.")
            return
        }
        if !tsDurum.0 {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications/Tailscale.app"))
            not_ = "Menü çubuğundaki Tailscale simgesine tıkla ve giriş yap (Google, Apple ya da GitHub hesabınla)."
            return
        }
        not_ = "Telefon kapısını açıyorum…"
        DispatchQueue.global().async {
            let (ok, cikti) = Tailscale.kapilariAc()
            DispatchQueue.main.async {
                self.tazele()
                if ok {
                    self.not_ = "Kapı açık. Telefonda Paşam uygulamasını aç ve karekodu okut."
                    self.konus("Tamamdır. Telefonda Paşam'ı açıp karekodu okut.")
                } else {
                    // HTTPS sertifikası kapalıysa Tailscale bir bağlantı verir: onu aç
                    if let r = cikti.range(of: "https://login.tailscale.com[^\\s]*", options: .regularExpression),
                       let u = URL(string: String(cikti[r])) { NSWorkspace.shared.open(u) }
                    self.not_ = "Tailscale yönetim sayfasında HTTPS'i etkinleştir, sonra tekrar bas.\n" + String(cikti.prefix(300))
                    self.konus("Tailscale ayarlarında HTTPS sertifikalarını açman gerekiyor. Açılan sayfada etkinleştir, sonra tekrar bas.")
                }
            }
        }
    }

    // MARK: model / efor
    static let ayarYolu = PASAM.appendingPathComponent("servis/ayar.json")
    static func ayarOku() -> [String: Any] {
        guard let v = try? Data(contentsOf: ayarYolu),
              let j = try? JSONSerialization.jsonObject(with: v) as? [String: Any] else { return [:] }
        return j
    }

    func modelYukle() {
        let a = Sihirbaz.ayarOku()
        let m = (a["model"] as? String ?? "sonnet").lowercased()
        if ["opus", "sonnet", "haiku"].contains(m) { secModel = m }
        else if let k = ["opus", "sonnet", "haiku"].first(where: { m.hasPrefix("claude-\($0)") }) { secModel = k }
        else { secModel = "ozel"; ozelModel = a["model"] as? String ?? "" }
        let e = (a["efor"] as? String ?? "low").lowercased()
        secEfor = ["low", "medium", "high"].contains(e) ? e : "low"
    }

    func modelKaydet() {
        let ad = secModel == "ozel" ? ozelModel.trimmingCharacters(in: .whitespacesAndNewlines) : secModel
        guard !ad.isEmpty, ad.range(of: "^[A-Za-z0-9._:/@\\[\\]-]+$", options: .regularExpression) != nil else {
            not_ = "Model adını yaz (ör. claude-sonnet-5-5 ya da sunucunun verdiği ad)."; return
        }
        if secModel == "ozel" && !ozelAnahtar.isEmpty {
            guard anahtarYaz() else { not_ = "Anahtar kaydedilemedi."; return }
        }
        var a = Sihirbaz.ayarOku()
        a["model"] = ad; a["efor"] = secEfor; a["model_secildi"] = true
        guard let veri = try? JSONSerialization.data(withJSONObject: a, options: [.prettyPrinted, .sortedKeys]),
              (try? veri.write(to: Sihirbaz.ayarYolu, options: .atomic)) != nil else {
            not_ = "ayar.json yazılamadı. ./kur.sh çalıştı mı?"; return
        }
        ozelAnahtar = ""
        servisiYenile()
        tamam["model"] = true
        let adlar = ["opus": "Opus", "sonnet": "Sonnet", "haiku": "Haiku"]
        let eforlar = ["low": "düşük", "medium": "orta", "high": "yüksek"]
        not_ = "Kaydedildi: \(adlar[ad] ?? ad), efor \(eforlar[secEfor] ?? secEfor). Paşam yeniden başlıyor."
        konus("Tamam patron, \(adlar[ad] ?? "seçtiğin model") ve \(eforlar[secEfor] ?? "") eforla çalışacağım.")
    }

    /// Kendi API anahtarın (ve isteğe bağlı Anthropic uyumlu sunucu adresi) → servis/gizli/anthropic.env (izin 600).
    /// Değer hiçbir yerde gösterilmez ya da kaydedilmez; yalnız bu dosyaya yazılır.
    func anahtarYaz() -> Bool {
        let gizli = PASAM.appendingPathComponent("servis/gizli")
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: gizli, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            var satir = "ANTHROPIC_API_KEY=\(ozelAnahtar.trimmingCharacters(in: .whitespacesAndNewlines))\n"
            let adres = ozelAdres.trimmingCharacters(in: .whitespacesAndNewlines)
            if !adres.isEmpty { satir += "ANTHROPIC_BASE_URL=\(adres)\n" }
            let yol = gizli.appendingPathComponent("anthropic.env")
            fm.createFile(atPath: yol.path, contents: Data(satir.utf8), attributes: [.posixPermissions: 0o600])
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: yol.path)
            return true
        } catch { return false }
    }

    /// Yeni model/anahtar servis yeniden başlayınca geçerli olur (uygulama bağlantı kopunca servisi kendisi başlatır).
    func servisiYenile() {
        let desen = PASAM.appendingPathComponent("servis/pasam.py").path
        DispatchQueue.global().async { kabuk("/usr/bin/pkill", ["-f", desen], zamanAsimi: 5) }
    }

    func yenidenBaslat() {
        UserDefaults.standard.set(sira, forKey: "kurulumSira")
        let yol = Bundle.main.bundlePath
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; /usr/bin/open -n \"$0\" --args --kurulum", yol]
        try? p.run()
        NSApp.terminate(nil)
    }
}

// MARK: - Görünüm
struct KurulumGorunum: View {
    @ObservedObject var s: Sihirbaz

    var body: some View {
        let a = s.adim
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                ForEach(Array(ADIMLAR.enumerated()), id: \.offset) { i, x in
                    Capsule().fill(i == s.sira ? Color.accentColor : (s.tamam[x.id] == true ? Color.green.opacity(0.7) : Color.gray.opacity(0.3)))
                        .frame(height: 4)
                }
            }
            HStack(spacing: 12) {
                Image(systemName: a.simge).font(.system(size: 30)).frame(width: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(a.baslik).font(.title2.bold())
                    if !a.neden.isEmpty { Text(a.neden).font(.callout).foregroundStyle(.secondary) }
                }
                Spacer()
                if a.id != "giris" && a.id != "bitti" {
                    Label(s.tamam[a.id] == true ? "Tamam" : (a.istegeBagli ? "İsteğe bağlı" : "Bekliyor"),
                          systemImage: s.tamam[a.id] == true ? "checkmark.circle.fill" : "circle.dotted")
                        .foregroundStyle(s.tamam[a.id] == true ? .green : .secondary)
                }
            }
            Text(a.anlatim).font(.body).fixedSize(horizontal: false, vertical: true)
            if a.id == "model" { modelKutusu }
            if a.id == "tailscale" { tailscaleKutusu }
            if !s.not_.isEmpty {
                Text(s.not_).font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            HStack {
                if s.sira > 0 { Button("Geri") { s.geri() } }
                Button { s.anlat() } label: { Label("Tekrar dinle", systemImage: "speaker.wave.2") }
                if a.id == "ekran" || a.id == "tamdisk" { Button("Paşam'ı yeniden başlat") { s.yenidenBaslat() } }
                if a.ayarSayfasi != nil { Button("Sistem Ayarları") { s.ayarlariAc() } }
                Spacer()
                if a.id != "giris" && a.id != "bitti" && s.tamam[a.id] != true {
                    Button(a.istegeBagli ? "Atla" : "Sonra") { s.ileri() }
                }
                if a.id == "model" && s.tamam["model"] == true { Button("Kaydet") { s.modelKaydet() } }
                if s.tamam[a.id] == true && a.id != "giris" && a.id != "bitti" {
                    Button("Devam") { s.ileri() }.keyboardShortcut(.defaultAction)
                } else {
                    Button(a.dugme) { s.iste() }.keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(22)
        .frame(width: 560, height: a.id == "tailscale" ? 600 : (a.id == "model" ? (s.secModel == "ozel" ? 720 : 620) : 400))
    }

    @ViewBuilder var modelKutusu: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Model", selection: $s.secModel) {
                Text("Sonnet: dengeli, önerilen").tag("sonnet")
                Text("Opus: en akıllı, yavaş, en çok harcar").tag("opus")
                Text("Haiku: en hızlı, en ucuz, basit işler").tag("haiku")
                Text("Kendi API'n / başka model").tag("ozel")
            }
            .pickerStyle(.radioGroup)
            Picker("Efor", selection: $s.secEfor) {
                Text("Düşük").tag("low"); Text("Orta").tag("medium"); Text("Yüksek").tag("high")
            }
            .pickerStyle(.segmented)
            Text("Düşük: hızlı ve az harcar (günlük sohbet için yeter). Orta: biraz daha düşünür. Yüksek: zor işlerde daha dikkatli ama yavaş ve daha çok token harcar.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if s.secModel == "ozel" {
                TextField("Model adı (ör. claude-sonnet-5-5)", text: $s.ozelModel)
                SecureField("API anahtarı (boş bırakırsan mevcut giriş kullanılır)", text: $s.ozelAnahtar)
                TextField("Sunucu adresi (isteğe bağlı, Anthropic uyumlu)", text: $s.ozelAdres)
                Text("Anahtar yalnız bu Mac'te, Paşam'ın gizli klasörüne yazılır. Paşam Claude Code üzerinde çalışır: Codex/OpenAI modelleri doğrudan desteklenmez; Anthropic uyumlu bir aracı sunucu (ör. LiteLLM) adresi verirsen denenebilir.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.gray.opacity(0.08)))
    }

    @ViewBuilder var tailscaleKutusu: some View {
        VStack(alignment: .leading, spacing: 8) {
            if Tailscale.cli == nil {
                Text("1) Tailscale bu Mac'te kurulu değil. Düğmeye basınca Terminal'de kurulur.").font(.callout)
            } else if !s.tsDurum.0 {
                Text("1) Menü çubuğundaki Tailscale simgesinden giriş yap.").font(.callout)
            } else {
                Text("1) Mac'te Tailscale açık: \(s.tsDurum.1 ?? "")").font(.callout).foregroundStyle(.green)
            }
            Text("2) iPhone'a App Store'dan \"Tailscale\" uygulamasını kur, aynı hesapla giriş yap ve VPN'i aç.").font(.callout)
            Text("3) iPhone'da Paşam uygulamasını aç ve aşağıdaki karekodu kamerayla okut (ya da kodu kopyalayıp yapıştır).").font(.callout)
            if let kod = s.telefonKod {
                let sema = (pasamAyari("IOS_BUNDLE_ID") ?? "pasam").lowercased()
                let bag = "\(sema)://baglan?kod=" + (kod.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? kod)
                HStack(alignment: .top, spacing: 14) {
                    if let img = karekod(bag) {
                        Image(nsImage: img).interpolation(.none).resizable().frame(width: 170, height: 170)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Bağlantı kodu gizlidir; yalnız kendi telefonunda kullan.").font(.caption).foregroundStyle(.secondary)
                        Button("Kodu kopyala") {
                            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(kod, forType: .string)
                            s.not_ = "Kod panoda. Telefona AirDrop/Notlar ile aktarıp Paşam'a yapıştırabilirsin."
                        }
                    }
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.gray.opacity(0.08)))
    }
}

@MainActor final class KurulumPenceresi {
    let pencere: NSWindow
    let sihirbaz = Sihirbaz()

    init(model: Model) {
        sihirbaz.model = model
        pencere = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 420),
                           styleMask: [.titled, .closable], backing: .buffered, defer: false)
        pencere.title = "Paşam Kurulumu"
        pencere.isReleasedWhenClosed = false
        pencere.contentView = NSHostingView(rootView: KurulumGorunum(s: sihirbaz))
        pencere.center()
        sihirbaz.kapat = { [weak self] in self?.pencere.close() }
    }

    func goster() {
        NSApp.activate(ignoringOtherApps: true)
        pencere.makeKeyAndOrderFront(nil)
        pencere.level = .floating
        // servis bağlanınca (Paşam'ın kendi sesi hazır) anlatıma başla; en çok birkaç saniye bekle
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in self?.sihirbaz.basla() }
    }
}
