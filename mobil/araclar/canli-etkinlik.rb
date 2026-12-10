# Canlı Etkinlik (Live Activity) dosyalarını Xcode projesine ekler. Tekrar çalıştırmak güvenli: varsa atlar.
#   Pasam (uygulama): PasamEtkinlik.swift (ortak), PasamCanli.swift, PasamCanliModul.m
#   PasamKontrol (widget uzantısı): PasamEtkinlik.swift (ortak), PasamCanliWidget.swift
require "xcodeproj"
yol = File.expand_path("../ios/Pasam.xcodeproj", __dir__)
p = Xcodeproj::Project.open(yol)
app = p.targets.find { |t| t.name == "Pasam" }
kontrol = p.targets.find { |t| t.name == "PasamKontrol" } or abort("PasamKontrol hedefi yok (önce siri-hedefleri.rb)")
grup = p.main_group.find_subpath("Pasam", false)
kgrup = p.main_group.find_subpath("PasamKontrol", false)

def ekle(grup, yol, ad, hedefler)
  ref = grup.files.find { |f| f.path == yol } || grup.new_reference(yol).tap { |r| r.name = ad }
  hedefler.each { |t| t.source_build_phase.add_file_reference(ref, true) unless t.source_build_phase.files_references.include?(ref) }
  ref
end

ekle(grup, "Pasam/PasamEtkinlik.swift", "PasamEtkinlik.swift", [app, kontrol])
ekle(grup, "Pasam/PasamCanli.swift", "PasamCanli.swift", [app])
ekle(grup, "Pasam/PasamCanliModul.m", "PasamCanliModul.m", [app])
ekle(kgrup, "PasamCanliWidget.swift", "PasamCanliWidget.swift", [kontrol])
p.save
puts "Pasam: #{app.source_build_phase.files_references.map(&:display_name).grep(/Canli|Etkinlik/).inspect}"
puts "PasamKontrol: #{kontrol.source_build_phase.files_references.map(&:display_name).inspect}"
