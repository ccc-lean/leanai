# Turing.lean — 圖靈機：單帶、多帶與通用機

> 對應程式：[`Ct/Turing.lean`](Ct/Turing.lean)
> （仿照 `turingMachine/TuringMachine.py`）

## 1. 理論背景

Alan Turing（1936）為了回答 Entscheidungsproblem（判定問題），
設計了這個極簡的機器：一條無限長的帶子、一個讀寫頭、
有限個狀態。Turing 證明了兩件事：

1. 這台機器能計算一切「可有效計算」的函數（與 λ 演算、μ-遞迴等價）
2. **停機問題**不可判定：沒有演算法能判定任意機器在任意輸入上會不會停機

第二件事是圖靈機理論最深的結果——它不是模型的缺陷，
而是「機械程序」這個概念的**內在不完備性**。

## 2. 單帶圖靈機的定義

程式中的 `TM`：

```lean
structure TM where
  start : Nat                          -- 起始狀態
  halt : Nat                           -- 停機狀態
  delta : Nat → Char → Nat × Char × Move   -- 轉移函數
```

與教科書定義 $M = (Q, \Gamma, \delta, q_0, q_{\mathrm{halt}})$ 的對應：

- 狀態用 `Nat` 編號（`delta` 是**全函數**，不是查找表——
  每個 (狀態, 符號) 都有動作，這與 `Fsm.lean` 的隱式 trap 不同）
- 帶子是 `String`/`Array Char`，空白為 `'_'`
- `Move = L | R | S`：左移、右移、不動
- `TM.run` 以 fuel 限制步數：超過回 `none`（「未判定」）

與 Python 版的差異：Python 版不停機時會永遠跑下去；
Lean 版用 fuel 使 `run` 成為**全函數**——可以用 `#eval` 檢驗。

## 3. 範例： $a^n b^n c^n$ 的圖靈機

`tmAnbncn` 辨識 $\{\, a^n b^n c^n : n \ge 1 \,\}$ ——
**Chomsky 階層 1 型**語言（[`Grammar.md`](Grammar.md) 的
`anbncn` 文法「生成」的正是這個語言）。

演算法（十字標記法）：

```text
反覆執行：
  1. 從左找到第一個未標記的 a，標記為 X
  2. 右移找到第一個未標記的 b，標記為 Y
  3. 右移找到第一個未標記的 c，標記為 Z
  4. 左移回最左
直到 a/b/c 用盡且全部標記 → 接受
任何一步找不到對應字元 → 拒絕
```

這個「標記—掃描—回頭」的模式展示了圖靈機的兩個關鍵能力：
**在帶上留下任意記號**（無限記憶）與**來回掃描**
（隨機存取式的 revisiting）——兩者都是有限狀態機做不到的。

## 4. 多帶圖靈機（MTM）

```lean
structure MTM where
  nTapes : Nat
  step : String → Array Char → Option (String × Array Char × Array Move)
```

單帶機器的推廣： $k$ 條獨立磁帶、 $k$ 個讀寫頭、
轉移函數一次讀 $k$ 個符號、寫 $k$ 個符號、動 $k$ 個頭。

**多帶不增加計算能力**（單帶可模擬多帶，只是變慢），
但多帶讓**通用機**的構造簡化——`UTM` 用四條帶
（程式、模擬磁帶、狀態暫存器、回捲錨）就是這個原因。

MTM 的轉移函數以 `step : 狀態 → 各帶讀入 → Option (…)` 的
**函數形式**表述（非動作表）——展示兩種等價的規格方式。

## 5. 通用圖靈機（UTM）

Turing 同一篇論文的第二個貢獻：**存在一台固定的機器 U**，
輸入是 $\langle M, w\rangle$ （機器 M 的編碼 + 輸入 w），
行為是模擬 M 在 w 上的計算：

$U(\langle M, w \rangle) = M(w)$

這是「程式 = 資料」概念的機器版——現代電腦的直接先祖。
`UTM.tm` 是一台**固定不變的四帶機器**：

| 帶 | 內容 |
|---|---|
| T1 | 程式：規則區（每條 5 字元 `q x q' w D`） |
| T2 | 模擬磁帶（T2 頭 = 模擬讀寫頭） |
| T3 | 狀態暫存器（單格） |
| T4 | 回捲錨（初始化把 T2 頭歸位用） |

單步模擬的循環：掃規則比對 (狀態, 符號) → 套用寫出 → 移動模擬頭 →
回到規則區開頭。`UTM.encode` 把任意 `TM` 編碼成 `!rules#q0:simtape`
格式；`UTM.run` 執行；`#guard` 驗證 `UTM.runCode tmAnbncn w`
與 `tmAnbncn.run w` 逐一相同。

UTM 的意義超過模擬本身——它是 **停機問題**不可判定的構造基礎：
若存在判定「 $U(\langle M, w\rangle)$ 會不會停」的機器 H，
就能構造 $D(M) =$ 「若 H 說 M 停就無限跑，否則停」，
而 $D(D)$ 導出矛盾（對角線論證，模仿 Cantor 與 Gödel）。

## 6. 與 Chomsky 階層的關聯

```text
Fsm.lean（3 型） → Grammar.lean（2 型 / 1 型） → Turing.lean（0 型）
```

圖靈機辨識的語言 = **遞迴可列舉語言**（0 型文法生成的語言）。
其中停機的機器對應**遞迴語言**（可判定）；
不停機可能的對應**半可判定**——只保證「是」的時候會停。

## 7. 與其他模組的關聯

```mermaid
flowchart TD
    T["Turing.lean<br/>TM / MTM / UTM"] <-->|"等價（MuEqTuring.md）"| MU["Mu.lean<br/>μ-遞迴函數"]
    T -->|"0 型語言的辨識器"| G["Grammar.lean<br/>anbncn 文法"]
    MU -->|"同為函數式編碼"| L["Lambda.lean<br/>Church encoding"]
    T -->|"UTM = 程式即資料"| HW["停機問題<br/>不可判定"]
```

- **與 `Mu.lean`**：等價性（見 [`MuEqTuring.md`](MuEqTuring.md)）——
  本檔的 `delta` 是「機器觀點」，`Code` 是「函數觀點」
- **與 `Grammar.lean`**：`tmAnbncn` 辨識 `anbncn` 文法生成的語言——
  同一語言的兩種定義
- **與 `CurryHoward.lean`**：λ 演算、圖靈機、μ-遞迴——
  Church–Turing 論題的三個支柱

## 8. 定理對照表

| 數學事實 | 程式對應 |
|---|---|
| 圖靈機的定義 | `TM` structure + `TM.run`（fuel 全函數） |
| $a^n b^n c^n$ 可由 TM 辨識 | `tmAnbncn` 的十字標記法 |
| 多帶 ≡ 單帶 | `MTM`（模擬性未形式化，設計已備） |
| 通用圖靈機存在 | `UTM.tm` + `UTM.encode` + `#guard` 對照 |
| 停機問題不可判定 | 未實作（UTM 是構造基礎） |
| 開頭左移夾住 | `TM.run` 的 `if i > 0` 語意 |

## 9. 練習

1. 寫一台圖靈機辨識 $a^n b^n$ （比 `tmAnbncn` 簡單，兩符號版本）
2. 寫一台機器計算一進制加法：輸入 `11+111` → 輸出 `11111`
3. 實作 UTM 的**步數統計**：模擬 N 步時回報「M 執行了幾步」
4. 用 UTM 構造停機問題的對角線機器 D（僅構造，不需證明矛盾）
