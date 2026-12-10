# Kilit ekranı araç takımı + kalıcı Canlı Etkinlik dosyalarını Xcode projesine ekler. Tekrar çalıştırmak güvenli.
#   Pasam + PasamKontrol: Pasam/PasamOrtak.swift (paylaşılan anahtar zinciri: servis adresi)
#   PasamKontrol: PasamDurumWidget.swift; CODE_SIGN_ENTITLEMENTS = PasamKontrol/PasamKontrol.entitlements
# Çalıştır: /usr/bin/ruby mobil/araclar/kilit-widget.rb  (xcodeproj gem'i sistem Ruby'sinde)
require "xcodeproj"
yol = File.expand_path("../ios/Pasam.xcodeproj", __dir__)
p = Xcodeproj::Project.open(yol)
app = p.targets.find { |t| t.name == "Pasam" }
kontrol = p.targets.find { |t| t.name == "PasamKontrol" } or abort("PasamKontrol hedefi yok")
grup = p.main_group.find_subpath("Pasam", false)
kgrup = p.main_group.find_subpath("PasamKontrol", false)

def ekle(grup, yol, ad, hedefler)
  ref = grup.files.find { |f| f.path == yol } || grup.new_reference(yol).tap { |r| r.name = ad }
  hedefler.each { |t| t.source_build_phase.add_file_reference(ref, true) unless t.source_build_phase.files_references.include?(ref) }
  ref
end

ekle(grup, "Pasam/PasamOrtak.swift", "PasamOrtak.swift", [app, kontrol])
ekle(kgrup, "PasamDurumWidget.swift", "PasamDurumWidget.swift", [kontrol])
kgrup.files.find { |f| f.path == "PasamKontrol.entitlements" } || kgrup.new_reference("PasamKontrol.entitlements")
kontrol.build_configurations.each { |c| c.build_settings["CODE_SIGN_ENTITLEMENTS"] = "PasamKontrol/PasamKontrol.entitlements" }
p.save
puts "Pasam: #{app.source_build_phase.files_references.map(&:display_name).grep(/Ortak|Canli/).inspect}"
puts "PasamKontrol: #{kontrol.source_build_phase.files_references.map(&:display_name).inspect}"
