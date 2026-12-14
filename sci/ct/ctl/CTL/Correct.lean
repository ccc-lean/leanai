import CTL.Check

/-!
# CTL 模型檢查器的正確性

- 迭代穩定性：`egIter_fix`、`euIter_fix`
- `eg_correct`、`eu_correct`：迭代為真 ⇔ 存在對應的無限路徑
- 主要定理 `sat_iff`：`sat K f s = true ↔ Holds K f s`
-/

namespace CTL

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

end CTL
