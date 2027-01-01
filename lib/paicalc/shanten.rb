# frozen_string_literal: true

module PaiCalc
  # O(1) Lookup-Table Shanten Calculator (ZERO DFS, ZERO recursion, ZERO heap allocations).
  #
  # Returns:
  #   -1: Agari (complete winning hand)
  #    0: Tenpai (ready hand)
  #    1: Iishanten (1 tile away from tenpai)
  #    ...
  #    8: Maximum regular shanten (for 13-tile hands)
  module Shanten
    AGARI = -1
    AGARI_REGULAR    = 0b001
    AGARI_CHIITOITSU = 0b010
    AGARI_KOKUSHI    = 0b100
    MAX_MELDS = Hand::MAX_MELDS
    TILES_PER_MELD = Hand::TILES_PER_MELD
    EMPTY_HEAD_MISSING = Hand::HEAD_TILES
    CHIITOITSU_TARGET_PAIRS = 7
    CHIITOITSU_BASE_SHANTEN = 6
    CHIITOITSU_KINDS_MASK = 0x3F
    CHIITOITSU_PAIRS_SHIFT = 6
    KOKUSHI_BASE_SHANTEN = 13
    KOKUSHI_KINDS_MASK = 0xF
    KOKUSHI_PAIRS_SHIFT = 4

    INDEX_MASK = Hand::INDEX_MASK
    COUNT_MASK = Hand::COUNT_MASK
    LOW_TERMINAL_SHIFT = Hand::COUNT_SHIFT_BASE
    HIGH_TERMINAL_SHIFT = Hand::COUNT_SHIFT_BASE + (Tile::TERMINAL_HIGH_RANK * Hand::COUNT_BITS_PER_RANK)

    LANE_BITS = LUT::LANE_BITS
    LANE_VALUE_BITS = LUT::LANE_VALUE_BITS
    LANE_MASK = LUT::LANE_MASK
    FIVE_LANES_BITS = LUT::HEAD_LANE_OFFSET * LANE_BITS
    TEN_LANES_MASK = (1 << (LUT::LANE_COUNT * LANE_BITS)) - 1
    FIVE_LANES_MASK = (1 << FIVE_LANES_BITS) - 1
    ALL_LANES_GUARD_BIT = LUT::ALL_LANES_GUARD_BIT
    NO_HEAD_MELDS_1_SHIFT = LUT::NO_HEAD_MELDS_1_SHIFT
    NO_HEAD_MELDS_2_SHIFT = LUT::NO_HEAD_MELDS_2_SHIFT
    NO_HEAD_MELDS_3_SHIFT = LUT::NO_HEAD_MELDS_3_SHIFT
    NO_HEAD_MELDS_4_SHIFT = LUT::NO_HEAD_MELDS_4_SHIFT
    WITH_HEAD_MELDS_0_SHIFT = LUT::WITH_HEAD_MELDS_0_SHIFT
    WITH_HEAD_MELDS_1_SHIFT = LUT::WITH_HEAD_MELDS_1_SHIFT
    WITH_HEAD_MELDS_2_SHIFT = LUT::WITH_HEAD_MELDS_2_SHIFT
    WITH_HEAD_MELDS_3_SHIFT = LUT::WITH_HEAD_MELDS_3_SHIFT
    WITH_HEAD_MELDS_4_SHIFT = LUT::WITH_HEAD_MELDS_4_SHIFT
    PAIRS_SHIFT = LUT::PAIRS_SHIFT
    KINDS_SHIFT = LUT::KINDS_SHIFT
    SUMMARY_MASK = LUT::SUMMARY_MASK
    CONVOLVED_ENTRY_FLAG = LUT::KIND_UNIT

    BOTH_HALVES_MULTIPLIER = (1 << FIVE_LANES_BITS) + 1
    SHIFT1_KEEP_MASK = ((1 << NO_HEAD_MELDS_4_SHIFT) - 1) * BOTH_HALVES_MULTIPLIER
    SHIFT2_KEEP_MASK = ((1 << NO_HEAD_MELDS_3_SHIFT) - 1) * BOTH_HALVES_MULTIPLIER
    SHIFT3_KEEP_MASK = ((1 << NO_HEAD_MELDS_2_SHIFT) - 1) * BOTH_HALVES_MULTIPLIER

    FIVE_LANES_ONES_FROM_0 =
      1 | (1 << NO_HEAD_MELDS_1_SHIFT) | (1 << NO_HEAD_MELDS_2_SHIFT) |
      (1 << NO_HEAD_MELDS_3_SHIFT) | (1 << NO_HEAD_MELDS_4_SHIFT)
    FIVE_LANES_ONES_FROM_1 =
      (1 << NO_HEAD_MELDS_1_SHIFT) | (1 << NO_HEAD_MELDS_2_SHIFT) |
      (1 << NO_HEAD_MELDS_3_SHIFT) | (1 << NO_HEAD_MELDS_4_SHIFT)
    FIVE_LANES_ONES_FROM_2 = (1 << NO_HEAD_MELDS_2_SHIFT) | (1 << NO_HEAD_MELDS_3_SHIFT) | (1 << NO_HEAD_MELDS_4_SHIFT)

    TEN_LANES_ONES_FROM_1 = FIVE_LANES_ONES_FROM_1 * BOTH_HALVES_MULTIPLIER
    TEN_LANES_ONES_FROM_2 = FIVE_LANES_ONES_FROM_2 * BOTH_HALVES_MULTIPLIER
    TEN_LANES_ONES_FROM_3 = ((1 << NO_HEAD_MELDS_3_SHIFT) | (1 << NO_HEAD_MELDS_4_SHIFT)) * BOTH_HALVES_MULTIPLIER

    TEN_LANES_GUARD_FROM_1 = TEN_LANES_ONES_FROM_1 << LANE_VALUE_BITS
    TEN_LANES_GUARD_FROM_2 = TEN_LANES_ONES_FROM_2 << LANE_VALUE_BITS
    TEN_LANES_GUARD_FROM_3 = TEN_LANES_ONES_FROM_3 << LANE_VALUE_BITS
    FIVE_LANES_GUARD_FROM_0 = FIVE_LANES_ONES_FROM_0 << LANE_VALUE_BITS
    FIVE_LANES_GUARD_FROM_1 = FIVE_LANES_ONES_FROM_1 << LANE_VALUE_BITS
    FIVE_LANES_GUARD_FROM_2 = FIVE_LANES_ONES_FROM_2 << LANE_VALUE_BITS

    NO_HEAD_MELDS_4_CLEAR_MASK = ~(LANE_MASK << NO_HEAD_MELDS_4_SHIFT)
    WITH_HEAD_MELDS_4_CLEAR_MASK = ~(LANE_MASK << WITH_HEAD_MELDS_4_SHIFT)

    private_constant :MAX_MELDS, :TILES_PER_MELD,
                     :CHIITOITSU_BASE_SHANTEN, :KOKUSHI_BASE_SHANTEN,
                     :COUNT_MASK,
                     :LANE_BITS, :LANE_VALUE_BITS, :LANE_MASK, :FIVE_LANES_BITS,
                     :TEN_LANES_MASK, :FIVE_LANES_MASK, :ALL_LANES_GUARD_BIT,
                     :NO_HEAD_MELDS_1_SHIFT, :NO_HEAD_MELDS_2_SHIFT,
                     :NO_HEAD_MELDS_3_SHIFT, :NO_HEAD_MELDS_4_SHIFT,
                     :WITH_HEAD_MELDS_0_SHIFT, :WITH_HEAD_MELDS_1_SHIFT, :WITH_HEAD_MELDS_2_SHIFT,
                     :WITH_HEAD_MELDS_3_SHIFT, :WITH_HEAD_MELDS_4_SHIFT,
                     :PAIRS_SHIFT, :KINDS_SHIFT, :SUMMARY_MASK, :CONVOLVED_ENTRY_FLAG,
                     :BOTH_HALVES_MULTIPLIER, :SHIFT1_KEEP_MASK, :SHIFT2_KEEP_MASK, :SHIFT3_KEEP_MASK,
                     :FIVE_LANES_ONES_FROM_0, :FIVE_LANES_ONES_FROM_1, :FIVE_LANES_ONES_FROM_2,
                     :TEN_LANES_ONES_FROM_1, :TEN_LANES_ONES_FROM_2, :TEN_LANES_ONES_FROM_3,
                     :TEN_LANES_GUARD_FROM_1, :TEN_LANES_GUARD_FROM_2, :TEN_LANES_GUARD_FROM_3,
                     :FIVE_LANES_GUARD_FROM_0, :FIVE_LANES_GUARD_FROM_1, :FIVE_LANES_GUARD_FROM_2,
                     :NO_HEAD_MELDS_4_CLEAR_MASK, :WITH_HEAD_MELDS_4_CLEAR_MASK

    module_function

    # Computes exact overall shanten (regular, plus chiitoitsu & kokushi when fixed_melds == 0).
    def calculate(manzu:, pinzu:, souzu:, zihai:, fixed_melds: 0)
      suit_lut = LUT.suit_lut
      zihai_lut = LUT.zihai_lut

      manzu_entry = manzu.zero? ? 0 : suit_lut[manzu & INDEX_MASK]
      pinzu_entry = pinzu.zero? ? 0 : suit_lut[pinzu & INDEX_MASK]
      souzu_entry = souzu.zero? ? 0 : suit_lut[souzu & INDEX_MASK]
      zihai_entry = zihai.zero? ? 0 : zihai_lut[zihai & INDEX_MASK]

      best = regular_from_entries(manzu_entry, pinzu_entry, souzu_entry, zihai_entry, MAX_MELDS - fixed_melds)
      skip_special_hands = (fixed_melds > 0) || (best == AGARI)
      return best if skip_special_hands

      chiitoitsu_packed = chiitoitsu_counts(manzu_entry, pinzu_entry, souzu_entry, zihai_entry)
      chiitoitsu_shanten = chiitoitsu_shanten_from_counts(
        chiitoitsu_packed >> CHIITOITSU_PAIRS_SHIFT,
        chiitoitsu_packed & CHIITOITSU_KINDS_MASK
      )
      best = chiitoitsu_shanten if chiitoitsu_shanten < best
      return AGARI if best == AGARI

      kokushi_packed = kokushi_counts(manzu, pinzu, souzu, zihai_entry)
      kokushi_shanten = kokushi_shanten_from_counts(
        kokushi_packed & KOKUSHI_KINDS_MASK,
        kokushi_packed >> KOKUSHI_PAIRS_SHIFT
      )
      best = kokushi_shanten if kokushi_shanten < best

      best
    end

    # Computes exact regular (4 melds + 1 head) shanten only.
    def regular(manzu:, pinzu:, souzu:, zihai:, fixed_melds: 0)
      suit_lut = LUT.suit_lut
      zihai_lut = LUT.zihai_lut

      regular_from_entries(
        manzu.zero? ? 0 : suit_lut[manzu & INDEX_MASK],
        pinzu.zero? ? 0 : suit_lut[pinzu & INDEX_MASK],
        souzu.zero? ? 0 : suit_lut[souzu & INDEX_MASK],
        zihai.zero? ? 0 : zihai_lut[zihai & INDEX_MASK],
        MAX_MELDS - fixed_melds
      )
    end

    # Computes exact Chiitoitsu (7 distinct pairs) shanten.
    def chiitoitsu(manzu:, pinzu:, souzu:, zihai:)
      suit_lut = LUT.suit_lut
      zihai_lut = LUT.zihai_lut

      packed = chiitoitsu_counts(
        suit_lut[manzu & INDEX_MASK],
        suit_lut[pinzu & INDEX_MASK],
        suit_lut[souzu & INDEX_MASK],
        zihai_lut[zihai & INDEX_MASK]
      )
      chiitoitsu_shanten_from_counts(packed >> CHIITOITSU_PAIRS_SHIFT, packed & CHIITOITSU_KINDS_MASK)
    end

    # Computes exact Kokushi Musou (13 orphans) shanten.
    def kokushi(manzu:, pinzu:, souzu:, zihai:)
      packed = kokushi_counts(manzu, pinzu, souzu, LUT.zihai_lut[zihai & INDEX_MASK])
      kokushi_shanten_from_counts(packed & KOKUSHI_KINDS_MASK, packed >> KOKUSHI_PAIRS_SHIFT)
    end

    def agari?(manzu:, pinzu:, souzu:, zihai:, fixed_melds: 0)
      calculate(manzu:, pinzu:, souzu:, zihai:, fixed_melds:) == AGARI
    end

    # Returns a 3-bit mask of complete winning forms (AGARI_REGULAR, AGARI_CHIITOITSU, AGARI_KOKUSHI), or 0.
    def agari_forms(manzu:, pinzu:, souzu:, zihai:, fixed_melds: 0)
      suit_lut = LUT.suit_lut
      zihai_lut = LUT.zihai_lut

      manzu_entry = manzu.zero? ? 0 : suit_lut[manzu & INDEX_MASK]
      pinzu_entry = pinzu.zero? ? 0 : suit_lut[pinzu & INDEX_MASK]
      souzu_entry = souzu.zero? ? 0 : suit_lut[souzu & INDEX_MASK]
      zihai_entry = zihai.zero? ? 0 : zihai_lut[zihai & INDEX_MASK]

      regular_shanten = regular_from_entries(
        manzu_entry, pinzu_entry, souzu_entry, zihai_entry, MAX_MELDS - fixed_melds
      )
      forms = (regular_shanten == AGARI) ? AGARI_REGULAR : 0
      return forms if fixed_melds > 0

      chiitoitsu_packed = chiitoitsu_counts(manzu_entry, pinzu_entry, souzu_entry, zihai_entry)
      chiitoitsu_shanten = chiitoitsu_shanten_from_counts(
        chiitoitsu_packed >> CHIITOITSU_PAIRS_SHIFT,
        chiitoitsu_packed & CHIITOITSU_KINDS_MASK
      )
      forms |= AGARI_CHIITOITSU if chiitoitsu_shanten == AGARI
      return forms unless forms.zero?

      kokushi_packed = kokushi_counts(manzu, pinzu, souzu, zihai_entry)
      kokushi_shanten = kokushi_shanten_from_counts(
        kokushi_packed & KOKUSHI_KINDS_MASK,
        kokushi_packed >> KOKUSHI_PAIRS_SHIFT
      )
      (kokushi_shanten == AGARI) ? AGARI_KOKUSHI : 0
    end

    # --- Internal Zero-Allocation Combinators (shared with Waits) ---

    # Convolves two LUT entries where 0 represents an empty suit (identity element).
    # Two entries that complete the hand convolve to all-zero lanes, so the flag above the lanes
    # keeps that result distinct from an empty suit.
    def combine_entries(left_entry, right_entry, required_melds)
      return right_entry if left_entry.zero?
      return left_entry if right_entry.zero?

      convolve_entries(left_entry, right_entry, required_melds) | CONVOLVED_ENTRY_FLAG
    end

    # Extracts the regular shanten directly from a single non-empty LUT entry.
    def single_suit_shanten(entry, required_melds)
      ((entry >> (WITH_HEAD_MELDS_0_SHIFT + (required_melds * LANE_BITS))) & LANE_MASK) - 1
    end

    # Packs chiitoitsu (kinds in bits 0..5, pairs in bits 6..11) into one Fixnum (0-alloc).
    def chiitoitsu_counts(manzu_entry, pinzu_entry, souzu_entry, zihai_entry)
      pairs = ((manzu_entry >> PAIRS_SHIFT) & SUMMARY_MASK) +
              ((pinzu_entry >> PAIRS_SHIFT) & SUMMARY_MASK) +
              ((souzu_entry >> PAIRS_SHIFT) & SUMMARY_MASK) +
              ((zihai_entry >> PAIRS_SHIFT) & SUMMARY_MASK)
      kinds = ((manzu_entry >> KINDS_SHIFT) & SUMMARY_MASK) +
              ((pinzu_entry >> KINDS_SHIFT) & SUMMARY_MASK) +
              ((souzu_entry >> KINDS_SHIFT) & SUMMARY_MASK) +
              ((zihai_entry >> KINDS_SHIFT) & SUMMARY_MASK)
      kinds | (pairs << CHIITOITSU_PAIRS_SHIFT)
    end

    def chiitoitsu_shanten_from_counts(pairs, kinds)
      missing_distinct_kinds =
        if kinds < CHIITOITSU_TARGET_PAIRS
          CHIITOITSU_TARGET_PAIRS - kinds
        else
          0
        end
      CHIITOITSU_BASE_SHANTEN - pairs + missing_distinct_kinds
    end

    # Packs kokushi (non_simple_kinds in bits 0..3, orphan_pairs in bits 4..7) into one Fixnum (0-alloc).
    def kokushi_counts(m, p, s, zihai_entry)
      kinds = (zihai_entry >> KINDS_SHIFT) & SUMMARY_MASK
      pairs = (zihai_entry >> PAIRS_SHIFT) & SUMMARY_MASK

      count = (m >> LOW_TERMINAL_SHIFT) & COUNT_MASK
      if count > 0
        kinds += 1
        pairs += 1 if count >= 2
      end
      count = (m >> HIGH_TERMINAL_SHIFT) & COUNT_MASK
      if count > 0
        kinds += 1
        pairs += 1 if count >= 2
      end
      count = (p >> LOW_TERMINAL_SHIFT) & COUNT_MASK
      if count > 0
        kinds += 1
        pairs += 1 if count >= 2
      end
      count = (p >> HIGH_TERMINAL_SHIFT) & COUNT_MASK
      if count > 0
        kinds += 1
        pairs += 1 if count >= 2
      end
      count = (s >> LOW_TERMINAL_SHIFT) & COUNT_MASK
      if count > 0
        kinds += 1
        pairs += 1 if count >= 2
      end
      count = (s >> HIGH_TERMINAL_SHIFT) & COUNT_MASK
      if count > 0
        kinds += 1
        pairs += 1 if count >= 2
      end

      kinds | (pairs << KOKUSHI_PAIRS_SHIFT)
    end

    def kokushi_shanten_from_counts(kinds, pairs)
      pair_bonus = (pairs > 0) ? 1 : 0
      KOKUSHI_BASE_SHANTEN - kinds - pair_bonus
    end

    # Combines up to 4 precomputed LUT entries using the 50-bit packed lane format (ZERO allocations).
    # Empty suits are passed as 0 and skipped directly because an empty suit is an exact identity
    # element for convolution across all SUIT_LUT and ZIHAI_LUT entries.
    def regular_from_entries(manzu_entry, pinzu_entry, souzu_entry, zihai_entry, required_melds)
      return min_missing_for_head_only(manzu_entry, pinzu_entry, souzu_entry, zihai_entry) - 1 if required_melds.zero?
      return regular_without_souzu(manzu_entry, pinzu_entry, zihai_entry, required_melds) if souzu_entry.zero?

      merged =
        if zihai_entry.zero?
          manzu_entry
        elsif manzu_entry.zero?
          zihai_entry
        else
          convolve_entries(zihai_entry, manzu_entry, required_melds)
        end

      unless pinzu_entry.zero?
        merged = merged.zero? ? pinzu_entry : convolve_entries(merged, pinzu_entry, required_melds)
      end

      if merged.zero?
        single_suit_shanten(souzu_entry, required_melds)
      else
        min_missing_for_final_entry(merged, souzu_entry, required_melds) - 1
      end
    end

    # Final combination with the 4th suit: only the (required_melds, with head) lane is needed.
    # Unpacks each lane inline instead of into 18 locals so YJIT keeps operands in registers.
    def min_missing_for_final_entry(merged_entry, final_entry, required_melds)
      case required_melds
      when 4
        best = (merged_entry >> WITH_HEAD_MELDS_4_SHIFT) & LANE_MASK
        candidate = ((merged_entry >> WITH_HEAD_MELDS_3_SHIFT) & LANE_MASK) +
                    ((final_entry >> NO_HEAD_MELDS_1_SHIFT) & LANE_MASK)
        best = candidate if candidate < best
        candidate = ((merged_entry >> WITH_HEAD_MELDS_2_SHIFT) & LANE_MASK) +
                    ((final_entry >> NO_HEAD_MELDS_2_SHIFT) & LANE_MASK)
        best = candidate if candidate < best
        candidate = ((merged_entry >> WITH_HEAD_MELDS_1_SHIFT) & LANE_MASK) +
                    ((final_entry >> NO_HEAD_MELDS_3_SHIFT) & LANE_MASK)
        best = candidate if candidate < best
        candidate = ((merged_entry >> WITH_HEAD_MELDS_0_SHIFT) & LANE_MASK) +
                    ((final_entry >> NO_HEAD_MELDS_4_SHIFT) & LANE_MASK)
        best = candidate if candidate < best
        candidate = ((merged_entry >> NO_HEAD_MELDS_4_SHIFT) & LANE_MASK) +
                    ((final_entry >> WITH_HEAD_MELDS_0_SHIFT) & LANE_MASK)
        best = candidate if candidate < best
        candidate = ((merged_entry >> NO_HEAD_MELDS_3_SHIFT) & LANE_MASK) +
                    ((final_entry >> WITH_HEAD_MELDS_1_SHIFT) & LANE_MASK)
        best = candidate if candidate < best
        candidate = ((merged_entry >> NO_HEAD_MELDS_2_SHIFT) & LANE_MASK) +
                    ((final_entry >> WITH_HEAD_MELDS_2_SHIFT) & LANE_MASK)
        best = candidate if candidate < best
        candidate = ((merged_entry >> NO_HEAD_MELDS_1_SHIFT) & LANE_MASK) +
                    ((final_entry >> WITH_HEAD_MELDS_3_SHIFT) & LANE_MASK)
        best = candidate if candidate < best
        candidate = (final_entry >> WITH_HEAD_MELDS_4_SHIFT) & LANE_MASK
      when 3
        best = (merged_entry >> WITH_HEAD_MELDS_3_SHIFT) & LANE_MASK
        candidate = ((merged_entry >> WITH_HEAD_MELDS_2_SHIFT) & LANE_MASK) +
                    ((final_entry >> NO_HEAD_MELDS_1_SHIFT) & LANE_MASK)
        best = candidate if candidate < best
        candidate = ((merged_entry >> WITH_HEAD_MELDS_1_SHIFT) & LANE_MASK) +
                    ((final_entry >> NO_HEAD_MELDS_2_SHIFT) & LANE_MASK)
        best = candidate if candidate < best
        candidate = ((merged_entry >> WITH_HEAD_MELDS_0_SHIFT) & LANE_MASK) +
                    ((final_entry >> NO_HEAD_MELDS_3_SHIFT) & LANE_MASK)
        best = candidate if candidate < best
        candidate = ((merged_entry >> NO_HEAD_MELDS_3_SHIFT) & LANE_MASK) +
                    ((final_entry >> WITH_HEAD_MELDS_0_SHIFT) & LANE_MASK)
        best = candidate if candidate < best
        candidate = ((merged_entry >> NO_HEAD_MELDS_2_SHIFT) & LANE_MASK) +
                    ((final_entry >> WITH_HEAD_MELDS_1_SHIFT) & LANE_MASK)
        best = candidate if candidate < best
        candidate = ((merged_entry >> NO_HEAD_MELDS_1_SHIFT) & LANE_MASK) +
                    ((final_entry >> WITH_HEAD_MELDS_2_SHIFT) & LANE_MASK)
        best = candidate if candidate < best
        candidate = (final_entry >> WITH_HEAD_MELDS_3_SHIFT) & LANE_MASK
      when 2
        best = (merged_entry >> WITH_HEAD_MELDS_2_SHIFT) & LANE_MASK
        candidate = ((merged_entry >> WITH_HEAD_MELDS_1_SHIFT) & LANE_MASK) +
                    ((final_entry >> NO_HEAD_MELDS_1_SHIFT) & LANE_MASK)
        best = candidate if candidate < best
        candidate = ((merged_entry >> WITH_HEAD_MELDS_0_SHIFT) & LANE_MASK) +
                    ((final_entry >> NO_HEAD_MELDS_2_SHIFT) & LANE_MASK)
        best = candidate if candidate < best
        candidate = ((merged_entry >> NO_HEAD_MELDS_2_SHIFT) & LANE_MASK) +
                    ((final_entry >> WITH_HEAD_MELDS_0_SHIFT) & LANE_MASK)
        best = candidate if candidate < best
        candidate = ((merged_entry >> NO_HEAD_MELDS_1_SHIFT) & LANE_MASK) +
                    ((final_entry >> WITH_HEAD_MELDS_1_SHIFT) & LANE_MASK)
        best = candidate if candidate < best
        candidate = (final_entry >> WITH_HEAD_MELDS_2_SHIFT) & LANE_MASK
      else # required_melds == 1
        best = (merged_entry >> WITH_HEAD_MELDS_1_SHIFT) & LANE_MASK
        candidate = ((merged_entry >> WITH_HEAD_MELDS_0_SHIFT) & LANE_MASK) +
                    ((final_entry >> NO_HEAD_MELDS_1_SHIFT) & LANE_MASK)
        best = candidate if candidate < best
        candidate = ((merged_entry >> NO_HEAD_MELDS_1_SHIFT) & LANE_MASK) +
                    ((final_entry >> WITH_HEAD_MELDS_0_SHIFT) & LANE_MASK)
        best = candidate if candidate < best
        candidate = (final_entry >> WITH_HEAD_MELDS_1_SHIFT) & LANE_MASK
      end

      (candidate < best) ? candidate : best
    end

    # Reverses active lanes of a 50-bit packed entry so adding a candidate suit's forward lanes
    # computes all (B[req - k] + A[k]) and (A[req - k] + B[k]) sums in a single integer addition.
    def reverse_lanes_for_melds(entry, required_melds)
      case required_melds
      when 4
        ((entry >> WITH_HEAD_MELDS_4_SHIFT) & LANE_MASK) |
          (((entry >> WITH_HEAD_MELDS_3_SHIFT) & LANE_MASK) << NO_HEAD_MELDS_1_SHIFT) |
          (((entry >> WITH_HEAD_MELDS_2_SHIFT) & LANE_MASK) << NO_HEAD_MELDS_2_SHIFT) |
          (((entry >> WITH_HEAD_MELDS_1_SHIFT) & LANE_MASK) << NO_HEAD_MELDS_3_SHIFT) |
          (((entry >> WITH_HEAD_MELDS_0_SHIFT) & LANE_MASK) << NO_HEAD_MELDS_4_SHIFT) |
          (((entry >> NO_HEAD_MELDS_4_SHIFT) & LANE_MASK) << WITH_HEAD_MELDS_0_SHIFT) |
          (((entry >> NO_HEAD_MELDS_3_SHIFT) & LANE_MASK) << WITH_HEAD_MELDS_1_SHIFT) |
          (((entry >> NO_HEAD_MELDS_2_SHIFT) & LANE_MASK) << WITH_HEAD_MELDS_2_SHIFT) |
          (((entry >> NO_HEAD_MELDS_1_SHIFT) & LANE_MASK) << WITH_HEAD_MELDS_3_SHIFT) |
          ((entry & LANE_MASK) << WITH_HEAD_MELDS_4_SHIFT)
      when 3
        ((entry >> WITH_HEAD_MELDS_3_SHIFT) & LANE_MASK) |
          (((entry >> WITH_HEAD_MELDS_2_SHIFT) & LANE_MASK) << NO_HEAD_MELDS_1_SHIFT) |
          (((entry >> WITH_HEAD_MELDS_1_SHIFT) & LANE_MASK) << NO_HEAD_MELDS_2_SHIFT) |
          (((entry >> WITH_HEAD_MELDS_0_SHIFT) & LANE_MASK) << NO_HEAD_MELDS_3_SHIFT) |
          (((entry >> NO_HEAD_MELDS_3_SHIFT) & LANE_MASK) << WITH_HEAD_MELDS_0_SHIFT) |
          (((entry >> NO_HEAD_MELDS_2_SHIFT) & LANE_MASK) << WITH_HEAD_MELDS_1_SHIFT) |
          (((entry >> NO_HEAD_MELDS_1_SHIFT) & LANE_MASK) << WITH_HEAD_MELDS_2_SHIFT) |
          ((entry & LANE_MASK) << WITH_HEAD_MELDS_3_SHIFT)
      when 2
        ((entry >> WITH_HEAD_MELDS_2_SHIFT) & LANE_MASK) |
          (((entry >> WITH_HEAD_MELDS_1_SHIFT) & LANE_MASK) << NO_HEAD_MELDS_1_SHIFT) |
          (((entry >> WITH_HEAD_MELDS_0_SHIFT) & LANE_MASK) << NO_HEAD_MELDS_2_SHIFT) |
          (((entry >> NO_HEAD_MELDS_2_SHIFT) & LANE_MASK) << WITH_HEAD_MELDS_0_SHIFT) |
          (((entry >> NO_HEAD_MELDS_1_SHIFT) & LANE_MASK) << WITH_HEAD_MELDS_1_SHIFT) |
          ((entry & LANE_MASK) << WITH_HEAD_MELDS_2_SHIFT)
      else
        ((entry >> WITH_HEAD_MELDS_1_SHIFT) & LANE_MASK) |
          (((entry >> WITH_HEAD_MELDS_0_SHIFT) & LANE_MASK) << NO_HEAD_MELDS_1_SHIFT) |
          (((entry >> NO_HEAD_MELDS_1_SHIFT) & LANE_MASK) << WITH_HEAD_MELDS_0_SHIFT) |
          ((entry & LANE_MASK) << WITH_HEAD_MELDS_1_SHIFT)
      end
    end

    # --- Private Zero-Allocation DP Combinators ---

    def regular_without_souzu(manzu_entry, pinzu_entry, zihai_entry, required_melds)
      if pinzu_entry.zero?
        if zihai_entry.zero?
          return (required_melds * TILES_PER_MELD) + EMPTY_HEAD_MISSING - 1 if manzu_entry.zero?

          return single_suit_shanten(manzu_entry, required_melds)
        end
        return single_suit_shanten(zihai_entry, required_melds) if manzu_entry.zero?

        return min_missing_for_final_entry(zihai_entry, manzu_entry, required_melds) - 1
      end

      merged =
        if zihai_entry.zero?
          manzu_entry
        elsif manzu_entry.zero?
          zihai_entry
        else
          convolve_entries(zihai_entry, manzu_entry, required_melds)
        end

      if merged.zero?
        single_suit_shanten(pinzu_entry, required_melds)
      else
        min_missing_for_final_entry(merged, pinzu_entry, required_melds) - 1
      end
    end
    private_class_method :regular_without_souzu

    def min_missing_for_head_only(manzu_entry, pinzu_entry, souzu_entry, zihai_entry)
      best = EMPTY_HEAD_MISSING
      unless zihai_entry.zero?
        candidate = (zihai_entry >> WITH_HEAD_MELDS_0_SHIFT) & LANE_MASK
        best = candidate if candidate < best
      end
      unless manzu_entry.zero?
        candidate = (manzu_entry >> WITH_HEAD_MELDS_0_SHIFT) & LANE_MASK
        best = candidate if candidate < best
      end
      unless pinzu_entry.zero?
        candidate = (pinzu_entry >> WITH_HEAD_MELDS_0_SHIFT) & LANE_MASK
        best = candidate if candidate < best
      end
      unless souzu_entry.zero?
        candidate = (souzu_entry >> WITH_HEAD_MELDS_0_SHIFT) & LANE_MASK
        best = candidate if candidate < best
      end
      best
    end
    private_class_method :min_missing_for_head_only

    # Convolves two packed LUT entries (each holding 0..4 melds with/without head) into a single
    # packed 50-bit Fixnum entry using branchless 10-lane / 5-lane SWAR parallel min (zero allocations).
    # Every valid lane sum is at most 14 (< 16), so the 5th guard bit never overflows.
    def convolve_entries(left_entry, right_entry, required_melds)
      left_lanes = left_entry & TEN_LANES_MASK
      right_lanes = right_entry & TEN_LANES_MASK

      # Initial min(left, right) covers j = 0 (left + 0) and k = j (0 + right) for all 10 lanes.
      difference = (left_lanes | ALL_LANES_GUARD_BIT) - right_lanes
      wins = difference & ALL_LANES_GUARD_BIT
      accumulated = left_lanes ^ ((left_lanes ^ right_lanes) & (wins - (wins >> LANE_VALUE_BITS)))

      accumulated = convolve_both_halves(accumulated, left_lanes, right_lanes, required_melds)
      accumulated_no_head = accumulated & FIVE_LANES_MASK
      accumulated_with_head = convolve_with_head_lanes(
        accumulated >> FIVE_LANES_BITS,
        left_lanes & FIVE_LANES_MASK,
        right_lanes,
        required_melds
      )

      accumulated_no_head | (accumulated_with_head << FIVE_LANES_BITS)
    end
    private_class_method :convolve_entries

    # Part 1: left.{A,B}[k - j] + right.A[j] across both halves simultaneously.
    def convolve_both_halves(accumulated, left_lanes, right_lanes, required_melds)
      right_no_head = (right_lanes >> NO_HEAD_MELDS_1_SHIFT) & LANE_MASK
      candidate = ((left_lanes & SHIFT1_KEEP_MASK) << NO_HEAD_MELDS_1_SHIFT) + (right_no_head * TEN_LANES_ONES_FROM_1)
      difference = (accumulated | TEN_LANES_GUARD_FROM_1) - candidate
      wins = difference & TEN_LANES_GUARD_FROM_1
      accumulated ^= (accumulated ^ candidate) & (wins - (wins >> LANE_VALUE_BITS))
      return accumulated if required_melds < 2

      right_no_head = (right_lanes >> NO_HEAD_MELDS_2_SHIFT) & LANE_MASK
      candidate = ((left_lanes & SHIFT2_KEEP_MASK) << NO_HEAD_MELDS_2_SHIFT) + (right_no_head * TEN_LANES_ONES_FROM_2)
      difference = (accumulated | TEN_LANES_GUARD_FROM_2) - candidate
      wins = difference & TEN_LANES_GUARD_FROM_2
      accumulated ^= (accumulated ^ candidate) & (wins - (wins >> LANE_VALUE_BITS))
      return accumulated if required_melds < 3

      right_no_head = (right_lanes >> NO_HEAD_MELDS_3_SHIFT) & LANE_MASK
      candidate = ((left_lanes & SHIFT3_KEEP_MASK) << NO_HEAD_MELDS_3_SHIFT) + (right_no_head * TEN_LANES_ONES_FROM_3)
      difference = (accumulated | TEN_LANES_GUARD_FROM_3) - candidate
      wins = difference & TEN_LANES_GUARD_FROM_3
      accumulated ^= (accumulated ^ candidate) & (wins - (wins >> LANE_VALUE_BITS))
      return accumulated if required_melds < 4

      # j = 4 only needs B[4] = left.B[0] + right.A[4] (A[4] = 0 + right.A[4] is already in accumulated).
      candidate_b4 = ((left_lanes >> WITH_HEAD_MELDS_0_SHIFT) & LANE_MASK) +
                     ((right_lanes >> NO_HEAD_MELDS_4_SHIFT) & LANE_MASK)
      current_b4 = (accumulated >> WITH_HEAD_MELDS_4_SHIFT) & LANE_MASK
      if candidate_b4 < current_b4
        accumulated = (accumulated & WITH_HEAD_MELDS_4_CLEAR_MASK) | (candidate_b4 << WITH_HEAD_MELDS_4_SHIFT)
      end

      accumulated
    end
    private_class_method :convolve_both_halves

    # Part 2: left.A[k - j] + right.B[j] into the upper 5 (with-head) lanes.
    def convolve_with_head_lanes(accumulated_with_head, left_no_head, right_lanes, required_melds)
      right_with_head = (right_lanes >> WITH_HEAD_MELDS_0_SHIFT) & LANE_MASK
      candidate = left_no_head + (right_with_head * FIVE_LANES_ONES_FROM_0)
      difference = (accumulated_with_head | FIVE_LANES_GUARD_FROM_0) - candidate
      wins = difference & FIVE_LANES_GUARD_FROM_0
      accumulated_with_head ^= (accumulated_with_head ^ candidate) & (wins - (wins >> LANE_VALUE_BITS))
      return accumulated_with_head if required_melds < 2

      right_with_head = (right_lanes >> WITH_HEAD_MELDS_1_SHIFT) & LANE_MASK
      candidate = ((left_no_head << NO_HEAD_MELDS_1_SHIFT) & FIVE_LANES_MASK) +
                  (right_with_head * FIVE_LANES_ONES_FROM_1)
      difference = (accumulated_with_head | FIVE_LANES_GUARD_FROM_1) - candidate
      wins = difference & FIVE_LANES_GUARD_FROM_1
      accumulated_with_head ^= (accumulated_with_head ^ candidate) & (wins - (wins >> LANE_VALUE_BITS))
      return accumulated_with_head if required_melds < 3

      right_with_head = (right_lanes >> WITH_HEAD_MELDS_2_SHIFT) & LANE_MASK
      candidate = ((left_no_head << NO_HEAD_MELDS_2_SHIFT) & FIVE_LANES_MASK) +
                  (right_with_head * FIVE_LANES_ONES_FROM_2)
      difference = (accumulated_with_head | FIVE_LANES_GUARD_FROM_2) - candidate
      wins = difference & FIVE_LANES_GUARD_FROM_2
      accumulated_with_head ^= (accumulated_with_head ^ candidate) & (wins - (wins >> LANE_VALUE_BITS))
      return accumulated_with_head if required_melds < 4

      # j = 3 only needs B[4] = left.A[1] + right.B[3] (B[3] = 0 + right.B[3] is already in accumulated).
      candidate_b4 = ((left_no_head >> NO_HEAD_MELDS_1_SHIFT) & LANE_MASK) +
                     ((right_lanes >> WITH_HEAD_MELDS_3_SHIFT) & LANE_MASK)
      current_b4 = (accumulated_with_head >> NO_HEAD_MELDS_4_SHIFT) & LANE_MASK
      if candidate_b4 < current_b4
        accumulated_with_head =
          (accumulated_with_head & NO_HEAD_MELDS_4_CLEAR_MASK) | (candidate_b4 << NO_HEAD_MELDS_4_SHIFT)
      end

      accumulated_with_head
    end
    private_class_method :convolve_with_head_lanes
  end
end
