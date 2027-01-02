# frozen_string_literal: true

module PaiCalc
  # Internal argument checks for sanma, which has no 2m-8m and no chii.
  #
  # Callers test `players == :four` inline first, which keeps four-player calls fast.
  module Sanma
    REMOVED_MANZU_COUNTS_MASK =
      (Tile::M2..Tile::M8).sum do |tile_id|
        Hand::COUNT_MASK << (Hand::COUNT_SHIFT_BASE + (tile_id * Hand::COUNT_BITS_PER_RANK))
      end

    module_function

    def validate_players!(players)
      return if players == :three

      fail ArgumentError, "players must be :four or :three, got #{players.inspect}"
    end

    def validate_manzu!(manzu)
      return if (manzu & REMOVED_MANZU_COUNTS_MASK).zero?

      validate_tile!((Tile::M2..Tile::M8).find { |tile_id| Hand.tile_count(manzu, tile_id).positive? })
    end

    # Takes only the packed fixed melds, because their number does not say which tiles they hold.
    def validate_melds!(fixed_melds)
      meld_count = Hand.meld_count(fixed_melds)
      index = 0
      while index < meld_count
        slot = Hand.meld_slot(fixed_melds, index)
        if Hand.meld_type(slot) == Hand::MELD_CHII
          fail ArgumentError, "sanma has no chii: correct the meld, or use players: :four"
        end

        validate_tile!(Hand.meld_base_tile(slot))
        index += 1
      end
    end

    def validate_tile!(tile_id)
      return if (tile_id < Tile::M2) || (tile_id > Tile::M8)

      fail ArgumentError, "sanma has no #{Tile.name(tile_id)}: correct the tile, or use players: :four"
    end
  end
  private_constant :Sanma
end
