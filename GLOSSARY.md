# PaiCalc Terminology Glossary

`paicalc` で使用する麻雀ドメイン用語の対照辞書です。不適切な命名や表記揺れを防ぐため、本プロジェクトで実際に用いる用語に限定して管理します。

## 表記ルール

- **用語**を主（primary）とし、漢字表記を基本とします（送り仮名・カタカナ混じりの定着表記を含み、対応する表記が無い場合は空欄にします）。
- **カナ**は日常遣いでのカタカナ表記・読みを補助します（漢字表記が存在しても日常的にカナが定着している語を含みます）。
- **ローマ字**はアルファベット転写を記載します。
- **英語**は英語圏のリーチ麻雀で定着している対訳のみ記載し、該当が無い場合は空欄にします。
- **コード表記**は識別子（定数・メソッド・変数名）で採用する正準表記です。
  - 構造・牌分類・場況の基本概念は原則**英語**を用います（例: `tile`, `meld`, `sequence`, `triplet`, `quad`, `head`, `terminal`, `simple`, `non_simple`, `dealer`, `round_wind`）。
  - 4 スート・リーチ麻雀固有の概念・役名・待ち形・鳴き種別・点数ランクは原則**ローマ字**を用います（例: `manzu`, `pinzu`, `souzu`, `zihai`, `shanten`, `tenpai`, `agari`, `furiten`, `menzen`, `chii`, `pon`, `kan`, `han`, `fu`, `tanyao`, `ryanmen`）。

---

## 1. 牌・牌種分類

| 用語 | カナ | ローマ字 | 英語 | コード表記 | 備考 |
|---|---|---|---|---|---|
| 牌 | パイ | pai | tile | `tile` | |
| 数牌 | スウパイ | suupai | number tiles / suited tiles | `number_suit` | 萬子・筒子・索子の 3 スート（字牌を含まない）。4 スート全体 (`suit`) と区別する |
| 萬子 | マンズ | manzu | characters | `manzu` / `m` | 4 スートの 1 つ。`m` は MPSZ 表記および引数略記に限定 |
| 筒子 | ピンズ | pinzu | circles / dots | `pinzu` / `p` | 4 スートの 1 つ。`p` は MPSZ 表記および引数略記に限定 |
| 索子 | ソウズ | souzu | bamboos | `souzu` / `s` | 4 スートの 1 つ。`s` は MPSZ 表記および引数略記に限定 |
| 字牌 | ジハイ | zihai | honors | `zihai` / `z` | 4 スートの 1 つ。`z` は MPSZ および引数略記に限定。現行コードでは `honor` が残存（整理対象） |
| 中張牌 | チュンチャンパイ | chunchanpai | simples | `simple` | 数牌の 2〜8 |
| 老頭牌 | ロウトウパイ | routoupai | terminals | `terminal` | 数牌の 1・9（字牌を含まない） |
| 幺九牌 | ヤオチュウハイ | yaochuuhai | non-simples | `non_simple` | 老頭牌と字牌の和集合 |
| 風牌 | カゼハイ | kazehai | winds | `wind` | 東・南・西・北の総称 |
| 東 | トン | ton | east | `east` | |
| 南 | ナン | nan | south | `south` | |
| 西 | シャー | sha | west | `west` | |
| 北 | ペー | pei | north | `north` | |
| 三元牌 | サンゲンパイ | sangenpai | dragons | `dragon` | 白・發・中の総称 |
| 白 | ハク | haku | white dragon | `white_dragon` | 牌種識別子として英語を使用（役名では `yakuhai_haku`） |
| 發 | ハツ | hatsu | green dragon | `green_dragon` | 牌種識別子として英語を使用（役名では `yakuhai_hatsu`） |
| 中 | チュン | chun | red dragon | `red_dragon` | 牌種識別子として英語を使用（役名では `yakuhai_chun`） |
| 宝牌 | ドラ | dora | | `dora` | 漢字は中国麻雀表記。日常は「ドラ」 |
| ドラ表示牌 | ドラヒョウジハイ | dora hyoujihai | dora indicator | `dora_indicator` | ドラそのものと混同しない。現行コードでは `indicator` が残存（整理対象） |
| 裏ドラ | ウラドラ | ura dora | | `ura_dora` | |
| 赤ドラ | アカドラ | akadora | red dora / red five | `red_dora` | 赤 5 のドラ牌。現行コードでは `red_five` / `akadora` が併存（整理対象） |

