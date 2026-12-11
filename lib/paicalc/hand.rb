# frozen_string_literal: true

module PaiCalc
  # Bit-packed Fixnum representation for suits (Manzu/Pinzu/Souzu/Zihai)
  # and fixed melds (open melds and closed quads).
  #
  # Suit Integer Layout (55 bits, positive Fixnum < 2^62):
  #   bits  0..20 (21 bits): Base-5 LUT index (0 .. 5^9 - 1 = 1,953,124)
  #   bits 21..47 (27 bits): 3-bit tile count per rank (rank r at bit 21 + 3*r, values 0..4)
  #   bits 48..52 ( 5 bits): Total tile count in this suit (0..14)
  #   bits 53..54 ( 2 bits): Red dora count in this suit (0..3)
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
    # --- Tile Space & Suit Offsets ---
    SUIT_RANK_COUNT = 9
    ZIHAI_RANK_COUNT = 7
    TILE_KIND_COUNT = 34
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

    MANZU_OFFSET = 0
    PINZU_OFFSET = 9
    SOUZU_OFFSET = 18
    ZIHAI_OFFSET = 27

    EAST_TILE = 27
    NORTH_TILE = 30
    DRAGON_START = 31
    WHITE_DRAGON_TILE = 31
    GREEN_DRAGON_TILE = 32
    RED_DRAGON_TILE = 33

    TERMINAL_LOW_RANK = 0
    RED_DORA_RANK = 4
    SEQUENCE_MAX_START_RANK = 6
    TERMINAL_HIGH_RANK = 8

    # --- Suit Bitfield Layout ---
    INDEX_MASK = 0x1FFFFF
    COUNT_SHIFT_BASE = 21
    COUNT_BITS_PER_RANK = 3
    COUNT_MASK = 0x7
    SUIT_COUNTS_MASK = (1 << (SUIT_RANK_COUNT * COUNT_BITS_PER_RANK)) - 1
    ZIHAI_COUNTS_MASK = (1 << (ZIHAI_RANK_COUNT * COUNT_BITS_PER_RANK)) - 1

    SUIT_MASK_9 = (1 << SUIT_RANK_COUNT) - 1
    ZIHAI_MASK_7 = (1 << ZIHAI_RANK_COUNT) - 1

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
      Array.new(SUIT_RANK_COUNT) do |rank|
        (1 << TOTAL_SHIFT) | (1 << (COUNT_SHIFT_BASE + (rank * COUNT_BITS_PER_RANK))) | BASE5_WEIGHTS[rank]
      end.freeze

    RED_DORA_DELTA = TILE_DELTA[RED_DORA_RANK] | RED_DORA_BIT

    # --- Packed Melds Integer Layout (56 bits, positive Fixnum < 2^62) ---
    #   4 meld slots of 13 bits each (bits 0..51):
    #     bits  0.. 5 (6 bits): base tile ID (0..33; lowest tile for chii)
    #     bits  6.. 8 (3 bits): meld type (1..4)
    #     bits  9..10 (2 bits): red dora count in this meld (0..2)
    #     bits 11..12 (2 bits): called-from seat (0=self, 1=shimocha, 2=toimen, 3=kamicha)
    #   bits 52..54 (3 bits): meld count (0..4)
    #   bit  55     (1 bit ): open-hand bit (1 if any meld is not a closed quad)
    MELD_NONE = 0
    MELD_CHII = 1
    MELD_PON = 2
    MELD_OPEN_QUAD = 3
    MELD_CLOSED_QUAD = 4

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

    # --- 34-bit Tile Category Masks ---
    TERMINAL_MASK =
      (1 << (MANZU_OFFSET + TERMINAL_LOW_RANK)) | (1 << (MANZU_OFFSET + TERMINAL_HIGH_RANK)) |
      (1 << (PINZU_OFFSET + TERMINAL_LOW_RANK)) | (1 << (PINZU_OFFSET + TERMINAL_HIGH_RANK)) |
      (1 << (SOUZU_OFFSET + TERMINAL_LOW_RANK)) | (1 << (SOUZU_OFFSET + TERMINAL_HIGH_RANK))
    ZIHAI_MASK = ZIHAI_MASK_7 << ZIHAI_OFFSET
    NON_SIMPLE_MASK = TERMINAL_MASK | ZIHAI_MASK
    SIMPLE_MASK = ((1 << TILE_KIND_COUNT) - 1) ^ NON_SIMPLE_MASK
    # Green tiles (緑一色): 2s, 3s, 4s, 6s, 8s, Green Dragon
    GREEN_MASK =
      (1 << (SOUZU_OFFSET + 1)) | (1 << (SOUZU_OFFSET + 2)) | (1 << (SOUZU_OFFSET + 3)) |
      (1 << (SOUZU_OFFSET + 5)) | (1 << (SOUZU_OFFSET + 7)) | (1 << GREEN_DRAGON_TILE)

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

    # Returns the tile count (0..4) for a 0..33 tile_id across the four closed suit Fixnums.
    def tile_count_by_id(manzu:, pinzu:, souzu:, zihai:, tile_id:)
      if tile_id < PINZU_OFFSET
        tile_count(manzu, tile_id - MANZU_OFFSET)
      elsif tile_id < SOUZU_OFFSET
        tile_count(pinzu, tile_id - PINZU_OFFSET)
      elsif tile_id < ZIHAI_OFFSET
        tile_count(souzu, tile_id - SOUZU_OFFSET)
      else
        tile_count(zihai, tile_id - ZIHAI_OFFSET)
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
      while rank < SUIT_RANK_COUNT
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS_PER_RANK)
        mask |= (1 << (MANZU_OFFSET + rank)) if ((manzu >> shift) & COUNT_MASK) != 0
        mask |= (1 << (PINZU_OFFSET + rank)) if ((pinzu >> shift) & COUNT_MASK) != 0
        mask |= (1 << (SOUZU_OFFSET + rank)) if ((souzu >> shift) & COUNT_MASK) != 0
        rank += 1
      end

      rank = 0
      while rank < ZIHAI_RANK_COUNT
        shift = COUNT_SHIFT_BASE + (rank * COUNT_BITS_PER_RANK)
        mask |= (1 << (ZIHAI_OFFSET + rank)) if ((zihai >> shift) & COUNT_MASK) != 0
        rank += 1
      end
      mask
    end

    # --- Hot-path Packed Melds Operations (0-alloc Fixnum arithmetic) ---

    def add_meld(type:, base_tile:, melds: 0, red_count: 0, from_seat: 0)
      count = meld_count(melds)
      slot = (base_tile & MELD_BASE_MASK) |
             ((type & MELD_TYPE_MASK) << MELD_TYPE_SHIFT) |
             ((red_count & MELD_RED_MASK) << MELD_RED_SHIFT) |
             ((from_seat & MELD_SEAT_MASK) << MELD_SEAT_SHIFT)

      updated = melds | (slot << (count * MELD_SLOT_BITS))
      cleared_count = updated & ~(MELD_COUNT_MASK << MELD_COUNT_SHIFT)
      result = cleared_count | ((count + 1) << MELD_COUNT_SHIFT)
      result |= MELD_OPEN_BIT if type != MELD_CLOSED_QUAD
      result
    end

    def meld_count(melds) = (melds >> MELD_COUNT_SHIFT) & MELD_COUNT_MASK

    def open_hand?(melds) = melds.anybits?(MELD_OPEN_BIT)

    def menzen?(melds) = melds.nobits?(MELD_OPEN_BIT)

    def meld_slot(melds, index) = (melds >> (index * MELD_SLOT_BITS)) & MELD_SLOT_MASK

    def meld_base_tile(slot) = slot & MELD_BASE_MASK

    def meld_type(slot) = (slot >> MELD_TYPE_SHIFT) & MELD_TYPE_MASK

    def meld_red_count(slot) = (slot >> MELD_RED_SHIFT) & MELD_RED_MASK

    def meld_from_seat(slot) = (slot >> MELD_SEAT_SHIFT) & MELD_SEAT_MASK

    # Counts how many copies of `tile_id` (0..33) are used across all fixed melds
    # (chii, pon, open quad, closed quad) in a 56-bit packed `melds` Fixnum.
    def meld_tile_count(melds, tile_id)
      return 0 if melds.zero?

      copies = 0
      total_melds = meld_count(melds)
      index = 0
      while index < total_melds
        slot = meld_slot(melds, index)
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

    # Parses MPSZ notation (e.g. "123m456p789s1122z", "0m" for red 5m).
    # Returns [m, p, s, z] — intended for setup/boundary parsing, NOT hot paths.
    def parse(mpsz)
      validate_mpsz_input!(mpsz)

      m = p = s = z = 0
      digits = []
      running_tiles = 0

      mpsz.each_char do |char|
        case char
        when "0".."9"
          running_tiles += 1
          fail ArgumentError, "Hand exceeds maximum of #{MAX_HAND_TILES} tiles" if running_tiles > MAX_HAND_TILES

          digits << (char.ord - ASCII_ZERO)
        when "m", "p", "s", "z"
          case char
          when "m" then m = append_digits_to_suit(m, digits, char)
          when "p" then p = append_digits_to_suit(p, digits, char)
          when "s" then s = append_digits_to_suit(s, digits, char)
          when "z" then z = append_digits_to_suit(z, digits, char)
          end
          digits.clear
        when " ", "_"
          next
        else
          fail ArgumentError, "Unexpected character in MPSZ: #{char.inspect}"
        end
      end

      fail ArgumentError, "Trailing digits without suit in MPSZ: #{mpsz.inspect}" unless digits.empty?

      [m, p, s, z]
    end

    # Formats a 34-bit tile mask into MPSZ string (for debugging/display).
    def format_mask(mask)
      output = String.new
      append_suit_mask(output, (mask >> MANZU_OFFSET) & SUIT_MASK_9, "m", SUIT_RANK_COUNT)
      append_suit_mask(output, (mask >> PINZU_OFFSET) & SUIT_MASK_9, "p", SUIT_RANK_COUNT)
      append_suit_mask(output, (mask >> SOUZU_OFFSET) & SUIT_MASK_9, "s", SUIT_RANK_COUNT)
      append_suit_mask(output, (mask >> ZIHAI_OFFSET) & ZIHAI_MASK_7, "z", ZIHAI_RANK_COUNT)
      output
    end

    # Formats (manzu, pinzu, souzu, zihai) into MPSZ string (for debugging/display).
    def format(manzu:, pinzu:, souzu:, zihai:)
      output = String.new
      append_suit_hand(output, manzu, "m", SUIT_RANK_COUNT)
      append_suit_hand(output, pinzu, "p", SUIT_RANK_COUNT)
      append_suit_hand(output, souzu, "s", SUIT_RANK_COUNT)
      append_suit_hand(output, zihai, "z", ZIHAI_RANK_COUNT)
      output
    end

    def tile_name(tile_id)
      if tile_id < PINZU_OFFSET
        "#{tile_id - MANZU_OFFSET + 1}m"
      elsif tile_id < SOUZU_OFFSET
        "#{tile_id - PINZU_OFFSET + 1}p"
      elsif tile_id < ZIHAI_OFFSET
        "#{tile_id - SOUZU_OFFSET + 1}s"
      else
        "#{tile_id - ZIHAI_OFFSET + 1}z"
      end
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

    def append_digits_to_suit(suit, digits, suit_char)
      digits.each do |digit|
        if digit.zero?
          fail ArgumentError, "Red dora is invalid in zihai" if suit_char == "z"
          if red_dora_count(suit) >= MAX_RED_DORA_PER_SUIT
            fail ArgumentError,
                 "More than #{MAX_RED_DORA_PER_SUIT} red dora in #{suit_char} " \
                 "(PaiCalc supports #{MAX_RED_DORA_PER_SUIT} red dora per m/p/s suit)"
          end
          if tile_count(suit, RED_DORA_RANK) >= MAX_TILE_COPIES
            fail ArgumentError, "More than #{MAX_TILE_COPIES} copies of 5#{suit_char}"
          end

          suit = add_red_dora(suit)
        else
          rank = digit - 1
          invalid_zihai = (suit_char == "z") && (rank >= ZIHAI_RANK_COUNT)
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

    def append_suit_mask(output, suit_mask, suffix, rank_limit)
      return if suit_mask.zero?

      rank = 0
      while rank < rank_limit
        output << (rank + ASCII_ONE).chr if suit_mask.anybits?(1 << rank)
        rank += 1
      end
      output << suffix
    end
    private_class_method :append_suit_mask

    def append_suit_hand(output, suit, suffix, rank_limit)
      return if suit_total(suit).zero?

      red_count = red_dora_count(suit)
      rank = 0
      while rank < rank_limit
        copies = tile_count(suit, rank)
        render_red_dora = (rank == RED_DORA_RANK) && red_count.positive?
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
