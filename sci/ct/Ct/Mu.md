# Mu.lean — μ-遞迴函數（Kleene 語法樹）

> 對應程式：[`Ct/Mu.lean`](Ct/Mu.lean)
> （複製自 `/Users/Shared/ccc/project/lean/turing/` 專案的
> `Turing/Recursive.lean` 與 `Turing/Mu.lean`，命名空間改為 `Ct.Mu`）

## 1. 理論背景：Gödel–Kleene 的可計算性

1930 年代，Gödel 為了證明不完備定理定義了**原始遞迴函數**
（primitive recursive functions）——用合成與原始遞迴從零、後繼、
投影封閉出的函數類。但 Ackermann 函數是可計算的卻不是原始遞迴的，
於是 Kleene（1936）加入 **μ 最小化算子**，得到 μ-遞迴函數類——
這與圖靈機（1936）、λ 演算（1932）恰好等價
（Church–Turing 論題的具體形式，見 [`MuEqTuring.md`](MuEqTuring.md)）。

## 2. 語法：六個原語

$f ::= Z \mid S \mid P_i^k \mid f \circ (g_1, \dots, g_k) \mid \mathrm{Prec}(f, g) \mid \mu f$

| 原語 | 語意 | 帶來的能力 |
|---|---|---|
| `zero` | 恆為 0 | 常數起點 |
| `succ` | $n + 1$ | 數字的構造 |
| `proj i` | 取第 $i$ 個參數 | 參數的選取與重排 |
| `comp f gs` | $f(g_1(\bar x), \dots, g_k(\bar x))$ | 函數的組合 |
| `prec f g` | 原始遞迴（對最後參數） | 有界的結構化重複 |
| `mu f` | 最小的 $y$ 使 $f(\bar x, y) = 0$ | **無界搜尋** |

前五個原語封閉出**原始遞迴函數**——必然停機的全函數。
加入 `mu` 後才是 μ-遞迴**偏**函數——可能無定義
（搜尋永不成功 = 不停機）。

## 3. 語意：燃料限制的解釋器

`eval fuel code xs : Option Nat`——`fuel` 限制遞迴與搜尋的展開：

```text
none 的兩種可能：
  ① 計算真的不停機（如 μ succ）
  ② 燃料不足（如 isqrt 10000 需要搜尋 100 次以上）
兩者無法區分——這是 fuel 模擬的本質限制。
```

各原語的解釋：

- `zero`/`succ`/`proj`：直接計算
- `comp`：`gs.mapM` 先算所有子式（任一失敗即失敗），再套 f
- `prec`：**遞迴變數是最後一個參數**——
  $R(\bar x, 0) = \mathrm{base}(\bar x)$ 、
  $R(\bar x, k+1) = \mathrm{step}(\bar x, k, R(\bar x, k))$ 。
  實作用 `eval fuel (.prec f g) (n :: ys)` 的**自引用**：
  算 $R(\bar x, n)$ 前先算 $R(\bar x, n-1)$ ——fuel 在遞迴中遞減
- `mu`：從 $y = 0$ 起逐個試 $f(\bar x, y)$ ：
  等於 0 → 回傳 $y$ ；不等於 0 → 繼續；**undefined → 整體 undefined**

## 4. 標準函式庫：在 DSL 裡重建算術

```mermaid
flowchart TD
    Z["zero"] --> S1["succ"] --> A["add<br/>= prec succ"]
    A --> M["mul<br/>= prec (add)"]
    S1 --> PR["pred<br/>= prec zero (proj)"]
    PR --> SUB["monus<br/>= prec (pred ∘ proj)"]
    SUB --> EQ["eq / le<br/>= eqz (sub)"]
    Z --> M2["mod2<br/>= prec ite"]
    M2 --> D2["div2"]
    D2 --> DP["divPow2"]
    DP --> ISQRT["isqrt<br/>= μ (monus (mul (succ)…) )"]
```

