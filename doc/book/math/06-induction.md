# 第六章：數學歸納法——從皮亞諾公理開始

> **執行本章完整程式**：`lake env lean doc/book/math/code/06-induction.lean`
> **notebook**：[notebook/06-induction.ipynb](notebook/06-induction.ipynb)

自然數 $\mathbb{N}$ 就是歸納型別：

$$0 \in \mathbb{N}, \qquad n \in \mathbb{N} \Rightarrow \mathrm{succ}(n) \in \mathbb{N}$$

歸納原理 Lean 自動生成（`Nat.rec`）：要證 $\forall n,\ P(n)$ ，
證 $P(0)$ 與 $P(n) \Rightarrow P(n+1)$ 即可。本章用核心的 `Nat`
練習歸納；第七章再把 $\mathbb{N}$ 自己造一遍。

## 1. 遞迴方向決定了哪些等式「免費」

Lean 4.36 的 `Nat.add` 對**第二個參數**遞迴：

```lean
theorem addZeroRight (n : Nat) : n + 0 = n := rfl          -- 定義上成立
theorem addSuccRight (n m : Nat) : n + Nat.succ m = Nat.succ (n + m) := rfl
```

而 $0 + n = n$ 就不免費——需要歸納。

## 2. 第一個歸納證明： $0 + n = n$

```lean
theorem addZeroLeft (n : Nat) : 0 + n = n := by
  induction n with
  | zero => rfl                        -- P(0)：0 + 0 = 0 定義上成立
  | succ k ih => rw [addSuccRight, ih] -- P(k+1)：用歸納假設 ih
```

歸納的兩步：

| 步驟 | 目標 | 手法 |
|---|---|---|
| 基底 | $P(0)$ | `rfl`（定義） |
| 歸納步 | $P(k+1)$ ，已知 $P(k)$ （ih） | `rw` 改寫 + `ih` |

## 3. 加法交換律：先立引理、再歸納

$$a + b = b + a$$

需要兩個輔助引理——證明結構是典型的「先立引理、再歸納」：

```lean
theorem addSuccLeft (n m : Nat) : Nat.succ n + m = Nat.succ (n + m) := by
  induction m with
  | zero => rfl
  | succ k ih => rw [addSuccRight (Nat.succ n) k, addSuccRight n k, ih]

theorem addComm (n m : Nat) : n + m = m + n := by
  induction m with
  | zero => rw [addZeroLeft, addZeroRight]
  | succ k ih => rw [addSuccRight, addSuccLeft, ih]
```

## 4. 歸納 = 結構化遞迴

用遞迴定義「乘二」，並證明它等於 $2n$ ：

```lean
def double (n : Nat) : Nat :=
  match n with
  | 0 => 0
  | k + 1 => double k + 2

theorem doubleSpec (n : Nat) : double n = 2 * n := by
  induction n with
  | zero => rfl
  | succ k ih =>
    rw [double, ih]
    omega
```

**遞迴程式寫對了，歸納證明就寫對了一半**——歸納步的 `ih`
對應遞迴呼叫的結果，基底對應終止條件：

```mermaid
flowchart TD
    A["doubleSpec 0<br/>rfl（終止條件）"] --> C["✔"]
    B["doubleSpec (k+1)<br/>rw [double, ih]<br/>（遞迴呼叫 + ih）"] --> C
    B -.->|ih 來自遞迴假設| B2["doubleSpec k"]
```

## 5. 指數成長的下界： $2^n \ge n + 1$

歸納時把非線性原子 $2^n$ 當成一個整體，剩下就是線性算術——
`omega` 搭配歸納假設剛好夠用：

```lean
theorem powTwoGe (n : Nat) : 2 ^ n >= n + 1 := by
  induction n with
  | zero => omega                     -- 2^0 = 1 ≥ 1
  | succ k ih =>                      -- ih : 2^k ≥ k + 1
    rw [Nat.pow_succ]                 -- 2^(k+1) = 2^k * 2
    omega                             -- 以 2^k 為整體：線性算術收尾
```

> 像 $\sum_{i=0}^{n} i = \frac{n(n+1)}{2}$ 這類需要展開乘法結合律的，
> `omega` 就不夠了——需要 Mathlib 的 `ring` 戰術（第十章）。

## 6. 決策程序 vs 歸納證明

| 工具 | 能證 | 不能證 |
|---|---|---|
| `rfl` | 定義上相等的等式 | 涉及變數的代數律 |
| `omega` | 線性整數算術 | 非線性（ $n^2$ 、 $2^n$ 的展開） |
| `simp` | 規則庫內的化簡 | 規則庫外的 |
| 歸納 + 引理 | 一切（只要耐心） | —— |

實務節奏：先 `omega`/`simp` 試一發；不行就歸納，
把目標縮到決策程序能吃掉的線性尾巴。

## 練習

1. 證明 `addZeroLeft` 的反面：`n + 0 = n`（一行 `rfl`，比較方向差異）
2. 證明乘法分配律：`n * (m + k) = n * m + n * k`（對 m 歸納 + 引理）
3. 用 `double` 定義 `quadruple n = double (double n)` 並證明
   `quadruple n = 4 * n`

**下一章**：[07-peano.md](07-peano.md)——不用內建 `Nat`，自己重建自然數。