---

## 2. 手牌・面子・副露・席

| 用語 | カナ | ローマ字 | 英語 | コード表記 | 備考 |
|---|---|---|---|---|---|
| 手牌 | テハイ | tehai | hand | `hand` | プレイヤーが持つ牌すべて（純手牌 ＋ 副露面子） |
| 純手牌 | ジュンテハイ | juntehai | standing tiles | `standing_tiles` | 手元に立ててある未副露の牌（副露面子を含まない）。現行コードでは `closed_hand` が残存（整理対象） |
| 面子 | メンツ | mentsu | meld | `meld` | 和了形を構成する 3 枚（槓子は 4 枚）の組 |
| 副露面子 | フウロメンツ | fuuro mentsu | fixed meld | `fixed_meld` | 副露により卓上に固定された面子（暗槓を含む）。明面子（吃・碰・明槓）と暗面子（暗槓）に大別。現行コードでは `declared_meld` が残存（整理対象） |
| 明面子 | ミンメンツ | minmentsu | open meld | `open_meld` | 吃・碰・明槓による明順子・明刻・明槓、およびロン和了で完成した明刻 |
| 暗面子 | アンメンツ | anmentsu | closed meld | `closed_meld` | 純手牌内の暗順子・暗刻、および副露面子としての暗槓 |
| 順子 | シュンツ | shuntsu | sequence | `sequence` | 同種数牌の連続 3 枚 |
| 暗順子 | アンシュンツ | anshuntsu | closed sequence | `closed_sequence` | 純手牌内で揃えた順子 |
| 明順子 | ミンシュンツ | minshuntsu | open sequence | `open_sequence` | 吃により完成した順子 |
| 刻子 | コウツ | koutsu | triplet | `triplet` | 同種牌 3 枚の組 |
| 暗刻 | アンコウ | ankou | closed triplet | `closed_triplet` | 純手牌内で揃えた刻子。明刻 (`open_triplet`) と対称。現行コードでは `concealed_triplet` が残存（整理対象） |
| 明刻 | ミンコウ | minkou | open triplet | `open_triplet` | 碰または双碰待ちロン和了で完成した刻子 |
| 槓子 | カンツ | kantsu | quad | `quad` | 同種牌 4 枚の槓 |
| 暗槓 | アンカン | ankan | closed quad | `closed_quad` | 手牌の 4 枚で宣言する槓。副露面子 (`fixed_meld`) のうちの暗面子 (`closed_meld`) にあたり、門前を維持する。現行コードでは `ankan` が残存（整理対象） |
| 明槓 | ミンカン | minkan | open quad | `open_quad` | 副露による明面子の槓。大明槓・加槓（小明槓）は点数計算上同一のため本プロジェクトでは区別しない（現行コードでは `daiminkan` / `kakan` が残存・整理対象） |
| 対子 | トイツ | toitsu | pair | `pair` | 同種牌 2 枚の組。雀頭 (`head`) と区別する |
| 雀頭 | ジャントウ | jantou | head | `head` | 通常和了形における頭 1 組。対子 (`pair`) と区別する |
| 吃 | チー | chii | | `chii` | 上家の打牌で明順子を作る副露 |
| 碰 | ポン | pon | | `pon` | 他家の打牌で明刻を作る副露 |
| 槓 | カン | kan | | `kan` | 槓子を宣言する副露の総称 |
| 門前 | メンゼン | menzen | closed hand | `menzen` | 副露面子 (`fixed_meld`) の中に明面子 (`open_meld`) が 1 つも無い状態（対義: 非門前 `open hand`）。暗槓および双碰待ちロン和了による明刻は門前を維持する |
| 自家 | ジチャ | jicha | self | `jicha` | 自分自身の席 |
| 下家 | シモチャ | shimocha | right | `shimocha` | 右隣の席 |
| 対面 | トイメン | toimen | across | `toimen` | 正面の席 |
| 上家 | カミチャ | kamicha | left | `kamicha` | 左隣の席 |

