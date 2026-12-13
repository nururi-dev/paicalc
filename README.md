# paicalc

A **100% Pure Ruby**, **zero-heap-allocation** Riichi Mahjong calculation engine optimized for YJIT, the JIT (Just-In-Time compiler) built into Ruby.

`paicalc` provides low-level, pure-function calculation primitives for Mahjong game servers, AI search, and efficiency analyzers without any C or Rust extensions, FFI (Foreign Function Interface) bindings, or runtime gem dependencies.

## ... but, Why Ruby?

I am a Rubyist, and I love Ruby. It puts developer happiness first, with readable code and an expressive syntax.

Ruby has long had a reputation for being slow compared with other languages. For pure computation where speed is critical, such as this engine, Ruby is often dismissed as a poor fit. Ruby cannot outperform C or Rust implementations, and it still trails them. But recent work on Ruby performance has narrowed that gap. I wanted to find out how much performance the latest Ruby can deliver, and to show it.

Pure Ruby also has practical benefits. Fast Mahjong engines are usually written in C++ or Rust. A Ruby application then reaches them through a native extension or a separate service. `paicalc` keeps the whole engine in Ruby instead:

- **One process, one language**: A Rails game server or a Ruby bot calls `paicalc` with plain method calls. There is no FFI boundary, no IPC (Inter-Process Communication), and no serialization between your code and the engine.
- **Installs wherever Ruby runs**: The gem needs no compiler toolchain and no prebuilt binary per platform, so a deploy cannot fail on a native-extension build.
- **Readable and debuggable end to end**: Every line, including the lookup-table builder, is Ruby that you can read, step through with `debug`, and patch locally.
- **YJIT makes it fast enough**: The hot paths use only integer arithmetic and allocate nothing, a code shape that YJIT compiles well. About 225 ns per shanten calculation is fast enough for real-time game servers and Monte Carlo search.

## Key Properties

