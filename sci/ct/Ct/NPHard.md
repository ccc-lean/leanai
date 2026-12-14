# NPHard.lean — NP 與 NP-完全問題

> 對應程式：[`Ct/NPHard.lean`](Ct/NPHard.lean)
> （對照參考目錄 `115a/alg/15c-化約法/` 的 python-mip 範例）

## 1. 理論背景：P、NP 與多項式時間

1971 年 Cook 與 1972 年 Karp 建立了現代計算複雜性理論的核心框架。
以輸入長度 $n$ 衡量演算法的步數：

- **P**：存在多項式時間**演算法**解決的判定問題
- **NP**：存在多項式時間**驗證器**的判定問題——
  「是」的答案附帶一個**見證**（witness/certificate），
  給了見證就能快速驗證
- **NP-困難**：所有 NP 問題都能多項式歸約到它
- **NP-完全**：屬於 NP 且 NP-困難

$P \overset{?}{=} NP$ 是千禧年七大難題之一。
直覺：「找到答案」看起來比「檢查答案」難得多——但沒人能證明。

## 2. 程式展現的概念：NP = 見證 + 驗證器

`NPProblem I W` 把 NP 的定義寫成資料：

```lean
structure NPProblem (I W : Type) where
  verify : I → W → Bool      -- 多項式時間驗證器
  witnesses : I → List W     -- 見證空間的完整枚舉
```

- `verify x w = true` 表示 $w$ 是實例 $x$ 的有效解
- `witnesses` 枚舉整個見證空間（大小隨實例**指數**成長）——
  這就是 NP 的本質：驗證容易、搜尋困難
- `NPProblem.solve` = 暴力搜尋（`find?`）——小型實例可用，
  大型實例就是指數爆炸

| 問題 | 見證 $W$ | 驗證器 |
|---|---|---|
| SAT | 布林賦值 | 每條子句有真文字？ |
| TSP（判定版） | 城市排列 | 是排列且長度 ≤ bound？ |
| 頂點覆蓋 | 頂點子集 | 大小 ≤ k 且涵蓋所有邊？ |
| 子集合和 | 0/1 選取 | 選取的和 = target？ |

## 3. 多項式歸約：NP-困難性的形式化

歸約 $P \le_p Q$ ：把 $P$ 的實例映射成 $Q$ 的實例，
使「 $x$ 是 yes 實例」等價於「 $\mathrm{map}(x)$ 是 yes 實例」。

```mermaid
flowchart LR
    A["P 的實例 x<br/>（yes？）"] -->|"PolyRed.map<br/>（多項式時間轉換）"| B["Q 的實體 map x"]
    B -->|"用 Q 的演算法解"| C["答案"]
    C -.->|"等價"| D["x 的答案"]
```

程式中兩個層級：

- `PolyRed P Q`：只給映射 `map`，配 `check` 在有限實例集上
  **執行期抽查**保持性
- `ProvenRed P Q`：附 `preserves` 證明（`∀ x, P.isYes x ↔ Q.isYes (map x)`）——
  已證明保持性的歸約

`PolyRed.comp`（歸約合成）表達**傳遞性**：
$P \le_p Q$ 且 $Q \le_p R$ 則 $P \le_p R$ ——
這是歸約目錄能鏈成整個 NP-完全類的理由。

## 4. Cook–Levin 定理與歸約目錄

Cook–Levin（1971）：**SAT 是 NP-完全的**——
任何圖靈機的 $t$ 步計算軌跡都能編碼成一個 CNF 公式
（命題變數 = 「第 $t$ 步時第 $i$ 格是符號 $b$ 」），
公式可滿足 ⟺ 機器接受。SAT 因此是 NP-完全的**源頭**。

之後 Karp（1972）用 21 條歸約把 SAT 的難度傳播到整片問題。
本檔實作的目錄：

```mermaid
flowchart TD
    SAT["SAT<br/>（Cook–Levin 源頭）"] -->|Karp 1972| ILP["0/1 整數規劃"]
    SAT -->|3-SAT 化約| VC["頂點覆蓋"]
    SAT -->|GJS 1976| C3["圖 3-著色"]
    SAT -->|3-SAT 化約| HC["漢密爾頓迴路"]
    HC -->|Karp 1972| TSP["TSP 判定版"]
    X3C["精確覆蓋"] -->|Karp 1972| SS["子集合和"]
    SS -->|本框架 ProvenRed| ILP2["0/1 整數規劃"]
```

