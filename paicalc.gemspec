# frozen_string_literal: true

require_relative "lib/paicalc/version"

Gem::Specification.new do |spec|
  spec.name = "paicalc"
  spec.version = PaiCalc::VERSION
  spec.authors = ["nururi-dev"]
  spec.email = ["nururi.dev@gmail.com"]

  spec.summary = "Zero-allocation Pure Ruby Riichi Mahjong calculation engine"
  spec.description =
    "100% Pure Ruby, zero-heap-allocation Riichi Mahjong calculation engine " \
    "(shanten, waits, furiten, and Tenhou/Jantama scoring) built with bit-packed Fixnums " \
    "and O(1) lookup tables, optimized for Ruby YJIT."
  spec.homepage = "https://github.com/nururi-dev/paicalc"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.3"

  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["bug_tracker_uri"] = "#{spec.homepage}/issues"
  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/main/CHANGELOG.md"
  spec.metadata["documentation_uri"] = "https://rubydoc.info/gems/#{spec.name}/#{spec.version}"
  spec.metadata["rubygems_mfa_required"] = "true"

  spec.files = Dir.glob(%w[lib/**/*.rb exe/paicalc LICENSE.txt README.md CHANGELOG.md])
  spec.bindir = "exe"
  spec.executables = ["paicalc"]
  spec.require_paths = ["lib"]
end
