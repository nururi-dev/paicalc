# frozen_string_literal: true

require_relative "test_helper"

# Strict Zero-Allocation Verification Suite.
# Every single hot-path calculation MUST allocate EXACTLY 0 Ruby heap objects.
class ZeroAllocTest < Minitest::Test
  include PaiCalc

  PASS_COUNT = 2
  WARMUP_ITERATIONS = 200
  MEASURED_ITERATIONS = 500

  EAST_WIND = 0
  SOUTH_WIND = 1
  TILE_1M = 0
  TILE_4M = 3
  TILE_5M = 4
  TILE_9M = 8
  TILE_2P = 10
  TILE_1S = 18
  TILE_8S = 25
  WHITE_DRAGON_TILE = 31

  def assert_zero_allocations(label)
    # Run the exact same loop body twice: pass 0 warms up YJIT/ICs on this callsite,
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
    m, p, s, z = Hand.parse("12305m456p789s112z")
    assert_zero_allocations("Hand bitwise ops") do
      updated_m = Hand.add_tile(m, TILE_4M)
      updated_m = Hand.remove_tile(updated_m, TILE_4M)
      updated_m = Hand.add_red_dora(updated_m)
      updated_m = Hand.remove_red_dora(updated_m)
      Hand.tile_count(updated_m, TILE_5M)
      Hand.tile_count_by_id(updated_m, p, s, z, TILE_5M)
      Hand.suit_total(updated_m)
      Hand.suit_index(updated_m)
      Hand.red_dora_count(updated_m)
      Hand.present_mask(updated_m, p, s, z)
      melds = Hand.add_meld(0, Hand::MELD_PON, WHITE_DRAGON_TILE, 0, 1)
      Hand.meld_count(melds)
      Hand.meld_tile_count(melds, WHITE_DRAGON_TILE)
      Hand.open_hand?(melds)
    end
  end

  def test_shanten_zero_alloc
    m, p, s, z = Hand.parse("123456m2345p789s")
    honitsu_m, honitsu_p, honitsu_s, honitsu_z = Hand.parse("2345678m111223z")
    chinitsu_m, chinitsu_p, chinitsu_s, chinitsu_z = Hand.parse("1112345678999m")
    kokushi_m, kokushi_p, kokushi_s, kokushi_z = Hand.parse("119m19p19s1234567z")
    open_m, open_p, open_s, open_z = Hand.parse("234m456p678s88s")
    assert_zero_allocations("Shanten.calculate / regular / chiitoitsu / kokushi / agari_forms") do
      Shanten.calculate(m, p, s, z, 0)
      Shanten.regular(m, p, s, z, 0)
      Shanten.calculate(honitsu_m, honitsu_p, honitsu_s, honitsu_z, 0)
      Shanten.regular(chinitsu_m, chinitsu_p, chinitsu_s, chinitsu_z, 0)
      Shanten.chiitoitsu(m, p, s, z)
      Shanten.kokushi(m, p, s, z)
      Shanten.agari?(m, p, s, z, 0)
      Shanten.agari_forms(m, p, s, z, 0)
      Shanten.agari_forms(kokushi_m, kokushi_p, kokushi_s, kokushi_z, 0)
      Shanten.agari_forms(open_m, open_p, open_s, open_z, 1)
    end
  end

  def test_waits_and_furiten_zero_alloc
    tenpai_m, tenpai_p, tenpai_s, tenpai_z = Hand.parse("1112345678999m")
    four_suit_m, four_suit_p, four_suit_s, four_suit_z = Hand.parse("23456m234p678s11z")
    chiitoitsu_m, chiitoitsu_p, chiitoitsu_s, chiitoitsu_z = Hand.parse("1199m2288p3377s1z")
    kokushi_m, kokushi_p, kokushi_s, kokushi_z = Hand.parse("19m19p19s1234567z")
    discard_m, discard_p, discard_s, discard_z = Hand.parse("23m4569p789s11122z")
    discards = Furiten.record_tile(0, TILE_1M)
    turn_river = Furiten.record_tile(0, TILE_9M)

    assert_zero_allocations("Waits.waits_mask / effective_tiles / tenpai_discards / acceptances") do
      waits_mask = Waits.waits_mask(tenpai_m, tenpai_p, tenpai_s, tenpai_z, 0)
      Waits.waits_mask(four_suit_m, four_suit_p, four_suit_s, four_suit_z, 0)
      Waits.waits_mask(chiitoitsu_m, chiitoitsu_p, chiitoitsu_s, chiitoitsu_z, 0)
      Waits.waits_mask(kokushi_m, kokushi_p, kokushi_s, kokushi_z, 0)
      Waits.effective_tiles_mask(tenpai_m, tenpai_p, tenpai_s, tenpai_z, 0)
      Waits.effective_tiles_mask(four_suit_m, four_suit_p, four_suit_s, four_suit_z, 0)
      Waits.tenpai_discards_mask(discard_m, discard_p, discard_s, discard_z, 0)
      Waits.best_discards_mask(discard_m, discard_p, discard_s, discard_z, 0)
      Waits.acceptances(waits_mask, tenpai_m, tenpai_p, tenpai_s, tenpai_z)
      Waits.popcount(waits_mask)
    end

    assert_zero_allocations("Furiten predicates") do
      waits_mask = (1 << TILE_1M) | (1 << TILE_4M)
      Furiten.furiten?(waits_mask, discards, turn_river, 0)
      Furiten.reason(waits_mask, discards, turn_river, 0)
      Furiten.can_ron?(tenpai_m, tenpai_p, tenpai_s, tenpai_z, 0, TILE_5M, discards, turn_river, 0)
    end

    meld_tenpai_m, meld_tenpai_p, meld_tenpai_s, meld_tenpai_z = Hand.parse("23m123456p11s")
    meld_discard_m, meld_discard_p, meld_discard_s, meld_discard_z = Hand.parse("134m123456p11s")
    closed_quad_2m = Hand.add_meld(0, Hand::MELD_CLOSED_QUAD, 1, 0, 0)

    assert_zero_allocations("Waits & Furiten with packed melds") do
      waits_mask = Waits.waits_mask(meld_tenpai_m, meld_tenpai_p, meld_tenpai_s, meld_tenpai_z, closed_quad_2m)
      Waits.tenpai?(meld_tenpai_m, meld_tenpai_p, meld_tenpai_s, meld_tenpai_z, closed_quad_2m)
      Waits.effective_tiles_mask(meld_tenpai_m, meld_tenpai_p, meld_tenpai_s, meld_tenpai_z, closed_quad_2m)
      Waits.tenpai_discards_mask(meld_discard_m, meld_discard_p, meld_discard_s, meld_discard_z, closed_quad_2m)
      Waits.best_discards_mask(meld_discard_m, meld_discard_p, meld_discard_s, meld_discard_z, closed_quad_2m)
      Waits.acceptances(
        waits_mask, meld_tenpai_m, meld_tenpai_p, meld_tenpai_s, meld_tenpai_z, 0, 0, 0, 0, closed_quad_2m
      )
      Furiten.can_ron?(meld_tenpai_m, meld_tenpai_p, meld_tenpai_s, meld_tenpai_z, closed_quad_2m, TILE_4M, discards)
    end
  end

  def test_scoring_zero_alloc_regular_complex_chiitoitsu_kokushi
    # Complex multi-decomposition Chinitsu (high branching)
    chinitsu_m, chinitsu_p, chinitsu_s, chinitsu_z = Hand.parse("22233344455566m")
    chinitsu_context = Scoring.pack_context(
      Scoring::CONTEXT_TSUMO | Scoring::CONTEXT_RIICHI, EAST_WIND, SOUTH_WIND, 2, 1
    )

    # Ryanpeikou + Chiitoitsu ambiguity
    ryanpeikou_m, ryanpeikou_p, ryanpeikou_s, ryanpeikou_z = Hand.parse("223344m556677p88s")
    ryanpeikou_context = Scoring.pack_context(Scoring::CONTEXT_TSUMO, EAST_WIND, EAST_WIND, 1, 0)

    # Kokushi
    kokushi_m, kokushi_p, kokushi_s, kokushi_z = Hand.parse("119m19p19s1234567z")
    kokushi_context = Scoring.pack_context(0, EAST_WIND, SOUTH_WIND)

    # Open hand with melds + red dora
    open_m, open_p, open_s, open_z = Hand.parse("340m55s")
    open_hand_fixed_melds = Hand.add_meld(0, Hand::MELD_CHII, TILE_2P, 1, 3)
    open_hand_fixed_melds = Hand.add_meld(open_hand_fixed_melds, Hand::MELD_PON, WHITE_DRAGON_TILE, 0, 1)
    open_hand_fixed_melds = Hand.add_meld(open_hand_fixed_melds, Hand::MELD_CLOSED_QUAD, TILE_1S, 0, 0)
    open_context = Scoring.pack_context(Scoring::CONTEXT_TSUMO | Scoring::CONTEXT_RINSHAN, EAST_WIND, SOUTH_WIND)

    assert_zero_allocations("Scoring.evaluate & yaku_mask (all hand classes)") do
      Scoring.evaluate(chinitsu_m, chinitsu_p, chinitsu_s, chinitsu_z, 0, TILE_5M, chinitsu_context)
      Scoring.yaku_mask(chinitsu_m, chinitsu_p, chinitsu_s, chinitsu_z, 0, TILE_5M, chinitsu_context)
      Scoring.evaluate(ryanpeikou_m, ryanpeikou_p, ryanpeikou_s, ryanpeikou_z, 0, TILE_8S, ryanpeikou_context)
      Scoring.yaku_mask(ryanpeikou_m, ryanpeikou_p, ryanpeikou_s, ryanpeikou_z, 0, TILE_8S, ryanpeikou_context)
      Scoring.evaluate(kokushi_m, kokushi_p, kokushi_s, kokushi_z, 0, TILE_1M, kokushi_context)
      Scoring.yaku_mask(kokushi_m, kokushi_p, kokushi_s, kokushi_z, 0, TILE_1M, kokushi_context)
      Scoring.evaluate(open_m, open_p, open_s, open_z, open_hand_fixed_melds, TILE_5M, open_context)
      Scoring.count_dora(open_m, open_p, open_s, open_z, open_hand_fixed_melds, TILE_4M)
      Scoring.count_red_dora(open_m, open_p, open_s, open_hand_fixed_melds)
    end
  end
end
