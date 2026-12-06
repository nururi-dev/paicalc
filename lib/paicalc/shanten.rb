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
    MAX_MELDS = 4
    CHIITOITSU_TARGET_PAIRS = 7
    CHIITOITSU_BASE_SHANTEN = 6
    KOKUSHI_BASE_SHANTEN = 13

    INDEX_MASK = Hand::INDEX_MASK
    COUNT_MASK = Hand::COUNT_MASK
    LOW_TERMINAL_SHIFT = Hand::COUNT_SHIFT_BASE
    HIGH_TERMINAL_SHIFT = Hand::COUNT_SHIFT_BASE + (Hand::TERMINAL_HIGH_RANK * Hand::COUNT_BITS_PER_RANK)

    LANE_MASK = LUT::LANE_MASK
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

    private_constant :MAX_MELDS, :CHIITOITSU_TARGET_PAIRS, :CHIITOITSU_BASE_SHANTEN, :KOKUSHI_BASE_SHANTEN,
                     :COUNT_MASK, :LOW_TERMINAL_SHIFT, :HIGH_TERMINAL_SHIFT,
                     :LANE_MASK, :NO_HEAD_MELDS_1_SHIFT, :NO_HEAD_MELDS_2_SHIFT,
                     :NO_HEAD_MELDS_3_SHIFT, :NO_HEAD_MELDS_4_SHIFT,
                     :WITH_HEAD_MELDS_0_SHIFT, :WITH_HEAD_MELDS_1_SHIFT, :WITH_HEAD_MELDS_2_SHIFT,
                     :WITH_HEAD_MELDS_3_SHIFT, :WITH_HEAD_MELDS_4_SHIFT,
                     :PAIRS_SHIFT, :KINDS_SHIFT, :SUMMARY_MASK

    module_function

    # Computes exact overall shanten (regular, plus chiitoitsu & kokushi when open_melds == 0).
    def calculate(m, p, s, z, open_melds = 0)
      suit_lut = LUT.suit_lut
      honor_lut = LUT.honor_lut

      manzu_entry = suit_lut[m & INDEX_MASK]
      pinzu_entry = suit_lut[p & INDEX_MASK]
      souzu_entry = suit_lut[s & INDEX_MASK]
      honor_entry = honor_lut[z & INDEX_MASK]

      best = regular_from_lut(manzu_entry, pinzu_entry, souzu_entry, honor_entry, MAX_MELDS - open_melds)
      skip_special_hands = (open_melds > 0) || (best == AGARI)
      return best if skip_special_hands

      chiitoitsu_shanten = chiitoitsu_from_lut(manzu_entry, pinzu_entry, souzu_entry, honor_entry)
      best = chiitoitsu_shanten if chiitoitsu_shanten < best
      return AGARI if best == AGARI

      kokushi_shanten = kokushi_from_hand(m, p, s, honor_entry)
      best = kokushi_shanten if kokushi_shanten < best

      best
    end

    # Computes exact regular (4 melds + 1 head) shanten only.
    def regular(m, p, s, z, open_melds = 0)
      suit_lut = LUT.suit_lut
      honor_lut = LUT.honor_lut

      regular_from_lut(
        suit_lut[m & INDEX_MASK],
        suit_lut[p & INDEX_MASK],
        suit_lut[s & INDEX_MASK],
        honor_lut[z & INDEX_MASK],
        MAX_MELDS - open_melds
      )
    end

    # Computes exact Chiitoitsu (7 distinct pairs) shanten.
    def chiitoitsu(m, p, s, z)
      suit_lut = LUT.suit_lut
      honor_lut = LUT.honor_lut

      chiitoitsu_from_lut(
        suit_lut[m & INDEX_MASK],
        suit_lut[p & INDEX_MASK],
        suit_lut[s & INDEX_MASK],
        honor_lut[z & INDEX_MASK]
      )
    end

    # Computes exact Kokushi Musou (13 orphans) shanten.
    def kokushi(m, p, s, z)
      kokushi_from_hand(m, p, s, LUT.honor_lut[z & INDEX_MASK])
    end

    def agari?(m, p, s, z, open_melds = 0) = calculate(m, p, s, z, open_melds) == AGARI

    # --- Private Zero-Allocation DP Combinators ---

    def chiitoitsu_from_lut(manzu_entry, pinzu_entry, souzu_entry, honor_entry)
      pairs = ((manzu_entry >> PAIRS_SHIFT) & SUMMARY_MASK) +
              ((pinzu_entry >> PAIRS_SHIFT) & SUMMARY_MASK) +
              ((souzu_entry >> PAIRS_SHIFT) & SUMMARY_MASK) +
              ((honor_entry >> PAIRS_SHIFT) & SUMMARY_MASK)
      kinds = ((manzu_entry >> KINDS_SHIFT) & SUMMARY_MASK) +
              ((pinzu_entry >> KINDS_SHIFT) & SUMMARY_MASK) +
              ((souzu_entry >> KINDS_SHIFT) & SUMMARY_MASK) +
              ((honor_entry >> KINDS_SHIFT) & SUMMARY_MASK)

      missing_distinct_kinds =
        if kinds < CHIITOITSU_TARGET_PAIRS
          CHIITOITSU_TARGET_PAIRS - kinds
        else
          0
        end
      CHIITOITSU_BASE_SHANTEN - pairs + missing_distinct_kinds
    end
    private_class_method :chiitoitsu_from_lut

    def kokushi_from_hand(m, p, s, honor_entry)
      non_simple_kinds = (honor_entry >> KINDS_SHIFT) & SUMMARY_MASK
      honor_pairs = (honor_entry >> PAIRS_SHIFT) & SUMMARY_MASK
      pair_bonus = (honor_pairs > 0) ? 1 : 0

      count = (m >> LOW_TERMINAL_SHIFT) & COUNT_MASK
      if count > 0
        non_simple_kinds += 1
        pair_bonus = 1 if count >= 2
      end

      count = (m >> HIGH_TERMINAL_SHIFT) & COUNT_MASK
      if count > 0
        non_simple_kinds += 1
        pair_bonus = 1 if count >= 2
      end

      count = (p >> LOW_TERMINAL_SHIFT) & COUNT_MASK
      if count > 0
        non_simple_kinds += 1
        pair_bonus = 1 if count >= 2
      end

      count = (p >> HIGH_TERMINAL_SHIFT) & COUNT_MASK
      if count > 0
        non_simple_kinds += 1
        pair_bonus = 1 if count >= 2
      end

      count = (s >> LOW_TERMINAL_SHIFT) & COUNT_MASK
      if count > 0
        non_simple_kinds += 1
        pair_bonus = 1 if count >= 2
      end

      count = (s >> HIGH_TERMINAL_SHIFT) & COUNT_MASK
      if count > 0
        non_simple_kinds += 1
        pair_bonus = 1 if count >= 2
      end

      KOKUSHI_BASE_SHANTEN - non_simple_kinds - pair_bonus
    end
    private_class_method :kokushi_from_hand

    # Combines 4 precomputed LUT entries using the same 50-bit packed lane format (ZERO allocations).
    def regular_from_lut(manzu_entry, pinzu_entry, souzu_entry, honor_entry, required_melds)
      return min_missing_for_head_only(manzu_entry, pinzu_entry, souzu_entry, honor_entry) - 1 if required_melds.zero?

      merged = convolve_entries(honor_entry, manzu_entry, required_melds)
      merged = convolve_entries(merged, pinzu_entry, required_melds)
      min_missing_for_final_entry(merged, souzu_entry, required_melds) - 1
    end
    private_class_method :regular_from_lut

    def min_missing_for_head_only(manzu_entry, pinzu_entry, souzu_entry, honor_entry)
      best = (honor_entry >> WITH_HEAD_MELDS_0_SHIFT) & LANE_MASK
      candidate = (manzu_entry >> WITH_HEAD_MELDS_0_SHIFT) & LANE_MASK; best = candidate if candidate < best
      candidate = (pinzu_entry >> WITH_HEAD_MELDS_0_SHIFT) & LANE_MASK; best = candidate if candidate < best
      candidate = (souzu_entry >> WITH_HEAD_MELDS_0_SHIFT) & LANE_MASK; best = candidate if candidate < best
      best
    end
    private_class_method :min_missing_for_head_only

    # Convolves two packed LUT entries (each holding 0..4 melds with/without head) into a single
    # packed 50-bit Fixnum entry. Uses zero heap allocations.
    def convolve_entries(left_entry, right_entry, required_melds)
      left_m1  = (left_entry >> NO_HEAD_MELDS_1_SHIFT) & LANE_MASK
      left_m2  = (left_entry >> NO_HEAD_MELDS_2_SHIFT) & LANE_MASK
      left_m3  = (left_entry >> NO_HEAD_MELDS_3_SHIFT) & LANE_MASK
      left_m4  = (left_entry >> NO_HEAD_MELDS_4_SHIFT) & LANE_MASK
      left_hm0 = (left_entry >> WITH_HEAD_MELDS_0_SHIFT) & LANE_MASK
      left_hm1 = (left_entry >> WITH_HEAD_MELDS_1_SHIFT) & LANE_MASK
      left_hm2 = (left_entry >> WITH_HEAD_MELDS_2_SHIFT) & LANE_MASK
      left_hm3 = (left_entry >> WITH_HEAD_MELDS_3_SHIFT) & LANE_MASK
      left_hm4 = (left_entry >> WITH_HEAD_MELDS_4_SHIFT) & LANE_MASK

      right_m1  = (right_entry >> NO_HEAD_MELDS_1_SHIFT) & LANE_MASK
      right_m2  = (right_entry >> NO_HEAD_MELDS_2_SHIFT) & LANE_MASK
      right_m3  = (right_entry >> NO_HEAD_MELDS_3_SHIFT) & LANE_MASK
      right_m4  = (right_entry >> NO_HEAD_MELDS_4_SHIFT) & LANE_MASK
      right_hm0 = (right_entry >> WITH_HEAD_MELDS_0_SHIFT) & LANE_MASK
      right_hm1 = (right_entry >> WITH_HEAD_MELDS_1_SHIFT) & LANE_MASK
      right_hm2 = (right_entry >> WITH_HEAD_MELDS_2_SHIFT) & LANE_MASK
      right_hm3 = (right_entry >> WITH_HEAD_MELDS_3_SHIFT) & LANE_MASK
      right_hm4 = (right_entry >> WITH_HEAD_MELDS_4_SHIFT) & LANE_MASK

      merged_hm4 = 0
      if required_melds >= 4
        merged_hm4 = left_hm4
        candidate = left_hm3 + right_m1; merged_hm4 = candidate if candidate < merged_hm4
        candidate = left_hm2 + right_m2; merged_hm4 = candidate if candidate < merged_hm4
        candidate = left_hm1 + right_m3; merged_hm4 = candidate if candidate < merged_hm4
        candidate = left_hm0 + right_m4; merged_hm4 = candidate if candidate < merged_hm4
        candidate = left_m4 + right_hm0; merged_hm4 = candidate if candidate < merged_hm4
        candidate = left_m3 + right_hm1; merged_hm4 = candidate if candidate < merged_hm4
        candidate = left_m2 + right_hm2; merged_hm4 = candidate if candidate < merged_hm4
        candidate = left_m1 + right_hm3; merged_hm4 = candidate if candidate < merged_hm4
        merged_hm4 = right_hm4 if right_hm4 < merged_hm4
      end

      merged_hm3 = 0
      if required_melds >= 3
        merged_hm3 = left_hm3
        candidate = left_hm2 + right_m1; merged_hm3 = candidate if candidate < merged_hm3
        candidate = left_hm1 + right_m2; merged_hm3 = candidate if candidate < merged_hm3
        candidate = left_hm0 + right_m3; merged_hm3 = candidate if candidate < merged_hm3
        candidate = left_m3 + right_hm0; merged_hm3 = candidate if candidate < merged_hm3
        candidate = left_m2 + right_hm1; merged_hm3 = candidate if candidate < merged_hm3
        candidate = left_m1 + right_hm2; merged_hm3 = candidate if candidate < merged_hm3
        merged_hm3 = right_hm3 if right_hm3 < merged_hm3
      end

      merged_hm2 = 0
      if required_melds >= 2
        merged_hm2 = left_hm2
        candidate = left_hm1 + right_m1; merged_hm2 = candidate if candidate < merged_hm2
        candidate = left_hm0 + right_m2; merged_hm2 = candidate if candidate < merged_hm2
        candidate = left_m2 + right_hm0; merged_hm2 = candidate if candidate < merged_hm2
        candidate = left_m1 + right_hm1; merged_hm2 = candidate if candidate < merged_hm2
        merged_hm2 = right_hm2 if right_hm2 < merged_hm2
      end

      merged_hm1 = left_hm1
      candidate = left_hm0 + right_m1; merged_hm1 = candidate if candidate < merged_hm1
      candidate = left_m1 + right_hm0; merged_hm1 = candidate if candidate < merged_hm1
      merged_hm1 = right_hm1 if right_hm1 < merged_hm1

      merged_hm0 = (left_hm0 < right_hm0) ? left_hm0 : right_hm0

      merged_m4 = 0
      if required_melds >= 4
        merged_m4 = left_m4
        candidate = left_m3 + right_m1; merged_m4 = candidate if candidate < merged_m4
        candidate = left_m2 + right_m2; merged_m4 = candidate if candidate < merged_m4
        candidate = left_m1 + right_m3; merged_m4 = candidate if candidate < merged_m4
        merged_m4 = right_m4 if right_m4 < merged_m4
      end

      merged_m3 = 0
      if required_melds >= 3
        merged_m3 = left_m3
        candidate = left_m2 + right_m1; merged_m3 = candidate if candidate < merged_m3
        candidate = left_m1 + right_m2; merged_m3 = candidate if candidate < merged_m3
        merged_m3 = right_m3 if right_m3 < merged_m3
      end

      merged_m2 = 0
      if required_melds >= 2
        merged_m2 = left_m2
        candidate = left_m1 + right_m1; merged_m2 = candidate if candidate < merged_m2
        merged_m2 = right_m2 if right_m2 < merged_m2
      end

      merged_m1 = (left_m1 < right_m1) ? left_m1 : right_m1

      (merged_m1 << NO_HEAD_MELDS_1_SHIFT) |
        (merged_m2 << NO_HEAD_MELDS_2_SHIFT) |
        (merged_m3 << NO_HEAD_MELDS_3_SHIFT) |
        (merged_m4 << NO_HEAD_MELDS_4_SHIFT) |
        (merged_hm0 << WITH_HEAD_MELDS_0_SHIFT) |
        (merged_hm1 << WITH_HEAD_MELDS_1_SHIFT) |
        (merged_hm2 << WITH_HEAD_MELDS_2_SHIFT) |
        (merged_hm3 << WITH_HEAD_MELDS_3_SHIFT) |
        (merged_hm4 << WITH_HEAD_MELDS_4_SHIFT)
    end
    private_class_method :convolve_entries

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
    private_class_method :min_missing_for_final_entry
  end
end
