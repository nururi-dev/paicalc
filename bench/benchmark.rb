# frozen_string_literal: true

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "objspace"
require "paicalc"

WARMUP_ITERATIONS = 1_000
PASS_COUNT = 2
MEASUREMENT_PASS = 1
NANOSECONDS_PER_SECOND = 1_000_000_000.0

puts "=== PaiCalc Pure Ruby Zero-Allocation Benchmark ==="
puts "Ruby: #{RUBY_DESCRIPTION}"
yjit_enabled = defined?(RubyVM::YJIT) && RubyVM::YJIT.enabled?
zjit_enabled = defined?(RubyVM::ZJIT) && RubyVM::ZJIT.enabled?
puts "YJIT: #{yjit_enabled ? 'ENABLED' : 'disabled/unavailable'}"
puts "ZJIT: #{zjit_enabled ? 'ENABLED' : 'disabled/unavailable'}"
puts

# 1. Startup LUT Load / Build
boot_started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
PaiCalc.boot!
boot_finished_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
boot_source = PaiCalc::LUT.loaded_from_cache? ? "cache" : "built"
lut_bytes = ObjectSpace.memsize_of(PaiCalc::LUT.patterns) + ObjectSpace.memsize_of(PaiCalc::LUT.tables)
puts format("[Boot] LUT ready in %.1f ms (%s, %.1f MB)",
            (boot_finished_at - boot_started_at) * 1_000, boot_source, lut_bytes / 1_000_000.0)
puts

def measure(label, iterations)
  # Pass 0 warms up the JIT on the exact same loop/yield callsite; Pass 1 measures.
  started_at = 0.0
  finished_at = 0.0
  allocations_before = 0
  allocations_after = 0
  pass = 0
  while pass < PASS_COUNT
    GC.start if pass == MEASUREMENT_PASS
    iteration = 0
    limit = pass.zero? ? WARMUP_ITERATIONS : iterations
    started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    allocations_before = GC.stat(:total_allocated_objects)
    while iteration < limit
      yield
      iteration += 1
    end
    allocations_after = GC.stat(:total_allocated_objects)
    finished_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    pass += 1
  end

  elapsed = finished_at - started_at
  ops_per_sec = iterations / elapsed
  ns_per_op = (elapsed / iterations) * NANOSECONDS_PER_SECOND
  allocated = allocations_after - allocations_before
  puts format("%-34s %10.0f ops/s | %8.1f ns/op | alloc=%d",
              label, ops_per_sec, ns_per_op, allocated)
end

tenpai_m, tenpai_p, tenpai_s, tenpai_z = PaiCalc::Hand.parse("23456m234p678s11z")
chuuren_m, chuuren_p, chuuren_s, chuuren_z = PaiCalc::Hand.parse("1112345678999m")
chinitsu_m, chinitsu_p, chinitsu_s, chinitsu_z = PaiCalc::Hand.parse("22233344455566m")
pinfu_m, pinfu_p, pinfu_s, pinfu_z = PaiCalc::Hand.parse("234406m234p55678s")

pinfu_context = PaiCalc::Scoring.pack_context(
  win_conditions: PaiCalc::Scoring::CONTEXT_RIICHI | PaiCalc::Scoring::CONTEXT_TSUMO,
  round_wind: PaiCalc::Scoring::WIND_EAST,
  seat_wind: PaiCalc::Scoring::WIND_SOUTH,
  dora_count: 2
)
chinitsu_context = PaiCalc::Scoring.pack_context(
  win_conditions: PaiCalc::Scoring::CONTEXT_TSUMO,
  round_wind: PaiCalc::Scoring::WIND_EAST,
  seat_wind: PaiCalc::Scoring::WIND_SOUTH
)
tenpai_waits_mask = PaiCalc::Waits.waits_mask(
  manzu: tenpai_m, pinzu: tenpai_p, souzu: tenpai_s, zihai: tenpai_z
)
discards_mask = PaiCalc::Furiten.record_tile(tile_id: PaiCalc::Tile::M9)

