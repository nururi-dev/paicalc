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
    CHIITOITSU_TARGET_PAIRS = 7
    CHIITOITSU_BASE_SHANTEN = 6
    KOKUSHI_BASE_SHANTEN = 13

    INDEX_MASK = Hand::INDEX_MASK

    private_constant :MAX_MELDS, :CHIITOITSU_BASE_SHANTEN, :KOKUSHI_BASE_SHANTEN

    module_function

    # Computes exact overall shanten (regular, plus chiitoitsu & kokushi when fixed_melds == 0).
    def calculate(manzu:, pinzu:, souzu:, zihai:, fixed_melds: 0)
      patterns = LUT.patterns
      tables = LUT.tables
      manzu = (manzu & INDEX_MASK) << 1
      pinzu = (pinzu & INDEX_MASK) << 1
      souzu = (souzu & INDEX_MASK) << 1
      zihai = LUT::ZIHAI_PATTERNS_OFFSET + ((zihai & INDEX_MASK) << 1)

      best = regular_at(patterns, tables, manzu, pinzu, souzu, zihai, MAX_MELDS - fixed_melds)
      return best if fixed_melds > 0

      summary = summary_at(patterns, tables, manzu, pinzu, souzu, zihai)
      chiitoitsu_shanten = chiitoitsu_from_summary(summary)
      best = chiitoitsu_shanten if chiitoitsu_shanten < best
      kokushi_shanten = kokushi_from_summary(summary)
      best = kokushi_shanten if kokushi_shanten < best
      best
    end

    # Computes exact regular (4 melds + 1 head) shanten only.
    def regular(manzu:, pinzu:, souzu:, zihai:, fixed_melds: 0)
      regular_at(
        LUT.patterns,
        LUT.tables,
        (manzu & INDEX_MASK) << 1,
        (pinzu & INDEX_MASK) << 1,
        (souzu & INDEX_MASK) << 1,
        LUT::ZIHAI_PATTERNS_OFFSET + ((zihai & INDEX_MASK) << 1),
        MAX_MELDS - fixed_melds
      )
    end

    # Computes exact Chiitoitsu (7 distinct pairs) shanten.
    def chiitoitsu(manzu:, pinzu:, souzu:, zihai:)
      chiitoitsu_from_summary(tile_summary(manzu, pinzu, souzu, zihai))
    end

    # Computes exact Kokushi Musou (13 orphans) shanten.
    def kokushi(manzu:, pinzu:, souzu:, zihai:)
      kokushi_from_summary(tile_summary(manzu, pinzu, souzu, zihai))
    end

    def agari?(manzu:, pinzu:, souzu:, zihai:, fixed_melds: 0)
      calculate(manzu:, pinzu:, souzu:, zihai:, fixed_melds:) == AGARI
    end

    # Returns a 3-bit mask of complete winning forms (AGARI_REGULAR, AGARI_CHIITOITSU, AGARI_KOKUSHI), or 0.
    def agari_forms(manzu:, pinzu:, souzu:, zihai:, fixed_melds: 0)
      patterns = LUT.patterns
      tables = LUT.tables
      manzu = (manzu & INDEX_MASK) << 1
      pinzu = (pinzu & INDEX_MASK) << 1
      souzu = (souzu & INDEX_MASK) << 1
      zihai = LUT::ZIHAI_PATTERNS_OFFSET + ((zihai & INDEX_MASK) << 1)

      regular_shanten = regular_at(patterns, tables, manzu, pinzu, souzu, zihai, MAX_MELDS - fixed_melds)
      forms = (regular_shanten == AGARI) ? AGARI_REGULAR : 0
      return forms if fixed_melds > 0

      summary = summary_at(patterns, tables, manzu, pinzu, souzu, zihai)
      forms |= AGARI_CHIITOITSU if chiitoitsu_from_summary(summary) == AGARI
      return forms unless forms.zero?

      (kokushi_from_summary(summary) == AGARI) ? AGARI_KOKUSHI : 0
    end

    # --- Internal Zero-Allocation Lookups ---

    # Merges the pattern classes of the four suits and reads the shanten for the required melds + 1 head.
    # The suits are byte positions in LUT.patterns.
    def regular_at(patterns, tables, manzu, pinzu, souzu, zihai, required_melds)
      row = LUT::FIRST_ROW + (patterns.getbyte(manzu) << LUT::CLASS_BITS)
      row = tables[row + patterns.getbyte(pinzu)] >> LUT::ROW_SHIFT
      row = tables[row + patterns.getbyte(souzu)] >> LUT::ROW_SHIFT
      merged = tables[row + patterns.getbyte(zihai)]
      ((merged >> (required_melds * LUT::LANE_BITS)) & LUT::LANE_MASK) - 1
    end
    private_class_method :regular_at

    # Adds up the tile summaries of the four suits. The suits are byte positions in LUT.patterns.
    # Shared with Waits, like the two readers below.
    def summary_at(patterns, tables, manzu, pinzu, souzu, zihai)
      tables[patterns.getbyte(manzu + 1)] + tables[patterns.getbyte(pinzu + 1)] +
        tables[patterns.getbyte(souzu + 1)] + tables[patterns.getbyte(zihai + 1)]
    end

    # Tile summary of a whole hand given as packed suits.
    def tile_summary(manzu, pinzu, souzu, zihai)
      summary_at(
        LUT.patterns,
        LUT.tables,
        (manzu & INDEX_MASK) << 1,
        (pinzu & INDEX_MASK) << 1,
        (souzu & INDEX_MASK) << 1,
        LUT::ZIHAI_PATTERNS_OFFSET + ((zihai & INDEX_MASK) << 1)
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
