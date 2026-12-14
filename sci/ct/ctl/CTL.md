# CTL.lean — 分支時間邏輯的有限模型檢查（正確性已證明）

> 對應程式：[`CTL/Check.lean`](CTL/Check.lean)（模型檢查器 + 語意）、
> [`CTL/Correct.lean`](CTL/Correct.lean)（正確性證明）、
> [`CTL/Tests.lean`](CTL/Tests.lean)（小模型檢驗）

## 1. 理論背景：CTL 與模型檢查

**模型檢查**（model checking）是形式化驗證的核心技術：
給定一個系統的有限模型與一個性質的邏輯公式，
**自動**判定模型是否滿足該性質。

Clarke、Emerson、Sistla（1981/1986）的 **CTL**（Computation Tree Logic）
是模型檢查最常用的邏輯之一。與 LTL（線性時間）不同，
CTL 在**分支時間**上量化——每個狀態有多條可能的執行路徑，
量詞可以分別作用於「路徑的存在性」與「路徑上的全域/存在性」。

CTL 的基本運算子（原語集）：

| 運算子 | 語意 |
|---|---|
| $\mathrm{EX}\ f$ | 存在後繼 $t$ 使 $f$ 在 $t$ 成立 |
| $\mathrm{EG}\ f$ | 存在無限路徑，每一步都滿足 $f$ |
| $\mathrm{E}[f\ \mathrm{U}\ g]$ | 存在路徑，某步滿足 $g$ ，之前每步滿足 $f$ |

其餘 CTL 運算子為導出： $\mathrm{EF} = \mathrm{E}[\top \mathrm{U}\ \cdot]$ 、
$\mathrm{AX} = \neg\mathrm{EX}\neg$ 、 $\mathrm{AG} = \neg\mathrm{EF}\neg$ 、
$\mathrm{AF} = \neg\mathrm{EG}\neg$ 、 $\mathrm{AU} = \neg\mathrm{E}[\neg g \mathrm{U} (\neg f \land \neg g)]$ 。

## 2. 程式展現的概念：語意與演算法的分離

`Check.lean` 的結構刻意分成兩層——這是模型檢查器設計的核心：

### 2.1 語意層（`Holds`）：以無限路徑定義

$\mathrm{EG}(f, s) = \exists \pi : \mathbb{N} \to S,\ \pi(0) = s \land \mathrm{IsPath}(\pi) \land \forall n,\ f(\pi(n))$

這是**數學上正確的語意**——存在一條無限路徑。
但它是 $\exists$ 對 $\mathbb{N} \to S$ 的量化，**不可直接計算**。

### 2.2 演算法層（`sat`）：不動點迭代

$\mathrm{EG}: P_0 = P,\quad P_{k+1}(s) = P(s) \land \exists t \in \mathrm{succ}(s),\ P_k(t)$

從 $P$ 開始**逐步收縮**：每輪刪掉「沒有好後繼」的狀態。
在有限模型上最多 $|S|$ 輪就收斂到最大不動點——
而最大不動點恰等於無限路徑語意。

$\mathrm{EU}: U_0 = \emptyset,\quad U_{k+1}(s) = Q(s) \lor (P(s) \land \exists t \in \mathrm{succ}(s),\ U_k(t))$

從 $\emptyset$ 開始**逐步擴張**：每輪加入「能到達 $Q$ 且沿途滿足 $P$ 」的狀態。
最小不動點同樣在 $|S|$ 輪內收斂。

```mermaid
flowchart TD
    A["CTL 公式 f"] --> B["sat K f s<br/>（不動點迭代演算法）"]
    B -.->|"sat_iff：正確性定理"| C["Holds K f s<br/>（無限路徑語意）"]
```

## 3. 正確性證明（Correct.lean）

**`sat_iff`**：`sat K f s = true ↔ Holds K f s`——
演算法的結果與數學語意完全一致。

證明的兩個核心引理：

### 穩定性（`exists_stable`、`persist`）

迭代序列是**單調**的（EG 逐步收縮、EU 逐步擴張）。
每一步若集合沒有變化，之後就永遠不變。
因此最多 $|S|$ 步必有不變點——
**有限性是不動點迭代收斂的保證**。

### EG 的正確性

- 正方向：不動點滿足 $P(s) \land \exists$ 後繼 $\in P$ 。
  據此用 `Classical.choose` **建構無限路徑**——
  每一步從不動點集合中選一個好後繼。
  這裡使用了選擇公理（`Classical.choice`）——
  在無限路上「逐步選取」需要它。
- 反方向：對迭代步數歸納，不動點裡的狀態都有滿足 $f$ 的路徑。

### EU 的正確性

- 正方向：對迭代步數歸納，從後繼的路徑**前接**起點構造路徑
- 反方向：對路徑「達到 g 的長度」歸納，再用不動點回推到起點

## 4. 測試（Tests.lean）

小模型：狀態 0,1,2,3；轉移 0→1、1→{2,0}、2→2、3→3；目標 = 狀態 2。

```lean
-- EF goal：0/1/2 可達 goal，3 不行
#guard sat M (.EU .tt goal) 0 == true
#guard sat M (.EU .tt goal) 3 == false
-- EX goal：只有 1 能一步到
#guard sat M (.EX goal) 0 == false
```

## 5. 實務意義

CTL 模型檢查是**工業級形式化驗證**的基礎：

| 應用 | 工具 |
|---|---|
| 硬體電路驗證 | SMV、Cadence SMV |
| 協定驗證 | SPIN（LTL 版）、NuSMV（CTL 版） |
| 軟體模型檢查 | SLAM、CBMC |

本檔的 `sat` 雖是教學版（O(|S|² × |公式|) 迭代、無 BDD 優化），
但**正確性已形式化證明**——這是「演算法與語意分離 + 正確性證明」的完整示範。

## 6. 與其他模組的關聯

```mermaid
flowchart TD
    MU["Mu.lean<br/>μ-遞迴函數"] -->|"μ 算子的邏輯版<br/>= 不動點搜尋"| CTL["CTL/Check.lean<br/>不動點迭代"]
    T["Turing.lean<br/>Kripke 結構的無限性"] -->|"有限狀態 = 可判定"| CTL
    CTL -->|"時序邏輯"| LTL["../pl/PL/Temporal.lean<br/>LTL（線性時間）"]
```

- **與 `Mu.lean`**：μ 算子與不動點迭代是同一思想的兩面——
  μ 搜尋 = 最小化 = 最小不動點的逐步逼近
- **與 `pl/PL/Temporal.lean`**：CTL（分支時間）vs LTL（線性時間）——
  兩種時序邏輯的對比：CTL 量詞路徑的存在性，LTL 沿單一路徑量化
- **與 `Automata.lean`**：有限 Kripke 結構 = 標記轉移系統——
  與 NFA 的差別在於「接受 = 無限路徑上的性質」而非「有限字串的末端」

## 7. 限制

- 模型必須有限且每個狀態至少一個後繼（`total`）
- 語意採無限路徑，無公平性（fairness）約束
- 無反例（counterexample）產生
- 無 LTL ↔ CTL 轉換

## 練習

1. 導出 `AX`/`AG`/`AF`/`AU` 的 `sat` 版本並擴充 `sat_iff` 證明
2. 實作反例產生：當 $\mathrm{EF}\ f$ 為假時，找出「永遠到不了 $f$ 」的
   子集（由不動點迭代的補集構造）
3. 加上公平性約束（fairness constraint）：在某些狀態必須無限常訪問
