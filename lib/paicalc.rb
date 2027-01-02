# frozen_string_literal: true

require_relative "paicalc/version"
require_relative "paicalc/tile"
require_relative "paicalc/hand"
require_relative "paicalc/sanma"
require_relative "paicalc/lut"
require_relative "paicalc/shanten"
require_relative "paicalc/waits"
require_relative "paicalc/furiten"
require_relative "paicalc/scoring"

module PaiCalc
  @players = :four

  class << self
    # Default of every `players:` argument: :four, or :three for sanma.
    attr_reader :players

    # Pre-builds (or loads from binary cache) the suit and zihai lookup tables at startup,
    # and sets the process-wide default of `players:`. Without `players:`, the current default stays.
    def boot!(cache: true, cache_dir: nil, players: @players)
      Sanma.validate_players!(players) unless players == :four
      LUT.build!(cache: cache, cache_dir: cache_dir)
      @players = players
      self
    end
  end
end
