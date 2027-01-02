# frozen_string_literal: true

require "optparse"
require_relative "../paicalc"

module PaiCalc
  module CLI
    AGARI = Shanten::AGARI
    TENPAI = 0
    MAX_MELDS = Hand::MAX_MELDS
    TILES_PER_MELD = Hand::TILES_PER_MELD
    STANDARD_HAND_TILES = (MAX_MELDS * TILES_PER_MELD) + Hand::HEAD_TILES
    STANDING_TILES_TENPAI_MOD = 1
    STANDING_TILES_DISCARD_MOD = 2
    SEQUENCE_BIT_PATTERN = 0b111
    SEQUENCE_MAX_START_RANK = Tile::SEQUENCE_MAX_START_RANK
    TRIPLET_TILES = Hand::TRIPLET_TILES
    QUAD_TILES = Hand::QUAD_TILES
    CHII_KIND_COUNT = 3
    STDIN_LINE_PADDING_BYTES = 16 # Leading/trailing whitespace + CRLF margin around MPSZ input
    MAX_STDIN_LINE_BYTES = Hand::MAX_MPSZ_BYTES + STDIN_LINE_PADDING_BYTES
    MILLISECOND_THRESHOLD_SECONDS = 0.001
    SECOND_THRESHOLD_SECONDS = 1.0
    MILLISECONDS_PER_SECOND = 1_000.0
    MICROSECONDS_PER_SECOND = 1_000_000.0
    EMPTY_MASK_LABEL = "none"

    module_function

    def run(argv)
      options = parse_options!(argv)
      hands = collect_hands(argv)
      return print_usage if hands.empty?

      fixed_melds, meld_labels = parse_melds_options(options)
      boot_elapsed = measure_boot(cache: options[:cache], players: options[:players])
      boot_source = LUT.loaded_from_cache? ? "cache" : "built"
      hands.each_with_index do |mpsz, index|
        puts if index.positive?
        boot_label = index.zero? ? "#{format_duration(boot_elapsed)}/#{boot_source}" : "in-memory"
        inspect_hand(mpsz, fixed_melds:, meld_labels:, boot_label:)
      end
    rescue OptionParser::ParseError, ArgumentError, EncodingError => e
      warn "Error: #{e.message}"
      exit 1
    end

    def parse_options!(argv)
      options = { open_melds: [], closed_melds: [], cache: true, players: :four }
      parser =
        OptionParser.new do |opts|
          opts.banner = "Usage: paicalc [options] <MPSZ_HAND> [...]"
          opts.separator ""
          opts.separator "Examples:"
          opts.separator "  paicalc 1m588p122456889s1m"
          opts.separator "  paicalc 1112345678999m"
          opts.separator "  paicalc -o 123p,333s -c 4444m 1113z"
          opts.separator "  paicalc --sanma 9m135679p14566s77z"
          opts.separator ""
          opts.on("-o", "--open-melds MELD[,...]", String, "Open meld(s): chii/pon/kan (e.g. 123p,333s)") do |value|
            append_meld_tokens!(options[:open_melds], value)
          end
          opts.on("-c", "--closed-melds MELD[,...]", String, "Closed meld(s): closed quad (e.g. 4444m)") do |value|
            append_meld_tokens!(options[:closed_melds], value)
          end
          opts.on("--sanma", "Three-player rules (no 2m-8m)") do
            options[:players] = :three
          end
          opts.on("--no-cache", "Ignore and bypass the on-disk LUT binary cache") do
            options[:cache] = false
          end
          opts.on("-v", "--version", "Show version") do
            puts "paicalc #{PaiCalc::VERSION}"
            exit 0
          end
          opts.on("-h", "--help", "Show this help") do
            puts opts
            exit 0
          end
        end
      parser.parse!(argv)
      options
    end
    private_class_method :parse_options!

    def append_meld_tokens!(list, value)
      tokens = value.split(",", -1).map(&:strip)
      fail ArgumentError, "meld specification cannot be empty" if tokens.empty? || tokens.any?(&:empty?)

      list.concat(tokens)
    end
    private_class_method :append_meld_tokens!

    def parse_melds_options(options)
      open_tokens = options[:open_melds]
      closed_tokens = options[:closed_melds]
      total_melds = open_tokens.size + closed_tokens.size
      fail ArgumentError, "total melds must be at most #{MAX_MELDS}" if total_melds > MAX_MELDS

      fixed_melds = 0
      open_tokens.each do |token|
        type, base_tile, red_count = parse_open_meld_token(token)
        reject_sanma_chii!(token) if (type == Hand::MELD_CHII) && (options[:players] == :three)
        fixed_melds = Hand.add_meld(fixed_melds:, type:, base_tile:, red_count:)
      end
      closed_tokens.each do |token|
        base_tile, red_count = parse_closed_meld_token(token)
        fixed_melds = Hand.add_meld(fixed_melds:, type: Hand::MELD_CLOSED_QUAD, base_tile:, red_count:)
      end

      [fixed_melds, build_meld_labels(open_tokens, closed_tokens)]
    end
    private_class_method :parse_melds_options

    def reject_sanma_chii!(token)
      fail ArgumentError, "sanma has no chii: correct the meld #{token}, or drop --sanma"
    end
    private_class_method :reject_sanma_chii!

    def parse_open_meld_token(token)
      total, present, kind_count, red_count = meld_token_shape(token)

      if (kind_count == 1) && (total == TRIPLET_TILES)
        [Hand::MELD_PON, present.bit_length - 1, red_count]
      elsif (kind_count == 1) && (total == QUAD_TILES)
        [Hand::MELD_OPEN_QUAD, present.bit_length - 1, red_count]
      elsif (kind_count == CHII_KIND_COUNT) && (total == TILES_PER_MELD) && valid_sequence_mask?(present)
        [Hand::MELD_CHII, present.bit_length - CHII_KIND_COUNT, red_count]
      else
        fail ArgumentError, "invalid open meld: #{token}"
      end
    end
    private_class_method :parse_open_meld_token

    def parse_closed_meld_token(token)
      total, present, kind_count, red_count = meld_token_shape(token)

      fail ArgumentError, "invalid closed meld: #{token}" unless (kind_count == 1) && (total == QUAD_TILES)

      [present.bit_length - 1, red_count]
    end
    private_class_method :parse_closed_meld_token

    def meld_token_shape(token)
      manzu, pinzu, souzu, zihai = Hand.parse(token)
      total = Hand.total_tiles(manzu:, pinzu:, souzu:, zihai:)
      present = Hand.present_mask(manzu:, pinzu:, souzu:, zihai:)
      kind_count = Waits.popcount(present)
      red_count = Hand.red_dora_count(manzu) + Hand.red_dora_count(pinzu) + Hand.red_dora_count(souzu)
      [total, present, kind_count, red_count]
    end
    private_class_method :meld_token_shape

    def valid_sequence_mask?(present)
      base_tile = present.bit_length - CHII_KIND_COUNT
      return false if (base_tile.negative?) || (base_tile >= Tile::ZIHAI_OFFSET)
      return false if (base_tile % Tile::SUIT_RANK_COUNT) > SEQUENCE_MAX_START_RANK

      present == (SEQUENCE_BIT_PATTERN << base_tile)
    end
    private_class_method :valid_sequence_mask?

    def build_meld_labels(open_tokens, closed_tokens)
      labels = []
      labels << "open_melds=#{open_tokens.join(',')}" unless open_tokens.empty?
      labels << "closed_melds=#{closed_tokens.join(',')}" unless closed_tokens.empty?
      labels
    end
    private_class_method :build_meld_labels

    def collect_hands(argv)
      return argv unless argv.empty?
      return [] if $stdin.tty?

      hands = []
      while (line = $stdin.gets("\n", MAX_STDIN_LINE_BYTES))
        if (line.bytesize >= MAX_STDIN_LINE_BYTES) && !line.end_with?("\n")
          fail ArgumentError, "Input line exceeds maximum length (#{MAX_STDIN_LINE_BYTES} bytes)"
        end

        stripped = line.strip
        hands << stripped unless stripped.empty?
      end
      hands
    end
    private_class_method :collect_hands

    def print_usage
      puts "Usage: paicalc [options] <MPSZ_HAND> [...]"
      puts "Try: paicalc --help"
    end
    private_class_method :print_usage

    def measure_boot(cache:, players:)
      started_at = monotonic_now
      PaiCalc.boot!(cache:, players:)
      monotonic_now - started_at
    end
    private_class_method :measure_boot

    def monotonic_now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    private_class_method :monotonic_now

    def active_jit
      return "ZJIT" if defined?(RubyVM::ZJIT) && RubyVM::ZJIT.enabled?
      return "YJIT" if defined?(RubyVM::YJIT) && RubyVM::YJIT.enabled?

      "off"
    end
    private_class_method :active_jit

    def format_duration(seconds)
      if seconds < MILLISECOND_THRESHOLD_SECONDS
        format("%.1f µs", seconds * MICROSECONDS_PER_SECOND)
      elsif seconds < SECOND_THRESHOLD_SECONDS
        format("%.2f ms", seconds * MILLISECONDS_PER_SECOND)
      else
        format("%.3f s", seconds)
      end
    end
    private_class_method :format_duration

    def inspect_hand(mpsz, fixed_melds:, meld_labels:, boot_label:)
      calc_started_at = monotonic_now
      manzu, pinzu, souzu, zihai = Hand.parse(mpsz)
      total_tiles = Hand.total_tiles(manzu:, pinzu:, souzu:, zihai:)
      meld_count = Hand.meld_count(fixed_melds)
      validate_sanma_hand!(manzu, fixed_melds) if PaiCalc.players == :three
      validate_combined_hand!(manzu:, pinzu:, souzu:, zihai:, total_tiles:, fixed_melds:, meld_count:)
      shanten = Shanten.calculate(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count: meld_count)
      shanten_text = format_shanten(manzu:, pinzu:, souzu:, zihai:, meld_count:, shanten:)
      detail_lines = build_detail_lines(manzu:, pinzu:, souzu:, zihai:, fixed_melds:, total_tiles:, shanten:)
      calc_elapsed = monotonic_now - calc_started_at

      tile_noun = noun_for_count(total_tiles, "tile", "tiles")
      hand_details = ["#{total_tiles} #{tile_noun}", *meld_labels].join(", ")
      puts "Hand:    #{Hand.format(manzu:, pinzu:, souzu:, zihai:)} (#{hand_details})"
      puts "Shanten: #{shanten_text}"
      detail_lines.each { |line| puts line }
      puts "Time:    calc=#{format_duration(calc_elapsed)} (boot=#{boot_label}, JIT=#{active_jit})"
    end
    private_class_method :inspect_hand

    def validate_sanma_hand!(manzu, fixed_melds)
      (Tile::M2..Tile::M8).each do |tile_id|
        copies = Hand.tile_count(manzu, tile_id) + Hand.meld_tile_count(fixed_melds, tile_id)
        fail ArgumentError, "sanma has no #{Tile.name(tile_id)}: correct the tile, or drop --sanma" if copies.positive?
      end
    end
    private_class_method :validate_sanma_hand!

    def validate_combined_hand!(manzu:, pinzu:, souzu:, zihai:, total_tiles:, fixed_melds:, meld_count:)
      return if fixed_melds.zero?

      if (total_tiles + (meld_count * TILES_PER_MELD)) > STANDARD_HAND_TILES
        meld_noun = noun_for_count(meld_count, "meld", "melds")
        fail ArgumentError, "hand plus #{meld_count} #{meld_noun} exceeds 4 melds and 1 head"
      end

      Tile::TILE_KIND_COUNT.times do |tile_id|
        combined = Hand.tile_count_by_id(manzu:, pinzu:, souzu:, zihai:, tile_id:) +
                   Hand.meld_tile_count(fixed_melds, tile_id)
        if combined > Hand::MAX_TILE_COPIES
          fail ArgumentError, "too many copies of #{Tile.name(tile_id)} (max #{Hand::MAX_TILE_COPIES})"
        end
      end
    end
    private_class_method :validate_combined_hand!

    def build_detail_lines(manzu:, pinzu:, souzu:, zihai:, fixed_melds:, total_tiles:, shanten:)
      return [] if shanten == AGARI

      tile_mod = total_tiles % TILES_PER_MELD
      if tile_mod == STANDING_TILES_DISCARD_MOD
        discard_candidate_lines(manzu:, pinzu:, souzu:, zihai:, fixed_melds:, shanten:)
      elsif tile_mod == STANDING_TILES_TENPAI_MOD
        [waits_or_effective_tiles_line(manzu:, pinzu:, souzu:, zihai:, fixed_melds:, shanten:)]
      else
        []
      end
    end
    private_class_method :build_detail_lines

    def format_shanten(manzu:, pinzu:, souzu:, zihai:, meld_count:, shanten:)
      label =
        case shanten
        when AGARI then "Agari (-1)"
        when TENPAI then "Tenpai (0)"
        else shanten.to_s
        end
      return label if meld_count.positive?

      regular = Shanten.regular(manzu:, pinzu:, souzu:, zihai:)
      chiitoitsu = Shanten.chiitoitsu(manzu:, pinzu:, souzu:, zihai:)
      kokushi = Shanten.kokushi(manzu:, pinzu:, souzu:, zihai:)
      "#{label} [regular=#{regular}, chiitoitsu=#{chiitoitsu}, kokushi=#{kokushi}]"
    end
    private_class_method :format_shanten

    def waits_or_effective_tiles_line(manzu:, pinzu:, souzu:, zihai:, fixed_melds:, shanten:)
      mask =
        if shanten == TENPAI
          Waits.waits_mask(manzu:, pinzu:, souzu:, zihai:, fixed_melds:)
        else
          Waits.effective_tiles_mask(manzu:, pinzu:, souzu:, zihai:, fixed_melds:)
        end
      acceptances = Waits.acceptances(mask:, manzu:, pinzu:, souzu:, zihai:, fixed_melds:)
      kind_count = Waits.popcount(mask)
      heading = (shanten == TENPAI) ? "Waits:" : "Effective tiles:"
      kind_noun = noun_for_count(kind_count, "kind", "kinds")
      tile_noun = noun_for_count(acceptances, "tile", "tiles")
      format("%-8s %s (%d %s, %d %s)", heading, format_tile_mask(mask), kind_count, kind_noun, acceptances, tile_noun)
    end
    private_class_method :waits_or_effective_tiles_line

    def format_tile_mask(mask)
      mask.zero? ? EMPTY_MASK_LABEL : Tile.format_mask(mask)
    end
    private_class_method :format_tile_mask

    def discard_candidate_lines(manzu:, pinzu:, souzu:, zihai:, fixed_melds:, shanten:)
      discards_mask = Waits.best_discards_mask(manzu:, pinzu:, souzu:, zihai:, fixed_melds:)
      rows = build_discard_rows(manzu:, pinzu:, souzu:, zihai:, fixed_melds:, discards_mask:)
      heading = (shanten == TENPAI) ? "Tenpai discards:" : "Best discards:"
      lines = [heading]
      rows.each do |row|
        acceptances = row[:acceptances]
        tile_noun = noun_for_count(acceptances, "tile", "tiles")
        lines << format("  %s -> %2d %s (%s)", row[:tile], acceptances, tile_noun, row[:effective_tiles])
      end
      lines
    end
    private_class_method :discard_candidate_lines

    def noun_for_count(count, singular, plural)
      (count == 1) ? singular : plural
    end
    private_class_method :noun_for_count

    def build_discard_rows(manzu:, pinzu:, souzu:, zihai:, fixed_melds:, discards_mask:)
      rows = []
      Tile::TILE_KIND_COUNT.times do |tile_id|
        next unless discards_mask.anybits?(1 << tile_id)

        next_manzu, next_pinzu, next_souzu, next_zihai = remove_tile_by_id(manzu:, pinzu:, souzu:, zihai:, tile_id:)
        effective_tiles_mask = Waits.effective_tiles_mask(
          manzu: next_manzu, pinzu: next_pinzu, souzu: next_souzu, zihai: next_zihai, fixed_melds:
        )
        rows << {
          tile_id:,
          tile: Tile.name(tile_id),
          acceptances: Waits.acceptances(
            mask: effective_tiles_mask, manzu:, pinzu:, souzu:, zihai:, fixed_melds:
          ),
          effective_tiles: format_tile_mask(effective_tiles_mask)
        }
      end
      rows.sort_by { |row| [-row[:acceptances], row[:tile_id]] }
    end
    private_class_method :build_discard_rows

    def remove_tile_by_id(manzu:, pinzu:, souzu:, zihai:, tile_id:)
      if tile_id < Tile::PINZU_OFFSET
        [Hand.remove_tile(manzu, tile_id - Tile::MANZU_OFFSET), pinzu, souzu, zihai]
      elsif tile_id < Tile::SOUZU_OFFSET
        [manzu, Hand.remove_tile(pinzu, tile_id - Tile::PINZU_OFFSET), souzu, zihai]
      elsif tile_id < Tile::ZIHAI_OFFSET
        [manzu, pinzu, Hand.remove_tile(souzu, tile_id - Tile::SOUZU_OFFSET), zihai]
      else
        [manzu, pinzu, souzu, Hand.remove_tile(zihai, tile_id - Tile::ZIHAI_OFFSET)]
      end
    end
    private_class_method :remove_tile_by_id
  end
end
