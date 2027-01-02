# frozen_string_literal: true

module PaiCalc
  # Bit-packed Fixnum representation for suits (Manzu/Pinzu/Souzu/Zihai)
  # and fixed melds (open melds and closed quads).
  #
  # Suit Integer Layout (55 bits, positive Fixnum < 2^62):
  #   bits  0..20 (21 bits): Base-5 LUT index (0 .. 5^9 - 1 = 1,953,124)
  #   bits 21..47 (27 bits): 3-bit tile count per rank (rank r at bit 21 + 3*r, values 0..4)
  #   bits 48..52 ( 5 bits): Total tile count in this suit (0..14)
  #   bits 53..54 ( 2 bits): Red dora count in this suit (field: 0..3; PaiCalc supports 0..MAX_RED_DORA_PER_SUIT)
  #
  # Because every field has non-overlapping ranges without carry/borrow for valid counts (0..4),
  # a draw (tsumo) or a discard (sutehai) is a single integer addition or subtraction.
  #
  # Tile IDs (0..33):
  #    0.. 8: 1m..9m (Manzu)
  #    9..17: 1p..9p (Pinzu)
  #   18..26: 1s..9s (Souzu)
  #   27..33: 1z..7z (East, South, West, North, White, Green, Red)
  module Hand
    # --- Hand & Meld Limits ---
    MAX_TILE_COPIES = 4
    MAX_RED_DORA_PER_SUIT = 1
    MAX_HAND_TILES = 18
    MAX_MPSZ_BYTES = 128
    MAX_MELDS = 4
    TILES_PER_MELD = 3
    HEAD_TILES = 2
    SEQUENCE_SPAN = 2
    TRIPLET_TILES = 3
    QUAD_TILES = 4

    # --- Suit Bitfield Layout ---
    INDEX_MASK = 0x1FFFFF
    COUNT_SHIFT_BASE = 21
    COUNT_BITS_PER_RANK = 3
    COUNT_MASK = 0x7
    SUIT_COUNTS_MASK = (1 << (Tile::SUIT_RANK_COUNT * COUNT_BITS_PER_RANK)) - 1
    ZIHAI_COUNTS_MASK = (1 << (Tile::ZIHAI_RANK_COUNT * COUNT_BITS_PER_RANK)) - 1
    LOW_TERMINAL_SHIFT = COUNT_SHIFT_BASE + (Tile::TERMINAL_LOW_RANK * COUNT_BITS_PER_RANK)
    HIGH_TERMINAL_SHIFT = COUNT_SHIFT_BASE + (Tile::TERMINAL_HIGH_RANK * COUNT_BITS_PER_RANK)

    TOTAL_SHIFT = 48
    TOTAL_MASK = 0x1F
    RED_DORA_SHIFT = 53
    RED_DORA_MASK = 0x3
    RED_DORA_BIT = 1 << RED_DORA_SHIFT

    BASE5_WEIGHTS = [
      1,
      5,
      25,
      125,
      625,
      3_125,
      15_625,
      78_125,
      390_625
    ].freeze

    # Single addition/subtraction delta updating base-5 index, 3-bit count, and suit total at once.
    TILE_DELTA =
      Array.new(Tile::SUIT_RANK_COUNT) do |rank|
        (1 << TOTAL_SHIFT) | (1 << (COUNT_SHIFT_BASE + (rank * COUNT_BITS_PER_RANK))) | BASE5_WEIGHTS[rank]
      end.freeze

    RED_DORA_DELTA = TILE_DELTA[Tile::RED_DORA_RANK] | RED_DORA_BIT

    # --- Packed Melds Integer Layout (56 bits, positive Fixnum < 2^62) ---
    #   4 meld slots of 13 bits each (bits 0..51):
    #     bits  0.. 5 (6 bits): base tile ID (0..33; lowest tile for chii)
    #     bits  6.. 8 (3 bits): meld type (1..4)
    #     bits  9..10 (2 bits): red dora count in this meld (field: 0..3; PaiCalc supports 0..MAX_RED_DORA_PER_SUIT)
    #     bits 11..12 (2 bits): called-from seat (0=jicha, 1=shimocha, 2=toimen, 3=kamicha)
    #   bits 52..54 (3 bits): meld count (0..4)
    #   bit  55     (1 bit ): open-hand bit (1 if any meld is not a closed quad)
    MELD_NONE = 0
    MELD_CHII = 1
    MELD_PON = 2
    MELD_OPEN_QUAD = 3
    MELD_CLOSED_QUAD = 4

    SEAT_JICHA = 0
    SEAT_SHIMOCHA = 1
    SEAT_TOIMEN = 2
    SEAT_KAMICHA = 3

    MELD_SLOT_BITS = 13
    MELD_SLOT_MASK = (1 << MELD_SLOT_BITS) - 1
    MELD_BASE_MASK = 0x3F
    MELD_TYPE_SHIFT = 6
    MELD_TYPE_MASK = 0x7
    MELD_RED_SHIFT = 9
    MELD_RED_MASK = 0x3
    MELD_SEAT_SHIFT = 11
    MELD_SEAT_MASK = 0x3
    MELD_COUNT_SHIFT = MAX_MELDS * MELD_SLOT_BITS
    MELD_COUNT_BITS = 3
    MELD_COUNT_MASK = (1 << MELD_COUNT_BITS) - 1
    MELD_OPEN_SHIFT = MELD_COUNT_SHIFT + MELD_COUNT_BITS
    MELD_OPEN_BIT = 1 << MELD_OPEN_SHIFT

    ASCII_ZERO = 48
    ASCII_ONE = 49
    private_constant :ASCII_ZERO, :ASCII_ONE

    module_function

    # --- Hot-path Suit Operations (0-alloc Fixnum arithmetic) ---

    def add_tile(suit, rank) = suit + TILE_DELTA[rank]

    def remove_tile(suit, rank) = suit - TILE_DELTA[rank]

    def add_red_dora(suit) = suit + RED_DORA_DELTA

    def remove_red_dora(suit) = suit - RED_DORA_DELTA

    def tile_count(suit, rank) = (suit >> (COUNT_SHIFT_BASE + (rank * COUNT_BITS_PER_RANK))) & COUNT_MASK

    # Returns the tile count (0..4) for a 0..33 tile_id across the four standing-tile suit Fixnums.
    def tile_count_by_id(manzu:, pinzu:, souzu:, zihai:, tile_id:)
      if tile_id < Tile::PINZU_OFFSET
        tile_count(manzu, tile_id - Tile::MANZU_OFFSET)
      elsif tile_id < Tile::SOUZU_OFFSET
        tile_count(pinzu, tile_id - Tile::PINZU_OFFSET)
      elsif tile_id < Tile::ZIHAI_OFFSET
        tile_count(souzu, tile_id - Tile::SOUZU_OFFSET)
      else
        tile_count(zihai, tile_id - Tile::ZIHAI_OFFSET)
      end
    end

    def suit_index(suit) = suit & INDEX_MASK

    def suit_total(suit) = (suit >> TOTAL_SHIFT) & TOTAL_MASK

    def red_dora_count(suit) = (suit >> RED_DORA_SHIFT) & RED_DORA_MASK

    def total_tiles(manzu:, pinzu:, souzu:, zihai:)
      suit_total(manzu) + suit_total(pinzu) + suit_total(souzu) + suit_total(zihai)
    end

    # Returns a 34-bit Fixnum bitmask of tile types present (count >= 1) in standing tiles.
    def present_mask(manzu:, pinzu:, souzu:, zihai:)
      mask = 0
      rank = 0
      while rank < Tile::SUIT_RANK_COUNT
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS_PER_RANK)
        mask |= (1 << (Tile::MANZU_OFFSET + rank)) if ((manzu >> shift) & COUNT_MASK) != 0
        mask |= (1 << (Tile::PINZU_OFFSET + rank)) if ((pinzu >> shift) & COUNT_MASK) != 0
        mask |= (1 << (Tile::SOUZU_OFFSET + rank)) if ((souzu >> shift) & COUNT_MASK) != 0
        rank += 1
      end

      rank = 0
      while rank < Tile::ZIHAI_RANK_COUNT
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS_PER_RANK)
        mask |= (1 << (Tile::ZIHAI_OFFSET + rank)) if ((zihai >> shift) & COUNT_MASK) != 0
        rank += 1
      end
      mask
    end

    # --- Hot-path Packed Melds Operations (0-alloc Fixnum arithmetic) ---

    def add_meld(type:, base_tile:, fixed_melds: 0, red_count: 0, from_seat: SEAT_JICHA)
      count = meld_count(fixed_melds)
      slot = (base_tile & MELD_BASE_MASK) |
             ((type & MELD_TYPE_MASK) << MELD_TYPE_SHIFT) |
             ((red_count & MELD_RED_MASK) << MELD_RED_SHIFT) |
             ((from_seat & MELD_SEAT_MASK) << MELD_SEAT_SHIFT)

      updated = fixed_melds | (slot << (count * MELD_SLOT_BITS))
      cleared_count = updated & ~(MELD_COUNT_MASK << MELD_COUNT_SHIFT)
      result = cleared_count | ((count + 1) << MELD_COUNT_SHIFT)
      result |= MELD_OPEN_BIT if type != MELD_CLOSED_QUAD
      result
    end

    def meld_count(fixed_melds) = (fixed_melds >> MELD_COUNT_SHIFT) & MELD_COUNT_MASK

    def open_hand?(fixed_melds) = (fixed_melds & MELD_OPEN_BIT) != 0

    def menzen?(fixed_melds) = (fixed_melds & MELD_OPEN_BIT) == 0

    def meld_slot(fixed_melds, index) = (fixed_melds >> (index * MELD_SLOT_BITS)) & MELD_SLOT_MASK

    def meld_base_tile(slot) = slot & MELD_BASE_MASK

    def meld_type(slot) = (slot >> MELD_TYPE_SHIFT) & MELD_TYPE_MASK

    def meld_red_count(slot) = (slot >> MELD_RED_SHIFT) & MELD_RED_MASK

    def meld_from_seat(slot) = (slot >> MELD_SEAT_SHIFT) & MELD_SEAT_MASK

    # Counts how many copies of `tile_id` (0..33) are used across all fixed melds
    # (chii, pon, open quad, closed quad) in a 56-bit packed `fixed_melds` Fixnum.
    def meld_tile_count(fixed_melds, tile_id)
      return 0 if fixed_melds.zero?

      copies = 0
      total_melds = meld_count(fixed_melds)
      index = 0
      while index < total_melds
        slot = meld_slot(fixed_melds, index)
        base = meld_base_tile(slot)
        type = meld_type(slot)
        if type == MELD_CHII
          copies += 1 if (tile_id >= base) && (tile_id <= (base + SEQUENCE_SPAN))
        elsif type == MELD_PON
          copies += TRIPLET_TILES if tile_id == base
        elsif type >= MELD_OPEN_QUAD
          copies += QUAD_TILES if tile_id == base
        end
        index += 1
      end
      copies
    end

    # --- Boundary I/O Utilities (for tests, debugging, and API boundary parsing) ---

    # Parses MPSZ notation (e.g. "123m456p789s1122z", "0m" for red 5m, "23567m234p55678s 4m").
    # Returns [manzu, pinzu, souzu, zihai, last_tile] — intended for setup/boundary parsing, NOT hot paths.
    # `last_tile` is the 0..33 tile ID of the rightmost parsed tile (red 5s normalize to 5), or nil if empty.
    def parse(mpsz)
      validate_mpsz_input!(mpsz)

      manzu = pinzu = souzu = zihai = 0
      digits = []
      running_tiles = 0
      last_tile = nil

      mpsz.each_char do |char|
        case char
        when "0".."9"
          running_tiles += 1
          fail ArgumentError, "Hand exceeds maximum of #{MAX_HAND_TILES} tiles" if running_tiles > MAX_HAND_TILES

          digits << (char.ord - ASCII_ZERO)
        when "m", "p", "s", "z"
          case char
          when "m" then manzu = append_digits_to_suit(manzu, digits:, suit_char: char)
          when "p" then pinzu = append_digits_to_suit(pinzu, digits:, suit_char: char)
          when "s" then souzu = append_digits_to_suit(souzu, digits:, suit_char: char)
          when "z" then zihai = append_digits_to_suit(zihai, digits:, suit_char: char)
          end
          last_tile = tile_id_for_digit(digits.last, char) unless digits.empty?
          digits.clear
        when " ", "_"
          next
        else
          fail ArgumentError, "Unexpected character in MPSZ: #{char.inspect}"
        end
      end

      fail ArgumentError, "Trailing digits without suit in MPSZ: #{mpsz.inspect}" unless digits.empty?

      [manzu, pinzu, souzu, zihai, last_tile]
    end

    # Formats (manzu, pinzu, souzu, zihai) into MPSZ string (for debugging/display).
    def format(manzu:, pinzu:, souzu:, zihai:)
      output = String.new
      append_suit_hand(output, suit: manzu, suffix: "m", rank_limit: Tile::SUIT_RANK_COUNT)
      append_suit_hand(output, suit: pinzu, suffix: "p", rank_limit: Tile::SUIT_RANK_COUNT)
      append_suit_hand(output, suit: souzu, suffix: "s", rank_limit: Tile::SUIT_RANK_COUNT)
      append_suit_hand(output, suit: zihai, suffix: "z", rank_limit: Tile::ZIHAI_RANK_COUNT)
      output
    end

    # --- Private Formatting & Parsing Helpers ---

    def validate_mpsz_input!(mpsz)
      fail ArgumentError, "MPSZ input must be a String" unless mpsz.is_a?(String)

      valid_string = mpsz.encoding.ascii_compatible? && mpsz.valid_encoding?
      fail ArgumentError, "Invalid encoding or byte sequence in MPSZ input" unless valid_string

      return unless mpsz.bytesize > MAX_MPSZ_BYTES

      fail ArgumentError, "MPSZ input exceeds maximum length (#{MAX_MPSZ_BYTES} bytes)"
    end
    private_class_method :validate_mpsz_input!

    def append_digits_to_suit(suit, digits:, suit_char:)
      digits.each do |digit|
        if digit.zero?
          fail ArgumentError, "Red dora is invalid in zihai" if suit_char == "z"
          if red_dora_count(suit) >= MAX_RED_DORA_PER_SUIT
            fail ArgumentError,
                 "More than #{MAX_RED_DORA_PER_SUIT} red dora in #{suit_char} " \
                 "(PaiCalc supports #{MAX_RED_DORA_PER_SUIT} red dora per m/p/s suit)"
          end
          if tile_count(suit, Tile::RED_DORA_RANK) >= MAX_TILE_COPIES
            fail ArgumentError, "More than #{MAX_TILE_COPIES} copies of 5#{suit_char}"
          end

          suit = add_red_dora(suit)
        else
          rank = digit - 1
          invalid_zihai = (suit_char == "z") && (rank >= Tile::ZIHAI_RANK_COUNT)
          fail ArgumentError, "Invalid zihai tile #{digit}z" if invalid_zihai
          if tile_count(suit, rank) >= MAX_TILE_COPIES
            fail ArgumentError, "More than #{MAX_TILE_COPIES} copies of #{digit}#{suit_char}"
          end

          suit = add_tile(suit, rank)
        end
      end
      suit
    end
    private_class_method :append_digits_to_suit

    def tile_id_for_digit(digit, suit_char)
      offset =
        case suit_char
        when "m" then Tile::MANZU_OFFSET
        when "p" then Tile::PINZU_OFFSET
        when "s" then Tile::SOUZU_OFFSET
        else Tile::ZIHAI_OFFSET
        end
      rank = digit.zero? ? Tile::RED_DORA_RANK : (digit - 1)
      offset + rank
    end
    private_class_method :tile_id_for_digit

    def append_suit_hand(output, suit:, suffix:, rank_limit:)
      return if suit_total(suit).zero?

      red_count = red_dora_count(suit)
      rank = 0
      while rank < rank_limit
        copies = tile_count(suit, rank)
        render_red_dora = (rank == Tile::RED_DORA_RANK) && red_count.positive?
        if render_red_dora
          red_count.times { output << "0" }
          (copies - red_count).times { output << "5" }
        else
          copies.times { output << (rank + ASCII_ONE).chr }
        end
        rank += 1
      end
      output << suffix
    end
    private_class_method :append_suit_hand
  end
end