- **100% Pure Ruby & Zero Runtime Dependencies**: Uses only Ruby standard library (`digest`, `fileutils`).
- **Strict Zero Heap Allocation**: After YJIT warms up, calculations create no Ruby objects, so they leave no garbage for the GC (Garbage Collector) to collect. An AI search or a simulation can run millions of shanten or scoring calls without GC pauses, and per-request latency in a game server stays flat. The test suite and the benchmark check every hot path: `Hand` tile operations, `Shanten`, `Waits`, `Furiten`, and `Scoring`.
- **Fast by Design**: A hand is four packed integers, one per suit, so a draw or a discard is one integer addition or subtraction. Shanten is a lookup in precomputed per-suit LUTs (Lookup Tables), and bit-parallel integer arithmetic combines the suits. The cost does not depend on the hand shape. Representative numbers on Ruby 4.0 + YJIT (arm64), from the [benchmark](#benchmark-ruby-4010--yjit-arm64):
  - Shanten: about 225 ns per hand (4.4 million ops/s)
  - Waits: about 1.1 to 1.4 µs per hand
  - Furiten: about 24 ns per check
  - Scoring: about 1.6 µs for a pinfu/tanyao hand, about 14 µs for a complex chinitsu hand
- **Predictable Memory Footprint**: The lookup tables hold about 16 MB of integers per process. `PaiCalc.boot!` loads them in about 25 ms from a 16 MB on-disk cache, or builds them in about 0.7 s on the first run. Process RSS (Resident Set Size) grows by about 32 MB after a cached boot and by about 16 MB after an uncached build. Forked workers share the tables through Copy-on-Write.
- **Shanten to Points**: Covers shanten (regular, chiitoitsu, and kokushi), waits and effective tiles, furiten, and scoring with every yaku, fu, and yakuman.

## Benchmark (Ruby 4.0.10 + YJIT, arm64)

| Operation | Throughput | Latency | Heap Allocations |
|---|---:|---:|---:|
| `PaiCalc.boot!` (binary cache) | — | `22 ms` | startup only |
| `Shanten.regular` (O(1) LUT) | `5,680,205 ops/s` | `176.0 ns/op` | `0` |
| `Shanten.calculate` (O(1) LUT) | `4,444,642 ops/s` | `225.0 ns/op` | `0` |
| `Waits.waits_mask` (4-suit tenpai) | `718,417 ops/s` | `1.39 µs/op` | `0` |
| `Waits.waits_mask` (1-suit chuuren) | `897,424 ops/s` | `1.11 µs/op` | `0` |
| `Furiten.furiten?` (bitwise O(1)) | `41,635,440 ops/s` | `24.0 ns/op` | `0` |
| `Scoring.evaluate` (Pinfu / Tanyao) | `609,466 ops/s` | `1.64 µs/op` | `0` |
| `Scoring.evaluate` (Complex Chinitsu) | `71,515 ops/s` | `13.98 µs/op` | `0` |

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

Pass a hand in MPSZ (Manzu, Pinzu, Souzu, Zihai) notation, where each run of digits ends with its suit letter. A 13-tile hand at tenpai shows its waits. A hand further away shows its effective tiles, the tiles that lower the shanten number, with the count of remaining copies.

Tenpai (a nine-sided chuuren wait):

```console
$ paicalc 1112345678999m
Hand:    1112345678999m (13 tiles)
Shanten: Tenpai (0) [regular=0, chiitoitsu=4, kokushi=10]
Waits:   123456789m (9 kinds, 23 tiles)
Time:    calc=228.0 µs (boot=22.83 ms/cache, YJIT=on)
```

Iishanten (1 away from tenpai):

```console
$ paicalc 23456m24p678s115z
Hand:    23456m24p678s115z (13 tiles)
Shanten: 1 [regular=1, chiitoitsu=5, kokushi=10]
Effective tiles: 147m3p (4 kinds, 15 tiles)
Time:    calc=261.0 µs (boot=22.47 ms/cache, YJIT=on)
```

Ryanshanten (2 away from tenpai):

```console
$ paicalc 2356m2468p678s11z
Hand:    2356m2468p678s11z (13 tiles)
Shanten: 2 [regular=2, chiitoitsu=5, kokushi=11]
Effective tiles: 147m357p (6 kinds, 24 tiles)
Time:    calc=254.0 µs (boot=23.29 ms/cache, YJIT=on)
```

A 14-tile hand lists the best discards, ranked by how many tiles each discard accepts:

```console
$ paicalc 11m588p122456889s
Hand:    11m588p122456889s (14 tiles)
Shanten: 2 [regular=2, chiitoitsu=2, kokushi=9]
Best discards:
  打 5p  -> 31 tiles (1m8p123456789s)
  打 1s  -> 27 tiles (1m58p2456789s)
  打 9s  -> 27 tiles (1m58p1234568s)
  打 4s  -> 15 tiles (5p1569s)
  打 5s  -> 15 tiles (5p1469s)
  打 6s  -> 15 tiles (5p1459s)
  打 2s  -> 14 tiles (1m8p378s)
  打 8s  -> 14 tiles (1m8p237s)
Time:    calc=5.15 ms (boot=22.76 ms/cache, YJIT=on)
```

Open melds (`-o`, here including an open quad) and closed melds (`-c`):

```console
$ paicalc -o 123p,3333s -c 4444m 1113z
Hand:    1113z (4 tiles, open_melds=123p,3333s, closed_melds=4444m)
Shanten: Tenpai (0)
Waits:   3z (1 kind, 3 tiles)
Time:    calc=2.48 ms (boot=19.38 ms/cache, YJIT=on)
```

Skip the on-disk cache and build the lookup tables from scratch:

```console
$ paicalc --no-cache 23456m234p678s11z
Hand:    23456m234p678s11z (13 tiles)
Shanten: Tenpai (0) [regular=0, chiitoitsu=5, kokushi=11]
Waits:   147m (3 kinds, 11 tiles)
Time:    calc=243.0 µs (boot=724.05 ms/built, YJIT=on)

$ paicalc --version
paicalc 0.1.0
```

### Ruby API

```ruby
require "paicalc"

# Preload (or build + cache) the O(1) lookup tables once at startup
PaiCalc.boot!

# Parse MPSZ notation at the boundary (0m = red 5m) -> 4 packed Fixnums + rightmost tile ID
manzu, pinzu, souzu, zihai = PaiCalc::Hand.parse("23456m234p678s11z")

# 1. Exact shanten (-1: agari, 0: tenpai, 1: iishanten, ...)
PaiCalc::Shanten.calculate(manzu:, pinzu:, souzu:, zihai:) # => 0

# 2. Waits & tenpai check (returns 34-bit Fixnum bitmask)
waits = PaiCalc::Waits.waits_mask(manzu:, pinzu:, souzu:, zihai:)
PaiCalc::Tile.format_mask(waits) # => "147m"
PaiCalc::Waits.tenpai?(manzu:, pinzu:, souzu:, zihai:) # => true

# 4-tile self-exhaustion with own melds/closed quads -> excluded from waits (noten if none remain)
PaiCalc::Hand.parse("13m123456p11s").then do |manzu, pinzu, souzu, zihai|
  closed_quad_2m = PaiCalc::Hand.add_meld(
    type: PaiCalc::Hand::MELD_CLOSED_QUAD,
    base_tile: PaiCalc::Tile.parse("2m")
  )
  PaiCalc::Waits.tenpai?(manzu:, pinzu:, souzu:, zihai:, melds: closed_quad_2m) # => false
end

# 3. O(1) Furiten check
discards = PaiCalc::Furiten.record_tile(tile_id: PaiCalc::Tile.parse("9m"))
PaiCalc::Furiten.furiten?(waits_mask: waits, discards_mask: discards) # => false

# 4. Scoring (Riichi Mahjong rules, 高点法; place the winning tile at the end)
PaiCalc::Hand.parse("23567m234p55678s 4m").then do |manzu, pinzu, souzu, zihai, win_tile|
  context = PaiCalc::Scoring.pack_context(
    win_conditions: PaiCalc::Scoring::CONTEXT_TSUMO,
    round_wind: PaiCalc::Scoring::WIND_EAST,
    seat_wind: PaiCalc::Scoring::WIND_SOUTH,
    dora_count: 0 # regular + ura dora only (red dora in hand/melds are auto-counted)
  )
  result = PaiCalc::Scoring.evaluate(manzu:, pinzu:, souzu:, zihai:, win_tile:, context:)
  PaiCalc::Scoring.han(result)          # => 3
  PaiCalc::Scoring.fu(result)           # => 20
  PaiCalc::Scoring.total_points(result) # => 2700
end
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
| Dora / Honba capacity | Dora 6-bit (0..63; `dora_count:` is regular + ura dora only, red dora auto-counted from hand/melds), Honba 8-bit (0..255), clamped without wraparound |

## LUT Binary Cache & API Notes

- **Binary cache**: `PaiCalc.boot!` caches the precomputed LUTs to `~/.cache/paicalc/lut_<digest>.bin` (respecting `XDG_CACHE_HOME` and `PAICALC_CACHE_DIR`). Disable via `PaiCalc.boot!(cache: false)` or `PAICALC_NO_CACHE=1`. Read-only or unwritable filesystems fall back silently to in-memory construction. The digest covers the gem version and the LUT source files, so each gem version uses its own ~16 MB file. When `PaiCalc.boot!` writes a new cache file, it removes the other cache files in the directory (`lut_<digest>.bin` and leftover temp files), so only the current version's file remains. Switching between installed versions therefore rebuilds the cache once per switch. Deleting the cache directory is also safe at any time; the next `PaiCalc.boot!` rebuilds the cache.
- **Multi-process & multi-thread servers**: Call `PaiCalc.boot!` once at process boot (for example, in a Rails initializer before Puma `preload_app!` forks) so workers share the ~16 MB frozen LUTs via Copy-on-Write. On-demand lazy initialization is also thread-safe.
- **Bit layout stability**: Always construct and inspect packed contexts/scores via `Scoring.pack_context` and the unpacker methods (`Scoring.han`, `Scoring.fu`, `Scoring.dealer_pay`, `Scoring.non_dealer_pay`, `Scoring.total_points`, `Scoring.yakuman_count`) rather than relying on internal bit-shift constants.

## Acknowledgments & References

`paicalc` is an independent, from-scratch Pure Ruby implementation without porting or copying external source code. However, its mathematical formulation—exact minimum-missing-tile dynamic programming that handles 4-of-a-kind and isolated-tile corner cases, precomputed suit lookup tables, and min-plus convolution—owes much to the foundational research and public writings of the Japanese Mahjong algorithm community:

- **tomohxx** ([tomohxx/shanten-number](https://github.com/tomohxx/shanten-number)) — Rigorous replacement-distance formulation of shanten calculation and precomputed DP (Dynamic Programming) table techniques addressing 4-of-a-kind and isolated-tile edge cases.
- **Cryolite** ([2025年11月時点における世界最高速の向聴数計算アルゴリズムを開発・実装してしまった件について](https://qiita.com/Cryolite/items/2650ce76ffac925d7876) / [Cryolite/nyanten](https://github.com/Cryolite/nyanten)) — State-of-the-art research and detailed exposition on ultra-fast exact shanten calculation with DP, lookup tables, and SIMD (Single Instruction, Multiple Data) and bit-level optimization, which also inspired adapting branchless SWAR (SIMD Within A Register) convolution and partial-convolution reuse for Pure Ruby / YJIT.
- **あら (ara)** (*あらの（一人）麻雀研究所* / *麻雀C言語プログラム集*) — Pioneering long-standing work popularizing suit lookup tables and Mahjong hand calculation algorithms in the Japanese developer community.
- **zurukumo** ([ネット上の向聴数計算アルゴリズムの知見に勝手に補足する](https://zenn.dev/zurukumo/articles/3439454bad1f0a)) — Clear synthesis of shanten algorithm literature and accelerated lookup-table construction techniques.

Sincere thanks to all of these authors and the broader Mahjong programming community for openly sharing their insights.

Special thanks as well to the **YJIT** and **ZJIT** compiler teams and the wider **Ruby community**—achieving multi-million ops/sec throughput with zero heap allocations in 100% Pure Ruby would not be possible without their continuous work on Ruby's runtime and next-generation JIT compilers.

Finally, heartfelt thanks to **Gemini 4 Neon** and the **Google DeepMind** team. As my greatest collaborator on `paicalc`—driving everything from exploring and proposing the core algorithms to implementing nearly all of the engine—building this together has been a genuine joy.

## Development

```bash
bundle exec rubocop
bundle exec rake test
bundle exec rake bench
```

## License

Released under the [MIT License](LICENSE.txt).
