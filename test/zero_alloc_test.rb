# frozen_string_literal: true

require_relative "test_helper"

# Strict Zero-Allocation Verification Suite.
# Every single hot-path calculation MUST allocate EXACTLY 0 Ruby heap objects.
class ZeroAllocTest < Minitest::Test
  include PaiCalc

  PASS_COUNT = 2
  WARMUP_ITERATIONS = 200
  MEASURED_ITERATIONS = 500

  def setup
    assert_equal [Thread.current], Thread.list, "Other threads would add to the process-wide allocation count"
  end

  def assert_zero_allocations(label)
    # Run the exact same loop body twice: pass 0 warms up the JIT/ICs on this callsite,
    # pass 1 measures heap allocations over MEASURED_ITERATIONS iterations.
    allocations_before = 0
    allocations_after = 0
    pass = 0
    while pass < PASS_COUNT
      GC.start
      iteration = 0
      limit = pass.zero? ? WARMUP_ITERATIONS : MEASURED_ITERATIONS
      allocations_before = GC.stat(:total_allocated_objects)
      while iteration < limit
        yield
        iteration += 1
      end
      allocations_after = GC.stat(:total_allocated_objects)
      pass += 1
    end
    allocated = allocations_after - allocations_before
    assert_equal 0, allocated, "#{label} allocated #{allocated} objects over #{MEASURED_ITERATIONS} calls"
  end

  def test_hand_operations_zero_alloc
    manzu, pinzu, souzu, zihai = Hand.parse("12305m456p789s112z")
    assert_zero_allocations("Hand bitwise ops") do
      updated_manzu = Hand.add_tile(manzu, Tile::M4)
      updated_manzu = Hand.remove_tile(updated_manzu, Tile::M4)
      updated_manzu = Hand.add_red_dora(updated_manzu)
      updated_manzu = Hand.remove_red_dora(updated_manzu)
      Hand.tile_count(updated_manzu, Tile::M5)
      Hand.tile_count_by_id(manzu: updated_manzu, pinzu:, souzu:, zihai:, tile_id: Tile::M5)
      Hand.suit_total(updated_manzu)
      Hand.suit_index(updated_manzu)
      Hand.red_dora_count(updated_manzu)
      Hand.present_mask(manzu: updated_manzu, pinzu:, souzu:, zihai:)
      fixed_melds = Hand.add_meld(type: Hand::MELD_PON, base_tile: Tile::WHITE_DRAGON, from_seat: Hand::SEAT_SHIMOCHA)
      Hand.meld_count(fixed_melds)
      Hand.meld_tile_count(fixed_melds, Tile::WHITE_DRAGON)
      Hand.open_hand?(fixed_melds)
    end
  end

  def test_shanten_zero_alloc
    manzu, pinzu, souzu, zihai = Hand.parse("123456m2345p789s")
    honitsu_m, honitsu_p, honitsu_s, honitsu_z = Hand.parse("2345678m111223z")
    chinitsu_m, chinitsu_p, chinitsu_s, chinitsu_z = Hand.parse("1112345678999m")
    kokushi_m, kokushi_p, kokushi_s, kokushi_z = Hand.parse("119m19p19s1234567z")
    open_m, open_p, open_s, open_z = Hand.parse("234m456p678s88s")
    assert_zero_allocations("Shanten.calculate / regular / chiitoitsu / kokushi / agari_forms") do
      Shanten.calculate(manzu:, pinzu:, souzu:, zihai:)
      Shanten.regular(manzu:, pinzu:, souzu:, zihai:)
      Shanten.calculate(manzu: honitsu_m, pinzu: honitsu_p, souzu: honitsu_s, zihai: honitsu_z)
      Shanten.regular(manzu: chinitsu_m, pinzu: chinitsu_p, souzu: chinitsu_s, zihai: chinitsu_z)
      Shanten.chiitoitsu(manzu:, pinzu:, souzu:, zihai:)
      Shanten.kokushi(manzu:, pinzu:, souzu:, zihai:)
      Shanten.agari?(manzu:, pinzu:, souzu:, zihai:)
      Shanten.agari_forms(manzu:, pinzu:, souzu:, zihai:)
      Shanten.agari_forms(manzu: kokushi_m, pinzu: kokushi_p, souzu: kokushi_s, zihai: kokushi_z)
      Shanten.agari_forms(manzu: open_m, pinzu: open_p, souzu: open_s, zihai: open_z, fixed_meld_count: 1)
    end
  end

  def test_waits_and_furiten_zero_alloc
    tenpai_m, tenpai_p, tenpai_s, tenpai_z = Hand.parse("1112345678999m")
    four_suit_m, four_suit_p, four_suit_s, four_suit_z = Hand.parse("23456m234p678s11z")
    chiitoitsu_m, chiitoitsu_p, chiitoitsu_s, chiitoitsu_z = Hand.parse("1199m2288p3377s1z")
    kokushi_m, kokushi_p, kokushi_s, kokushi_z = Hand.parse("19m19p19s1234567z")
    discard_m, discard_p, discard_s, discard_z = Hand.parse("23m4569p789s11122z")
    discards = Furiten.record_tile(tile_id: Tile::M1)
    turn_river = Furiten.record_tile(tile_id: Tile::M9)

    assert_zero_allocations("Waits.waits_mask / effective_tiles / tenpai_discards / acceptances") do
      waits_mask = Waits.waits_mask(manzu: tenpai_m, pinzu: tenpai_p, souzu: tenpai_s, zihai: tenpai_z)
      Waits.waits_mask(manzu: four_suit_m, pinzu: four_suit_p, souzu: four_suit_s, zihai: four_suit_z)
      Waits.waits_mask(manzu: chiitoitsu_m, pinzu: chiitoitsu_p, souzu: chiitoitsu_s, zihai: chiitoitsu_z)
      Waits.waits_mask(manzu: kokushi_m, pinzu: kokushi_p, souzu: kokushi_s, zihai: kokushi_z)
      Waits.effective_tiles_mask(manzu: tenpai_m, pinzu: tenpai_p, souzu: tenpai_s, zihai: tenpai_z)
      Waits.effective_tiles_mask(manzu: four_suit_m, pinzu: four_suit_p, souzu: four_suit_s, zihai: four_suit_z)
      Waits.tenpai_discards_mask(manzu: discard_m, pinzu: discard_p, souzu: discard_s, zihai: discard_z)
      Waits.best_discards_mask(manzu: discard_m, pinzu: discard_p, souzu: discard_s, zihai: discard_z)
      Waits.acceptances(mask: waits_mask, manzu: tenpai_m, pinzu: tenpai_p, souzu: tenpai_s, zihai: tenpai_z)
      Waits.popcount(waits_mask)
    end

    assert_zero_allocations("Furiten predicates") do
      waits_mask = (1 << Tile::M1) | (1 << Tile::M4)
      recorded = Furiten.record_tile(tile_id: Tile::M1)
      Furiten.record_tile(river_mask: recorded, tile_id: Tile::M9)
      Furiten.furiten?(waits_mask:, discards_mask: discards, turn_river_mask: turn_river)
      Furiten.reason(waits_mask:, discards_mask: discards, turn_river_mask: turn_river)
      Furiten.can_ron?(
        manzu: tenpai_m, pinzu: tenpai_p, souzu: tenpai_s, zihai: tenpai_z,
        win_tile: Tile::M5, discards_mask: discards, turn_river_mask: turn_river
      )
    end

    meld_tenpai_m, meld_tenpai_p, meld_tenpai_s, meld_tenpai_z = Hand.parse("23m123456p11s")
    meld_discard_m, meld_discard_p, meld_discard_s, meld_discard_z = Hand.parse("134m123456p11s")
    closed_quad_2m = Hand.add_meld(type: Hand::MELD_CLOSED_QUAD, base_tile: Tile::M2)

    assert_zero_allocations("Waits & Furiten with packed melds") do
      waits_mask = Waits.waits_mask(
        manzu: meld_tenpai_m, pinzu: meld_tenpai_p, souzu: meld_tenpai_s, zihai: meld_tenpai_z,
        fixed_melds: closed_quad_2m
      )
      Waits.tenpai?(
        manzu: meld_tenpai_m, pinzu: meld_tenpai_p, souzu: meld_tenpai_s, zihai: meld_tenpai_z,
        fixed_melds: closed_quad_2m
      )
      Waits.effective_tiles_mask(
        manzu: meld_tenpai_m, pinzu: meld_tenpai_p, souzu: meld_tenpai_s, zihai: meld_tenpai_z,
        fixed_melds: closed_quad_2m
      )
      Waits.tenpai_discards_mask(
        manzu: meld_discard_m, pinzu: meld_discard_p, souzu: meld_discard_s, zihai: meld_discard_z,
        fixed_melds: closed_quad_2m
      )
      Waits.best_discards_mask(
        manzu: meld_discard_m, pinzu: meld_discard_p, souzu: meld_discard_s, zihai: meld_discard_z,
        fixed_melds: closed_quad_2m
      )
      Waits.acceptances(
        mask: waits_mask,
        manzu: meld_tenpai_m, pinzu: meld_tenpai_p, souzu: meld_tenpai_s, zihai: meld_tenpai_z,
        fixed_melds: closed_quad_2m
      )
      Furiten.can_ron?(
        manzu: meld_tenpai_m, pinzu: meld_tenpai_p, souzu: meld_tenpai_s, zihai: meld_tenpai_z,
        fixed_melds: closed_quad_2m, win_tile: Tile::M4, discards_mask: discards
      )
    end
  end

  def test_sanma_shanten_zero_alloc
    manzu, pinzu, souzu, zihai = Hand.parse("19m2456p13468s12z")
    assert_zero_allocations("Shanten for sanma") do
      Shanten.calculate(manzu:, pinzu:, souzu:, zihai:, players: :three)
      Shanten.regular(manzu:, pinzu:, souzu:, zihai:, players: :three)
    end
  end

  def test_sanma_waits_zero_alloc
    hand_m, hand_p, hand_s, hand_z = Hand.parse("19m2456p13468s12z")
    drawn_m, drawn_p, drawn_s, drawn_z = Hand.parse("19m24567p13468s12z")
    chiitoitsu_m, chiitoitsu_p, chiitoitsu_s, chiitoitsu_z = Hand.parse("1199m2288p337s15z")
    open_m, open_p, open_s, open_z = Hand.parse("19m2456p13468s")
    fixed_melds = Hand.add_meld(type: Hand::MELD_PON, base_tile: Tile::M1)

    assert_zero_allocations("Waits for sanma") do
      Waits.effective_tiles_mask(manzu: hand_m, pinzu: hand_p, souzu: hand_s, zihai: hand_z, players: :three)
      Waits.effective_tiles_mask(
        manzu: chiitoitsu_m, pinzu: chiitoitsu_p, souzu: chiitoitsu_s, zihai: chiitoitsu_z, players: :three
      )
      Waits.effective_tiles_mask(
        manzu: open_m, pinzu: open_p, souzu: open_s, zihai: open_z, fixed_melds:, players: :three
      )
      Waits.best_discards_mask(manzu: drawn_m, pinzu: drawn_p, souzu: drawn_s, zihai: drawn_z, players: :three)
    end
  end

  def test_sanma_dora_zero_alloc
    manzu, pinzu, souzu, zihai = Hand.parse("999m234p45678s555z")
    assert_zero_allocations("Dora for sanma") do
      Scoring.dora_for(Tile::M1, players: :three)
      Scoring.count_dora(manzu:, pinzu:, souzu:, zihai:, dora_indicator: Tile::M1, players: :three)
    end
  end

  def test_sanma_points_zero_alloc
    manzu, pinzu, souzu, zihai = Hand.parse("999m234p45678s555z")
    assert_zero_allocations("Points for sanma") do
      context = Scoring.pack_context(
        win_conditions: Scoring::CONTEXT_TSUMO, seat_wind: Scoring::WIND_SOUTH, honba: 1, players: :three
      )
      Scoring.evaluate(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::S4, context:)
      Scoring.yaku_mask(manzu:, pinzu:, souzu:, zihai:, win_tile: Tile::S4, context:)
    end
  end

  def test_sanma_default_zero_alloc
    original_players = PaiCalc.players
    PaiCalc.boot!(players: :three)
    manzu, pinzu, souzu, zihai = Hand.parse("99m24567p13468s12z")

    assert_zero_allocations("Calls that take the sanma default") do
      Shanten.calculate(manzu:, pinzu:, souzu:, zihai:)
      Shanten.regular(manzu:, pinzu:, souzu:, zihai:)
      Shanten.calculate(manzu:, pinzu:, souzu:, zihai:, players: :four)
      Waits.effective_tiles_mask(manzu:, pinzu:, souzu:, zihai:)
      Waits.best_discards_mask(manzu:, pinzu:, souzu:, zihai:)
      Scoring.pack_context(win_conditions: Scoring::CONTEXT_TSUMO)
      Scoring.dora_for(Tile::M1)
      Scoring.count_dora(manzu:, pinzu:, souzu:, zihai:, dora_indicator: Tile::M1)
    end
  ensure
    PaiCalc.boot!(players: original_players)
  end

  def test_scoring_zero_alloc_regular_complex_chiitoitsu_kokushi
    # Complex multi-decomposition Chinitsu (high branching)
    chinitsu_m, chinitsu_p, chinitsu_s, chinitsu_z = Hand.parse("22233344455566m")
    chinitsu_context = Scoring.pack_context(
      win_conditions: Scoring::CONTEXT_TSUMO | Scoring::CONTEXT_RIICHI,
      round_wind: Scoring::WIND_EAST,
      seat_wind: Scoring::WIND_SOUTH,
      dora_count: 2,
      honba: 1
    )

    # Ryanpeikou + Chiitoitsu ambiguity
    ryanpeikou_m, ryanpeikou_p, ryanpeikou_s, ryanpeikou_z = Hand.parse("223344m556677p88s")
    ryanpeikou_context = Scoring.pack_context(
      win_conditions: Scoring::CONTEXT_TSUMO,
      round_wind: Scoring::WIND_EAST,
      seat_wind: Scoring::WIND_EAST,
      dora_count: 1
    )

    # Kokushi
    kokushi_m, kokushi_p, kokushi_s, kokushi_z = Hand.parse("119m19p19s1234567z")
    kokushi_context = Scoring.pack_context(round_wind: Scoring::WIND_EAST, seat_wind: Scoring::WIND_SOUTH)

    # Open hand with melds + red dora
    open_m, open_p, open_s, open_z = Hand.parse("340m55s")
    open_hand_fixed_melds = Hand.add_meld(type: Hand::MELD_CHII, base_tile: Tile::P2, red_count: 1, from_seat: Hand::SEAT_KAMICHA)
    open_hand_fixed_melds = Hand.add_meld(
      fixed_melds: open_hand_fixed_melds, type: Hand::MELD_PON, base_tile: Tile::WHITE_DRAGON, from_seat: Hand::SEAT_SHIMOCHA
    )
    open_hand_fixed_melds = Hand.add_meld(
      fixed_melds: open_hand_fixed_melds, type: Hand::MELD_CLOSED_QUAD, base_tile: Tile::S1
    )
    open_context = Scoring.pack_context(
      win_conditions: Scoring::CONTEXT_TSUMO | Scoring::CONTEXT_RINSHAN,
      round_wind: Scoring::WIND_EAST,
      seat_wind: Scoring::WIND_SOUTH
    )

    assert_zero_allocations("Scoring.evaluate & yaku_mask (all hand classes)") do
      Scoring.evaluate(
        manzu: chinitsu_m, pinzu: chinitsu_p, souzu: chinitsu_s, zihai: chinitsu_z,
        win_tile: Tile::M5, context: chinitsu_context
      )
      Scoring.yaku_mask(
        manzu: chinitsu_m, pinzu: chinitsu_p, souzu: chinitsu_s, zihai: chinitsu_z,
        win_tile: Tile::M5, context: chinitsu_context
      )
      Scoring.evaluate(
        manzu: ryanpeikou_m, pinzu: ryanpeikou_p, souzu: ryanpeikou_s, zihai: ryanpeikou_z,
        win_tile: Tile::S8, context: ryanpeikou_context
      )
      Scoring.yaku_mask(
        manzu: ryanpeikou_m, pinzu: ryanpeikou_p, souzu: ryanpeikou_s, zihai: ryanpeikou_z,
        win_tile: Tile::S8, context: ryanpeikou_context
      )
      Scoring.evaluate(
        manzu: kokushi_m, pinzu: kokushi_p, souzu: kokushi_s, zihai: kokushi_z,
        win_tile: Tile::M1, context: kokushi_context
      )
      Scoring.yaku_mask(
        manzu: kokushi_m, pinzu: kokushi_p, souzu: kokushi_s, zihai: kokushi_z,
        win_tile: Tile::M1, context: kokushi_context
      )
      Scoring.evaluate(
        manzu: open_m, pinzu: open_p, souzu: open_s, zihai: open_z,
        fixed_melds: open_hand_fixed_melds, win_tile: Tile::M5, context: open_context
      )
      Scoring.count_dora(
        manzu: open_m, pinzu: open_p, souzu: open_s, zihai: open_z,
        fixed_melds: open_hand_fixed_melds, dora_indicator: Tile::M4
      )
      Scoring.count_red_dora(manzu: open_m, pinzu: open_p, souzu: open_s, fixed_melds: open_hand_fixed_melds)
    end
  end
end