| 函數 | 定義（在 DSL 中） | 數學 |
|---|---|---|
| `addCode` | $\mathrm{prec}(\pi_0,\ \mathrm{succ} \circ \pi_1)$ | $a + 0 = a$ 、 $a + (y{+}1) = (a+y) + 1$ |
| `mulCode` | $\mathrm{prec}(Z,\ \mathrm{add}(\pi_1, \pi_2))$ | $a \times 0 = 0$ 、 $a \times (y{+}1) = a \times y + a$ |
| `predCode` | $\mathrm{prec}(Z,\ \pi_0)$ | $\mathrm{pred}(0) = 0$ 、 $\mathrm{pred}(y{+}1) = y$ |
| `monusCode` | $\mathrm{prec}(\pi_0,\ \mathrm{pred} \circ \pi_1)$ | $x \mathbin{\text{∸}} 0 = x$ 、 $x \mathbin{\text{∸}} (y{+}1) = (x \mathbin{\text{∸}} y) - 1$ |

**這些定義就是遞迴程式的數學原型**：`addCode` 的 prec 結構
與「for 迴圈累加」、`mulCode` 與「for 迴圈累乘」是同一件事。

## 5. μ 搜尋的實例：整數平方根

$\lfloor\sqrt{x}\rfloor = \mu n.\ \bigl((x+1) \mathbin{\text{∸}} (n+1)^2\bigr) = 0$

搜尋最小的 $n$ 使 $(n+1)^2 > x$ ——即平方根。
三個層次並列：

```lean
def isqrtCode : Code := .mu (.comp monusCode [...])   -- μ-遞迴版
def isqrtMu (x : Nat) : Option Nat := eval 1000 isqrtCode [x]
def isqrtNative (x : Nat) : Nat :=
  leastFrom (fun n => decide (x < (n + 1) * (n + 1))) 0   -- Lean 原生版
```

`#guard` 驗證 0…200 逐點一致——**μ 搜尋與原生搜尋是同一個函數**。

## 6. 偏函數與不可判定性

```lean
#guard eval 100 (.mu .zero) [] == some 0     -- 常數 0：第一個根是 0
#guard eval 50 (.mu .succ) [] == none        -- succ 永不為 0：搜尋不停
#guard isqrtMu 10000 == none                 -- 燃料不足 ≠ 沒有根
```

三個 `none` 語意完全不同——這是 fuel 模擬的本質限制：
**無法區分「不停機」與「燃料不足」**。要區分它們，需要
停機問題的解決器——而停機問題不可判定（Turing, 1936）。
這正是「μ-遞迴函數 = 圖靈機」等價性的黑暗面：
兩個模型都**無法**回答「這個計算會不會停」。

## 7. 與其他模組的關聯

```mermaid
flowchart TD
    MU["Mu.lean<br/>Code + eval"] <-->|"等價（雙向模擬）"| TM["Turing.lean<br/>TM / MTM / UTM"]
    MU -->|"同為函數式編碼"| L["Lambda.lean<br/>Church encoding"]
    TM -->|"0 型語言的辨識器"| G["Grammar.lean<br/>0 型文法"]
    L -->|"證明即程式"| CH["CurryHoward.lean"]
```

- **與 `Turing.lean`**：等價性（見 [`MuEqTuring.md`](MuEqTuring.md)）——
  本檔的 `Code` 是「函數觀點」，`TM` 是「機器觀點」
- **與 `Lambda.lean`**：Church numerals 與本檔的 `addCode`/`mulCode`
  是同一批函數的兩種編碼（λ 項 vs 語法樹）
- **與 `CurryHoward.lean`**：證明即程式的另一面——
  計算即建構

## 8. 定理對照表

| 數學事實 | 程式對應 |
|---|---|
| 原始遞迴函數必停機 | `prec` 分支的 fuel 遞減求值 |
| μ 引入偏性 | `eval (.mu f)` 可能回 `none` |
| 加法/乘法的遞迴定義 | `addCode`/`mulCode` 的 prec 結構 |
| Kleene 範式 | `isqrtCode`：一個 μ 蓋住整個計算 |
| 停機問題不可判定 | `mu .succ` 的 `none` 無法與燃料不足區分 |

## 9. 練習

1. 在 DSL 中定義 `le`（ $\le$ ）： $a \le b \iff a \mathbin{\text{∸}} b = 0$ 的
   ite/eqz 組合
2. 用 `mu` 定義 `div`： $\mu q.\ (q{+}1) \times b > a$
3. 證明 Ackermann 函數不是原始遞迴的（提示：對角線論證——
   原始遞迴函數可枚舉，對角線函數超越它們）
