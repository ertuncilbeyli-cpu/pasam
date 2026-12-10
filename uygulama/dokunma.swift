// Kafaya tıklanınca söylenen huysuz tepkiler: hazır ses dosyaları (Paşam.app/Contents/Resources/dokunma,
// servis/dokunma_sesleri.py üretir, yap.sh kopyalar) anında yerelden çalınır; servis seslendirmesini beklemez.
// Seçim servisteki gibi: karışık sıra, hepsi bitmeden tekrar yok, tur geçişinde aynı cümle art arda gelmez.
// Sıra UserDefaults'ta tutulur. Sıradaki tepki önceden yüklenip prepareToPlay() ile hazır bekletilir.
import AVFoundation
import Foundation

final class DokunmaSesi {
    private struct Tepki: Decodable { let metin: String; let dosya: String; let sure: Double }
    private struct Liste: Decodable { let tepkiler: [Tepki] }

    private var tepkiler: [Tepki] = []
    private var klasor: URL?
    private var sira: [Int] = []
    private var i = 0
    private var adet = 0
    private var hazir: AVAudioPlayer?
    private var hazirIndeks = -1
    private var calan: AVAudioPlayer?
    private var olcer: Timer?
    /// ağız animasyonu için ses seviyesi (0…1); servisin "seviye" mesajıyla aynı ölçek
    var seviye: (CGFloat) -> Void = { _ in }

    init() {
        let adaylar = [Bundle.main.resourceURL?.appendingPathComponent("dokunma"),
                       PASAM.appendingPathComponent("uygulama/dokunma")]   // ikincisi: paketsiz çalıştırma
        for k in adaylar.compactMap({ $0 }) {
            if let d = try? Data(contentsOf: k.appendingPathComponent("liste.json")),
               let l = try? JSONDecoder().decode(Liste.self, from: d), !l.tepkiler.isEmpty {
                tepkiler = l.tepkiler; klasor = k; break
            }
        }
        let u = UserDefaults.standard
        sira = u.array(forKey: "dokunmaSira") as? [Int] ?? []
        i = u.integer(forKey: "dokunmaI")
        adet = u.integer(forKey: "dokunmaAdet")
        duzelt()
        hazirla()
    }

    /// sıra bitti ya da cümle sayısı değişti → yeni karışık sıra
    private func duzelt() {
        let n = tepkiler.count
        if adet == n && i < sira.count && sira.allSatisfy({ $0 < n }) { return }
        let onceki = sira.last
        var yeni = Array(0..<n).shuffled()
        if let o = onceki, yeni.first == o { yeni.append(yeni.removeFirst()) }
        sira = yeni; i = 0; adet = n
    }

    private func kaydet() {
        let u = UserDefaults.standard
        u.set(sira, forKey: "dokunmaSira"); u.set(i, forKey: "dokunmaI"); u.set(adet, forKey: "dokunmaAdet")
    }

    private func hazirla() {
        guard let klasor, i < sira.count else { return }
        let k = sira[i]
        if k == hazirIndeks, hazir != nil { return }
        hazir = try? AVAudioPlayer(contentsOf: klasor.appendingPathComponent(tepkiler[k].dosya))
        hazir?.isMeteringEnabled = true
        hazir?.prepareToPlay()
        hazirIndeks = hazir == nil ? -1 : k
    }

    /// Sıradaki tepkiyi verir; sesli ise hemen çalar (çalan öncekini keser).
    func dokun(sesli: Bool) -> String {
        guard !tepkiler.isEmpty else { return "" }
        duzelt()
        let k = sira[i]
        if sesli {
            hazirla()
            sustur()
            if let p = hazir {
                p.play()
                calan = p
                olcer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] t in
                    guard let self, let p = self.calan, p.isPlaying else { t.invalidate(); self?.seviye(0); return }
                    p.updateMeters()
                    let rms = pow(10, Double(p.averagePower(forChannel: 0)) / 20)
                    self.seviye(CGFloat(min(1, rms * 6)))
                }
            }
            hazir = nil; hazirIndeks = -1
        }
        i += 1
        kaydet()
        duzelt()
        hazirla()
        return tepkiler[k].metin
    }

    func sustur() {
        olcer?.invalidate(); olcer = nil
        if calan != nil { calan?.stop(); calan = nil; seviye(0) }
    }
}
