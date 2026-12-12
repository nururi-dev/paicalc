# frozen_string_literal: true

require_relative "test_helper"

class TileTest < Minitest::Test
  include PaiCalc

  def test_tile_id_constants_and_aliases
    assert_equal 0, Tile::M1
    assert_equal 8, Tile::M9
    assert_equal 9, Tile::P1
    assert_equal 17, Tile::P9
    assert_equal 18, Tile::S1
    assert_equal 26, Tile::S9
    assert_equal 27, Tile::Z1
    assert_equal 33, Tile::Z7

    assert_equal Tile::Z1, Tile::EAST
    assert_equal Tile::Z2, Tile::SOUTH
    assert_equal Tile::Z3, Tile::WEST
    assert_equal Tile::Z4, Tile::NORTH
    assert_equal Tile::Z5, Tile::WHITE_DRAGON
    assert_equal Tile::Z6, Tile::GREEN_DRAGON
    assert_equal Tile::Z7, Tile::RED_DRAGON

    refute Tile.const_defined?(:M0)
    refute Tile.const_defined?(:P0)
    refute Tile.const_defined?(:S0)
  end

  def test_category_masks
    assert_equal Tile.parse_mask("19m19p19s"), Tile::TERMINAL_MASK
    assert_equal Tile.parse_mask("1234567z"), Tile::ZIHAI_MASK
    assert_equal Tile.parse_mask("19m19p19s1234567z"), Tile::NON_SIMPLE_MASK
    assert_equal Tile.parse_mask("2345678m2345678p2345678s"), Tile::SIMPLE_MASK
    assert_equal Tile.parse_mask("23468s6z"), Tile::GREEN_MASK
  end

  def test_parse_mpsz_strings
    (1..9).each do |rank|
      assert_equal rank - 1, Tile.parse("#{rank}m")
      assert_equal 9 + rank - 1, Tile.parse("#{rank}p")
      assert_equal 18 + rank - 1, Tile.parse("#{rank}s")
    end
    (1..7).each do |rank|
      assert_equal 27 + rank - 1, Tile.parse("#{rank}z")
    end

    assert_equal Tile::M5, Tile.parse("0m")
    assert_equal Tile::P5, Tile.parse("0p")
    assert_equal Tile::S5, Tile.parse("0s")
  end

  def test_parse_canonical_japanese_strings
    (1..9).each do |rank|
      assert_equal rank - 1, Tile.parse("#{rank}萬")
      assert_equal 9 + rank - 1, Tile.parse("#{rank}筒")
      assert_equal 18 + rank - 1, Tile.parse("#{rank}索")
    end

    assert_equal Tile::M5, Tile.parse("0萬")
    assert_equal Tile::P5, Tile.parse("0筒")
    assert_equal Tile::S5, Tile.parse("0索")

    assert_equal Tile::EAST, Tile.parse("東")
    assert_equal Tile::SOUTH, Tile.parse("南")
    assert_equal Tile::WEST, Tile.parse("西")
    assert_equal Tile::NORTH, Tile.parse("北")
    assert_equal Tile::WHITE_DRAGON, Tile.parse("白")
    assert_equal Tile::GREEN_DRAGON, Tile.parse("發")
    assert_equal Tile::RED_DRAGON, Tile.parse("中")
  end

  def test_parse_honor_symbols
    assert_equal Tile::EAST, Tile.parse(:east)
    assert_equal Tile::SOUTH, Tile.parse(:south)
    assert_equal Tile::WEST, Tile.parse(:west)
    assert_equal Tile::NORTH, Tile.parse(:north)
    assert_equal Tile::EAST, Tile.parse(:ton)
    assert_equal Tile::SOUTH, Tile.parse(:nan)
    assert_equal Tile::WEST, Tile.parse(:sha)
    assert_equal Tile::NORTH, Tile.parse(:pei)

    assert_equal Tile::WHITE_DRAGON, Tile.parse(:white_dragon)
    assert_equal Tile::GREEN_DRAGON, Tile.parse(:green_dragon)
    assert_equal Tile::RED_DRAGON, Tile.parse(:red_dragon)
    assert_equal Tile::WHITE_DRAGON, Tile.parse(:white)
    assert_equal Tile::GREEN_DRAGON, Tile.parse(:green)
    assert_equal Tile::RED_DRAGON, Tile.parse(:red)
    assert_equal Tile::WHITE_DRAGON, Tile.parse(:haku)
    assert_equal Tile::GREEN_DRAGON, Tile.parse(:hatsu)
    assert_equal Tile::RED_DRAGON, Tile.parse(:chun)
  end

  def test_parse_rejects_unknown_and_non_canonical_inputs
    invalid_inputs = [
      "", "0z", "8z", "9z", "12m", "4M", " 4m", "4m ",
      "1万", "発", "一萬", "１萬", "４m",
      :m1, :"1m", :unknown, nil, 0, []
    ]
    invalid_inputs.each do |input|
      assert_raises(ArgumentError, "Expected ArgumentError for #{input.inspect}") { Tile.parse(input) }
    end
  end

  def test_name_roundtrip_with_parse
    Tile::TILE_KIND_COUNT.times do |tile_id|
      notation = Tile.name(tile_id)
      assert_equal tile_id, Tile.parse(notation)
    end
    assert_equal "1m", Tile.name(Tile::M1)
    assert_equal "9m", Tile.name(Tile::M9)
    assert_equal "1p", Tile.name(Tile::P1)
    assert_equal "1s", Tile.name(Tile::S1)
    assert_equal "1z", Tile.name(Tile::EAST)
    assert_equal "7z", Tile.name(Tile::RED_DRAGON)
  end

  def test_parse_mask_and_format_mask_roundtrip
    assert_equal 0, Tile.parse_mask("")
    assert_equal "", Tile.format_mask(0)

    mask = Tile.parse_mask("147m 0p 9s 17z")
    expected = (1 << Tile::M1) | (1 << Tile::M4) | (1 << Tile::M7) |
               (1 << Tile::P5) | (1 << Tile::S9) | (1 << Tile::EAST) | (1 << Tile::RED_DRAGON)
    assert_equal expected, mask
    assert_equal "147m5p9s17z", Tile.format_mask(mask)

    # Duplicate tiles in mask notation are idempotent
    assert_equal (1 << Tile::M5), Tile.parse_mask("055m")
  end

  def test_parse_mask_rejects_invalid_inputs
    assert_raises(ArgumentError) { Tile.parse_mask(nil) }
    assert_raises(ArgumentError) { Tile.parse_mask(123) }
    assert_raises(ArgumentError) { Tile.parse_mask("0z") }
    assert_raises(ArgumentError) { Tile.parse_mask("8z") }
    assert_raises(ArgumentError) { Tile.parse_mask("123") }
    assert_raises(ArgumentError) { Tile.parse_mask("1x") }
    assert_raises(ArgumentError) { Tile.parse_mask("#{' ' * 129}1m") }

    invalid_utf8 = String.new("\xFF\xFE", encoding: Encoding::UTF_8)
    assert_raises(ArgumentError) { Tile.parse_mask(invalid_utf8) }
  end

  def test_hand_has_no_migrated_tile_compatibility_aliases
    %i[
      SUIT_RANK_COUNT ZIHAI_RANK_COUNT TILE_KIND_COUNT
      MANZU_OFFSET PINZU_OFFSET SOUZU_OFFSET ZIHAI_OFFSET
      EAST_TILE NORTH_TILE DRAGON_START WHITE_DRAGON_TILE GREEN_DRAGON_TILE RED_DRAGON_TILE
      TERMINAL_MASK ZIHAI_MASK NON_SIMPLE_MASK SIMPLE_MASK GREEN_MASK
    ].each do |const_name|
      refute Hand.const_defined?(const_name), "Expected Hand::#{const_name} to be removed"
    end
    refute Hand.respond_to?(:format_mask)
    refute Hand.respond_to?(:tile_name)
  end
end
