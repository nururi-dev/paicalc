# frozen_string_literal: true

require_relative "paicalc/version"
require_relative "paicalc/tile"
require_relative "paicalc/hand"
require_relative "paicalc/lut"
require_relative "paicalc/shanten"
require_relative "paicalc/waits"
require_relative "paicalc/furiten"
require_relative "paicalc/scoring"

module PaiCalc
  # Pre-builds (or loads from binary cache) the suit and zihai lookup tables at startup.
  def self.boot!(cache: true, cache_dir: nil)
    LUT.build!(cache: cache, cache_dir: cache_dir)
    self
  end
end
