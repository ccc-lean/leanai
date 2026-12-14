/-
  第四章：相等型別 Eq——替換原理與傳送（transport）

  執行：lake env lean doc/book/math/code/04-equality.lean

  $a = b$ 在 Lean 裡是 inductive 型別，只有一個建構子 `rfl`：
  `Eq.refl : a = a`。「相等」的唯一規則就是自反性，
  其餘的一切（對稱、傳遞、代入）都是從它**推導**出來的。
-/

set_option linter.defProp false

#check @Eq
#check @Eq.refl

/-! ## 1. 對稱、傳遞、同餘——全部是 match h with | .refl => ...

關鍵技巧：`h : a = b` 匹配成 `.refl` 後，Lean 會把 `b` **代換成 `a`**，
於是目標自動變成 `a = a`，用 `rfl` 收尾。這就是「替換原理」的本體。 -/

theorem mySymm {α : Type} {a b : α} (h : a = b) : b = a := by
  cases h    -- h 匹配成 .refl：b 被代換成 a
  rfl

theorem myTrans {α : Type} {a b c : α} (h1 : a = b) (h2 : b = c) : a = c := by
  cases h2   -- c 被代換成 b
  exact h1

/-- 同餘：等式的兩邊可以套同一個函數 -/
theorem myCong {α β : Type} (f : α → β) {a b : α} (h : a = b) : f a = f b := by
  cases h
  rfl

/-! ## 2. 替換原理（substitution）：性質沿著等式傳送

若 $P(a)$ 且 $a = b$，則 $P(b)$。這就是「傳送」（transport）——
同倫型別論裡把它讀成「沿著路徑搬運」。 -/

theorem mySubst {α : Type} {a b : α} {p : α → Prop} (h : a = b) (hp : p a) : p b := by
  cases h
  exact hp

/-- 最原始的寫法：直接用 `Eq.rec`（`cases` 的底層形式） -/
theorem mySubstRec {α : Type} {a b : α} {p : α → Prop} (h : a = b) (hp : p a) : p b :=
  Eq.rec (motive := fun x _ => p x) hp h

/-! ## 3. 用替換原理證：偶數的平方是偶數

先定義 Even（第三章），再用 $\text{Even}(n),\ n = m \Rightarrow \text{Even}(m)$： -/

def Even (n : Nat) : Prop := ∃ k, n = 2 * k

def twoIsEven : Even 2 := ⟨1, rfl⟩

theorem evenOfEq {m n : Nat} (h : m = n) (hm : Even m) : Even n :=
  mySubst h hm   -- 把「Even m」沿著 m = n 傳送到「Even n」

/-! ## 4. 相等裡有計算：`rfl` 能算多遠？

`rfl` 只要求兩邊**定義上**（可計算地）相同。
`2 + 3 = 5` 可以；涉及變數就得靠歸納或戰術。 -/

example : 2 + 3 = 5 := rfl
example : [1, 2] ++ [3] = [1, 2, 3] := rfl
-- example : (n : Nat) → n + 0 = n := fun n => rfl   -- 這行編不過：0 在右邊，需歸納

/-! ## 5. 戰術版（預告第五章）

同樣的定理用 `by` 戰術寫，對初學者更順手： -/

theorem cong2 {α β : Type} (f : α → β) {a b : α} (h : a = b) : f a = f b := by
  rw [h]

theorem addZeroRight (n : Nat) : n + 0 = n := by
  induction n with
  | zero => rfl
  | succ k ih => rw [Nat.add_succ, ih]

/-! 小結：

- $a = b$ 是型別，唯一建構子 `Eq.refl : a = a`
- `match h with | .refl => ...` = 替換原理（型別檢查器自動代換）
- 同餘 `f a = f b`、替換 `P a → P b` 都是從 `rfl` 免費獲得
- 「相等推理」在 Lean 裡就是**函數應用與模式匹配**
-/
