# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Fixed
- `Waits.best_discards_mask`, `tenpai_discards_mask`, `effective_tiles_mask`, `waits_mask`, and `tenpai?` return the correct result for a closed agari hand without manzu. ([#1](https://github.com/nururi-dev/paicalc/issues/1))
- `Shanten.regular` and `Shanten.calculate` return -1 for a complete hand with extra tiles, whichever suits it uses.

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
