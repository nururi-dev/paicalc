# paicalc

A **100% Pure Ruby**, **zero-heap-allocation** Riichi Mahjong calculation engine optimized for Ruby YJIT.

`paicalc` provides low-level, pure-function calculation primitives for Mahjong game servers, AI search, and efficiency analyzers without any C/Rust/FFI extensions or runtime gem dependencies.

## Key Properties

- **100% Pure Ruby & Zero Runtime Dependencies**: Uses only Ruby standard library (`digest`, `fileutils`).
- **Strict Zero Heap Allocation (`alloc = 0`)**: Every hot-path operation (`Hand`, `Shanten`, `Waits`, `Furiten`, `Scoring`) allocates `0` Ruby heap objects after YJIT warmup (`GC.stat(:total_allocated_objects)` delta == 0).
- **Bit-Packed Fixnum Representation**: Each suit (`m`, `p`, `s`, `z`) is a single 55-bit positive Fixnum, and fixed melds (`chii`/`pon`/`open_quad`/`closed_quad`) fit in a single 56-bit Fixnum. A draw (tsumo) or a discard (sutehai) is a single integer addition or subtraction.
- **Exact O(1) Lookup-Table Shanten & SWAR Convolution**: Precomputes full single-suit ($5^9 = 1,953,125$) and zihai ($5^7 = 78,125$) minimum-missing-tile tables at startup (automatic ~25 ms on-disk binary cache) and combines suits via branchless 10-lane SWAR min-plus convolution, empty-suit identity skipping, and 3-suit partial-convolution reuse in `Waits`.
- **Riichi Mahjong Scoring with 高点法**: Iterative, zero-recursion decomposition evaluating all yaku, fu, yakuman, and highest-scoring wait interpretations.

## Benchmark (Ruby 4.0.10 + YJIT, arm64)

| Operation | Throughput | Latency | Heap Allocations |
|---|---:|---:|---:|
| `PaiCalc.boot!` (binary cache) | — | `24 ms` | startup only |
| `Shanten.regular` (O(1) LUT) | `5,674,403 ops/s` | `176.2 ns/op` | `0` |
| `Shanten.calculate` (O(1) LUT) | `4,659,507 ops/s` | `214.6 ns/op` | `0` |
| `Waits.waits_mask` (4-suit tenpai) | `702,667 ops/s` | `1.42 µs/op` | `0` |
| `Waits.waits_mask` (1-suit chuuren) | `881,018 ops/s` | `1.14 µs/op` | `0` |
| `Furiten.furiten?` (bitwise O(1)) | `42,048,608 ops/s` | `23.8 ns/op` | `0` |
| `Scoring.evaluate` (Pinfu / Tanyao) | `510,043 ops/s` | `1.96 µs/op` | `0` |
| `Scoring.evaluate` (Complex Chinitsu) | `71,114 ops/s` | `14.06 µs/op` | `0` |

Run locally via:

```bash
ruby --yjit -Ilib bench/benchmark.rb
```

## Requirements

- **Ruby 3.3+** (**Ruby 4.0+ with `--yjit` recommended** — developed and verified primarily on Ruby 4.0)

## Installation

Add `paicalc` to your `Gemfile`:

```ruby
gem "paicalc"
```

Or install it directly:

```bash
gem install paicalc
```

## Quick Start

### CLI

```console
$ paicalc 1112345678999m
Hand:    1112345678999m (13 tiles)
Shanten: Tenpai (0) [regular=0, chiitoitsu=4, kokushi=10]
Waits:   123456789m (9 kinds, 23 tiles)
Time:    calc=232.0 µs (boot=25.87 ms/cache, YJIT=on)

$ paicalc -o 123p,333s -c 4444m 1113z
Hand:    1113z (4 tiles, open_melds=123p,333s, closed_melds=4444m)
Shanten: Tenpai (0)
Waits:   3z (1 kind, 3 tiles)
Time:    calc=2.65 ms (boot=24.33 ms/cache, YJIT=on)

$ paicalc --no-cache 23456m234p678s11z
Hand:    23456m234p678s11z (13 tiles)
Shanten: Tenpai (0) [regular=0, chiitoitsu=5, kokushi=11]
Waits:   147m (3 kinds, 11 tiles)
Time:    calc=240.0 µs (boot=722.36 ms/built, YJIT=on)

$ paicalc --version
paicalc 0.1.0
```

### Ruby API

