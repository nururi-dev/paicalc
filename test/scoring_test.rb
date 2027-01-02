# frozen_string_literal: true

require_relative "test_helper"

class ScoringTest < Minitest::Test
  include PaiCalc

  def test_wind_constants
    assert_equal 0, Scoring::WIND_EAST
    assert_equal 1, Scoring::WIND_SOUTH
    assert_equal 2, Scoring::WIND_WEST
    assert_equal 3, Scoring::WIND_NORTH
  end

  def test_pinfu_tsumo_and_ron
    # 234m 567m 234p 678s 55s winning on 4m (ryanmen) -> Pinfu + Tsumo + Tanyao (3 han 20 fu)
    manzu, pinzu, souzu, zihai = Hand.parse("234567m234p55678s")
    tsumo_context = Scoring.pack_context(
      win_conditions: Scoring::CONTEXT_TSUMO, round_wind: Scoring::WIND_EAST, seat_wind: Scoring::WIND_SOUTH
    )
    result = Scoring.evaluate(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M4, context: tsumo_context)
    assert_equal 3, Scoring.han(result)
    assert_equal 20, Scoring.fu(result)
    assert_equal 1300, Scoring.dealer_pay(result)
    assert_equal 700, Scoring.non_dealer_pay(result)
    assert_equal 2700, Scoring.total_points(result)
    expected_yaku = Scoring::YAKU_PINFU | Scoring::YAKU_MENZEN_TSUMO | Scoring::YAKU_TANYAO
    assert_equal expected_yaku,
                 Scoring.yaku_mask(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M4, context: tsumo_context)

    # Pure Pinfu + Tsumo (no Tanyao because of 123m): 2 han 20 fu -> 400 / 700, total 1500
    manzu, pinzu, souzu, zihai = Hand.parse("123567m234p55678s")
    result = Scoring.evaluate(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M7, context: tsumo_context)
    assert_equal 2, Scoring.han(result)
    assert_equal 20, Scoring.fu(result)
    assert_equal 700, Scoring.dealer_pay(result)
    assert_equal 400, Scoring.non_dealer_pay(result)
    assert_equal 1500, Scoring.total_points(result)

    # Non-dealer Pinfu Ron (1 han 30 fu -> 1000)
    ron_context = Scoring.pack_context(round_wind: Scoring::WIND_EAST, seat_wind: Scoring::WIND_SOUTH)
    ron_result = Scoring.evaluate(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M7, context: ron_context)
    assert_equal 1, Scoring.han(ron_result)
    assert_equal 30, Scoring.fu(ron_result)
    assert_equal 1000, Scoring.total_points(ron_result)

    # Penchan wait on 3m -> no Pinfu -> Ron without Riichi has no yaku -> 0 points
    no_yaku_result = Scoring.evaluate(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M3, context: ron_context)
    assert_equal 0, no_yaku_result
    refute Scoring.valid?(no_yaku_result)
  end

  def test_dora_alone_is_invalid
    # 3 red dora + 2 dora, but no yaku (123m 406m 340p 067s 99s, Ron on 3m penchan) -> invalid (0)
    manzu, pinzu, souzu, zihai = Hand.parse("123406m340p06799s")
    ron_context = Scoring.pack_context(round_wind: Scoring::WIND_EAST, seat_wind: Scoring::WIND_SOUTH, dora_count: 2)
    assert_equal 0, Scoring.evaluate(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M3, context: ron_context)
  end

  def test_open_pinfu_shape_is_30_fu
    # Open Tanyao (open chii 234m) + 456m 345p 678s 55s Ron on 8s (ryanmen) -> 1 han 30 fu = 1000
    manzu, pinzu, souzu, zihai = Hand.parse("456m345p55678s")
    fixed_melds = Hand.add_meld(type: Hand::MELD_CHII, base_tile: Tile::M2, from_seat: Hand::SEAT_KAMICHA)
    ron_context = Scoring.pack_context(round_wind: Scoring::WIND_EAST, seat_wind: Scoring::WIND_SOUTH)
    result = Scoring.evaluate(manzu:, pinzu:, souzu:, zihai:, fixed_melds:, win_tile: Tile::S8, context: ron_context)
    assert_equal 1, Scoring.han(result)
    assert_equal 30, Scoring.fu(result)
    assert_equal 1000, Scoring.total_points(result)
  end

  def test_chiitoitsu_and_ryanpeikou_koutenhou
    # Pure Chiitoitsu: 113355m 224466p 77z Ron (no riichi) -> 2 han 25 fu = 1600
    manzu, pinzu, souzu, zihai = Hand.parse("113355m224466p77z")
    ron_context = Scoring.pack_context(round_wind: Scoring::WIND_EAST, seat_wind: Scoring::WIND_SOUTH)
    result = Scoring.evaluate(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::RED_DRAGON, context: ron_context)
    assert_equal 2, Scoring.han(result)
    assert_equal 25, Scoring.fu(result)
    assert_equal 1600, Scoring.total_points(result)
    assert_equal Scoring::YAKU_CHIITOITSU,
                 Scoring.yaku_mask(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::RED_DRAGON, context: ron_context)

    # Koutenhou: Ryanpeikou (3 han 40 fu = 5200) beats Chiitoitsu (2 han 25 fu = 1600)
    # 112233m 445566p 11z Ron on 1z (tanki, East round, South seat -> head +2 fu -> 20+10+2+2=34 -> 40 fu)
    manzu, pinzu, souzu, zihai = Hand.parse("112233m445566p11z")
    ryanpeikou_result = Scoring.evaluate(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::EAST, context: ron_context)
    assert_equal 3, Scoring.han(ryanpeikou_result)
    assert_equal 40, Scoring.fu(ryanpeikou_result)
    assert_equal 5200, Scoring.total_points(ryanpeikou_result)
    assert_equal Scoring::YAKU_RYANPEIKOU,
                 Scoring.yaku_mask(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::EAST, context: ron_context)
  end

  def test_koutenhou_wait_and_closed_triplet_interpretation
    # 234m + 44m + 123p + 567p + 678s winning on 4m:
    #   (A) Ryanmen on 23m (head 44m) -> Pinfu (1 han 30 fu = 1000)
    #   (B) Tanki on 4m (sequence 234m) -> no Pinfu -> 0 yaku
    manzu, pinzu, souzu, zihai = Hand.parse("23444m123567p678s")
    ron_context = Scoring.pack_context(round_wind: Scoring::WIND_EAST, seat_wind: Scoring::WIND_SOUTH)
    result = Scoring.evaluate(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M4, context: ron_context)
    assert_equal 1, Scoring.han(result)
    assert_equal 30, Scoring.fu(result)
    assert_equal 1000, Scoring.total_points(result)
    assert_equal Scoring::YAKU_PINFU,
                 Scoring.yaku_mask(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M4, context: ron_context)

    # Ron-completed triplet vs closed triplet: 345555m 222p 888s 11z Ron on 5m
    #   (A) 5m completes 345m -> 555m stays closed triplet -> Sanankou (2 han 50 fu = 3200)
    #   (B) 5m completes 555m -> 555m opens -> only 2 closed triplets -> no yaku
    manzu, pinzu, souzu, zihai = Hand.parse("345555m222p888s11z")
    sanankou_result = Scoring.evaluate(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M5, context: ron_context)
    assert_equal 2, Scoring.han(sanankou_result)
    assert_equal Scoring::YAKU_SANANKOU,
                 Scoring.yaku_mask(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M5, context: ron_context)
  end

  def test_suuankou_tsumo_vs_ron_and_tanki
    # 111m 222p 333s 555z 66z
    manzu, pinzu, souzu, zihai = Hand.parse("111m222p333s55566z")

    # Tsumo on 1m (shanpon) -> Suuankou (Yakuman = 32,000 non-dealer: 8,000 / 16,000)
    tsumo_context = Scoring.pack_context(
      win_conditions: Scoring::CONTEXT_TSUMO, round_wind: Scoring::WIND_EAST, seat_wind: Scoring::WIND_SOUTH
    )
    tsumo_result = Scoring.evaluate(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M1, context: tsumo_context)
    assert_equal 1, Scoring.yakuman_count(tsumo_result)
    assert_equal 32_000, Scoring.total_points(tsumo_result)
    assert_equal 16_000, Scoring.dealer_pay(tsumo_result)
    assert_equal 8_000, Scoring.non_dealer_pay(tsumo_result)
    assert_equal Scoring::YAKU_SUUANKOU,
                 Scoring.yaku_mask(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M1, context: tsumo_context)

    # Ron on 1m (shanpon) -> 111m opens -> Sanankou + Toitoi + White Dragon = 5 han (Mangan 8,000)
    ron_context = Scoring.pack_context(round_wind: Scoring::WIND_EAST, seat_wind: Scoring::WIND_SOUTH)
    ron_result = Scoring.evaluate(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M1, context: ron_context)
    assert_equal 0, Scoring.yakuman_count(ron_result)
    assert_equal 5, Scoring.han(ron_result)
    assert_equal 8000, Scoring.total_points(ron_result)
    ron_yaku_mask = Scoring.yaku_mask(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M1, context: ron_context)
    expected_ron_yaku = Scoring::YAKU_SANANKOU | Scoring::YAKU_TOITOI | Scoring::YAKU_YAKUHAI_HAKU
    assert_equal expected_ron_yaku, ron_yaku_mask

    # Ron on 6z (tanki) -> Suuankou Tanki (Yakuman = 32,000)
    tanki_result = Scoring.evaluate(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::GREEN_DRAGON, context: ron_context)
    assert_equal 1, Scoring.yakuman_count(tanki_result)
    assert_equal 32_000, Scoring.total_points(tanki_result)
    assert_equal Scoring::YAKU_SUUANKOU_TANKI,
                 Scoring.yaku_mask(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::GREEN_DRAGON, context: ron_context)
  end

  def test_kuisagari_and_double_wind_and_honba
    # Double East (Dealer) + Honitsu (open: 2 han) + 2 Honba
    # Closed: 123m 456m 111z 55z, Open: Pon 9m (456m prevents Chanta)
    manzu, pinzu, souzu, zihai = Hand.parse("123456m11155z")
    fixed_melds = Hand.add_meld(type: Hand::MELD_PON, base_tile: Tile::M9, from_seat: Hand::SEAT_SHIMOCHA)
    dealer_ron_context = Scoring.pack_context(round_wind: Scoring::WIND_EAST, seat_wind: Scoring::WIND_EAST, honba: 2)
    result = Scoring.evaluate(
      manzu:, pinzu:, souzu:, zihai:, fixed_melds:, win_tile: Tile::M1, context: dealer_ron_context
    )
    # Yaku: Round Wind (1) + Seat Wind (1) + Honitsu open (2) = 4 han
    # Fu: base 20 + White Dragon head (2) + closed East triplet (8) + open 9m pon (4) = 34 -> 40 fu
    # 4 han 40 fu Dealer Ron = Mangan 12,000 + 2 * 300 honba = 12,600
    assert_equal 4, Scoring.han(result)
    assert_equal 40, Scoring.fu(result)
    assert_equal 12_600, Scoring.total_points(result)
    yaku_mask = Scoring.yaku_mask(
      manzu:, pinzu:, souzu:, zihai:, fixed_melds:, win_tile: Tile::M1, context: dealer_ron_context
    )
    expected_yaku = Scoring::YAKU_YAKUHAI_BAKAZE | Scoring::YAKU_YAKUHAI_JIKAZE | Scoring::YAKU_HONITSU
    assert_equal expected_yaku, yaku_mask
  end

  def test_closed_quad_preserves_menzen_and_rinshan
    # Standing tiles: 123456789m 22s + closed quad 5z (White Dragon)
    # -> Menzen Ittsuu (2) + White Dragon (1) + Menzen Tsumo (1) + Rinshan (1) = 5 han (Mangan)
    manzu, pinzu, souzu, zihai = Hand.parse("123456789m22s")
    fixed_melds = Hand.add_meld(type: Hand::MELD_CLOSED_QUAD, base_tile: Tile::WHITE_DRAGON)
    rinshan_context = Scoring.pack_context(
      win_conditions: Scoring::CONTEXT_TSUMO | Scoring::CONTEXT_RINSHAN,
      round_wind: Scoring::WIND_EAST,
      seat_wind: Scoring::WIND_SOUTH
    )
    result = Scoring.evaluate(
      manzu:, pinzu:, souzu:, zihai:, fixed_melds:, win_tile: Tile::S2, context: rinshan_context
    )
    assert_equal 5, Scoring.han(result)
    assert_equal 8000, Scoring.total_points(result)
    yaku_mask = Scoring.yaku_mask(
      manzu:, pinzu:, souzu:, zihai:, fixed_melds:, win_tile: Tile::S2, context: rinshan_context
    )
    expected_yaku =
      Scoring::YAKU_MENZEN_TSUMO | Scoring::YAKU_RINSHAN | Scoring::YAKU_YAKUHAI_HAKU | Scoring::YAKU_ITTSUU
    assert_equal expected_yaku, yaku_mask
  end

  def test_dora_and_red_dora_scoring
    # 234m + 406m + 234p + 678s + 55s (two 4m's, one red 5m) + Riichi + Tsumo + dora indicator 3m (dora 4m)
    manzu, pinzu, souzu, zihai = Hand.parse("234406m234p55678s")
    dora_count = Scoring.count_dora(manzu:, pinzu:, souzu:, zihai:, dora_indicator: Tile::M3)
    assert_equal 2, dora_count
    assert_equal 1, Scoring.count_red_dora(manzu:, pinzu:, souzu:)

    context = Scoring.pack_context(
      win_conditions: Scoring::CONTEXT_RIICHI | Scoring::CONTEXT_TSUMO,
      round_wind: Scoring::WIND_EAST,
      seat_wind: Scoring::WIND_SOUTH,
      dora_count:
    )
    result = Scoring.evaluate(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M6, context:)
    # Riichi (1) + Tsumo (1) + Pinfu (1) + Tanyao (1) + Dora (2) + Red dora (1) = 7 han (Haneman 12,000: 3,000 / 6,000)
    assert_equal 7, Scoring.han(result)
    assert_equal 12_000, Scoring.total_points(result)
    assert_equal 6000, Scoring.dealer_pay(result)
    assert_equal 3000, Scoring.non_dealer_pay(result)
  end

  def test_all_major_yakuman_and_composite_yakuman
    tsumo_context = Scoring.pack_context(
      win_conditions: Scoring::CONTEXT_TSUMO, round_wind: Scoring::WIND_EAST, seat_wind: Scoring::WIND_SOUTH
    )
    ron_context = Scoring.pack_context(round_wind: Scoring::WIND_EAST, seat_wind: Scoring::WIND_SOUTH)
    dealer_tsumo_context = Scoring.pack_context(
      win_conditions: Scoring::CONTEXT_TSUMO, round_wind: Scoring::WIND_EAST, seat_wind: Scoring::WIND_EAST
    )

    # 1. Kokushi 13-way wait
    manzu, pinzu, souzu, zihai = Hand.parse("119m19p19s1234567z")
    assert_equal Scoring::YAKU_KOKUSHI_13,
                 Scoring.yaku_mask(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M1, context: ron_context)
    assert_equal 32_000,
                 Scoring.total_points(
                   Scoring.evaluate(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M1, context: ron_context)
                 )

    # 2. Pure Chuuren Poutou (9-way wait)
    manzu, pinzu, souzu, zihai = Hand.parse("11123455678999m")
    assert_equal Scoring::YAKU_CHUUREN_9,
                 Scoring.yaku_mask(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M5, context: ron_context)
    assert_equal 32_000,
                 Scoring.total_points(
                   Scoring.evaluate(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M5, context: ron_context)
                 )

    # 3. Ryuuiisou (Green Dragon + 23468s)
    manzu, pinzu, souzu, zihai = Hand.parse("22334466688s666z")
    assert_equal Scoring::YAKU_RYUUIISOU,
                 Scoring.yaku_mask(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::S8, context: ron_context)

    # 4. Chinroutou + Suuankou Tanki (Composite 2x Yakuman = 64,000 non-dealer ron)
    manzu, pinzu, souzu, zihai = Hand.parse("111999m111999p11s")
    expected_composite = Scoring::YAKU_CHINROUTOU | Scoring::YAKU_SUUANKOU_TANKI
    assert_equal expected_composite,
                 Scoring.yaku_mask(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::S1, context: ron_context)
    assert_equal 64_000,
                 Scoring.total_points(
                   Scoring.evaluate(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::S1, context: ron_context)
                 )

    # 5. Daisangen + Tsuuiisou (open pons -> 2x Yakuman, Dealer Tsumo = 32,000 all = 96,000)
    manzu, pinzu, souzu, zihai = Hand.parse("11122555z")
    fixed_melds = Hand.add_meld(type: Hand::MELD_PON, base_tile: Tile::GREEN_DRAGON, from_seat: Hand::SEAT_SHIMOCHA)
    fixed_melds = Hand.add_meld(fixed_melds:, type: Hand::MELD_PON, base_tile: Tile::RED_DRAGON, from_seat: Hand::SEAT_TOIMEN)
    result = Scoring.evaluate(
      manzu:, pinzu:, souzu:, zihai:, fixed_melds:, win_tile: Tile::SOUTH, context: dealer_tsumo_context
    )
    assert_equal 2, Scoring.yakuman_count(result)
    assert_equal 32_000, Scoring.non_dealer_pay(result)
    assert_equal 96_000, Scoring.total_points(result)
    expected_daisangen = Scoring::YAKU_DAISANGEN | Scoring::YAKU_TSUUIISOU
    assert_equal expected_daisangen,
                 Scoring.yaku_mask(
                   manzu:, pinzu:, souzu:, zihai:, fixed_melds:, win_tile: Tile::SOUTH, context: dealer_tsumo_context
                 )

    # 6. Daisuushii + Tsuuiisou
    manzu, pinzu, souzu, zihai = Hand.parse("11122255z")
    fixed_melds = Hand.add_meld(type: Hand::MELD_PON, base_tile: Tile::WEST, from_seat: Hand::SEAT_SHIMOCHA)
    fixed_melds = Hand.add_meld(fixed_melds:, type: Hand::MELD_PON, base_tile: Tile::NORTH, from_seat: Hand::SEAT_TOIMEN)
    expected_daisuushii = Scoring::YAKU_DAISUUSHII | Scoring::YAKU_TSUUIISOU
    assert_equal expected_daisuushii,
                 Scoring.yaku_mask(
                   manzu:, pinzu:, souzu:, zihai:, fixed_melds:, win_tile: Tile::WHITE_DRAGON, context: tsumo_context
                 )

    # 7. Suukantsu
    manzu, pinzu, souzu, zihai = Hand.parse("22m")
    fixed_melds = 0
    fixed_melds = Hand.add_meld(fixed_melds:, type: Hand::MELD_OPEN_QUAD, base_tile: Tile::M1, from_seat: Hand::SEAT_SHIMOCHA)
    fixed_melds = Hand.add_meld(fixed_melds:, type: Hand::MELD_OPEN_QUAD, base_tile: Tile::P1, from_seat: Hand::SEAT_TOIMEN)
    fixed_melds = Hand.add_meld(fixed_melds:, type: Hand::MELD_CLOSED_QUAD, base_tile: Tile::S1)
    fixed_melds = Hand.add_meld(fixed_melds:, type: Hand::MELD_OPEN_QUAD, base_tile: Tile::EAST, from_seat: Hand::SEAT_KAMICHA)
    assert_equal Scoring::YAKU_SUUKANTSU,
                 Scoring.yaku_mask(
                   manzu:, pinzu:, souzu:, zihai:, fixed_melds:, win_tile: Tile::M2, context: ron_context
                 )
  end

  def test_sanshoku_and_junchan_and_shousangen
    # Sanshoku Doujun + Junchan (menzen: 2 + 3 = 5 han Mangan)
    manzu, pinzu, souzu, zihai = Hand.parse("123999m123p12399s")
    ron_context = Scoring.pack_context(round_wind: Scoring::WIND_EAST, seat_wind: Scoring::WIND_SOUTH)
    result = Scoring.evaluate(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M3, context: ron_context)
    assert_equal 5, Scoring.han(result)
    assert_equal 8000, Scoring.total_points(result)
    expected_junchan = Scoring::YAKU_SANSHOKU_DOUJUN | Scoring::YAKU_JUNCHAN
    assert_equal expected_junchan,
                 Scoring.yaku_mask(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M3, context: ron_context)

    # Shousangen (2) + White Dragon (1) + Green Dragon (1) = 4 han
    manzu, pinzu, souzu, zihai = Hand.parse("234m567p55566677z")
    shousangen_result = Scoring.evaluate(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M2, context: ron_context)
    shousangen_yaku_mask = Scoring.yaku_mask(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M2, context: ron_context)
    expected_shousangen =
      Scoring::YAKU_SHOUSANGEN | Scoring::YAKU_YAKUHAI_HAKU | Scoring::YAKU_YAKUHAI_HATSU
    assert_equal expected_shousangen, shousangen_yaku_mask
    assert_equal 4, Scoring.han(shousangen_result)
  end

  def test_tenhou_and_chiihou_require_zero_fixed_melds
    # Closed quad preserves menzen, but invalidates Tenhou / Chiihou
    manzu, pinzu, souzu, zihai = Hand.parse("123456789m22s")
    closed_quad = Hand.add_meld(type: Hand::MELD_CLOSED_QUAD, base_tile: Tile::WHITE_DRAGON)

    tenhou_context = Scoring.pack_context(
      win_conditions: Scoring::CONTEXT_TSUMO | Scoring::CONTEXT_TENHOU,
      round_wind: Scoring::WIND_EAST,
      seat_wind: Scoring::WIND_EAST
    )
    closed_quad_tenhou_yaku = Scoring.yaku_mask(
      manzu:, pinzu:, souzu:, zihai:, fixed_melds: closed_quad, win_tile: Tile::S2, context: tenhou_context
    )
    refute closed_quad_tenhou_yaku.anybits?(Scoring::YAKU_TENHOU)
    assert_equal 0,
                 Scoring.yakuman_count(
                   Scoring.evaluate(
                     manzu:, pinzu:, souzu:, zihai:, fixed_melds: closed_quad,
                     win_tile: Tile::S2, context: tenhou_context
                   )
                 )

    chiihou_context = Scoring.pack_context(
      win_conditions: Scoring::CONTEXT_TSUMO | Scoring::CONTEXT_CHIIHOU,
      round_wind: Scoring::WIND_EAST,
      seat_wind: Scoring::WIND_SOUTH
    )
    closed_quad_chiihou_yaku = Scoring.yaku_mask(
      manzu:, pinzu:, souzu:, zihai:, fixed_melds: closed_quad, win_tile: Tile::S2, context: chiihou_context
    )
    refute closed_quad_chiihou_yaku.anybits?(Scoring::YAKU_CHIIHOU)

    # Without any fixed melds, Tenhou and Chiihou still succeed
    closed_m, closed_p, closed_s, closed_z = Hand.parse("123456789m22s555z")
    assert_equal Scoring::YAKU_TENHOU,
                 Scoring.yaku_mask(
                   manzu: closed_m, pinzu: closed_p, souzu: closed_s, zihai: closed_z,
                   win_tile: Tile::S2, context: tenhou_context
                 )
    assert_equal Scoring::YAKU_CHIIHOU,
                 Scoring.yaku_mask(
                   manzu: closed_m, pinzu: closed_p, souzu: closed_s, zihai: closed_z,
                   win_tile: Tile::S2, context: chiihou_context
                 )
  end

  def test_chinitsu_is_6_han_closed_and_5_han_open
    # 111m 345m 567m 888m 99m, Ron on 3m -> Chinitsu only
    ron_context = Scoring.pack_context(round_wind: Scoring::WIND_EAST, seat_wind: Scoring::WIND_SOUTH)

    manzu, pinzu, souzu, zihai = Hand.parse("11134556788899m")
    closed_hand = { manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M3, context: ron_context }
    assert_equal Scoring::YAKU_CHINITSU, Scoring.yaku_mask(**closed_hand)
    assert_equal 6, Scoring.han(Scoring.evaluate(**closed_hand))

    # The same hand with 888m called as a pon
    manzu, pinzu, souzu, zihai = Hand.parse("11134556799m")
    pon = Hand.add_meld(type: Hand::MELD_PON, base_tile: Tile::M8)
    open_hand = { manzu:, pinzu:, souzu:, zihai:, fixed_melds: pon, win_tile: Tile::M3, context: ron_context }
    assert_equal Scoring::YAKU_CHINITSU, Scoring.yaku_mask(**open_hand)
    assert_equal 5, Scoring.han(Scoring.evaluate(**open_hand))
  end

  def test_tenhou_and_chiihou_require_tsumo_and_matching_seat
    both_flags = Scoring::CONTEXT_TENHOU | Scoring::CONTEXT_CHIIHOU
    hands = {
      "kokushi" => ["19m19p19s12345677z", Tile::EAST],
      "chiitoitsu" => ["1133m5577p2299s11z", Tile::M1],
      "regular" => ["123456789m22s555z", Tile::S2]
    }

    hands.each do |form, (tiles, win_tile)|
      manzu, pinzu, souzu, zihai = Hand.parse(tiles)
      hand = { manzu:, pinzu:, souzu:, zihai:, win_tile: }

      # With both flags set, the seat alone decides which yaku applies
      tsumo = Scoring::CONTEXT_TSUMO | both_flags
      assert_equal Scoring::YAKU_TENHOU,
                   blessing_yaku(hand, win_conditions: tsumo, seat_wind: Scoring::WIND_EAST),
                   "#{form}: dealer tsumo"
      assert_equal Scoring::YAKU_CHIIHOU,
                   blessing_yaku(hand, win_conditions: tsumo, seat_wind: Scoring::WIND_SOUTH),
                   "#{form}: non-dealer tsumo"

      # A ron never qualifies, even with the flags set
      assert_equal 0,
                   blessing_yaku(hand, win_conditions: both_flags, seat_wind: Scoring::WIND_EAST),
                   "#{form}: dealer ron"
      assert_equal 0,
                   blessing_yaku(hand, win_conditions: both_flags, seat_wind: Scoring::WIND_SOUTH),
                   "#{form}: non-dealer ron"
    end
  end

  def test_invalid_win_tile_rejected_for_all_hand_forms
    ron_context = Scoring.pack_context(round_wind: Scoring::WIND_EAST, seat_wind: Scoring::WIND_SOUTH)

    # Kokushi: 2m (Tile::M2) is not in hand
    manzu, pinzu, souzu, zihai = Hand.parse("119m19p19s1234567z")
    assert_equal 0, Scoring.evaluate(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M2, context: ron_context)
    assert_equal 0, Scoring.yaku_mask(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M2, context: ron_context)

    # Chiitoitsu: 2m (Tile::M2) is not in hand, and out-of-range win_tile (-1, 34) rejected
    manzu, pinzu, souzu, zihai = Hand.parse("113355m224466p77z")
    assert_equal 0, Scoring.evaluate(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M2, context: ron_context)
    assert_equal 0, Scoring.yaku_mask(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M2, context: ron_context)
    assert_equal 0, Scoring.evaluate(manzu:, pinzu:, souzu:, zihai:, win_tile: -1, context: ron_context)
    assert_equal 0, Scoring.evaluate(manzu:, pinzu:, souzu:, zihai:, win_tile: 34, context: ron_context)
  end

  def test_extended_dora_6bit_and_honba_8bit_with_clamping
    # 234m 067m 234p 678s 55s (1 red dora): Pinfu (1) + Tsumo (1) + Tanyao (1) = 3 yaku han
    manzu, pinzu, souzu, zihai = Hand.parse("234067m234p55678s")

    # 40 regular/ura dora (exceeds old 5-bit max 31) + 1 red dora = 41 dora -> 44 han (Kazoe Yakuman 32,000)
    # 20 honba (exceeds old 4-bit max 15) -> +2,000 per payer on Tsumo (+6,000 total)
    context = Scoring.pack_context(
      win_conditions: Scoring::CONTEXT_TSUMO, round_wind: Scoring::WIND_EAST, seat_wind: Scoring::WIND_SOUTH,
      dora_count: 40, honba: 20
    )
    result = Scoring.evaluate(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M4, context:)
    assert_equal 44, Scoring.han(result)
    assert_equal 18_000, Scoring.dealer_pay(result)
    assert_equal 10_000, Scoring.non_dealer_pay(result)
    assert_equal 38_000, Scoring.total_points(result)

    # Dora + red dora > 63 clamps to 63 (no 6-bit wraparound) -> 3 yaku han + 63 dora = 66 han (fits 7-bit han)
    overflow_context = Scoring.pack_context(
      win_conditions: Scoring::CONTEXT_TSUMO, round_wind: Scoring::WIND_EAST, seat_wind: Scoring::WIND_SOUTH,
      dora_count: 63, honba: 255
    )
    overflow_result = Scoring.evaluate(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::M4, context: overflow_context)
    assert_equal 66, Scoring.han(overflow_result)
    assert_equal 16_000 + (255 * 100), Scoring.dealer_pay(overflow_result)
    assert_equal 8_000 + (255 * 100), Scoring.non_dealer_pay(overflow_result)
    assert_equal 32_000 + (255 * 300), Scoring.total_points(overflow_result)
  end

  private

  def blessing_yaku(hand, win_conditions:, seat_wind:)
    context = Scoring.pack_context(win_conditions:, round_wind: Scoring::WIND_EAST, seat_wind:)
    Scoring.yaku_mask(**hand, context:) & (Scoring::YAKU_TENHOU | Scoring::YAKU_CHIIHOU)
  end
end
