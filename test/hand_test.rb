# frozen_string_literal: true

require_relative "test_helper"

class HandTest < Minitest::Test
  include PaiCalc

  RANK_1 = 0
  RANK_2 = 1
  RANK_3 = 2
  RANK_4 = 3
  RANK_5 = 4
  RANK_9 = 8

  POSITIVE_FIXNUM_LIMIT = 1 << 62

  def test_seat_constants
    assert_equal 0, Hand::SEAT_JICHA
    assert_equal 1, Hand::SEAT_SHIMOCHA
    assert_equal 2, Hand::SEAT_TOIMEN
    assert_equal 3, Hand::SEAT_KAMICHA
  end

  def test_dual_encoded_suit_add_remove_invariants
    suit = 0
    suit = Hand.add_tile(suit, RANK_1)
    suit = Hand.add_tile(suit, RANK_1)
    suit = Hand.add_tile(suit, RANK_5)
    suit = Hand.add_red_dora(suit)
    suit = Hand.add_tile(suit, RANK_9)

    assert_equal 2, Hand.tile_count(suit, RANK_1)
    assert_equal 2, Hand.tile_count(suit, RANK_5)
    assert_equal 1, Hand.tile_count(suit, RANK_9)
    assert_equal 0, Hand.tile_count(suit, RANK_4)
    assert_equal 5, Hand.suit_total(suit)
    assert_equal 1, Hand.red_dora_count(suit)

    expected_index = (2 * (5**RANK_1)) + (2 * (5**RANK_5)) + (1 * (5**RANK_9))
    assert_equal expected_index, Hand.suit_index(suit)

    # Removing the red dora decrements both tile count and red dora count and updates the base-5 index
    suit = Hand.remove_red_dora(suit)
    assert_equal 1, Hand.tile_count(suit, RANK_5)
    assert_equal 0, Hand.red_dora_count(suit)
    assert_equal 4, Hand.suit_total(suit)
    expected_after_red_removal = (2 * (5**RANK_1)) + (1 * (5**RANK_5)) + (1 * (5**RANK_9))
    assert_equal expected_after_red_removal, Hand.suit_index(suit)

    # Removing remaining tiles returns the packed suit to exact 0
    suit = Hand.remove_tile(suit, RANK_1)
    suit = Hand.remove_tile(suit, RANK_1)
    suit = Hand.remove_tile(suit, RANK_5)
    suit = Hand.remove_tile(suit, RANK_9)
    assert_equal 0, suit
  end

  def test_fixnum_bounds_maximum_suit
    # Maximum base-5 index (all 9 ranks x 4) stays within 21-bit index space (5^9 - 1)
    max_index_suit = 0
    9.times do |rank|
      4.times { max_index_suit = Hand.add_tile(max_index_suit, rank) }
    end
    assert_equal (5**9) - 1, Hand.suit_index(max_index_suit)

    # Maximum real Mahjong suit (14 tiles in one suit: 4 + 4 + 4 + 2, with red dora)
    real_suit = 0
    4.times { real_suit = Hand.add_tile(real_suit, RANK_1) }
    4.times { real_suit = Hand.add_tile(real_suit, RANK_2) }
    4.times { real_suit = Hand.add_tile(real_suit, RANK_3) }
    real_suit = Hand.add_red_dora(real_suit)
    real_suit = Hand.add_tile(real_suit, RANK_5)
    assert_equal 14, Hand.suit_total(real_suit)
    assert_equal 1, Hand.red_dora_count(real_suit)
    assert real_suit < POSITIVE_FIXNUM_LIMIT, "Suit integer must stay within 62-bit positive Fixnum"
  end

  def test_parse_and_format_roundtrip
    manzu, pinzu, souzu, zihai, last_tile = Hand.parse("12305m456p789s117z")
    assert_equal 14, Hand.total_tiles(manzu:, pinzu:, souzu:, zihai:)
    assert_equal 1, Hand.red_dora_count(manzu)
    assert_equal 2, Hand.tile_count(manzu, RANK_5)
    assert_equal "12305m456p789s117z", Hand.format(manzu:, pinzu:, souzu:, zihai:)
    assert_equal Tile::RED_DRAGON, last_tile
  end

  def test_parse_returns_rightmost_tile_id
    # Winning hand with winning tile placed at the end (with and without separator)
    manzu, pinzu, souzu, zihai, win_tile = Hand.parse("23567m234p55678s 4m")
    assert_equal "234567m234p55678s", Hand.format(manzu:, pinzu:, souzu:, zihai:)
    assert_equal Tile::M4, win_tile

    *, compact_win_tile = Hand.parse("23567m234p55678s4m ")
    assert_equal Tile::M4, compact_win_tile

    # Red five as rightmost tile normalizes to 5m/5p/5s tile ID
    *, red_manzu_tile = Hand.parse("23467m234p55678s 0m")
    assert_equal Tile::M5, red_manzu_tile
    *, red_pinzu_tile = Hand.parse("234567m234p55678s 0p")
    assert_equal Tile::P5, red_pinzu_tile
    *, red_souzu_tile = Hand.parse("234567m234p678s 0s")
    assert_equal Tile::S5, red_souzu_tile

    # Empty or whitespace-only input returns nil for last_tile
    assert_equal [0, 0, 0, 0, nil], Hand.parse("")
    assert_equal [0, 0, 0, 0, nil], Hand.parse("   ")

    # Trailing empty suit does not clobber last_tile
    *, preserved_last_tile = Hand.parse("1m p")
    assert_equal Tile::M1, preserved_last_tile
  end

  def test_packed_melds_bitfield
    fixed_melds = 0
    assert_equal 0, Hand.meld_count(fixed_melds)
    assert Hand.menzen?(fixed_melds)
    refute Hand.open_hand?(fixed_melds)

    # Closed quad preserves menzen status
    fixed_melds = Hand.add_meld(fixed_melds:, type: Hand::MELD_CLOSED_QUAD, base_tile: Tile::WHITE_DRAGON)
    assert_equal 1, Hand.meld_count(fixed_melds)
    assert Hand.menzen?(fixed_melds)
    refute Hand.open_hand?(fixed_melds)

    # Open Chii with 1 red dora (345p -> base 3p, red_count=1, from kamicha)
    fixed_melds = Hand.add_meld(fixed_melds:, type: Hand::MELD_CHII, base_tile: Tile::P3, red_count: 1, from_seat: Hand::SEAT_KAMICHA)
    assert_equal 2, Hand.meld_count(fixed_melds)
    refute Hand.menzen?(fixed_melds)
    assert Hand.open_hand?(fixed_melds)

    first_slot = Hand.meld_slot(fixed_melds, 0)
    assert_equal Hand::MELD_CLOSED_QUAD, Hand.meld_type(first_slot)
    assert_equal Tile::WHITE_DRAGON, Hand.meld_base_tile(first_slot)

    second_slot = Hand.meld_slot(fixed_melds, 1)
    assert_equal Hand::MELD_CHII, Hand.meld_type(second_slot)
    assert_equal Tile::P3, Hand.meld_base_tile(second_slot)
    assert_equal 1, Hand.meld_red_count(second_slot)
    assert_equal Hand::SEAT_KAMICHA, Hand.meld_from_seat(second_slot)

    # Meld tile counts across closed quad, chii, and pon
    fixed_melds = Hand.add_meld(fixed_melds:, type: Hand::MELD_CHII, base_tile: Tile::P3, from_seat: Hand::SEAT_KAMICHA)
    fixed_melds = Hand.add_meld(fixed_melds:, type: Hand::MELD_PON, base_tile: Tile::M2, from_seat: Hand::SEAT_SHIMOCHA)
    assert_equal 4, Hand.meld_tile_count(fixed_melds, Tile::WHITE_DRAGON)
    assert_equal 2, Hand.meld_tile_count(fixed_melds, Tile::P3)
    assert_equal 2, Hand.meld_tile_count(fixed_melds, Tile::P4)
    assert_equal 2, Hand.meld_tile_count(fixed_melds, Tile::P5)
    assert_equal 3, Hand.meld_tile_count(fixed_melds, Tile::M2)
    assert_equal 0, Hand.meld_tile_count(fixed_melds, Tile::M1)
    assert_equal 0, Hand.meld_tile_count(0, Tile::WHITE_DRAGON)

    # tile_count_by_id across all 4 suits
    manzu, pinzu, souzu, zihai = Hand.parse("11m5p999s77z")
    assert_equal 2, Hand.tile_count_by_id(manzu:, pinzu:, souzu:, zihai:, tile_id: Tile::M1)
    assert_equal 1, Hand.tile_count_by_id(manzu:, pinzu:, souzu:, zihai:, tile_id: Tile::P5)
    assert_equal 3, Hand.tile_count_by_id(manzu:, pinzu:, souzu:, zihai:, tile_id: Tile::S9)
    assert_equal 2, Hand.tile_count_by_id(manzu:, pinzu:, souzu:, zihai:, tile_id: Tile::RED_DRAGON)
    assert_equal 0, Hand.tile_count_by_id(manzu:, pinzu:, souzu:, zihai:, tile_id: Tile::EAST)
  end

  def test_parse_rejects_tile_count_and_red_dora_overflow
    assert_raises(ArgumentError) { Hand.parse("55555m") }
    assert_raises(ArgumentError) { Hand.parse("05555m") }
    assert_raises(ArgumentError) { Hand.parse("0000m") }
    assert_raises(ArgumentError) { Hand.parse("11111z") }
    assert_raises(ArgumentError) { Hand.parse("0z") }
    assert_raises(ArgumentError) { Hand.parse("8z") }
  end

  def test_parse_validates_split_suit_inputs
    manzu, pinzu, souzu, zihai = Hand.parse("12m34m0m5m")
    assert_equal "123405m", Hand.format(manzu:, pinzu:, souzu:, zihai:)

    assert_raises(ArgumentError) { Hand.parse("1111m1m") }
    assert_raises(ArgumentError) { Hand.parse("000m0m") }
    assert_raises(ArgumentError) { Hand.parse("5550m0m") }
    assert_raises(ArgumentError) { Hand.parse("5550m5m") }
    assert_raises(ArgumentError) { Hand.parse("1111z1z") }
  end

  def test_parse_enforces_red_dora_limit
    %w[00m 00p 00s 0m0m].each do |notation|
      error = assert_raises(ArgumentError) { Hand.parse(notation) }
      assert_includes error.message, "1 red dora per m/p/s suit"
    end
  end

  def test_parse_enforces_max_hand_tiles_and_prevents_suit_overflow
    # 4 quads + 1 pair = 18 tiles (maximum legal hand size)
    manzu, pinzu, souzu, zihai = Hand.parse("11112222m3333p4444s11z")
    assert_equal 18, Hand.total_tiles(manzu:, pinzu:, souzu:, zihai:)

    # 19 tiles exceeds 18-tile limit
    assert_raises(ArgumentError) { Hand.parse("1111222233334444555m") }
    # 36 tiles in one suit must not overflow 5-bit suit_total (max 31) into red_dora_count
    assert_raises(ArgumentError) { Hand.parse("111122223333444455556666777788889999m") }
  end

  def test_parse_rejects_oversized_non_string_and_invalid_encoding_inputs
    assert_raises(ArgumentError) { Hand.parse(nil) }
    assert_raises(ArgumentError) { Hand.parse(123) }
    assert_raises(ArgumentError) { Hand.parse("#{' ' * (Hand::MAX_MPSZ_BYTES + 1)}1m") }

    invalid_utf8 = String.new("\xFF\xFE", encoding: Encoding::UTF_8)
    assert_raises(ArgumentError) { Hand.parse(invalid_utf8) }

    utf16_input = "123m".encode(Encoding::UTF_16BE)
    assert_raises(ArgumentError) { Hand.parse(utf16_input) }

    ["123m\n456p", "123m\r456p", "123m\t456p", "123m\x00456p", "123m$456p"].each do |bad_input|
      assert_raises(ArgumentError) { Hand.parse(bad_input) }
    end
  end
end
