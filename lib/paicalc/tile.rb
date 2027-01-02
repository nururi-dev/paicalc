# frozen_string_literal: true

module PaiCalc
  # Tile ID constants (0..33), 34-bit category bitmasks, and boundary parsing/formatting utilities.
  #
  # Tile IDs (0..33):
  #    0.. 8: 1m..9m (Manzu)
  #    9..17: 1p..9p (Pinzu)
  #   18..26: 1s..9s (Souzu)
  #   27..33: 1z..7z (East, South, West, North, White, Green, Red)
  module Tile
    # --- Tile Space & Suit Offsets ---
    SUIT_RANK_COUNT = 9
    ZIHAI_RANK_COUNT = 7
    TILE_KIND_COUNT = 34

    MANZU_OFFSET = 0
    PINZU_OFFSET = 9
    SOUZU_OFFSET = 18
    ZIHAI_OFFSET = 27

    TERMINAL_LOW_RANK = 0
    RED_DORA_RANK = 4
    SEQUENCE_MAX_START_RANK = 6
    TERMINAL_HIGH_RANK = 8

    SUIT_MASK_9 = (1 << SUIT_RANK_COUNT) - 1
    ZIHAI_MASK_7 = (1 << ZIHAI_RANK_COUNT) - 1

    # --- Tile IDs (0..33) ---
    M1 = 0
    M2 = 1
    M3 = 2
    M4 = 3
    M5 = 4
    M6 = 5
    M7 = 6
    M8 = 7
    M9 = 8

    P1 = 9
    P2 = 10
    P3 = 11
    P4 = 12
    P5 = 13
    P6 = 14
    P7 = 15
    P8 = 16
    P9 = 17

    S1 = 18
    S2 = 19
    S3 = 20
    S4 = 21
    S5 = 22
    S6 = 23
    S7 = 24
    S8 = 25
    S9 = 26

    Z1 = 27
    Z2 = 28
    Z3 = 29
    Z4 = 30
    Z5 = 31
    Z6 = 32
    Z7 = 33

    EAST = Z1
    SOUTH = Z2
    WEST = Z3
    NORTH = Z4
    DRAGON_START = Z5
    WHITE_DRAGON = Z5
    GREEN_DRAGON = Z6
    RED_DRAGON = Z7

    # --- 34-bit Tile Category Masks ---
    TERMINAL_MASK =
      (1 << M1) | (1 << M9) |
      (1 << P1) | (1 << P9) |
      (1 << S1) | (1 << S9)
    ZIHAI_MASK = ZIHAI_MASK_7 << ZIHAI_OFFSET
    NON_SIMPLE_MASK = TERMINAL_MASK | ZIHAI_MASK
    SIMPLE_MASK = ((1 << TILE_KIND_COUNT) - 1) ^ NON_SIMPLE_MASK
    # The 27 tile kinds of sanma: all but 2m-8m
    SANMA_MASK = ((1 << TILE_KIND_COUNT) - 1) ^ (((1 << M9) - 1) ^ (1 << M1))
    # Green tiles (緑一色): 2s, 3s, 4s, 6s, 8s, Green Dragon
    GREEN_MASK = (1 << S2) | (1 << S3) | (1 << S4) | (1 << S6) | (1 << S8) | (1 << GREEN_DRAGON)

    MAX_MASK_MPSZ_BYTES = 128
    ASCII_ZERO = 48
    ASCII_ONE = 49

    PARSE_TABLE = {
      # MPSZ notation (0m/0p/0s normalize to M5/P5/S5)
      "1m" => M1, "2m" => M2, "3m" => M3, "4m" => M4, "5m" => M5, "0m" => M5,
      "6m" => M6, "7m" => M7, "8m" => M8, "9m" => M9,
      "1p" => P1, "2p" => P2, "3p" => P3, "4p" => P4, "5p" => P5, "0p" => P5,
      "6p" => P6, "7p" => P7, "8p" => P8, "9p" => P9,
      "1s" => S1, "2s" => S2, "3s" => S3, "4s" => S4, "5s" => S5, "0s" => S5,
      "6s" => S6, "7s" => S7, "8s" => S8, "9s" => S9,
      "1z" => Z1, "2z" => Z2, "3z" => Z3, "4z" => Z4, "5z" => Z5, "6z" => Z6, "7z" => Z7,
      # Japanese canonical notation (GLOSSARY.md)
      "1萬" => M1, "2萬" => M2, "3萬" => M3, "4萬" => M4, "5萬" => M5, "0萬" => M5,
      "6萬" => M6, "7萬" => M7, "8萬" => M8, "9萬" => M9,
      "1筒" => P1, "2筒" => P2, "3筒" => P3, "4筒" => P4, "5筒" => P5, "0筒" => P5,
      "6筒" => P6, "7筒" => P7, "8筒" => P8, "9筒" => P9,
      "1索" => S1, "2索" => S2, "3索" => S3, "4索" => S4, "5索" => S5, "0索" => S5,
      "6索" => S6, "7索" => S7, "8索" => S8, "9索" => S9,
      "東" => EAST, "南" => SOUTH, "西" => WEST, "北" => NORTH,
      "白" => WHITE_DRAGON, "發" => GREEN_DRAGON, "中" => RED_DRAGON,
      # Honor Symbols
      east: EAST, south: SOUTH, west: WEST, north: NORTH,
      ton: EAST, nan: SOUTH, sha: WEST, pei: NORTH,
      white_dragon: WHITE_DRAGON, green_dragon: GREEN_DRAGON, red_dragon: RED_DRAGON,
      white: WHITE_DRAGON, green: GREEN_DRAGON, red: RED_DRAGON,
      haku: WHITE_DRAGON, hatsu: GREEN_DRAGON, chun: RED_DRAGON
    }.freeze

    private_constant :MAX_MASK_MPSZ_BYTES, :ASCII_ZERO, :ASCII_ONE, :PARSE_TABLE

    module_function

    # --- Boundary Parsing & Formatting Utilities ---

    # Parses a single tile specification into a 0..33 tile ID (O(1) frozen Hash lookup).
    # Accepts MPSZ strings ("4m", "0m", "1z"), canonical Japanese strings ("4萬", "東", "發"),
    # and honor Symbols (:east, :ton, :white_dragon, :haku, etc.).
    def parse(input)
      tile_id = PARSE_TABLE[input]
      fail ArgumentError, "Unknown tile: #{input.inspect}" if tile_id.nil?

      tile_id
    end

    # Formats a 0..33 tile ID into MPSZ notation ("1m".."7z").
    def name(tile_id)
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

    # Parses MPSZ notation (e.g. "147m", "9m", "19m19p19s1234567z") into a 34-bit Fixnum tile mask.
    def parse_mask(mpsz)
      validate_mask_input!(mpsz)

      mask = 0
      digits = []

      mpsz.each_char do |char|
        case char
        when "0".."9"
          digits << (char.ord - ASCII_ZERO)
        when "m", "p", "s", "z"
          mask = append_digits_to_mask(mask, digits:, suit_char: char)
          digits.clear
        when " ", "_"
          next
        else
          fail ArgumentError, "Unexpected character in MPSZ: #{char.inspect}"
        end
      end

      fail ArgumentError, "Trailing digits without suit in MPSZ: #{mpsz.inspect}" unless digits.empty?

      mask
    end

    # Formats a 34-bit tile mask into MPSZ string (for debugging/display).
    def format_mask(mask)
      output = String.new
      append_suit_mask(
        output, suit_mask: (mask >> MANZU_OFFSET) & SUIT_MASK_9, suffix: "m", rank_limit: SUIT_RANK_COUNT
      )
      append_suit_mask(
        output, suit_mask: (mask >> PINZU_OFFSET) & SUIT_MASK_9, suffix: "p", rank_limit: SUIT_RANK_COUNT
      )
      append_suit_mask(
        output, suit_mask: (mask >> SOUZU_OFFSET) & SUIT_MASK_9, suffix: "s", rank_limit: SUIT_RANK_COUNT
      )
      append_suit_mask(
        output, suit_mask: (mask >> ZIHAI_OFFSET) & ZIHAI_MASK_7, suffix: "z", rank_limit: ZIHAI_RANK_COUNT
      )
      output
    end

    # --- Private Parsing & Formatting Helpers ---

    def validate_mask_input!(mpsz)
      fail ArgumentError, "MPSZ input must be a String" unless mpsz.is_a?(String)

      valid_string = mpsz.encoding.ascii_compatible? && mpsz.valid_encoding?
      fail ArgumentError, "Invalid encoding or byte sequence in MPSZ input" unless valid_string

      return unless mpsz.bytesize > MAX_MASK_MPSZ_BYTES

      fail ArgumentError, "MPSZ input exceeds maximum length (#{MAX_MASK_MPSZ_BYTES} bytes)"
    end
    private_class_method :validate_mask_input!

    def append_digits_to_mask(mask, digits:, suit_char:)
      offset =
        case suit_char
        when "m" then MANZU_OFFSET
        when "p" then PINZU_OFFSET
        when "s" then SOUZU_OFFSET
        else ZIHAI_OFFSET
        end

      digits.each do |digit|
        if digit.zero?
          fail ArgumentError, "Red dora is invalid in zihai" if suit_char == "z"

          mask |= (1 << (offset + RED_DORA_RANK))
        else
          rank = digit - 1
          invalid_zihai = (suit_char == "z") && (rank >= ZIHAI_RANK_COUNT)
          fail ArgumentError, "Invalid zihai tile #{digit}z" if invalid_zihai

          mask |= (1 << (offset + rank))
        end
      end
      mask
    end
    private_class_method :append_digits_to_mask

    def append_suit_mask(output, suit_mask:, suffix:, rank_limit:)
      return if suit_mask.zero?

      rank = 0
      while rank < rank_limit
        output << (rank + ASCII_ONE).chr if suit_mask.anybits?(1 << rank)
        rank += 1
      end
      output << suffix
    end
    private_class_method :append_suit_mask
  end
end
