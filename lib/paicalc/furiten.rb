# frozen_string_literal: true

module PaiCalc
  # O(1) Bitwise Furiten (フリテン) Evaluator — ZERO heap allocations.
  #
  # All river / discard / wait sets are 34-bit Fixnum bitmasks:
  #   - discards_mask:          all tiles ever discarded by this player (including called tiles)
  #   - turn_river_mask:        tiles discarded by opponents since this player's last turn (cleared on own draw/discard)
  #   - post_riichi_river_mask: all tiles discarded after this player declared Riichi
  module Furiten
    # 複数のフリテン要因（例: 捨て牌フリテン＋同巡フリテン）が同時に成立し得るため、
    # 配列アロケーションを避け、ビット和 (`|`) で複合表現できるよう 1 ビットずつ割り当てている。
    EMPTY_RIVER = 0

    REASON_NONE      = 0b000
    REASON_DISCARD   = 0b001 # 捨て牌フリテン
    REASON_TEMPORARY = 0b010 # 同巡フリテン
    REASON_RIICHI    = 0b100 # リーチ後フリテン

    module_function

    # Pure bitwise record helper: adds tile_id (0..33) into a 34-bit river mask.
    def record_tile(tile_id:, river_mask: EMPTY_RIVER) = river_mask | (1 << tile_id)

    # 捨て牌フリテン (Discard furiten)
    def discard_furiten?(waits_mask, discards_mask) = waits_mask.anybits?(discards_mask)

    # 同巡フリテン (Same-turn / temporary furiten)
    def temporary_furiten?(waits_mask, turn_river_mask) = waits_mask.anybits?(turn_river_mask)

    # リーチ後フリテン (Post-riichi permanent furiten)
    def riichi_furiten?(waits_mask, post_riichi_river_mask) = waits_mask.anybits?(post_riichi_river_mask)

    # Combined O(1) furiten predicate across all 3 furiten rules.
    def furiten?(waits_mask:, discards_mask:, turn_river_mask: EMPTY_RIVER, post_riichi_river_mask: EMPTY_RIVER)
      forbidden_mask = discards_mask | turn_river_mask | post_riichi_river_mask
      waits_mask.anybits?(forbidden_mask)
    end

    # Returns bitmask of active furiten reasons (REASON_NONE if not furiten).
    def reason(waits_mask:, discards_mask:, turn_river_mask: EMPTY_RIVER, post_riichi_river_mask: EMPTY_RIVER)
      active_reasons = REASON_NONE
      active_reasons |= REASON_DISCARD if discard_furiten?(waits_mask, discards_mask)
      active_reasons |= REASON_TEMPORARY if temporary_furiten?(waits_mask, turn_river_mask)
      active_reasons |= REASON_RIICHI if riichi_furiten?(waits_mask, post_riichi_river_mask)
      active_reasons
    end

    # Full Ron eligibility predicate (winning tile in waits AND not furiten).
    # Pass either `fixed_melds:` or `fixed_meld_count:`, as in Waits.
    # Note: Yaku existence (1-han minimum) is evaluated by Scoring.
    def can_ron?(
      manzu:, pinzu:, souzu:, zihai:, win_tile:, discards_mask:,
      fixed_melds: 0, fixed_meld_count: 0, turn_river_mask: EMPTY_RIVER, post_riichi_river_mask: EMPTY_RIVER
    )
      waits = Waits.waits_mask(manzu:, pinzu:, souzu:, zihai:, fixed_melds:, fixed_meld_count:)
      return false unless waits.anybits?(1 << win_tile)

      !furiten?(waits_mask: waits, discards_mask:, turn_river_mask:, post_riichi_river_mask:)
    end
  end
end
