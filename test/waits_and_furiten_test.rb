# frozen_string_literal: true

require_relative "test_helper"

class WaitsAndFuritenTest < Minitest::Test
  include PaiCalc

  def test_basic_waits
    # Ryanmen wait on 1m, 4m
    manzu, pinzu, souzu, zihai = Hand.parse("23m456p789s11122z")
    waits = Waits.waits_mask(manzu:, pinzu:, souzu:, zihai:)
    assert_equal "14m", Tile.format_mask(waits)
    assert_equal 2, Waits.popcount(waits)
    assert Waits.tenpai?(manzu:, pinzu:, souzu:, zihai:)

    # Shanpon wait on 1z, 2z
    manzu, pinzu, souzu, zihai = Hand.parse("123m456p789s1122z")
    assert_equal "12z", Tile.format_mask(Waits.waits_mask(manzu:, pinzu:, souzu:, zihai:))
    assert Waits.tenpai?(manzu:, pinzu:, souzu:, zihai:)

    # Non-tenpai returns 0
    manzu, pinzu, souzu, zihai = Hand.parse("135m246p789s1234z")
    assert_equal 0, Waits.waits_mask(manzu:, pinzu:, souzu:, zihai:)
    refute Waits.tenpai?(manzu:, pinzu:, souzu:, zihai:)
  end

  def test_complex_multi_waits
    # Pure Nine Gates (Chuuren Poutou) -> waits on all 1m..9m (9*4 - 13 = 23 acceptances)
    manzu, pinzu, souzu, zihai = Hand.parse("1112345678999m")
    waits = Waits.waits_mask(manzu:, pinzu:, souzu:, zihai:)
    assert_equal "123456789m", Tile.format_mask(waits)
    assert_equal 9, Waits.popcount(waits)
    assert_equal 23, Waits.acceptances(mask: waits, manzu:, pinzu:, souzu:, zihai:)

    # Kokushi 13-way wait
    manzu, pinzu, souzu, zihai = Hand.parse("19m19p19s1234567z")
    waits = Waits.waits_mask(manzu:, pinzu:, souzu:, zihai:)
    assert_equal "19m19p19s1234567z", Tile.format_mask(waits)
    assert_equal 13, Waits.popcount(waits)

    # 3-way nobetan / sanmenchan: 2345678m (234+567+8, 2+345+678, 234+5+678) -> waits on 258m
    manzu, pinzu, souzu, zihai = Hand.parse("2345678m111p999s")
    assert_equal "258m", Tile.format_mask(Waits.waits_mask(manzu:, pinzu:, souzu:, zihai:))

    # 4-of-a-kind wait exclusion: 111123m 456p 789s 5z
    # -> waiting on 5z only (NOT 1m or 4m; 111m + 123m + 5z -> 5z tanki)
    manzu, pinzu, souzu, zihai = Hand.parse("111123m456p789s5z")
    assert_equal "5z", Tile.format_mask(Waits.waits_mask(manzu:, pinzu:, souzu:, zihai:))

    # 11112m 456p 789s 55z -> 111m + 12m waiting on 3m only (no 5th 1m)
    manzu, pinzu, souzu, zihai = Hand.parse("11112m456p789s55z")
    assert_equal "3m", Tile.format_mask(Waits.waits_mask(manzu:, pinzu:, souzu:, zihai:))
  end

  def test_tenpai_discards_and_effective_tiles
    # 14-tile hand: 23m 456p 789s 11122z + 9p -> the 9p discard leaves tenpai
    manzu, pinzu, souzu, zihai = Hand.parse("23m4569p789s11122z")
    discards = Waits.tenpai_discards_mask(manzu:, pinzu:, souzu:, zihai:)
    assert_equal "9p", Tile.format_mask(discards)

    # Iishanten effective_tiles: 123m 459p 78s 11122z -> drawing 3p, 6p, 6s, 9s reaches tenpai
    manzu, pinzu, souzu, zihai = Hand.parse("123m459p78s11122z")
    assert_equal 1, Shanten.calculate(manzu:, pinzu:, souzu:, zihai:)
    assert_equal "36p69s", Tile.format_mask(Waits.effective_tiles_mask(manzu:, pinzu:, souzu:, zihai:))
  end

  def test_agari_hand_queries_do_not_depend_on_suits
    agari_and_chiitoitsu_tenpai = "667788p122334s55z"

    { "123456m123789s11z" => "123456m123789s1z",
      "123456p123789s11z" => "123456p123789s1z",
      "123456m123789p11z" => "123456m123789p1z",
      "123456789p11122z" => "123456789p12z",
      agari_and_chiitoitsu_tenpai => "678p1234s5z" }.each do |text, expected_discards|
      manzu, pinzu, souzu, zihai = Hand.parse(text)
      assert_equal Shanten::AGARI, Shanten.calculate(manzu:, pinzu:, souzu:, zihai:), text
      assert_equal expected_discards, Tile.format_mask(Waits.best_discards_mask(manzu:, pinzu:, souzu:, zihai:)), text
      assert_equal expected_discards, Tile.format_mask(Waits.tenpai_discards_mask(manzu:, pinzu:, souzu:, zihai:)), text
      assert_equal 0, Waits.effective_tiles_mask(manzu:, pinzu:, souzu:, zihai:), text
      assert_equal 0, Waits.waits_mask(manzu:, pinzu:, souzu:, zihai:), text
      refute Waits.tenpai?(manzu:, pinzu:, souzu:, zihai:), text
    end
  end

  def test_furiten_rules
    # Hand waiting on 1m and 4m
    manzu, pinzu, souzu, zihai = Hand.parse("23m456p789s11122z")
    waits = Waits.waits_mask(manzu:, pinzu:, souzu:, zihai:)
    assert_equal((1 << Tile::M1) | (1 << Tile::M4), waits)

    # Clean river: not furiten, can ron on 1m or 4m, cannot ron on 2m
    assert_equal 0, Furiten::EMPTY_RIVER
    discards = Furiten.record_tile(tile_id: Tile::M9)
    refute Furiten.furiten?(waits_mask: waits, discards_mask: discards)
    assert_equal Furiten::REASON_NONE, Furiten.reason(waits_mask: waits, discards_mask: discards)
    assert Furiten.can_ron?(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M1, discards_mask: discards)
    assert Furiten.can_ron?(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M4, discards_mask: discards)
    refute Furiten.can_ron?(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M2, discards_mask: discards)

    # 1. Discard furiten (previously discarded 1m -> cannot ron even on 4m)
    discards_with_1m = Furiten.record_tile(river_mask: discards, tile_id: Tile::M1)
    assert Furiten.discard_furiten?(waits, discards_with_1m)
    assert Furiten.furiten?(waits_mask: waits, discards_mask: discards_with_1m)
    assert_equal Furiten::REASON_DISCARD, Furiten.reason(waits_mask: waits, discards_mask: discards_with_1m)
    refute Furiten.can_ron?(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M4, discards_mask: discards_with_1m)

    # 2. Temporary (same-turn) furiten (opponent dropped 4m and we passed -> cannot ron 1m this turn)
    turn_river = Furiten.record_tile(tile_id: Tile::M4)
    assert Furiten.temporary_furiten?(waits, turn_river)
    assert Furiten.furiten?(waits_mask: waits, discards_mask: discards, turn_river_mask: turn_river)
    assert_equal Furiten::REASON_TEMPORARY,
                 Furiten.reason(waits_mask: waits, discards_mask: discards, turn_river_mask: turn_river)
    refute Furiten.can_ron?(
      manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M1, discards_mask: discards, turn_river_mask: turn_river
    )

    # 3. Post-Riichi furiten
    post_riichi_river = Furiten.record_tile(tile_id: Tile::M1)
    assert Furiten.riichi_furiten?(waits, post_riichi_river)
    expected_reasons = Furiten::REASON_TEMPORARY | Furiten::REASON_RIICHI
    assert_equal expected_reasons,
                 Furiten.reason(
                   waits_mask: waits, discards_mask: discards,
                   turn_river_mask: turn_river, post_riichi_river_mask: post_riichi_river
                 )
    refute Furiten.can_ron?(
      manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M4,
      discards_mask: discards, post_riichi_river_mask: post_riichi_river
    )
  end

  def test_four_tile_exhaustion_with_own_closed_quad_and_pon
    # 13m 123456p 11s + own closed quad [2222m]: 2m is completely exhausted -> noten (no wait, cannot ron)
    manzu, pinzu, souzu, zihai = Hand.parse("13m123456p11s")
    closed_quad_2m = Hand.add_meld(type: Hand::MELD_CLOSED_QUAD, base_tile: Tile::M2)
    assert_equal 0, Waits.waits_mask(manzu:, pinzu:, souzu:, zihai:, fixed_melds: closed_quad_2m)
    refute Waits.tenpai?(manzu:, pinzu:, souzu:, zihai:, fixed_melds: closed_quad_2m)
    assert_equal 0, Waits.effective_tiles_mask(manzu:, pinzu:, souzu:, zihai:, fixed_melds: closed_quad_2m)
    refute Furiten.can_ron?(
      manzu:, pinzu:, souzu:, zihai:, fixed_melds: closed_quad_2m, win_tile: Tile::M2, discards_mask: Furiten::EMPTY_RIVER
    )

    # The number of melds does not say that they hold all four 2m, so 2m stays a wait
    assert_equal "2m", Tile.format_mask(Waits.waits_mask(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count: 1))
    assert Furiten.can_ron?(
      manzu:, pinzu:, souzu:, zihai:, fixed_meld_count: 1, win_tile: Tile::M2, discards_mask: Furiten::EMPTY_RIVER
    )

    # 2m 123456p 111s + own Pon [222m]: 1 copy in standing tiles + 3 in own Pon = 4 copies -> noten
    manzu, pinzu, souzu, zihai = Hand.parse("2m123456p111s")
    pon_2m = Hand.add_meld(type: Hand::MELD_PON, base_tile: Tile::M2, from_seat: Hand::SEAT_SHIMOCHA)
    assert_equal 0, Waits.waits_mask(manzu:, pinzu:, souzu:, zihai:, fixed_melds: pon_2m)
    refute Waits.tenpai?(manzu:, pinzu:, souzu:, zihai:, fixed_melds: pon_2m)
    refute Furiten.can_ron?(manzu:, pinzu:, souzu:, zihai:, fixed_melds: pon_2m, win_tile: Tile::M2, discards_mask: Furiten::EMPTY_RIVER)
  end

  def test_fixed_melds_and_their_count_cannot_be_passed_together
    manzu, pinzu, souzu, zihai = Hand.parse("234m456p678s5s")
    pon = Hand.add_meld(type: Hand::MELD_PON, base_tile: Tile::WHITE_DRAGON)

    [1, 2].each do |fixed_meld_count|
      arguments = { manzu:, pinzu:, souzu:, zihai:, fixed_melds: pon, fixed_meld_count: }
      %i[waits_mask tenpai? effective_tiles_mask tenpai_discards_mask best_discards_mask].each do |query|
        error = assert_raises(ArgumentError, query.to_s) { Waits.public_send(query, **arguments) }
        assert_includes error.message, "not both"
      end
      error =
        assert_raises(ArgumentError) do
          Furiten.can_ron?(**arguments, win_tile: Tile::S5, discards_mask: Furiten::EMPTY_RIVER)
        end
      assert_includes error.message, "not both"
    end
  end

  def test_partial_exhaustion_and_multi_meld_combinations
    # 23m 123456p 11s + own closed quad [1111m]: 1m is exhausted, 4m remains a valid wait -> tenpai on 4m only
    manzu, pinzu, souzu, zihai = Hand.parse("23m123456p11s")
    closed_quad_1m = Hand.add_meld(type: Hand::MELD_CLOSED_QUAD, base_tile: Tile::M1)
    waits = Waits.waits_mask(manzu:, pinzu:, souzu:, zihai:, fixed_melds: closed_quad_1m)
    assert_equal "4m", Tile.format_mask(waits)
    assert Waits.tenpai?(manzu:, pinzu:, souzu:, zihai:, fixed_melds: closed_quad_1m)
    refute Furiten.can_ron?(
      manzu:, pinzu:, souzu:, zihai:, fixed_melds: closed_quad_1m, win_tile: Tile::M1, discards_mask: Furiten::EMPTY_RIVER
    )
    assert Furiten.can_ron?(
      manzu:, pinzu:, souzu:, zihai:, fixed_melds: closed_quad_1m, win_tile: Tile::M4, discards_mask: Furiten::EMPTY_RIVER
    )

    # 23m 123456p 11s + own Pon [111m]: only 3 copies of 1m used -> both 1m (1 left) and 4m (4 left) valid
    pon_1m = Hand.add_meld(type: Hand::MELD_PON, base_tile: Tile::M1, from_seat: Hand::SEAT_SHIMOCHA)
    waits = Waits.waits_mask(manzu:, pinzu:, souzu:, zihai:, fixed_melds: pon_1m)
    assert_equal "14m", Tile.format_mask(waits)
    assert Waits.tenpai?(manzu:, pinzu:, souzu:, zihai:, fixed_melds: pon_1m)
    assert_equal 5, Waits.acceptances(mask: waits, manzu:, pinzu:, souzu:, zihai:, fixed_melds: pon_1m)

    # 11m 234p 11z + two open Chiis [123m], [123m]: 2 copies of 1m in hand + 2 in chiis = 4 -> 1z wait only
    manzu, pinzu, souzu, zihai = Hand.parse("11m234p11z")
    double_chii = Hand.add_meld(type: Hand::MELD_CHII, base_tile: Tile::M1, from_seat: Hand::SEAT_KAMICHA)
    double_chii = Hand.add_meld(fixed_melds: double_chii, type: Hand::MELD_CHII, base_tile: Tile::M1, from_seat: Hand::SEAT_KAMICHA)
    assert_equal "1z", Tile.format_mask(Waits.waits_mask(manzu:, pinzu:, souzu:, zihai:, fixed_melds: double_chii))
    assert Waits.tenpai?(manzu:, pinzu:, souzu:, zihai:, fixed_melds: double_chii)

    # Iishanten effective tiles exclude tiles exhausted by own melds
    # (2m excluded from 13m 123456p 19s + closed quad 2222m)
    manzu, pinzu, souzu, zihai = Hand.parse("13m123456p19s")
    closed_quad_2m = Hand.add_meld(type: Hand::MELD_CLOSED_QUAD, base_tile: Tile::M2)
    effective_tiles = Waits.effective_tiles_mask(manzu:, pinzu:, souzu:, zihai:, fixed_melds: closed_quad_2m)
    assert_equal "19s", Tile.format_mask(effective_tiles)
  end

  def test_tenpai_discards_exclude_exhausted_dead_tenpai
    # 134m 123456p 11s + closed quad [2222m]:
    #   discard 4m -> 13m waiting only on exhausted 2m (NOT tenpai)
    #   discard 1m -> 34m waiting on 5m (valid tenpai)
    manzu, pinzu, souzu, zihai = Hand.parse("134m123456p11s")
    closed_quad_2m = Hand.add_meld(type: Hand::MELD_CLOSED_QUAD, base_tile: Tile::M2)
    tenpai_discards = Waits.tenpai_discards_mask(manzu:, pinzu:, souzu:, zihai:, fixed_melds: closed_quad_2m)
    assert_equal "1m", Tile.format_mask(tenpai_discards)
    best_discards = Waits.best_discards_mask(manzu:, pinzu:, souzu:, zihai:, fixed_melds: closed_quad_2m)
    assert_equal "1m", Tile.format_mask(best_discards)

    # 123m 456p 789s 12z + Pon [111z]:
    #   discard 2z -> 1z tanki exhausted by 1z in hand + Pon 1z (NOT tenpai)
    #   discard 1z -> 2z tanki (valid tenpai)
    manzu, pinzu, souzu, zihai = Hand.parse("123m456p789s12z")
    pon_east = Hand.add_meld(type: Hand::MELD_PON, base_tile: Tile::EAST, from_seat: Hand::SEAT_SHIMOCHA)
    tenpai_discards = Waits.tenpai_discards_mask(manzu:, pinzu:, souzu:, zihai:, fixed_melds: pon_east)
    assert_equal "1z", Tile.format_mask(tenpai_discards)

    # 13m 123456p 11s 7z + closed quad [2222m]: no discard achieves a genuine tenpai
    manzu, pinzu, souzu, zihai = Hand.parse("13m123456p11s7z")
    assert_equal 0, Waits.tenpai_discards_mask(manzu:, pinzu:, souzu:, zihai:, fixed_melds: closed_quad_2m)
  end

  def test_karaten_empty_wall_from_opponents_remains_tenpai
    # 13m 456p 789s 11122z waiting on 2m, while all 4 copies of 2m are visible in opponents' rivers/melds
    manzu, pinzu, souzu, zihai = Hand.parse("13m456p789s11122z")
    visible_manzu, = Hand.parse("2222m")
    waits = Waits.waits_mask(manzu:, pinzu:, souzu:, zihai:)
    assert_equal "2m", Tile.format_mask(waits)
    assert Waits.tenpai?(manzu:, pinzu:, souzu:, zihai:)
    assert_equal 0, Waits.acceptances(mask: waits, manzu:, pinzu:, souzu:, zihai:, visible_manzu:)
  end

  def test_empty_suit_effective_tiles_and_special_hand_edge_cases
    # 1111m + 3 fixed melds (required_melds == 1): drawing ANY tile in empty p/s/z (or 2m..9m) reaches tenpai
    manzu, pinzu, souzu, zihai = Hand.parse("1111m")
    assert_equal 1, Shanten.calculate(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count: 3)
    effective_tiles = Waits.effective_tiles_mask(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count: 3)
    assert_equal 33, Waits.popcount(effective_tiles)
    assert_equal((1 << 34) - 1 - (1 << Tile::M1), effective_tiles)

    # Chiitoitsu with < 7 distinct kinds (1114477m 113355z -> 6 kinds, 6 pairs, shanten = 1):
    # drawing ANY of the 28 unseen tiles (including empty p/s suits) reaches tenpai.
    manzu, pinzu, souzu, zihai = Hand.parse("1114477m113355z")
    assert_equal 1, Shanten.calculate(manzu:, pinzu:, souzu:, zihai:)
    assert_equal 28, Waits.popcount(Waits.effective_tiles_mask(manzu:, pinzu:, souzu:, zihai:))

    # 4 fixed melds (required_melds == 0): head-only waits & discards
    manzu, pinzu, souzu, zihai = Hand.parse("5m")
    assert_equal "5m", Tile.format_mask(Waits.waits_mask(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count: 4))
    assert_equal "5m", Tile.format_mask(Waits.effective_tiles_mask(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count: 4))

    manzu, pinzu, souzu, zihai = Hand.parse("55m")
    assert_equal "5m", Tile.format_mask(Waits.tenpai_discards_mask(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count: 4))
    assert_equal "5m", Tile.format_mask(Waits.best_discards_mask(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count: 4))

    manzu, pinzu, souzu, zihai = Hand.parse("5m6p")
    tenpai_discards = Waits.tenpai_discards_mask(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count: 4)
    assert_equal "5m6p", Tile.format_mask(tenpai_discards)

    # Ambiguous Ryanpeikou + Chiitoitsu tenpai: 223344m 4556677p -> 4p (regular & chiitoitsu) + 7p (regular)
    manzu, pinzu, souzu, zihai = Hand.parse("223344m4556677p")
    assert_equal "47p", Tile.format_mask(Waits.waits_mask(manzu:, pinzu:, souzu:, zihai:))

    # Chiitoitsu agari 14-tile discard -> every pair tile leaves tenpai
    manzu, pinzu, souzu, zihai = Hand.parse("1199m2288p3377s11z")
    assert_equal "19m28p37s1z", Tile.format_mask(Waits.tenpai_discards_mask(manzu:, pinzu:, souzu:, zihai:))
    assert_equal "19m28p37s1z", Tile.format_mask(Waits.best_discards_mask(manzu:, pinzu:, souzu:, zihai:))

    # Kokushi agari 14-tile discard -> every orphan tile leaves tenpai
    manzu, pinzu, souzu, zihai = Hand.parse("119m19p19s1234567z")
    assert_equal "19m19p19s1234567z", Tile.format_mask(Waits.tenpai_discards_mask(manzu:, pinzu:, souzu:, zihai:))
    assert_equal "19m19p19s1234567z", Tile.format_mask(Waits.best_discards_mask(manzu:, pinzu:, souzu:, zihai:))
  end

  def test_partial_convolution_matches_bruteforce_shanten_on_random_hands
    rng = Random.new(2026_1206)

    200.times do |trial|
      fixed_meld_count = trial % 5
      drawn_hand = trial.odd?
      closed_size = (3 * (4 - fixed_meld_count)) + (drawn_hand ? 2 : 1)
      tile_limit = (trial % 3).zero? ? 12 : Tile::TILE_KIND_COUNT
      manzu, pinzu, souzu, zihai = random_hand(rng, closed_size:, tile_limit:)
      formatted = Hand.format(manzu:, pinzu:, souzu:, zihai:)

      if drawn_hand
        assert_equal bruteforce_discards_for_target(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count:, target: 0),
                     Waits.tenpai_discards_mask(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count:),
                     "tenpai_discards mismatch on trial #{trial} (#{formatted}, melds=#{fixed_meld_count})"
        current = Shanten.calculate(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count:)
        target = current.negative? ? 0 : current
        assert_equal bruteforce_discards_for_target(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count:, target:),
                     Waits.best_discards_mask(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count:),
                     "best_discards mismatch on trial #{trial} (#{formatted}, melds=#{fixed_meld_count})"
      else
        assert_equal bruteforce_waits(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count:),
                     Waits.waits_mask(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count:),
                     "waits_mask mismatch on trial #{trial} (#{formatted}, melds=#{fixed_meld_count})"
        assert_equal bruteforce_effective_tiles(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count:),
                     Waits.effective_tiles_mask(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count:),
                     "effective_tiles_mask mismatch on trial #{trial} (#{formatted}, melds=#{fixed_meld_count})"
      end
    end
  end

  def test_waits_match_bruteforce_shanten_on_random_tenpai_hands
    rng = Random.new(2027_0102)

    500.times do |trial|
      fixed_meld_count = trial % 5
      manzu, pinzu, souzu, zihai, fixed_melds = random_tenpai_hand(rng, fixed_meld_count)

      [{ fixed_meld_count: }, { fixed_melds: }].each do |melds_keyword|
        message = "trial #{trial} (#{Hand.format(manzu:, pinzu:, souzu:, zihai:)}, #{melds_keyword})"
        expected = bruteforce_waits(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count:)
        known_melds = melds_keyword.fetch(:fixed_melds, 0)
        expected &= ~exhausted_by_melds(manzu:, pinzu:, souzu:, zihai:, fixed_melds: known_melds)

        refute_equal 0, expected, message
        assert_equal expected, Waits.waits_mask(manzu:, pinzu:, souzu:, zihai:, **melds_keyword), message
        assert_equal expected, Waits.effective_tiles_mask(manzu:, pinzu:, souzu:, zihai:, **melds_keyword), message
      end
    end
  end

  def test_discards_match_bruteforce_waits_on_random_tenpai_hands
    rng = Random.new(2027_0108)

    500.times do |trial|
      fixed_meld_count = trial % 5
      manzu, pinzu, souzu, zihai, fixed_melds = random_tenpai_hand(rng, fixed_meld_count)
      drawn_tile = random_live_tile(rng, manzu:, pinzu:, souzu:, zihai:, fixed_melds:)
      manzu, pinzu, souzu, zihai = add_tile_to_hand(manzu:, pinzu:, souzu:, zihai:, tile_id: drawn_tile)

      [{ fixed_meld_count: }, { fixed_melds: }].each do |melds_keyword|
        message = "trial #{trial} (#{Hand.format(manzu:, pinzu:, souzu:, zihai:)}, #{melds_keyword})"
        known_melds = melds_keyword.fetch(:fixed_melds, 0)
        expected = bruteforce_tenpai_discards(
          manzu:, pinzu:, souzu:, zihai:, fixed_meld_count:, fixed_melds: known_melds
        )

        refute_equal 0, expected & (1 << drawn_tile), message
        assert_equal expected, Waits.tenpai_discards_mask(manzu:, pinzu:, souzu:, zihai:, **melds_keyword), message
        assert_equal expected, Waits.best_discards_mask(manzu:, pinzu:, souzu:, zihai:, **melds_keyword), message
      end
    end
  end

  def test_popcount_covers_48_bits
    assert_equal 0, Waits.popcount(0)
    assert_equal 48, Waits.popcount(0xFFFF_FFFF_FFFF)

    48.times do |bit|
      assert_equal 1, Waits.popcount(1 << bit), "bit #{bit}"
      assert_equal bit + 1, Waits.popcount((1 << (bit + 1)) - 1), "lowest #{bit + 1} bits"
    end
  end

  private

  # A complete regular hand from a random set of suits, minus one of its closed tiles,
  # with `fixed_meld_count` of its melds packed.
  def random_tenpai_hand(rng, fixed_meld_count)
    suits = [0, 1, 2, 3].sample(rng.rand(1..4), random: rng)
    loop do
      melds = Array.new(4) { random_meld(rng, suits.sample(random: rng)) }
      head = random_tile(rng, suits.sample(random: rng))
      next if [head, head, *melds.flat_map(&:last)].tally.values.max > 4

      closed = [head, head, *melds.drop(fixed_meld_count).flat_map(&:last)]
      closed.delete_at(rng.rand(closed.size))
      fixed_melds =
        melds.take(fixed_meld_count).reduce(0) do |packed, (type, tiles)|
          Hand.add_meld(fixed_melds: packed, type:, base_tile: tiles.first)
        end
      hand =
        closed.reduce([0, 0, 0, 0]) do |(manzu, pinzu, souzu, zihai), tile_id|
          add_tile_to_hand(manzu:, pinzu:, souzu:, zihai:, tile_id:)
        end
      return [*hand, fixed_melds]
    end
  end

  def random_meld(rng, suit)
    if suit < 3 && rng.rand(3).positive?
      start = (suit * 9) + rng.rand(7)
      [Hand::MELD_CHII, [start, start + 1, start + 2]]
    else
      [Hand::MELD_PON, [random_tile(rng, suit)] * 3]
    end
  end

  def random_tile(rng, suit) = (suit * 9) + rng.rand((suit == 3) ? 7 : 9)

  def random_live_tile(rng, manzu:, pinzu:, souzu:, zihai:, fixed_melds:)
    live_tiles =
      34.times.select do |tile_id|
        standing_copies = Hand.tile_count_by_id(manzu:, pinzu:, souzu:, zihai:, tile_id:)
        (standing_copies + Hand.meld_tile_count(fixed_melds, tile_id)) < 4
      end
    live_tiles.sample(random: rng)
  end

  def bruteforce_tenpai_discards(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count:, fixed_melds:)
    34.times.sum do |tile_id|
      next 0 if Hand.tile_count_by_id(manzu:, pinzu:, souzu:, zihai:, tile_id:).zero?

      kept_manzu, kept_pinzu, kept_souzu, kept_zihai = remove_tile_from_hand(manzu:, pinzu:, souzu:, zihai:, tile_id:)
      kept = { manzu: kept_manzu, pinzu: kept_pinzu, souzu: kept_souzu, zihai: kept_zihai }
      live_waits = bruteforce_waits(**kept, fixed_meld_count:) & ~exhausted_by_melds(**kept, fixed_melds:)
      live_waits.zero? ? 0 : (1 << tile_id)
    end
  end

  def exhausted_by_melds(manzu:, pinzu:, souzu:, zihai:, fixed_melds:)
    return 0 if fixed_melds.zero?

    34.times.sum do |tile_id|
      standing_copies = Hand.tile_count_by_id(manzu:, pinzu:, souzu:, zihai:, tile_id:)
      (standing_copies + Hand.meld_tile_count(fixed_melds, tile_id) >= 4) ? (1 << tile_id) : 0
    end
  end

  def random_hand(rng, closed_size:, tile_limit:)
    counts = Array.new(Tile::TILE_KIND_COUNT, 0)
    picked = 0
    while picked < closed_size
      tile = rng.rand(tile_limit)
      next unless counts[tile] < 4

      counts[tile] += 1
      picked += 1
    end
    manzu = pinzu = souzu = zihai = 0
    9.times { |r| counts[r].times { manzu = Hand.add_tile(manzu, r) } }
    9.times { |r| counts[9 + r].times { pinzu = Hand.add_tile(pinzu, r) } }
    9.times { |r| counts[18 + r].times { souzu = Hand.add_tile(souzu, r) } }
    7.times { |r| counts[27 + r].times { zihai = Hand.add_tile(zihai, r) } }
    [manzu, pinzu, souzu, zihai]
  end

  def bruteforce_waits(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count:)
    return 0 unless Shanten.calculate(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count:).zero?

    bruteforce_add_for_target(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count:, target: -1)
  end

  def bruteforce_effective_tiles(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count:)
    current = Shanten.calculate(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count:)
    return 0 if current.negative?

    bruteforce_add_for_target(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count:, target: current - 1)
  end

  def bruteforce_add_for_target(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count:, target:)
    mask = 0
    34.times do |tile_id|
      next if Hand.tile_count_by_id(manzu:, pinzu:, souzu:, zihai:, tile_id:) >= 4

      next_manzu, next_pinzu, next_souzu, next_zihai = add_tile_to_hand(manzu:, pinzu:, souzu:, zihai:, tile_id:)
      shanten = Shanten.calculate(
        manzu: next_manzu, pinzu: next_pinzu, souzu: next_souzu, zihai: next_zihai, fixed_meld_count:
      )
      mask |= (1 << tile_id) if shanten == target
    end
    mask
  end

  def bruteforce_discards_for_target(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count:, target:)
    mask = 0
    34.times do |tile_id|
      next if Hand.tile_count_by_id(manzu:, pinzu:, souzu:, zihai:, tile_id:).zero?

      next_manzu, next_pinzu, next_souzu, next_zihai = remove_tile_from_hand(manzu:, pinzu:, souzu:, zihai:, tile_id:)
      shanten = Shanten.calculate(
        manzu: next_manzu, pinzu: next_pinzu, souzu: next_souzu, zihai: next_zihai, fixed_meld_count:
      )
      mask |= (1 << tile_id) if shanten == target
    end
    mask
  end

  def add_tile_to_hand(manzu:, pinzu:, souzu:, zihai:, tile_id:)
    if tile_id < 9
      [Hand.add_tile(manzu, tile_id), pinzu, souzu, zihai]
    elsif tile_id < 18
      [manzu, Hand.add_tile(pinzu, tile_id - 9), souzu, zihai]
    elsif tile_id < 27
      [manzu, pinzu, Hand.add_tile(souzu, tile_id - 18), zihai]
    else
      [manzu, pinzu, souzu, Hand.add_tile(zihai, tile_id - 27)]
    end
  end

  def remove_tile_from_hand(manzu:, pinzu:, souzu:, zihai:, tile_id:)
    if tile_id < 9
      [Hand.remove_tile(manzu, tile_id), pinzu, souzu, zihai]
    elsif tile_id < 18
      [manzu, Hand.remove_tile(pinzu, tile_id - 9), souzu, zihai]
    elsif tile_id < 27
      [manzu, pinzu, Hand.remove_tile(souzu, tile_id - 18), zihai]
    else
      [manzu, pinzu, souzu, Hand.remove_tile(zihai, tile_id - 27)]
    end
  end
end
