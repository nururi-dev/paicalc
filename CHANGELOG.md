# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added
- Initial Pure Ruby, zero-heap-allocation Riichi Mahjong calculation core (`Hand`, `LUT`, `Shanten`, `Waits`, `Furiten`, `Scoring`).
- On-disk binary cache for precomputed suit and honor lookup tables (`~/.cache/paicalc/`).
- Meld-aware 4-tile exhaustion check in `PaiCalc::Waits` (`waits_mask`, `tenpai?`, `ukeire_mask`, `tenpai_discards_mask`, `best_discards_mask`, `live_tile_count`) and `PaiCalc::Furiten.can_ron?` while preserving empty-wall tenpai (karaten).
- Thin CLI inspection wrapper (`exe/paicalc`).