---

## 3. 向聴・聴牌・待ち・河・振聴

| 用語 | カナ | ローマ字 | 英語 | コード表記 | 備考 |
|---|---|---|---|---|---|
| 向聴 | シャンテン | shanten | | `shanten` | 聴牌までに必要な最小交換枚数（和了 `-1`、聴牌 `0`） |
| 一向聴 | イーシャンテン | iishanten | | | 向聴数が `1` の状態 |
| 聴牌 | テンパイ | tenpai | ready hand | `tenpai` | あと 1 枚で和了となる状態（向聴数 `0`） |
| 不聴 | ノーテン | noten | | `noten` | 聴牌していない状態（自家で待ち牌を 4 枚使い切った場合を含む） |
| 空聴 | カラテン | karaten | empty-wall tenpai | `karaten` | 他家の河・副露やドラ表示牌により山に残枚数が無くても維持される聴牌 |
| 和了 | アガリ | agari | win / winning hand | `agari` | 和了状態 |
| 和了牌 | アガリハイ | agarihai | winning tile | `win_tile` | 和了を完成させた牌 |
| 待ち | マチ | machi | wait | `wait` | 聴牌時に和了となる牌、またはその形 |
| 両面待ち | リャンメンマチ | ryanmen | two-sided wait | `ryanmen` | 例: 23 に対する 1・4 待ち |
| 双碰待ち | シャンポンマチ | shanpon | dual-pair wait | `shanpon` | 2 組の対子いずれかで刻子を作る待ち |
| 嵌張待ち | カンチャンマチ | kanchan | middle wait | `kanchan` | 例: 13 に対する 2 待ち |
| 辺張待ち | ペンチャンマチ | penchan | edge wait | `penchan` | 12 の 3 待ち、または 89 の 7 待ち |
| 単騎待ち | タンキマチ | tanki | single wait | `tanki` | 雀頭を完成させる待ち |
| 有効牌 | ユウコウハイ | yuukouhai | effective tiles | `effective_tiles` | 引くと向聴数が下がる牌の集合。現行コードでは `ukeire_mask` が残存（整理対象） |
| 受け入れ | ウケイレ | ukeire | acceptances | `acceptances` | 有効牌の残枚数（受け入れの広さ）。現行コードでは `ukeire` / `live_tile_count` が残存（整理対象） |
| 捨て牌 | ステハイ | sutehai | discard | `discard` | 手牌から切った牌 |
| 河 | カワ | kawa | river | `river` | 捨て牌が並ぶ場 |
| 振聴 | フリテン | furiten | | `furiten` | ロン和了できない状態 |
| 捨て牌振聴 | ステハイフリテン | sutehai furiten | discard furiten | `discard_furiten` | 自分の捨て牌に待ち牌が含まれる振聴 |
| 同巡振聴 | ドウジュンフリテン | doujun furiten | temporary furiten | `temporary_furiten` | 自分の直前の打牌後に待ち牌を見逃した同巡内の振聴 |
| 立直後振聴 | リーチゴフリテン | riichi-go furiten | post-riichi furiten | `riichi_furiten` | 立直宣言後に待ち牌を見逃した永続振聴 |

---

## 4. 点数・場況・ルール

