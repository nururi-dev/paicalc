# frozen_string_literal: true

require "open3"
require "rbconfig"
require_relative "test_helper"

class CliTest < Minitest::Test
  EXE_PATH = File.expand_path("../exe/paicalc", __dir__)
  LIB_PATH = File.expand_path("../lib", __dir__)

  def test_version_option
    stdout, stderr, status = run_cli("--version")
    assert_predicate status, :success?
    assert_equal "", stderr
    assert_equal "paicalc #{PaiCalc::VERSION}\n", stdout
  end

  def test_help_option
    stdout, stderr, status = run_cli("--help")
    assert_predicate status, :success?
    assert_equal "", stderr
    assert_includes stdout, "Usage: paicalc [options] <MPSZ_HAND> [...]"
    assert_includes stdout, "--version"
  end

  def test_tenpai_hand_output
    stdout, stderr, status = run_cli("1112345678999m")
    assert_predicate status, :success?
    assert_equal "", stderr
    assert_includes stdout, "Hand:    1112345678999m (13 tiles, open_melds=0)"
    assert_includes stdout, "Shanten: Tenpai (0)"
    assert_includes stdout, "Waits:   123456789m (9 kinds, 23 tiles)"
  end

  def test_discard_candidates_output
    stdout, stderr, status = run_cli("23456m234p678s112z")
    assert_predicate status, :success?
    assert_equal "", stderr
    assert_includes stdout, "Tenpai discards:"
    assert_includes stdout, "打 2z"
  end

  def test_invalid_hand_exits_with_error
    _stdout, stderr, status = run_cli("invalid")
    refute_predicate status, :success?
    assert_equal 1, status.exitstatus
    assert_includes stderr, "Error:"
  end

  def test_invalid_melds_option_exits_with_error
    _stdout, stderr, status = run_cli("-m", "5", "123m")
    refute_predicate status, :success?
    assert_equal 1, status.exitstatus
    assert_includes stderr, "Error: open melds must be between 0 and 4"
  end

  def test_oversized_stdin_line_exits_with_error
    oversized_line = "1" * (PaiCalc::Hand::MAX_MPSZ_BYTES * 2)
    _stdout, stderr, status = Open3.capture3(
      RbConfig.ruby, "-I#{LIB_PATH}", EXE_PATH, stdin_data: oversized_line
    )
    refute_predicate status, :success?
    assert_equal 1, status.exitstatus
    assert_includes stderr, "Error:"
  end

  def test_invalid_utf8_argument_exits_with_error
    invalid_arg = String.new("123m\xFF", encoding: Encoding::ASCII_8BIT)
    _stdout, stderr, status = run_cli(invalid_arg)
    refute_predicate status, :success?
    assert_equal 1, status.exitstatus
    assert_includes stderr, "Error:"
  end

  private

  def run_cli(*)
    Open3.capture3(RbConfig.ruby, "-I#{LIB_PATH}", EXE_PATH, *)
  end
end
