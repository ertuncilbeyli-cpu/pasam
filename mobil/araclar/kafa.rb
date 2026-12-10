# 3B kafa dosyalarını (PasamKafa.swift + PasamKafaManager.m) Xcode projesine ekler. Tekrar çalıştırmak güvenli.
require "xcodeproj"
yol = File.expand_path("../ios/Pasam.xcodeproj", __dir__)
p = Xcodeproj::Project.open(yol)
app = p.targets.find { |t| t.name == "Pasam" }
grup = p.main_group.find_subpath("Pasam", false)
["PasamKafa.swift", "PasamKafaManager.m"].each do |ad|
  ref = grup.files.find { |f| f.path == "Pasam/#{ad}" } || grup.new_reference("Pasam/#{ad}").tap { |r| r.name = ad }
  app.source_build_phase.add_file_reference(ref, true) unless app.source_build_phase.files_references.include?(ref)
end
# SceneKit ayrıca bağlanmaz: Swift "import SceneKit" modülü kendiliğinden bağlar.
p.save
puts app.source_build_phase.files_references.map(&:display_name).grep(/Kafa/).inspect