```ruby
require "paicalc"

# Preload (or build + cache) the O(1) lookup tables once at startup
PaiCalc.boot!

# Parse MPSZ notation at the boundary (0m = red 5m) -> 4 packed Fixnums
m, p, s, z = PaiCalc::Hand.parse("23456m234p678s11z")

# 1. Exact shanten (-1: agari, 0: tenpai, 1: iishanten, ...)
PaiCalc::Shanten.calculate(m, p, s, z) # => 0

# 2. Waits & tenpai check (returns 34-bit Fixnum bitmask)
waits = PaiCalc::Waits.waits_mask(m, p, s, z)
PaiCalc::Hand.format_mask(waits) # => "147m"
PaiCalc::Waits.tenpai?(m, p, s, z) # => true

# 4-tile self-exhaustion with own melds/closed quads -> excluded from waits (noten if none remain)
m2, p2, s2, z2 = PaiCalc::Hand.parse("13m123456p11s")
closed_quad_2m = PaiCalc::Hand.add_meld(0, PaiCalc::Hand::MELD_CLOSED_QUAD, 1, 0, 0)
PaiCalc::Waits.tenpai?(m2, p2, s2, z2, closed_quad_2m) # => false

# 3. O(1) Furiten check
discards = PaiCalc::Furiten.record_tile(0, 8) # discarded 9m
PaiCalc::Furiten.furiten?(waits, discards) # => false

# 4. Scoring (Riichi Mahjong rules, 高点法)
win_m, win_p, win_s, win_z = PaiCalc::Hand.parse("234567m234p55678s")
context = PaiCalc::Scoring.pack_context(
  PaiCalc::Scoring::CONTEXT_TSUMO,
  0, # round wind: East
  1  # seat wind: South
)
result = PaiCalc::Scoring.evaluate(win_m, win_p, win_s, win_z, 0, 3, context) # win on 4m (tile_id 3)
PaiCalc::Scoring.han(result)          # => 3
PaiCalc::Scoring.fu(result)           # => 20
PaiCalc::Scoring.total_points(result) # => 2700
```

## Supported Ruleset

| Rule | Behavior |
|---|---|
| 4-tile exhaustion (own hand + own melds/closed quads) | Excluded from waits/effective tiles; noten if no other wait remains |
| Empty-wall tenpai (空テン / karaten) | Remains tenpai when 4 copies are only visible in opponents' rivers/melds or dora indicators |
| Kuitan (open Tanyao) | Enabled |
| Open Pinfu-shape (喰い平和形) | 30 fu |
| Double-wind pair (連風雀頭) | +4 fu |
| Kiriage Mangan (切り上げ満貫) | Disabled (4 han 30 fu / 3 han 60 fu stay non-mangan) |
| Kazoe Yakuman (数え役満) | Enabled (13+ han) |
| Single Double Yakuman (単独ダブル役満) | Disabled |
| Composite Yakuman (複合役満) | Enabled |
| Dora / Honba capacity | Dora 6-bit (0..63), Honba 8-bit (0..255), clamped without wraparound |

## LUT Binary Cache & API Notes

- **Binary cache**: `PaiCalc.boot!` caches the precomputed LUTs to `~/.cache/paicalc/lut_<digest>.bin` (respecting `XDG_CACHE_HOME` and `PAICALC_CACHE_DIR`). Disable via `PaiCalc.boot!(cache: false)` or `PAICALC_NO_CACHE=1`. Read-only or unwritable filesystems fall back silently to in-memory construction.
- **Multi-process & multi-thread servers**: Call `PaiCalc.boot!` once at process boot (for example, in a Rails initializer before Puma `preload_app!` forks) so workers share the ~16 MB frozen LUTs via Copy-on-Write. On-demand lazy initialization is also thread-safe.
- **Bit layout stability**: Always construct and inspect packed contexts/scores via `Scoring.pack_context` and the unpacker methods (`Scoring.han`, `Scoring.fu`, `Scoring.dealer_pay`, `Scoring.non_dealer_pay`, `Scoring.total_points`, `Scoring.yakuman_count`) rather than relying on internal bit-shift constants.

## Acknowledgments & References

`paicalc` is an independent, from-scratch Pure Ruby implementation without porting or copying external source code. However, its mathematical formulation—exact minimum-missing-tile dynamic programming that handles 4-of-a-kind and isolated-tile corner cases, precomputed suit lookup tables, and min-plus convolution—owes much to the foundational research and public writings of the Japanese Mahjong algorithm community:

- **tomohxx** ([tomohxx/shanten-number](https://github.com/tomohxx/shanten-number)) — Rigorous replacement-distance formulation of shanten calculation and precomputed DP table techniques addressing 4-of-a-kind and isolated-tile edge cases.
- **Cryolite** ([2025年11月時点における世界最高速の向聴数計算アルゴリズムを開発・実装してしまった件について](https://qiita.com/Cryolite/items/2650ce76ffac925d7876) / [Cryolite/nyanten](https://github.com/Cryolite/nyanten)) — State-of-the-art research and detailed exposition on ultra-fast exact shanten calculation with DP, lookup tables, and SIMD/bit-level optimization, which also inspired adapting branchless SWAR convolution and partial-convolution reuse for Pure Ruby / YJIT.
- **あら (ara)** (*あらの（一人）麻雀研究所* / *麻雀C言語プログラム集*) — Pioneering long-standing work popularizing suit lookup tables and Mahjong hand calculation algorithms in the Japanese developer community.
- **zurukumo** ([ネット上の向聴数計算アルゴリズムの知見に勝手に補足する](https://zenn.dev/zurukumo/articles/3439454bad1f0a)) — Clear synthesis of shanten algorithm literature and accelerated lookup-table construction techniques.

Sincere thanks to all of these authors and the broader Mahjong programming community for openly sharing their insights.

Special thanks as well to the **YJIT** and **ZJIT** compiler teams and the wider **Ruby community**—achieving multi-million ops/sec throughput with zero heap allocations in 100% Pure Ruby would not be possible without their continuous work on Ruby's runtime and next-generation JIT compilers.

## Development

```bash
bundle exec rubocop
bundle exec rake test
bundle exec rake bench
```

## License

Released under the [MIT License](LICENSE.txt).
