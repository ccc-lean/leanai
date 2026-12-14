/-
  第六章：數學歸納法——從皮亞諾公理開始

  執行：lake env lean doc/book/math/code/06-induction.lean

  自然數 $\mathbb{N}$ 就是歸納型別：

  $$0 \in \mathbb{N}, \quad n \in \mathbb{N} \Rightarrow \mathrm{succ}(n) \in \mathbb{N}$$

  歸納原理是 Lean 自動生成的：要證 $\forall n,\ P(n)$，
  證 $P(0)$ 與 $P(n) \Rightarrow P(\mathrm{succ}(n))$ 即可。
-/

set_option linter.defProp false

#check @Nat.rec   -- 每個歸納型別都有遞歸子（recursor）

/-! ## 1. 加法的遞迴定義（Lean 的 `Nat.add` 就是這樣定義的） -/


-- 4.36 的 Nat.add 對「第二個參數」遞迴：n + 0 = n 是 rfl，0 + n 不是。
theorem addZeroRight (n : Nat) : n + 0 = n := rfl

theorem addSuccRight (n m : Nat) : n + Nat.succ m = Nat.succ (n + m) := rfl

/-! ## 2. 第一個歸納證明：$0 + n = n$

`n + 0 = n` 用 rfl 就過；`0 + n = n` 卻需要歸納——
因為加法是對第二個參數遞迴的。歸納兩步：
基底 $P(0)$；歸納步 $P(n) \Rightarrow P(n+1)$。 -/

theorem addZeroLeft (n : Nat) : 0 + n = n := by
  induction n with
  | zero => rfl                        -- P(0)：0 + 0 = 0 定義上成立
  | succ k ih => rw [addSuccRight, ih] -- P(k+1)：用 ih

/-! ## 3. 加法交換律：$a + b = b + a$

需要兩個輔助引理，再用歸納。證明結構是典型的「先立引理、再歸納」。 -/

theorem addSuccLeft (n m : Nat) : Nat.succ n + m = Nat.succ (n + m) := by
  induction m with
  | zero => rfl
  | succ k ih => rw [addSuccRight (Nat.succ n) k, addSuccRight n k, ih]

theorem addComm (n m : Nat) : n + m = m + n := by
  induction m with
  | zero => rw [addZeroLeft, addZeroRight]
  | succ k ih => rw [addSuccRight, addSuccLeft, ih]

/-! ## 4. 結合律與「雙保險」：omega 對照 -/

theorem addAssoc (a b c : Nat) : a + b + c = a + (b + c) := by
  induction a with
  | zero => rw [addZeroLeft, addZeroLeft]
  | succ k ih => rw [addSuccLeft, addSuccLeft, addSuccLeft, ih]

example (a b c : Nat) : a + b + c = c + b + a := by
  -- 有 omega 時，線性算術一行搞定；「為什麼成立」則靠上面的歸納
  omega

/-! ## 5. 歸納的結構（mermaid 圖見本章 markdown）

歸納證明 = 程式的結構化遞迴：

- 基底 case 對應「遞迴終止條件」
- 歸納步的 ih（歸納假設）對應「遞迴呼叫的結果」
- 所以：**遞迴程式寫對了，歸納證明就寫對了一半** -/

/-- 用遞迴定義「乘二」，並證明它等於 `2 * n` -/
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

/-! ## 6. 指數成長的下界：$2^n \ge n + 1$

歸納時把非線性原子 $2^n$ 當成一個整體，剩下就是線性算術——
omega 搭配歸納假設剛好夠用。
（像 $\sum i = \frac{n(n+1)}{2}$ 這類要展開乘法結合律的，需要 Mathlib
的 `ring` 戰術——見第十章。） -/

theorem powTwoGe (n : Nat) : 2 ^ n >= n + 1 := by
  induction n with
  | zero => omega                     -- 2^0 = 1 ≥ 1
  | succ k ih =>                      -- ih : 2^k ≥ k + 1
    rw [Nat.pow_succ]                 -- 2^(k+1) = 2^k * 2
    omega                             -- 以 2^k 為整體：線性算術收尾
