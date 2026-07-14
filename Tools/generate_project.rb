#!/usr/bin/env ruby
# frozen_string_literal: true

begin
  require 'xcodeproj'
rescue LoadError
  if ENV['NAGI_RBENV_REEXEC'] != '1' && system('command -v rbenv >/dev/null 2>&1')
    exec(
      { 'NAGI_RBENV_REEXEC' => '1' },
      'rbenv', 'exec', 'ruby', __FILE__, *ARGV
    )
  end
  warn 'The xcodeproj gem is required: gem install xcodeproj'
  exit 1
end
require 'fileutils'
require 'pathname'

ROOT = File.expand_path('..', __dir__)
PROJECT_PATH = File.join(ROOT, 'Nagi.xcodeproj')

FileUtils.rm_rf(PROJECT_PATH)
project = Xcodeproj::Project.new(PROJECT_PATH)
project.root_object.development_region = 'ja'
project.root_object.known_regions = %w[ja en Base]
project.root_object.attributes['LastSwiftUpdateCheck'] = '2640'
project.root_object.attributes['LastUpgradeCheck'] = '2640'

config_group = project.main_group.new_group('Config', 'Config')
debug_config = config_group.new_file('Debug.xcconfig')
release_config = config_group.new_file('Release.xcconfig')
config_group.new_file('Base.xcconfig')

project.build_configurations.each do |configuration|
  configuration.base_configuration_reference = configuration.name == 'Debug' ? debug_config : release_config
  configuration.build_settings.merge!(
    'CLANG_ENABLE_MODULES' => 'YES',
    'CLANG_ENABLE_OBJC_ARC' => 'YES',
    'ENABLE_STRICT_OBJC_MSGSEND' => 'YES',
    'GCC_C_LANGUAGE_STANDARD' => 'gnu17',
    'LOCALIZATION_PREFERS_STRING_CATALOGS' => 'NO'
  )
end

app_target = project.new_target(:application, 'Nagi', :ios, '18.0')
watch_target = project.new_target(:application, 'NagiWatchApp', :watchos, '11.0')

def configure_target(target, settings)
  target.build_configurations.each do |configuration|
    configuration.build_settings.merge!(settings)
  end
end

configure_target(
  app_target,
  {
    'PRODUCT_BUNDLE_IDENTIFIER' => '$(NAGI_IOS_BUNDLE_ID)',
    'PRODUCT_NAME' => 'Nagi',
    'INFOPLIST_FILE' => 'NagiApp/Info.plist',
    'GENERATE_INFOPLIST_FILE' => 'NO',
    'CODE_SIGN_ENTITLEMENTS' => 'NagiApp/Nagi.entitlements',
    'ASSETCATALOG_COMPILER_APPICON_NAME' => 'AppIcon',
    'ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME' => 'AccentColor',
    'TARGETED_DEVICE_FAMILY' => '1',
    'SUPPORTS_MACCATALYST' => 'NO',
    'SWIFT_EMIT_LOC_STRINGS' => 'NO',
    'LD_RUNPATH_SEARCH_PATHS' => '$(inherited) @executable_path/Frameworks'
  }
)

# A free Personal Team cannot provision Time Sensitive Notifications. Keep the
# production entitlement in Release while allowing physical-device Debug builds
# to use the standard-notification fallback implemented by AlarmCoordinator.
app_target.build_configurations.each do |configuration|
  configuration.build_settings['CODE_SIGN_ENTITLEMENTS'] =
    configuration.name == 'Debug' ? 'NagiApp/NagiDebug.entitlements' : 'NagiApp/Nagi.entitlements'
end

configure_target(
  watch_target,
  {
    'PRODUCT_BUNDLE_IDENTIFIER' => '$(NAGI_WATCH_BUNDLE_ID)',
    'PRODUCT_NAME' => 'NagiWatchApp',
    'INFOPLIST_FILE' => 'NagiWatchApp/Info.plist',
    'GENERATE_INFOPLIST_FILE' => 'NO',
    'CODE_SIGN_ENTITLEMENTS' => 'NagiWatchApp/NagiWatch.entitlements',
    'ASSETCATALOG_COMPILER_APPICON_NAME' => 'AppIcon',
    'ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME' => 'AccentColor',
    'TARGETED_DEVICE_FAMILY' => '4',
    'SDKROOT' => 'watchos',
    'SKIP_INSTALL' => 'YES',
    'SWIFT_EMIT_LOC_STRINGS' => 'NO',
    'LD_RUNPATH_SEARCH_PATHS' => '$(inherited) @executable_path/Frameworks'
  }
)

def add_sources(project, target, folder_name)
  folder_group = project.main_group.new_group(folder_name, folder_name)
  sources_group = folder_group.new_group('Sources')

  Dir.glob(File.join(ROOT, folder_name, '**', '*.swift')).sort.each do |absolute_path|
    relative_path = Pathname.new(absolute_path).relative_path_from(Pathname.new(File.join(ROOT, folder_name))).to_s
    reference = sources_group.new_file(relative_path)
    target.source_build_phase.add_file_reference(reference)
  end

  folder_group.new_file('Info.plist')
  entitlements =
    if folder_name == 'NagiApp'
      %w[Nagi.entitlements NagiDebug.entitlements]
    else
      %w[NagiWatch.entitlements]
    end
  entitlements.each { |entitlement| folder_group.new_file(entitlement) }
  privacy_manifest = folder_group.new_file('PrivacyInfo.xcprivacy')
  target.resources_build_phase.add_file_reference(privacy_manifest)

  resources_group = folder_group.new_group('Resources', 'Resources')
  assets = resources_group.new_file('Assets.xcassets')
  target.resources_build_phase.add_file_reference(assets)

  %w[Localizable.strings InfoPlist.strings].each do |filename|
    variant = resources_group.new_variant_group(filename)
    %w[ja en].each do |language|
      localized = variant.new_file("#{language}.lproj/#{filename}")
      localized.name = language
    end
    target.resources_build_phase.add_file_reference(variant)
  end
end

add_sources(project, app_target, 'NagiApp')
add_sources(project, watch_target, 'NagiWatchApp')

package_reference = project.new(Xcodeproj::Project::Object::XCLocalSwiftPackageReference)
package_reference.relative_path = 'NagiCore'
project.root_object.package_references << package_reference

[app_target, watch_target].each do |target|
  dependency = project.new(Xcodeproj::Project::Object::XCSwiftPackageProductDependency)
  dependency.package = package_reference
  dependency.product_name = 'NagiCore'
  target.package_product_dependencies << dependency

  build_file = project.new(Xcodeproj::Project::Object::PBXBuildFile)
  build_file.product_ref = dependency
  target.frameworks_build_phase.files << build_file
end

app_target.add_dependency(watch_target)
embed_watch = app_target.new_copy_files_build_phase('Embed Watch Content')
embed_watch.dst_subfolder_spec = '16'
embed_watch.dst_path = '$(CONTENTS_FOLDER_PATH)/Watch'
embed_watch.add_file_reference(watch_target.product_reference)

project.save

app_scheme = Xcodeproj::XCScheme.new
app_scheme.add_build_target(app_target)
app_scheme.set_launch_target(app_target)
app_scheme.save_as(PROJECT_PATH, 'Nagi', true)

watch_scheme = Xcodeproj::XCScheme.new
watch_scheme.add_build_target(watch_target)
watch_scheme.set_launch_target(watch_target)
watch_scheme.save_as(PROJECT_PATH, 'NagiWatchApp', true)

puts "Generated #{PROJECT_PATH}"
