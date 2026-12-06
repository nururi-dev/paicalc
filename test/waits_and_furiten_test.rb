# frozen_string_literal: true

require_relative "test_helper"

class WaitsAndFuritenTest < Minitest::Test
  include PaiCalc

  TILE_1M = 0
  TILE_2M = 1
  TILE_4M = 3
  TILE_9M = 8
  EAST_TILE = 27

  def test_basic_waits
    # Ryanmen wait on 1m, 4m
    m, p, s, z = Hand.parse("23m456p789s11122z")
    waits = Waits.waits_mask(m, p, s, z)
    assert_equal "14m", Hand.format_mask(waits)
    assert_equal 2, Waits.popcount(waits)
    assert Waits.tenpai?(m, p, s, z)

    # Shanpon wait on 1z, 2z
    m, p, s, z = Hand.parse("123m456p789s1122z")
    assert_equal "12z", Hand.format_mask(Waits.waits_mask(m, p, s, z))
    assert Waits.tenpai?(m, p, s, z)

    # Non-tenpai returns 0
    m, p, s, z = Hand.parse("135m246p789s1234z")
    assert_equal 0, Waits.waits_mask(m, p, s, z)
    refute Waits.tenpai?(m, p, s, z)
  end

  def test_complex_multi_waits
    # Pure Nine Gates (Chuuren Poutou) -> waits on all 1m..9m (9*4 - 13 = 23 live tiles)
    m, p, s, z = Hand.parse("1112345678999m")
    waits = Waits.waits_mask(m, p, s, z)
    assert_equal "123456789m", Hand.format_mask(waits)
    assert_equal 9, Waits.popcount(waits)
    assert_equal 23, Waits.live_tile_count(waits, m, p, s, z)

    # Kokushi 13-way wait
    m, p, s, z = Hand.parse("19m19p19s1234567z")
    waits = Waits.waits_mask(m, p, s, z)
    assert_equal "19m19p19s1234567z", Hand.format_mask(waits)
    assert_equal 13, Waits.popcount(waits)

    # 3-way nobetan / sanmenchan: 2345678m (234+567+8, 2+345+678, 234+5+678) -> waits on 258m
    m, p, s, z = Hand.parse("2345678m111p999s")
    assert_equal "258m", Hand.format_mask(Waits.waits_mask(m, p, s, z))

    # 4-of-a-kind wait exclusion: 111123m 456p 789s 5z
    # -> waiting on 5z only (NOT 1m or 4m; 111m + 123m + 5z -> 5z tanki)
    m, p, s, z = Hand.parse("111123m456p789s5z")
    assert_equal "5z", Hand.format_mask(Waits.waits_mask(m, p, s, z))

    # 11112m 456p 789s 55z -> 111m + 12m waiting on 3m only (no 5th 1m)
    m, p, s, z = Hand.parse("11112m456p789s55z")
    assert_equal "3m", Hand.format_mask(Waits.waits_mask(m, p, s, z))
  end

  def test_tenpai_discards_and_ukeire
    # 14-tile hand: 23m 456p 789s 11122z + 9p -> discarding 9p leaves tenpai
    m, p, s, z = Hand.parse("23m4569p789s11122z")
    discards = Waits.tenpai_discards_mask(m, p, s, z)
    assert_equal "9p", Hand.format_mask(discards)

    # Iishanten ukeire: 123m 459p 78s 11122z -> drawing 3p, 6p, 6s, 9s reaches tenpai
    m, p, s, z = Hand.parse("123m459p78s11122z")
    assert_equal 1, Shanten.calculate(m, p, s, z)
    assert_equal "36p69s", Hand.format_mask(Waits.ukeire_mask(m, p, s, z))
  end

  def test_furiten_rules
    # Hand waiting on 1m and 4m
    m, p, s, z = Hand.parse("23m456p789s11122z")
    waits = Waits.waits_mask(m, p, s, z)
    assert_equal((1 << TILE_1M) | (1 << TILE_4M), waits)

    # Clean river: not furiten, can ron on 1m or 4m, cannot ron on 2m
    discards = Furiten.record_tile(0, TILE_9M)
    refute Furiten.furiten?(waits, discards)
    assert_equal Furiten::REASON_NONE, Furiten.reason(waits, discards)
    assert Furiten.can_ron?(m, p, s, z, 0, TILE_1M, discards)
    assert Furiten.can_ron?(m, p, s, z, 0, TILE_4M, discards)
    refute Furiten.can_ron?(m, p, s, z, 0, TILE_2M, discards)

    # 1. Discard furiten (previously discarded 1m -> cannot ron even on 4m)
    discards_with_1m = Furiten.record_tile(discards, TILE_1M)
    assert Furiten.discard_furiten?(waits, discards_with_1m)
    assert Furiten.furiten?(waits, discards_with_1m)
    assert_equal Furiten::REASON_DISCARD, Furiten.reason(waits, discards_with_1m)
    refute Furiten.can_ron?(m, p, s, z, 0, TILE_4M, discards_with_1m)

    # 2. Temporary (same-turn) furiten (opponent dropped 4m and we passed -> cannot ron 1m this turn)
    turn_river = Furiten.record_tile(0, TILE_4M)
    assert Furiten.temporary_furiten?(waits, turn_river)
    assert Furiten.furiten?(waits, discards, turn_river)
    assert_equal Furiten::REASON_TEMPORARY, Furiten.reason(waits, discards, turn_river)
    refute Furiten.can_ron?(m, p, s, z, 0, TILE_1M, discards, turn_river)

    # 3. Post-Riichi furiten
    post_riichi_river = Furiten.record_tile(0, TILE_1M)
    assert Furiten.riichi_furiten?(waits, post_riichi_river)
    expected_reasons = Furiten::REASON_TEMPORARY | Furiten::REASON_RIICHI
    assert_equal expected_reasons, Furiten.reason(waits, discards, turn_river, post_riichi_river)
    refute Furiten.can_ron?(m, p, s, z, 0, TILE_4M, discards, 0, post_riichi_river)
  end

  def test_four_tile_exhaustion_with_own_ankan_and_pon
    # 13m 123456p 11s + own Ankan [2222m]: 2m is completely exhausted -> noten (no wait, cannot ron)
    m, p, s, z = Hand.parse("13m123456p11s")
    ankan_2m = Hand.add_meld(0, Hand::MELD_ANKAN, TILE_2M, 0, 0)
    assert_equal 0, Waits.waits_mask(m, p, s, z, ankan_2m)
    refute Waits.tenpai?(m, p, s, z, ankan_2m)
    assert_equal 0, Waits.ukeire_mask(m, p, s, z, ankan_2m)
    refute Furiten.can_ron?(m, p, s, z, ankan_2m, TILE_2M, 0)

    # Plain meld count (1) without packed melds retains backwards-compatible LUT-only behavior
    assert_equal "2m", Hand.format_mask(Waits.waits_mask(m, p, s, z, 1))

    # 2m 123456p 111s + own Pon [222m]: 1 copy in closed hand + 3 in own Pon = 4 copies -> noten
    m, p, s, z = Hand.parse("2m123456p111s")
    pon_2m = Hand.add_meld(0, Hand::MELD_PON, TILE_2M, 0, 1)
    assert_equal 0, Waits.waits_mask(m, p, s, z, pon_2m)
    refute Waits.tenpai?(m, p, s, z, pon_2m)
    refute Furiten.can_ron?(m, p, s, z, pon_2m, TILE_2M, 0)
  end

  def test_partial_exhaustion_and_multi_meld_combinations
    # 23m 123456p 11s + own Ankan [1111m]: 1m is exhausted, 4m remains a valid wait -> tenpai on 4m only
    m, p, s, z = Hand.parse("23m123456p11s")
    ankan_1m = Hand.add_meld(0, Hand::MELD_ANKAN, TILE_1M, 0, 0)
    waits = Waits.waits_mask(m, p, s, z, ankan_1m)
    assert_equal "4m", Hand.format_mask(waits)
    assert Waits.tenpai?(m, p, s, z, ankan_1m)
    refute Furiten.can_ron?(m, p, s, z, ankan_1m, TILE_1M, 0)
    assert Furiten.can_ron?(m, p, s, z, ankan_1m, TILE_4M, 0)

    # 23m 123456p 11s + own Pon [111m]: only 3 copies of 1m used -> both 1m (1 left) and 4m (4 left) valid
    pon_1m = Hand.add_meld(0, Hand::MELD_PON, TILE_1M, 0, 1)
    waits = Waits.waits_mask(m, p, s, z, pon_1m)
    assert_equal "14m", Hand.format_mask(waits)
    assert Waits.tenpai?(m, p, s, z, pon_1m)
    assert_equal 5, Waits.live_tile_count(waits, m, p, s, z, 0, 0, 0, 0, pon_1m)

    # 11m 234p 11z + two open Chiis [123m], [123m]: 2 copies of 1m in hand + 2 in chiis = 4 -> 1z wait only
    m, p, s, z = Hand.parse("11m234p11z")
    double_chii = Hand.add_meld(0, Hand::MELD_CHII, TILE_1M, 0, 3)
    double_chii = Hand.add_meld(double_chii, Hand::MELD_CHII, TILE_1M, 0, 3)
    assert_equal "1z", Hand.format_mask(Waits.waits_mask(m, p, s, z, double_chii))
    assert Waits.tenpai?(m, p, s, z, double_chii)

    # Iishanten ukeire excludes tiles exhausted by own melds (2m excluded from 13m 123456p 19s + Ankan 2m)
    m, p, s, z = Hand.parse("13m123456p19s")
    ankan_2m = Hand.add_meld(0, Hand::MELD_ANKAN, TILE_2M, 0, 0)
    assert_equal "19s", Hand.format_mask(Waits.ukeire_mask(m, p, s, z, ankan_2m))
  end

  def test_tenpai_discards_exclude_exhausted_dead_tenpai
    # 134m 123456p 11s + Ankan [2222m]:
    #   discard 4m -> 13m waiting only on exhausted 2m (NOT tenpai)
    #   discard 1m -> 34m waiting on 5m (valid tenpai)
    m, p, s, z = Hand.parse("134m123456p11s")
    ankan_2m = Hand.add_meld(0, Hand::MELD_ANKAN, TILE_2M, 0, 0)
    assert_equal "1m", Hand.format_mask(Waits.tenpai_discards_mask(m, p, s, z, ankan_2m))
    assert_equal "1m", Hand.format_mask(Waits.best_discards_mask(m, p, s, z, ankan_2m))

    # 123m 456p 789s 12z + Pon [111z]:
    #   discard 2z -> 1z tanki exhausted by 1z in hand + Pon 1z (NOT tenpai)
    #   discard 1z -> 2z tanki (valid tenpai)
    m, p, s, z = Hand.parse("123m456p789s12z")
    pon_east = Hand.add_meld(0, Hand::MELD_PON, EAST_TILE, 0, 1)
    assert_equal "1z", Hand.format_mask(Waits.tenpai_discards_mask(m, p, s, z, pon_east))

    # 13m 123456p 11s 7z + Ankan [2222m]: no discard achieves a genuine tenpai
    m, p, s, z = Hand.parse("13m123456p11s7z")
    assert_equal 0, Waits.tenpai_discards_mask(m, p, s, z, ankan_2m)
  end

  def test_karaten_empty_wall_from_opponents_remains_tenpai
    # 13m 456p 789s 11122z waiting on 2m, while all 4 copies of 2m are visible in opponents' rivers/melds
    m, p, s, z = Hand.parse("13m456p789s11122z")
    visible_m, = Hand.parse("2222m")
    waits = Waits.waits_mask(m, p, s, z)
    assert_equal "2m", Hand.format_mask(waits)
    assert Waits.tenpai?(m, p, s, z)
    assert_equal 0, Waits.live_tile_count(waits, m, p, s, z, visible_m)
  end
end
