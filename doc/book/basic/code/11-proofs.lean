/-!
# 第十一章：證明入門

- 前一章：[10-io.lean](10-io.lean)
- 執行：`lake env lean doc/book/code/11-proofs.lean`

Lean 與其他語言分道揚鑣的地方：**命題就是型別，證明就是程式**。
`1 + 1 = 2` 這個命題的型別是 `Prop`；一個型別為 `1 + 1 = 2` 的項
就是這個命題的證明。編譯器檢查證明，如同檢查程式。

寫程式是「构造值滿足型別」，寫證明是「构造項滿足命題」——同一件事。
-/

/-! ## 1. `rfl`：定義即證明

最簡單的證明是 `rfl`（reflexivity，自反性）：兩邊計算後相同，
所以相等「定義上」成立。 -/

example : 1 + 1 = 2 := rfl
example : "ab" ++ "c" = "abc" := rfl
example : [1, 2, 3].length = 3 := rfl

/-! `example : 命題 := 證明`——沒有名字的定理。
這些證明之所以只有一個詞，是因為 Lean 幫你算完了。

帶變數時，`rfl` 依然可用（符號層面的恆等）： -/

example : (n : Nat) → n + 0 = n := fun n => rfl

/-! ## 2. `theorem`：命名的證明

`theorem` 和 `def` 幾乎一樣，只是「回傳型別」是命題： -/

theorem addZero (n : Nat) : n + 0 = n := rfl

#check addZero -- addZero (n : Nat) : n + 0 = n

/-! ### 證明可以像函數一樣被使用

定理就是「命題層次的函數」——吃參數、回傳證據： -/

theorem addCommSmall (a b : Nat) (h : a = b) : a + 1 = b + 1 := by
  rw [h] -- 把 a 改寫成 b，兩邊就一樣了

#check addCommSmall

/-! `by ...` 開啟**戰術模式**（tactic mode）：不再一次給出證明項，
而是一步步「化簡證明目標」。`rw [h]` 用等式 h 改寫目標。
戰術執行完，目標若是空的（或變成 rfl），證明完成。 -/

/-! ## 3. `simp`：自動化簡

`simp` 是 Lean 最常用的戰術：自動套用一大庫的化簡規則，
能處理很多「一眼顯然」的目標。 -/

example : (xs ++ []).length = xs.length := by simp
example : (List.range 3).length = 3 := by simp
example : [1, 2, 3].reverse.reverse = [1, 2, 3] := by simp

/-! 失敗的時候也常見——simp 不是魔法，只是規則庫。
目標太新穎時就得自己動手。 -/

/-! ## 4. `omega`：線性算術自動證明

整數／自然數的線性不等式與等式，交給 `omega`： -/

example (a b : Int) : 2 * a + 2 * b = 2 * (a + b) := by omega

example (x : Int) (h : x > 3) : x ≥ 4 := by omega

example (a b : Nat) : a + b = b + a := by omega

/-! 這些在紙上是「廢話」，在程式碼裡卻經常是絆腳石——
有了 omega，編譯器替你補上。

## 5. 歸納法：`induction`

證明「對所有 n 成立」最強的武器。經典開場：
`n + 0 = n` 用 rfl 一行就過，`0 + n = n` 卻需要歸納——
因為 `Nat` 的加法是對「第一個參數」遞迴定義的，
`0 + succ k` 不會自動化成 `succ k`： -/

theorem zeroAdd : ∀ n : Nat, 0 + n = n := by
  intro n
  induction n with
  | zero => rfl -- 基底：0 + 0 = 0
  | succ k ih => simp [ih] -- 歸納步：用 ih 把 0 + k 化成 k

#check zeroAdd

/-! 歸納的兩步：
1. **基底**（zero）：n = 0 時成立
2. **歸納步**（succ k ih）：假設對 k 成立（ih），證明對 k+1 成立

`ih` 就是編譯器自動交給你的歸納假設。

再用 List 練一次——串接的長度可加性： -/

theorem lenApp (xs ys : List Nat) : (xs ++ ys).length = xs.length + ys.length := by
  induction xs with
  | nil => simp
  | cons x xs ih => simp [ih]; omega

#check lenApp

/-! ## 6. 證明與程式的合流

證明可以用在真實程式碼上。一個帶前置條件的型別：

```lean
def safeHead (xs : List α) (h : xs != []) : α := xs.head (by simp [h])
```

「這個函數只在非空串列上有定義」不再是註解，而是型別的一部分。
全書用過的 `xs[i]!`（越界 panic）與 `xs[i]?`（Option）之間，
存在第三種選擇：`xs[i]'h`——**用證明保證不越界**，零執行期成本： -/

def second (xs : List Nat) (h : xs.length ≥ 2) : Nat :=
  xs[1]'(by omega) -- omega 用 h 證明 1 < xs.length，零執行期檢查

#eval second [10, 20, 30] (by decide)
#eval second [10, 20, 30] (by simp)

/-! ## 7. `#print`：查看一切 -/

#print addZero
#print lenApp
#check @Nat.add
#check @List.append

/-! ## 重點回顧

1. 命題是型別、證明是程式；`Prop` 裝命題
2. `rfl` 定義即證明；`theorem`/`example` 宣告命題
3. `by` 進戰術模式：`rw` 改寫、`simp` 自動化簡、`omega` 線性算術
4. `induction` 歸納：基底 + 歸納步（ih 自動提供）
5. 證明可參與程式：前置條件寫進型別（`xs[i]'h`）

## 下一步

- 系統學習：Lean 官方《Theorem Proving in Lean 4》
- Mathlib：數學社群的巨型函式庫（數千條定理）
- 下一章（終章）：生態與實戰路線圖。 -/
