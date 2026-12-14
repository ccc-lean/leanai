# 第十章：走向 Mathlib——從自製到社群（終章）

> **執行本章完整程式**：`lake env lean doc/book/math/code/10-mathlib.lean`
> **notebook**：[notebook/10-mathlib.ipynb](notebook/10-mathlib.ipynb)

本書自製的 `MyNat`、`MyGroup` 在 Mathlib 裡都有工業級版本。
這章說明「畢業之後去哪」：Lean 核心有什麼、Mathlib 有什麼、
同一個定理在抽象層次上演進的樣子。

## 1. Lean 核心已有的數學

不裝 Mathlib 就有：`Nat`/`Int`/`Float`、`Decidable` 型別類別、
`omega` 決策程序、基本引理庫：

```lean
#check @Nat.add_comm
#check @Nat.strongRecOn   -- 強歸納
#check @Nat.le_total      -- 核心版的 leTotal（第八章自製版對照）
#check @absurd            -- 第一章的爆炸原理包裝
```

實數、極限、微積分——都在 Mathlib（核心只有離散數學的基本盤）。

## 2. 同一個定理的三個版本

以「加法交換律」為例，看抽象層次的演進：

**自製版**（第七章）：

```lean
theorem MyNat.addComm (a b : MyNat) : add a b = add b a
```

**核心版**：

```lean
theorem Nat.add_comm (n m : Nat) : n + m = m + n
```

**Mathlib 版**：對任意 `AddCommMonoid`（可交換幺半群）都成立：

```lean
theorem add_comm {M : Type*} [AddCommMonoid M] (a b : M) : a + b = b + a
```

抽象層次越高，適用範圍越廣——這正是第八、九章 typeclass 的威力：
**群論的證明結構一旦寫好，整數群、模 n 加法群、矩陣群全部適用**。

## 3. `ring`：我們在第六章缺的戰術

第六章的 $2\sum_{i=0}^{n} i = n(n+1)$ 需要展開乘法結合律——
`omega` 只做線性，`ring` 做所有環等式。`ring` 住在 Mathlib。
在 Mathlib 裡，那個證明會是：

```lean
theorem sumFormula (n : ℕ) : 2 * (∑ i in range (n + 1), i) = n * (n + 1) := by
  induction n with
  | zero => simp
  | succ k ih => simp [Nat.succ_eq_add_one, ih]; ring
```

`ring` 一行抵掉手工的對齊工作——因為它把交換律/結合律/分配律
全部自動化（決策程序，和 `omega` 同一個思想，不同代數結構）。

## 4. 不裝 Mathlib 也能玩：核心的練習場

```lean
-- 用核心引理庫寫一個小定理（對照第七章的自製版）
example (a b : Nat) : a + b = b + a := Nat.add_comm a b

-- 有界量詞 + 定義計算
example : ∃ n : Nat, n * n = 36 := ⟨6, by rfl⟩

-- 古典邏輯
example (P : Prop) : ¬¬P → P := fun h => Classical.byContradiction h
```

## 5. 本書到 Mathlib 的路線圖

```mermaid
flowchart TD
    A["本書：函數 → 邏輯 → 證明"] --> B["《Theorem Proving in Lean 4》<br/>官方證明教程"]
    A --> C["《Functional Programming in Lean》<br/>官方函式教程"]
    A --> D["Natural Number Game<br/>第七、八章的 gamify 版"]
    B --> E["Mathlib<br/>ring / linarith / norm_num<br/>實數 / 分析 / 代數 / 拓撲"]
    C --> E
    A --> F["leanai 各模組<br/>把證明思維用在演算法上"]
```

## 6. 全書總複習

| 章 | 從函數學到 | 對應數學 |
|---|---|---|
| 1 | 命題即型別 | 直覺主義邏輯 |
| 2 | 連接詞 = 歸納型別 | intro/elim 規則 |
| 3 | 量詞 = 相依型別 | ∀/∃、選擇 |
| 4 | 相等 = 歸納型別 | 替換原理、transport |
| 5 | 戰術 = 證明狀態機 | 證明搜尋 |
| 6 | 歸納 = 結構化遞迴 | 皮亞諾算術 |
| 7 | 公理 = 建構子 | 皮亞諾系統 |
| 8 | $\le$ = 歸納型別、排中律 | 序論、古典 vs 建構式 |
| 9 | 公理 = structure 欄位 | 群論 |
| 10 | 抽象層次 = typeclass | Mathlib |

## 7. 最後的練習

1. 把第七章的 `MyNat` 加上 `MyLe`（第八章），
   證明 `addLeMono : a ≤ b → c + a ≤ c + b`（模仿第九章群論的風格）
2. 定義 `Even` 與 `Odd`（互斥的歸納型別），證明每個 `MyNat` 恰為其一
3. 安裝 Mathlib，把本書所有 `omega` 換成 `simp` + `ring` 的組合，
   感受自動化層次的差異

## 全書完

回到起點：科里–霍華對應說「證明就是程式」。
這本書你寫的每一個證明——`rfl`、歸納、calc 鏈、群論引理——
**都是可以執行、可以被型別檢查器驗證的程式**。
這就是 Lean 教我們的事：數學，是寫出來跑的。