| 用語 | カナ | ローマ字 | 英語 | コード表記 | 備考 |
|---|---|---|---|---|---|
| 飜 | ハン | han | | `han` | 役とドラによる翻数 |
| 符 | フ | fu | | `fu` | 和了形・待ち・面子構成から算出する符 |
| 親 | オヤ | oya | dealer | `dealer` | 東家のプレイヤー |
| 子 | コ | ko | non-dealer | `non_dealer` | 親以外のプレイヤー |
| 場風 | バカゼ | bakaze | round wind | `round_wind` | 局の場風（東場・南場など） |
| 自風 | ジカゼ | jikaze | seat wind | `seat_wind` | プレイヤー自身の席風 |
| 連風 | レンプウ | renpuu | double wind | | 場風と自風が一致する風（連風雀頭は +4 符） |
| 本場 | ホンバ | honba | | `honba` | 積み棒の本数 |
| 自摸 | ツモ | tsumo | self-draw | `tsumo` | 山から自力で牌を引くこと、または自摸和了 |
| 栄 | ロン | ron | win by discard | `ron` | 栄和の略。他家の打牌による和了 |
| 役 | ヤク | yaku | | `yaku` | 和了に必要な成立役 |
| 役牌 | ヤクハイ | yakuhai | value tile | `yakuhai` | 三元牌・場風牌・自風牌 |
| 喰い下がり | クイサガリ | kuisagari | open-hand han reduction | `kuisagari` | 非門前により飜数が 1 飜下がる性質 |
| 喰い断 | クイタン | kuitan | open tanyao | `kuitan` | 非門前の断幺九 |
| 喰い平和形 | クイピンフケイ | kui-pinfu-kei | open pinfu-shape | `open_pinfu` | 非門前手で付加符が 0 のロン和了（30 符扱い） |
| 高点法 | コウテンホウ | koutenhou | highest-scoring interpretation | | 総得点 → 飜 → 符の順で最高解釈を選ぶ原則 |
| 満貫 | マンガン | mangan | | `mangan` | 基本点 2000 |
| 跳満 | ハネマン | haneman | | `haneman` | 基本点 3000 |
| 倍満 | バイマン | baiman | | `baiman` | 基本点 4000 |
| 三倍満 | サンバイマン | sanbaiman | | `sanbaiman` | 基本点 6000 |
| 役満 | ヤクマン | yakuman | | `yakuman` | 基本点 8000 |
| 数え役満 | カゾエヤクマン | kazoe yakuman | counted yakuman | `kazoe_yakuman` | 通常役とドラの合計が 13 飜以上の役満 |
| 複合役満 | フクゴウヤクマン | fukugou yakuman | composite yakuman | | 複数の役満が同時に成立し倍率が加算される扱い |

---

## 5. 役（通常役・30種）

役名はローマ字をコード表記とします（`double_riichi` のように元来英語由来の語を含む場合を除く）。

