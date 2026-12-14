/-
  第十章：走向 Mathlib——從自製到社群

  執行：lake env lean doc/book/math/code/10-mathlib.lean

  本書自製的 MyNat、MyGroup 在 Mathlib 裡都有工業級版本。
  這章說明「畢業之後去哪」：Lean 核心有什麼、Mathlib 有什麼、
  同一個定理在 Mathlib 裡長什麼樣。
-/

set_option linter.defProp false

/-! ## 1. Lean 核心已有的數學

不裝 Mathlib 就有：Nat/Int/Float、`Decidable`、`omega`、
基本引理庫（`Nat.add_comm` 等）。 -/

#check @Nat.add_comm
#check @Nat.strongRecOn   -- 強歸納
-- 實數 Real、極限、微積分：都在 Mathlib（核心只有離散數學的基本盤）

/-! ## 2. 同一個定理的三個版本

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

抽象層次越高，適用範圍越廣——這就是 typeclass 的威力（第八章）。 -/

/-! ## 3. `ring`：我們在第六章缺的戰術

第六章的 $2\sum = n(n+1)$ 需要「多項式環的等式變形」——
omega 只做線性，`ring` 做所有環等式。`ring` 住在 Mathlib。

在 Mathlib 裡，那個證明會是：

```lean
theorem sumFormula (n : ℕ) : 2 * (∑ i in range (n + 1), i) = n * (n + 1) := by
  induction n with
  | zero => simp
  | succ k ih => simp [Nat.succ_eq_add_one, ih]; ring
```

`ring` 一行抵掉我們手工的對齊工作。 -/

/-! ## 4. 不裝 Mathlib 也能玩：核心的練習場 -/

-- 用核心引理庫寫一個小定理（對照第七章的自製版）
example (a b : Nat) : a + b = b + a := Nat.add_comm a b

-- 有界量詞 + 決策程序
example : ∃ n : Nat, n * n = 36 := ⟨6, by rfl⟩

-- 古典邏輯
example (P : Prop) : ¬¬P → P := fun h => Classical.byContradiction h

/-! ## 5. 知識地圖（mermaid 見本章 markdown）

從本書出發的路線：

1. **官方教程**：《Theorem Proving in Lean 4》、《Functional Programming in Lean》
2. **Natural Number Game**：把本書第七、八章的練習 gamify
3. **Mathlib**：`import Mathlib` 之後，`ring`/`linarith`/`norm_num` 全到手
4. **leanai**：把證明思維用在演算法正確性上（如 `sci/graph/Graph/Proofs.lean`）
-/

#check @Nat.le_total    -- 核心版的 leTotal（第八章自製版對照）
#check @Nat.pow_succ    -- 第六章用過的引理
#check @absurd          -- 第一章的爆炸原理包裝
