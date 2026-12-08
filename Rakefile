# frozen_string_literal: true

require "bundler/gem_tasks"

desc "Run the full Minitest suite with warnings enabled"
task :test do
  runner = 'Dir["test/*_test.rb"].sort.each { |f| require File.expand_path(f) }'
  sh RbConfig.ruby, "--yjit", "-w", "-Ilib:test", "-e", runner
end

desc "Run RuboCop"
task :rubocop do
  sh "bundle", "exec", "rubocop"
end

desc "Run the YJIT zero-allocation benchmark"
task :bench do
  sh RbConfig.ruby, "--yjit", "-Ilib", "bench/benchmark.rb"
end

task default: %i[test rubocop]
