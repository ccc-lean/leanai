# 第五章：戰術模式——證明也是程式設計

> **執行本章完整程式**：`lake env lean doc/book/math/code/05-tactics.lean`
> **notebook**：[notebook/05-tactics.ipynb](notebook/05-tactics.ipynb)

前四章都直接寫證明項（term mode）。Lean 還有**戰術模式**（tactic mode）：
不一次給出證明，而是一步步操作「證明狀態」。戰術之於證明，
就像組合器之於資料——都是程式設計。

## 1. 證明狀態

每個戰術把「目標」變形。以反換質位（contrapositive）為例：

```lean
theorem contrapositive {P Q : Prop} (h : ¬Q → ¬P) : P → Q := by
  intro hP            -- 目標 Q：把前提 P 收進假設
  by_cases hQ : Q     -- 分情況：Q 成立或 ¬Q 成立
  · exact hQ          -- 第一種情況直接交差
  · exact absurd hP (h hQ)  -- 第二種情況：P 與 ¬P 矛盾
```

狀態變化：

```mermaid
flowchart TD
    A["⊢ P → Q"] -->|intro hP| B["hP : P ⊢ Q"]
    B -->|by_cases hQ : Q| C["case 1: hQ : Q ⊢ Q"]
    B -->|by_cases hQ : Q| D["case 2: hQ : ¬Q ⊢ Q"]
    C -->|exact hQ| E["✔"]
    D -->|exact absurd …| F["✔"]
```

`by_cases` 是古典戰術——它背後用排中律（第八章詳談）。

## 2. `rw`：用等式改寫目標

```lean
theorem rwDemo (a b : Nat) (h : a = b + 3) : a + 2 = b + 5 := by
  rw [h]     -- 把 a 換成 b + 3；rw 尾端會自動嘗試 rfl 收尾
```

## 3. `simp`：規則庫自動化簡

```lean
theorem simpDemo (xs : List Nat) : xs ++ [] = xs := by
  simp

theorem simpArith (n : Nat) : 0 + n * 1 = n := by
  simp
```

`simp` 會不斷套用內建化簡規則直到不動點——像「內建一百條重寫規則的
自動重寫器」。沒進展時會抱怨 `simp made no progress`。

## 4. `omega`：線性算術決策程序

```lean
example (a b : Int) (h : a < b) (h2 : b < c) : a + 1 ≤ c := by omega

example (n : Nat) : n % 2 = 0 ∨ n % 2 = 1 := by omega
```

omega 完整解決**線性**整數算術——非線性的（如 $n^2$ ）就不行，
那是 Mathlib `ring`/`nlinarith` 的領域（第十章）。

## 5. `calc`：課本式等式鏈

```lean
theorem calcDemo (a b : Nat) (h1 : a = b + 1) (h2 : b = 2) : a = 3 := by
  calc a = b + 1 := h1
    _ = 2 + 1 := by rw [h2]
    _ = 3 := rfl
```

## 6. `apply` 與 `exact`

- `exact e`：證明項 e 恰好就是目標
- `apply thm`：目標與定理結論匹配，把前提變成新目標

```lean
theorem applyDemo {P Q R : Prop} (hPQ : P → Q) (hQR : Q → R) (hP : P) : R := by
  apply hQR        -- 目標變成 Q
  apply hPQ        -- 目標變成 P
  exact hP         -- 假設就用
```

## 7. 綜合使用：偶數加偶數是偶數

```lean
def Even (n : Nat) : Prop := ∃ k, n = 2 * k

theorem evenTwice (n : Nat) (h : Even n) : Even (n + n) := by
  obtain ⟨k, hk⟩ := h          -- 從存在命題取出見證 k 與證據 hk
  refine ⟨2 * k, ?_⟩           -- 提出要證的：n + n = 2 * (2 * k)
  subst hk                     -- 用 n = 2*k 代換掉 n
  omega                        -- 剩下是線性算術：交給 omega
```

這個證明展示了典型流程：**解構（obtain）→ 提出（refine）→
代換（subst）→ 自動化（omega）**。

## 8. 戰術速查表

| 戰術 | 作用 |
|---|---|
| `intro h` | 收前提進假設 |
| `exact e` | 交出精確的證明項 |
| `apply thm` | 反向匹配，化目標為前提 |
| `rw [h]` | 用等式 h 改寫（尾端自動 rfl） |
| `simp` | 規則庫自動化簡 |
| `omega` | 線性整數算術決策 |
| `induction n` | 歸納 |
| `cases h` | 分情況討論 |
| `obtain ⟨…⟩ := h` | 解構存在/合取 |
| `refine ⟨…, ?_⟩` | 提出結構、留洞 |
| `calc` | 課本式等式鏈 |

## 練習

1. 用 `by_cases` 證明 $P \to (P \to Q) \to Q$
2. 用 `calc` + `rw` 證明： $(a + b) + 0 = b + a$
3. 用 `obtain` + `omega` 證明： $\text{Even}(m) \to \text{Even}(n) \to \text{Even}(m + 2\,n)$

**下一章**：[06-induction.md](06-induction.md)——數學歸納法。