measure("Shanten.calculate (O(1) LUT)", 200_000) do
  PaiCalc::Shanten.calculate(manzu: tenpai_m, pinzu: tenpai_p, souzu: tenpai_s, zihai: tenpai_z)
end
measure("Shanten.regular (O(1) LUT)", 200_000) do
  PaiCalc::Shanten.regular(manzu: tenpai_m, pinzu: tenpai_p, souzu: tenpai_s, zihai: tenpai_z)
end
measure("Waits.waits_mask (4-suit tenpai)", 20_000) do
  PaiCalc::Waits.waits_mask(manzu: tenpai_m, pinzu: tenpai_p, souzu: tenpai_s, zihai: tenpai_z)
end
measure("Waits.waits_mask (1-suit chuuren)", 20_000) do
  PaiCalc::Waits.waits_mask(manzu: chuuren_m, pinzu: chuuren_p, souzu: chuuren_s, zihai: chuuren_z)
end
measure("Furiten.furiten? (bitwise O(1))", 500_000) do
  PaiCalc::Furiten.furiten?(waits_mask: tenpai_waits_mask, discards_mask:)
end
measure("Scoring.evaluate (Pinfu/Tanyao)", 50_000) do
  PaiCalc::Scoring.evaluate(
    manzu: pinfu_m, pinzu: pinfu_p, souzu: pinfu_s, zihai: pinfu_z,
    win_tile: PaiCalc::Tile::M6, context: pinfu_context
  )
end
measure("Scoring.evaluate (Complex Chin.)", 10_000) do
  PaiCalc::Scoring.evaluate(
    manzu: chinitsu_m, pinzu: chinitsu_p, souzu: chinitsu_s, zihai: chinitsu_z,
    win_tile: PaiCalc::Tile::M5, context: chinitsu_context
  )
end

# Sanma, chosen the way an application does: once, as the default of every call below
PaiCalc.boot!(players: :three)
sanma_m, sanma_p, sanma_s, sanma_z = PaiCalc::Hand.parse("19m2457p13468s12z")
sanma_drawn_m, sanma_drawn_p, sanma_drawn_s, sanma_drawn_z = PaiCalc::Hand.parse("9m135679p14566s77z")
sanma_pinfu_m, sanma_pinfu_p, sanma_pinfu_s, sanma_pinfu_z = PaiCalc::Hand.parse("234067p23455678s")
sanma_context = PaiCalc::Scoring.pack_context(
  win_conditions: PaiCalc::Scoring::CONTEXT_RIICHI | PaiCalc::Scoring::CONTEXT_TSUMO,
  round_wind: PaiCalc::Scoring::WIND_EAST,
  seat_wind: PaiCalc::Scoring::WIND_SOUTH,
  dora_count: 2
)

measure("Sanma Shanten.calculate", 200_000) do
  PaiCalc::Shanten.calculate(manzu: sanma_m, pinzu: sanma_p, souzu: sanma_s, zihai: sanma_z)
end
measure("Sanma Shanten.regular", 200_000) do
  PaiCalc::Shanten.regular(manzu: sanma_m, pinzu: sanma_p, souzu: sanma_s, zihai: sanma_z)
end
measure("Sanma Waits.effective_tiles_mask", 20_000) do
  PaiCalc::Waits.effective_tiles_mask(manzu: sanma_m, pinzu: sanma_p, souzu: sanma_s, zihai: sanma_z)
end
measure("Sanma Waits.best_discards_mask", 20_000) do
  PaiCalc::Waits.best_discards_mask(
    manzu: sanma_drawn_m, pinzu: sanma_drawn_p, souzu: sanma_drawn_s, zihai: sanma_drawn_z
  )
end
measure("Sanma Scoring.evaluate (Pinfu)", 50_000) do
  PaiCalc::Scoring.evaluate(
    manzu: sanma_pinfu_m, pinzu: sanma_pinfu_p, souzu: sanma_pinfu_s, zihai: sanma_pinfu_z,
    win_tile: PaiCalc::Tile::P4, context: sanma_context
  )
end