每條歸約的構造思想（以 TSP 為例）：
漢密爾頓迴路 ≤p TSP——原圖的邊距離 1、非邊距離 2、門檻 $n$ ：
有長度 $n$ 的迴路 ⟺ 原圖有漢密爾頓迴路。

## 5. 已證明的歸約：子集合和 ≤p 0/1 整數規劃

本框架提供一個**完整證明**的 `ProvenRed`——展示形式化的可行性：

```lean
def subsetSumRed : ProvenRed SubsetSum ILP0 :=
  { map := subsetSumToILP
    preserves := by
      intro s
      simp only [NPProblem.isYes]
      rw [List.any_eq_true, List.any_eq_true]
      ... }
```

證明的核心：等式約束 $\sum a_i x_i = t$ 改寫成兩條不等式
（ $\le t$ 與 $\le -t$ 的對稱形式），配合引理：

- `conSum_neg`：係數變號 → 線性式變號（對串列歸納）
- `intEq_dec`： $(S = t) = (S \le t \land -S \le -t)$ 的布林層級轉換
- `subsetSum_verify_eq`：兩個驗證器逐點一致

SAT ≤p ILP 則以執行期抽查（`PolyRed.check`）呈現——
每個字句 $(l_1 \lor \dots \lor l_k)$ 對應線性約束
「真文字個數 ≥ 1」，即 $\sum (\text{負取} + 1、\text{正取} - 1)\, x_v \le \#\text{負} - 1$ 。

## 6. 暴力搜尋與指數爆炸

`NPProblem.solve` 就是暴力搜尋：

```lean
def NPProblem.solve (p : NPProblem I W) (x : I) : Option W :=
  (p.witnesses x).find? (p.verify x)
```

見證空間 $2^n$ 或 $n!$ ——NP 完全問題「難」的本質：
**沒有已知的多項式捷徑**（若 $P \ne NP$ ）。
示範中的實例都刻意保持小（n ≤ 6、8 物品、5 城市）。

## 7. 與其他模組的關聯

```mermaid
flowchart TD
    T["Turing.lean<br/>可計算性"] -->|"可計算 ≠ 可快速計算"| N["NPHard.lean<br/>複雜性"]
    N -->|"SAT 編碼為線性約束"| O["../Opt/MILP.lean<br/>分支定界求解器"]
    N -->|"NP-完全的判定版"| M["../Opt/MILP.lean 的 milpdemo<br/>queens / tsp / knapsack"]
```

- **與 `Turing.lean`**：可計算性問「能不能算」，
  複雜性問「要多少資源算」——多項式 vs 指數的鴻溝
- **與 `sci/opt/MILP.lean`**：MILP 分支定界正是 NP-完全問題的
  實用求解技術（指數最壞情況、實務上剪枝有效）——
  `MilpDemo` 的 queens/tsp 就是 NP-完全問題的實例

## 8. 定理對照表

| 數學事實 | 程式對應 |
|---|---|
| NP 的定義 | `NPProblem`（verify + witnesses） |
| yes 實例 | `isYes`（枚舉上 any） |
| 歸約的傳遞性 | `PolyRed.comp` |
| Cook–Levin | `NPHardEntry` 目錄的 SAT 源頭 |
| Karp 歸約 | `satToILPRed` + 執行期 `check` |
| 完整歸約證明 | `subsetSumRed : ProvenRed`（含 `preserves`） |

## 9. 練習

1. 寫 `cliqueToVC`：團 $\le_p$ 頂點覆蓋（提示：補圖 + $n - k$ ）
2. 用 `PolyRed.check` 驗證 3-SAT ≤p 3-著色的映射
   （變數 → 變數邊、字句 → 子句三角）
3. 證明 `vcToILP`：頂點覆蓋 ≤p 0/1 整數規劃
  （邊約束 $x_u + x_v \ge 1$ + 基數約束 $\sum x_v \le k$ ）
4. 為 `PolyRed.check` 加上反例回報（找到第一個不保持的實例）
