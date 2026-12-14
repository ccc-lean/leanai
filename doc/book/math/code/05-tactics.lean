/-
  第五章：戰術模式——證明也是程式設計

  執行：lake env lean doc/book/math/code/05-tactics.lean

  `by ...` 開啟戰術模式：不直接給出證明項，而是一步步「改寫證明目標」。
  戰術（tactic）就是操作證明狀態的命令，如同組合器操作資料。
-/

set_option linter.defProp false

/-! ## 1. 證明狀態

每個戰術把「目標」變形：

```text
  目標：a = b
   │ intro h        （h : a = b 加入假設）
   ▼
  目標：…
```

下面用一個小例子展示 intro / apply / exact 的組合。 -/

theorem contrapositive {P Q : Prop} (h : ¬Q → ¬P) : P → Q := by
  intro hP            -- 目標 Q：把前提 P 收進假設
  by_cases hQ : Q     -- 分情況：Q 成立或 ¬Q 成立
  · exact hQ          -- 第一種情況直接交差
  · exact absurd hP (h hQ)  -- 第二種情況：P 與 ¬P 矛盾

/-! ## 2. rw：用等式改寫目標 -/

theorem rwDemo (a b : Nat) (h : a = b + 3) : a + 2 = b + 5 := by
  rw [h]     -- 把 a 換成 b + 3；rw 尾端會自動嘗試 rfl 收尾

/-! ## 3. simp：化簡戰術（規則庫自動套用） -/

theorem simpDemo (xs : List Nat) : xs ++ [] = xs := by
  simp

theorem simpArith (n : Nat) : 0 + n * 1 = n := by
  simp

/-! ## 4. omega：線性算術的決策程序 -/

example (a b : Int) (h : a < b) (h2 : b < c) : a + 1 ≤ c := by omega

example (n : Nat) : n % 2 = 0 ∨ n % 2 = 1 := by omega

/-! ## 5. calc：等式推理鏈

calc 是「逐行給理由」的計算模式——數學課本式寫法。 -/

theorem calcDemo (a b : Nat) (h1 : a = b + 1) (h2 : b = 2) : a = 3 := by
  calc a = b + 1 := h1
    _ = 2 + 1 := by rw [h2]
    _ = 3 := rfl

/-! ## 6. apply 與 exact

- `exact e`：證明項 e 恰好就是目標
- `apply thm`：目標與定理結論匹配，把前提變成新目標 -/

theorem applyDemo {P Q R : Prop} (hPQ : P → Q) (hQR : Q → R) (hP : P) : R := by
  apply hQR        -- 目標變成 Q
  apply hPQ        -- 目標變成 P
  exact hP         -- 假設就用

/-! ## 7. 組合使用：偶數平方是偶數（戰術完整版） -/

def Even (n : Nat) : Prop := ∃ k, n = 2 * k

theorem evenTwice (n : Nat) (h : Even n) : Even (n + n) := by
  obtain ⟨k, hk⟩ := h          -- 從存在命題取出見證 k 與證據 hk
  refine ⟨2 * k, ?_⟩           -- 提出要證的：n + n = 2 * (2 * k)
  subst hk                     -- 用 n = 2*k 代換掉 n
  omega                        -- 剩下是線性算術：交給 omega

theorem mulCommDemo (a b : Nat) : a * b = b * a := by
  rw [Nat.mul_comm]

/-! 小結：

| 戰術 | 作用 |
|---|---|
| `intro h` | 收前提進假設 |
| `exact e` | 交出精確的證明項 |
| `apply thm` | 反向匹配，化目標為前提 |
| `rw [h]` | 用等式 h 改寫 |
| `simp` | 規則庫自動化簡 |
| `omega` | 線性整數算術決策 |
| `induction n` | 歸納 |
| `obtain ⟨k, hk⟩ := h` | 解構存在命題 |
| `calc` | 課本式等式鏈 |
-/
