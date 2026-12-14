/-!
# ModelChecking — CTL 分支時間邏輯的有限模型檢查（正確性已證明）

- `FinKS S`：有限 Kripke 結構
- `Formula S`：原子、布林運算、EX、EG、EU
- `Holds`：以無限路徑定義的語意
- `sat`：模型檢查器（EG/EU 用不動點迭代）
- 定理 `sat_iff`：`sat f s = true ↔ Holds f s`
-/

namespace Ct.ModelChecking

/-!
# CTL 的有限模型檢查（正確性已證明）

- `FinKS S`：有限 Kripke 結構（列舉所有狀態、後繼函數、每個狀態都有後繼）
- `CTL S`：原子、布林運算、EX、EG、EU
- `Holds`：以無限路徑定義的語意
- `sat`：模型檢查器（EG、EU 用不動點迭代，迭代次數 |univ|+1）
- 定理 `sat_iff`：`sat f s = true ↔ Holds f s`
-/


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



/-!
# CTL 模型檢查器的正確性

- 迭代穩定性：`egIter_fix`、`euIter_fix`
- `eg_correct`、`eu_correct`：迭代為真 ⇔ 存在對應的無限路徑
- 主要定理 `sat_iff`：`sat K f s = true ↔ Holds K f s`
-/


variable {S : Type} [DecidableEq S]

/-! ## 基本引理 -/

theorem and_split {a b : Bool} (h : (a && b) = true) : a = true ∧ b = true := by
  simpa using h

theorem exP_iff (K : FinKS S) (G : S → Bool) (x : S) :
    exP K G x = true ↔ ∃ t, t ∈ K.succ x ∧ G t = true := by
  unfold exP
  simp [List.any_eq_true]

theorem egIter_mono (K : FinKS S) (P : S → Bool) : ∀ k s,
    egIter K P (k + 1) s = true → egIter K P k s = true
  | 0, s, h => by
      have e1 : egIter K P (0 + 1) s = (P s && exP K (egIter K P 0) s) := rfl
      rw [e1, Bool.and_eq_true] at h
      exact h.1
  | k + 1, s, h => by
      have e1 : egIter K P (k + 1 + 1) s = (P s && exP K (egIter K P (k + 1)) s) := rfl
      have e2 : egIter K P (k + 1) s = (P s && exP K (egIter K P k) s) := rfl
      rw [e1, Bool.and_eq_true, exP_iff] at h
      rw [e2, Bool.and_eq_true, exP_iff]
      obtain ⟨hP, t, ht, hG⟩ := h
      exact ⟨hP, t, ht, egIter_mono K P k t hG⟩

theorem euIter_mono (K : FinKS S) (Q P : S → Bool) : ∀ k s,
    euIter K Q P k s = true → euIter K Q P (k + 1) s = true
  | 0, s, h => by simp [euIter] at h
  | k + 1, s, h => by
      have e1 : euIter K Q P (k + 1 + 1) s = (Q s || (P s && exP K (euIter K Q P (k + 1)) s)) := rfl
      have e2 : euIter K Q P (k + 1) s = (Q s || (P s && exP K (euIter K Q P k) s)) := rfl
      rw [e2, Bool.or_eq_true, Bool.and_eq_true, exP_iff] at h
      rw [e1, Bool.or_eq_true, Bool.and_eq_true, exP_iff]
      rcases h with hQ | ⟨hP, t, ht, hU⟩
      · exact Or.inl hQ
      · exact Or.inr ⟨hP, t, ht, euIter_mono K Q P k t hU⟩

/-- 迭代在某步穩定後，之後每一步都相同。 -/
theorem persist (Z : Nat → S → Bool) (F : (S → Bool) → S → Bool)
    (hF : ∀ m, Z (m + 1) = F (Z m)) (k : Nat) (hk : ∀ s, Z (k + 1) s = Z k s)
    (m : Nat) (hm : k ≤ m) : Z (m + 1) = Z m := by
  have hfk : F (Z k) = Z k := (hF k).symm.trans (funext hk)
  have hd : ∀ d, Z (k + d) = Z k := by
    intro d
    induction d with
    | zero => rfl
    | succ d ih =>
      show Z (k + d + 1) = Z k
      rw [hF (k + d), ih, hfk]
  obtain ⟨d, hdm⟩ := Nat.exists_eq_add_of_le hm
  subst hdm
  rw [hF (k + d), hd d, hfk]

/-- 布林取反的單射性。 -/
theorem bnot_inj (a b : Bool) (h : (!a) = (!b)) : a = b := by
  cases a <;> cases b <;> simp_all

