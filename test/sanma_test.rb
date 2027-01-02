# frozen_string_literal: true

require "open3"
require "rbconfig"
require_relative "test_helper"
require_relative "sanma_oracle"

class SanmaTest < Minitest::Test
  include PaiCalc

  RANDOM_SEED = 2027_0112
  RANDOM_TRIAL_COUNT = 400
  WALL = SanmaOracle::KINDS.flat_map { |kind| [kind] * 4 }.freeze
  MANZU = ([Tile::M1, Tile::M9] * 4).freeze
  MELD_TILES =
    SanmaOracle::KINDS.flat_map do |kind|
      [[Hand::MELD_PON, [kind] * 3], [Hand::MELD_CLOSED_QUAD, [kind] * 4]]
    end.freeze
  EAST_PON = Hand.add_meld(type: Hand::MELD_PON, base_tile: Tile::EAST)
  INVALID_PLAYERS = [3, 4, "three", :two, nil].freeze

  def setup
    @original_players = PaiCalc.players
    @oracle = SanmaOracle.new
  end

  def teardown
    PaiCalc.boot!(players: @original_players)
  end

  # --- Default and override ---

  def test_default_is_four_players
    script = "require 'paicalc'; print PaiCalc.boot!.players"
    stdout, stderr, status = Open3.capture3(RbConfig.ruby, "-I", File.expand_path("../lib", __dir__), "-e", script)
    assert_predicate status, :success?, stderr
    assert_equal "four", stdout
  end

  def test_boot_without_players_keeps_the_default
    PaiCalc.boot!(players: :three)
    PaiCalc.boot!
    assert_equal sanma_answers, answers
    PaiCalc.boot!(players: :four)
    PaiCalc.boot!
    assert_equal four_player_answers, answers
  end

  def test_players_argument_overrides_the_default_in_both_directions
    PaiCalc.boot!(players: :four)
    assert_equal four_player_answers, answers
    assert_equal sanma_answers, answers(players: :three)

    PaiCalc.boot!(players: :three)
    assert_equal sanma_answers, answers
    assert_equal four_player_answers, answers(players: :four)
  end

  def test_invalid_players_raise
    INVALID_PLAYERS.each do |players|
      assert_raises(ArgumentError) { PaiCalc.boot!(players:) }
      assert_equal @original_players, PaiCalc.players

      rule_dependent_calls(players:).each do |name, call|
        assert_raises(ArgumentError, "#{name} with #{players.inspect}") { call.call }
      end
    end
  end

  def test_queries_without_players_do_not_depend_on_the_default
    hand = suits("23456m234p678s11z")
    agari = suits("123456m234p678s11z")
    drawn = suits("23456m234p678s112z")
    meld = Hand.add_meld(type: Hand::MELD_PON, base_tile: Tile::M2)
    drawn_with_meld = suits("34m234p678s112z")

    PaiCalc.boot!(players: :three)
    assert Shanten.agari?(**agari)
    assert_equal Shanten::AGARI_REGULAR, Shanten.agari_forms(**agari)
    assert_equal "147m", Tile.format_mask(Waits.waits_mask(**hand))
    assert Waits.tenpai?(**hand)
    assert_equal "2z", Tile.format_mask(Waits.tenpai_discards_mask(**drawn))
    assert_equal "2z", Tile.format_mask(Waits.tenpai_discards_mask(**drawn_with_meld, fixed_melds: meld))
    assert Furiten.can_ron?(**hand, win_tile: Tile::M4, discards_mask: 0)
  end

  # --- Tiles and melds that sanma does not have ---

  def test_2m_to_8m_raise_in_sanma_only
    (Tile::M2..Tile::M8).each do |tile|
      name = Tile.name(tile)
      hand = suits("#{name}19m123456p11s11z")
      pon = Hand.add_meld(fixed_melds: EAST_PON, type: Hand::MELD_PON, base_tile: tile)
      assert_sanma_rejects("no #{name}: correct the tile", calls_with_hand(hand), calls_with_melds(pon))
    end

    dora_calls = ->(players) { { dora_for: -> { Scoring.dora_for(Tile::M5, players:) } } }
    assert_sanma_rejects("no 5m: correct the tile", dora_calls)
  end

  def test_chii_raises_in_sanma_only
    chii = Hand.add_meld(type: Hand::MELD_CHII, base_tile: Tile::P1)
    second_chii = Hand.add_meld(fixed_melds: EAST_PON, type: Hand::MELD_CHII, base_tile: Tile::S7)
    assert_sanma_rejects("no chii: correct the meld", calls_with_melds(chii), calls_with_melds(second_chii))
  end

  def test_other_melds_are_accepted_in_sanma
    [Hand::MELD_PON, Hand::MELD_OPEN_QUAD, Hand::MELD_CLOSED_QUAD].each do |type|
      [Tile::M1, Tile::M9, Tile::P1, Tile::RED_DRAGON].each do |base_tile|
        calls_with_melds(Hand.add_meld(type:, base_tile:)).call(:three).each_value(&:call)
      end
    end
  end

  # --- Comparison with a brute-force search over the 27 tile kinds ---

  def test_hands_from_the_issue
    hand = suits("11119999m77p345s")
    assert_equal 1, Shanten.calculate(**hand, players: :four)
    assert_equal 2, Shanten.calculate(**hand, players: :three)

    drawn = suits("9m135679p14566s77z")
    kept = suits("9m135679p4566s77z")
    mask = Waits.effective_tiles_mask(**kept, players: :three)
    assert_equal 43, Waits.acceptances(mask:, **drawn)
    kept = suits("135679p14566s77z")
    mask = Waits.effective_tiles_mask(**kept, players: :three)
    assert_equal 47, Waits.acceptances(mask:, **drawn)
  end

  def test_special_hands_match_bruteforce
    %w[
      1111m9999m11112z 1111m222p333p4447z 11119999m77p345s 1111m9999m111122z 11m99m1234567p89s 1111m234567p789s
      1199m2288p3377s1z 1199m2288p337s15z 1111m2288p3377s1z 199m2288p3377s12z 11112222p3333s44z
      19m19p19s1234567z 119m19p19s123456z 19m19p19s12345677z 1999m19p19s123456z 9m19p19s12345677z 1199m19p19s12345z
      119m19p19s1234567z 1199m2288p3377s11z 111999m123p456s11z
      19999m777p22s4444z 1111999m77s3333z
    ].each do |mpsz|
      assert_matches_bruteforce(tiles_of(mpsz), fixed_meld_count: 0)
    end
  end

  def test_random_hands_match_bruteforce
    rng = Random.new(RANDOM_SEED)
    RANDOM_TRIAL_COUNT.times do |trial|
      fixed_meld_count = trial % 5
      # Every other wall is small, so those hands hold many 1m and 9m, up to all four copies.
      wall = trial.even? ? WALL : MANZU + WALL.sample(16, random: rng)
      fixed_melds, meld_tiles = random_melds(rng, fixed_meld_count)
      size = (3 * (4 - fixed_meld_count)) + 1 + (trial / 5 % 2)
      closed = draw(wall.shuffle(random: rng), used: meld_tiles, size:)

      assert_matches_bruteforce(closed, fixed_meld_count:, melds_keyword: { fixed_melds: }, meld_tiles:)
      assert_matches_bruteforce(closed, fixed_meld_count:) if fixed_meld_count.positive?
    end
  end

  def test_random_hands_near_chiitoitsu_and_kokushi_match_bruteforce
    rng = Random.new(RANDOM_SEED)
    200.times do |trial|
      near_chiitoitsu = SanmaOracle::KINDS.sample(6, random: rng) * 2
      near_kokushi = SanmaOracle::ORPHANS.sample(11, random: rng)
      base = trial.even? ? near_chiitoitsu : near_kokushi
      size = 13 + (trial / 2 % 2)
      closed = base + draw(WALL.shuffle(random: rng), used: base, size: size - base.size)
      assert_matches_bruteforce(closed, fixed_meld_count: 0)
    end
  end

  # --- Dora ---

  def test_dora_for_indicator_1m
    assert_equal Tile::M9, Scoring.dora_for(Tile::M1, players: :three)
    assert_equal Tile::M2, Scoring.dora_for(Tile::M1, players: :four)

    (SanmaOracle::KINDS - [Tile::M1]).each do |indicator|
      assert_equal Scoring.dora_for(indicator, players: :four), Scoring.dora_for(indicator, players: :three)
    end
  end

  def test_count_dora_counts_hand_and_melds
    hand = suits("99m123456p11s")
    assert_equal 2, Scoring.count_dora(**hand, dora_indicator: Tile::M1, players: :three)
    assert_equal 0, Scoring.count_dora(**hand, dora_indicator: Tile::M1, players: :four)

    fixed_melds = Hand.add_meld(type: Hand::MELD_PON, base_tile: Tile::M9)
    assert_equal 3, Scoring.count_dora(**suits("123456p11s"), dora_indicator: Tile::M1, fixed_melds:, players: :three)
  end

  # --- Points ---

  # Pinfu + tanyao: 3 han 20 fu with tsumo, 2 han 30 fu with ron.
  # [win, seat wind, honba] => [dealer_pay, non_dealer_pay, total_points]
  POINTS = {
    [:tsumo, Scoring::WIND_EAST, 0] => [0, 1300, 2600],
    [:tsumo, Scoring::WIND_EAST, 1] => [0, 1400, 2800],
    [:tsumo, Scoring::WIND_SOUTH, 0] => [1300, 700, 2000],
    [:tsumo, Scoring::WIND_SOUTH, 1] => [1400, 800, 2200],
    [:ron, Scoring::WIND_EAST, 0] => [2900, 0, 2900],
    [:ron, Scoring::WIND_EAST, 2] => [3300, 0, 3300],
    [:ron, Scoring::WIND_SOUTH, 0] => [2000, 0, 2000],
    [:ron, Scoring::WIND_SOUTH, 2] => [2400, 0, 2400]
  }.freeze

  def test_points
    POINTS.each do |(win, seat_wind, honba), expected|
      win_conditions = (win == :tsumo) ? Scoring::CONTEXT_TSUMO : 0
      context = Scoring.pack_context(win_conditions:, seat_wind:, honba:, players: :three)
      result = Scoring.evaluate(**suits("234567p23455678s"), win_tile: Tile::P4, context:)
      assert_equal expected, payments(result), "#{win}, seat wind #{seat_wind}, #{honba} honba"
    end
  end

  def test_points_of_kokushi_and_chiitoitsu
    context = Scoring.pack_context(
      win_conditions: Scoring::CONTEXT_TSUMO, seat_wind: Scoring::WIND_SOUTH, players: :three
    )
    kokushi = Scoring.evaluate(**suits("19m19p19s12345677z"), win_tile: Tile::M1, context:)
    assert_equal [16_000, 8_000, 24_000], payments(kokushi)

    # Chiitoitsu + tsumo: 3 han 25 fu
    chiitoitsu = Scoring.evaluate(**suits("1199m2288p3377s11z"), win_tile: Tile::M1, context:)
    assert_equal [1600, 800, 2400], payments(chiitoitsu)
  end

  def test_evaluate_reads_the_players_from_the_context
    win_conditions = Scoring::CONTEXT_TSUMO
    hand = suits("234567p23455678s")
    four = Scoring.pack_context(win_conditions:, players: :four)
    three = Scoring.pack_context(win_conditions:, players: :three)
    yaku = Scoring::YAKU_PINFU | Scoring::YAKU_TANYAO | Scoring::YAKU_MENZEN_TSUMO

    %i[four three].each do |players|
      PaiCalc.boot!(players:)
      assert_equal 3900, Scoring.total_points(Scoring.evaluate(**hand, win_tile: Tile::P4, context: four))
      assert_equal 2600, Scoring.total_points(Scoring.evaluate(**hand, win_tile: Tile::P4, context: three))
      assert_equal yaku, Scoring.yaku_mask(**hand, win_tile: Tile::P4, context: three)
    end
  end

  def test_context_fields_do_not_overlap_at_their_limits
    # North is the last wind, and red dragon the last tile, so every field below is at its limit.
    quads = [Tile::P1, Tile::S1, Tile::WHITE_DRAGON, Tile::GREEN_DRAGON]
    fixed_melds =
      quads.reduce(0) do |packed, base_tile|
        Hand.add_meld(fixed_melds: packed, type: Hand::MELD_CLOSED_QUAD, base_tile:)
      end
    context = Scoring.pack_context(
      win_conditions: Scoring::CONTEXT_TSUMO, round_wind: Scoring::WIND_NORTH, seat_wind: Scoring::WIND_NORTH,
      dora_count: 63, honba: 255, players: :three
    )
    result = Scoring.evaluate(**suits("77z"), fixed_melds:, win_tile: Tile::RED_DRAGON, context:)
    assert_equal 2, Scoring.yakuman_count(result) # suukantsu + suuankou tanki
    assert_equal [32_000 + 25_500, 16_000 + 25_500, 48_000 + 51_000], payments(result)
  end

  private

  HAND = "11119999m77p345s"
  DRAWN_HAND = "11119999m77p3457s"
  private_constant :HAND, :DRAWN_HAND

  def rule_dependent_calls(**)
    hand = suits(HAND)
    {
      calculate: -> { Shanten.calculate(**hand, **) },
      regular: -> { Shanten.regular(**hand, **) },
      effective_tiles_mask: -> { Waits.effective_tiles_mask(**hand, **) },
      best_discards_mask: -> { Waits.best_discards_mask(**suits(DRAWN_HAND), **) },
      pack_context: -> { dealer_tsumo_points(**) },
      dora_for: -> { Scoring.dora_for(Tile::M1, **) },
      count_dora: -> { Scoring.count_dora(**hand, dora_indicator: Tile::M1, **) }
    }
  end

  # Each element of `calls` takes the players and returns the calls to check by name.
  def assert_sanma_rejects(reason, *calls)
    calls.each do |calls_for|
      calls_for.call(:four).each_value(&:call)
      calls_for.call(:three).each do |name, call|
        error = assert_raises(ArgumentError, name.to_s) { call.call }
        assert_equal "sanma has #{reason}, or use players: :four", error.message
      end
    end
  end

  def calls_with_hand(hand)
    lambda do |players|
      {
        calculate: -> { Shanten.calculate(**hand, players:) },
        regular: -> { Shanten.regular(**hand, players:) },
        **calls_with_melds(0, hand).call(players)
      }
    end
  end

  def calls_with_melds(fixed_melds, hand = suits("234678s1155z"))
    lambda do |players|
      context = Scoring.pack_context(players:)
      {
        effective_tiles_mask: -> { Waits.effective_tiles_mask(**hand, fixed_melds:, players:) },
        best_discards_mask: -> { Waits.best_discards_mask(**hand, fixed_melds:, players:) },
        count_dora: -> { Scoring.count_dora(**hand, dora_indicator: Tile::M1, fixed_melds:, players:) },
        evaluate: -> { Scoring.evaluate(**hand, win_tile: Tile::S2, context:, fixed_melds:) },
        yaku_mask: -> { Scoring.yaku_mask(**hand, win_tile: Tile::S2, context:, fixed_melds:) }
      }
    end
  end

  def answers(**) = rule_dependent_calls(**).transform_values(&:call)

  def four_player_answers
    {
      calculate: 1, regular: 1,
      effective_tiles_mask: Tile.parse_mask("2378m"), best_discards_mask: Tile.parse_mask("19m7s"),
      pack_context: 3900, dora_for: Tile::M2, count_dora: 0
    }
  end

  def sanma_answers
    {
      calculate: 2, regular: 2,
      effective_tiles_mask: Tile::SANMA_MASK ^ Tile.parse_mask("19m"), best_discards_mask: Tile.parse_mask("19m"),
      pack_context: 2600, dora_for: Tile::M9, count_dora: 4
    }
  end

  def dealer_tsumo_points(**)
    context = Scoring.pack_context(win_conditions: Scoring::CONTEXT_TSUMO, **)
    Scoring.total_points(Scoring.evaluate(**suits("234567p23455678s"), win_tile: Tile::P4, context:))
  end

  def suits(mpsz) = %i[manzu pinzu souzu zihai].zip(Hand.parse(mpsz)).to_h

  def payments(result) = [Scoring.dealer_pay(result), Scoring.non_dealer_pay(result), Scoring.total_points(result)]

  # Takes `size` tiles from the wall in order, skipping a tile once 4 copies are in use.
  def draw(wall, used:, size:)
    drawn = []
    wall.each do |kind|
      break if drawn.size == size

      drawn << kind if (used.count(kind) + drawn.count(kind)) < 4
    end
    drawn
  end

  def random_melds(rng, fixed_meld_count)
    loop do
      melds = MELD_TILES.sample(fixed_meld_count, random: rng)
      meld_tiles = melds.flat_map(&:last)
      next if meld_tiles.tally.values.any? { |copies| copies > 4 }

      fixed_melds =
        melds.reduce(0) { |packed, (type, tiles)| Hand.add_meld(fixed_melds: packed, type:, base_tile: tiles.first) }
      return [fixed_melds, meld_tiles]
    end
  end

  def assert_matches_bruteforce(closed, fixed_meld_count:, melds_keyword: { fixed_meld_count: }, meld_tiles: [])
    counts = tally(closed)
    meld_counts = tally(meld_tiles)
    hand = suits_from(closed)
    message = "#{Hand.format(**hand)}, #{melds_keyword}"

    assert_equal @oracle.shanten(counts, fixed_meld_count),
                 Shanten.calculate(**hand, fixed_meld_count:, players: :three), message
    assert_equal @oracle.regular(counts, fixed_meld_count),
                 Shanten.regular(**hand, fixed_meld_count:, players: :three), message
    assert_tiles @oracle.effective_tiles(counts, fixed_meld_count:, meld_counts:),
                 Waits.effective_tiles_mask(**hand, **melds_keyword, players: :three), message
    assert_tiles @oracle.waits(counts, fixed_meld_count:, meld_counts:),
                 Waits.waits_mask(**hand, **melds_keyword), message
    return unless closed.size % 3 == 2

    assert_tiles @oracle.best_discards(counts, fixed_meld_count:, meld_counts:),
                 Waits.best_discards_mask(**hand, **melds_keyword, players: :three), message
    assert_tiles @oracle.tenpai_discards(counts, fixed_meld_count:, meld_counts:),
                 Waits.tenpai_discards_mask(**hand, **melds_keyword), message
  end

  def assert_tiles(expected_kinds, mask, message)
    assert_equal Tile.format_mask(expected_kinds.sum { |kind| 1 << kind }), Tile.format_mask(mask), message
  end

  def tally(tiles) = Array.new(Tile::TILE_KIND_COUNT) { |kind| tiles.count(kind) }

  def suits_from(tiles)
    suits(tiles.map { |kind| Tile.name(kind) }.join)
  end

  def tiles_of(mpsz)
    hand = suits(mpsz)
    Tile::TILE_KIND_COUNT.times.flat_map { |tile_id| [tile_id] * Hand.tile_count_by_id(**hand, tile_id:) }
  end
end
