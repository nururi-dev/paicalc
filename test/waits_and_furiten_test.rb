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
    # Pure Nine Gates (Chuuren Poutou) -> waits on all 1m..9m (9*4 - 13 = 23 acceptances)
    m, p, s, z = Hand.parse("1112345678999m")
    waits = Waits.waits_mask(m, p, s, z)
    assert_equal "123456789m", Hand.format_mask(waits)
    assert_equal 9, Waits.popcount(waits)
    assert_equal 23, Waits.acceptances(waits, m, p, s, z)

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

  def test_tenpai_discards_and_effective_tiles
    # 14-tile hand: 23m 456p 789s 11122z + 9p -> the 9p discard leaves tenpai
    m, p, s, z = Hand.parse("23m4569p789s11122z")
    discards = Waits.tenpai_discards_mask(m, p, s, z)
    assert_equal "9p", Hand.format_mask(discards)

    # Iishanten effective_tiles: 123m 459p 78s 11122z -> drawing 3p, 6p, 6s, 9s reaches tenpai
    m, p, s, z = Hand.parse("123m459p78s11122z")
    assert_equal 1, Shanten.calculate(m, p, s, z)
    assert_equal "36p69s", Hand.format_mask(Waits.effective_tiles_mask(m, p, s, z))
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

  def test_four_tile_exhaustion_with_own_closed_quad_and_pon
    # 13m 123456p 11s + own closed quad [2222m]: 2m is completely exhausted -> noten (no wait, cannot ron)
    m, p, s, z = Hand.parse("13m123456p11s")
    closed_quad_2m = Hand.add_meld(0, Hand::MELD_CLOSED_QUAD, TILE_2M, 0, 0)
    assert_equal 0, Waits.waits_mask(m, p, s, z, closed_quad_2m)
    refute Waits.tenpai?(m, p, s, z, closed_quad_2m)
    assert_equal 0, Waits.effective_tiles_mask(m, p, s, z, closed_quad_2m)
    refute Furiten.can_ron?(m, p, s, z, closed_quad_2m, TILE_2M, 0)

    # Plain meld count (1) without packed melds retains backwards-compatible LUT-only behavior
    assert_equal "2m", Hand.format_mask(Waits.waits_mask(m, p, s, z, 1))

    # 2m 123456p 111s + own Pon [222m]: 1 copy in standing tiles + 3 in own Pon = 4 copies -> noten
    m, p, s, z = Hand.parse("2m123456p111s")
    pon_2m = Hand.add_meld(0, Hand::MELD_PON, TILE_2M, 0, 1)
    assert_equal 0, Waits.waits_mask(m, p, s, z, pon_2m)
    refute Waits.tenpai?(m, p, s, z, pon_2m)
    refute Furiten.can_ron?(m, p, s, z, pon_2m, TILE_2M, 0)
  end

  def test_partial_exhaustion_and_multi_meld_combinations
    # 23m 123456p 11s + own closed quad [1111m]: 1m is exhausted, 4m remains a valid wait -> tenpai on 4m only
    m, p, s, z = Hand.parse("23m123456p11s")
    closed_quad_1m = Hand.add_meld(0, Hand::MELD_CLOSED_QUAD, TILE_1M, 0, 0)
    waits = Waits.waits_mask(m, p, s, z, closed_quad_1m)
    assert_equal "4m", Hand.format_mask(waits)
    assert Waits.tenpai?(m, p, s, z, closed_quad_1m)
    refute Furiten.can_ron?(m, p, s, z, closed_quad_1m, TILE_1M, 0)
    assert Furiten.can_ron?(m, p, s, z, closed_quad_1m, TILE_4M, 0)

    # 23m 123456p 11s + own Pon [111m]: only 3 copies of 1m used -> both 1m (1 left) and 4m (4 left) valid
    pon_1m = Hand.add_meld(0, Hand::MELD_PON, TILE_1M, 0, 1)
    waits = Waits.waits_mask(m, p, s, z, pon_1m)
    assert_equal "14m", Hand.format_mask(waits)
    assert Waits.tenpai?(m, p, s, z, pon_1m)
    assert_equal 5, Waits.acceptances(waits, m, p, s, z, 0, 0, 0, 0, pon_1m)

    # 11m 234p 11z + two open Chiis [123m], [123m]: 2 copies of 1m in hand + 2 in chiis = 4 -> 1z wait only
    m, p, s, z = Hand.parse("11m234p11z")
    double_chii = Hand.add_meld(0, Hand::MELD_CHII, TILE_1M, 0, 3)
    double_chii = Hand.add_meld(double_chii, Hand::MELD_CHII, TILE_1M, 0, 3)
    assert_equal "1z", Hand.format_mask(Waits.waits_mask(m, p, s, z, double_chii))
    assert Waits.tenpai?(m, p, s, z, double_chii)

    # Iishanten effective tiles exclude tiles exhausted by own melds
    # (2m excluded from 13m 123456p 19s + closed quad 2222m)
    m, p, s, z = Hand.parse("13m123456p19s")
    closed_quad_2m = Hand.add_meld(0, Hand::MELD_CLOSED_QUAD, TILE_2M, 0, 0)
    assert_equal "19s", Hand.format_mask(Waits.effective_tiles_mask(m, p, s, z, closed_quad_2m))
  end

  def test_tenpai_discards_exclude_exhausted_dead_tenpai
    # 134m 123456p 11s + closed quad [2222m]:
    #   discard 4m -> 13m waiting only on exhausted 2m (NOT tenpai)
    #   discard 1m -> 34m waiting on 5m (valid tenpai)
    m, p, s, z = Hand.parse("134m123456p11s")
    closed_quad_2m = Hand.add_meld(0, Hand::MELD_CLOSED_QUAD, TILE_2M, 0, 0)
    assert_equal "1m", Hand.format_mask(Waits.tenpai_discards_mask(m, p, s, z, closed_quad_2m))
    assert_equal "1m", Hand.format_mask(Waits.best_discards_mask(m, p, s, z, closed_quad_2m))

    # 123m 456p 789s 12z + Pon [111z]:
    #   discard 2z -> 1z tanki exhausted by 1z in hand + Pon 1z (NOT tenpai)
    #   discard 1z -> 2z tanki (valid tenpai)
    m, p, s, z = Hand.parse("123m456p789s12z")
    pon_east = Hand.add_meld(0, Hand::MELD_PON, EAST_TILE, 0, 1)
    assert_equal "1z", Hand.format_mask(Waits.tenpai_discards_mask(m, p, s, z, pon_east))

    # 13m 123456p 11s 7z + closed quad [2222m]: no discard achieves a genuine tenpai
    m, p, s, z = Hand.parse("13m123456p11s7z")
    assert_equal 0, Waits.tenpai_discards_mask(m, p, s, z, closed_quad_2m)
  end

  def test_karaten_empty_wall_from_opponents_remains_tenpai
    # 13m 456p 789s 11122z waiting on 2m, while all 4 copies of 2m are visible in opponents' rivers/melds
    m, p, s, z = Hand.parse("13m456p789s11122z")
    visible_m, = Hand.parse("2222m")
    waits = Waits.waits_mask(m, p, s, z)
    assert_equal "2m", Hand.format_mask(waits)
    assert Waits.tenpai?(m, p, s, z)
    assert_equal 0, Waits.acceptances(waits, m, p, s, z, visible_m)
  end

  def test_empty_suit_effective_tiles_and_special_hand_edge_cases
    # 1111m + 3 fixed melds (required_melds == 1): drawing ANY tile in empty p/s/z (or 2m..9m) reaches tenpai
    m, p, s, z = Hand.parse("1111m")
    assert_equal 1, Shanten.calculate(m, p, s, z, 3)
    effective_tiles = Waits.effective_tiles_mask(m, p, s, z, 3)
    assert_equal 33, Waits.popcount(effective_tiles)
    assert_equal((1 << 34) - 1 - (1 << TILE_1M), effective_tiles)

    # Chiitoitsu with < 7 distinct kinds (1114477m 113355z -> 6 kinds, 6 pairs, shanten = 1):
    # drawing ANY of the 28 unseen tiles (including empty p/s suits) reaches tenpai.
    m, p, s, z = Hand.parse("1114477m113355z")
    assert_equal 1, Shanten.calculate(m, p, s, z)
    assert_equal 28, Waits.popcount(Waits.effective_tiles_mask(m, p, s, z))

    # 4 fixed melds (required_melds == 0): head-only waits & discards
    m, p, s, z = Hand.parse("5m")
    assert_equal "5m", Hand.format_mask(Waits.waits_mask(m, p, s, z, 4))
    assert_equal "5m", Hand.format_mask(Waits.effective_tiles_mask(m, p, s, z, 4))

    m, p, s, z = Hand.parse("55m")
    assert_equal "5m", Hand.format_mask(Waits.tenpai_discards_mask(m, p, s, z, 4))
    assert_equal "5m", Hand.format_mask(Waits.best_discards_mask(m, p, s, z, 4))

    m, p, s, z = Hand.parse("5m6p")
    assert_equal "5m6p", Hand.format_mask(Waits.tenpai_discards_mask(m, p, s, z, 4))

    # Ambiguous Ryanpeikou + Chiitoitsu tenpai: 223344m 4556677p -> 4p (regular & chiitoitsu) + 7p (regular)
    m, p, s, z = Hand.parse("223344m4556677p")
    assert_equal "47p", Hand.format_mask(Waits.waits_mask(m, p, s, z))

    # Chiitoitsu agari 14-tile discard -> every pair tile leaves tenpai
    m, p, s, z = Hand.parse("1199m2288p3377s11z")
    assert_equal "19m28p37s1z", Hand.format_mask(Waits.tenpai_discards_mask(m, p, s, z))
    assert_equal "19m28p37s1z", Hand.format_mask(Waits.best_discards_mask(m, p, s, z))

    # Kokushi agari 14-tile discard -> every orphan tile leaves tenpai
    m, p, s, z = Hand.parse("119m19p19s1234567z")
    assert_equal "19m19p19s1234567z", Hand.format_mask(Waits.tenpai_discards_mask(m, p, s, z))
    assert_equal "19m19p19s1234567z", Hand.format_mask(Waits.best_discards_mask(m, p, s, z))
  end

  def test_partial_convolution_matches_bruteforce_shanten_on_random_hands
    rng = Random.new(2026_1206)

    200.times do |trial|
      meld_count = trial % 5
      drawn_hand = trial.odd?
      closed_size = (3 * (4 - meld_count)) + (drawn_hand ? 2 : 1)
      tile_limit = (trial % 3).zero? ? 12 : Hand::TILE_KIND_COUNT
      m, p, s, z = random_hand(rng, closed_size, tile_limit)

      if drawn_hand
        assert_equal bruteforce_discards_for_target(m, p, s, z, meld_count, 0),
                     Waits.tenpai_discards_mask(m, p, s, z, meld_count),
                     "tenpai_discards mismatch on trial #{trial} (#{Hand.format(m, p, s, z)}, melds=#{meld_count})"
        current = Shanten.calculate(m, p, s, z, meld_count)
        target = current.negative? ? 0 : current
        assert_equal bruteforce_discards_for_target(m, p, s, z, meld_count, target),
                     Waits.best_discards_mask(m, p, s, z, meld_count),
                     "best_discards mismatch on trial #{trial} (#{Hand.format(m, p, s, z)}, melds=#{meld_count})"
      else
        assert_equal bruteforce_waits(m, p, s, z, meld_count),
                     Waits.waits_mask(m, p, s, z, meld_count),
                     "waits_mask mismatch on trial #{trial} (#{Hand.format(m, p, s, z)}, melds=#{meld_count})"
        assert_equal bruteforce_effective_tiles(m, p, s, z, meld_count),
                     Waits.effective_tiles_mask(m, p, s, z, meld_count),
                     "effective_tiles_mask mismatch on trial #{trial} (#{Hand.format(m, p, s, z)}, melds=#{meld_count})"
      end
    end
  end

  private

  def random_hand(rng, closed_size, tile_limit)
    counts = Array.new(Hand::TILE_KIND_COUNT, 0)
    picked = 0
    while picked < closed_size
      tile = rng.rand(tile_limit)
      next unless counts[tile] < 4

      counts[tile] += 1
      picked += 1
    end
    m = p = s = z = 0
    9.times { |r| counts[r].times { m = Hand.add_tile(m, r) } }
    9.times { |r| counts[9 + r].times { p = Hand.add_tile(p, r) } }
    9.times { |r| counts[18 + r].times { s = Hand.add_tile(s, r) } }
    7.times { |r| counts[27 + r].times { z = Hand.add_tile(z, r) } }
    [m, p, s, z]
  end

  def bruteforce_waits(m, p, s, z, meld_count)
    return 0 unless Shanten.calculate(m, p, s, z, meld_count).zero?

    bruteforce_add_for_target(m, p, s, z, meld_count, -1)
  end

  def bruteforce_effective_tiles(m, p, s, z, meld_count)
    current = Shanten.calculate(m, p, s, z, meld_count)
    return 0 if current.negative?

    bruteforce_add_for_target(m, p, s, z, meld_count, current - 1)
  end

  def bruteforce_add_for_target(m, p, s, z, meld_count, target)
    mask = 0
    34.times do |tile_id|
      next if Hand.tile_count_by_id(m, p, s, z, tile_id) >= 4

      nm, np, ns, nz = add_tile_to_hand(m, p, s, z, tile_id)
      mask |= (1 << tile_id) if Shanten.calculate(nm, np, ns, nz, meld_count) == target
    end
    mask
  end

  def bruteforce_discards_for_target(m, p, s, z, meld_count, target)
    mask = 0
    34.times do |tile_id|
      next if Hand.tile_count_by_id(m, p, s, z, tile_id).zero?

      nm, np, ns, nz = remove_tile_from_hand(m, p, s, z, tile_id)
      mask |= (1 << tile_id) if Shanten.calculate(nm, np, ns, nz, meld_count) == target
    end
    mask
  end

  def add_tile_to_hand(m, p, s, z, tile_id)
    if tile_id < 9
      [Hand.add_tile(m, tile_id), p, s, z]
    elsif tile_id < 18
      [m, Hand.add_tile(p, tile_id - 9), s, z]
    elsif tile_id < 27
      [m, p, Hand.add_tile(s, tile_id - 18), z]
    else
      [m, p, s, Hand.add_tile(z, tile_id - 27)]
    end
  end

  def remove_tile_from_hand(m, p, s, z, tile_id)
    if tile_id < 9
      [Hand.remove_tile(m, tile_id), p, s, z]
    elsif tile_id < 18
      [m, Hand.remove_tile(p, tile_id - 9), s, z]
    elsif tile_id < 27
      [m, p, Hand.remove_tile(s, tile_id - 18), z]
    else
      [m, p, s, Hand.remove_tile(z, tile_id - 27)]
    end
  end
end
