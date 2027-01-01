# frozen_string_literal: true

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "minitest/autorun"
require "paicalc"

Minitest.parallel_executor = nil
PaiCalc.boot!
