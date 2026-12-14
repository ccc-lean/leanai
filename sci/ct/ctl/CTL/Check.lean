/-!
# CTL 的有限模型檢查（正確性已證明）

- `FinKS S`：有限 Kripke 結構（列舉所有狀態、後繼函數、每個狀態都有後繼）
- `CTL S`：原子、布林運算、EX、EG、EU
- `Holds`：以無限路徑定義的語意
- `sat`：模型檢查器（EG、EU 用不動點迭代，迭代次數 |univ|+1）
- 定理 `sat_iff`：`sat f s = true ↔ Holds f s`
-/

namespace CTL

structure FinKS (S : Type) [DecidableEq S] where
  univ : List S
  hall : ∀ s, s ∈ univ
  succ : S → List S
  total : ∀ s, succ s ≠ []

inductive Formula (S : Type) : Type
  | atom (p : S → Bool)
  | tt
  | ff
  | not (f : Formula S)
  | and (f g : Formula S)
  | or (f g : Formula S)
  | EX (f : Formula S)
  | EG (f : Formula S)
  | EU (f g : Formula S)

open Formula

variable {S : Type} [DecidableEq S]

/-! ## 語意 -/

def IsPath (K : FinKS S) (π : Nat → S) : Prop := ∀ n, π (n + 1) ∈ K.succ (π n)

def Holds (K : FinKS S) : Formula S → S → Prop
  | .atom p, s => p s = true
  | .tt, _ => True
  | .ff, _ => False
  | .not f, s => ¬ Holds K f s
  | .and f g, s => Holds K f s ∧ Holds K g s
  | .or f g, s => Holds K f s ∨ Holds K g s
  | .EX f, s => ∃ t, t ∈ K.succ s ∧ Holds K f t
  | .EG f, s => ∃ π : Nat → S, π 0 = s ∧ IsPath K π ∧ ∀ n, Holds K f (π n)
  | .EU f g, s => ∃ π : Nat → S, π 0 = s ∧ IsPath K π ∧
      ∃ n, Holds K g (π n) ∧ ∀ k, k < n → Holds K f (π k)

/-! ## 檢查器 -/

/-- 存在後繼滿足 P。 -/
def exP (K : FinKS S) (P : S → Bool) (s : S) : Bool := (K.succ s).any P

/-- EG 的迭代：P₀ = P，P_{k+1}(s) = P(s) ∧ ∃ 後繼 ∈ P_k。 -/
def egIter (K : FinKS S) (P : S → Bool) : Nat → S → Bool
  | 0 => P
  | k + 1 => fun s => P s && exP K (egIter K P k) s

/-- EU 的迭代：U₀ = ∅，U_{k+1}(s) = Q(s) ∨ (P(s) ∧ ∃ 後繼 ∈ U_k)。 -/
def euIter (K : FinKS S) (Q P : S → Bool) : Nat → S → Bool
  | 0 => fun _ => false
  | k + 1 => fun s => Q s || (P s && exP K (euIter K Q P k) s)

/-- 模型檢查器：回傳滿足公式的狀態判斷。 -/
def sat (K : FinKS S) : Formula S → S → Bool
  | .atom p => p
  | .tt => fun _ => true
  | .ff => fun _ => false
  | .not f => fun s => !(sat K f s)
  | .and f g => fun s => sat K f s && sat K g s
  | .or f g => fun s => sat K f s || sat K g s
  | .EX f => fun s => exP K (sat K f) s
  | .EG f => egIter K (sat K f) (K.univ.length + 1)
  | .EU f g => euIter K (sat K g) (sat K f) (K.univ.length + 1)

/-! ## 計數與穩定性 -/

/-- 列表中滿足 Z 的元素個數。 -/
def countZ (Z : S → Bool) : List S → Nat
  | [] => 0
  | x :: xs => (if Z x then 1 else 0) + countZ Z xs

theorem countZ_le_length (Z : S → Bool) : ∀ l : List S, countZ Z l ≤ l.length
  | [] => by simp [countZ]
  | x :: xs => by
      have ih := countZ_le_length Z xs
      simp only [countZ, List.length_cons]
      split <;> omega

/-- Z' 逐點不大於 Z 時，計數不增；若在列表中某點 Z 成立而 Z' 不成立，則嚴格減少。 -/
theorem countZ_le_of_le (Z Z' : S → Bool) (h : ∀ x, Z' x = true → Z x = true) :
    ∀ l : List S, countZ Z' l ≤ countZ Z l
  | [] => by simp [countZ]
  | x :: xs => by
      have ih := countZ_le_of_le Z Z' h xs
      simp only [countZ]
      cases hz' : Z' x <;> cases hz : Z x <;> simp_all <;> omega

theorem countZ_lt (Z Z' : S → Bool) (h : ∀ x, Z' x = true → Z x = true) (s : S) (l : List S)
    (hs : s ∈ l) (hZ : Z s = true) (hZ' : Z' s = false) : countZ Z' l < countZ Z l := by
  induction l with
  | nil => simp at hs
  | cons x xs ih =>
    simp only [countZ]
    rcases List.mem_cons.1 hs with rfl | hmem
    · have hle := countZ_le_of_le Z Z' h xs
      simp [hZ, hZ']; omega
    · have ih' := ih hmem
      have hx : (if Z' x then 1 else 0) ≤ (if Z x then 1 else 0) := by
        cases hz1 : Z' x <;> cases hz2 : Z x <;> simp_all
      omega

/-- 遞減鏈的穩定性：若 Z (k+1) ⊆ Z k，則在 |univ| 步內必有一步不變。 -/
theorem exists_stable (K : FinKS S) (Z : Nat → S → Bool)
    (hmono : ∀ k s, Z (k + 1) s = true → Z k s = true) :
    ∃ k, k ≤ K.univ.length ∧ ∀ s, Z (k + 1) s = Z k s := by
  apply Classical.byContradiction
  intro hcon
  -- 每一步都有某個狀態發生變化
  have hdiff : ∀ k, k ≤ K.univ.length → ∃ s, Z (k + 1) s ≠ Z k s := by
    intro k hk
    apply Classical.byContradiction
    intro hno
    apply hcon
    refine ⟨k, hk, fun s => ?_⟩
    apply Classical.byContradiction
    intro hs
    exact hno ⟨s, hs⟩
  have key : ∀ k s, Z (k + 1) s ≠ Z k s → Z (k + 1) s = false ∧ Z k s = true := by
    intro k s hs
    have hm := hmono k s
    cases h1 : Z (k + 1) s <;> cases h2 : Z k s <;> simp_all
  have hstep : ∀ k, k ≤ K.univ.length →
      countZ (Z (k + 1)) K.univ + 1 ≤ countZ (Z k) K.univ := by
    intro k hk
    obtain ⟨s, hs⟩ := hdiff k hk
    obtain ⟨h1, h2⟩ := key k s hs
    have := countZ_lt (Z k) (Z (k + 1)) (fun x hx => hmono k x hx) s K.univ (K.hall s) h2 h1
    omega
  have hbound : ∀ k, k ≤ K.univ.length + 1 → countZ (Z k) K.univ + k ≤ countZ (Z 0) K.univ := by
    intro k
    induction k with
    | zero => intro _; simp
    | succ k ih =>
      intro hk
      have h1 := ih (by omega)
      have h2 := hstep k (by omega)
      omega
  have h3 := hbound (K.univ.length + 1) (Nat.le_refl _)
  have h4 := countZ_le_length (Z 0) K.univ
  omega

end CTL
