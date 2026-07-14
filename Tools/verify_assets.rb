#!/usr/bin/env ruby
# frozen_string_literal: true

require 'json'
require 'pathname'

root = Pathname.new(__dir__).join('..').expand_path
catalogs = [
  root.join('NagiApp/Resources/Assets.xcassets/AppIcon.appiconset'),
  root.join('NagiWatchApp/Resources/Assets.xcassets/AppIcon.appiconset')
]
errors = []

catalogs.each do |catalog|
  manifest = JSON.parse(catalog.join('Contents.json').read)
  referenced = manifest.fetch('images').map { |image| image['filename'] }.compact
  actual = catalog.glob('*.png').map(&:basename).map(&:to_s)

  (referenced - actual).each { |name| errors << "Missing icon: #{catalog.join(name)}" }
  (actual - referenced).each { |name| errors << "Unreferenced icon: #{catalog.join(name)}" }

  manifest.fetch('images').each do |image|
    filename = image['filename']
    next unless filename

    path = catalog.join(filename)
    next unless path.file?

    data = path.binread
    unless data.start_with?("\x89PNG\r\n\x1A\n".b) && data.byteslice(12, 4) == 'IHDR'
      errors << "Not a valid PNG: #{path}"
      next
    end

    width, height, bit_depth, color_type = data.byteslice(16, 10).unpack('N2C2')
    points = image.fetch('size').split('x').first.to_f
    scale = image.fetch('scale', '1x').delete_suffix('x').to_f
    expected = (points * scale).round

    unless width == expected && height == expected
      errors << "Wrong dimensions for #{path}: #{width}x#{height}, expected #{expected}x#{expected}"
    end
    errors << "Icon must be 8-bit truecolor: #{path}" unless bit_depth == 8 && color_type == 2
    errors << "Icon contains transparency metadata: #{path}" if data.include?('tRNS')
  end
end

abort errors.join("\n") unless errors.empty?
puts 'App icon verification passed.'
