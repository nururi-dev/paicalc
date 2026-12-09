# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

## [0.1.0] - 2026-12-08

### Added
- Initial Pure Ruby, zero-heap-allocation Riichi Mahjong calculation core (`Hand`, `LUT`, `Shanten`, `Waits`, `Furiten`, `Scoring`).
- On-disk binary cache for precomputed suit and honor lookup tables (`~/.cache/paicalc/`) with thread-safe initialization and version-bound cache keys.
- Meld-aware 4-tile exhaustion check in `PaiCalc::Waits` (`waits_mask`, `tenpai?`, `ukeire_mask`, `tenpai_discards_mask`, `best_discards_mask`, `live_tile_count`) and `PaiCalc::Furiten.can_ron?` while preserving empty-wall tenpai (karaten).
- Portable CLI inspection wrapper (`paicalc`, including `--version`, `-o/--open-melds`, `-c/--closed-melds`, `--no-cache`).

[Unreleased]: https://github.com/nururi-dev/paicalc/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/nururi-dev/paicalc/releases/tag/v0.1.0
