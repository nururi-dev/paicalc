# frozen_string_literal: true

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))

# Keeps Minitest from starting worker threads. No test runs in parallel, and a worker that first runs during
# an allocation test adds its own objects to the process-wide count that ZeroAllocTest checks.
ENV["MT_CPU"] = "1"
require "minitest/autorun"
require "paicalc"

PaiCalc.boot!
