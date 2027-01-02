# frozen_string_literal: true

module PaiCalc
  # Zero-allocation Riichi Mahjong Yaku, Fu, and Point Calculator (bounded 3-suit decomposition search).
  # Implements standard Riichi Mahjong rules with exact 高点法 (highest-scoring interpretation).
  module Scoring
    # --- Imported Tile Space & Suit Layout Constants ---
    AGARI_REGULAR = Shanten::AGARI_REGULAR
    AGARI_CHIITOITSU = Shanten::AGARI_CHIITOITSU
    AGARI_KOKUSHI = Shanten::AGARI_KOKUSHI
    SUIT_RANK_COUNT = Tile::SUIT_RANK_COUNT
    ZIHAI_RANK_COUNT = Tile::ZIHAI_RANK_COUNT
    TILE_KIND_COUNT = Tile::TILE_KIND_COUNT
    MANZU_OFFSET = Tile::MANZU_OFFSET
    PINZU_OFFSET = Tile::PINZU_OFFSET
    SOUZU_OFFSET = Tile::SOUZU_OFFSET
    ZIHAI_OFFSET = Tile::ZIHAI_OFFSET
    EAST_TILE = Tile::EAST
    NORTH_TILE = Tile::NORTH
    DRAGON_START = Tile::DRAGON_START
    WHITE_DRAGON_TILE = Tile::WHITE_DRAGON
    GREEN_DRAGON_TILE = Tile::GREEN_DRAGON
    RED_DRAGON_TILE = Tile::RED_DRAGON
    TERMINAL_LOW_RANK = Tile::TERMINAL_LOW_RANK
    TERMINAL_HIGH_RANK = Tile::TERMINAL_HIGH_RANK
    SEQUENCE_MAX_START_RANK = Tile::SEQUENCE_MAX_START_RANK

    MAX_MELDS = Hand::MAX_MELDS
    TILES_PER_MELD = Hand::TILES_PER_MELD
    HEAD_TILES = Hand::HEAD_TILES
    SEQUENCE_SPAN = Hand::SEQUENCE_SPAN
    TRIPLET_TILES = Hand::TRIPLET_TILES
    COUNT_SHIFT_BASE = Hand::COUNT_SHIFT_BASE
    COUNT_BITS = Hand::COUNT_BITS_PER_RANK
    COUNT_MASK = Hand::COUNT_MASK
    SUIT_COUNTS_MASK = Hand::SUIT_COUNTS_MASK
    ZIHAI_COUNTS_MASK = Hand::ZIHAI_COUNTS_MASK
    SUIT_MASK_9 = Tile::SUIT_MASK_9
    TOTAL_SHIFT = Hand::TOTAL_SHIFT
    TOTAL_MASK = Hand::TOTAL_MASK

    # --- Public Win Context Bitmask (packed via Scoring.pack_context, bits 0..27) ---
    CONTEXT_TSUMO         = 1 << 0
    CONTEXT_RIICHI        = 1 << 1
    CONTEXT_DOUBLE_RIICHI = 1 << 2
    CONTEXT_IPPATSU       = 1 << 3
    CONTEXT_HAITEI        = 1 << 4
    CONTEXT_RINSHAN       = 1 << 5
    CONTEXT_CHANKAN       = 1 << 6
    # The caller must check that this is the winner's first draw and that no call
    # (including a closed quad or kita) came before it. Scoring cannot see either.
    CONTEXT_TENHOU        = 1 << 7
    CONTEXT_CHIIHOU       = 1 << 8

    # --- Public Wind Constants (0..3 for Scoring.pack_context; distinct from Tile::EAST..NORTH 27..30) ---
    WIND_EAST  = 0
    WIND_SOUTH = 1
    WIND_WEST  = 2
    WIND_NORTH = 3

    CONTEXT_CONDITIONS_MASK  = 0x1FF
    CONTEXT_ROUND_WIND_SHIFT = 9   # 2 bits: 0=East, 1=South, 2=West, 3=North
    CONTEXT_SEAT_WIND_SHIFT  = 11  # 2 bits: 0=East(Dealer), 1=South, 2=West, 3=North
    CONTEXT_WIND_MASK        = 0x3
    CONTEXT_SEAT_WIND_FIELD  = CONTEXT_WIND_MASK << CONTEXT_SEAT_WIND_SHIFT  # zero when the winner is the dealer
    CONTEXT_DORA_SHIFT       = 13  # 6 bits: 0..63 (regular + ura dora; red dora auto-counted)
    CONTEXT_DORA_MASK        = 0x3F
    CONTEXT_HONBA_SHIFT      = 19  # 8 bits: 0..255
    CONTEXT_HONBA_MASK       = 0xFF
    CONTEXT_SANMA            = 1 << 27

    # --- Internal Extended Scoring Context (adds bits 28..39 onto public context) ---
    SCORING_WIN_TILE_SHIFT   = 28  # 6 bits: winning tile ID (0..33)
    SCORING_WIN_TILE_MASK    = 0x3F
    SCORING_MELD_COUNT_SHIFT = 34  # 3 bits: fixed meld count (0..4)
    SCORING_MELD_COUNT_MASK  = 0x7
    SCORING_MENZEN_BIT       = 1 << 37
    SCORING_CHUUREN_SHIFT    = 38  # 2 bits: CHUUREN_NONE / NORMAL / PURE_NINE
    SCORING_CHUUREN_MASK     = 0x3

    # --- Packed Score Result Bit Layout (54 bits, positive Fixnum) ---
    RESULT_HAN_SHIFT            = 0   # 7 bits (0..127)
    RESULT_HAN_MASK             = 0x7F
    RESULT_FU_SHIFT             = 7   # 8 bits (0..255)
    RESULT_FU_MASK              = 0xFF
    RESULT_DEALER_PAY_SHIFT     = 15  # 12 bits (pay / 100; holds ron payment for ron wins)
    RESULT_NON_DEALER_PAY_SHIFT = 27  # 12 bits (pay / 100; 0 for ron wins)
    RESULT_TOTAL_SHIFT          = 39  # 12 bits (total / 100)
    RESULT_PAY_MASK             = 0xFFF
    RESULT_YAKUMAN_SHIFT        = 51  # 3 bits (0..7)
    RESULT_YAKUMAN_MASK         = 0x7

    POINT_UNIT = 100
    HONBA_BONUS_PER_OPPONENT = 100
    YONMA_OPPONENT_COUNT = 3
    SANMA_OPPONENT_COUNT = 2

    # --- Scoring Thresholds & Fu Constants ---
    BASE_MANGAN    = 2000
    BASE_HANEMAN   = 3000
    BASE_BAIMAN    = 4000
    BASE_SANBAIMAN = 6000
    BASE_YAKUMAN   = 8000
    YAKUMAN_HAN_UNIT = 13

    KAZOE_YAKUMAN_HAN = 13
    SANBAIMAN_HAN = 11
    BAIMAN_HAN = 8
    HANEMAN_HAN = 6
    MANGAN_HAN = 5
    MANGAN_4HAN = 4
    MANGAN_4HAN_FU = 40
    MANGAN_3HAN = 3
    MANGAN_3HAN_FU = 70
    BASE_POINTS_HAN_SHIFT_OFFSET = 2

    DEALER_RON_MULTIPLIER = 6
    NON_DEALER_RON_MULTIPLIER = 4
    DEALER_TSUMO_MULTIPLIER = 2

    CHIITOITSU_FU = 25
    PINFU_TSUMO_FU = 20
    PINFU_RON_FU = 30
    OPEN_PINFU_FU = 30
    BASE_FU = 20
    MENZEN_RON_FU = 10
    TSUMO_FU = 2
    SINGLE_WAIT_FU = 2
    YAKUHAI_HEAD_FU = 2
    TRIPLET_OPEN_SIMPLE_FU = 2
    TRIPLET_CLOSED_SIMPLE_FU = 4
    QUAD_OPEN_SIMPLE_FU = 8
    QUAD_CLOSED_SIMPLE_FU = 16
    NON_SIMPLE_FU_MULTIPLIER = 2
    FU_ROUND_UNIT = 10

    SCORE_RANK_TOTAL_SHIFT = 16
    SCORE_RANK_HAN_SHIFT = 8

    FULL_HAND_TILE_COUNT = 14
    CHUUREN_TERMINAL_MIN_COUNT = 3
    CHUUREN_PURE_TERMINAL_COUNT = 4
    CHUUREN_PURE_SIMPLE_COUNT = 2

    # --- Wait Types ---
    WAIT_RYANMEN = 0
    WAIT_SHANPON = 1
    WAIT_KANCHAN = 2
    WAIT_PENCHAN = 3
    WAIT_TANKI   = 4

    # --- Internal Packed Meld Layout (4 melds x 9 bits = 36 bits + count at bits 40..42) ---
    PACKED_SEQUENCE_CLOSED = 1
    PACKED_TRIPLET_CLOSED  = 2
    PACKED_SEQUENCE_OPEN   = 3
    PACKED_TRIPLET_OPEN    = 4
    PACKED_QUAD_OPEN       = 5
    PACKED_QUAD_CLOSED     = 6

    PACKED_MELD_BITS = 9
    PACKED_MELD_MASK = (1 << PACKED_MELD_BITS) - 1
    PACKED_MELD_BASE_MASK = 0x3F
    PACKED_MELD_TYPE_SHIFT = 6
    PACKED_MELD_TYPE_MASK = 0x7
    DECOMPOSITION_COUNT_SHIFT = 40
    DECOMPOSITION_MELDS_MASK = (1 << DECOMPOSITION_COUNT_SHIFT) - 1
    DECOMPOSITION_INVALID = -1
    SUBSET_EXHAUSTED = -1
    NO_RON_OPENED_MELD = -1
    NO_HEAD_FOUND = -1

    RESULT_MODE_SCORE = :score
    RESULT_MODE_YAKU  = :yaku

    CHUUREN_NONE      = 0
    CHUUREN_NORMAL    = 1
    CHUUREN_PURE_NINE = 2

    ITTSUU_SEQUENCE_MASK = (1 << 0) | (1 << 3) | (1 << 6) # 123, 456, 789
    EDGE_SEQUENCE_SUIT_MASK = (1 << TERMINAL_LOW_RANK) | (1 << SEQUENCE_MAX_START_RANK)
    EDGE_SEQUENCE_MASK =
      (EDGE_SEQUENCE_SUIT_MASK << MANZU_OFFSET) |
      (EDGE_SEQUENCE_SUIT_MASK << PINZU_OFFSET) |
      (EDGE_SEQUENCE_SUIT_MASK << SOUZU_OFFSET)
    WIND_TILES_MASK = 0xF << EAST_TILE
    DRAGON_TILES_MASK = 0x7 << DRAGON_START
    NO_SEQUENCE_KEY = 0xFF

    # --- Yaku Bitmask Constants (45 bits, positive Fixnum) ---
    YAKU_RIICHI               = 1 << 0
    YAKU_IPPATSU              = 1 << 1
    YAKU_MENZEN_TSUMO         = 1 << 2
    YAKU_PINFU                = 1 << 3
    YAKU_TANYAO               = 1 << 4
    YAKU_IIPEIKOU             = 1 << 5
    YAKU_YAKUHAI_HAKU         = 1 << 6
    YAKU_YAKUHAI_HATSU        = 1 << 7
    YAKU_YAKUHAI_CHUN         = 1 << 8
    YAKU_YAKUHAI_BAKAZE       = 1 << 9
    YAKU_YAKUHAI_JIKAZE       = 1 << 10
    YAKU_RINSHAN              = 1 << 11
    YAKU_CHANKAN              = 1 << 12
    YAKU_HAITEI               = 1 << 13
    YAKU_HOUTEI               = 1 << 14
    YAKU_DOUBLE_RIICHI        = 1 << 15
    YAKU_CHIITOITSU           = 1 << 16
    YAKU_CHANTA               = 1 << 17
    YAKU_ITTSUU               = 1 << 18
    YAKU_SANSHOKU_DOUJUN      = 1 << 19
    YAKU_SANSHOKU_DOUKOU      = 1 << 20
    YAKU_SANKANTSU            = 1 << 21
    YAKU_TOITOI               = 1 << 22
    YAKU_SANANKOU             = 1 << 23
    YAKU_SHOUSANGEN           = 1 << 24
    YAKU_HONROUTOU            = 1 << 25
    YAKU_RYANPEIKOU           = 1 << 26
    YAKU_JUNCHAN              = 1 << 27
    YAKU_HONITSU              = 1 << 28
    YAKU_CHINITSU             = 1 << 29

    # Yakuman bits (bits 30..44)
    YAKU_KOKUSHI              = 1 << 30
    YAKU_KOKUSHI_13           = 1 << 31
    YAKU_SUUANKOU             = 1 << 32
    YAKU_SUUANKOU_TANKI       = 1 << 33
    YAKU_DAISANGEN            = 1 << 34
    YAKU_SHOUSUUSHII          = 1 << 35
    YAKU_DAISUUSHII           = 1 << 36
    YAKU_TSUUIISOU            = 1 << 37
    YAKU_RYUUIISOU            = 1 << 38
    YAKU_CHINROUTOU           = 1 << 39
    YAKU_CHUUREN              = 1 << 40
    YAKU_CHUUREN_9            = 1 << 41
    YAKU_SUUKANTSU            = 1 << 42
    YAKU_TENHOU               = 1 << 43
    YAKU_CHIIHOU              = 1 << 44

    YAKUMAN_ONLY_MASK =
      YAKU_KOKUSHI | YAKU_KOKUSHI_13 | YAKU_SUUANKOU | YAKU_SUUANKOU_TANKI |
      YAKU_DAISANGEN | YAKU_SHOUSUUSHII | YAKU_DAISUUSHII | YAKU_TSUUIISOU |
      YAKU_RYUUIISOU | YAKU_CHINROUTOU | YAKU_CHUUREN | YAKU_CHUUREN_9 |
      YAKU_SUUKANTSU | YAKU_TENHOU | YAKU_CHIIHOU

    YAKU_1HAN_MASK =
      YAKU_RIICHI | YAKU_IPPATSU | YAKU_MENZEN_TSUMO | YAKU_PINFU | YAKU_TANYAO |
      YAKU_IIPEIKOU | YAKU_YAKUHAI_HAKU | YAKU_YAKUHAI_HATSU |
      YAKU_YAKUHAI_CHUN | YAKU_YAKUHAI_BAKAZE | YAKU_YAKUHAI_JIKAZE |
      YAKU_RINSHAN | YAKU_CHANKAN | YAKU_HAITEI | YAKU_HOUTEI

    YAKU_2HAN_FIXED_MASK =
      YAKU_DOUBLE_RIICHI | YAKU_CHIITOITSU | YAKU_SANSHOKU_DOUKOU |
      YAKU_SANKANTSU | YAKU_TOITOI | YAKU_SANANKOU |
      YAKU_SHOUSANGEN | YAKU_HONROUTOU

    YAKU_2HAN_KUISAGARI_MASK =
      YAKU_CHANTA | YAKU_ITTSUU | YAKU_SANSHOKU_DOUJUN

    YAKU_3HAN_KUISAGARI_MASK =
      YAKU_JUNCHAN | YAKU_HONITSU

    # Han of single yaku that count_normal_han tests by bit, which avoids a popcount per mask.
    RYANPEIKOU_HAN = 3
    CHINITSU_HAN = 6

    KUISAGARI_HAN = 1 # han lost when the hand is not menzen

    YAKU_NAMES = {
      YAKU_RIICHI => "立直",
      YAKU_IPPATSU => "一発",
      YAKU_MENZEN_TSUMO => "門前清自摸和",
      YAKU_PINFU => "平和",
      YAKU_TANYAO => "断幺九",
      YAKU_IIPEIKOU => "一盃口",
      YAKU_YAKUHAI_HAKU => "役牌(白)",
      YAKU_YAKUHAI_HATSU => "役牌(發)",
      YAKU_YAKUHAI_CHUN => "役牌(中)",
      YAKU_YAKUHAI_BAKAZE => "場風牌",
      YAKU_YAKUHAI_JIKAZE => "自風牌",
      YAKU_RINSHAN => "嶺上開花",
      YAKU_CHANKAN => "槍槓",
      YAKU_HAITEI => "海底摸月",
      YAKU_HOUTEI => "河底撈魚",
      YAKU_DOUBLE_RIICHI => "ダブル立直",
      YAKU_CHIITOITSU => "七対子",
      YAKU_CHANTA => "混全帯幺九",
      YAKU_ITTSUU => "一気通貫",
      YAKU_SANSHOKU_DOUJUN => "三色同順",
      YAKU_SANSHOKU_DOUKOU => "三色同刻",
      YAKU_SANKANTSU => "三槓子",
      YAKU_TOITOI => "対々和",
      YAKU_SANANKOU => "三暗刻",
      YAKU_SHOUSANGEN => "小三元",
      YAKU_HONROUTOU => "混老頭",
      YAKU_RYANPEIKOU => "二盃口",
      YAKU_JUNCHAN => "純全帯幺九",
      YAKU_HONITSU => "混一色",
      YAKU_CHINITSU => "清一色",
      YAKU_KOKUSHI => "国士無双",
      YAKU_KOKUSHI_13 => "国士無双十三面待ち",
      YAKU_SUUANKOU => "四暗刻",
      YAKU_SUUANKOU_TANKI => "四暗刻単騎",
      YAKU_DAISANGEN => "大三元",
      YAKU_SHOUSUUSHII => "小四喜",
      YAKU_DAISUUSHII => "大四喜",
      YAKU_TSUUIISOU => "字一色",
      YAKU_RYUUIISOU => "緑一色",
      YAKU_CHINROUTOU => "清老頭",
      YAKU_CHUUREN => "九蓮宝燈",
      YAKU_CHUUREN_9 => "純正九蓮宝燈",
      YAKU_SUUKANTSU => "四槓子",
      YAKU_TENHOU => "天和",
      YAKU_CHIIHOU => "地和"
    }.freeze

    private_constant :AGARI_REGULAR, :AGARI_CHIITOITSU, :AGARI_KOKUSHI,
                     :SUIT_RANK_COUNT, :ZIHAI_RANK_COUNT, :TILE_KIND_COUNT,
                     :MANZU_OFFSET, :PINZU_OFFSET, :SOUZU_OFFSET, :ZIHAI_OFFSET,
                     :EAST_TILE, :NORTH_TILE, :DRAGON_START,
                     :WHITE_DRAGON_TILE, :GREEN_DRAGON_TILE, :RED_DRAGON_TILE,
                     :TERMINAL_LOW_RANK, :TERMINAL_HIGH_RANK, :SEQUENCE_MAX_START_RANK,
                     :MAX_MELDS, :TILES_PER_MELD, :HEAD_TILES, :SEQUENCE_SPAN, :TRIPLET_TILES,
                     :COUNT_SHIFT_BASE, :COUNT_BITS, :COUNT_MASK, :SUIT_COUNTS_MASK, :ZIHAI_COUNTS_MASK,
                     :SUIT_MASK_9, :TOTAL_SHIFT, :TOTAL_MASK,
                     :CONTEXT_CONDITIONS_MASK, :CONTEXT_WIND_MASK, :CONTEXT_DORA_MASK, :CONTEXT_HONBA_MASK,
                     :CONTEXT_SEAT_WIND_FIELD, :CONTEXT_SANMA,
                     :SCORING_WIN_TILE_SHIFT, :SCORING_WIN_TILE_MASK,
                     :SCORING_MELD_COUNT_SHIFT, :SCORING_MELD_COUNT_MASK,
                     :SCORING_MENZEN_BIT, :SCORING_CHUUREN_SHIFT, :SCORING_CHUUREN_MASK,
                     :RESULT_HAN_MASK, :RESULT_FU_MASK, :RESULT_PAY_MASK, :RESULT_YAKUMAN_MASK,
                     :POINT_UNIT, :HONBA_BONUS_PER_OPPONENT, :YONMA_OPPONENT_COUNT, :SANMA_OPPONENT_COUNT,
                     :BASE_MANGAN, :BASE_HANEMAN, :BASE_BAIMAN, :BASE_SANBAIMAN, :BASE_YAKUMAN, :YAKUMAN_HAN_UNIT,
                     :KAZOE_YAKUMAN_HAN, :SANBAIMAN_HAN, :BAIMAN_HAN, :HANEMAN_HAN, :MANGAN_HAN,
                     :MANGAN_4HAN, :MANGAN_4HAN_FU, :MANGAN_3HAN, :MANGAN_3HAN_FU, :BASE_POINTS_HAN_SHIFT_OFFSET,
                     :DEALER_RON_MULTIPLIER, :NON_DEALER_RON_MULTIPLIER,
                     :DEALER_TSUMO_MULTIPLIER,
                     :CHIITOITSU_FU, :PINFU_TSUMO_FU, :PINFU_RON_FU, :OPEN_PINFU_FU, :BASE_FU, :MENZEN_RON_FU,
                     :TSUMO_FU, :SINGLE_WAIT_FU, :YAKUHAI_HEAD_FU,
                     :TRIPLET_OPEN_SIMPLE_FU, :TRIPLET_CLOSED_SIMPLE_FU,
                     :QUAD_OPEN_SIMPLE_FU, :QUAD_CLOSED_SIMPLE_FU,
                     :NON_SIMPLE_FU_MULTIPLIER, :FU_ROUND_UNIT,
                     :SCORE_RANK_TOTAL_SHIFT, :SCORE_RANK_HAN_SHIFT,
                     :FULL_HAND_TILE_COUNT, :CHUUREN_TERMINAL_MIN_COUNT,
                     :CHUUREN_PURE_TERMINAL_COUNT, :CHUUREN_PURE_SIMPLE_COUNT,
                     :PACKED_SEQUENCE_CLOSED, :PACKED_TRIPLET_CLOSED, :PACKED_SEQUENCE_OPEN, :PACKED_TRIPLET_OPEN,
                     :PACKED_QUAD_OPEN, :PACKED_QUAD_CLOSED,
                     :PACKED_MELD_BITS, :PACKED_MELD_MASK, :PACKED_MELD_BASE_MASK,
                     :PACKED_MELD_TYPE_SHIFT, :PACKED_MELD_TYPE_MASK,
                     :DECOMPOSITION_COUNT_SHIFT, :DECOMPOSITION_MELDS_MASK, :DECOMPOSITION_INVALID, :SUBSET_EXHAUSTED,
                     :NO_RON_OPENED_MELD, :NO_HEAD_FOUND,
                     :RESULT_MODE_SCORE, :RESULT_MODE_YAKU,
                     :CHUUREN_NONE, :CHUUREN_NORMAL, :CHUUREN_PURE_NINE,
                     :ITTSUU_SEQUENCE_MASK, :EDGE_SEQUENCE_SUIT_MASK, :EDGE_SEQUENCE_MASK,
                     :WIND_TILES_MASK, :DRAGON_TILES_MASK, :NO_SEQUENCE_KEY, :YAKUMAN_ONLY_MASK,
                     :YAKU_1HAN_MASK, :YAKU_2HAN_FIXED_MASK,
                     :YAKU_2HAN_KUISAGARI_MASK, :YAKU_3HAN_KUISAGARI_MASK,
                     :RYANPEIKOU_HAN, :CHINITSU_HAN, :KUISAGARI_HAN

    module_function

    # --- Public Context Builder & Result Unpackers (0-alloc) ---

    # Packs win conditions, winds, dora count, honba, and the number of players into a 28-bit Fixnum context.
    # dora_count: regular + ura dora only (red dora in hand/melds are auto-counted by evaluate/yaku_mask).
    def pack_context(
      win_conditions: 0, round_wind: WIND_EAST, seat_wind: WIND_EAST, dora_count: 0, honba: 0, players: PaiCalc.players
    )
      clamped_dora = clamp_non_negative(dora_count, CONTEXT_DORA_MASK)
      clamped_honba = clamp_non_negative(honba, CONTEXT_HONBA_MASK)
      Sanma.validate_players!(players) unless players == :four
      (win_conditions & CONTEXT_CONDITIONS_MASK) |
        ((round_wind & CONTEXT_WIND_MASK) << CONTEXT_ROUND_WIND_SHIFT) |
        ((seat_wind & CONTEXT_WIND_MASK) << CONTEXT_SEAT_WIND_SHIFT) |
        (clamped_dora << CONTEXT_DORA_SHIFT) |
        (clamped_honba << CONTEXT_HONBA_SHIFT) |
        ((players == :four) ? 0 : CONTEXT_SANMA)
    end

    def valid?(result) = !result.zero?

    def han(result) = (result >> RESULT_HAN_SHIFT) & RESULT_HAN_MASK

    def fu(result) = (result >> RESULT_FU_SHIFT) & RESULT_FU_MASK

    # For Ron: full ron payment (including honba).
    # For Non-Dealer Tsumo: dealer's payment share (including honba).
    # For Dealer Tsumo: 0 (use non_dealer_pay for each non-dealer's share).
    def dealer_pay(result) = ((result >> RESULT_DEALER_PAY_SHIFT) & RESULT_PAY_MASK) * POINT_UNIT

    # For Tsumo: each non-dealer's payment share (including honba).
    # For Ron: 0.
    def non_dealer_pay(result) = ((result >> RESULT_NON_DEALER_PAY_SHIFT) & RESULT_PAY_MASK) * POINT_UNIT

    def total_points(result) = ((result >> RESULT_TOTAL_SHIFT) & RESULT_PAY_MASK) * POINT_UNIT

    def yakuman_count(result) = (result >> RESULT_YAKUMAN_SHIFT) & RESULT_YAKUMAN_MASK

    # --- Public Dora Helpers (0-alloc) ---

    def dora_for(dora_indicator, players: PaiCalc.players)
      unless players == :four
        Sanma.validate_players!(players)
        Sanma.validate_tile!(dora_indicator)
        return Tile::M9 if dora_indicator == Tile::M1
      end

      if dora_indicator < PINZU_OFFSET
        (dora_indicator == (PINZU_OFFSET - 1)) ? MANZU_OFFSET : (dora_indicator + 1)
      elsif dora_indicator < SOUZU_OFFSET
        (dora_indicator == (SOUZU_OFFSET - 1)) ? PINZU_OFFSET : (dora_indicator + 1)
      elsif dora_indicator < ZIHAI_OFFSET
        (dora_indicator == (ZIHAI_OFFSET - 1)) ? SOUZU_OFFSET : (dora_indicator + 1)
      elsif dora_indicator <= NORTH_TILE
        (dora_indicator == NORTH_TILE) ? EAST_TILE : (dora_indicator + 1)
      else
        (dora_indicator == RED_DRAGON_TILE) ? DRAGON_START : (dora_indicator + 1)
      end
    end

    def count_dora(manzu:, pinzu:, souzu:, zihai:, dora_indicator:, fixed_melds: 0, players: PaiCalc.players)
      if players == :three
        Sanma.validate_manzu!(manzu)
        Sanma.validate_melds!(fixed_melds)
      end
      target = dora_for(dora_indicator, players:)
      Hand.tile_count_by_id(manzu:, pinzu:, souzu:, zihai:, tile_id: target) + Hand.meld_tile_count(fixed_melds, target)
    end

    def count_red_dora(manzu:, pinzu:, souzu:, fixed_melds: 0)
      total = Hand.red_dora_count(manzu) + Hand.red_dora_count(pinzu) + Hand.red_dora_count(souzu)
      meld_total = Hand.meld_count(fixed_melds)
      index = 0
      while index < meld_total
        total += Hand.meld_red_count(Hand.meld_slot(fixed_melds, index))
        index += 1
      end
      total
    end

    # --- Primary Scoring Entry Points (0-alloc) ---

    # Evaluates the winning hand and returns a packed 54-bit score Fixnum (0 if invalid or no yaku).
    def evaluate(manzu:, pinzu:, souzu:, zihai:, win_tile:, context:, fixed_melds: 0)
      resolve_best_hand(
        manzu:, pinzu:, souzu:, zihai:, fixed_melds:, win_tile:, context:, result_mode: RESULT_MODE_SCORE
      )
    end

    # Evaluates the winning hand and returns the 45-bit Yaku bitmask for the best interpretation.
    def yaku_mask(manzu:, pinzu:, souzu:, zihai:, win_tile:, context:, fixed_melds: 0)
      resolve_best_hand(
        manzu:, pinzu:, souzu:, zihai:, fixed_melds:, win_tile:, context:, result_mode: RESULT_MODE_YAKU
      )
    end

    # Boundary helper (NOT hot-path): returns Array of Japanese yaku names for a yaku_mask.
    def yaku_names(mask)
      names = []
      YAKU_NAMES.each do |bit, name|
        names << name if mask.anybits?(bit)
      end
      names
    end

    # =========================================================================
    # Private Stage 1: Hand Form Dispatch (Kokushi / Chiitoitsu / Regular)
    # =========================================================================

    def resolve_best_hand(manzu:, pinzu:, souzu:, zihai:, fixed_melds:, win_tile:, context:, result_mode:)
      unless (context & CONTEXT_SANMA).zero?
        Sanma.validate_manzu!(manzu)
        Sanma.validate_melds!(fixed_melds)
      end

      invalid_win_tile = (win_tile < 0) || (win_tile >= TILE_KIND_COUNT)
      return 0 if invalid_win_tile
      return 0 if Hand.tile_count_by_id(manzu:, pinzu:, souzu:, zihai:, tile_id: win_tile).zero?

      fixed_meld_count = Hand.meld_count(fixed_melds)
      forms = Shanten.agari_forms(manzu:, pinzu:, souzu:, zihai:, fixed_meld_count:)
      return 0 if forms.zero?

      scoring_context = build_scoring_context(
        manzu:, pinzu:, souzu:, zihai:, fixed_melds:, win_tile:, context:, fixed_meld_count:
      )

      # 1. Kokushi Musou (closed only, mutually exclusive with regular & chiitoitsu)
      if (forms & AGARI_KOKUSHI) != 0
        return evaluate_kokushi(manzu:, pinzu:, souzu:, zihai:, scoring_context:, result_mode:)
      end

      all_tiles_mask = build_all_tiles_mask(manzu:, pinzu:, souzu:, zihai:, fixed_melds:, fixed_meld_count:)
      best_score = 0
      best_yaku = 0

      # 2. Chiitoitsu (closed only; compared against Regular for Ryanpeikou under 高点法)
      if (forms & AGARI_CHIITOITSU) != 0
        chiitoitsu_yaku = evaluate_chiitoitsu_yaku(all_tiles_mask, scoring_context)
        best_score = score_chiitoitsu_yaku(chiitoitsu_yaku, scoring_context)
        has_yakuman = count_yakuman_bits(chiitoitsu_yaku) > 0
        best_yaku =
          if has_yakuman
            chiitoitsu_yaku & YAKUMAN_ONLY_MASK
          else
            chiitoitsu_yaku
          end
      end

      # 3. Regular Hand (4 melds + 1 head) — bounded 3-suit search, zero-alloc
      if (forms & AGARI_REGULAR) != 0
        base_melds = pack_fixed_melds(fixed_melds:, fixed_meld_count:)
        regular_result = evaluate_regular_hand(
          manzu:, pinzu:, souzu:, zihai:, base_melds:, all_tiles_mask:, scoring_context:,
          floor_rank: score_rank(best_score), result_mode:
        )
        return regular_result unless regular_result.zero?
      end

      (result_mode == RESULT_MODE_YAKU) ? best_yaku : best_score
    end
    private_class_method :resolve_best_hand

    def build_scoring_context(manzu:, pinzu:, souzu:, zihai:, fixed_melds:, win_tile:, context:, fixed_meld_count:)
      raw_dora_total = ((context >> CONTEXT_DORA_SHIFT) & CONTEXT_DORA_MASK) +
                       count_red_dora(manzu:, pinzu:, souzu:, fixed_melds:)
      dora_total = clamp_upper(raw_dora_total, CONTEXT_DORA_MASK)
      chuuren_grade =
        if fixed_meld_count.zero?
          detect_chuuren(manzu:, pinzu:, souzu:, zihai:, win_tile:)
        else
          CHUUREN_NONE
        end
      menzen_bit = Hand.menzen?(fixed_melds) ? SCORING_MENZEN_BIT : 0

      # Tenhou (dealer) and Chiihou (non-dealer) both require a tsumo win without fixed melds.
      # Flags that do not qualify are cleared here, so yaku evaluation only has to test the bit.
      tsumo = (context & CONTEXT_TSUMO) != 0
      dealer = (context & CONTEXT_SEAT_WIND_FIELD).zero?
      unqualified_flags =
        if tsumo && fixed_meld_count.zero?
          dealer ? CONTEXT_CHIIHOU : CONTEXT_TENHOU
        else
          CONTEXT_TENHOU | CONTEXT_CHIIHOU
        end

      cleared_context = context & ~((CONTEXT_DORA_MASK << CONTEXT_DORA_SHIFT) | unqualified_flags)
      cleared_context |
        (dora_total << CONTEXT_DORA_SHIFT) |
        ((win_tile & SCORING_WIN_TILE_MASK) << SCORING_WIN_TILE_SHIFT) |
        ((fixed_meld_count & SCORING_MELD_COUNT_MASK) << SCORING_MELD_COUNT_SHIFT) |
        menzen_bit |
        ((chuuren_grade & SCORING_CHUUREN_MASK) << SCORING_CHUUREN_SHIFT)
    end
    private_class_method :build_scoring_context

    def evaluate_kokushi(manzu:, pinzu:, souzu:, zihai:, scoring_context:, result_mode:)
      win_tile = (scoring_context >> SCORING_WIN_TILE_SHIFT) & SCORING_WIN_TILE_MASK
      win_tile_completes_head =
        (Hand.tile_count_by_id(manzu:, pinzu:, souzu:, zihai:, tile_id: win_tile) == HEAD_TILES)
      yaku = win_tile_completes_head ? YAKU_KOKUSHI_13 : YAKU_KOKUSHI
      yaku |= YAKU_TENHOU if (scoring_context & CONTEXT_TENHOU) != 0
      yaku |= YAKU_CHIIHOU if (scoring_context & CONTEXT_CHIIHOU) != 0
      return yaku if result_mode == RESULT_MODE_YAKU

      pack_points(total_han: 0, total_fu: 0, yakuman_multiplier: count_yakuman_bits(yaku), scoring_context:)
    end
    private_class_method :evaluate_kokushi

    def score_chiitoitsu_yaku(yaku, scoring_context)
      yakuman = count_yakuman_bits(yaku)
      return pack_points(total_han: 0, total_fu: 0, yakuman_multiplier: yakuman, scoring_context:) if yakuman > 0

      menzen = true # chiitoitsu is always closed
      yaku_han = count_normal_han(yaku, menzen:)
      return 0 if yaku_han.zero?

      dora_total = (scoring_context >> CONTEXT_DORA_SHIFT) & CONTEXT_DORA_MASK
      pack_points(total_han: yaku_han + dora_total, total_fu: CHIITOITSU_FU, yakuman_multiplier: 0, scoring_context:)
    end
    private_class_method :score_chiitoitsu_yaku

    # =========================================================================
    # Private Stage 2: Regular Hand Head & Suit Decomposition Search
    # =========================================================================

    # Searches candidate heads in the unique suit whose tile count is 2 (mod 3).
    # Returns the best score (or yaku bitmask when result_mode is RESULT_MODE_YAKU) if it beats floor_rank;
    # otherwise returns 0 so the caller keeps the prior candidate (e.g. Chiitoitsu).
    def evaluate_regular_hand(
      manzu:, pinzu:, souzu:, zihai:, base_melds:, all_tiles_mask:, scoring_context:, floor_rank:, result_mode:
    )
      head_suit = identify_head_suit_offset(manzu:, pinzu:, souzu:, zihai:)
      return 0 if head_suit == NO_HEAD_FOUND

      manzu_counts = (manzu >> COUNT_SHIFT_BASE) & SUIT_COUNTS_MASK
      pinzu_counts = (pinzu >> COUNT_SHIFT_BASE) & SUIT_COUNTS_MASK
      souzu_counts = (souzu >> COUNT_SHIFT_BASE) & SUIT_COUNTS_MASK
      zihai_counts = (zihai >> COUNT_SHIFT_BASE) & ZIHAI_COUNTS_MASK

      rank_limit = (head_suit == ZIHAI_OFFSET) ? ZIHAI_RANK_COUNT : SUIT_RANK_COUNT
      target_counts =
        case head_suit
        when MANZU_OFFSET then manzu_counts
        when PINZU_OFFSET then pinzu_counts
        when SOUZU_OFFSET then souzu_counts
        else zihai_counts
        end

      best_rank = floor_rank
      best_score = 0
      best_head_rank = NO_HEAD_FOUND

      rank = 0
      while rank < rank_limit
        if ((target_counts >> (rank * COUNT_BITS)) & COUNT_MASK) >= HEAD_TILES
          candidate_score = evaluate_head_candidate(
            manzu_counts:, pinzu_counts:, souzu_counts:, zihai_counts:, head_suit:, head_rank: rank, base_melds:,
            all_tiles_mask:, scoring_context:, result_mode: RESULT_MODE_SCORE
          )
          candidate_rank = score_rank(candidate_score)
          if candidate_rank > best_rank
            best_rank = candidate_rank
            best_score = candidate_score
            best_head_rank = rank
          end
        end
        rank += 1
      end

      return 0 if best_head_rank == NO_HEAD_FOUND
      return best_score if result_mode == RESULT_MODE_SCORE

      # Recompute yaku bitmask once for ONLY the winning head (zero overhead on evaluate!)
      evaluate_head_candidate(
        manzu_counts:, pinzu_counts:, souzu_counts:, zihai_counts:, head_suit:, head_rank: best_head_rank, base_melds:,
        all_tiles_mask:, scoring_context:, result_mode: RESULT_MODE_YAKU
      )
    end
    private_class_method :evaluate_regular_hand

    def evaluate_head_candidate(
      manzu_counts:, pinzu_counts:, souzu_counts:, zihai_counts:, head_suit:, head_rank:, base_melds:, all_tiles_mask:,
      scoring_context:, result_mode:
    )
      pair_delta = HEAD_TILES << (head_rank * COUNT_BITS)
      remaining_manzu = subtract_pair_if_suit(manzu_counts, head_suit:, suit_offset: MANZU_OFFSET, pair_delta:)
      remaining_pinzu = subtract_pair_if_suit(pinzu_counts, head_suit:, suit_offset: PINZU_OFFSET, pair_delta:)
      remaining_souzu = subtract_pair_if_suit(souzu_counts, head_suit:, suit_offset: SOUZU_OFFSET, pair_delta:)
      remaining_zihai = subtract_pair_if_suit(zihai_counts, head_suit:, suit_offset: ZIHAI_OFFSET, pair_delta:)

      best_decomposition_for_head(
        remaining_manzu:, remaining_pinzu:, remaining_souzu:, remaining_zihai:, head: head_suit + head_rank,
        base_melds:, all_tiles_mask:, scoring_context:, result_mode:
      )
    end
    private_class_method :evaluate_head_candidate

    def subtract_pair_if_suit(counts, head_suit:, suit_offset:, pair_delta:)
      (head_suit == suit_offset) ? (counts - pair_delta) : counts
    end
    private_class_method :subtract_pair_if_suit

    # A valid regular hand has exactly one suit with total % 3 == 2 (the head suit)
    # and the other three suits with total % 3 == 0.
    def identify_head_suit_offset(manzu:, pinzu:, souzu:, zihai:)
      manzu_remainder = Hand.suit_total(manzu) % TILES_PER_MELD
      pinzu_remainder = Hand.suit_total(pinzu) % TILES_PER_MELD
      souzu_remainder = Hand.suit_total(souzu) % TILES_PER_MELD
      zihai_remainder = Hand.suit_total(zihai) % TILES_PER_MELD

      return MANZU_OFFSET if (manzu_remainder == HEAD_TILES) &&
                             (pinzu_remainder | souzu_remainder | zihai_remainder).zero?
      return PINZU_OFFSET if (pinzu_remainder == HEAD_TILES) &&
                             (manzu_remainder | souzu_remainder | zihai_remainder).zero?
      return SOUZU_OFFSET if (souzu_remainder == HEAD_TILES) &&
                             (manzu_remainder | pinzu_remainder | zihai_remainder).zero?
      return ZIHAI_OFFSET if (zihai_remainder == HEAD_TILES) &&
                             (manzu_remainder | pinzu_remainder | souzu_remainder).zero?

      NO_HEAD_FOUND
    end
    private_class_method :identify_head_suit_offset

    # Enumerates all valid Manzu/Pinzu/Souzu meld decompositions for a fixed head
    # and returns the best score (or winning yaku bitmask if result_mode is RESULT_MODE_YAKU).
    def best_decomposition_for_head(
      remaining_manzu:, remaining_pinzu:, remaining_souzu:, remaining_zihai:, head:, base_melds:, all_tiles_mask:,
      scoring_context:, result_mode:
    )
      fixed_meld_count = (scoring_context >> SCORING_MELD_COUNT_SHIFT) & SCORING_MELD_COUNT_MASK
      zihai_decomposition = decompose_zihai(zihai_counts: remaining_zihai, packed: base_melds, offset: fixed_meld_count)
      return 0 if zihai_decomposition == DECOMPOSITION_INVALID

      best_suit_decomposition(
        current_suit: remaining_manzu, next_suit: remaining_pinzu, after_next_suit: remaining_souzu,
        suit_offset: MANZU_OFFSET, prior_decomposition: zihai_decomposition, head:, all_tiles_mask:, scoring_context:,
        floor_rank: 0, result_mode:
      )
    end
    private_class_method :best_decomposition_for_head

    # Fixed 3-stage suit decomposition search (Manzu -> Pinzu -> Souzu -> ZIHAI_OFFSET base case)
    # via argument shifting, keeping nesting shallow with zero heap allocations.
    def best_suit_decomposition(
      current_suit:, next_suit:, after_next_suit:, suit_offset:, prior_decomposition:, head:, all_tiles_mask:,
      scoring_context:, floor_rank:, result_mode:
    )
      if (suit_offset == ZIHAI_OFFSET) || (current_suit | next_suit | after_next_suit).zero?
        return 0 unless (prior_decomposition >> DECOMPOSITION_COUNT_SHIFT) == MAX_MELDS

        packed_melds = prior_decomposition & DECOMPOSITION_MELDS_MASK
        candidate_score = best_wait_for_decomposition(
          packed_melds:, head:, all_tiles_mask:, scoring_context:, result_mode: RESULT_MODE_SCORE
        )
        return 0 if score_rank(candidate_score) <= floor_rank
        return candidate_score if result_mode == RESULT_MODE_SCORE

        return best_wait_for_decomposition(
          packed_melds:, head:, all_tiles_mask:, scoring_context:, result_mode: RESULT_MODE_YAKU
        )
      end

      next_suit_offset = suit_offset + SUIT_RANK_COUNT
      if current_suit.zero?
        return best_suit_decomposition(
          current_suit: next_suit, next_suit: after_next_suit, after_next_suit: 0, suit_offset: next_suit_offset,
          prior_decomposition:, head:, all_tiles_mask:, scoring_context:, floor_rank:, result_mode:
        )
      end

      prior_offset = prior_decomposition >> DECOMPOSITION_COUNT_SHIFT
      prior_packed = prior_decomposition & DECOMPOSITION_MELDS_MASK

      best_rank = floor_rank
      best_score = 0
      best_decomposition = DECOMPOSITION_INVALID

      triplet_rank_candidates = triples_mask_for_suit(current_suit)
      triplet_rank_subset = triplet_rank_candidates
      while triplet_rank_subset >= 0
        decomposition = decompose_number_suit(
          suit_counts: current_suit, triplet_rank_subset:, suit_offset:, packed: prior_packed, offset: prior_offset
        )
        triplet_rank_subset = next_triplet_subset(triplet_rank_subset, triplet_rank_candidates)
        next if decomposition == DECOMPOSITION_INVALID

        candidate_score = best_suit_decomposition(
          current_suit: next_suit, next_suit: after_next_suit, after_next_suit: 0, suit_offset: next_suit_offset,
          prior_decomposition: decomposition, head:, all_tiles_mask:, scoring_context:, floor_rank: best_rank,
          result_mode: RESULT_MODE_SCORE
        )
        next if candidate_score.zero?

        best_rank = score_rank(candidate_score)
        best_score = candidate_score
        best_decomposition = decomposition
      end

      return 0 if best_score.zero?
      return best_score if result_mode == RESULT_MODE_SCORE

      best_suit_decomposition(
        current_suit: next_suit, next_suit: after_next_suit, after_next_suit: 0, suit_offset: next_suit_offset,
        prior_decomposition: best_decomposition, head:, all_tiles_mask:, scoring_context:, floor_rank: 0,
        result_mode: RESULT_MODE_YAKU
      )
    end
    private_class_method :best_suit_decomposition

    def next_triplet_subset(triplet_rank_subset, triplet_rank_candidates)
      triplet_rank_subset.zero? ? SUBSET_EXHAUSTED : ((triplet_rank_subset - 1) & triplet_rank_candidates)
    end
    private_class_method :next_triplet_subset

    # Extracts zihai melds (all counts must be 0 or 3) into 9-bit packed format starting at `offset`.
    # Returns DECOMPOSITION_INVALID (-1) if invalid; otherwise `(new_offset << 40) | packed`.
    def decompose_zihai(zihai_counts:, packed:, offset:)
      return (offset << DECOMPOSITION_COUNT_SHIFT) | packed if zihai_counts.zero?

      rank = 0
      while rank < ZIHAI_RANK_COUNT
        copies = (zihai_counts >> (rank * COUNT_BITS)) & COUNT_MASK
        if copies == TRIPLET_TILES
          triplet_meld = (ZIHAI_OFFSET + rank) | (PACKED_TRIPLET_CLOSED << PACKED_MELD_TYPE_SHIFT)
          packed |= (triplet_meld << (offset * PACKED_MELD_BITS))
          offset += 1
        elsif !copies.zero?
          return DECOMPOSITION_INVALID
        end
        rank += 1
      end
      (offset << DECOMPOSITION_COUNT_SHIFT) | packed
    end
    private_class_method :decompose_zihai

    # Returns 7-bit mask of ranks 0..6 in a suit count bitfield that have count >= 3.
    def triples_mask_for_suit(suit_counts)
      mask = 0
      rank = 0
      while rank <= SEQUENCE_MAX_START_RANK
        mask |= (1 << rank) if ((suit_counts >> (rank * COUNT_BITS)) & COUNT_MASK) >= TRIPLET_TILES
        rank += 1
      end
      mask
    end
    private_class_method :triples_mask_for_suit

    # Greedily decomposes a number suit given `triplet_rank_subset`, the ranks (bits 0..6) to take as triplets.
    # Appends 9-bit melds into `packed` starting at `offset` with `suit_offset` (0, 9, or 18).
    def decompose_number_suit(suit_counts:, triplet_rank_subset:, suit_offset:, packed:, offset:)
      return (offset << DECOMPOSITION_COUNT_SHIFT) | packed if suit_counts.zero?

      remaining_counts = suit_counts
      rank = 0
      while rank <= SEQUENCE_MAX_START_RANK
        copies = (remaining_counts >> (rank * COUNT_BITS)) & COUNT_MASK

        if (triplet_rank_subset & (1 << rank)) != 0
          return DECOMPOSITION_INVALID if copies < TRIPLET_TILES

          triplet_meld = (suit_offset + rank) | (PACKED_TRIPLET_CLOSED << PACKED_MELD_TYPE_SHIFT)
          packed |= (triplet_meld << (offset * PACKED_MELD_BITS))
          offset += 1
          copies -= TRIPLET_TILES
        end

        if copies > 0
          next_shift = (rank + 1) * COUNT_BITS
          next2_shift = (rank + 2) * COUNT_BITS
          next_copies = (remaining_counts >> next_shift) & COUNT_MASK
          next2_copies = (remaining_counts >> next2_shift) & COUNT_MASK
          return DECOMPOSITION_INVALID if (next_copies < copies) || (next2_copies < copies)

          remaining_counts -= (copies << next_shift) + (copies << next2_shift)
          sequence_meld = (suit_offset + rank) | (PACKED_SEQUENCE_CLOSED << PACKED_MELD_TYPE_SHIFT)
          remaining_sequences = copies
          while remaining_sequences > 0
            packed |= (sequence_meld << (offset * PACKED_MELD_BITS))
            offset += 1
            remaining_sequences -= 1
          end
        end

        rank += 1
      end

      while rank < SUIT_RANK_COUNT
        copies = (remaining_counts >> (rank * COUNT_BITS)) & COUNT_MASK
        if copies == TRIPLET_TILES
          triplet_meld = (suit_offset + rank) | (PACKED_TRIPLET_CLOSED << PACKED_MELD_TYPE_SHIFT)
          packed |= (triplet_meld << (offset * PACKED_MELD_BITS))
          offset += 1
        elsif !copies.zero?
          return DECOMPOSITION_INVALID
        end
        rank += 1
      end

      (offset << DECOMPOSITION_COUNT_SHIFT) | packed
    end
    private_class_method :decompose_number_suit

    # Evaluates all valid wait interpretations of `win_tile` for a 4-meld + head decomposition
    # and returns either the highest-scoring packed score or its Yaku bitmask (高点法).
    def best_wait_for_decomposition(packed_melds:, head:, all_tiles_mask:, scoring_context:, result_mode:)
      win_tile = (scoring_context >> SCORING_WIN_TILE_SHIFT) & SCORING_WIN_TILE_MASK
      fixed_meld_count = (scoring_context >> SCORING_MELD_COUNT_SHIFT) & SCORING_MELD_COUNT_MASK
      tsumo = (scoring_context & CONTEXT_TSUMO) != 0

      best_score = 0
      best_rank = 0
      best_wait_type = WAIT_RYANMEN
      best_ron_opened_index = NO_RON_OPENED_MELD

      if head == win_tile
        best_score = score_candidate(
          packed_melds:, head:, wait_type: WAIT_TANKI, ron_opened_index: NO_RON_OPENED_MELD, all_tiles_mask:,
          scoring_context:
        )
        unless best_score.zero?
          best_rank = score_rank(best_score)
          best_wait_type = WAIT_TANKI
        end
      end

      slot_index = fixed_meld_count
      while slot_index < MAX_MELDS
        # Advance first so that every `next` moves on; below, use only `current_index`.
        current_index = slot_index
        slot_index += 1
        meld = (packed_melds >> (current_index * PACKED_MELD_BITS)) & PACKED_MELD_MASK
        base = meld & PACKED_MELD_BASE_MASK
        meld_type = (meld >> PACKED_MELD_TYPE_SHIFT) & PACKED_MELD_TYPE_MASK

        if (meld_type == PACKED_SEQUENCE_CLOSED) && (win_tile >= base) && (win_tile <= (base + SEQUENCE_SPAN))
          wait_type = sequence_wait_type(base, win_tile)
          ron_opened_index = NO_RON_OPENED_MELD
        elsif (meld_type == PACKED_TRIPLET_CLOSED) && (base == win_tile)
          wait_type = WAIT_SHANPON
          ron_opened_index = tsumo ? NO_RON_OPENED_MELD : current_index
        else
          next
        end

        candidate = score_candidate(
          packed_melds:, head:, wait_type:, ron_opened_index:, all_tiles_mask:, scoring_context:
        )
        rank = score_rank(candidate)
        next if rank <= best_rank

        best_rank = rank
        best_score = candidate
        best_wait_type = wait_type
        best_ron_opened_index = ron_opened_index
      end

      return 0 if best_score.zero?
      return best_score if result_mode == RESULT_MODE_SCORE

      evaluate_regular_yaku(
        packed_melds:, head:, wait_type: best_wait_type, ron_opened_index: best_ron_opened_index, all_tiles_mask:,
        scoring_context:
      )
    end
    private_class_method :best_wait_for_decomposition

    # Scores one complete (packed_melds, head, wait_type, ron_opened_index) interpretation -> packed Fixnum.
    def score_candidate(packed_melds:, head:, wait_type:, ron_opened_index:, all_tiles_mask:, scoring_context:)
      yaku = evaluate_regular_yaku(
        packed_melds:, head:, wait_type:, ron_opened_index:, all_tiles_mask:, scoring_context:
      )
      return 0 if yaku.zero?

      yakuman = count_yakuman_bits(yaku)
      return pack_points(total_han: 0, total_fu: 0, yakuman_multiplier: yakuman, scoring_context:) if yakuman > 0

      menzen = (scoring_context & SCORING_MENZEN_BIT) != 0
      yaku_han = count_normal_han(yaku, menzen:)
      return 0 if yaku_han.zero?

      pinfu = (yaku & YAKU_PINFU) != 0
      total_fu = calculate_regular_fu(packed_melds:, head:, wait_type:, ron_opened_index:, pinfu:, scoring_context:)
      dora_total = (scoring_context >> CONTEXT_DORA_SHIFT) & CONTEXT_DORA_MASK
      pack_points(total_han: yaku_han + dora_total, total_fu:, yakuman_multiplier: 0, scoring_context:)
    end
    private_class_method :score_candidate

    # =========================================================================
    # Private Stage 3: Yaku Evaluation, Fu Calculation, and Point Packing
    # =========================================================================

    def evaluate_chiitoitsu_yaku(all_tiles_mask, scoring_context)
      tsumo = (scoring_context & CONTEXT_TSUMO) != 0

      yaku = YAKU_CHIITOITSU
      yaku |= YAKU_TENHOU if (scoring_context & CONTEXT_TENHOU) != 0
      yaku |= YAKU_CHIIHOU if (scoring_context & CONTEXT_CHIIHOU) != 0
      yaku |= YAKU_TSUUIISOU if (all_tiles_mask & ~Tile::ZIHAI_MASK).zero?
      return yaku if count_yakuman_bits(yaku) > 0

      menzen = true # chiitoitsu is always closed
      yaku |= situational_yaku_for(scoring_context, menzen:, tsumo:)
      yaku |= YAKU_TANYAO if (all_tiles_mask & Tile::NON_SIMPLE_MASK).zero?
      yaku |= YAKU_HONROUTOU if (all_tiles_mask & Tile::SIMPLE_MASK).zero?
      yaku | flush_yaku_for(all_tiles_mask)
    end
    private_class_method :evaluate_chiitoitsu_yaku

    def evaluate_regular_yaku(packed_melds:, head:, wait_type:, ron_opened_index:, all_tiles_mask:, scoring_context:)
      sequence_mask = 0
      triplet_mask = 0
      sequence_count = 0
      closed_triplet_count = 0
      quad_count = 0

      index = 0
      while index < MAX_MELDS
        meld = (packed_melds >> (index * PACKED_MELD_BITS)) & PACKED_MELD_MASK
        base = meld & PACKED_MELD_BASE_MASK
        meld_type = effective_meld_type(meld:, index:, ron_opened_index:)

        if (meld_type == PACKED_SEQUENCE_CLOSED) || (meld_type == PACKED_SEQUENCE_OPEN)
          sequence_count += 1
          sequence_mask |= (1 << base)
        else
          triplet_mask |= (1 << base)
          closed_triplet_count += 1 if (meld_type == PACKED_TRIPLET_CLOSED) || (meld_type == PACKED_QUAD_CLOSED)
          quad_count += 1 if (meld_type == PACKED_QUAD_OPEN) || (meld_type == PACKED_QUAD_CLOSED)
        end
        index += 1
      end

      dragon_bits = triplet_mask & DRAGON_TILES_MASK
      wind_bits = triplet_mask & WIND_TILES_MASK
      dragon_triplets = dragon_bits.zero? ? 0 : Waits.popcount(dragon_bits)
      wind_triplets = wind_bits.zero? ? 0 : Waits.popcount(wind_bits)

      yakuman = evaluate_yakuman(
        all_tiles_mask:, head:, wait_type:, scoring_context:, closed_triplet_count:, quad_count:, dragon_triplets:,
        wind_triplets:
      )
      return yakuman unless yakuman.zero?

      menzen = (scoring_context & SCORING_MENZEN_BIT) != 0
      tsumo = (scoring_context & CONTEXT_TSUMO) != 0
      round_wind = (scoring_context >> CONTEXT_ROUND_WIND_SHIFT) & CONTEXT_WIND_MASK
      seat_wind = (scoring_context >> CONTEXT_SEAT_WIND_SHIFT) & CONTEXT_WIND_MASK

      yaku = situational_yaku_for(scoring_context, menzen:, tsumo:)
      yaku |= yakuhai_yaku_for(triplet_mask:, round_wind:, seat_wind:) unless (triplet_mask & Tile::ZIHAI_MASK).zero?

      pinfu_eligible =
        menzen &&
        (sequence_count == MAX_MELDS) &&
        (wait_type == WAIT_RYANMEN) &&
        !yakuhai_tile?(head, round_wind:, seat_wind:)
      yaku |= YAKU_PINFU if pinfu_eligible
      yaku |= YAKU_TANYAO if (all_tiles_mask & Tile::NON_SIMPLE_MASK).zero?

      if menzen && (sequence_count >= 2) && (Waits.popcount(sequence_mask) < sequence_count)
        yaku |= peikou_yaku_for(packed_melds)
      end

      yaku |= evaluate_sequence_yaku(sequence_mask) unless sequence_mask.zero?
      sanshoku_doukou = triplet_mask & (triplet_mask >> PINZU_OFFSET) & (triplet_mask >> SOUZU_OFFSET) & SUIT_MASK_9
      yaku |= YAKU_SANSHOKU_DOUKOU unless sanshoku_doukou.zero?
      yaku |= YAKU_TOITOI if sequence_count.zero?
      yaku |= YAKU_SANANKOU if closed_triplet_count == 3
      yaku |= YAKU_SANKANTSU if quad_count == 3
      dragon_head = (head >= DRAGON_START) && (head <= RED_DRAGON_TILE)
      yaku |= YAKU_SHOUSANGEN if (dragon_triplets == 2) && dragon_head

      yaku |= evaluate_terminal_yaku(all_tiles_mask:, head:, sequence_mask:, triplet_mask:, sequence_count:)
      yaku | flush_yaku_for(all_tiles_mask)
    end
    private_class_method :evaluate_regular_yaku

    def yakuhai_yaku_for(triplet_mask:, round_wind:, seat_wind:)
      yaku = 0
      yaku |= YAKU_YAKUHAI_HAKU if (triplet_mask & (1 << WHITE_DRAGON_TILE)) != 0
      yaku |= YAKU_YAKUHAI_HATSU if (triplet_mask & (1 << GREEN_DRAGON_TILE)) != 0
      yaku |= YAKU_YAKUHAI_CHUN if (triplet_mask & (1 << RED_DRAGON_TILE)) != 0
      yaku |= YAKU_YAKUHAI_BAKAZE if (triplet_mask & (1 << (EAST_TILE + round_wind))) != 0
      yaku |= YAKU_YAKUHAI_JIKAZE if (triplet_mask & (1 << (EAST_TILE + seat_wind))) != 0
      yaku
    end
    private_class_method :yakuhai_yaku_for

    def peikou_yaku_for(packed_melds)
      key0 = sequence_key_at(packed_melds, 0)
      key1 = sequence_key_at(packed_melds, 1)
      key2 = sequence_key_at(packed_melds, 2)
      key3 = sequence_key_at(packed_melds, 3)

      peikou_pairs = count_peikou_pairs(key0, key1, key2, key3)
      return YAKU_RYANPEIKOU if peikou_pairs == 2
      return YAKU_IIPEIKOU if peikou_pairs == 1

      0
    end
    private_class_method :peikou_yaku_for

    def sequence_key_at(packed_melds, index)
      meld = (packed_melds >> (index * PACKED_MELD_BITS)) & PACKED_MELD_MASK
      meld_type = (meld >> PACKED_MELD_TYPE_SHIFT) & PACKED_MELD_TYPE_MASK
      sequence_meld = (meld_type == PACKED_SEQUENCE_CLOSED) || (meld_type == PACKED_SEQUENCE_OPEN)
      sequence_meld ? (meld & PACKED_MELD_BASE_MASK) : NO_SEQUENCE_KEY
    end
    private_class_method :sequence_key_at

    def evaluate_yakuman(
      all_tiles_mask:, head:, wait_type:, scoring_context:, closed_triplet_count:, quad_count:, dragon_triplets:,
      wind_triplets:
    )
      chuuren_grade = (scoring_context >> SCORING_CHUUREN_SHIFT) & SCORING_CHUUREN_MASK

      yakuman = 0
      yakuman |= YAKU_TENHOU if (scoring_context & CONTEXT_TENHOU) != 0
      yakuman |= YAKU_CHIIHOU if (scoring_context & CONTEXT_CHIIHOU) != 0
      if closed_triplet_count == MAX_MELDS
        yakuman |= ((wait_type == WAIT_TANKI) ? YAKU_SUUANKOU_TANKI : YAKU_SUUANKOU)
      end
      yakuman |= YAKU_DAISANGEN if dragon_triplets == 3
      wind_head = (head >= EAST_TILE) && (head <= NORTH_TILE)
      if wind_triplets == MAX_MELDS
        yakuman |= YAKU_DAISUUSHII
      elsif (wind_triplets == 3) && wind_head
        yakuman |= YAKU_SHOUSUUSHII
      end
      yakuman |= YAKU_TSUUIISOU if (all_tiles_mask & ~Tile::ZIHAI_MASK).zero?
      yakuman |= YAKU_RYUUIISOU if (all_tiles_mask & ~Tile::GREEN_MASK).zero?
      yakuman |= YAKU_CHINROUTOU if (all_tiles_mask & ~Tile::TERMINAL_MASK).zero?
      yakuman |= YAKU_CHUUREN_9 if chuuren_grade == CHUUREN_PURE_NINE
      yakuman |= YAKU_CHUUREN if chuuren_grade == CHUUREN_NORMAL
      yakuman |= YAKU_SUUKANTSU if quad_count == MAX_MELDS
      yakuman
    end
    private_class_method :evaluate_yakuman

    def evaluate_sequence_yaku(sequence_mask)
      yaku = 0
      sanshoku_doujun = sequence_mask & (sequence_mask >> PINZU_OFFSET) & (sequence_mask >> SOUZU_OFFSET) & SUIT_MASK_9
      yaku |= YAKU_SANSHOKU_DOUJUN unless sanshoku_doujun.zero?
      ittsuu =
        ((sequence_mask & ITTSUU_SEQUENCE_MASK) == ITTSUU_SEQUENCE_MASK) ||
        (((sequence_mask >> PINZU_OFFSET) & ITTSUU_SEQUENCE_MASK) == ITTSUU_SEQUENCE_MASK) ||
        (((sequence_mask >> SOUZU_OFFSET) & ITTSUU_SEQUENCE_MASK) == ITTSUU_SEQUENCE_MASK)
      yaku |= YAKU_ITTSUU if ittsuu
      yaku
    end
    private_class_method :evaluate_sequence_yaku

    # Honroutou / Junchan / Chanta (mutually exclusive)
    def evaluate_terminal_yaku(all_tiles_mask:, head:, sequence_mask:, triplet_mask:, sequence_count:)
      return YAKU_HONROUTOU if (all_tiles_mask & Tile::SIMPLE_MASK).zero?
      return 0 if sequence_count.zero?
      return 0 unless (sequence_mask & ~EDGE_SEQUENCE_MASK).zero?

      terminal_head = (Tile::TERMINAL_MASK & (1 << head)) != 0
      return YAKU_JUNCHAN if (triplet_mask & ~Tile::TERMINAL_MASK).zero? && terminal_head

      non_simple_head = (Tile::NON_SIMPLE_MASK & (1 << head)) != 0
      return YAKU_CHANTA if (triplet_mask & Tile::SIMPLE_MASK).zero? && non_simple_head

      0
    end
    private_class_method :evaluate_terminal_yaku

    def calculate_regular_fu(packed_melds:, head:, wait_type:, ron_opened_index:, pinfu:, scoring_context:)
      menzen = (scoring_context & SCORING_MENZEN_BIT) != 0
      tsumo = (scoring_context & CONTEXT_TSUMO) != 0
      return PINFU_TSUMO_FU if pinfu && tsumo
      return PINFU_RON_FU if pinfu && !tsumo

      round_wind = (scoring_context >> CONTEXT_ROUND_WIND_SHIFT) & CONTEXT_WIND_MASK
      seat_wind = (scoring_context >> CONTEXT_SEAT_WIND_SHIFT) & CONTEXT_WIND_MASK

      fu = BASE_FU
      fu += MENZEN_RON_FU if menzen && !tsumo
      fu += TSUMO_FU if tsumo
      single_wait_fu = (wait_type == WAIT_KANCHAN) || (wait_type == WAIT_PENCHAN) || (wait_type == WAIT_TANKI)
      fu += SINGLE_WAIT_FU if single_wait_fu

      # Head fu (dragon = +2, round wind = +2, seat wind = +2; double wind = +4)
      if head >= DRAGON_START
        fu += YAKUHAI_HEAD_FU
      elsif head >= EAST_TILE
        fu += YAKUHAI_HEAD_FU if head == (EAST_TILE + round_wind)
        fu += YAKUHAI_HEAD_FU if head == (EAST_TILE + seat_wind)
      end

      fu += melds_fu(packed_melds, ron_opened_index)

      # Open pinfu-shape (open hand with 0 extra fu on ron) -> 30 fu
      open_pinfu_shape = !menzen && (fu == BASE_FU)
      return OPEN_PINFU_FU if open_pinfu_shape

      ((fu + FU_ROUND_UNIT - 1) / FU_ROUND_UNIT) * FU_ROUND_UNIT
    end
    private_class_method :calculate_regular_fu

    def melds_fu(packed_melds, ron_opened_index)
      fu = 0
      index = 0
      while index < MAX_MELDS
        meld = (packed_melds >> (index * PACKED_MELD_BITS)) & PACKED_MELD_MASK
        meld_type = effective_meld_type(meld:, index:, ron_opened_index:)
        if (meld_type != PACKED_SEQUENCE_CLOSED) && (meld_type != PACKED_SEQUENCE_OPEN)
          base = meld & PACKED_MELD_BASE_MASK
          simple_fu =
            case meld_type
            when PACKED_TRIPLET_OPEN   then TRIPLET_OPEN_SIMPLE_FU
            when PACKED_TRIPLET_CLOSED then TRIPLET_CLOSED_SIMPLE_FU
            when PACKED_QUAD_OPEN      then QUAD_OPEN_SIMPLE_FU
            when PACKED_QUAD_CLOSED    then QUAD_CLOSED_SIMPLE_FU
            else 0
            end
          fu += (Tile::NON_SIMPLE_MASK & (1 << base)).zero? ? simple_fu : (simple_fu * NON_SIMPLE_FU_MULTIPLIER)
        end
        index += 1
      end
      fu
    end
    private_class_method :melds_fu

    # A closed triplet completed by Ron counts as open for fu and closed-triplet yaku.
    def effective_meld_type(meld:, index:, ron_opened_index:)
      meld_type = (meld >> PACKED_MELD_TYPE_SHIFT) & PACKED_MELD_TYPE_MASK
      ((index == ron_opened_index) && (meld_type == PACKED_TRIPLET_CLOSED)) ? PACKED_TRIPLET_OPEN : meld_type
    end
    private_class_method :effective_meld_type

    def pack_points(total_han:, total_fu:, yakuman_multiplier:, scoring_context:)
      tsumo = (scoring_context & CONTEXT_TSUMO) != 0
      dealer = (scoring_context & CONTEXT_SEAT_WIND_FIELD).zero?
      honba = (scoring_context >> CONTEXT_HONBA_SHIFT) & CONTEXT_HONBA_MASK
      opponent_count = (scoring_context & CONTEXT_SANMA).zero? ? YONMA_OPPONENT_COUNT : SANMA_OPPONENT_COUNT

      base = base_points_for(total_han:, total_fu:, yakuman_multiplier:)
      raw_han =
        if yakuman_multiplier > 0
          YAKUMAN_HAN_UNIT * yakuman_multiplier
        else
          total_han
        end
      stored_han = clamp_upper(raw_han, RESULT_HAN_MASK)
      stored_fu = (yakuman_multiplier > 0) ? 0 : total_fu

      if tsumo
        honba_bonus = honba * HONBA_BONUS_PER_OPPONENT
        if dealer
          dealer_payment = 0
          non_dealer_payment = ceil100(base * DEALER_TSUMO_MULTIPLIER) + honba_bonus
          total_payment = non_dealer_payment * opponent_count
        else
          dealer_payment = ceil100(base * DEALER_TSUMO_MULTIPLIER) + honba_bonus
          non_dealer_payment = ceil100(base) + honba_bonus
          total_payment = dealer_payment + (non_dealer_payment * (opponent_count - 1))
        end
      else
        multiplier = dealer ? DEALER_RON_MULTIPLIER : NON_DEALER_RON_MULTIPLIER
        ron_payment = ceil100(base * multiplier) + (honba * HONBA_BONUS_PER_OPPONENT * opponent_count)
        dealer_payment = ron_payment
        non_dealer_payment = 0
        total_payment = ron_payment
      end

      pack_score_result(
        stored_han:, stored_fu:, dealer_payment:, non_dealer_payment:, total_payment:, yakuman_multiplier:
      )
    end
    private_class_method :pack_points

    def pack_score_result(
      stored_han:, stored_fu:, dealer_payment:, non_dealer_payment:, total_payment:, yakuman_multiplier:
    )
      (stored_han & RESULT_HAN_MASK) |
        ((stored_fu & RESULT_FU_MASK) << RESULT_FU_SHIFT) |
        (((dealer_payment / POINT_UNIT) & RESULT_PAY_MASK) << RESULT_DEALER_PAY_SHIFT) |
        (((non_dealer_payment / POINT_UNIT) & RESULT_PAY_MASK) << RESULT_NON_DEALER_PAY_SHIFT) |
        (((total_payment / POINT_UNIT) & RESULT_PAY_MASK) << RESULT_TOTAL_SHIFT) |
        ((yakuman_multiplier & RESULT_YAKUMAN_MASK) << RESULT_YAKUMAN_SHIFT)
    end
    private_class_method :pack_score_result

    def base_points_for(total_han:, total_fu:, yakuman_multiplier:)
      return BASE_YAKUMAN * yakuman_multiplier if yakuman_multiplier > 0
      return BASE_YAKUMAN if total_han >= KAZOE_YAKUMAN_HAN
      return BASE_SANBAIMAN if total_han >= SANBAIMAN_HAN
      return BASE_BAIMAN if total_han >= BAIMAN_HAN
      return BASE_HANEMAN if total_han >= HANEMAN_HAN

      mangan =
        (total_han >= MANGAN_HAN) ||
        ((total_han == MANGAN_4HAN) && (total_fu >= MANGAN_4HAN_FU)) ||
        ((total_han == MANGAN_3HAN) && (total_fu >= MANGAN_3HAN_FU))
      return BASE_MANGAN if mangan

      raw_base = total_fu * (1 << (total_han + BASE_POINTS_HAN_SHIFT_OFFSET))
      clamp_upper(raw_base, BASE_MANGAN)
    end
    private_class_method :base_points_for

    # =========================================================================
    # Private Stage 4: Small Pure Bitwise Helpers
    # =========================================================================

    def situational_yaku_for(context, menzen:, tsumo:)
      yaku = 0
      if menzen
        if (context & CONTEXT_DOUBLE_RIICHI) != 0
          yaku |= YAKU_DOUBLE_RIICHI
        elsif (context & CONTEXT_RIICHI) != 0
          yaku |= YAKU_RIICHI
        end
        riichi_declared = (yaku & (YAKU_RIICHI | YAKU_DOUBLE_RIICHI)) != 0
        yaku |= YAKU_IPPATSU if ((context & CONTEXT_IPPATSU) != 0) && riichi_declared
        yaku |= YAKU_MENZEN_TSUMO if tsumo
      end

      yaku |= YAKU_RINSHAN if ((context & CONTEXT_RINSHAN) != 0) && tsumo
      yaku |= YAKU_CHANKAN if ((context & CONTEXT_CHANKAN) != 0) && !tsumo
      if (context & CONTEXT_HAITEI) != 0
        yaku |= tsumo ? YAKU_HAITEI : YAKU_HOUTEI
      end
      yaku
    end
    private_class_method :situational_yaku_for

    def flush_yaku_for(all_tiles_mask)
      manzu_present = (all_tiles_mask & (SUIT_MASK_9 << MANZU_OFFSET)).zero? ? 0 : 1
      pinzu_present = (all_tiles_mask & (SUIT_MASK_9 << PINZU_OFFSET)).zero? ? 0 : 1
      souzu_present = (all_tiles_mask & (SUIT_MASK_9 << SOUZU_OFFSET)).zero? ? 0 : 1
      return 0 unless (manzu_present + pinzu_present + souzu_present) == 1

      (all_tiles_mask & Tile::ZIHAI_MASK).zero? ? YAKU_CHINITSU : YAKU_HONITSU
    end
    private_class_method :flush_yaku_for

    # Counts distinct identical sequence pairs among 4 meld keys using a 4-element sorting network.
    def count_peikou_pairs(key0, key1, key2, key3)
      key0, key1 = key1, key0 if key0 > key1
      key2, key3 = key3, key2 if key2 > key3
      key0, key2 = key2, key0 if key0 > key2
      key1, key3 = key3, key1 if key1 > key3
      key1, key2 = key2, key1 if key1 > key2

      first_pair = (key0 != NO_SEQUENCE_KEY) && (key0 == key1)
      second_pair = (key2 != NO_SEQUENCE_KEY) && (key2 == key3)
      middle_pair = (key1 != NO_SEQUENCE_KEY) && (key1 == key2)

      pairs = 0
      if first_pair
        pairs += 1
        pairs += 1 if second_pair
      elsif middle_pair || second_pair
        pairs += 1
      end
      pairs
    end
    private_class_method :count_peikou_pairs

    # Detects Chuuren Poutou (returns CHUUREN_NONE, CHUUREN_NORMAL, or CHUUREN_PURE_NINE).
    def detect_chuuren(manzu:, pinzu:, souzu:, zihai:, win_tile:)
      return CHUUREN_NONE unless Hand.suit_total(zihai).zero?

      if Hand.suit_total(manzu) == FULL_HAND_TILE_COUNT
        suit = manzu
        win_rank = win_tile - MANZU_OFFSET
      elsif Hand.suit_total(pinzu) == FULL_HAND_TILE_COUNT
        suit = pinzu
        win_rank = win_tile - PINZU_OFFSET
      elsif Hand.suit_total(souzu) == FULL_HAND_TILE_COUNT
        suit = souzu
        win_rank = win_tile - SOUZU_OFFSET
      else
        return CHUUREN_NONE
      end

      out_of_suit_range = (win_rank < 0) || (win_rank >= SUIT_RANK_COUNT)
      return CHUUREN_NONE if out_of_suit_range
      return CHUUREN_NONE if Hand.tile_count(suit, TERMINAL_LOW_RANK) < CHUUREN_TERMINAL_MIN_COUNT
      return CHUUREN_NONE if Hand.tile_count(suit, TERMINAL_HIGH_RANK) < CHUUREN_TERMINAL_MIN_COUNT

      rank = 1
      while rank < TERMINAL_HIGH_RANK
        return CHUUREN_NONE if Hand.tile_count(suit, rank) < 1

        rank += 1
      end

      # Pure 9-way wait iff removing win_rank leaves exact [3,1,1,1,1,1,1,1,3]
      win_copies = Hand.tile_count(suit, win_rank)
      terminal_win = (win_rank == TERMINAL_LOW_RANK) || (win_rank == TERMINAL_HIGH_RANK)
      expected_copies = terminal_win ? CHUUREN_PURE_TERMINAL_COUNT : CHUUREN_PURE_SIMPLE_COUNT
      (win_copies == expected_copies) ? CHUUREN_PURE_NINE : CHUUREN_NORMAL
    end
    private_class_method :detect_chuuren

    def count_yakuman_bits(yaku)
      bits = yaku & YAKUMAN_ONLY_MASK
      bits.zero? ? 0 : Waits.popcount(bits)
    end
    private_class_method :count_yakuman_bits

    def count_normal_han(yaku, menzen:)
      kuisagari = menzen ? 0 : KUISAGARI_HAN
      han = Waits.popcount(yaku & YAKU_1HAN_MASK)

      fixed_2han = yaku & YAKU_2HAN_FIXED_MASK
      han += Waits.popcount(fixed_2han) * 2 unless fixed_2han.zero?

      kuisagari_2han = yaku & YAKU_2HAN_KUISAGARI_MASK
      han += Waits.popcount(kuisagari_2han) * (2 - kuisagari) unless kuisagari_2han.zero?

      kuisagari_3han = yaku & YAKU_3HAN_KUISAGARI_MASK
      han += Waits.popcount(kuisagari_3han) * (3 - kuisagari) unless kuisagari_3han.zero?

      han += RYANPEIKOU_HAN if (yaku & YAKU_RYANPEIKOU) != 0
      han += CHINITSU_HAN - kuisagari if (yaku & YAKU_CHINITSU) != 0
      han
    end
    private_class_method :count_normal_han

    def sequence_wait_type(base, win_tile)
      if win_tile == (base + 1)
        WAIT_KANCHAN
      elsif win_tile == base
        # Completed lowest tile of sequence: Penchan if 789, else Ryanmen
        edge_wait = ((base % SUIT_RANK_COUNT) == SEQUENCE_MAX_START_RANK)
        edge_wait ? WAIT_PENCHAN : WAIT_RYANMEN
      else
        # Completed highest tile of sequence: Penchan if 123, else Ryanmen
        edge_wait = ((base % SUIT_RANK_COUNT) == TERMINAL_LOW_RANK)
        edge_wait ? WAIT_PENCHAN : WAIT_RYANMEN
      end
    end
    private_class_method :sequence_wait_type

    # Compares two packed scores by 高点法 (total_points, then han, then fu).
    def score_rank(score)
      return 0 if score.zero?

      (((score >> RESULT_TOTAL_SHIFT) & RESULT_PAY_MASK) << SCORE_RANK_TOTAL_SHIFT) |
        (((score >> RESULT_HAN_SHIFT) & RESULT_HAN_MASK) << SCORE_RANK_HAN_SHIFT) |
        ((score >> RESULT_FU_SHIFT) & RESULT_FU_MASK)
    end
    private_class_method :score_rank

    def clamp_upper(value, max_value)
      (value > max_value) ? max_value : value
    end
    private_class_method :clamp_upper

    def clamp_non_negative(value, max_value)
      return 0 if value < 0

      clamp_upper(value, max_value)
    end
    private_class_method :clamp_non_negative

    def ceil100(points) = ((points + POINT_UNIT - 1) / POINT_UNIT) * POINT_UNIT
    private_class_method :ceil100

    def yakuhai_tile?(tile, round_wind:, seat_wind:)
      (tile >= DRAGON_START) || (tile == (EAST_TILE + round_wind)) || (tile == (EAST_TILE + seat_wind))
    end
    private_class_method :yakuhai_tile?

    def build_all_tiles_mask(manzu:, pinzu:, souzu:, zihai:, fixed_melds:, fixed_meld_count:)
      mask = Hand.present_mask(manzu:, pinzu:, souzu:, zihai:)
      index = 0
      while index < fixed_meld_count
        slot = Hand.meld_slot(fixed_melds, index)
        base = Hand.meld_base_tile(slot)
        meld_type = Hand.meld_type(slot)
        meld_tiles =
          if meld_type == Hand::MELD_CHII
            (1 << base) | (1 << (base + 1)) | (1 << (base + 2))
          else
            1 << base
          end
        mask |= meld_tiles
        index += 1
      end
      mask
    end
    private_class_method :build_all_tiles_mask

    def pack_fixed_melds(fixed_melds:, fixed_meld_count:)
      packed = 0
      index = 0
      while index < fixed_meld_count
        slot = Hand.meld_slot(fixed_melds, index)
        base = Hand.meld_base_tile(slot)
        packed_type =
          case Hand.meld_type(slot)
          when Hand::MELD_CHII then PACKED_SEQUENCE_OPEN
          when Hand::MELD_PON then PACKED_TRIPLET_OPEN
          when Hand::MELD_CLOSED_QUAD then PACKED_QUAD_CLOSED
          else PACKED_QUAD_OPEN
          end
        packed |= ((base | (packed_type << PACKED_MELD_TYPE_SHIFT)) << (index * PACKED_MELD_BITS))
        index += 1
      end
      packed
    end
    private_class_method :pack_fixed_melds
  end
end
