# PaiCalc Project Rules

## Architecture Invariants
- **100% Pure Ruby**: No C extensions, Rust, or FFI. Target latest stable Ruby managed via `mise.toml` (Ruby 4.1+ with `--zjit`).
- **Strict Zero Heap Allocation on Hot Paths**: Every hot-path method (`Hand`, `Shanten`, `Waits`, `Furiten`, `Scoring`) must maintain `GC.stat(:total_allocated_objects)` delta == `0` after ZJIT warmup.
  - Represent suits and melds solely as ≤63-bit packed Fixnums; no `Array`, custom tile/hand objects, `dup`, or `clone` during calculation.
  - Keep shanten calculation O(1) via startup-precomputed LUTs (`5^9` suit entries, `5^7` zihai entries) with zero DFS/recursion.
- **Domain Terminology**: Follow [GLOSSARY.md](GLOSSARY.md) for canonical project terminology.
- **Keyword Arguments**: Methods with 3 or more arguments take keyword arguments, including internal helpers and test helpers.
  - Name local variables after the keywords so that calls can use the `name:` shorthand.
  - The first argument may stay positional when it is clearly what the method acts on (e.g. `yakuhai_tile?(tile, round_wind:, seat_wind:)`).
  - Keep a method positional only when keywords do not improve readability (e.g. `count_peikou_pairs(key0, key1, key2, key3)`) or cost too much latency, and report each such case with its reason.
- **Hot-Path Performance & Readability Guidelines**: When editing or reviewing `lib/` hot paths, follow [docs/hot-path-guidelines.md](docs/hot-path-guidelines.md) for ZJIT-backed tradeoffs (predicate methods, constant shifts, and macro-benchmark verification).

## Linting & Verification
- Never run blind `rubocop -A` (unsafe autocorrect can break bitwise operator precedence or introduce array allocations).
- Before completing any change, run all three checks via `mise`:
  1. `mise exec -- bundle exec rubocop` (must report 0 offenses)
  2. `mise exec -- ruby --zjit -w -Ilib:test -e 'Dir["test/*_test.rb"].sort.each { |f| require File.expand_path(f) }'` (0 warnings, all tests including `ZeroAllocTest` passing)
  3. `mise exec -- ruby --zjit -Ilib bench/benchmark.rb` (verify `alloc=0` across all rows and no ZJIT latency regression)