| 用語 | カナ | ローマ字 | 英語 | コード表記 | 備考 |
|---|---|---|---|---|---|
| 立直 | リーチ | riichi | | `riichi` | |
| 一発 | イッパツ | ippatsu | | `ippatsu` | |
| 門前清自摸和 | メンゼンチンツモホウ / ツモ | menzenchin tsumohou | fully closed hand | `menzen_tsumo` | |
| 平和 | ピンフ | pinfu | | `pinfu` | |
| 断幺九 | タンヤオチュウ / タンヤオ | tanyao | all simples | `tanyao` | |
| 一盃口 | イーペーコー | iipeikou | pure double sequence | `iipeikou` | |
| 役牌（白） | ヤクハイ（ハク） | yakuhai (haku) | white dragon | `yakuhai_haku` | 現行コードでは `yakuhai_white_dragon` が残存（整理対象） |
| 役牌（發） | ヤクハイ（ハツ） | yakuhai (hatsu) | green dragon | `yakuhai_hatsu` | 現行コードでは `yakuhai_green_dragon` が残存（整理対象） |
| 役牌（中） | ヤクハイ（チュン） | yakuhai (chun) | red dragon | `yakuhai_chun` | 現行コードでは `yakuhai_red_dragon` が残存（整理対象） |
| 場風牌 | バカゼハイ | bakazehai | round wind | `yakuhai_bakaze` | 現行コードでは `yakuhai_round` が残存（整理対象） |
| 自風牌 | ジカゼハイ | jikazehai | seat wind | `yakuhai_jikaze` | 現行コードでは `yakuhai_seat` が残存（整理対象） |
| 嶺上開花 | リンシャンカイホウ | rinshan kaihou | after a kan | `rinshan` | |
| 槍槓 | チャンカン | chankan | robbing a kan | `chankan` | |
| 海底摸月 | ハイテイモユエ / ハイテイ | haitei moyue | under the sea | `haitei` | 最終自摸牌による和了 |
| 河底撈魚 | ホウテイラオユイ / ホウテイ | houtei raoyui | under the river | `houtei` | 最終打牌によるロン和了 |
| 両立直 | ダブルリーチ | daburu riichi | double riichi | `double_riichi` | 表示名は「ダブル立直」 |
| 七対子 | チートイツ | chiitoitsu | seven pairs | `chiitoitsu` | 現行 CLI 出力では `chiitoi` が残存（整理対象） |
| 混全帯幺九 | ホンチャンタイヤオチュウ / チャンタ | chanta | half outside hand | `chanta` | |
| 一気通貫 | イッキツウカン / イッツー | ikkitsuukan / ittsuu | pure straight | `ittsuu` | |
| 三色同順 | サンショクドウジュン | sanshoku doujun | mixed triple sequence | `sanshoku_doujun` | |
| 三色同刻 | サンショクドウコウ | sanshoku doukou | triple triplets | `sanshoku_doukou` | |
| 三槓子 | サンカンツ | sankantsu | three quads | `sankantsu` | |
| 対々和 | トイトイホウ / トイトイ | toitoi | all triplets | `toitoi` | |
| 三暗刻 | サンアンコウ | sanankou | three closed triplets | `sanankou` | |
| 小三元 | ショウサンゲン | shousangen | little three dragons | `shousangen` | |
| 混老頭 | ホンロウトウ | honroutou | all terminals and honors | `honroutou` | |
| 二盃口 | リャンペーコー | ryanpeikou | twice pure double sequence | `ryanpeikou` | |
| 純全帯幺九 | ジュンチャンタイヤオチュウ / ジュンチャン | junchan | fully outside hand | `junchan` | |
| 混一色 | ホンイーソー / ホンイツ | honitsu | half flush | `honitsu` | |
| 清一色 | チンイーソー / チンイツ | chinitsu | full flush | `chinitsu` | |

---

## 6. 役満（15種）

| 用語 | カナ | ローマ字 | 英語 | コード表記 | 備考 |
|---|---|---|---|---|---|
| 国士無双 | コクシムソウ | kokushi musou | thirteen orphans | `kokushi` | |
| 国士無双十三面待ち | コクシムソウジュウサンメンマチ | kokushi musou juusanmenmachi | thirteen-wait thirteen orphans | `kokushi_13` | |
| 四暗刻 | スーアンコウ | suuankou | four closed triplets | `suuankou` | |
| 四暗刻単騎 | スーアンコウタンキ | suuankou tanki | single-wait four closed triplets | `suuankou_tanki` | |
| 大三元 | ダイサンゲン | daisangen | big three dragons | `daisangen` | |
| 小四喜 | ショウスーシー | shousuushii | little four winds | `shousuushii` | |
| 大四喜 | ダイスーシー | daisuushii | big four winds | `daisuushii` | |
| 字一色 | ツーイーソー | tsuuiisou | all honors | `tsuuiisou` | |
| 緑一色 | リューイーソー | ryuuiisou | all green | `ryuuiisou` | 2s・3s・4s・6s・8s・發のみで構成 |
| 清老頭 | チンロウトウ | chinroutou | all terminals | `chinroutou` | |
| 九蓮宝燈 | チューレンポウトウ | chuuren poutou | nine gates | `chuuren` | |
| 純正九蓮宝燈 | ジュンセイチューレンポウトウ | junsei chuuren poutou | pure nine gates | `chuuren_9` | |
| 四槓子 | スーカンツ | suukantsu | four quads | `suukantsu` | |
| 天和 | テンホウ | tenhou | blessing of heaven | `tenhou` | |
| 地和 | チーホウ | chiihou | blessing of earth | `chiihou` | 現行コードでは `chihou` が残存（整理対象） |
