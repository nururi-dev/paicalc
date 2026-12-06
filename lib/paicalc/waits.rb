# frozen_string_literal: true

module PaiCalc
  # Zero-allocation Waiting Tiles (待ち牌) & Effective Tiles (有効牌) explorer.
  # All tile sets are returned as 34-bit Fixnum bitmasks (bit t == 1 <=> tile t is in set).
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

    TILE_DELTA = Hand::TILE_DELTA
    COUNT_SHIFT_BASE = Hand::COUNT_SHIFT_BASE
    COUNT_BITS = Hand::COUNT_BITS_PER_RANK
    COUNT_MASK = Hand::COUNT_MASK
    MAX_COPIES = Hand::MAX_TILE_COPIES

    SUIT_RANK_COUNT = Hand::SUIT_RANK_COUNT
    HONOR_RANK_COUNT = Hand::HONOR_RANK_COUNT
    MANZU_OFFSET = Hand::MANZU_OFFSET
    PINZU_OFFSET = Hand::PINZU_OFFSET
    SOUZU_OFFSET = Hand::SOUZU_OFFSET
    HONOR_OFFSET = Hand::HONOR_OFFSET

    # SWAR bitmasks for 48-bit parallel popcount (covers all 34 tile bits)
    POPCOUNT_MASK_1 = 0x555555555555 # alternating 1-bit groups (0101...)
    POPCOUNT_MASK_2 = 0x333333333333 # alternating 2-bit groups (0011...)
    POPCOUNT_MASK_4 = 0x0F0F0F0F0F0F # alternating 4-bit groups (00001111...)
    POPCOUNT_RESULT_MASK = 0x7F      # max 34 <= 127

    private_constant :TENPAI, :AGARI, :MAX_MELDS, :TILE_DELTA, :COUNT_SHIFT_BASE, :COUNT_BITS, :COUNT_MASK,
                     :MAX_COPIES, :SUIT_RANK_COUNT, :HONOR_RANK_COUNT,
                     :MANZU_OFFSET, :PINZU_OFFSET, :SOUZU_OFFSET, :HONOR_OFFSET,
                     :POPCOUNT_MASK_1, :POPCOUNT_MASK_2, :POPCOUNT_MASK_4, :POPCOUNT_RESULT_MASK

    module_function

    # Returns a 34-bit Fixnum bitmask of winning tiles (tiles that bring shanten to -1)
    # for a 13-tile (or 3*(4-meld_count)+1) hand. Returns 0 if the hand is not tenpai
    # or if every winning tile is exhausted (4 copies) by own closed hand + own `melds`.
    def waits_mask(m, p, s, z, melds = 0)
      meld_count = resolve_meld_count(melds)
      return 0 unless Shanten.calculate(m, p, s, z, meld_count) == TENPAI

      packed_melds = resolve_packed_melds(melds)
      ukeire_for_target(m, p, s, z, meld_count, packed_melds, AGARI)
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
      current_shanten = Shanten.calculate(m, p, s, z, meld_count)
      return 0 if current_shanten < TENPAI

      packed_melds = resolve_packed_melds(melds)
      ukeire_for_target(m, p, s, z, meld_count, packed_melds, current_shanten - 1)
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

    # --- Private Bitwise Scanners ---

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

    def ukeire_for_target(m, p, s, z, meld_count, packed_melds, target_shanten)
      exhausted_mask = exhausted_tiles_mask(m, p, s, z, packed_melds)
      mask = 0
      rank = 0
      while rank < SUIT_RANK_COUNT
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
        delta = TILE_DELTA[rank]

        manzu_bit = 1 << (MANZU_OFFSET + rank)
        if (((m >> shift) & COUNT_MASK) < MAX_COPIES) &&
           ((exhausted_mask & manzu_bit) == 0) &&
           (Shanten.calculate(m + delta, p, s, z, meld_count) == target_shanten)
          mask |= manzu_bit
        end

        pinzu_bit = 1 << (PINZU_OFFSET + rank)
        if (((p >> shift) & COUNT_MASK) < MAX_COPIES) &&
           ((exhausted_mask & pinzu_bit) == 0) &&
           (Shanten.calculate(m, p + delta, s, z, meld_count) == target_shanten)
          mask |= pinzu_bit
        end

        souzu_bit = 1 << (SOUZU_OFFSET + rank)
        if (((s >> shift) & COUNT_MASK) < MAX_COPIES) &&
           ((exhausted_mask & souzu_bit) == 0) &&
           (Shanten.calculate(m, p, s + delta, z, meld_count) == target_shanten)
          mask |= souzu_bit
        end

        rank += 1
      end

      rank = 0
      while rank < HONOR_RANK_COUNT
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
        honor_bit = 1 << (HONOR_OFFSET + rank)
        if (((z >> shift) & COUNT_MASK) < MAX_COPIES) &&
           ((exhausted_mask & honor_bit) == 0) &&
           (Shanten.calculate(m, p, s, z + TILE_DELTA[rank], meld_count) == target_shanten)
          mask |= honor_bit
        end
        rank += 1
      end

      mask
    end
    private_class_method :ukeire_for_target

    def tenpai_discards_for_melds(m, p, s, z, meld_count, packed_melds)
      mask = 0
      rank = 0
      while rank < SUIT_RANK_COUNT
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
        delta = TILE_DELTA[rank]

        if (((m >> shift) & COUNT_MASK) != 0) &&
           tenpai_after_discard?(m - delta, p, s, z, meld_count, packed_melds)
          mask |= (1 << (MANZU_OFFSET + rank))
        end
        if (((p >> shift) & COUNT_MASK) != 0) &&
           tenpai_after_discard?(m, p - delta, s, z, meld_count, packed_melds)
          mask |= (1 << (PINZU_OFFSET + rank))
        end
        if (((s >> shift) & COUNT_MASK) != 0) &&
           tenpai_after_discard?(m, p, s - delta, z, meld_count, packed_melds)
          mask |= (1 << (SOUZU_OFFSET + rank))
        end

        rank += 1
      end

      rank = 0
      while rank < HONOR_RANK_COUNT
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
        if (((z >> shift) & COUNT_MASK) != 0) &&
           tenpai_after_discard?(m, p, s, z - TILE_DELTA[rank], meld_count, packed_melds)
          mask |= (1 << (HONOR_OFFSET + rank))
        end
        rank += 1
      end

      mask
    end
    private_class_method :tenpai_discards_for_melds

    def tenpai_after_discard?(m, p, s, z, meld_count, packed_melds)
      return false unless Shanten.calculate(m, p, s, z, meld_count) == TENPAI

      !ukeire_for_target(m, p, s, z, meld_count, packed_melds, AGARI).zero?
    end
    private_class_method :tenpai_after_discard?

    def discards_for_target(m, p, s, z, meld_count, target_shanten)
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
    private_class_method :discards_for_target
  end
end
