# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added
- Sanma (three-player mahjong). `PaiCalc.boot!(players: :three)` makes it the default of the process, and the methods whose answer depends on the rules also take `players:`. Shanten, effective tiles, discards, dora, and points then follow the sanma rules, and 2m-8m or a chii raises `ArgumentError`. Four players stays the default. ([#12](https://github.com/nururi-dev/paicalc/issues/12))
- The `--sanma` option of the `paicalc` command.

### Changed
- `Shanten.calculate` and `Shanten.regular` are more than twice as fast on Ruby 4.1 + ZJIT. ([#2](https://github.com/nururi-dev/paicalc/issues/2))
- `Waits.waits_mask` is more than twice as fast on a four-suit tenpai hand, and takes about 20% less time on a one-suit hand. The effective tile queries take about 45% less, and the discard queries up to about 55% less. ([#2](https://github.com/nururi-dev/paicalc/issues/2), [#6](https://github.com/nururi-dev/paicalc/issues/6), [#8](https://github.com/nururi-dev/paicalc/issues/8))
- The lookup tables take 4.4 MB instead of 16 MB, in memory and in the on-disk cache. A cached `PaiCalc.boot!` takes about 1.4 ms instead of about 22 ms.
- `Waits` queries on a closed agari hand no longer depend on which suits it uses: every tile in the hand can be discarded, and there are no waits. `Waits` is meant for hands that are not complete yet, and the answer used to differ for hands without manzu. ([#1](https://github.com/nururi-dev/paicalc/issues/1))
- `Shanten.regular` and `Shanten.calculate` return -1 for a complete hand with extra tiles, whichever suits it uses.
- **Breaking:** a keyword now takes only one kind of value, so the `melds:` keyword is gone and the old names raise `ArgumentError`.
  - `fixed_melds:` takes the melds that `Hand.add_meld` returns. It replaces `melds:` in `Hand.add_meld`, `Waits`, `Furiten.can_ron?`, and `Scoring`.
  - `fixed_meld_count:` takes the number of melds (0 to 4). It replaces `fixed_melds:` in `Shanten`, and a number passed as `melds:` to `Waits` or `Furiten.can_ron?`.
  - `Waits` queries and `Furiten.can_ron?` take one of the two, and raise `ArgumentError` for both. `Waits.acceptances` takes only `fixed_melds:`, because a number does not say which tiles are gone. It used to ignore a number and return too many tiles.
- The discard rows that the `paicalc` command prints no longer start with `打`: `打 5p  -> 31 tiles` is now `5p -> 31 tiles`.

### Removed
- `PaiCalc::LUT.suit_lut` and `PaiCalc::LUT.zihai_lut`, and the `Shanten` helpers that combined their entries. `LUT.patterns` and `LUT.tables` replace the tables.

## [0.2.0] - 2027-01-01

### Changed
- The `paicalc` command enables ZJIT instead of YJIT, and its `Time:` line reports the active JIT as `JIT=ZJIT`, `JIT=YJIT`, or `JIT=off` instead of `YJIT=on` or `YJIT=off`.

### Removed
- Support for Ruby 3.3, 3.4, and 4.0. The gem now requires Ruby 4.1 or later.

## [0.1.0] - 2026-12-12

### Added
- Initial Pure Ruby, zero-heap-allocation Riichi Mahjong calculation core (`Hand`, `LUT`, `Shanten`, `Waits`, `Furiten`, `Scoring`).
- On-disk binary cache for precomputed suit and zihai lookup tables (`~/.cache/paicalc/`) with thread-safe initialization and version-bound cache keys.
- Meld-aware 4-tile exhaustion check in `PaiCalc::Waits` (`waits_mask`, `tenpai?`, `effective_tiles_mask`, `tenpai_discards_mask`, `best_discards_mask`, `acceptances`) and `PaiCalc::Furiten.can_ron?` while preserving empty-wall tenpai (karaten).
- Portable CLI inspection wrapper (`paicalc`, including `--version`, `-o/--open-melds`, `-c/--closed-melds`, `--no-cache`).

[Unreleased]: https://github.com/nururi-dev/paicalc/compare/v0.2.0...HEAD
[0.2.0]: https://github.com/nururi-dev/paicalc/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/nururi-dev/paicalc/releases/tag/v0.1.0
