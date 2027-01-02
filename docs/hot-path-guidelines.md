# Hot-Path Performance & Readability Guidelines (Ruby 4.1 + ZJIT)

`lib/` 配下のホットパスにおいて、可読性と ZJIT パフォーマンス（および Zero-Alloc 制約）のバランスをとるための判断基準と実測根拠をまとめたドキュメントです。

本ドキュメントの判断は Ruby / ZJIT の最適化状況に依存します。Ruby のバージョンアップ時は「[4. 再評価手順](#4-再評価手順ruby--zjit-更新時)」の計測を再実行し、差が解消されたメソッドから順次解禁してください。

---

## 1. 適用範囲

| 区分 | 対象 | 方針 |
|---|---|---|
| **ホットパス（本ガイド適用）** | `Hand`（演算・ビット操作部）、`Shanten`、`Waits`、`Furiten`、`Scoring` の計算本体 | ゼロアロケーション厳守。本ガイドの ZJIT 基準に従う |
| **対象外（通常の可読性を優先）** | `CLI`、`Hand.parse` / `format`、`Tile.parse*` / `format_mask`、`Scoring.yaku_names` などの境界 I/O、起動時のみの `LUT.build!`、例外送出パス、`test/`、`bench/` | イディオマティックな Ruby 表現（`positive?`, `nobits?`, `between?` 等）をそのまま使う |

---

## 2. 数値・ビット述語メソッドの使い分け

### 実測結果（Ruby 4.1.0 + ZJIT）

- **環境**: `ruby 4.1.0 (2026-12-28 revision 03a4bcc306) +ZJIT +PRISM [arm64-darwin25]`
- **条件**: ZJIT コンパイル済み `while` ループで 100 万回実行 × 5 回の最速値（ループ自体のオーバーヘッド約 0.5〜0.6 ns を含む）

| 演算子版 | ns/op | 述語メソッド版 | ns/op | 1 回あたりの差 | ホットパスでの扱い |
|---|---:|---|---:|---:|---|
| `(x & m) != 0` | 0.74 | `x.anybits?(m)` | **0.78** | +0.04 ns | **許容（OK）** — ZJIT で演算子と同速 |
| `x == 0` | 1.25 | `x.zero?` | **2.00** | +0.75 ns | **許容（OK）** — 差が小さく広く使用済み（最内ループの極端な箇所のみ演算子を検討） |
| `(x & m) == 0` | 0.66 | `x.nobits?(m)` | **2.96** | +2.30 ns | **避ける** — 未特殊化（純粋演算比で約 10 倍差） |
| `(x & m) == m` | 0.92 | `x.allbits?(m)` | **3.25** | +2.33 ns | **避ける** — 未特殊化 |
| `x < 0` | 0.80 | `x.negative?` | **4.41** | +3.61 ns | **避ける** — 未特殊化 |
| `x > 0` | 0.84 | `x.positive?` | **6.01** | +5.17 ns | **避ける** — 未特殊化 |
| `x >= a && x <= b` | 0.87 | `x.between?(a, b)` | **18.45** | +17.58 ns | **避ける** — `Comparable` 経由で特に重い |

### 判断の理由と運用ルール

1. **呼び出し頻度による影響の違い**
   - `Scoring.evaluate`（約 800〜4,300 ns）全体で 1 回しか呼ばれない箇所では、+2〜5 ns の差は測定誤差に隠れます。
   - 一方、`Shanten`（約 90〜100 ns）や `Waits`（約 170〜520 ns）、あるいは牌・候補ごとに回る**内側ループ**では、1 回あたり +2〜18 ns が積み重なって有意なレイテンシ悪化につながります。
2. **ホットパス内での一貫性**
   - 読み手やコントリビューターが既存コードをそのまま手本にできるよう、「避ける」区分のメソッド（`nobits?` / `allbits?` / `positive?` / `negative?` / `between?`）は、単発呼び出しを含めホットパス全体で使わず演算子で統一します。
   - `anybits?` と `zero?` は許容します。ただし `Waits` の牌走査のような最内ループの終了条件・分岐条件では、`!= 0` / `== 0` を使うことを妨げません。
3. **`.rubocop.yml` との対応**
   - `Style/NumericPredicate`、`Style/BitwisePredicate`、`Style/ComparableBetween` は `lib/**/*` のみ除外し、`test/` と `bench/` では有効にしています。

---

## 3. その他の ZJIT / Zero-Alloc パターン

- **配列アロケーションを伴う構文を避ける**
  - `[a, b].min` や `[a, b].include?(x)` はヒープ配列を割り当てるため、`lib/` では使いません（`Style/MultipleComparison`・`Style/MinMaxComparison` を `lib/**/*` で除外）。
  - 反復は `while` / `until` ループと Fixnum 演算で行います。
- **内側ループでの可変ビットシフトを避ける**
  - ZJIT では可変幅のビットシフト（例: `suit >> shift`）が C 関数呼び出しにフォールバックする場合があります。
  - 牌走査の最内ループでは、1 ステップごとに定数幅でシフトする形（例: `counts >>= COUNT_BITS`）を優先します（`Waits#scan_suit_draws` / `scan_suit_discards`、`Shanten#sanma_manzu_position` 等）。
- **マイクロベンチと全体ベンチを併用する**
  - 1 行のビット読み出しヘルパー（例: `tsumo?` / `dealer?` のようなメソッド）は単体マイクロベンチでは差が 0.1 ns 程度に見えても、候補評価のループ内で繰り返し呼ぶと `Scoring.evaluate` 全体で 2〜3% 悪化することがあります。
  - ホットパスのリファクタリング時はマイクロベンチだけで判断せず、必ず `bench/benchmark.rb` 全体のレイテンシと `ZeroAllocTest` を確認してください。

---

## 4. 再評価手順（Ruby / ZJIT 更新時）

新しい Ruby / ZJIT へ移行した際は、以下のコマンドで述語メソッドを再計測し、演算子版との差が実用上無視できる水準まで縮まっていれば本ドキュメントの表を更新して解禁します（不要になった RuboCop 除外も併せて見直します）。

```bash
mise exec -- ruby --zjit -e '
puts RUBY_DESCRIPTION
puts "ZJIT enabled: #{RubyVM::ZJIT.enabled?}"

MASK = 0x555
INNER = 1_000_000

module B
  module_function
  def eq_zero(n);     i = 0; c = 0; while i < n; c += 1 if (i & 7) == 0; i += 1; end; c; end
  def zero_p(n);      i = 0; c = 0; while i < n; c += 1 if (i & 7).zero?; i += 1; end; c; end
  def gt_zero(n);     i = 0; c = 0; while i < n; c += 1 if (i & 7) > 0; i += 1; end; c; end
  def positive_p(n);  i = 0; c = 0; while i < n; c += 1 if (i & 7).positive?; i += 1; end; c; end
  def lt_zero(n);     i = 0; c = 0; while i < n; c += 1 if ((i & 7) - 3) < 0; i += 1; end; c; end
  def negative_p(n);  i = 0; c = 0; while i < n; c += 1 if ((i & 7) - 3).negative?; i += 1; end; c; end
  def and_neq(n);     i = 0; c = 0; while i < n; c += 1 if (i & MASK) != 0; i += 1; end; c; end
  def anybits_p(n);   i = 0; c = 0; while i < n; c += 1 if i.anybits?(MASK); i += 1; end; c; end
  def and_eq(n);      i = 0; c = 0; while i < n; c += 1 if (i & MASK) == 0; i += 1; end; c; end
  def nobits_p(n);    i = 0; c = 0; while i < n; c += 1 if i.nobits?(MASK); i += 1; end; c; end
  def and_all(n);     i = 0; c = 0; while i < n; c += 1 if (i & 5) == 5; i += 1; end; c; end
  def allbits_p(n);   i = 0; c = 0; while i < n; c += 1 if i.allbits?(5); i += 1; end; c; end
  def range_cmp(n);   i = 0; c = 0; while i < n; x = i & 7; c += 1 if x >= 2 && x <= 5; i += 1; end; c; end
  def between_p(n);   i = 0; c = 0; while i < n; x = i & 7; c += 1 if x.between?(2, 5); i += 1; end; c; end
end

CASES = [
  ["x == 0",           :eq_zero],
  ["x.zero?",          :zero_p],
  ["x > 0",            :gt_zero],
  ["x.positive?",      :positive_p],
  ["x < 0",            :lt_zero],
  ["x.negative?",      :negative_p],
  ["(x & m) != 0",     :and_neq],
  ["x.anybits?(m)",    :anybits_p],
  ["(x & m) == 0",     :and_eq],
  ["x.nobits?(m)",     :nobits_p],
  ["(x & m) == m",     :and_all],
  ["x.allbits?(m)",    :allbits_p],
  ["x >= 2 && x <= 5", :range_cmp],
  ["x.between?(2, 5)", :between_p]
]

CASES.each do |label, meth|
  100.times { B.public_send(meth, 16) }
  best = Float::INFINITY
  5.times do
    t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond)
    B.public_send(meth, INNER)
    t1 = Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond)
    ns = (t1 - t0).to_f / INNER
    best = ns if ns < best
  end
  printf "%-20s : %6.2f ns/op\n", label, best
end
'
```
