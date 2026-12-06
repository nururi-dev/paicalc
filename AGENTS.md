# PaiCalc Project Rules

## Architecture Invariants
- **100% Pure Ruby**: No C extensions, Rust, or FFI. Target latest stable Ruby managed via `mise.toml` (Ruby 4.0+ with `--yjit`).
- **Strict Zero Heap Allocation on Hot Paths**: Every hot-path method (`Hand`, `Shanten`, `Waits`, `Furiten`, `Scoring`) must maintain `GC.stat(:total_allocated_objects)` delta == `0` after YJIT warmup.
  - Represent suits and melds solely as ≤63-bit packed Fixnums; no `Array`, custom tile/hand objects, `dup`, or `clone` during calculation.
  - Keep shanten calculation O(1) via startup-precomputed LUTs (`5^9` suit entries, `5^7` honor entries) with zero DFS/recursion.
- **Domain Terminology**: Use consistent English terms in constants and symbols (`NON_SIMPLE_MASK`, `SEQUENCE`, `TRIPLET`, `QUAD`, `WHITE_DRAGON`, `GREEN_DRAGON`, `RED_DRAGON`).

## Linting & Verification
- Never run blind `rubocop -A` (unsafe autocorrect can break bitwise operator precedence or introduce array allocations).
- Before completing any change, run all three checks via `mise`:
  1. `mise exec -- bundle exec rubocop` (must report 0 offenses)
  2. `mise exec -- ruby --yjit -w -Ilib:test -e 'Dir["test/*_test.rb"].sort.each { |f| require File.expand_path(f) }'` (0 warnings, all tests including `ZeroAllocTest` passing)
  3. `mise exec -- ruby --yjit -Ilib bench/benchmark.rb` (verify `alloc=0` across all rows and no YJIT latency regression)
