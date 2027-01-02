# frozen_string_literal: true

# Brute-force shanten, effective tiles, and discards over the 27 tile kinds of sanma.
# Works on plain arrays of 34 tile counts and shares no code or table with the library.
class SanmaOracle
  KINDS = [0, 8, *9..33].freeze
  ORPHANS = [0, 8, 9, 17, 18, 26, *27..33].freeze
  MAX_COPIES = 4
  MELDS = 4
  UNREACHABLE = 99

  def initialize
    @missing_by_suit = {}
  end

  def shanten(counts, fixed_meld_count)
    return regular(counts, fixed_meld_count) if fixed_meld_count.positive?

    [regular(counts, 0), chiitoitsu(counts), kokushi(counts)].min
  end

  # Tiles missing for the closest hand of 4 melds and a head, minus one.
  def regular(counts, fixed_meld_count)
    suits = [
      suit_missing([counts[0], counts[8]], sequences: false),
      suit_missing(counts[9, 9], sequences: true),
      suit_missing(counts[18, 9], sequences: true),
      suit_missing(counts[27, 7], sequences: false)
    ]
    suits.reduce { |left, right| combine(left, right) }[[MELDS - fixed_meld_count, 1]] - 1
  end

  def chiitoitsu(counts)
    KINDS.map { |kind| [2 - counts[kind], 0].max }.min(7).sum - 1
  end

  def kokushi(counts)
    missing_pair = (ORPHANS.any? { |kind| counts[kind] >= 2 }) ? 0 : 1
    ORPHANS.count { |kind| counts[kind].zero? } + missing_pair - 1
  end

  # `meld_counts` holds the copies of each tile in the player's own melds.
  def effective_tiles(counts, fixed_meld_count:, meld_counts:)
    current = shanten(counts, fixed_meld_count)
    return [] if current.negative?

    KINDS.select do |kind|
      (counts[kind] + meld_counts[kind]) < MAX_COPIES &&
        shanten(change(counts, kind:, delta: 1), fixed_meld_count) < current
    end
  end

  def waits(counts, fixed_meld_count:, meld_counts:)
    shanten(counts, fixed_meld_count).zero? ? effective_tiles(counts, fixed_meld_count:, meld_counts:) : []
  end

  def tenpai_discards(counts, fixed_meld_count:, meld_counts:)
    held(counts).select { |kind| waits(change(counts, kind:, delta: -1), fixed_meld_count:, meld_counts:).any? }
  end

  # Discards that reach the lowest shanten. A tenpai with a live wait comes before one without.
  def best_discards(counts, fixed_meld_count:, meld_counts:)
    shanten_after = held(counts).to_h { |kind| [kind, shanten(change(counts, kind:, delta: -1), fixed_meld_count)] }
    lowest = shanten_after.values.min
    live = lowest.zero? ? tenpai_discards(counts, fixed_meld_count:, meld_counts:) : []
    live.any? ? live : shanten_after.select { |_, value| value == lowest }.keys
  end

  private

  def held(counts) = KINDS.select { |kind| counts[kind].positive? }

  def change(counts, kind:, delta:) = counts.dup.tap { |changed| changed[kind] += delta }

  # Fewest missing tiles for each [melds, heads] that one suit can contribute.
  def suit_missing(counts, sequences:)
    @missing_by_suit[[counts, sequences]] ||= search_suit(counts, sequences ? MELDS : 0)
  end

  def search_suit(counts, max_starts)
    # [sequences started one rank below, two ranks below, melds, heads] => missing tiles
    states = { [0, 0, 0, 0] => 0 }
    counts.each { |copies| states = next_rank(states, copies:, max_starts:) }
    finished = states.select { |(below, two_below, _, _), _| (below + two_below).zero? }
    finished.transform_keys { |state| state.last(2) }
  end

  # Chooses a triplet, a head, and the sequences that start at one rank, for every state so far.
  def next_rank(states, copies:, max_starts:)
    states.each_with_object(Hash.new(UNREACHABLE)) do |((below, two_below, melds, heads), missing), best|
      (0..(1 - heads)).each do |head|
        (0..1).each do |triplets|
          needed = below + two_below + (head * 2) + (triplets * 3)
          free = [MAX_COPIES - needed, MELDS - melds - triplets].min
          (0..[free, max_starts].min).each do |starts|
            state = [starts, below, melds + triplets + starts, heads + head]
            total = missing + [needed + starts - copies, 0].max
            best[state] = total if total < best[state]
          end
        end
      end
    end
  end

  def combine(left, right)
    best = Hash.new(UNREACHABLE)
    left.each do |(left_melds, left_heads), left_missing|
      right.each do |(right_melds, right_heads), right_missing|
        groups = [left_melds + right_melds, left_heads + right_heads]
        missing = left_missing + right_missing
        best[groups] = missing if groups[0] <= MELDS && groups[1] <= 1 && missing < best[groups]
      end
    end
    best
  end
end
