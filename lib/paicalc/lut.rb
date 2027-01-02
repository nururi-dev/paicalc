# frozen_string_literal: true

require "digest"
require "fileutils"

module PaiCalc
  # Precomputed O(1) lookup tables for shanten.
  #
  # What a suit contributes to the regular form (4 melds + 1 head) is fully described by 10 numbers: the
  # tiles still missing for 0..4 melds, without and with a head. Over every tile-count pattern of a suit
  # or the zihai, these 10 numbers form only 130 distinct sets, called pattern classes. Merging suits adds
  # 50 more, so one small table can hold the result of every merge.
  #
  #   patterns: frozen binary String, 2 bytes per pattern (5^9 suit patterns, then 5^7 zihai patterns)
  #     byte 0: pattern class
  #     byte 1: id of the tile summary
  #   tables: frozen Array of Fixnums
  #     [summary id]           tile summary: kinds, pairs, orphan kinds, and orphan pairs. The summaries of
  #                            four suits add up to the summary of the hand without a carry.
  #     [row + pattern class]  merge of the row's class with one more suit:
  #       bits  0..24: 5 lanes x 5 bits -> tiles missing for 0..4 melds with 1 head
  #       bits 25..  : row of the merged class
  #
  # The builder works on packed entries of 10 lanes x 5 bits:
  #   bits  0..24: A[0..4] = min tiles to add for k melds, 0 head (value 0..14)
  #   bits 25..49: B[0..4] = min tiles to add for k melds, 1 head (value 0..14)
  # It fills them with a separable 1D distance transform along each tile rank, using
  # 10-lane 5-bit SWAR (SIMD Within A Register) parallel min.
  module LUT
    SUIT_SIZE = 1_953_125 # 5^9
    ZIHAI_SIZE = 78_125   # 5^7

    # --- Layout of `patterns` ---
    BYTES_PER_PATTERN = 2
    ZIHAI_PATTERNS_OFFSET = SUIT_SIZE * BYTES_PER_PATTERN
    PATTERNS_BYTES = (SUIT_SIZE + ZIHAI_SIZE) * BYTES_PER_PATTERN

    # --- Layout of `tables` ---
    CLASS_BITS = 8
    MERGED_CLASS_COUNT = 180 # 130 classes of a single suit + 50 that only merging produces
    FIRST_ROW = 1 << CLASS_BITS
    TABLES_SIZE = FIRST_ROW + (MERGED_CLASS_COUNT << CLASS_BITS)

    LANE_BITS = 5
    LANE_COUNT = 10
    LANE_VALUE_BITS = 4
    LANE_MASK = (1 << LANE_VALUE_BITS) - 1
    HEAD_LANE_OFFSET = 5
    WITH_HEAD_LANES_SHIFT = HEAD_LANE_OFFSET * LANE_BITS
    ROW_SHIFT = HEAD_LANE_OFFSET * LANE_BITS

    KINDS_MASK = 0x3F
    PAIRS_SHIFT = 6
    PAIRS_MASK = 0x3F
    ORPHAN_KINDS_SHIFT = 12
    ORPHAN_KINDS_MASK = 0xF
    ORPHAN_PAIRS_SHIFT = 16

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

    CACHE_MAGIC = "PAICALC_LUT\x02".b.freeze
    CACHE_HEADER_BYTES = CACHE_MAGIC.bytesize
    UINT64_BYTES = 8
    CACHE_DIGEST_LENGTH = 12
    CACHE_FILE_PATTERN = /\Alut_\h{#{CACHE_DIGEST_LENGTH}}\.bin(?:\z|\.tmp\.)/
    TABLES_BYTES = TABLES_SIZE * UINT64_BYTES
    TABLE_SOURCE_FILES = [
      __FILE__,
      File.expand_path("tile.rb", __dir__),
      File.expand_path("hand.rb", __dir__)
    ].freeze

    private_constant :BYTES_PER_PATTERN, :PATTERNS_BYTES, :MERGED_CLASS_COUNT, :TABLES_SIZE,
                     :LANE_COUNT, :LANE_VALUE_BITS, :HEAD_LANE_OFFSET, :WITH_HEAD_LANES_SHIFT,
                     :ALL_LANES_ONE, :ALL_LANES_GUARD_BIT, :ALL_LANES_INFINITY,
                     :BASE_RADIX, :MAX_MELDS, :TRIPLET_TILES, :HEAD_TILES, :MAX_COPIES_BEFORE_HEAD,
                     :SUIT_MELD_CHOICES, :SEQUENCE_START_COUNT,
                     :SLOT_BIT2_MASK, :SLOT_BIT1_MASK, :SLOT_BIT0_MASK, :COUNT_BITS, :COUNT_MASK,
                     :CACHE_MAGIC, :CACHE_HEADER_BYTES, :UINT64_BYTES, :CACHE_DIGEST_LENGTH,
                     :CACHE_FILE_PATTERN, :TABLES_BYTES, :TABLE_SOURCE_FILES

    @patterns = nil
    @tables = nil
    @loaded_from_cache = false
    @source_digest = nil
    @build_mutex = Mutex.new

    class << self
      def patterns
        build! unless @patterns
        @patterns
      end

      def tables
        build! unless @tables
        @tables
      end

      def built? = !@patterns.nil? && !@tables.nil?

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
          path = use_cache ? cache_path(cache_dir:) : nil
          return if path && load_from_cache(path)

          @patterns, @tables = build_patterns_and_tables
          @loaded_from_cache = false
          save_to_cache(path) if path
          nil
        end
      end

      def reset!
        @build_mutex.synchronize do
          @patterns = nil
          @tables = nil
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

        File.open(path, "rb") do |file|
          return false unless file.read(CACHE_HEADER_BYTES) == CACHE_MAGIC

          patterns = file.read(PATTERNS_BYTES)
          packed_tables = file.read(TABLES_BYTES)
          complete = (patterns&.bytesize == PATTERNS_BYTES) && (packed_tables&.bytesize == TABLES_BYTES) && file.eof?
          return false unless complete

          @patterns = patterns.freeze
          @tables = packed_tables.unpack("Q<*").freeze
        end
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
          file.write(@patterns)
          file.write(@tables.pack("Q<*"))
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

      def build_patterns_and_tables
        class_ids = {}
        summary_ids = {}
        patterns = pack_patterns!(build_suit_entries, summaries: suit_summaries, class_ids:, summary_ids:)
        patterns << pack_patterns!(build_zihai_entries, summaries: zihai_summaries, class_ids:, summary_ids:)
        [patterns.freeze, build_tables(class_ids, summary_ids).freeze]
      end

      # Replaces each entry with its class and summary id, and returns them as 2 bytes per pattern.
      # Frees the 16 MB of suit entries right away instead of leaving them to the next GC.
      def pack_patterns!(entries, summaries:, class_ids:, summary_ids:)
        low_summaries, high_summaries = summaries
        distinct_low_summaries = low_summaries.uniq
        low_slots = low_summaries.map { |summary| distinct_low_summaries.index(summary) }
        previous_entry = nil
        class_id = 0
        index = 0
        high_summaries.each do |high_summary|
          summary_bytes =
            distinct_low_summaries.map do |low_summary|
              (summary_ids[high_summary + low_summary] ||= summary_ids.size) << CLASS_BITS
            end
          low_slots.each do |slot|
            entry = entries[index]
            if entry != previous_entry # 3 of 4 patterns repeat the entry before them
              class_id = class_ids[entry] ||= class_ids.size
              previous_entry = entry
            end
            entries[index] = class_id | summary_bytes[slot]
            index += 1
          end
        end
        packed = entries.pack("v*")
        entries.clear
        packed
      end

      def build_tables(class_ids, summary_ids)
        fail "#{summary_ids.size} tile summaries exceed the #{FIRST_ROW} ids" if summary_ids.size > FIRST_ROW

        tables = Array.new(TABLES_SIZE, 0)
        summary_ids.each { |summary, id| tables[id] = summary }

        single_suit_entries = class_ids.keys
        entries = class_ids.keys
        class_id = 0
        while class_id < entries.size # merging appends the classes it discovers
          row = row_for(class_id)
          single_suit_entries.each_with_index do |suit_entry, suit_class|
            merged = merge_entries(entries[class_id], suit_entry)
            merged_class = class_ids[merged] ||= class_ids.size
            entries[merged_class] = merged
            tables[row + suit_class] = (merged >> WITH_HEAD_LANES_SHIFT) | (row_for(merged_class) << ROW_SHIFT)
          end
          class_id += 1
        end
        fail "#{class_ids.size} classes, expected #{MERGED_CLASS_COUNT}" unless class_ids.size == MERGED_CLASS_COUNT

        tables
      end

      def row_for(class_id) = FIRST_ROW + (class_id << CLASS_BITS)

      # Min-plus convolution: for every meld count, tries each split of the melds between the two sides,
      # with the head on neither side, the left side, or the right side.
      def merge_entries(left, right)
        merged = 0
        melds = 0
        while melds <= MAX_MELDS
          no_head = LANE_MASK
          with_head = LANE_MASK
          left_melds = 0
          while left_melds <= melds
            right_melds = melds - left_melds
            left_no_head = lane(left, left_melds)
            right_no_head = lane(right, right_melds)
            no_head = [no_head, left_no_head + right_no_head].min
            with_head = [
              with_head,
              lane(left, HEAD_LANE_OFFSET + left_melds) + right_no_head,
              left_no_head + lane(right, HEAD_LANE_OFFSET + right_melds)
            ].min
            left_melds += 1
          end
          merged |= (no_head << (melds * LANE_BITS)) | (with_head << ((HEAD_LANE_OFFSET + melds) * LANE_BITS))
          melds += 1
        end
        merged
      end

      def lane(entry, number) = (entry >> (number * LANE_BITS)) & LANE_MASK

      def suit_summaries
        orphan_ranks = [Tile::TERMINAL_LOW_RANK, Tile::TERMINAL_HIGH_RANK]
        [summaries_for_ranks(0...4, orphan_ranks), summaries_for_ranks(4...Tile::SUIT_RANK_COUNT, orphan_ranks)]
      end

      def zihai_summaries
        orphan_ranks = (0...Tile::ZIHAI_RANK_COUNT)
        [summaries_for_ranks(0...3, orphan_ranks), summaries_for_ranks(3...Tile::ZIHAI_RANK_COUNT, orphan_ranks)]
      end

      # Tile summaries of every count pattern over the given ranks, in base-5 index order.
      def summaries_for_ranks(ranks, orphan_ranks)
        ranks.reduce([0]) do |summaries, rank|
          orphan = orphan_ranks.include?(rank) ? 1 : 0
          one_copy = 1 | (orphan << ORPHAN_KINDS_SHIFT)
          more_copies = one_copy | (1 << PAIRS_SHIFT) | (orphan << ORPHAN_PAIRS_SHIFT)
          [0, one_copy, more_copies, more_copies, more_copies].flat_map do |added|
            summaries.map { |summary| summary + added }
          end
        end
      end

      def build_suit_entries
        entries = Array.new(SUIT_SIZE, ALL_LANES_INFINITY)
        seed_suit_exact_states(entries)
        propagate_min_distances!(entries, rank_count: Tile::SUIT_RANK_COUNT, size: SUIT_SIZE)
        entries
      end

      def build_zihai_entries
        entries = Array.new(ZIHAI_SIZE, ALL_LANES_INFINITY)
        seed_zihai_exact_states(entries)
        propagate_min_distances!(entries, rank_count: Tile::ZIHAI_RANK_COUNT, size: ZIHAI_SIZE)
        entries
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

        seed_suit_recursive(
          table, melds_used: 0, start_meld: 0, index: 0, counts: 0, meld_index_deltas:, meld_count_deltas:
        )
      end

      def seed_suit_recursive(table, melds_used:, start_meld:, index:, counts:, meld_index_deltas:, meld_count_deltas:)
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
              melds_used: melds_used + 1,
              start_meld: meld,
              index: index + meld_index_deltas[meld],
              counts: next_counts,
              meld_index_deltas:,
              meld_count_deltas:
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
        seed_zihai_recursive(table, melds_used: 0, start_rank: 0, index: 0, used_mask: 0)
      end

      def seed_zihai_recursive(table, melds_used:, start_rank:, index:, used_mask:)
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
            melds_used: melds_used + 1,
            start_rank: rank + 1,
            index: index + (TRIPLET_TILES * BASE5_WEIGHTS[rank]),
            used_mask: used_mask | (1 << rank)
          )
          rank += 1
        end
      end

      # Separable 1D distance transform along each tile rank dimension (0...rank_count).
      # Computes exact D_c(k, h) = min_t (f(t) + sum_r max(0, t_r - c_r)) across all 10 lanes in parallel.
      def propagate_min_distances!(table, rank_count:, size:)
        dimension = 0
        while dimension < rank_count
          propagate_dimension!(table, stride: BASE5_WEIGHTS[dimension], size:)
          dimension += 1
        end
      end

      def propagate_dimension!(table, stride:, size:)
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
    end
  end
end
