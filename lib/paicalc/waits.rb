# frozen_string_literal: true

module PaiCalc
  # Zero-allocation Waiting Tiles (待ち牌) & Effective Tiles (有効牌) explorer.
  # All tile sets are returned as 34-bit Fixnum bitmasks (bit t == 1 <=> tile t is in set).
  #
  # Uses 3-suit partial convolutions (at most 6 convolutions per scan instead of 68),
  # pre-reversed 50-bit SWAR threshold checks, and O(1) incremental Chiitoitsu/Kokushi
  # pruning so every query stays 100% Pure Ruby and strictly 0 heap allocations.
  #
  # The `melds` parameter accepts either:
  #   - a 56-bit packed `melds` Fixnum built with `Hand.add_meld` (recommended), or
  #   - a plain meld count (0..4) when specific meld tile IDs are unavailable.
  #
  # When packed `melds` is supplied, any tile whose copies across the player's own closed hand
  # plus own melds/ankan reach 4 is excluded from waits and ukeire; if no other wait remains,
  # the hand is treated as noten (`waits_mask == 0`, `tenpai? == false`).
  # Empty-wall tenpai (karaten / 空テン) caused only by opponents' rivers/melds or dora
  # indicators remains tenpai.
  module Waits
    TENPAI = 0
    AGARI = Shanten::AGARI
    MAX_MELDS = 4
    TILES_PER_MELD = 3
    HEAD_TILES = 2
    EMPTY_HEAD_MISSING = 2
    CHIITOITSU_TARGET_PAIRS = 7
    CHIITOITSU_BASE_SHANTEN = 6
    KOKUSHI_BASE_SHANTEN = 13
    INACTIVE_SHANTEN = 99

    INDEX_MASK = Hand::INDEX_MASK
    TILE_DELTA = Hand::TILE_DELTA
    COUNT_SHIFT_BASE = Hand::COUNT_SHIFT_BASE
    COUNT_BITS = Hand::COUNT_BITS_PER_RANK
    COUNT_MASK = Hand::COUNT_MASK
    MAX_COPIES = Hand::MAX_TILE_COPIES
    LOW_TERMINAL_SHIFT = COUNT_SHIFT_BASE
    HIGH_TERMINAL_SHIFT = COUNT_SHIFT_BASE + (Hand::TERMINAL_HIGH_RANK * COUNT_BITS)

    SUIT_RANK_COUNT = Hand::SUIT_RANK_COUNT
    HONOR_RANK_COUNT = Hand::HONOR_RANK_COUNT
    MANZU_OFFSET = Hand::MANZU_OFFSET
    PINZU_OFFSET = Hand::PINZU_OFFSET
    SOUZU_OFFSET = Hand::SOUZU_OFFSET
    HONOR_OFFSET = Hand::HONOR_OFFSET
    TERMINAL_HIGH_RANK = Hand::TERMINAL_HIGH_RANK

    LANE_BITS = LUT::LANE_BITS
    LANE_VALUE_BITS = LUT::LANE_VALUE_BITS
    LANE_MASK = LUT::LANE_MASK
    FIVE_LANES_BITS = LUT::HEAD_LANE_OFFSET * LANE_BITS
    TEN_LANES_MASK = (1 << (LUT::LANE_COUNT * LANE_BITS)) - 1
    WITH_HEAD_MELDS_0_SHIFT = LUT::WITH_HEAD_MELDS_0_SHIFT
    PAIRS_SHIFT = LUT::PAIRS_SHIFT
    KINDS_SHIFT = LUT::KINDS_SHIFT
    SUMMARY_MASK = LUT::SUMMARY_MASK

    BOTH_HALVES_MULTIPLIER = (1 << FIVE_LANES_BITS) + 1
    ACTIVE_MASK_BY_MELDS = [
      0,
      ((1 << (2 * LANE_BITS)) - 1) * BOTH_HALVES_MULTIPLIER,
      ((1 << (3 * LANE_BITS)) - 1) * BOTH_HALVES_MULTIPLIER,
      ((1 << (4 * LANE_BITS)) - 1) * BOTH_HALVES_MULTIPLIER,
      TEN_LANES_MASK
    ].freeze
    ACTIVE_ONES_BY_MELDS = [
      0,
      (1 | (1 << LANE_BITS)) * BOTH_HALVES_MULTIPLIER,
      (1 | (1 << LANE_BITS) | (1 << (2 * LANE_BITS))) * BOTH_HALVES_MULTIPLIER,
      (1 | (1 << LANE_BITS) | (1 << (2 * LANE_BITS)) | (1 << (3 * LANE_BITS))) * BOTH_HALVES_MULTIPLIER,
      LUT::ALL_LANES_ONE
    ].freeze
    ACTIVE_GUARD_BY_MELDS = ACTIVE_ONES_BY_MELDS.map { |ones| ones << LANE_VALUE_BITS }.freeze

    # SWAR bitmasks for 48-bit parallel popcount (covers all 34 tile bits)
    POPCOUNT_MASK_1 = 0x555555555555 # alternating 1-bit groups (0101...)
    POPCOUNT_MASK_2 = 0x333333333333 # alternating 2-bit groups (0011...)
    POPCOUNT_MASK_4 = 0x0F0F0F0F0F0F # alternating 4-bit groups (00001111...)
    POPCOUNT_RESULT_MASK = 0x7F      # max 34 <= 127

    private_constant :TENPAI, :AGARI, :MAX_MELDS, :TILES_PER_MELD, :HEAD_TILES, :EMPTY_HEAD_MISSING,
                     :CHIITOITSU_TARGET_PAIRS, :CHIITOITSU_BASE_SHANTEN, :KOKUSHI_BASE_SHANTEN, :INACTIVE_SHANTEN,
                     :INDEX_MASK, :TILE_DELTA, :COUNT_SHIFT_BASE, :COUNT_BITS, :COUNT_MASK, :MAX_COPIES,
                     :LOW_TERMINAL_SHIFT, :HIGH_TERMINAL_SHIFT,
                     :SUIT_RANK_COUNT, :HONOR_RANK_COUNT,
                     :MANZU_OFFSET, :PINZU_OFFSET, :SOUZU_OFFSET, :HONOR_OFFSET, :TERMINAL_HIGH_RANK,
                     :LANE_BITS, :LANE_VALUE_BITS, :LANE_MASK, :FIVE_LANES_BITS, :TEN_LANES_MASK,
                     :WITH_HEAD_MELDS_0_SHIFT, :PAIRS_SHIFT, :KINDS_SHIFT, :SUMMARY_MASK,
                     :BOTH_HALVES_MULTIPLIER, :ACTIVE_MASK_BY_MELDS, :ACTIVE_ONES_BY_MELDS, :ACTIVE_GUARD_BY_MELDS,
                     :POPCOUNT_MASK_1, :POPCOUNT_MASK_2, :POPCOUNT_MASK_4, :POPCOUNT_RESULT_MASK

    module_function

    # Returns a 34-bit Fixnum bitmask of winning tiles (tiles that bring shanten to -1)
    # for a 13-tile (or 3*(4-meld_count)+1) hand. Returns 0 if the hand is not tenpai
    # or if every winning tile is exhausted (4 copies) by own closed hand + own `melds`.
    def waits_mask(m, p, s, z, melds = 0)
      meld_count = resolve_meld_count(melds)
      packed_melds = resolve_packed_melds(melds)
      scan_add_tiles(m, p, s, z, meld_count, packed_melds, true)
    end

    # Returns true iff the hand is genuinely tenpai (at least one waiting tile remains
    # unexhausted by own closed hand + own `melds`). Karaten (empty wall due to opponents'
    # discards/melds or dora indicators) remains true.
    def tenpai?(m, p, s, z, melds = 0)
      !waits_mask(m, p, s, z, melds).zero?
    end

    # Returns a 34-bit Fixnum bitmask of all tiles that strictly decrease shanten
    # (effective tiles / 有効牌), excluding tiles exhausted by own hand + own `melds`.
    def ukeire_mask(m, p, s, z, melds = 0)
      meld_count = resolve_meld_count(melds)
      packed_melds = resolve_packed_melds(melds)
      scan_add_tiles(m, p, s, z, meld_count, packed_melds, false)
    end

    # For a 14-tile (or 3*(4-meld_count)+2) hand after drawing, returns a 34-bit Fixnum
    # bitmask of tiles in hand whose discard leaves the hand genuinely tenpai (waits_mask != 0).
    def tenpai_discards_mask(m, p, s, z, melds = 0)
      meld_count = resolve_meld_count(melds)
      packed_melds = resolve_packed_melds(melds)
      return discards_for_target(m, p, s, z, meld_count, TENPAI) if packed_melds.zero?

      tenpai_discards_for_melds(m, p, s, z, meld_count, packed_melds)
    end

    # For a 14-tile (or 3*(4-meld_count)+2) hand, returns a 34-bit Fixnum bitmask of
    # tiles in hand whose discard achieves the minimum possible shanten.
    def best_discards_mask(m, p, s, z, melds = 0)
      meld_count = resolve_meld_count(melds)
      current_shanten = Shanten.calculate(m, p, s, z, meld_count)
      target_shanten =
        if current_shanten < TENPAI
          TENPAI
        else
          current_shanten
        end

      packed_melds = resolve_packed_melds(melds)
      if (target_shanten == TENPAI) && !packed_melds.zero?
        real_tenpai_discards = tenpai_discards_for_melds(m, p, s, z, meld_count, packed_melds)
        return real_tenpai_discards unless real_tenpai_discards.zero?
      end

      discards_for_target(m, p, s, z, meld_count, target_shanten)
    end

    # Counts how many tile copies remain (out of 4 each) across all tile kinds in mask,
    # subtracting tiles already in own closed hand (m, p, s, z), optional visible board tiles,
    # and optional packed own `melds`.
    def live_tile_count(mask, m, p, s, z, visible_m = 0, visible_p = 0, visible_s = 0, visible_z = 0, melds = 0)
      packed_melds = resolve_packed_melds(melds)
      total = 0
      rank = 0
      while rank < SUIT_RANK_COUNT
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
        manzu_tile = MANZU_OFFSET + rank
        pinzu_tile = PINZU_OFFSET + rank
        souzu_tile = SOUZU_OFFSET + rank

        total += remaining_copies(m, visible_m, shift, packed_melds, manzu_tile) if tile_in_mask?(mask, manzu_tile)
        total += remaining_copies(p, visible_p, shift, packed_melds, pinzu_tile) if tile_in_mask?(mask, pinzu_tile)
        total += remaining_copies(s, visible_s, shift, packed_melds, souzu_tile) if tile_in_mask?(mask, souzu_tile)
        rank += 1
      end

      rank = 0
      while rank < HONOR_RANK_COUNT
        honor_tile = HONOR_OFFSET + rank
        if tile_in_mask?(mask, honor_tile)
          shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
          total += remaining_copies(z, visible_z, shift, packed_melds, honor_tile)
        end
        rank += 1
      end

      total
    end

    # Fast SWAR popcount for a 34-bit Fixnum bitmask (0-alloc).
    def popcount(mask)
      bits = mask
      bits -= (bits >> 1) & POPCOUNT_MASK_1
      bits = (bits & POPCOUNT_MASK_2) + ((bits >> 2) & POPCOUNT_MASK_2)
      bits = (bits + (bits >> 4)) & POPCOUNT_MASK_4
      bits += bits >> 8
      bits += bits >> 16
      bits += bits >> 32
      bits & POPCOUNT_RESULT_MASK
    end

    # --- Private Bitwise & Partial-Convolution Scanners ---

    def resolve_meld_count(melds)
      return melds if melds <= MAX_MELDS

      Hand.meld_count(melds)
    end
    private_class_method :resolve_meld_count

    def resolve_packed_melds(melds)
      (melds <= MAX_MELDS) ? 0 : melds
    end
    private_class_method :resolve_packed_melds

    def tile_in_mask?(mask, tile_id) = (mask & (1 << tile_id)) != 0
    private_class_method :tile_in_mask?

    def remaining_copies(hand_suit, visible_suit, shift, packed_melds, tile_id)
      used = ((hand_suit >> shift) & COUNT_MASK) + ((visible_suit >> shift) & COUNT_MASK)
      used += Hand.meld_tile_count(packed_melds, tile_id) unless packed_melds.zero?
      remaining = MAX_COPIES - used
      (remaining > 0) ? remaining : 0
    end
    private_class_method :remaining_copies

    # Returns a 34-bit Fixnum bitmask of tiles whose total count across closed hand + own
    # packed melds has reached MAX_COPIES (4).
    def exhausted_tiles_mask(m, p, s, z, packed_melds)
      return 0 if packed_melds.zero?

      exhausted = 0
      total_melds = Hand.meld_count(packed_melds)
      index = 0
      while index < total_melds
        slot = Hand.meld_slot(packed_melds, index)
        base = Hand.meld_base_tile(slot)
        meld_type = Hand.meld_type(slot)

        if meld_type >= Hand::MELD_DAIMINKAN
          exhausted |= (1 << base)
        elsif meld_type == Hand::MELD_PON
          exhausted |= (1 << base) if tile_exhausted_by_self?(m, p, s, z, packed_melds, base)
        elsif meld_type == Hand::MELD_CHII
          exhausted |= (1 << base) if tile_exhausted_by_self?(m, p, s, z, packed_melds, base)
          exhausted |= (1 << (base + 1)) if tile_exhausted_by_self?(m, p, s, z, packed_melds, base + 1)
          exhausted |= (1 << (base + 2)) if tile_exhausted_by_self?(m, p, s, z, packed_melds, base + 2)
        end

        index += 1
      end
      exhausted
    end
    private_class_method :exhausted_tiles_mask

    def tile_exhausted_by_self?(m, p, s, z, packed_melds, tile_id)
      closed_copies = Hand.tile_count_by_id(m, p, s, z, tile_id)
      meld_copies = Hand.meld_tile_count(packed_melds, tile_id)
      (closed_copies + meld_copies) >= MAX_COPIES
    end
    private_class_method :tile_exhausted_by_self?

    # Shared engine for waits_mask (tenpai_only = true) and ukeire_mask (tenpai_only = false).
    # Precomputes LUT entries and 3-suit partial convolutions once, then tests all 34 tiles via
    # branchless reversed-lane SWAR threshold checks plus O(1) incremental chiitoitsu/kokushi.
    def scan_add_tiles(m, p, s, z, meld_count, packed_melds, tenpai_only)
      suit_lut = LUT.suit_lut
      honor_lut = LUT.honor_lut
      required_melds = MAX_MELDS - meld_count

      manzu_entry = m.zero? ? 0 : suit_lut[m & INDEX_MASK]
      pinzu_entry = p.zero? ? 0 : suit_lut[p & INDEX_MASK]
      souzu_entry = s.zero? ? 0 : suit_lut[s & INDEX_MASK]
      honor_entry = z.zero? ? 0 : honor_lut[z & INDEX_MASK]

      pinzu_honor = 0
      without_manzu = 0
      if required_melds.zero?
        base_regular = Shanten.regular_from_entries(manzu_entry, pinzu_entry, souzu_entry, honor_entry, 0)
      else
        pinzu_honor = Shanten.combine_entries(pinzu_entry, honor_entry, required_melds)
        without_manzu = Shanten.combine_entries(pinzu_honor, souzu_entry, required_melds)
        base_regular = regular_shanten_with_three(without_manzu, manzu_entry, required_melds)
      end

      return 0 if base_regular == AGARI

      current_shanten = base_regular
      base_chiitoitsu = INACTIVE_SHANTEN
      base_kokushi = INACTIVE_SHANTEN
      base_kinds = 0
      kokushi_pairs = 0

      if meld_count.zero?
        base_pairs = summary_pairs(manzu_entry, pinzu_entry, souzu_entry, honor_entry)
        base_kinds = summary_kinds(manzu_entry, pinzu_entry, souzu_entry, honor_entry)
        base_chiitoitsu = chiitoitsu_shanten_from_counts(base_pairs, base_kinds)
        current_shanten = base_chiitoitsu if base_chiitoitsu < current_shanten
        return 0 if current_shanten == AGARI

        kokushi_packed = kokushi_counts(m, p, s, honor_entry)
        kokushi_kinds = kokushi_packed & SUMMARY_MASK
        kokushi_pairs = kokushi_packed >> LANE_VALUE_BITS
        base_kokushi = kokushi_shanten_from_counts(kokushi_kinds, kokushi_pairs)
        current_shanten = base_kokushi if base_kokushi < current_shanten
        return 0 if current_shanten == AGARI
      end

      return 0 if tenpai_only && (current_shanten != TENPAI)

      target_shanten = current_shanten - 1
      exhausted_mask = exhausted_tiles_mask(m, p, s, z, packed_melds)
      mask = 0

      if base_regular == current_shanten
        mask |=
          if required_melds.zero?
            head_only_add_mask(
              m, p, s, z, manzu_entry, pinzu_entry, souzu_entry, honor_entry, target_shanten + 1, exhausted_mask
            )
          else
            regular_add_mask(
              m, p, s, z, manzu_entry, pinzu_entry, souzu_entry, honor_entry,
              pinzu_honor, without_manzu, required_melds, target_shanten + 1, exhausted_mask
            )
          end
      end

      mask |= chiitoitsu_add_mask(m, p, s, z, base_kinds) if base_chiitoitsu == current_shanten
      mask |= kokushi_add_mask(m, p, s, z, kokushi_pairs) if base_kokushi == current_shanten
      mask &= ~exhausted_mask unless exhausted_mask.zero?
      mask
    end
    private_class_method :scan_add_tiles

    def regular_shanten_with_three(three_suits_entry, fourth_entry, required_melds)
      if three_suits_entry.zero?
        return (required_melds * TILES_PER_MELD) + EMPTY_HEAD_MISSING - 1 if fourth_entry.zero?

        ((fourth_entry >> (WITH_HEAD_MELDS_0_SHIFT + (required_melds * LANE_BITS))) & LANE_MASK) - 1
      elsif fourth_entry.zero?
        ((three_suits_entry >> (WITH_HEAD_MELDS_0_SHIFT + (required_melds * LANE_BITS))) & LANE_MASK) - 1
      else
        Shanten.min_missing_for_final_entry(three_suits_entry, fourth_entry, required_melds) - 1
      end
    end
    private_class_method :regular_shanten_with_three

    def regular_add_mask(m, p, s, z, manzu_entry, pinzu_entry, souzu_entry, honor_entry,
                         pinzu_honor, without_manzu, required_melds, target_missing, exhausted_mask)
      skip_empty_suit = target_missing.zero?
      mask = 0

      unless skip_empty_suit && m.zero?
        mask |= scan_suit_regular_add(m, MANZU_OFFSET, without_manzu, required_melds, target_missing, exhausted_mask)
      end

      scan_pinzu = !(skip_empty_suit && p.zero?)
      scan_honor = !(skip_empty_suit && z.zero?)
      if scan_pinzu || scan_honor
        manzu_souzu = Shanten.combine_entries(manzu_entry, souzu_entry, required_melds)
        if scan_pinzu
          without_pinzu = Shanten.combine_entries(manzu_souzu, honor_entry, required_melds)
          mask |= scan_suit_regular_add(p, PINZU_OFFSET, without_pinzu, required_melds, target_missing, exhausted_mask)
        end
        if scan_honor
          without_honor = Shanten.combine_entries(manzu_souzu, pinzu_entry, required_melds)
          mask |= scan_suit_regular_add(z, HONOR_OFFSET, without_honor, required_melds, target_missing, exhausted_mask)
        end
      end

      unless skip_empty_suit && s.zero?
        without_souzu = Shanten.combine_entries(pinzu_honor, manzu_entry, required_melds)
        mask |= scan_suit_regular_add(s, SOUZU_OFFSET, without_souzu, required_melds, target_missing, exhausted_mask)
      end

      mask
    end
    private_class_method :regular_add_mask

    def scan_suit_regular_add(suit_value, suit_offset, without_suit, required_melds, target_missing, exhausted_mask)
      honor_suit = (suit_offset == HONOR_OFFSET)
      rank_count = honor_suit ? HONOR_RANK_COUNT : SUIT_RANK_COUNT
      lut = honor_suit ? LUT.honor_lut : LUT.suit_lut

      if without_suit.zero?
        with_head_shift = WITH_HEAD_MELDS_0_SHIFT + (required_melds * LANE_BITS)
        mask = 0
        rank = 0
        while rank < rank_count
          shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
          tile_bit = 1 << (suit_offset + rank)
          if (((suit_value >> shift) & COUNT_MASK) < MAX_COPIES) && ((exhausted_mask & tile_bit) == 0)
            entry = lut[(suit_value + TILE_DELTA[rank]) & INDEX_MASK]
            mask |= tile_bit if ((entry >> with_head_shift) & LANE_MASK) <= target_missing
          end
          rank += 1
        end
        return mask
      end

      reversed_without = Shanten.reverse_lanes_for_melds(without_suit, required_melds)
      active_mask = ACTIVE_MASK_BY_MELDS[required_melds]
      active_guard = ACTIVE_GUARD_BY_MELDS[required_melds]
      threshold = (target_missing + 1) * ACTIVE_ONES_BY_MELDS[required_melds]

      mask = 0
      rank = 0
      while rank < rank_count
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
        tile_bit = 1 << (suit_offset + rank)
        if (((suit_value >> shift) & COUNT_MASK) < MAX_COPIES) && ((exhausted_mask & tile_bit) == 0)
          entry = lut[(suit_value + TILE_DELTA[rank]) & INDEX_MASK]
          sums = reversed_without + (entry & active_mask)
          mask |= tile_bit if (((sums | active_guard) - threshold) & active_guard) != active_guard
        end
        rank += 1
      end
      mask
    end
    private_class_method :scan_suit_regular_add

    def head_only_add_mask(m, p, s, z, manzu_entry, pinzu_entry, souzu_entry, honor_entry,
                           target_missing, exhausted_mask)
      skip_empty_suit = target_missing.zero?
      hm_manzu = head_missing_for_entry(manzu_entry)
      hm_pinzu = head_missing_for_entry(pinzu_entry)
      hm_souzu = head_missing_for_entry(souzu_entry)
      hm_honor = head_missing_for_entry(honor_entry)

      mask = 0
      unless skip_empty_suit && m.zero?
        other_min = min_three(hm_pinzu, hm_souzu, hm_honor)
        mask |= scan_suit_head_only_add(m, MANZU_OFFSET, other_min, target_missing, exhausted_mask)
      end
      unless skip_empty_suit && p.zero?
        other_min = min_three(hm_manzu, hm_souzu, hm_honor)
        mask |= scan_suit_head_only_add(p, PINZU_OFFSET, other_min, target_missing, exhausted_mask)
      end
      unless skip_empty_suit && s.zero?
        other_min = min_three(hm_manzu, hm_pinzu, hm_honor)
        mask |= scan_suit_head_only_add(s, SOUZU_OFFSET, other_min, target_missing, exhausted_mask)
      end
      unless skip_empty_suit && z.zero?
        other_min = min_three(hm_manzu, hm_pinzu, hm_souzu)
        mask |= scan_suit_head_only_add(z, HONOR_OFFSET, other_min, target_missing, exhausted_mask)
      end
      mask
    end
    private_class_method :head_only_add_mask

    def scan_suit_head_only_add(suit_value, suit_offset, other_min, target_missing, exhausted_mask)
      honor_suit = (suit_offset == HONOR_OFFSET)
      rank_count = honor_suit ? HONOR_RANK_COUNT : SUIT_RANK_COUNT
      lut = honor_suit ? LUT.honor_lut : LUT.suit_lut
      always_satisfied = (other_min <= target_missing)

      mask = 0
      rank = 0
      while rank < rank_count
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
        tile_bit = 1 << (suit_offset + rank)
        if (((suit_value >> shift) & COUNT_MASK) < MAX_COPIES) && ((exhausted_mask & tile_bit) == 0)
          if always_satisfied
            mask |= tile_bit
          else
            entry = lut[(suit_value + TILE_DELTA[rank]) & INDEX_MASK]
            mask |= tile_bit if ((entry >> WITH_HEAD_MELDS_0_SHIFT) & LANE_MASK) <= target_missing
          end
        end
        rank += 1
      end
      mask
    end
    private_class_method :scan_suit_head_only_add

    # Any tile with count == 1 adds a pair; when kinds < 7, any tile with count == 0 reduces missing kinds.
    def chiitoitsu_add_mask(m, p, s, z, base_kinds)
      accept_missing_kind = (base_kinds < CHIITOITSU_TARGET_PAIRS)
      mask = 0
      rank = 0
      while rank < SUIT_RANK_COUNT
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
        copies = (m >> shift) & COUNT_MASK
        mask |= (1 << (MANZU_OFFSET + rank)) if (copies == 1) || (accept_missing_kind && copies.zero?)
        copies = (p >> shift) & COUNT_MASK
        mask |= (1 << (PINZU_OFFSET + rank)) if (copies == 1) || (accept_missing_kind && copies.zero?)
        copies = (s >> shift) & COUNT_MASK
        mask |= (1 << (SOUZU_OFFSET + rank)) if (copies == 1) || (accept_missing_kind && copies.zero?)
        rank += 1
      end

      rank = 0
      while rank < HONOR_RANK_COUNT
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
        copies = (z >> shift) & COUNT_MASK
        mask |= (1 << (HONOR_OFFSET + rank)) if (copies == 1) || (accept_missing_kind && copies.zero?)
        rank += 1
      end
      mask
    end
    private_class_method :chiitoitsu_add_mask

    # Only the 13 orphan tiles can reduce kokushi shanten: count == 0 always helps; count == 1 helps iff no pair yet.
    def kokushi_add_mask(m, p, s, z, kokushi_pairs)
      needs_pair = kokushi_pairs.zero?
      mask = 0

      copies = (m >> LOW_TERMINAL_SHIFT) & COUNT_MASK
      mask |= (1 << MANZU_OFFSET) if copies.zero? || (needs_pair && (copies == 1))
      copies = (m >> HIGH_TERMINAL_SHIFT) & COUNT_MASK
      mask |= (1 << (MANZU_OFFSET + TERMINAL_HIGH_RANK)) if copies.zero? || (needs_pair && (copies == 1))

      copies = (p >> LOW_TERMINAL_SHIFT) & COUNT_MASK
      mask |= (1 << PINZU_OFFSET) if copies.zero? || (needs_pair && (copies == 1))
      copies = (p >> HIGH_TERMINAL_SHIFT) & COUNT_MASK
      mask |= (1 << (PINZU_OFFSET + TERMINAL_HIGH_RANK)) if copies.zero? || (needs_pair && (copies == 1))

      copies = (s >> LOW_TERMINAL_SHIFT) & COUNT_MASK
      mask |= (1 << SOUZU_OFFSET) if copies.zero? || (needs_pair && (copies == 1))
      copies = (s >> HIGH_TERMINAL_SHIFT) & COUNT_MASK
      mask |= (1 << (SOUZU_OFFSET + TERMINAL_HIGH_RANK)) if copies.zero? || (needs_pair && (copies == 1))

      rank = 0
      while rank < HONOR_RANK_COUNT
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
        copies = (z >> shift) & COUNT_MASK
        mask |= (1 << (HONOR_OFFSET + rank)) if copies.zero? || (needs_pair && (copies == 1))
        rank += 1
      end
      mask
    end
    private_class_method :kokushi_add_mask

    def tenpai_discards_for_melds(m, p, s, z, meld_count, packed_melds)
      candidate_discards = discards_for_target(m, p, s, z, meld_count, TENPAI)
      return 0 if candidate_discards.zero?

      mask = 0
      rank = 0
      while rank < SUIT_RANK_COUNT
        delta = TILE_DELTA[rank]

        manzu_bit = 1 << (MANZU_OFFSET + rank)
        if ((candidate_discards & manzu_bit) != 0) &&
           !scan_add_tiles(m - delta, p, s, z, meld_count, packed_melds, true).zero?
          mask |= manzu_bit
        end

        pinzu_bit = 1 << (PINZU_OFFSET + rank)
        if ((candidate_discards & pinzu_bit) != 0) &&
           !scan_add_tiles(m, p - delta, s, z, meld_count, packed_melds, true).zero?
          mask |= pinzu_bit
        end

        souzu_bit = 1 << (SOUZU_OFFSET + rank)
        if ((candidate_discards & souzu_bit) != 0) &&
           !scan_add_tiles(m, p, s - delta, z, meld_count, packed_melds, true).zero?
          mask |= souzu_bit
        end

        rank += 1
      end

      rank = 0
      while rank < HONOR_RANK_COUNT
        honor_bit = 1 << (HONOR_OFFSET + rank)
        if ((candidate_discards & honor_bit) != 0) &&
           !scan_add_tiles(m, p, s, z - TILE_DELTA[rank], meld_count, packed_melds, true).zero?
          mask |= honor_bit
        end
        rank += 1
      end

      mask
    end
    private_class_method :tenpai_discards_for_melds

    def discards_for_target(m, p, s, z, meld_count, target_shanten)
      suit_lut = LUT.suit_lut
      honor_lut = LUT.honor_lut
      required_melds = MAX_MELDS - meld_count

      manzu_entry = m.zero? ? 0 : suit_lut[m & INDEX_MASK]
      pinzu_entry = p.zero? ? 0 : suit_lut[p & INDEX_MASK]
      souzu_entry = s.zero? ? 0 : suit_lut[s & INDEX_MASK]
      honor_entry = z.zero? ? 0 : honor_lut[z & INDEX_MASK]

      pinzu_honor = 0
      without_manzu = 0
      if required_melds.zero?
        base_regular = Shanten.regular_from_entries(manzu_entry, pinzu_entry, souzu_entry, honor_entry, 0)
      else
        pinzu_honor = Shanten.combine_entries(pinzu_entry, honor_entry, required_melds)
        without_manzu = Shanten.combine_entries(pinzu_honor, souzu_entry, required_melds)
        base_regular = regular_shanten_with_three(without_manzu, manzu_entry, required_melds)
      end

      current_shanten = base_regular
      base_chiitoitsu = INACTIVE_SHANTEN
      base_kokushi = INACTIVE_SHANTEN
      base_kinds = 0
      kokushi_pairs = 0

      if meld_count.zero?
        base_pairs = summary_pairs(manzu_entry, pinzu_entry, souzu_entry, honor_entry)
        base_kinds = summary_kinds(manzu_entry, pinzu_entry, souzu_entry, honor_entry)
        base_chiitoitsu = chiitoitsu_shanten_from_counts(base_pairs, base_kinds)
        current_shanten = base_chiitoitsu if base_chiitoitsu < current_shanten

        kokushi_packed = kokushi_counts(m, p, s, honor_entry)
        kokushi_kinds = kokushi_packed & SUMMARY_MASK
        kokushi_pairs = kokushi_packed >> LANE_VALUE_BITS
        base_kokushi = kokushi_shanten_from_counts(kokushi_kinds, kokushi_pairs)
        current_shanten = base_kokushi if base_kokushi < current_shanten
      end

      return 0 if current_shanten > target_shanten

      # Guard against oversized (>14-tile) inputs where discarding 1 tile could stay below target_shanten.
      if current_shanten < target_shanten
        total_closed = Hand.suit_total(m) + Hand.suit_total(p) + Hand.suit_total(s) + Hand.suit_total(z)
        standard_drawn_tiles = (required_melds * TILES_PER_MELD) + HEAD_TILES
        return discards_exact_fallback(m, p, s, z, meld_count, target_shanten) if total_closed > standard_drawn_tiles
      end

      mask = 0
      if base_regular <= target_shanten
        mask |=
          if required_melds.zero?
            head_only_discard_mask(m, p, s, z, manzu_entry, pinzu_entry, souzu_entry, honor_entry, target_shanten + 1)
          else
            regular_discard_mask(
              m, p, s, z, manzu_entry, pinzu_entry, souzu_entry, honor_entry,
              pinzu_honor, without_manzu, required_melds, target_shanten + 1
            )
          end
      end

      if base_chiitoitsu <= target_shanten
        mask |= chiitoitsu_discard_mask(m, p, s, z, base_kinds, target_shanten - base_chiitoitsu)
      end
      if base_kokushi <= target_shanten
        mask |= kokushi_discard_mask(m, p, s, z, kokushi_pairs, target_shanten - base_kokushi)
      end

      mask
    end
    private_class_method :discards_for_target

    def discards_exact_fallback(m, p, s, z, meld_count, target_shanten)
      mask = 0
      rank = 0
      while rank < SUIT_RANK_COUNT
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
        delta = TILE_DELTA[rank]

        if (((m >> shift) & COUNT_MASK) != 0) &&
           (Shanten.calculate(m - delta, p, s, z, meld_count) == target_shanten)
          mask |= (1 << (MANZU_OFFSET + rank))
        end
        if (((p >> shift) & COUNT_MASK) != 0) &&
           (Shanten.calculate(m, p - delta, s, z, meld_count) == target_shanten)
          mask |= (1 << (PINZU_OFFSET + rank))
        end
        if (((s >> shift) & COUNT_MASK) != 0) &&
           (Shanten.calculate(m, p, s - delta, z, meld_count) == target_shanten)
          mask |= (1 << (SOUZU_OFFSET + rank))
        end
        rank += 1
      end

      rank = 0
      while rank < HONOR_RANK_COUNT
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
        if (((z >> shift) & COUNT_MASK) != 0) &&
           (Shanten.calculate(m, p, s, z - TILE_DELTA[rank], meld_count) == target_shanten)
          mask |= (1 << (HONOR_OFFSET + rank))
        end
        rank += 1
      end

      mask
    end
    private_class_method :discards_exact_fallback

    def regular_discard_mask(m, p, s, z, manzu_entry, pinzu_entry, souzu_entry, honor_entry,
                             pinzu_honor, without_manzu, required_melds, target_missing)
      mask = 0
      mask |= scan_suit_regular_discard(m, MANZU_OFFSET, without_manzu, required_melds, target_missing) unless m.zero?

      if !p.zero? || !z.zero?
        manzu_souzu = Shanten.combine_entries(manzu_entry, souzu_entry, required_melds)
        unless p.zero?
          without_pinzu = Shanten.combine_entries(manzu_souzu, honor_entry, required_melds)
          mask |= scan_suit_regular_discard(p, PINZU_OFFSET, without_pinzu, required_melds, target_missing)
        end
        unless z.zero?
          without_honor = Shanten.combine_entries(manzu_souzu, pinzu_entry, required_melds)
          mask |= scan_suit_regular_discard(z, HONOR_OFFSET, without_honor, required_melds, target_missing)
        end
      end

      unless s.zero?
        without_souzu = Shanten.combine_entries(pinzu_honor, manzu_entry, required_melds)
        mask |= scan_suit_regular_discard(s, SOUZU_OFFSET, without_souzu, required_melds, target_missing)
      end

      mask
    end
    private_class_method :regular_discard_mask

    def scan_suit_regular_discard(suit_value, suit_offset, without_suit, required_melds, target_missing)
      honor_suit = (suit_offset == HONOR_OFFSET)
      rank_count = honor_suit ? HONOR_RANK_COUNT : SUIT_RANK_COUNT
      lut = honor_suit ? LUT.honor_lut : LUT.suit_lut

      if without_suit.zero?
        with_head_shift = WITH_HEAD_MELDS_0_SHIFT + (required_melds * LANE_BITS)
        mask = 0
        rank = 0
        while rank < rank_count
          shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
          if ((suit_value >> shift) & COUNT_MASK) != 0
            entry = lut[(suit_value - TILE_DELTA[rank]) & INDEX_MASK]
            mask |= (1 << (suit_offset + rank)) if ((entry >> with_head_shift) & LANE_MASK) <= target_missing
          end
          rank += 1
        end
        return mask
      end

      reversed_without = Shanten.reverse_lanes_for_melds(without_suit, required_melds)
      active_mask = ACTIVE_MASK_BY_MELDS[required_melds]
      active_guard = ACTIVE_GUARD_BY_MELDS[required_melds]
      threshold = (target_missing + 1) * ACTIVE_ONES_BY_MELDS[required_melds]

      mask = 0
      rank = 0
      while rank < rank_count
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
        if ((suit_value >> shift) & COUNT_MASK) != 0
          entry = lut[(suit_value - TILE_DELTA[rank]) & INDEX_MASK]
          sums = reversed_without + (entry & active_mask)
          mask |= (1 << (suit_offset + rank)) if (((sums | active_guard) - threshold) & active_guard) != active_guard
        end
        rank += 1
      end
      mask
    end
    private_class_method :scan_suit_regular_discard

    def head_only_discard_mask(m, p, s, z, manzu_entry, pinzu_entry, souzu_entry, honor_entry, target_missing)
      hm_manzu = head_missing_for_entry(manzu_entry)
      hm_pinzu = head_missing_for_entry(pinzu_entry)
      hm_souzu = head_missing_for_entry(souzu_entry)
      hm_honor = head_missing_for_entry(honor_entry)

      mask = 0
      unless m.zero?
        mask |= scan_suit_head_only_discard(m, MANZU_OFFSET, min_three(hm_pinzu, hm_souzu, hm_honor), target_missing)
      end
      unless p.zero?
        mask |= scan_suit_head_only_discard(p, PINZU_OFFSET, min_three(hm_manzu, hm_souzu, hm_honor), target_missing)
      end
      unless s.zero?
        mask |= scan_suit_head_only_discard(s, SOUZU_OFFSET, min_three(hm_manzu, hm_pinzu, hm_honor), target_missing)
      end
      unless z.zero?
        mask |= scan_suit_head_only_discard(z, HONOR_OFFSET, min_three(hm_manzu, hm_pinzu, hm_souzu), target_missing)
      end
      mask
    end
    private_class_method :head_only_discard_mask

    def scan_suit_head_only_discard(suit_value, suit_offset, other_min, target_missing)
      honor_suit = (suit_offset == HONOR_OFFSET)
      rank_count = honor_suit ? HONOR_RANK_COUNT : SUIT_RANK_COUNT
      lut = honor_suit ? LUT.honor_lut : LUT.suit_lut
      always_satisfied = (other_min <= target_missing)

      mask = 0
      rank = 0
      while rank < rank_count
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
        if ((suit_value >> shift) & COUNT_MASK) != 0
          if always_satisfied
            mask |= (1 << (suit_offset + rank))
          else
            entry = lut[(suit_value - TILE_DELTA[rank]) & INDEX_MASK]
            mask |= (1 << (suit_offset + rank)) if ((entry >> WITH_HEAD_MELDS_0_SHIFT) & LANE_MASK) <= target_missing
          end
        end
        rank += 1
      end
      mask
    end
    private_class_method :scan_suit_head_only_discard

    def chiitoitsu_discard_mask(m, p, s, z, base_kinds, slack)
      single_costs_one = (base_kinds <= CHIITOITSU_TARGET_PAIRS)
      mask = 0
      rank = 0
      while rank < SUIT_RANK_COUNT
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
        copies = (m >> shift) & COUNT_MASK
        mask |= (1 << (MANZU_OFFSET + rank)) if chiitoitsu_discard_ok?(copies, single_costs_one, slack)
        copies = (p >> shift) & COUNT_MASK
        mask |= (1 << (PINZU_OFFSET + rank)) if chiitoitsu_discard_ok?(copies, single_costs_one, slack)
        copies = (s >> shift) & COUNT_MASK
        mask |= (1 << (SOUZU_OFFSET + rank)) if chiitoitsu_discard_ok?(copies, single_costs_one, slack)
        rank += 1
      end

      rank = 0
      while rank < HONOR_RANK_COUNT
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
        copies = (z >> shift) & COUNT_MASK
        mask |= (1 << (HONOR_OFFSET + rank)) if chiitoitsu_discard_ok?(copies, single_costs_one, slack)
        rank += 1
      end
      mask
    end
    private_class_method :chiitoitsu_discard_mask

    def chiitoitsu_discard_ok?(copies, single_costs_one, slack)
      return false if copies.zero?
      return true if (copies >= 3) || (slack >= 1)
      return false if copies == 2

      !single_costs_one
    end
    private_class_method :chiitoitsu_discard_ok?

    def kokushi_discard_mask(m, p, s, z, kokushi_pairs, slack)
      pair_costs_one = (kokushi_pairs == 1)
      mask = 0
      rank = 0
      while rank < SUIT_RANK_COUNT
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
        terminal_rank = rank.zero? || (rank == TERMINAL_HIGH_RANK)

        copies = (m >> shift) & COUNT_MASK
        mask |= (1 << (MANZU_OFFSET + rank)) if kokushi_discard_ok?(copies, terminal_rank, pair_costs_one, slack)
        copies = (p >> shift) & COUNT_MASK
        mask |= (1 << (PINZU_OFFSET + rank)) if kokushi_discard_ok?(copies, terminal_rank, pair_costs_one, slack)
        copies = (s >> shift) & COUNT_MASK
        mask |= (1 << (SOUZU_OFFSET + rank)) if kokushi_discard_ok?(copies, terminal_rank, pair_costs_one, slack)
        rank += 1
      end

      rank = 0
      while rank < HONOR_RANK_COUNT
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
        copies = (z >> shift) & COUNT_MASK
        mask |= (1 << (HONOR_OFFSET + rank)) if kokushi_discard_ok?(copies, true, pair_costs_one, slack)
        rank += 1
      end
      mask
    end
    private_class_method :kokushi_discard_mask

    def kokushi_discard_ok?(copies, orphan_tile, pair_costs_one, slack)
      return false if copies.zero?
      return true if !orphan_tile || (copies >= 3) || (slack >= 1)
      return false if copies == 1

      !pair_costs_one
    end
    private_class_method :kokushi_discard_ok?

    # --- Summary & Scalar Helpers ---

    def summary_pairs(manzu_entry, pinzu_entry, souzu_entry, honor_entry)
      ((manzu_entry >> PAIRS_SHIFT) & SUMMARY_MASK) +
        ((pinzu_entry >> PAIRS_SHIFT) & SUMMARY_MASK) +
        ((souzu_entry >> PAIRS_SHIFT) & SUMMARY_MASK) +
        ((honor_entry >> PAIRS_SHIFT) & SUMMARY_MASK)
    end
    private_class_method :summary_pairs

    def summary_kinds(manzu_entry, pinzu_entry, souzu_entry, honor_entry)
      ((manzu_entry >> KINDS_SHIFT) & SUMMARY_MASK) +
        ((pinzu_entry >> KINDS_SHIFT) & SUMMARY_MASK) +
        ((souzu_entry >> KINDS_SHIFT) & SUMMARY_MASK) +
        ((honor_entry >> KINDS_SHIFT) & SUMMARY_MASK)
    end
    private_class_method :summary_kinds

    def chiitoitsu_shanten_from_counts(pairs, kinds)
      missing_kinds = (kinds < CHIITOITSU_TARGET_PAIRS) ? (CHIITOITSU_TARGET_PAIRS - kinds) : 0
      CHIITOITSU_BASE_SHANTEN - pairs + missing_kinds
    end
    private_class_method :chiitoitsu_shanten_from_counts

    # Packs kokushi (non_simple_kinds in bits 0..3, orphan_pairs in bits 4..7) into one Fixnum (0-alloc).
    def kokushi_counts(m, p, s, honor_entry)
      kinds = (honor_entry >> KINDS_SHIFT) & SUMMARY_MASK
      pairs = (honor_entry >> PAIRS_SHIFT) & SUMMARY_MASK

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

      kinds | (pairs << LANE_VALUE_BITS)
    end
    private_class_method :kokushi_counts

    def kokushi_shanten_from_counts(kinds, pairs)
      pair_bonus = (pairs > 0) ? 1 : 0
      KOKUSHI_BASE_SHANTEN - kinds - pair_bonus
    end
    private_class_method :kokushi_shanten_from_counts

    def head_missing_for_entry(entry)
      entry.zero? ? EMPTY_HEAD_MISSING : ((entry >> WITH_HEAD_MELDS_0_SHIFT) & LANE_MASK)
    end
    private_class_method :head_missing_for_entry

    def min_three(first, second, third)
      best = (first < second) ? first : second
      (third < best) ? third : best
    end
    private_class_method :min_three
  end
end