/-- EG 迭代在 |univ|+1 步已穩定。 -/
theorem egIter_fix (K : FinKS S) (P : S → Bool) :
    egIter K P (K.univ.length + 1 + 1) = egIter K P (K.univ.length + 1) := by
  obtain ⟨k, hk, hstab⟩ := exists_stable K (fun j => egIter K P j)
    (fun k s h => egIter_mono K P k s h)
  exact persist (fun j => egIter K P j) (fun G s => P s && exP K G s)
    (fun m => rfl) k hstab (K.univ.length + 1) (by omega)

/-- EU 迭代在 |univ|+1 步已穩定。 -/
theorem euIter_fix (K : FinKS S) (Q P : S → Bool) :
    euIter K Q P (K.univ.length + 1 + 1) = euIter K Q P (K.univ.length + 1) := by
  have hmono : ∀ k s, (fun j s => !(euIter K Q P j s)) (k + 1) s = true →
      (fun j s => !(euIter K Q P j s)) k s = true := by
    intro k s h
    simp only [Bool.not_eq_true'] at h ⊢
    cases hk : euIter K Q P k s
    · rfl
    · have := euIter_mono K Q P k s hk
      rw [this] at h
      simp at h
  obtain ⟨k, hk, hstab⟩ := exists_stable K (fun j s => !(euIter K Q P j s)) hmono
  have hs' : ∀ s, euIter K Q P (k + 1) s = euIter K Q P k s := fun s =>
    bnot_inj _ _ (hstab s)
  exact persist (fun j => euIter K Q P j) (fun G s => Q s || (P s && exP K G s))
    (fun m => rfl) k hs' (K.univ.length + 1) (by omega)

/-! ## 路徑構造工具 -/

/-- 後繼的選取（列表非空時取第一個）。 -/
def succHead (K : FinKS S) (x : S) : S :=
  match h : K.succ x with
  | a :: _ => a
  | [] => x

theorem succHead_mem (K : FinKS S) (x : S) : succHead K x ∈ K.succ x := by
  unfold succHead
  split
  · rename_i a l h
    rw [h]
    exact List.mem_cons_self
  · rename_i h
    exact absurd h (K.total x)

/-- 沿函數 f 迭代 n 次。 -/
def walk (f : S → S) (s : S) : Nat → S
  | 0 => s
  | n + 1 => f (walk f s n)

/-- 把 s 接到路徑 π' 前面。 -/
def prepend (s : S) (π' : Nat → S) : Nat → S
  | 0 => s
  | k + 1 => π' k

/-! ## EG 的正確性 -/

/-- 迭代 M 步為真 ⇔ 存在全部滿足 Hf 的無限路徑（M 滿足 egIter (M+1) = egIter M）。 -/
theorem eg_correct (K : FinKS S) (P : S → Bool) (Hf : S → Prop)
    (hP : ∀ s, P s = true ↔ Hf s) (M : Nat) (hfixM : egIter K P (M + 1) = egIter K P M)
    (s : S) :
    egIter K P M s = true ↔
      ∃ π : Nat → S, π 0 = s ∧ IsPath K π ∧ ∀ n, Hf (π n) := by
  have hfix : ∀ x, egIter K P M x = (P x && exP K (egIter K P M) x) := fun x =>
    (congrFun hfixM x).symm
  constructor
  · intro h
    have hpick : ∀ x, egIter K P M x = true → ∃ t, t ∈ K.succ x ∧ egIter K P M t = true := by
      intro x hx
      rw [hfix x] at hx
      exact (exP_iff K _ x).1 (and_split hx).2
    let pick : S → S := fun x =>
      if h' : ∃ t, t ∈ K.succ x ∧ egIter K P M t = true then Classical.choose h' else x
    have hpickP : ∀ x, egIter K P M x = true →
        pick x ∈ K.succ x ∧ egIter K P M (pick x) = true := by
      intro x hx
      have hex := hpick x hx
      have hdif : pick x = Classical.choose hex := by
        show (if h' : ∃ t, t ∈ K.succ x ∧ egIter K P M t = true then
          Classical.choose h' else x) = Classical.choose hex
        rw [dif_pos hex]
      rw [hdif]
      exact Classical.choose_spec hex
    have hG : ∀ n, egIter K P M (walk pick s n) = true := by
      intro n
      induction n with
      | zero => exact h
      | succ n ih => exact (hpickP _ ih).2
    refine ⟨walk pick s, rfl, ?_, ?_⟩
    · intro n
      show walk pick s (n + 1) ∈ K.succ (walk pick s n)
      exact (hpickP _ (hG n)).1
    · intro n
      have hGn := hG n
      rw [hfix] at hGn
      exact (hP _).1 (and_split hGn).1
  · rintro ⟨π, hπ0, hπ, hall⟩
    have key : ∀ k n, egIter K P k (π n) = true := by
      intro k
      induction k with
      | zero => intro n; exact (hP _).2 (hall n)
      | succ k ih =>
        intro n
        have e : egIter K P (k + 1) (π n) = (P (π n) && exP K (egIter K P k) (π n)) := rfl
        rw [e, Bool.and_eq_true, exP_iff]
        exact ⟨(hP _).2 (hall n), π (n + 1), hπ n, ih (n + 1)⟩
    have := key M 0
    rw [hπ0] at this
    exact this

/-! ## EU 的正確性 -/

/-- 迭代 M 步為真 ⇔ 存在路徑，終點滿足 Hq、之前每步滿足 Hp。 -/
theorem eu_correct (K : FinKS S) (Q P : S → Bool) (Hq Hp : S → Prop)
    (hQ : ∀ s, Q s = true ↔ Hq s) (hP : ∀ s, P s = true ↔ Hp s)
    (M : Nat) (hMpos : 0 < M) (hfixM : euIter K Q P (M + 1) = euIter K Q P M) (s : S) :
    euIter K Q P M s = true ↔
      ∃ π : Nat → S, π 0 = s ∧ IsPath K π ∧ ∃ n, Hq (π n) ∧ ∀ k, k < n → Hp (π k) := by
  constructor
  · -- 迭代為真 ⇒ 存在路徑（對迭代步數歸納）
    have claim : ∀ j s, euIter K Q P j s = true →
        ∃ π : Nat → S, π 0 = s ∧ IsPath K π ∧ ∃ n, Hq (π n) ∧ ∀ k, k < n → Hp (π k) := by
      intro j
      induction j with
      | zero => intro s h; simp [euIter] at h
      | succ j ih =>
        intro s h
        have e : euIter K Q P (j + 1) s = (Q s || (P s && exP K (euIter K Q P j) s)) := rfl
        rw [e, Bool.or_eq_true, Bool.and_eq_true, exP_iff] at h
        rcases h with hq | ⟨hp, t, ht, hU⟩
        · refine ⟨walk (succHead K) s, rfl, ?_, 0, (hQ s).1 hq, fun k hk => absurd hk (Nat.not_lt_zero _)⟩
          intro n
          show walk (succHead K) s (n + 1) ∈ K.succ (walk (succHead K) s n)
          exact succHead_mem K _
        · obtain ⟨π', h0', hπ', n, hn, hk⟩ := ih t hU
          refine ⟨prepend s π', rfl, ?_, n + 1, ?_, ?_⟩
          · intro m
            cases m with
            | zero =>
              show π' 0 ∈ K.succ s
              rw [h0']
              exact ht
            | succ m =>
              show π' (m + 1) ∈ K.succ (π' m)
              exact hπ' m
          · show Hq (π' n)
            exact hn
          · intro k hk'
            cases k with
            | zero => exact (hP s).1 hp
            | succ k => exact hk k (Nat.lt_of_succ_lt_succ hk')
    exact fun h => claim M s h
  · rintro ⟨π, hπ0, hπ, n, hn, hk⟩
    -- 從路徑的第 n 步往回推到起點
    have back : ∀ n s (π : Nat → S), π 0 = s → IsPath K π → Hq (π n) →
        (∀ k, k < n → Hp (π k)) → euIter K Q P M s = true := by
      intro n
      induction n with
      | zero =>
        intro s π h0 _ hq _
        subst h0
        obtain ⟨L, rfl⟩ : ∃ L, M = L + 1 := ⟨M - 1, by omega⟩
        have hqs : Q (π 0) = true := (hQ _).2 hq
        have e : euIter K Q P (L + 1) (π 0) = (Q (π 0) || (P (π 0) && exP K (euIter K Q P L) (π 0))) := rfl
        rw [e, hqs]
        rfl
      | succ n ih =>
        intro s π h0 hπ' hq hk'
        subst h0
        have hps : P (π 0) = true := (hP _).2 (hk' 0 (Nat.succ_pos n))
        have hmem : π 1 ∈ K.succ (π 0) := hπ' 0
        have hU : euIter K Q P M (π 1) = true :=
          ih (π 1) (fun m => π (m + 1)) rfl (fun m => hπ' (m + 1)) hq
            (fun k hk2 => hk' (k + 1) (Nat.succ_lt_succ hk2))
        have hstep : euIter K Q P (M + 1) (π 0) = true := by
          have e : euIter K Q P (M + 1) (π 0) = (Q (π 0) || (P (π 0) && exP K (euIter K Q P M) (π 0))) := rfl
          rw [e, Bool.or_eq_true, Bool.and_eq_true, exP_iff]
          exact Or.inr ⟨hps, π 1, hmem, hU⟩
        rw [congrFun hfixM (π 0)] at hstep
        exact hstep
    exact back n s π hπ0 hπ hn hk

/-! ## 主要定理 -/

/-- CTL 模型檢查器的正確性：sat f s = true ⇔ f 在 s 成立。 -/
theorem sat_iff (K : FinKS S) (f : Formula S) : ∀ s, sat K f s = true ↔ Holds K f s := by
  induction f with
  | atom p => intro s; simp [sat, Holds]
  | tt => intro s; simp [sat, Holds]
  | ff => intro s; simp [sat, Holds]
  | not f ih =>
    intro s
    show (!sat K f s) = true ↔ ¬ Holds K f s
    rw [← ih s]
    simp
  | and f g ihf ihg =>
    intro s
    show (sat K f s && sat K g s) = true ↔ (Holds K f s ∧ Holds K g s)
    rw [Bool.and_eq_true, ihf s, ihg s]
  | or f g ihf ihg =>
    intro s
    show (sat K f s || sat K g s) = true ↔ (Holds K f s ∨ Holds K g s)
    rw [Bool.or_eq_true, ihf s, ihg s]
  | EX f ih =>
    intro s
    show exP K (sat K f) s = true ↔ ∃ t, t ∈ K.succ s ∧ Holds K f t
    rw [exP_iff]
    constructor
    · rintro ⟨t, ht, h⟩
      exact ⟨t, ht, (ih t).1 h⟩
    · rintro ⟨t, ht, h⟩
      exact ⟨t, ht, (ih t).2 h⟩
  | EG f ih =>
    intro s
    show egIter K (sat K f) (K.univ.length + 1) s = true ↔
      ∃ π : Nat → S, π 0 = s ∧ IsPath K π ∧ ∀ n, Holds K f (π n)
    exact eg_correct K (sat K f) (Holds K f) ih (K.univ.length + 1) (egIter_fix K _) s
  | EU f g ihf ihg =>
    intro s
    show euIter K (sat K g) (sat K f) (K.univ.length + 1) s = true ↔
      ∃ π : Nat → S, π 0 = s ∧ IsPath K π ∧
        ∃ n, Holds K g (π n) ∧ ∀ k, k < n → Holds K f (π k)
    exact eu_correct K (sat K g) (sat K f) (Holds K g) (Holds K f) ihg ihf
      (K.univ.length + 1) (Nat.succ_pos _) (euIter_fix K _ _) s



/-!
# 測試：小模型上的 CTL 模型檢查

狀態 0,1,2,3；轉移 0→1，1→{2,0}，2→2，3→3；目標 goal = (s = 2)。
-/


def succG (s : Fin 4) : List (Fin 4) :=
  if s = 0 then [1] else if s = 1 then [2, 0] else if s = 2 then [2] else [3]

def M : FinKS (Fin 4) :=
  { univ := [0, 1, 2, 3]
    hall := by decide
    succ := succG
    total := by decide }

def goal : Formula (Fin 4) := .atom (fun s => decide (s = 2))
def notGoal : Formula (Fin 4) := .not goal

-- EF goal = E[tt U goal]：狀態 0、1、2 可達 goal，狀態 3 不行
#guard sat M (.EU .tt goal) 0 == true
#guard sat M (.EU .tt goal) 1 == true
#guard sat M (.EU .tt goal) 2 == true
#guard sat M (.EU .tt goal) 3 == false

-- EX goal：只有狀態 1 能一步到 goal
#guard sat M (.EX goal) 0 == false
#guard sat M (.EX goal) 1 == true
#guard sat M (.EX goal) 2 == true
#guard sat M (.EX goal) 3 == false

-- EG ¬goal：狀態 0 ↔ 1 循環不經過 2；狀態 3 自迴圈；狀態 2 不行
#guard sat M (.EG notGoal) 0 == true
#guard sat M (.EG notGoal) 1 == true
#guard sat M (.EG notGoal) 2 == false
#guard sat M (.EG notGoal) 3 == true

-- 與語意一致（sat_iff 的實例）
example : sat M (.EU .tt goal) 0 = true ↔ Holds M (.EU .tt goal) 0 := sat_iff M _ 0

-- 公理依賴
#print axioms sat_iff


def main : IO Unit := do
  IO.println "CTL 檢驗完成（#guard 已在載入時執行，無輸出即通過）"

end Ct.ModelChecking
