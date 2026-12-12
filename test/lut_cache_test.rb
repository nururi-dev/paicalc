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
      expected_zihai = LUT.zihai_lut
      path = LUT.cache_path(cache_dir: cache_dir)
      assert File.file?(path), "Expected cache file at #{path}"

      # 2. Warm reload loads bit-for-bit identical frozen arrays from cache
      LUT.reset!
      LUT.build!(cache: true, cache_dir: cache_dir)
      assert LUT.loaded_from_cache?
      assert LUT.suit_lut.frozen?
      assert LUT.zihai_lut.frozen?
      assert_equal expected_suit, LUT.suit_lut
      assert_equal expected_zihai, LUT.zihai_lut

      # 3. Corrupted cache file triggers safe rebuild and self-heals
      File.binwrite(path, "CORRUPTED")
      LUT.reset!
      LUT.build!(cache: true, cache_dir: cache_dir)
      refute LUT.loaded_from_cache?
      assert_equal expected_suit, LUT.suit_lut
      assert_equal expected_zihai, LUT.zihai_lut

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

  def test_cache_save_prunes_stale_cache_files
    Dir.mktmpdir("paicalc_lut_prune_test") do |cache_dir|
      stale = %w[lut_000000000000.bin lut_000000000000.bin.tmp.1.2]
      unrelated = %w[lut_custom.bin notes.txt]
      (stale + unrelated).each { |name| File.write(File.join(cache_dir, name), "x") }

      LUT.reset!
      LUT.build!(cache: true, cache_dir: cache_dir)
      current = File.basename(LUT.cache_path(cache_dir: cache_dir))
      assert_equal [current, *unrelated].sort, Dir.children(cache_dir).sort

      # A warm load does not scan the directory
      File.write(File.join(cache_dir, stale.first), "x")
      LUT.reset!
      LUT.build!(cache: true, cache_dir: cache_dir)
      assert_includes Dir.children(cache_dir), stale.first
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
      expected_zihai = LUT.zihai_lut

      LUT.reset!
      threads =
        Array.new(4) do
          Thread.new do
            LUT.build!(cache: true, cache_dir: cache_dir)
            [LUT.suit_lut, LUT.zihai_lut]
          end
        end

      results = threads.map(&:value)
      assert LUT.built?
      results.each do |suit, zihai|
        assert_same results.first[0], suit
        assert_same results.first[1], zihai
        assert_equal expected_suit, suit
        assert_equal expected_zihai, zihai
      end
    end
  ensure
    PaiCalc.boot!
  end

  def test_cache_path_changes_when_hand_source_changes
    Dir.mktmpdir("paicalc_lut_digest_test") do |cache_dir|
      LUT.reset!
      original_path = LUT.cache_path(cache_dir: cache_dir)

      hand_path = File.expand_path("../lib/paicalc/hand.rb", __dir__)
      mutated_path =
        with_mutated_source_file(hand_path, "\n# mutated\n") do
          LUT.reset!
          LUT.cache_path(cache_dir: cache_dir)
        end

      refute_equal original_path, mutated_path
    end
  ensure
    LUT.reset!
    PaiCalc.boot!
  end

  def test_cache_path_changes_when_tile_source_changes
    Dir.mktmpdir("paicalc_lut_tile_digest_test") do |cache_dir|
      LUT.reset!
      original_path = LUT.cache_path(cache_dir: cache_dir)

      tile_path = File.expand_path("../lib/paicalc/tile.rb", __dir__)
      mutated_path =
        with_mutated_source_file(tile_path, "\n# mutated\n") do
          LUT.reset!
          LUT.cache_path(cache_dir: cache_dir)
        end

      refute_equal original_path, mutated_path
    end
  ensure
    LUT.reset!
    PaiCalc.boot!
  end

  private

  def with_mutated_source_file(target_path, suffix)
    original_binread = File.method(:binread)
    singleton = File.singleton_class
    singleton.define_method(:binread) do |path, *args, **kwargs|
      bytes = original_binread.call(path, *args, **kwargs)
      (path == target_path) ? "#{bytes}#{suffix}" : bytes
    end
    yield
  ensure
    singleton.remove_method(:binread)
  end
end
