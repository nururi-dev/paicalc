# frozen_string_literal: true

require_relative "test_helper"

class ShantenTest < Minitest::Test
  include PaiCalc

  AGARI = -1
  TENPAI = 0
  RANDOM_TRIAL_COUNT = 500
  RANDOM_SEED = 2026_1205
  CONCENTRATED_POOL_SIZE = 12

  def test_classic_regular_hands
    # Agari (14 tiles)
    manzu, pinzu, souzu, zihai = Hand.parse("123m456p789s11122z")
    assert_equal AGARI, Shanten.calculate(manzu:, pinzu:, souzu:, zihai:)
    assert Shanten.agari?(manzu:, pinzu:, souzu:, zihai:)

    # Tenpai (13 tiles)
    manzu, pinzu, souzu, zihai = Hand.parse("123m456p789s1122z")
    assert_equal TENPAI, Shanten.calculate(manzu:, pinzu:, souzu:, zihai:)
    refute Shanten.agari?(manzu:, pinzu:, souzu:, zihai:)

    # 3-shanten: 2 melds (123m, 456p) + 1 proto-meld (79s) + 0 pairs -> 8 - 4 - 1 - 0 = 3
    manzu, pinzu, souzu, zihai = Hand.parse("123m456p79s12357z")
    assert_equal 3, Shanten.regular(manzu:, pinzu:, souzu:, zihai:)

    # Worst-case 13-tile hand (all isolated: 147m 258p 369s 1234z) -> regular 8-shanten, kokushi 7-shanten
    manzu, pinzu, souzu, zihai = Hand.parse("147m258p369s1234z")
    assert_equal 8, Shanten.regular(manzu:, pinzu:, souzu:, zihai:)
    assert_equal 6, Shanten.chiitoitsu(manzu:, pinzu:, souzu:, zihai:)
    assert_equal 7, Shanten.kokushi(manzu:, pinzu:, souzu:, zihai:)
    assert_equal 6, Shanten.calculate(manzu:, pinzu:, souzu:, zihai:)
  end

  def test_four_of_a_kind_edge_cases
    # 4 copies of 4z + 3 melds -> cannot wait on a 5th 4z -> 1-shanten, not tenpai
    manzu, pinzu, souzu, zihai = Hand.parse("111m222p333s4444z")
    assert_equal 1, Shanten.regular(manzu:, pinzu:, souzu:, zihai:)
    assert_equal 1, Shanten.calculate(manzu:, pinzu:, souzu:, zihai:)

    # 1111m 234p 567p 789s -> 111m + 1m cannot pair with a 5th 1m -> 1-shanten
    manzu, pinzu, souzu, zihai = Hand.parse("1111m234567p789s")
    assert_equal 1, Shanten.regular(manzu:, pinzu:, souzu:, zihai:)

    # 1111m 2222p 3333s 4z -> draw 2m, 3m, 4z -> 111m 123m 222p 333s 44z (3 draws = 2-shanten)
    manzu, pinzu, souzu, zihai = Hand.parse("1111m2222p3333s4z")
    assert_equal 2, Shanten.regular(manzu:, pinzu:, souzu:, zihai:)
    assert_equal 6, Shanten.chiitoitsu(manzu:, pinzu:, souzu:, zihai:)
    assert_equal 2, Shanten.calculate(manzu:, pinzu:, souzu:, zihai:)

    # 1111z 2222z 3333z 4z -> zihai cannot form sequences -> 4 draws = 3-shanten
    manzu, pinzu, souzu, zihai = Hand.parse("1111222233334z")
    assert_equal 3, Shanten.regular(manzu:, pinzu:, souzu:, zihai:)
  end

  def test_complete_hand_with_one_extra_tile_is_agari_in_any_suit
    %w[123456m123456s1p11z 123456m123456p1s11z 123456789m1p11122z].each do |text|
      manzu, pinzu, souzu, zihai = Hand.parse(text)
      assert_equal AGARI, Shanten.regular(manzu:, pinzu:, souzu:, zihai:), text
      assert_equal AGARI, Shanten.calculate(manzu:, pinzu:, souzu:, zihai:), text
    end
  end

  def test_chiitoitsu_and_kokushi
    # Chiitoitsu agari
    manzu, pinzu, souzu, zihai = Hand.parse("1199m2288p3377s11z")
    assert_equal AGARI, Shanten.chiitoitsu(manzu:, pinzu:, souzu:, zihai:)
    assert_equal AGARI, Shanten.calculate(manzu:, pinzu:, souzu:, zihai:)

    # 4-of-a-kind is NOT 2 pairs in Chiitoitsu: 6 distinct kinds, 6 pairs -> 6 - 6 + (7 - 6) = 1
    manzu, pinzu, souzu, zihai = Hand.parse("11112233445566m")
    assert_equal 1, Shanten.chiitoitsu(manzu:, pinzu:, souzu:, zihai:)

    # Kokushi 13-way tenpai
    manzu, pinzu, souzu, zihai = Hand.parse("19m19p19s1234567z")
    assert_equal TENPAI, Shanten.kokushi(manzu:, pinzu:, souzu:, zihai:)
    assert_equal TENPAI, Shanten.calculate(manzu:, pinzu:, souzu:, zihai:)

    # Kokushi agari
    manzu, pinzu, souzu, zihai = Hand.parse("119m19p19s1234567z")
    assert_equal AGARI, Shanten.kokushi(manzu:, pinzu:, souzu:, zihai:)
    assert_equal AGARI, Shanten.calculate(manzu:, pinzu:, souzu:, zihai:)
  end

  def test_fixed_melds_shanten
    # 1 fixed meld (10 standing tiles) -> 3 melds + 1 head needed
    manzu, pinzu, souzu, zihai = Hand.parse("123m456p789s1z")
    assert_equal TENPAI, Shanten.calculate(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count: 1)
    assert_equal AGARI, Shanten.calculate(manzu:, pinzu:, souzu:, zihai: Hand.add_tile(zihai, 0), fixed_meld_count: 1)

    # 4 fixed melds (1 standing tile) -> only 1 head needed
    manzu, pinzu, souzu, zihai = Hand.parse("5m")
    assert_equal TENPAI, Shanten.calculate(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count: 4)
    assert_equal AGARI, Shanten.calculate(manzu: Hand.add_tile(manzu, 4), pinzu:, souzu:, zihai:, fixed_meld_count: 4)

    # Open hand ignores chiitoitsu & kokushi
    manzu, pinzu, souzu, zihai = Hand.parse("1122334455m")
    assert_equal Shanten.regular(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count: 1),
                 Shanten.calculate(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count: 1)
  end

  def test_agari_forms_matches_individual_checks
    cases = [
      ["234m456p678s34588s", 0, Shanten::AGARI_REGULAR],
      ["1133m2255p4477s11z", 0, Shanten::AGARI_CHIITOITSU],
      ["223344m556677p88s", 0, Shanten::AGARI_REGULAR | Shanten::AGARI_CHIITOITSU],
      ["19m19p19s12345677z", 0, Shanten::AGARI_KOKUSHI],
      ["234m456p678s3458s1z", 0, 0],
      ["234m456p678s88s", 1, Shanten::AGARI_REGULAR],
      ["234m456p678s8s1z", 1, 0],
      ["1122334455m", 1, 0],
      ["55m", 4, Shanten::AGARI_REGULAR]
    ]

    cases.each do |mpsz, fixed_meld_count, expected|
      manzu, pinzu, souzu, zihai = Hand.parse(mpsz)
      actual = Shanten.agari_forms(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count:)
      assert_equal expected, actual, "Unexpected agari_forms for #{mpsz} (fixed_meld_count=#{fixed_meld_count})"

      expected_from_individual = 0
      if Shanten.regular(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count:) == AGARI
        expected_from_individual |= Shanten::AGARI_REGULAR
      end
      if fixed_meld_count.zero?
        if Shanten.chiitoitsu(manzu:, pinzu:, souzu:, zihai:) == AGARI
          expected_from_individual |= Shanten::AGARI_CHIITOITSU
        end
        expected_from_individual |= Shanten::AGARI_KOKUSHI if Shanten.kokushi(manzu:, pinzu:, souzu:, zihai:) == AGARI
      end
      assert_equal expected_from_individual, actual,
                   "agari_forms diverged from individual checks for #{mpsz} (fixed_meld_count=#{fixed_meld_count})"
    end
  end

  def test_sparse_suit_shortcuts_match_independent_oracle
    oracle = IndependentShantenOracle.new
    sparse_hands = [
      ["23456m234p56788s", 0],    # 3-suit (z == 0)
      ["234p56788s11122z", 0],    # 3-suit (m == 0)
      ["23456m56788s111z", 0],    # 3-suit (p == 0)
      ["23456m234p11122z", 0],    # 3-suit (s == 0)
      ["2345678m111223z", 0],     # 2-suit Honitsu (p == s == 0)
      ["123456p1112233z", 0],     # 2-suit Honitsu (m == s == 0)
      ["123456m7789999p", 0],     # 2-suit (s == z == 0)
      ["1112345678999m", 0],      # 1-suit Chinitsu (p == s == z == 0)
      ["1111222233334z", 0],      # 1-suit pure zihai with 4-of-a-kinds
      ["1111m", 3],               # 1-suit 4-of-a-kind with 3 fixed melds
      ["5z", 4],                  # 1-suit with 4 fixed melds (required_melds == 0)
      ["", 0]                     # all 4 suits empty
    ]

    sparse_hands.each do |notation, fixed_meld_count|
      manzu, pinzu, souzu, zihai = Hand.parse(notation)
      counts = counts_from_hand(manzu:, pinzu:, souzu:, zihai:)
      expected = oracle.regular_shanten(counts, fixed_meld_count)
      assert_equal expected, Shanten.regular(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count:),
                   "Mismatch on sparse hand #{notation.inspect} (fixed_meld_count=#{fixed_meld_count})"
    end
  end

  # Independent reference oracle: exact minimum missing tiles via direct enumeration of all
  # valid single-suit targets (0..4 per rank), completely independent of the packed LUT code.
  def test_lut_matches_independent_oracle_on_randomized_hands
    oracle = IndependentShantenOracle.new
    rng = Random.new(RANDOM_SEED)

    RANDOM_TRIAL_COUNT.times do |trial|
      fixed_meld_count = trial % 5
      closed_size = (3 * (4 - fixed_meld_count)) + (trial.even? ? 1 : 2)
      concentrated_hand = (trial % 4).zero?
      tile_limit = concentrated_hand ? CONCENTRATED_POOL_SIZE : Tile::TILE_KIND_COUNT

      counts = draw_random_counts(rng, closed_size:, tile_limit:)
      manzu, pinzu, souzu, zihai = encode_hand_from_counts(counts)

      expected_shanten = oracle.regular_shanten(counts, fixed_meld_count)
      actual_shanten = Shanten.regular(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count:)
      formatted = Hand.format(manzu:, pinzu:, souzu:, zihai:)
      assert_equal expected_shanten, actual_shanten,
                   "Mismatch on trial #{trial} (melds=#{fixed_meld_count}, hand=#{formatted})"
    end
  end

  private

  def draw_random_counts(rng, closed_size:, tile_limit:)
    counts = Array.new(Tile::TILE_KIND_COUNT, 0)
    picked = 0
    while picked < closed_size
      tile = rng.rand(tile_limit)
      next unless counts[tile] < 4

      counts[tile] += 1
      picked += 1
    end
    counts
  end

  def encode_hand_from_counts(counts)
    manzu = 0
    pinzu = 0
    souzu = 0
    zihai = 0
    9.times { |rank| counts[rank].times { manzu = Hand.add_tile(manzu, rank) } }
    9.times { |rank| counts[9 + rank].times { pinzu = Hand.add_tile(pinzu, rank) } }
    9.times { |rank| counts[18 + rank].times { souzu = Hand.add_tile(souzu, rank) } }
    7.times { |rank| counts[27 + rank].times { zihai = Hand.add_tile(zihai, rank) } }
    [manzu, pinzu, souzu, zihai]
  end

  def counts_from_hand(manzu:, pinzu:, souzu:, zihai:)
    Array.new(Tile::TILE_KIND_COUNT) { |tile_id| Hand.tile_count_by_id(manzu:, pinzu:, souzu:, zihai:, tile_id:) }
  end

  # Completely independent mathematical oracle computing exact regular shanten by
  # comparing suit count arrays against all valid (meld_count, with_head) target multisets.
  class IndependentShantenOracle
    TARGET_SLOTS = 10
    HEAD_SLOT_OFFSET = 5
    MAX_MELDS = 4
    INFINITY_DISTANCE = 99

    def initialize
      @suit_targets = build_suit_targets
      @zihai_targets = build_zihai_targets
    end

    def regular_shanten(counts, fixed_meld_count)
      manzu_distances = suit_distances(counts[0, 9], @suit_targets)
      pinzu_distances = suit_distances(counts[9, 9], @suit_targets)
      souzu_distances = suit_distances(counts[18, 9], @suit_targets)
      zihai_distances = suit_distances(counts[27, 7], @zihai_targets)

      required_melds = MAX_MELDS - fixed_meld_count
      best = INFINITY_DISTANCE

      (0..required_melds).each do |manzu_melds|
        (0..(required_melds - manzu_melds)).each do |pinzu_melds|
          (0..(required_melds - manzu_melds - pinzu_melds)).each do |souzu_melds|
            zihai_melds = required_melds - manzu_melds - pinzu_melds - souzu_melds
            candidate = minimum_with_head(
              manzu_distances:, pinzu_distances:, souzu_distances:, zihai_distances:,
              manzu_melds:, pinzu_melds:, souzu_melds:, zihai_melds:
            )
            best = candidate if candidate < best
          end
        end
      end

      best - 1
    end

    private

    def build_suit_targets
      targets = Array.new(TARGET_SLOTS) { [] }
      valid_melds = (0...9).map { |rank| [rank, rank, rank] } +
                    (0...7).map { |rank| [rank, rank + 1, rank + 2] }

      enumerate_suit_targets(targets, valid_melds:, meld_count: 0, start_index: 0, counts: Array.new(9, 0))
      targets.each(&:uniq!)
    end

    def enumerate_suit_targets(targets, valid_melds:, meld_count:, start_index:, counts:)
      targets[meld_count] << counts.dup
      9.times do |rank|
        next if counts[rank] > 2

        with_head = counts.dup
        with_head[rank] += 2
        targets[HEAD_SLOT_OFFSET + meld_count] << with_head
      end
      return if meld_count == MAX_MELDS

      (start_index...valid_melds.size).each do |meld_index|
        updated = counts.dup
        valid_addition = true
        valid_melds[meld_index].each do |rank|
          updated[rank] += 1
          valid_addition = false if updated[rank] > 4
        end
        next unless valid_addition

        enumerate_suit_targets(
          targets, valid_melds:, meld_count: meld_count + 1, start_index: meld_index, counts: updated
        )
      end
    end

    def build_zihai_targets
      targets = Array.new(TARGET_SLOTS) { [] }
      enumerate_zihai_targets(targets, meld_count: 0, start_rank: 0, counts: Array.new(7, 0))
      targets
    end

    def enumerate_zihai_targets(targets, meld_count:, start_rank:, counts:)
      targets[meld_count] << counts.dup
      7.times do |rank|
        next unless counts[rank].zero?

        with_head = counts.dup
        with_head[rank] = 2
        targets[HEAD_SLOT_OFFSET + meld_count] << with_head
      end
      return if meld_count == MAX_MELDS

      (start_rank...7).each do |rank|
        updated = counts.dup
        updated[rank] = 3
        enumerate_zihai_targets(targets, meld_count: meld_count + 1, start_rank: rank + 1, counts: updated)
      end
    end

    def suit_distances(suit_counts, targets_by_slot)
      targets_by_slot.map do |target_list|
        best = INFINITY_DISTANCE
        target_list.each do |target|
          missing = count_missing_tiles(suit_counts, target)
          best = missing if missing < best
          break if best.zero?
        end
        best
      end
    end

    def count_missing_tiles(suit_counts, target)
      missing = 0
      index = 0
      while index < suit_counts.size
        deficit = target[index] - suit_counts[index]
        missing += deficit if deficit.positive?
        index += 1
      end
      missing
    end

    def minimum_with_head(
      manzu_distances:, pinzu_distances:, souzu_distances:, zihai_distances:,
      manzu_melds:, pinzu_melds:, souzu_melds:, zihai_melds:
    )
      [
        manzu_distances[HEAD_SLOT_OFFSET + manzu_melds] + pinzu_distances[pinzu_melds] +
          souzu_distances[souzu_melds] + zihai_distances[zihai_melds],
        manzu_distances[manzu_melds] + pinzu_distances[HEAD_SLOT_OFFSET + pinzu_melds] +
          souzu_distances[souzu_melds] + zihai_distances[zihai_melds],
        manzu_distances[manzu_melds] + pinzu_distances[pinzu_melds] +
          souzu_distances[HEAD_SLOT_OFFSET + souzu_melds] + zihai_distances[zihai_melds],
        manzu_distances[manzu_melds] + pinzu_distances[pinzu_melds] +
          souzu_distances[souzu_melds] + zihai_distances[HEAD_SLOT_OFFSET + zihai_melds]
      ].min
    end
  end
end
