/-
  第八章：次序與古典邏輯

  執行：lake env lean doc/book/math/code/08-orders-classical.lean

  用歸納型別定義 $\le$，證明它的重要性質；再引入排中律，
  對比建構式邏輯與古典邏輯的差別。
-/

set_option linter.defProp false

inductive MyNat where
  | zero : MyNat
  | succ (n : MyNat) : MyNat
deriving Repr

open MyNat

def add : MyNat → MyNat → MyNat
  | a, .zero => a
  | a, .succ b => .succ (add a b)

instance : Add MyNat where add := add

/-! ## 1. 順序 $\le$ 也是歸納型別

$\overline{n \le n}$（自反）與 $\dfrac{n \le m}{n \le m+1}$（步進）：
兩條規則就是兩個建構子。 -/

inductive MyLe (n : MyNat) : MyNat → Prop where
  | refl : MyLe n n
  | step {m} (h : MyLe n m) : MyLe n (.succ m)

/-- 例：$0 \le 2$ 的證明是「一條證據鏈」 -/
def zeroLeTwo : MyLe .zero (.succ (.succ .zero)) :=
  .step (.step .refl)

/-! ## 2. $\le$ 的基本性質 -/

theorem leZero {n : MyNat} (h : MyLe n .zero) : n = .zero := by
  cases h          -- .step 情況：succ m ≠ zero，型別不匹配自動排除
  rfl

/-- $0 \le b$ 對所有 b 成立（對 b 歸納） -/
theorem zeroLe (b : MyNat) : MyLe .zero b := by
  induction b with
  | zero => exact .refl
  | succ k ih => exact .step ih

theorem leSucc {n m : MyNat} (h : MyLe n m) : MyLe n (.succ m) := .step h

theorem leTrans {a b c : MyNat} (h1 : MyLe a b) (h2 : MyLe b c) : MyLe a c :=
  match h2 with
  | .refl => h1
  | .step h => .step (leTrans h1 h)

/-- 後繼保持 $\le$：k ≤ m → k+1 ≤ m+1（對證明歸納） -/
theorem leSuccSucc {k m : MyNat} (h : MyLe k m) : MyLe (.succ k) (.succ m) := by
  induction h with
  | refl => exact .refl
  | step _ ih => exact .step ih

/-- 全序性：任何兩數可比（對 a 歸納 + 分情況） -/
theorem leTotal (a b : MyNat) : MyLe a b ∨ MyLe b a := by
  induction a with
  | zero => exact .inl (zeroLe b)
  | succ k ih =>
      -- ih : MyLe k b ∨ MyLe b k（b 任意）
      cases b with
      | zero => exact .inr (zeroLe (succ k))
      | succ j =>
        cases ih with
        | inl h =>
            -- k ≤ b：b = k（則 b ≤ k+1）或 b = m+1（則 k+1 ≤ b）
            cases h with
            | refl => exact .inr (.step .refl)
            | step h' => exact .inl (leSuccSucc h')
        | inr h => exact .inr (MyLe.step h)

/-! ## 3. 由 $\le$ 導出加法的單調性 -/

/-- 加法單調性：a ≤ b → k+a ≤ k+b。
    對「證明 h 本身」做歸納——證明的結構就是資料的結構。 -/
theorem addLeMono (k a b : MyNat) (h : MyLe a b) : MyLe (add k a) (add k b) := by
  induction h with
  | refl => exact .refl
  | step _ ih => exact MyLe.step ih

/-! ## 4. 古典邏輯：排中律不是免費的

在建構式邏輯裡，$P \lor \neg P$ 不是定理——要「證明一個選言」
必須**指出**是哪一邊。Lean 內建 `Classical.em`（使用選擇公理）：
相信它，就得到排中律與反證法。 -/

#check @Classical.em   -- ∀ (p : Prop), p ∨ ¬p

/-- 雙重否定消除：$\neg\neg P \to P$（古典邏輯） -/
theorem dne (P : Prop) (h : ¬¬P) : P :=
  (Classical.em P).elim id (fun hnp => absurd hnp h)

/-- 反證法 -/
theorem byContradiction (P : Prop) (h : ¬P → False) : P :=
  dne P (fun hnp => h hnp)   -- ¬¬P 定義上就是 ¬P → False

/-- 有了排中律，任何命題都能古典二分（即使不可判定） -/
example (P : Prop) : P ∨ ¬P := Classical.em P

/-! ## 5. by_cases：古典分情況討論 -/

theorem notBoth (P Q : Prop) : ¬(P ∧ Q) → (P → ¬Q) := by
  intro h hP
  intro hQ
  exact h ⟨hP, hQ⟩

example (P : Prop) : P ∨ ¬P := by
  by_cases hP : P
  · exact Or.inl hP
  · exact Or.inr hP

/-! ## 6. 可判定性：什麼時候不需要古典公理

命題若是**可判定**的（有演算法能回答真假），就不需要古典公理：
`Decidable` 型別類別把「能算」變成型別。 -/

#check @Decidable
#check @decide

/-- 邊界內的自然數相等是可判定的 -/
example (n : Nat) : n = n ∨ n ≠ n := by
  by_cases h : n = n
  · exact Or.inl h
  · exact absurd rfl h

/-! 小結：

- $\le$ 用歸納型別定義；性質（傳遞、全序）用歸納證明
- 建構式邏輯：證明 $P \lor Q$ 必須指出是哪一邊
- 古典邏輯：`Classical.em`（排中律）+ `by_cases`
- 可判定命題（`Decidable`）兩者皆可——「能算」就不需要「相信」
-/
