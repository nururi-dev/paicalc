# frozen_string_literal: true

module PaiCalc
  # Zero-allocation Waiting Tiles (待ち牌) & Effective Tiles (有効牌) explorer.
  # All tile sets are returned as 34-bit Fixnum bitmasks (bit t == 1 <=> tile t is in set).
  #
  # Merges the three unchanged suits once per suit, so each candidate tile costs one pattern lookup
  # and one merge lookup. Chiitoitsu and Kokushi are updated incrementally from the tile summary.
  # Every query stays 100% Pure Ruby and strictly 0 heap allocations.
  #
  # Every query except `acceptances` takes the player's fixed melds as one of:
  #   - `fixed_melds:`, the 56-bit packed Fixnum built with `Hand.add_meld` (recommended), or
  #   - `fixed_meld_count:`, their number (0..4), when the tiles in them are unknown.
  # Passing both raises ArgumentError. `acceptances` needs the tiles, so it takes only `fixed_melds:`.
  #
  # When `fixed_melds:` is supplied, any tile whose copies across the player's own standing tiles
  # plus own melds/closed quads reach 4 is excluded from waits and effective tiles; if no other wait remains,
  # the hand is treated as noten (`waits_mask == 0`, `tenpai? == false`).
  # Empty-wall tenpai (karaten / 空テン) caused only by opponents' rivers/melds or dora
  # indicators remains tenpai.
  #
  # A hand without 2m-8m never waits on them, because a sequence would need two of them,
  # so only `effective_tiles_mask` and `best_discards_mask` take `players:`.
  # In sanma both raise ArgumentError for a hand or meld with 2m-8m, and for a chii.
  module Waits
    TENPAI = 0
    AGARI = Shanten::AGARI
    MAX_MELDS = Hand::MAX_MELDS
    TILES_PER_MELD = Hand::TILES_PER_MELD
    HEAD_TILES = Hand::HEAD_TILES
    CHIITOITSU_TARGET_PAIRS = Shanten::CHIITOITSU_TARGET_PAIRS
    INACTIVE_SHANTEN = 99
    SCAN_MODE_WAITS = :waits
    SCAN_MODE_EFFECTIVE_TILES = :effective_tiles
    SCAN_MODE_DISCARD = :discard

    INDEX_MASK = Hand::INDEX_MASK
    TILE_DELTA = Hand::TILE_DELTA
    COUNT_SHIFT_BASE = Hand::COUNT_SHIFT_BASE
    COUNT_BITS = Hand::COUNT_BITS_PER_RANK
    COUNT_MASK = Hand::COUNT_MASK
    SUIT_COUNTS_MASK = Hand::SUIT_COUNTS_MASK
    ZIHAI_COUNTS_MASK = Hand::ZIHAI_COUNTS_MASK
    MAX_COPIES = Hand::MAX_TILE_COPIES
    LOW_TERMINAL_SHIFT = Hand::LOW_TERMINAL_SHIFT
    HIGH_TERMINAL_SHIFT = Hand::HIGH_TERMINAL_SHIFT
    M1_BIT = 1 << Tile::M1
    M9_BIT = 1 << Tile::M9

    SUIT_RANK_COUNT = Tile::SUIT_RANK_COUNT
    ZIHAI_RANK_COUNT = Tile::ZIHAI_RANK_COUNT
    MANZU_OFFSET = Tile::MANZU_OFFSET
    PINZU_OFFSET = Tile::PINZU_OFFSET
    SOUZU_OFFSET = Tile::SOUZU_OFFSET
    ZIHAI_OFFSET = Tile::ZIHAI_OFFSET
    TERMINAL_HIGH_RANK = Tile::TERMINAL_HIGH_RANK

    # SWAR bitmasks for 48-bit parallel popcount
    POPCOUNT_MASK_1 = 0x555555555555 # alternating 1-bit groups (0101...)
    POPCOUNT_MASK_2 = 0x333333333333 # alternating 2-bit groups (0011...)
    POPCOUNT_MASK_4 = 0x0F0F0F0F0F0F # alternating 4-bit groups (00001111...)
    POPCOUNT_RESULT_MASK = 0x7F      # max 48 <= 127

    private_constant :TENPAI, :AGARI, :MAX_MELDS, :TILES_PER_MELD, :HEAD_TILES,
                     :CHIITOITSU_TARGET_PAIRS, :INACTIVE_SHANTEN,
                     :SCAN_MODE_WAITS, :SCAN_MODE_EFFECTIVE_TILES, :SCAN_MODE_DISCARD,
                     :INDEX_MASK, :TILE_DELTA, :COUNT_SHIFT_BASE, :COUNT_BITS, :COUNT_MASK,
                     :SUIT_COUNTS_MASK, :ZIHAI_COUNTS_MASK, :MAX_COPIES,
                     :LOW_TERMINAL_SHIFT, :HIGH_TERMINAL_SHIFT, :M1_BIT, :M9_BIT,
                     :SUIT_RANK_COUNT, :ZIHAI_RANK_COUNT,
                     :MANZU_OFFSET, :PINZU_OFFSET, :SOUZU_OFFSET, :ZIHAI_OFFSET,
                     :TERMINAL_HIGH_RANK,
                     :POPCOUNT_MASK_1, :POPCOUNT_MASK_2, :POPCOUNT_MASK_4, :POPCOUNT_RESULT_MASK

    module_function

    # Returns a 34-bit Fixnum bitmask of winning tiles (tiles that bring shanten to -1)
    # for a 13-tile (or 3*(4-meld_count)+1) hand. Returns 0 if the hand is not tenpai
    # or if every winning tile is exhausted (4 copies) by own standing tiles + own `fixed_melds`.
    def waits_mask(manzu:, pinzu:, souzu:, zihai:, fixed_melds: 0, fixed_meld_count: 0)
      meld_count = resolve_meld_count(fixed_melds:, fixed_meld_count:)
      scan_tiles(
        manzu:, pinzu:, souzu:, zihai:, meld_count:, fixed_melds:, scan_mode: SCAN_MODE_WAITS, target_shanten: TENPAI,
        players: :four
      )
    end

    # Returns true iff the hand is genuinely tenpai (at least one waiting tile remains
    # unexhausted by own standing tiles + own `fixed_melds`). Karaten (empty wall due to opponents'
    # discards/melds or dora indicators) remains true.
    def tenpai?(manzu:, pinzu:, souzu:, zihai:, fixed_melds: 0, fixed_meld_count: 0)
      !waits_mask(manzu:, pinzu:, souzu:, zihai:, fixed_melds:, fixed_meld_count:).zero?
    end

    # Returns a 34-bit Fixnum bitmask of all tiles that strictly decrease shanten
    # (effective tiles / 有効牌), excluding tiles exhausted by own hand + own `fixed_melds`.
    def effective_tiles_mask(
      manzu:, pinzu:, souzu:, zihai:, fixed_melds: 0, fixed_meld_count: 0, players: PaiCalc.players
    )
      Sanma.validate_melds!(fixed_melds) if players == :three
      meld_count = resolve_meld_count(fixed_melds:, fixed_meld_count:)
      scan_tiles(
        manzu:, pinzu:, souzu:, zihai:, meld_count:, fixed_melds:, scan_mode: SCAN_MODE_EFFECTIVE_TILES,
        target_shanten: TENPAI, players:
      )
    end

    # For a 14-tile (or 3*(4-meld_count)+2) hand after drawing, returns a 34-bit Fixnum
    # bitmask of tiles in hand whose discard leaves the hand genuinely tenpai (waits_mask != 0).
    def tenpai_discards_mask(manzu:, pinzu:, souzu:, zihai:, fixed_melds: 0, fixed_meld_count: 0)
      meld_count = resolve_meld_count(fixed_melds:, fixed_meld_count:)
      if fixed_melds.zero?
        return scan_tiles(
          manzu:, pinzu:, souzu:, zihai:, meld_count:, fixed_melds: 0, scan_mode: SCAN_MODE_DISCARD,
          target_shanten: TENPAI, players: :four
        )
      end

      tenpai_discards_for_melds(manzu:, pinzu:, souzu:, zihai:, meld_count:, fixed_melds:)
    end

    # For a 14-tile (or 3*(4-meld_count)+2) hand, returns a 34-bit Fixnum bitmask of
    # tiles in hand whose discard achieves the minimum possible shanten.
    def best_discards_mask(
      manzu:, pinzu:, souzu:, zihai:, fixed_melds: 0, fixed_meld_count: 0, players: PaiCalc.players
    )
      Sanma.validate_melds!(fixed_melds) if players == :three
      meld_count = resolve_meld_count(fixed_melds:, fixed_meld_count:)
      current_shanten = Shanten.calculate(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count: meld_count, players:)
      target_shanten =
        if current_shanten < TENPAI
          TENPAI
        else
          current_shanten
        end

      if (target_shanten == TENPAI) && !fixed_melds.zero?
        real_tenpai_discards = tenpai_discards_for_melds(manzu:, pinzu:, souzu:, zihai:, meld_count:, fixed_melds:)
        return real_tenpai_discards unless real_tenpai_discards.zero?
      end

      scan_tiles(
        manzu:, pinzu:, souzu:, zihai:, meld_count:, fixed_melds: 0, scan_mode: SCAN_MODE_DISCARD, target_shanten:,
        players:
      )
    end

    # Counts how many tile copies remain (out of 4 each) across all tile kinds in mask,
    # subtracting tiles already in own standing tiles (manzu, pinzu, souzu, zihai),
    # optional visible board tiles, and optional packed own `fixed_melds`.
    def acceptances(
      mask:, manzu:, pinzu:, souzu:, zihai:,
      visible_manzu: 0, visible_pinzu: 0, visible_souzu: 0, visible_zihai: 0, fixed_melds: 0
    )
      total = 0
      rank = 0
      while rank < SUIT_RANK_COUNT
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
        manzu_tile = MANZU_OFFSET + rank
        pinzu_tile = PINZU_OFFSET + rank
        souzu_tile = SOUZU_OFFSET + rank

        if tile_in_mask?(mask, manzu_tile)
          total += remaining_copies(
            hand_suit: manzu, visible_suit: visible_manzu, shift:, fixed_melds:, tile_id: manzu_tile
          )
        end
        if tile_in_mask?(mask, pinzu_tile)
          total += remaining_copies(
            hand_suit: pinzu, visible_suit: visible_pinzu, shift:, fixed_melds:, tile_id: pinzu_tile
          )
        end
        if tile_in_mask?(mask, souzu_tile)
          total += remaining_copies(
            hand_suit: souzu, visible_suit: visible_souzu, shift:, fixed_melds:, tile_id: souzu_tile
          )
        end
        rank += 1
      end

      rank = 0
      while rank < ZIHAI_RANK_COUNT
        zihai_tile = ZIHAI_OFFSET + rank
        if tile_in_mask?(mask, zihai_tile)
          shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
          total += remaining_copies(
            hand_suit: zihai, visible_suit: visible_zihai, shift:, fixed_melds:, tile_id: zihai_tile
          )
        end
        rank += 1
      end

      total
    end

    # Fast SWAR popcount for a Fixnum bitmask of up to 48 bits (0-alloc).
    # Covers the 34-bit tile masks and the 45-bit yaku mask of `Scoring`.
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

    # --- Private Bitwise & Partial-Merge Scanners ---

    def resolve_meld_count(fixed_melds:, fixed_meld_count:)
      return fixed_meld_count if fixed_melds.zero?
      fail ArgumentError, "pass either fixed_melds: or fixed_meld_count:, not both" unless fixed_meld_count.zero?

      Hand.meld_count(fixed_melds)
    end
    private_class_method :resolve_meld_count

    def tile_in_mask?(mask, tile_id) = (mask & (1 << tile_id)) != 0
    private_class_method :tile_in_mask?

    def remaining_copies(hand_suit:, visible_suit:, shift:, fixed_melds:, tile_id:)
      used = ((hand_suit >> shift) & COUNT_MASK) + ((visible_suit >> shift) & COUNT_MASK)
      used += Hand.meld_tile_count(fixed_melds, tile_id) unless fixed_melds.zero?
      remaining = MAX_COPIES - used
      (remaining > 0) ? remaining : 0
    end
    private_class_method :remaining_copies

    # Returns a 34-bit Fixnum bitmask of tiles whose total count across standing tiles + own
    # packed melds has reached MAX_COPIES (4).
    def exhausted_tiles_mask(manzu:, pinzu:, souzu:, zihai:, fixed_melds:)
      return 0 if fixed_melds.zero?

      exhausted = 0
      total_melds = Hand.meld_count(fixed_melds)
      index = 0
      while index < total_melds
        slot = Hand.meld_slot(fixed_melds, index)
        base = Hand.meld_base_tile(slot)
        meld_type = Hand.meld_type(slot)

        if meld_type >= Hand::MELD_OPEN_QUAD
          exhausted |= (1 << base)
        elsif meld_type == Hand::MELD_PON
          exhausted |= (1 << base) if tile_exhausted_by_self?(
            manzu:, pinzu:, souzu:, zihai:, fixed_melds:, tile_id: base
          )
        elsif meld_type == Hand::MELD_CHII
          exhausted |= (1 << base) if tile_exhausted_by_self?(
            manzu:, pinzu:, souzu:, zihai:, fixed_melds:, tile_id: base
          )
          exhausted |= (1 << (base + 1)) if tile_exhausted_by_self?(
            manzu:, pinzu:, souzu:, zihai:, fixed_melds:, tile_id: base + 1
          )
          exhausted |= (1 << (base + 2)) if tile_exhausted_by_self?(
            manzu:, pinzu:, souzu:, zihai:, fixed_melds:, tile_id: base + 2
          )
        end

        index += 1
      end
      exhausted
    end
    private_class_method :exhausted_tiles_mask

    def tile_exhausted_by_self?(manzu:, pinzu:, souzu:, zihai:, fixed_melds:, tile_id:)
      standing_copies = Hand.tile_count_by_id(manzu:, pinzu:, souzu:, zihai:, tile_id:)
      meld_copies = Hand.meld_tile_count(fixed_melds, tile_id)
      (standing_copies + meld_copies) >= MAX_COPIES
    end
    private_class_method :tile_exhausted_by_self?

    # Shared engine for waits_mask (SCAN_MODE_WAITS), effective_tiles_mask (SCAN_MODE_EFFECTIVE_TILES), and
    # discard queries (SCAN_MODE_DISCARD). Looks up the pattern classes, the partial merges, and the base
    # shanten once, then scans the candidate tiles with one merge lookup each plus O(1) incremental chiitoitsu/kokushi.
    def scan_tiles(manzu:, pinzu:, souzu:, zihai:, meld_count:, fixed_melds:, scan_mode:, target_shanten:, players:)
      patterns = LUT.patterns
      tables = LUT.tables
      required_melds = MAX_MELDS - meld_count

      manzu_position = (players == :four) ? ((manzu & INDEX_MASK) << 1) : Shanten.sanma_manzu_position(manzu, players:)
      pinzu_position = (pinzu & INDEX_MASK) << 1
      souzu_position = (souzu & INDEX_MASK) << 1
      zihai_position = LUT::ZIHAI_PATTERNS_OFFSET + ((zihai & INDEX_MASK) << 1)
      manzu_class = patterns.getbyte(manzu_position)
      pinzu_class = patterns.getbyte(pinzu_position)
      souzu_class = patterns.getbyte(souzu_position)
      zihai_class = patterns.getbyte(zihai_position)

      pinzu_zihai_row = tables[LUT::FIRST_ROW + (pinzu_class << LUT::CLASS_BITS) + zihai_class] >> LUT::ROW_SHIFT
      without_manzu_row = tables[pinzu_zihai_row + souzu_class] >> LUT::ROW_SHIFT
      merged = tables[without_manzu_row + manzu_class]
      base_regular = ((merged >> (required_melds * LUT::LANE_BITS)) & LUT::LANE_MASK) - 1

      current_shanten = base_regular
      base_chiitoitsu = INACTIVE_SHANTEN
      base_kokushi = INACTIVE_SHANTEN
      base_kinds = 0
      kokushi_pairs = 0

      if meld_count.zero?
        summary = Shanten.summary_at(
          patterns:, tables:, manzu_position:, pinzu_position:, souzu_position:, zihai_position:
        )
        base_kinds = summary & LUT::KINDS_MASK
        base_chiitoitsu = Shanten.chiitoitsu_from_summary(summary)
        current_shanten = base_chiitoitsu if base_chiitoitsu < current_shanten

        kokushi_pairs = summary >> LUT::ORPHAN_PAIRS_SHIFT
        base_kokushi = Shanten.kokushi_from_summary(summary)
        current_shanten = base_kokushi if base_kokushi < current_shanten
      end

      if scan_mode == SCAN_MODE_DISCARD
        return 0 if current_shanten > target_shanten

        # Guard against oversized (>14-tile) inputs where a single discard could stay below target_shanten.
        if current_shanten < target_shanten
          standing_tile_count = Hand.total_tiles(manzu:, pinzu:, souzu:, zihai:)
          standard_drawn_tiles = (required_melds * TILES_PER_MELD) + HEAD_TILES
          if standing_tile_count > standard_drawn_tiles
            return discards_exact_fallback(manzu:, pinzu:, souzu:, zihai:, meld_count:, target_shanten:, players:)
          end
        end

        target_missing = target_shanten + 1
        mask = 0
        if base_regular <= target_shanten
          mask |= regular_tiles_mask(
            manzu:, pinzu:, souzu:, zihai:, manzu_class:, pinzu_class:, souzu_class:, zihai_class:, pinzu_zihai_row:,
            without_manzu_row:, required_melds:, target_missing:, exhausted_mask: 0, scan_mode: SCAN_MODE_DISCARD,
            players:
          )
        end

        if base_chiitoitsu <= target_shanten
          mask |= chiitoitsu_discard_mask(
            manzu:, pinzu:, souzu:, zihai:, base_kinds:, slack: target_shanten - base_chiitoitsu
          )
        end
        if base_kokushi <= target_shanten
          mask |= kokushi_discard_mask(
            manzu:, pinzu:, souzu:, zihai:, kokushi_pairs:, slack: target_shanten - base_kokushi
          )
        end
        return mask
      end

      return 0 if current_shanten == AGARI
      return 0 if (scan_mode == SCAN_MODE_WAITS) && (current_shanten != TENPAI)

      target_shanten = current_shanten - 1
      target_missing = target_shanten + 1
      exhausted_mask = exhausted_tiles_mask(manzu:, pinzu:, souzu:, zihai:, fixed_melds:)
      mask = 0

      if base_regular == current_shanten
        mask |= regular_tiles_mask(
          manzu:, pinzu:, souzu:, zihai:, manzu_class:, pinzu_class:, souzu_class:, zihai_class:, pinzu_zihai_row:,
          without_manzu_row:, required_melds:, target_missing:, exhausted_mask:, scan_mode:, players:
        )
      end

      mask |= chiitoitsu_add_mask(manzu:, pinzu:, souzu:, zihai:, base_kinds:) if base_chiitoitsu == current_shanten
      mask |= kokushi_add_mask(manzu:, pinzu:, souzu:, zihai:, kokushi_pairs:) if base_kokushi == current_shanten
      mask &= ~exhausted_mask unless exhausted_mask.zero?
      mask &= Tile::SANMA_MASK unless players == :four
      mask
    end
    private_class_method :scan_tiles

    def regular_tiles_mask(
      manzu:, pinzu:, souzu:, zihai:, manzu_class:, pinzu_class:, souzu_class:, zihai_class:, pinzu_zihai_row:,
      without_manzu_row:, required_melds:, target_missing:, exhausted_mask:, scan_mode:, players:
    )
      tables = LUT.tables
      lane_shift = required_melds * LUT::LANE_BITS
      lane_mask = LUT::LANE_MASK << lane_shift
      most_missing = target_missing << lane_shift
      discard_mode = (scan_mode == SCAN_MODE_DISCARD)
      skip_empty_suit = discard_mode || target_missing.zero?
      mask = 0

      unless skip_empty_suit && manzu.zero?
        mask |=
          if players == :four
            scan_suit(
              suit_value: manzu, suit_offset: MANZU_OFFSET, without_suit_row: without_manzu_row, lane_mask:,
              most_missing:, exhausted_mask:, discard_mode:
            )
          else
            scan_sanma_manzu(manzu:, without_manzu_row:, lane_mask:, most_missing:, exhausted_mask:, discard_mode:)
          end
      end

      scan_pinzu = !(skip_empty_suit && pinzu.zero?)
      scan_zihai = !(skip_empty_suit && zihai.zero?)
      if scan_pinzu || scan_zihai
        manzu_souzu_row = tables[LUT::FIRST_ROW + (manzu_class << LUT::CLASS_BITS) + souzu_class] >> LUT::ROW_SHIFT
        if scan_pinzu
          without_pinzu_row = tables[manzu_souzu_row + zihai_class] >> LUT::ROW_SHIFT
          mask |= scan_suit(
            suit_value: pinzu, suit_offset: PINZU_OFFSET, without_suit_row: without_pinzu_row, lane_mask:,
            most_missing:, exhausted_mask:, discard_mode:
          )
        end
        if scan_zihai
          without_zihai_row = tables[manzu_souzu_row + pinzu_class] >> LUT::ROW_SHIFT
          mask |= scan_suit(
            suit_value: zihai, suit_offset: ZIHAI_OFFSET, without_suit_row: without_zihai_row, lane_mask:,
            most_missing:, exhausted_mask:, discard_mode:
          )
        end
      end

      unless skip_empty_suit && souzu.zero?
        without_souzu_row = tables[pinzu_zihai_row + manzu_class] >> LUT::ROW_SHIFT
        mask |= scan_suit(
          suit_value: souzu, suit_offset: SOUZU_OFFSET, without_suit_row: without_souzu_row, lane_mask:, most_missing:,
          exhausted_mask:, discard_mode:
        )
      end

      mask
    end
    private_class_method :regular_tiles_mask

    # Tiles of one suit that reach the target when drawn into (or discarded from) the suit.
    #
    # without_suit_row: LUT row of the other three suits merged.
    # lane_mask, most_missing: the lane for the required melds, and the target in the same bit position.
    #
    # Both scans shift by a constant on every step, because ZJIT calls a C function for a variable shift.
    def scan_suit(
      suit_value:, suit_offset:, without_suit_row:, lane_mask:, most_missing:, exhausted_mask:, discard_mode:
    )
      if discard_mode
        scan_suit_discards(suit_value:, suit_offset:, without_suit_row:, lane_mask:, most_missing:)
      else
        scan_suit_draws(suit_value:, suit_offset:, without_suit_row:, lane_mask:, most_missing:, exhausted_mask:)
      end
    end
    private_class_method :scan_suit

    def scan_suit_draws(suit_value:, suit_offset:, without_suit_row:, lane_mask:, most_missing:, exhausted_mask:)
      patterns = LUT.patterns
      tables = LUT.tables
      zihai_suit = (suit_offset == ZIHAI_OFFSET)
      patterns_offset = zihai_suit ? LUT::ZIHAI_PATTERNS_OFFSET : 0
      counts_mask = zihai_suit ? ZIHAI_COUNTS_MASK : SUIT_COUNTS_MASK
      counts = (suit_value >> COUNT_SHIFT_BASE) & counts_mask
      winning_draw = most_missing.zero?
      candidates = winning_draw ? connected_ranks(counts, zihai_suit:) : counts_mask

      mask = 0
      rank = 0
      tile_bit = 1 << suit_offset
      while candidates != 0
        if ((candidates & COUNT_MASK) != 0) &&
           ((counts & COUNT_MASK) < MAX_COPIES) && ((exhausted_mask & tile_bit) == 0)
          drawn_class = patterns.getbyte(patterns_offset + (((suit_value + TILE_DELTA[rank]) & INDEX_MASK) << 1))
          mask |= tile_bit if (tables[without_suit_row + drawn_class] & lane_mask) <= most_missing
        end
        candidates >>= COUNT_BITS
        counts >>= COUNT_BITS
        tile_bit <<= 1
        rank += 1
      end
      mask
    end
    private_class_method :scan_suit_draws

    def scan_suit_discards(suit_value:, suit_offset:, without_suit_row:, lane_mask:, most_missing:)
      patterns = LUT.patterns
      tables = LUT.tables
      zihai_suit = (suit_offset == ZIHAI_OFFSET)
      patterns_offset = zihai_suit ? LUT::ZIHAI_PATTERNS_OFFSET : 0
      counts = (suit_value >> COUNT_SHIFT_BASE) & SUIT_COUNTS_MASK

      mask = 0
      rank = 0
      tile_bit = 1 << suit_offset
      while counts != 0
        if (counts & COUNT_MASK) != 0
          kept_class = patterns.getbyte(patterns_offset + (((suit_value - TILE_DELTA[rank]) & INDEX_MASK) << 1))
          mask |= tile_bit if (tables[without_suit_row + kept_class] & lane_mask) <= most_missing
        end
        counts >>= COUNT_BITS
        tile_bit <<= 1
        rank += 1
      end
      mask
    end
    private_class_method :scan_suit_discards

    # Same as scan_suit for the manzu of sanma, which are only 1m and 9m.
    def scan_sanma_manzu(manzu:, without_manzu_row:, lane_mask:, most_missing:, exhausted_mask:, discard_mode:)
      patterns = LUT.patterns
      tables = LUT.tables
      manzu_position = Shanten.sanma_manzu_position(manzu, players: :three)
      m1_copies = (manzu >> LOW_TERMINAL_SHIFT) & COUNT_MASK
      m9_copies = (manzu >> HIGH_TERMINAL_SHIFT) & COUNT_MASK
      if discard_mode
        scan_m1 = m1_copies > 0
        scan_m9 = m9_copies > 0
        direction = -1
      else
        scan_m1 = (m1_copies < MAX_COPIES) && ((exhausted_mask & M1_BIT) == 0)
        scan_m9 = (m9_copies < MAX_COPIES) && ((exhausted_mask & M9_BIT) == 0)
        direction = 1
      end

      mask = 0
      if scan_m1
        changed_class = patterns.getbyte(manzu_position + (direction * Shanten::SANMA_M1_STEP))
        mask |= M1_BIT if (tables[without_manzu_row + changed_class] & lane_mask) <= most_missing
      end
      if scan_m9
        changed_class = patterns.getbyte(manzu_position + (direction * Shanten::SANMA_M9_STEP))
        mask |= M9_BIT if (tables[without_manzu_row + changed_class] & lane_mask) <= most_missing
      end
      mask
    end
    private_class_method :scan_sanma_manzu

    # Ranks where a drawn tile can join the suit's own tiles in a meld or head, as nonzero 3-bit fields.
    # Every group holding the drawn tile also has a tile of the same rank or, in a number suit, a rank next to it.
    def connected_ranks(counts, zihai_suit:)
      return counts if zihai_suit

      (counts | (counts << COUNT_BITS) | (counts >> COUNT_BITS)) & SUIT_COUNTS_MASK
    end
    private_class_method :connected_ranks

    # Any tile with count == 1 adds a pair; when kinds < 7, any tile with count == 0 reduces missing kinds.
    def chiitoitsu_add_mask(manzu:, pinzu:, souzu:, zihai:, base_kinds:)
      accept_missing_kind = (base_kinds < CHIITOITSU_TARGET_PAIRS)
      mask = 0
      rank = 0
      while rank < SUIT_RANK_COUNT
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
        copies = (manzu >> shift) & COUNT_MASK
        mask |= (1 << (MANZU_OFFSET + rank)) if (copies == 1) || (accept_missing_kind && copies.zero?)
        copies = (pinzu >> shift) & COUNT_MASK
        mask |= (1 << (PINZU_OFFSET + rank)) if (copies == 1) || (accept_missing_kind && copies.zero?)
        copies = (souzu >> shift) & COUNT_MASK
        mask |= (1 << (SOUZU_OFFSET + rank)) if (copies == 1) || (accept_missing_kind && copies.zero?)
        rank += 1
      end

      rank = 0
      while rank < ZIHAI_RANK_COUNT
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
        copies = (zihai >> shift) & COUNT_MASK
        mask |= (1 << (ZIHAI_OFFSET + rank)) if (copies == 1) || (accept_missing_kind && copies.zero?)
        rank += 1
      end
      mask
    end
    private_class_method :chiitoitsu_add_mask

    # Only the 13 orphan tiles can reduce kokushi shanten: count == 0 always helps; count == 1 helps iff no pair yet.
    def kokushi_add_mask(manzu:, pinzu:, souzu:, zihai:, kokushi_pairs:)
      needs_pair = kokushi_pairs.zero?
      mask = 0

      copies = (manzu >> LOW_TERMINAL_SHIFT) & COUNT_MASK
      mask |= (1 << MANZU_OFFSET) if copies.zero? || (needs_pair && (copies == 1))
      copies = (manzu >> HIGH_TERMINAL_SHIFT) & COUNT_MASK
      mask |= (1 << (MANZU_OFFSET + TERMINAL_HIGH_RANK)) if copies.zero? || (needs_pair && (copies == 1))

      copies = (pinzu >> LOW_TERMINAL_SHIFT) & COUNT_MASK
      mask |= (1 << PINZU_OFFSET) if copies.zero? || (needs_pair && (copies == 1))
      copies = (pinzu >> HIGH_TERMINAL_SHIFT) & COUNT_MASK
      mask |= (1 << (PINZU_OFFSET + TERMINAL_HIGH_RANK)) if copies.zero? || (needs_pair && (copies == 1))

      copies = (souzu >> LOW_TERMINAL_SHIFT) & COUNT_MASK
      mask |= (1 << SOUZU_OFFSET) if copies.zero? || (needs_pair && (copies == 1))
      copies = (souzu >> HIGH_TERMINAL_SHIFT) & COUNT_MASK
      mask |= (1 << (SOUZU_OFFSET + TERMINAL_HIGH_RANK)) if copies.zero? || (needs_pair && (copies == 1))

      rank = 0
      while rank < ZIHAI_RANK_COUNT
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
        copies = (zihai >> shift) & COUNT_MASK
        mask |= (1 << (ZIHAI_OFFSET + rank)) if copies.zero? || (needs_pair && (copies == 1))
        rank += 1
      end
      mask
    end
    private_class_method :kokushi_add_mask

    def tenpai_discards_for_melds(manzu:, pinzu:, souzu:, zihai:, meld_count:, fixed_melds:)
      candidate_discards = scan_tiles(
        manzu:, pinzu:, souzu:, zihai:, meld_count:, fixed_melds: 0, scan_mode: SCAN_MODE_DISCARD,
        target_shanten: TENPAI, players: :four
      )
      return 0 if candidate_discards.zero?

      mask = 0
      rank = 0
      while rank < SUIT_RANK_COUNT
        delta = TILE_DELTA[rank]

        manzu_bit = 1 << (MANZU_OFFSET + rank)
        if ((candidate_discards & manzu_bit) != 0) &&
           !scan_tiles(
             manzu: manzu - delta, pinzu:, souzu:, zihai:, meld_count:, fixed_melds:, scan_mode: SCAN_MODE_WAITS,
             target_shanten: TENPAI, players: :four
           ).zero?
          mask |= manzu_bit
        end

        pinzu_bit = 1 << (PINZU_OFFSET + rank)
        if ((candidate_discards & pinzu_bit) != 0) &&
           !scan_tiles(
             manzu:, pinzu: pinzu - delta, souzu:, zihai:, meld_count:, fixed_melds:, scan_mode: SCAN_MODE_WAITS,
             target_shanten: TENPAI, players: :four
           ).zero?
          mask |= pinzu_bit
        end

        souzu_bit = 1 << (SOUZU_OFFSET + rank)
        if ((candidate_discards & souzu_bit) != 0) &&
           !scan_tiles(
             manzu:, pinzu:, souzu: souzu - delta, zihai:, meld_count:, fixed_melds:, scan_mode: SCAN_MODE_WAITS,
             target_shanten: TENPAI, players: :four
           ).zero?
          mask |= souzu_bit
        end

        rank += 1
      end

      rank = 0
      while rank < ZIHAI_RANK_COUNT
        delta = TILE_DELTA[rank]
        zihai_bit = 1 << (ZIHAI_OFFSET + rank)
        if ((candidate_discards & zihai_bit) != 0) &&
           !scan_tiles(
             manzu:, pinzu:, souzu:, zihai: zihai - delta, meld_count:, fixed_melds:, scan_mode: SCAN_MODE_WAITS,
             target_shanten: TENPAI, players: :four
           ).zero?
          mask |= zihai_bit
        end
        rank += 1
      end

      mask
    end
    private_class_method :tenpai_discards_for_melds

    def discards_exact_fallback(manzu:, pinzu:, souzu:, zihai:, meld_count:, target_shanten:, players:)
      mask = 0
      rank = 0
      while rank < SUIT_RANK_COUNT
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
        delta = TILE_DELTA[rank]

        if (((manzu >> shift) & COUNT_MASK) != 0) &&
           (Shanten.calculate(manzu: manzu - delta, pinzu:, souzu:, zihai:,
                              fixed_meld_count: meld_count, players:) == target_shanten)
          mask |= (1 << (MANZU_OFFSET + rank))
        end
        if (((pinzu >> shift) & COUNT_MASK) != 0) &&
           (Shanten.calculate(manzu:, pinzu: pinzu - delta, souzu:, zihai:,
                              fixed_meld_count: meld_count, players:) == target_shanten)
          mask |= (1 << (PINZU_OFFSET + rank))
        end
        if (((souzu >> shift) & COUNT_MASK) != 0) &&
           (Shanten.calculate(manzu:, pinzu:, souzu: souzu - delta, zihai:,
                              fixed_meld_count: meld_count, players:) == target_shanten)
          mask |= (1 << (SOUZU_OFFSET + rank))
        end
        rank += 1
      end

      rank = 0
      while rank < ZIHAI_RANK_COUNT
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
        if (((zihai >> shift) & COUNT_MASK) != 0) &&
           (Shanten.calculate(manzu:, pinzu:, souzu:, zihai: zihai - TILE_DELTA[rank],
                              fixed_meld_count: meld_count, players:) == target_shanten)
          mask |= (1 << (ZIHAI_OFFSET + rank))
        end
        rank += 1
      end

      mask
    end
    private_class_method :discards_exact_fallback

    def chiitoitsu_discard_mask(manzu:, pinzu:, souzu:, zihai:, base_kinds:, slack:)
      single_costs_one = (base_kinds <= CHIITOITSU_TARGET_PAIRS)
      mask = 0
      rank = 0
      while rank < SUIT_RANK_COUNT
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
        copies = (manzu >> shift) & COUNT_MASK
        mask |= (1 << (MANZU_OFFSET + rank)) if acceptable_chiitoitsu_discard?(copies:, single_costs_one:, slack:)
        copies = (pinzu >> shift) & COUNT_MASK
        mask |= (1 << (PINZU_OFFSET + rank)) if acceptable_chiitoitsu_discard?(copies:, single_costs_one:, slack:)
        copies = (souzu >> shift) & COUNT_MASK
        mask |= (1 << (SOUZU_OFFSET + rank)) if acceptable_chiitoitsu_discard?(copies:, single_costs_one:, slack:)
        rank += 1
      end

      rank = 0
      while rank < ZIHAI_RANK_COUNT
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
        copies = (zihai >> shift) & COUNT_MASK
        mask |= (1 << (ZIHAI_OFFSET + rank)) if acceptable_chiitoitsu_discard?(copies:, single_costs_one:, slack:)
        rank += 1
      end
      mask
    end
    private_class_method :chiitoitsu_discard_mask

    def acceptable_chiitoitsu_discard?(copies:, single_costs_one:, slack:)
      return false if copies.zero?
      return true if (copies >= 3) || (slack >= 1)
      return false if copies == 2

      !single_costs_one
    end
    private_class_method :acceptable_chiitoitsu_discard?

    def kokushi_discard_mask(manzu:, pinzu:, souzu:, zihai:, kokushi_pairs:, slack:)
      pair_costs_one = (kokushi_pairs == 1)
      mask = 0
      rank = 0
      while rank < SUIT_RANK_COUNT
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
        terminal_rank = rank.zero? || (rank == TERMINAL_HIGH_RANK)

        copies = (manzu >> shift) & COUNT_MASK
        if acceptable_kokushi_discard?(copies:, orphan_tile: terminal_rank, pair_costs_one:, slack:)
          mask |= (1 << (MANZU_OFFSET + rank))
        end
        copies = (pinzu >> shift) & COUNT_MASK
        if acceptable_kokushi_discard?(copies:, orphan_tile: terminal_rank, pair_costs_one:, slack:)
          mask |= (1 << (PINZU_OFFSET + rank))
        end
        copies = (souzu >> shift) & COUNT_MASK
        if acceptable_kokushi_discard?(copies:, orphan_tile: terminal_rank, pair_costs_one:, slack:)
          mask |= (1 << (SOUZU_OFFSET + rank))
        end
        rank += 1
      end

      rank = 0
      while rank < ZIHAI_RANK_COUNT
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS)
        copies = (zihai >> shift) & COUNT_MASK
        mask |= (1 << (ZIHAI_OFFSET + rank)) if acceptable_kokushi_discard?(
          copies:, orphan_tile: true, pair_costs_one:, slack:
        )
        rank += 1
      end
      mask
    end
    private_class_method :kokushi_discard_mask

    def acceptable_kokushi_discard?(copies:, orphan_tile:, pair_costs_one:, slack:)
      return false if copies.zero?
      return true if !orphan_tile || (copies >= 3) || (slack >= 1)
      return false if copies == 1

      !pair_costs_one
    end
    private_class_method :acceptable_kokushi_discard?
  end
end
