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
  #
  # Only `calculate` and `regular` take `players:`, because the other answers are the same for three and four players.
  # In sanma both raise ArgumentError for a hand with 2m-8m.
  module Shanten
    AGARI = -1
    AGARI_REGULAR    = 0b001
    AGARI_CHIITOITSU = 0b010
    AGARI_KOKUSHI    = 0b100
    MAX_MELDS = Hand::MAX_MELDS
    CHIITOITSU_TARGET_PAIRS = 7
    CHIITOITSU_BASE_SHANTEN = 6
    KOKUSHI_BASE_SHANTEN = 13

    INDEX_MASK = Hand::INDEX_MASK

    # How far one more 1m or 9m moves `sanma_manzu_position`. Shared with Waits.
    SANMA_M1_STEP = Hand::BASE5_WEIGHTS[0] << 1
    SANMA_M9_STEP = Hand::BASE5_WEIGHTS[1] << 1

    private_constant :MAX_MELDS, :CHIITOITSU_BASE_SHANTEN, :KOKUSHI_BASE_SHANTEN

    module_function

    # Computes exact overall shanten (regular, plus chiitoitsu & kokushi when fixed_meld_count == 0).
    def calculate(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count: 0, players: PaiCalc.players)
      patterns = LUT.patterns
      tables = LUT.tables
      manzu_position = (players == :four) ? ((manzu & INDEX_MASK) << 1) : sanma_manzu_position(manzu, players:)
      pinzu_position = (pinzu & INDEX_MASK) << 1
      souzu_position = (souzu & INDEX_MASK) << 1
      zihai_position = LUT::ZIHAI_PATTERNS_OFFSET + ((zihai & INDEX_MASK) << 1)

      best = regular_at(
        patterns:, tables:, manzu_position:, pinzu_position:, souzu_position:, zihai_position:,
        required_melds: MAX_MELDS - fixed_meld_count
      )
      return best if fixed_meld_count > 0

      summary = summary_at(patterns:, tables:, manzu_position:, pinzu_position:, souzu_position:, zihai_position:)
      chiitoitsu_shanten = chiitoitsu_from_summary(summary)
      best = chiitoitsu_shanten if chiitoitsu_shanten < best
      kokushi_shanten = kokushi_from_summary(summary)
      best = kokushi_shanten if kokushi_shanten < best
      best
    end

    # Computes exact regular (4 melds + 1 head) shanten only.
    def regular(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count: 0, players: PaiCalc.players)
      regular_at(
        patterns: LUT.patterns,
        tables: LUT.tables,
        manzu_position: (players == :four) ? ((manzu & INDEX_MASK) << 1) : sanma_manzu_position(manzu, players:),
        pinzu_position: (pinzu & INDEX_MASK) << 1,
        souzu_position: (souzu & INDEX_MASK) << 1,
        zihai_position: LUT::ZIHAI_PATTERNS_OFFSET + ((zihai & INDEX_MASK) << 1),
        required_melds: MAX_MELDS - fixed_meld_count
      )
    end

    # Computes exact Chiitoitsu (7 distinct pairs) shanten.
    def chiitoitsu(manzu:, pinzu:, souzu:, zihai:)
      chiitoitsu_from_summary(tile_summary(manzu:, pinzu:, souzu:, zihai:))
    end

    # Computes exact Kokushi Musou (13 orphans) shanten.
    def kokushi(manzu:, pinzu:, souzu:, zihai:)
      kokushi_from_summary(tile_summary(manzu:, pinzu:, souzu:, zihai:))
    end

    def agari?(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count: 0)
      calculate(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count:, players: :four) == AGARI
    end

    # Returns a 3-bit mask of complete winning forms (AGARI_REGULAR, AGARI_CHIITOITSU, AGARI_KOKUSHI), or 0.
    def agari_forms(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count: 0)
      patterns = LUT.patterns
      tables = LUT.tables
      manzu_position = (manzu & INDEX_MASK) << 1
      pinzu_position = (pinzu & INDEX_MASK) << 1
      souzu_position = (souzu & INDEX_MASK) << 1
      zihai_position = LUT::ZIHAI_PATTERNS_OFFSET + ((zihai & INDEX_MASK) << 1)

      regular_shanten = regular_at(
        patterns:, tables:, manzu_position:, pinzu_position:, souzu_position:, zihai_position:,
        required_melds: MAX_MELDS - fixed_meld_count
      )
      forms = (regular_shanten == AGARI) ? AGARI_REGULAR : 0
      return forms if fixed_meld_count > 0

      summary = summary_at(patterns:, tables:, manzu_position:, pinzu_position:, souzu_position:, zihai_position:)
      forms |= AGARI_CHIITOITSU if chiitoitsu_from_summary(summary) == AGARI
      return forms unless forms.zero?

      (kokushi_from_summary(summary) == AGARI) ? AGARI_KOKUSHI : 0
    end

    # --- Internal Zero-Allocation Lookups ---

    # Byte position in LUT.patterns of the manzu of a sanma hand. Shared with Waits.
    # 1m and 9m, the only manzu in sanma, cannot form a sequence, so they are looked up as the first two zihai ranks.
    # Shifts by constants instead of calling `Hand.tile_count`, because ZJIT calls a C function for a variable shift.
    def sanma_manzu_position(manzu, players:)
      Sanma.validate_players!(players)
      Sanma.validate_manzu!(manzu)
      m1_copies = (manzu >> Hand::LOW_TERMINAL_SHIFT) & Hand::COUNT_MASK
      m9_copies = (manzu >> Hand::HIGH_TERMINAL_SHIFT) & Hand::COUNT_MASK
      LUT::ZIHAI_PATTERNS_OFFSET + (m1_copies * SANMA_M1_STEP) + (m9_copies * SANMA_M9_STEP)
    end

    # Merges the pattern classes of the four suits and reads the shanten for the required melds + 1 head.
    # The positions are byte offsets in LUT.patterns.
    def regular_at(
      patterns:, tables:, manzu_position:, pinzu_position:, souzu_position:, zihai_position:, required_melds:
    )
      row = LUT::FIRST_ROW + (patterns.getbyte(manzu_position) << LUT::CLASS_BITS)
      row = tables[row + patterns.getbyte(pinzu_position)] >> LUT::ROW_SHIFT
      row = tables[row + patterns.getbyte(souzu_position)] >> LUT::ROW_SHIFT
      merged = tables[row + patterns.getbyte(zihai_position)]
      ((merged >> (required_melds * LUT::LANE_BITS)) & LUT::LANE_MASK) - 1
    end
    private_class_method :regular_at

    # Adds up the tile summaries of the four suits. The positions are byte offsets in LUT.patterns.
    # Shared with Waits, like the two readers below.
    def summary_at(patterns:, tables:, manzu_position:, pinzu_position:, souzu_position:, zihai_position:)
      tables[patterns.getbyte(manzu_position + 1)] + tables[patterns.getbyte(pinzu_position + 1)] +
        tables[patterns.getbyte(souzu_position + 1)] + tables[patterns.getbyte(zihai_position + 1)]
    end

    # Tile summary of a whole hand given as packed suits.
    def tile_summary(manzu:, pinzu:, souzu:, zihai:)
      summary_at(
        patterns: LUT.patterns,
        tables: LUT.tables,
        manzu_position: (manzu & INDEX_MASK) << 1,
        pinzu_position: (pinzu & INDEX_MASK) << 1,
        souzu_position: (souzu & INDEX_MASK) << 1,
        zihai_position: LUT::ZIHAI_PATTERNS_OFFSET + ((zihai & INDEX_MASK) << 1)
      )
    end
    private_class_method :tile_summary

    def chiitoitsu_from_summary(summary)
      kinds = summary & LUT::KINDS_MASK
      shanten = CHIITOITSU_BASE_SHANTEN - ((summary >> LUT::PAIRS_SHIFT) & LUT::PAIRS_MASK)
      (kinds < CHIITOITSU_TARGET_PAIRS) ? shanten + CHIITOITSU_TARGET_PAIRS - kinds : shanten
    end

    def kokushi_from_summary(summary)
      shanten = KOKUSHI_BASE_SHANTEN - ((summary >> LUT::ORPHAN_KINDS_SHIFT) & LUT::ORPHAN_KINDS_MASK)
      ((summary >> LUT::ORPHAN_PAIRS_SHIFT) > 0) ? shanten - 1 : shanten
    end
  end
end
