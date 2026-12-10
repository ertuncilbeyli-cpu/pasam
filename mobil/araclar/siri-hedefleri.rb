# Xcode projesine Siri (App Intents) dosyalarını ve PasamKontrol (kilit ekranı/Denetim Merkezi kontrolü) uzantısını ekler.
# Tekrar çalıştırmak güvenli: varsa atlar.
require "xcodeproj"
yol = File.expand_path("../ios/Pasam.xcodeproj", __dir__)
p = Xcodeproj::Project.open(yol)
app = p.targets.find { |t| t.name == "Pasam" }
grup = p.main_group.find_subpath("Pasam", false)

def ekle_kaynak(grup, hedefler, ad)
  ref = grup.files.find { |f| f.path == "Pasam/#{ad}" } || grup.new_reference("Pasam/#{ad}").tap { |r| r.name = ad }
  hedefler.each { |t| t.source_build_phase.add_file_reference(ref, true) unless t.source_build_phase.files_references.include?(ref) }
  ref
end

ekle_kaynak(grup, [app], "PasamIntents.swift")
dinle = ekle_kaynak(grup, [app], "PasamDinleIntent.swift")

# AppShortcuts.strings (tr, en): değişken grup
vg = grup.children.find { |c| c.is_a?(Xcodeproj::Project::Object::PBXVariantGroup) && c.name == "AppShortcuts.strings" }
unless vg
  vg = grup.new_variant_group("AppShortcuts.strings")
  %w[tr en].each { |dil| vg.new_reference("Pasam/#{dil}.lproj/AppShortcuts.strings").name = dil }
  app.resources_build_phase.add_file_reference(vg, true)
end
p.root_object.known_regions = (p.root_object.known_regions + ["tr"]).uniq

kontrol = p.targets.find { |t| t.name == "PasamKontrol" }
unless kontrol
  kontrol = p.new_target(:app_extension, "PasamKontrol", :ios, "18.0", nil, :swift)
  kgrup = p.main_group.find_subpath("PasamKontrol", true)
  kgrup.set_source_tree("<group>"); kgrup.set_path("PasamKontrol")
  kref = kgrup.new_reference("PasamKontrol.swift")
  kgrup.new_reference("Info.plist")
  kontrol.source_build_phase.add_file_reference(kref, true)
  kontrol.source_build_phase.add_file_reference(dinle, true)   # ortak intent
  %w[WidgetKit SwiftUI AppIntents].each { |fw| kontrol.add_system_framework(fw) }
  kontrol.build_configurations.each do |c|
    b = c.build_settings
    b["PRODUCT_BUNDLE_IDENTIFIER"] = "com.ornek.pasam.PasamKontrol"
    b["INFOPLIST_FILE"] = "PasamKontrol/Info.plist"
    b["PRODUCT_NAME"] = "$(TARGET_NAME)"
    b["SWIFT_VERSION"] = "5.0"
    b["IPHONEOS_DEPLOYMENT_TARGET"] = "18.0"
    b["TARGETED_DEVICE_FAMILY"] = "1,2"
    b["DEVELOPMENT_TEAM"] = ENV.fetch("IOS_TAKIM_KIMLIGI", "")
    b["CODE_SIGN_STYLE"] = "Automatic"
    b["CURRENT_PROJECT_VERSION"] = app.build_configurations.first.build_settings["CURRENT_PROJECT_VERSION"]
    b["MARKETING_VERSION"] = "1.0.0"
    b["SKIP_INSTALL"] = "YES"
    b["GENERATE_INFOPLIST_FILE"] = "NO"
    b["LD_RUNPATH_SEARCH_PATHS"] = ["$(inherited)", "@executable_path/Frameworks", "@executable_path/../../Frameworks"]
    b["ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME"] = "AccentColor"
    b["SWIFT_EMIT_LOC_STRINGS"] = "YES"
  end
  # uygulamaya göm (Embed Foundation Extensions) + bağımlılık
  app.add_dependency(kontrol)
  gom = app.copy_files_build_phases.find { |b| b.name == "Embed Foundation Extensions" } ||
        app.new_copy_files_build_phase("Embed Foundation Extensions")
  gom.symbol_dst_subfolder_spec = :plug_ins
  bf = gom.add_file_reference(kontrol.product_reference, true)
  bf.settings = { "ATTRIBUTES" => ["RemoveHeadersOnCopy"] }
end
p.save
puts "hedefler: #{p.targets.map(&:name).inspect}"
