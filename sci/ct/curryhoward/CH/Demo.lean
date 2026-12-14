/-!
# Lean 原生的 Curry–Howard 示範

Lean 的 `Prop` 是命題，`Type` 是資料。證明屬於 `Prop` 時無法計算；
用 `Type`（如 `×`、`⊕`、`Σ`）表示的命題則可以執行。
-/

-- 證明就是程式：A ∧ B → B ∧ A 的證明本身可以當成函數
theorem swapP (A B : Prop) (h : A ∧ B) : B ∧ A := ⟨h.2, h.1⟩
#print axioms swapP

-- 同一個構造在 Type 層級可以執行
def swapT (A B : Type) : A × B → B × A := fun p => (p.2, p.1)
#eval swapT Nat String (1, "a")

-- ∧ 對應積、∨ 對應和（Sum 可計算，Or 是 Prop 不可計算）
def orSwapT (A B : Type) : A ⊕ B → B ⊕ A
  | .inl a => .inr a
  | .inr b => .inl b
#eval orSwapT Nat String (.inl 3)

-- 存在量詞：Prop 層級的 ∃ 不能抽出見證（不能消去到 Type），
-- Type 層級的 Σ 則可以：第二個分量 Fin (n+1) 是資料，可以計算。
def witness : Σ n : Nat, Fin (n + 1) := ⟨2, 1⟩
#eval witness.1
#eval witness.2

-- 古典證明依賴額外公理
theorem em' (A : Prop) : A ∨ ¬A := Classical.em A
#print axioms em'

-- 直覺主義證明沒有依賴公理
theorem curryP (A B C : Prop) : (A ∧ B → C) → (A → B → C) :=
  fun f a b => f ⟨a, b⟩
#print axioms curryP
