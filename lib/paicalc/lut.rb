# frozen_string_literal: true

require "digest"
require "fileutils"

module PaiCalc
  # Precomputed O(1) Lookup Tables for single-suit and zihai-suit shanten DP vectors.
  #
  # Sizes:
  #   SUIT_LUT:  5^9 = 1,953,125 Fixnum entries (~15.6 MB) — shared across Manzu, Pinzu, Souzu
  #   ZIHAI_LUT: 5^7 =    78,125 Fixnum entries (~0.6 MB)  — for zihai (East..Red)
  #
  # Each entry is a single 58-bit positive Fixnum (zero nested arrays / zero child objects):
  #   bits  0..24: 5 lanes x 5 bits -> A[0..4] = min tiles to add for k melds, 0 head (value 0..14)
  #   bits 25..49: 5 lanes x 5 bits -> B[0..4] = min tiles to add for k melds, 1 head (value 0..14)
  #   bits 50..53: pairs = count of distinct tile kinds with count >= 2 (0..9)
  #   bits 54..57: kinds = count of distinct tile kinds with count >= 1 (0..9)
  #
  # Construction uses a separable 1D distance transform along each tile rank with
  # 10-lane 5-bit SWAR (SIMD Within A Register) parallel min.
  module LUT
    SUIT_SIZE = 1_953_125 # 5^9
    ZIHAI_SIZE = 78_125   # 5^7

    # --- Shared Lane & Summary Bit Layout (consumed by Shanten) ---
    LANE_BITS = 5
    LANE_COUNT = 10
    LANE_VALUE_BITS = 4
    LANE_MASK = (1 << LANE_VALUE_BITS) - 1
    HEAD_LANE_OFFSET = 5

    NO_HEAD_MELDS_1_SHIFT = 1 * LANE_BITS
    NO_HEAD_MELDS_2_SHIFT = 2 * LANE_BITS
    NO_HEAD_MELDS_3_SHIFT = 3 * LANE_BITS
    NO_HEAD_MELDS_4_SHIFT = 4 * LANE_BITS
    WITH_HEAD_MELDS_0_SHIFT = HEAD_LANE_OFFSET * LANE_BITS
    WITH_HEAD_MELDS_1_SHIFT = (HEAD_LANE_OFFSET + 1) * LANE_BITS
    WITH_HEAD_MELDS_2_SHIFT = (HEAD_LANE_OFFSET + 2) * LANE_BITS
    WITH_HEAD_MELDS_3_SHIFT = (HEAD_LANE_OFFSET + 3) * LANE_BITS
    WITH_HEAD_MELDS_4_SHIFT = (HEAD_LANE_OFFSET + 4) * LANE_BITS

    PAIRS_SHIFT = 50
    KINDS_SHIFT = 54
    SUMMARY_MASK = 0xF
    PAIR_UNIT = 1 << PAIRS_SHIFT
    KIND_UNIT = 1 << KINDS_SHIFT

    # --- Packed 10-Lane Bitwise Arithmetic Constants ---
    # Each of the 10 lanes occupies 5 bits: [1 guard bit | 4-bit value 0..15].
    # The guard bit isolates adjacent lanes during parallel subtraction (SWAR).
    ALL_LANES_ONE = (0...LANE_COUNT).reduce(0) { |accumulator, lane| accumulator | (1 << (lane * LANE_BITS)) }
    ALL_LANES_GUARD_BIT = ALL_LANES_ONE << LANE_VALUE_BITS
    ALL_LANES_INFINITY = ALL_LANES_ONE * LANE_MASK

    BASE_RADIX = 5
    MAX_MELDS = Hand::MAX_MELDS
    TRIPLET_TILES = Hand::TRIPLET_TILES
    HEAD_TILES = Hand::HEAD_TILES
    MAX_COPIES_BEFORE_HEAD = Hand::MAX_TILE_COPIES - HEAD_TILES
    SEQUENCE_START_COUNT = Tile::SEQUENCE_MAX_START_RANK + 1 # 123..789 (7 sequences)
    SUIT_MELD_CHOICES = Tile::SUIT_RANK_COUNT + SEQUENCE_START_COUNT # 9 triplets + 7 sequences

    # Bit-position masks across nine 3-bit tile-count slots (used to verify every slot <= 4)
    SLOT_BIT2_MASK = 0x4924924 # 0b100 repeated 9 times
    SLOT_BIT1_MASK = 0x2492492 # 0b010 repeated 9 times
    SLOT_BIT0_MASK = 0x1249249 # 0b001 repeated 9 times

    BASE5_WEIGHTS = Hand::BASE5_WEIGHTS
    COUNT_BITS = Hand::COUNT_BITS_PER_RANK
    COUNT_MASK = Hand::COUNT_MASK

    CACHE_MAGIC = "PAICALC_LUT\x01".b.freeze
    CACHE_HEADER_BYTES = CACHE_MAGIC.bytesize
    UINT64_BYTES = 8
    CACHE_DIGEST_LENGTH = 12
    CACHE_FILE_PATTERN = /\Alut_\h{#{CACHE_DIGEST_LENGTH}}\.bin(?:\z|\.tmp\.)/
    EXPECTED_CACHE_BYTES = CACHE_HEADER_BYTES + ((SUIT_SIZE + ZIHAI_SIZE) * UINT64_BYTES)
    ZIHAI_CACHE_OFFSET = CACHE_HEADER_BYTES + (SUIT_SIZE * UINT64_BYTES)
    TABLE_SOURCE_FILES = [
      __FILE__,
      File.expand_path("tile.rb", __dir__),
      File.expand_path("hand.rb", __dir__)
    ].freeze

    private_constant :BASE_RADIX, :MAX_MELDS, :TRIPLET_TILES, :HEAD_TILES, :MAX_COPIES_BEFORE_HEAD,
                     :SUIT_MELD_CHOICES, :SEQUENCE_START_COUNT,
                     :SLOT_BIT2_MASK, :SLOT_BIT1_MASK, :SLOT_BIT0_MASK, :COUNT_BITS, :COUNT_MASK,
                     :CACHE_MAGIC, :CACHE_HEADER_BYTES, :UINT64_BYTES, :CACHE_DIGEST_LENGTH,
                     :CACHE_FILE_PATTERN, :EXPECTED_CACHE_BYTES, :ZIHAI_CACHE_OFFSET, :TABLE_SOURCE_FILES

    @suit_lut = nil
    @zihai_lut = nil
    @loaded_from_cache = false
    @source_digest = nil
    @build_mutex = Mutex.new

    class << self
      def suit_lut
        build! unless @suit_lut
        @suit_lut
      end

      def zihai_lut
        build! unless @zihai_lut
        @zihai_lut
      end

      def built? = !@suit_lut.nil? && !@zihai_lut.nil?

      def loaded_from_cache? = @loaded_from_cache

      def cache_path(cache_dir: nil)
        directory = resolve_cache_dir(cache_dir)
        return nil unless directory

        File.join(directory, "lut_#{source_digest}.bin")
      end

      def build!(cache: true, cache_dir: nil)
        return if built?

        @build_mutex.synchronize do
          return if built?

          use_cache = cache && !cache_disabled_by_env?
          path = use_cache ? cache_path(cache_dir: cache_dir) : nil
          return if path && load_from_cache(path)

          suit_table = build_suit_table
          zihai_table = build_zihai_table
          @suit_lut = suit_table
          @zihai_lut = zihai_table
          @loaded_from_cache = false
          save_to_cache(path) if path
          nil
        end
      end

      def reset!
        @build_mutex.synchronize do
          @suit_lut = nil
          @zihai_lut = nil
          @loaded_from_cache = false
          @source_digest = nil
        end
      end

      private

      def cache_disabled_by_env?
        value = ENV.fetch("PAICALC_NO_CACHE", "")
        (value == "1") || value.casecmp?("true")
      end

      def resolve_cache_dir(explicit_dir)
        return explicit_dir unless explicit_dir.nil? || explicit_dir.empty?

        env_dir = ENV.fetch("PAICALC_CACHE_DIR", "")
        return env_dir unless env_dir.empty?

        xdg_cache = ENV.fetch("XDG_CACHE_HOME", "")
        base_dir = xdg_cache.empty? ? File.join(Dir.home, ".cache") : xdg_cache
        File.join(base_dir, "paicalc")
      rescue ArgumentError
        nil
      end

      def source_digest
        return @source_digest if @source_digest

        digest = Digest::SHA256.new
        digest.update(PaiCalc::VERSION)
        TABLE_SOURCE_FILES.each do |path|
          digest.update("\0")
          digest.update(File.binread(path))
        end
        @source_digest = digest.hexdigest[0, CACHE_DIGEST_LENGTH]
      end

      def load_from_cache(path)
        return false unless File.file?(path)

        raw = File.binread(path)
        valid_cache = (raw.bytesize == EXPECTED_CACHE_BYTES) && (raw.byteslice(0, CACHE_HEADER_BYTES) == CACHE_MAGIC)
        return false unless valid_cache

        suit_table = raw.unpack("Q<#{SUIT_SIZE}", offset: CACHE_HEADER_BYTES).freeze
        zihai_table = raw.unpack("Q<#{ZIHAI_SIZE}", offset: ZIHAI_CACHE_OFFSET).freeze
        @suit_lut = suit_table
        @zihai_lut = zihai_table
        @loaded_from_cache = true
        true
      rescue SystemCallError, IOError
        false
      end

      def save_to_cache(path)
        FileUtils.mkdir_p(File.dirname(path))
        temp_path = "#{path}.tmp.#{Process.pid}.#{Thread.current.object_id}"
        File.open(temp_path, "wb") do |file|
          file.write(CACHE_MAGIC)
          file.write(@suit_lut.pack("Q<*"))
          file.write(@zihai_lut.pack("Q<*"))
        end
        File.rename(temp_path, path)
        prune_stale_cache_files(path)
      rescue SystemCallError, IOError
        FileUtils.rm_f(temp_path) if temp_path
      end

      # Keeps only the current digest's cache file. Any other version sharing the
      # directory rebuilds its own file on its next boot.
      # Deleting a temp file another process is still writing only makes that
      # process skip its save; this process just saved the same table.
      def prune_stale_cache_files(current_path)
        directory = File.dirname(current_path)
        current_name = File.basename(current_path)

        Dir.each_child(directory) do |name|
          stale_cache_file = CACHE_FILE_PATTERN.match?(name) && (name != current_name)
          File.delete(File.join(directory, name)) if stale_cache_file
        rescue SystemCallError, IOError
          next
        end
      rescue SystemCallError, IOError
        nil
      end

      def build_suit_table
        table = Array.new(SUIT_SIZE, ALL_LANES_INFINITY)
        seed_suit_exact_states(table)
        propagate_min_distances!(table, Tile::SUIT_RANK_COUNT, SUIT_SIZE)
        pack_pairs_and_kinds!(table, Tile::SUIT_RANK_COUNT)
        table.freeze
      end

      def build_zihai_table
        table = Array.new(ZIHAI_SIZE, ALL_LANES_INFINITY)
        seed_zihai_exact_states(table)
        propagate_min_distances!(table, Tile::ZIHAI_RANK_COUNT, ZIHAI_SIZE)
        pack_pairs_and_kinds!(table, Tile::ZIHAI_RANK_COUNT)
        table.freeze
      end

      # Enumerates all exact valid multisets of (k melds, h head) with 0 <= count[r] <= 4
      # for a 9-rank number suit and sets their corresponding lane to 0.
      def seed_suit_exact_states(table)
        meld_index_deltas = Array.new(SUIT_MELD_CHOICES)
        meld_count_deltas = Array.new(SUIT_MELD_CHOICES)

        rank = 0
        while rank < Tile::SUIT_RANK_COUNT
          meld_index_deltas[rank] = TRIPLET_TILES * BASE5_WEIGHTS[rank]
          meld_count_deltas[rank] = TRIPLET_TILES << (rank * COUNT_BITS)
          rank += 1
        end

        rank = 0
        while rank < SEQUENCE_START_COUNT
          slot = Tile::SUIT_RANK_COUNT + rank
          meld_index_deltas[slot] = BASE5_WEIGHTS[rank] + BASE5_WEIGHTS[rank + 1] + BASE5_WEIGHTS[rank + 2]
          meld_count_deltas[slot] =
            (1 << (rank * COUNT_BITS)) |
            (1 << ((rank + 1) * COUNT_BITS)) |
            (1 << ((rank + 2) * COUNT_BITS))
          rank += 1
        end

        seed_suit_recursive(table, 0, 0, 0, 0, meld_index_deltas, meld_count_deltas)
      end

      def seed_suit_recursive(table, melds_used, start_meld, index, counts, meld_index_deltas, meld_count_deltas)
        no_head_clear_mask = ~(LANE_MASK << (melds_used * LANE_BITS))
        table[index] &= no_head_clear_mask

        with_head_clear_mask = ~(LANE_MASK << ((HEAD_LANE_OFFSET + melds_used) * LANE_BITS))
        rank = 0
        while rank < Tile::SUIT_RANK_COUNT
          copies = (counts >> (rank * COUNT_BITS)) & COUNT_MASK
          if copies <= MAX_COPIES_BEFORE_HEAD
            head_index = index + (HEAD_TILES * BASE5_WEIGHTS[rank])
            table[head_index] &= with_head_clear_mask
          end
          rank += 1
        end

        return if melds_used == MAX_MELDS

        meld = start_meld
        while meld < SUIT_MELD_CHOICES
          next_counts = counts + meld_count_deltas[meld]
          if all_counts_within_four?(next_counts)
            seed_suit_recursive(
              table,
              melds_used + 1,
              meld,
              index + meld_index_deltas[meld],
              next_counts,
              meld_index_deltas,
              meld_count_deltas
            )
          end
          meld += 1
        end
      end

      # Verifies in parallel that every 3-bit slot in a 9-rank count bitfield is <= 4.
      # Adding at most 3 to a value <= 4 stays within 0..7 (no carry across 3-bit slots).
      # A 3-bit value x is >= 5 iff bit 2 is 1 AND (bit 1 OR bit 0) is 1.
      def all_counts_within_four?(counts)
        has_bit2 = counts & SLOT_BIT2_MASK
        has_low_bits = ((counts & SLOT_BIT1_MASK) << 1) | ((counts & SLOT_BIT0_MASK) << 2)
        has_bit2.nobits?(has_low_bits)
      end

      # Enumerates all exact valid multisets of (k triplets, h head) for 7 zihai kinds.
      def seed_zihai_exact_states(table)
        seed_zihai_recursive(table, 0, 0, 0, 0)
      end

      def seed_zihai_recursive(table, melds_used, start_rank, index, used_mask)
        no_head_clear_mask = ~(LANE_MASK << (melds_used * LANE_BITS))
        table[index] &= no_head_clear_mask

        with_head_clear_mask = ~(LANE_MASK << ((HEAD_LANE_OFFSET + melds_used) * LANE_BITS))
        rank = 0
        while rank < Tile::ZIHAI_RANK_COUNT
          rank_unused = used_mask.nobits?(1 << rank)
          table[index + (HEAD_TILES * BASE5_WEIGHTS[rank])] &= with_head_clear_mask if rank_unused
          rank += 1
        end

        return if melds_used == MAX_MELDS

        rank = start_rank
        while rank < Tile::ZIHAI_RANK_COUNT
          seed_zihai_recursive(
            table,
            melds_used + 1,
            rank + 1,
            index + (TRIPLET_TILES * BASE5_WEIGHTS[rank]),
            used_mask | (1 << rank)
          )
          rank += 1
        end
      end

      # Separable 1D distance transform along each tile rank dimension (0...rank_count).
      # Computes exact D_c(k, h) = min_t (f(t) + sum_r max(0, t_r - c_r)) across all 10 lanes in parallel.
      def propagate_min_distances!(table, rank_count, size)
        dimension = 0
        while dimension < rank_count
          propagate_dimension!(table, BASE5_WEIGHTS[dimension], size)
          dimension += 1
        end
      end

      def propagate_dimension!(table, stride, size)
        lanes_one = ALL_LANES_ONE
        lanes_infinity = ALL_LANES_INFINITY
        block = stride * BASE_RADIX
        base = 0

        while base < size
          index0 = base
          limit = base + stride
          while index0 < limit
            index1 = index0 + stride
            index2 = index1 + stride
            index3 = index2 + stride
            index4 = index3 + stride

            value0 = table[index0]
            value1 = table[index1]
            value2 = table[index2]
            value3 = table[index3]
            value4 = table[index4]

            # Skip lines where every element is still infinity across all 10 lanes
            if (value0 & value1 & value2 & value3 & value4) != lanes_infinity
              # Forward pass: t <= c (surplus tiles cost 0)
              value1 = packed_lanes_min(value1, value0)
              value2 = packed_lanes_min(value2, value1)
              value3 = packed_lanes_min(value3, value2)
              value4 = packed_lanes_min(value4, value3)

              # Backward pass: t > c (each missing tile costs +1)
              value3 = packed_lanes_min(value3, value4 + lanes_one)
              value2 = packed_lanes_min(value2, value3 + lanes_one)
              value1 = packed_lanes_min(value1, value2 + lanes_one)
              value0 = packed_lanes_min(value0, value1 + lanes_one)

              table[index0] = value0
              table[index1] = value1
              table[index2] = value2
              table[index3] = value3
              table[index4] = value4
            end

            index0 += 1
          end
          base += block
        end
      end

      # Element-wise minimum across all 10 packed 5-bit lanes in one Fixnum
      # (current lanes in 0..15, candidate lanes in 0..16; guard bit prevents cross-lane borrow).
      def packed_lanes_min(current, candidate)
        difference = (current | ALL_LANES_GUARD_BIT) - candidate
        candidate_wins_bits = difference & ALL_LANES_GUARD_BIT
        select_candidate_mask = candidate_wins_bits - (candidate_wins_bits >> LANE_VALUE_BITS)
        current ^ ((current ^ candidate) & select_candidate_mask)
      end

      # Packs pairs (bits 50..53) and kinds (bits 54..57) into every LUT entry without division/modulo.
      def pack_pairs_and_kinds!(table, rank_count)
        low_ranks = rank_count / 2
        high_ranks = rank_count - low_ranks
        low_size = BASE5_WEIGHTS[low_ranks]
        high_size = BASE5_WEIGHTS[high_ranks]

        low_summary = build_summary_subtable(low_ranks)
        high_summary =
          if low_ranks == high_ranks
            low_summary
          else
            build_summary_subtable(high_ranks)
          end

        high = 0
        while high < high_size
          base = high * low_size
          high_bits = high_summary[high]
          low = 0
          while low < low_size
            table[base + low] |= (high_bits + low_summary[low])
            low += 1
          end
          high += 1
        end
      end

      def build_summary_subtable(ranks)
        entries = [0]
        single_tile_delta = KIND_UNIT
        pair_or_more_delta = KIND_UNIT | PAIR_UNIT

        rank = 0
        while rank < ranks
          previous_length = entries.length
          expanded = Array.new(previous_length * BASE_RADIX)
          index = 0
          while index < previous_length
            base_value = entries[index]
            expanded[index] = base_value
            expanded[index + previous_length] = base_value + single_tile_delta
            expanded[index + (previous_length * 2)] = base_value + pair_or_more_delta
            expanded[index + (previous_length * 3)] = base_value + pair_or_more_delta
            expanded[index + (previous_length * 4)] = base_value + pair_or_more_delta
            index += 1
          end
          entries = expanded
          rank += 1
        end
        entries
      end
    end
  end
end
