# frozen_string_literal: true

require "tmpdir"
require_relative "test_helper"

class LutCacheTest < Minitest::Test
  include PaiCalc

  def test_binary_cache_roundtrip_and_corruption_recovery
    Dir.mktmpdir("paicalc_lut_cache_test") do |cache_dir|
      # 1. Cold build writes cache file atomically
      LUT.reset!
      LUT.build!(cache: true, cache_dir: cache_dir)
      refute LUT.loaded_from_cache?

      expected_suit = LUT.suit_lut
      expected_honor = LUT.honor_lut
      path = LUT.cache_path(cache_dir: cache_dir)
      assert File.file?(path), "Expected cache file at #{path}"

      # 2. Warm reload loads bit-for-bit identical frozen arrays from cache
      LUT.reset!
      LUT.build!(cache: true, cache_dir: cache_dir)
      assert LUT.loaded_from_cache?
      assert LUT.suit_lut.frozen?
      assert LUT.honor_lut.frozen?
      assert_equal expected_suit, LUT.suit_lut
      assert_equal expected_honor, LUT.honor_lut

      # 3. Corrupted cache file triggers safe rebuild and self-heals
      File.binwrite(path, "CORRUPTED")
      LUT.reset!
      LUT.build!(cache: true, cache_dir: cache_dir)
      refute LUT.loaded_from_cache?
      assert_equal expected_suit, LUT.suit_lut
      assert_equal expected_honor, LUT.honor_lut

      # Healed file loads cleanly on next boot
      LUT.reset!
      LUT.build!(cache: true, cache_dir: cache_dir)
      assert LUT.loaded_from_cache?
    end
  ensure
    PaiCalc.boot!
  end

  def test_cache_bypass_and_unwritable_dir_fallback
    Dir.mktmpdir("paicalc_lut_cache_disabled") do |cache_dir|
      # Explicit cache: false skips reading and writing
      LUT.reset!
      LUT.build!(cache: false, cache_dir: cache_dir)
      refute LUT.loaded_from_cache?
      refute File.exist?(LUT.cache_path(cache_dir: cache_dir))

      # Unwritable path (file posing as directory) falls back silently without error
      blocker_file = File.join(cache_dir, "not_a_directory")
      File.write(blocker_file, "x")
      LUT.reset!
      LUT.build!(cache: true, cache_dir: blocker_file)
      assert LUT.built?
      refute LUT.loaded_from_cache?
    end
  ensure
    PaiCalc.boot!
  end

  def test_concurrent_build_is_thread_safe
    Dir.mktmpdir("paicalc_lut_concurrent") do |cache_dir|
      # Prime cache once, then race multiple threads against warm load
      LUT.reset!
      LUT.build!(cache: true, cache_dir: cache_dir)
      expected_suit = LUT.suit_lut
      expected_honor = LUT.honor_lut

      LUT.reset!
      threads =
        Array.new(4) do
          Thread.new do
            LUT.build!(cache: true, cache_dir: cache_dir)
            [LUT.suit_lut, LUT.honor_lut]
          end
        end

      results = threads.map(&:value)
      assert LUT.built?
      results.each do |suit, honor|
        assert_same results.first[0], suit
        assert_same results.first[1], honor
        assert_equal expected_suit, suit
        assert_equal expected_honor, honor
      end
    end
  ensure
    PaiCalc.boot!
  end
end
