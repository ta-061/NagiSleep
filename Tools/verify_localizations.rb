#!/usr/bin/env ruby
# frozen_string_literal: true

require 'set'

ROOT = File.expand_path('..', __dir__)
PREFIXES = %w[
  alarm common error format history how onboarding permission privacy settings tab tonight watch
].freeze

def keys_in_source(folder)
  pattern = /"((?:#{PREFIXES.join('|')})\.[a-z0-9_]+)"/
  Dir.glob(File.join(ROOT, folder, '**', '*.swift')).flat_map do |path|
    File.read(path).scan(pattern).flatten
  end.to_set
end

def keys_in_strings(path)
  File.read(path).scan(/^\s*"([^"]+)"\s*=/).flatten.to_set
end

def verify(folder, source_keys)
  source_keys = source_keys.to_set
  locale_paths = %w[ja en].to_h do |locale|
    [locale, File.join(ROOT, folder, 'Resources', "#{locale}.lproj", 'Localizable.strings')]
  end
  locale_keys = locale_paths.transform_values { |path| keys_in_strings(path) }

  errors = []
  locale_keys.each do |locale, keys|
    missing = source_keys - keys
    errors << "#{folder} #{locale}: missing #{missing.to_a.sort.join(', ')}" unless missing.empty?
  end
  mismatch = locale_keys['ja'] ^ locale_keys['en']
  errors << "#{folder}: locale key mismatch #{mismatch.to_a.sort.join(', ')}" unless mismatch.empty?
  errors
end

errors = []
errors.concat(verify('NagiApp', keys_in_source('NagiApp').reject { |key| key.start_with?('watch.') }))
errors.concat(verify('NagiWatchApp', keys_in_source('NagiWatchApp').select { |key| key.start_with?('watch.') }))

if errors.empty?
  puts 'Localization verification passed.'
else
  warn errors.join("\n")
  exit 1
end
