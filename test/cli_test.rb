# frozen_string_literal: true

require "open3"
require "rbconfig"
require_relative "test_helper"

class CliTest < Minitest::Test
  EXE_PATH = File.expand_path("../exe/paicalc", __dir__)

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
    assert_includes stdout, "Hand:    1112345678999m (13 tiles)"
    assert_includes stdout, "Shanten: Tenpai (0)"
    assert_includes stdout, "Waits:   123456789m (9 kinds, 23 tiles)"
  end

  def test_enables_zjit_by_default
    skip "ZJIT is not built into this Ruby" unless defined?(RubyVM::ZJIT)

    stdout, stderr, status = run_cli("1112345678999m")
    assert_predicate status, :success?
    assert_equal "", stderr
    assert_includes stdout, "JIT=ZJIT)"
  end

  def test_keeps_yjit_when_already_enabled
    skip "YJIT is not built into this Ruby" unless defined?(RubyVM::YJIT)

    stdout, stderr, status = Open3.capture3(RbConfig.ruby, "--yjit", EXE_PATH, "1112345678999m")
    assert_predicate status, :success?
    assert_equal "", stderr
    assert_includes stdout, "JIT=YJIT)"
  end

  def test_iishanten_hand_shows_effective_tiles
    stdout, stderr, status = run_cli("123m459p78s11122z")
    assert_predicate status, :success?
    assert_equal "", stderr
    assert_includes stdout, "Shanten: 1 [regular=1, chiitoitsu=4, kokushi=8]"
    assert_includes stdout, "Effective tiles: 36p69s (4 kinds, 16 tiles)"
  end

  def test_discard_candidates_output
    stdout, stderr, status = run_cli("23456m234p678s112z")
    assert_predicate status, :success?
    assert_equal "", stderr
    assert_includes stdout, "Tenpai discards:"
    assert_includes stdout, "\n  2z -> "
  end

  def test_sanma_discards_do_not_count_removed_tiles
    stdout, stderr, status = run_cli("--sanma", "9m135679p14566s77z")
    assert_predicate status, :success?
    assert_equal "", stderr
    assert_includes stdout, "Best discards:\n  9m -> 47 tiles"
    assert_includes stdout, "\n  1s -> 43 tiles"
  end

  def test_sanma_shanten_output
    stdout, stderr, status = run_cli("--sanma", "11119999m77p345s")
    assert_predicate status, :success?
    assert_equal "", stderr
    assert_includes stdout, "Shanten: 2 [regular=2, chiitoitsu=4, kokushi=10]"

    stdout, = run_cli("11119999m77p345s")
    assert_includes stdout, "Shanten: 1 [regular=1, chiitoitsu=4, kokushi=10]"
  end

  def test_sanma_rejects_removed_tiles_in_hand_and_melds
    [
      ["5m", "19m5m123456p11s11z"], ["5m", "190m123456p11s11z"],
      ["2m", "-o", "222m", "123456p11s11z"], ["8m", "-c", "8888m", "123456p11s11z"]
    ].each do |tile, *args|
      stdout, stderr, status = run_cli("--sanma", *args)
      assert_equal 1, status.exitstatus
      assert_equal "", stdout
      assert_includes stderr, "Error: sanma has no #{tile}: correct the tile, or drop --sanma"
    end
  end

  def test_sanma_rejects_chii
    %w[123p 123m].each do |chii|
      stdout, stderr, status = run_cli("--sanma", "-o", "777z,#{chii}", "9m456p114s")
      assert_equal 1, status.exitstatus
      assert_equal "", stdout
      assert_equal "Error: sanma has no chii: correct the meld #{chii}, or drop --sanma\n", stderr
    end
  end

  def test_invalid_hand_exits_with_error
    _stdout, stderr, status = run_cli("invalid")
    refute_predicate status, :success?
    assert_equal 1, status.exitstatus
    assert_includes stderr, "Error:"
  end

  def test_open_and_closed_melds_output
    stdout, stderr, status = run_cli("-o", "123p,333s", "-c", "4444m", "1113z")
    assert_predicate status, :success?
    assert_equal "", stderr
    assert_includes stdout, "Hand:    1113z (4 tiles, open_melds=123p,333s, closed_melds=4444m)"
    assert_includes stdout, "Shanten: Tenpai (0)"
    assert_includes stdout, "Waits:   3z (1 kind, 3 tiles)"
  end

  def test_repeatable_meld_options_output
    stdout, stderr, status = run_cli("-o", "123p", "-o", "333s", "-c", "4444m", "1113z")
    assert_predicate status, :success?
    assert_equal "", stderr
    assert_includes stdout, "Hand:    1113z (4 tiles, open_melds=123p,333s, closed_melds=4444m)"
    assert_includes stdout, "Waits:   3z (1 kind, 3 tiles)"
  end

  def test_closed_quad_self_exhaustion_excludes_wait
    stdout, stderr, status = run_cli("-c", "2222m", "13m123456p11s")
    assert_predicate status, :success?
    assert_equal "", stderr
    assert_includes stdout, "Hand:    13m123456p11s (10 tiles, closed_melds=2222m)"
    assert_includes stdout, "Waits:   none (0 kinds, 0 tiles)"
  end

  def test_discard_candidate_with_no_effective_tiles_shows_none
    stdout, stderr, status = run_cli("-c", "2222m", "13m123456p11s1z")
    assert_predicate status, :success?
    assert_equal "", stderr
    assert_includes stdout, "Hand:    13m123456p11s1z (11 tiles, closed_melds=2222m)"
    assert_includes stdout, "\n  1z ->  0 tiles (none)"
  end

  def test_singular_counts_use_singular_nouns
    stdout, stderr, status = run_cli("-o", "123m,456m,789m,123p", "1z")
    assert_predicate status, :success?
    assert_equal "", stderr
    assert_includes stdout, "Hand:    1z (1 tile, open_melds=123m,456m,789m,123p)"
    assert_includes stdout, "Waits:   1z (1 kind, 3 tiles)"

    stdout, stderr, status = run_cli("-o", "222m,123p,456p", "13m11s")
    assert_predicate status, :success?
    assert_equal "", stderr
    assert_includes stdout, "Waits:   2m (1 kind, 1 tile)"

    stdout, stderr, status = run_cli("-o", "222m,123p,456p", "13m11s1z")
    assert_predicate status, :success?
    assert_equal "", stderr
    assert_includes stdout, "\n  1z ->  1 tile (2m)"
  end

  def test_invalid_open_melds_option_exits_with_error
    _stdout, stderr, status = run_cli("-o", "124p", "1113z")
    refute_predicate status, :success?
    assert_equal 1, status.exitstatus
    assert_includes stderr, "Error: invalid open meld: 124p"
  end

  def test_invalid_closed_melds_option_exits_with_error
    _stdout, stderr, status = run_cli("-c", "111p", "1113z")
    refute_predicate status, :success?
    assert_equal 1, status.exitstatus
    assert_includes stderr, "Error: invalid closed meld: 111p"
  end

  def test_too_many_melds_exits_with_error
    _stdout, stderr, status = run_cli("-o", "123m,456m,123p,456p", "-c", "1111z", "1z")
    refute_predicate status, :success?
    assert_equal 1, status.exitstatus
    assert_includes stderr, "Error: total melds must be at most 4"
  end

  def test_five_tile_copies_across_hand_and_meld_exits_with_error
    _stdout, stderr, status = run_cli("-c", "1111p", "123p1113z")
    refute_predicate status, :success?
    assert_equal 1, status.exitstatus
    assert_includes stderr, "Error: too many copies of 1p (max 4)"
  end

  def test_excess_total_tiles_with_melds_exits_with_error
    _stdout, stderr, status = run_cli("-o", "123p,333s", "-c", "4444m", "456m789s1z")
    refute_predicate status, :success?
    assert_equal 1, status.exitstatus
    assert_includes stderr, "Error: hand plus 3 melds exceeds 4 melds and 1 head"
  end

  def test_excess_total_tiles_with_one_meld_uses_singular_noun
    _stdout, stderr, status = run_cli("-c", "1111m", "234567m234567p")
    refute_predicate status, :success?
    assert_equal 1, status.exitstatus
    assert_includes stderr, "Error: hand plus 1 meld exceeds 4 melds and 1 head"
  end

  def test_oversized_stdin_line_exits_with_error
    oversized_line = "1" * (PaiCalc::Hand::MAX_MPSZ_BYTES * 2)
    _stdout, stderr, status = Open3.capture3(
      RbConfig.ruby, EXE_PATH, stdin_data: oversized_line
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

  # Open3 tags captured output with Encoding.default_external, which is US-ASCII under a C locale.
  def run_cli(*)
    stdout, stderr, status = Open3.capture3(RbConfig.ruby, EXE_PATH, *)
    [stdout.force_encoding(Encoding::UTF_8), stderr.force_encoding(Encoding::UTF_8), status]
  end
end
