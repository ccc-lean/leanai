import CH.Core

/-!
# Subject reduction（型別保持）

- 項的 de Bruijn 弱化 `liftT`、替換 `substT`
- 型別判斷的弱化引理 `weak` 與替換引理 `subst_gen`
- 化簡關係 `Step`（β 規則與同餘規則）
- 定理 `subject_reduction`：`t ⟶ t'` 且 `Γ ⊢ t : A` 則 `Γ ⊢ t' : A`
-/

namespace CH

/-- 弱化：索引 ≥ c 的變數加一。 -/
def liftT (c : Nat) : Tm → Tm
  | .var i => if i < c then .var i else .var (i + 1)
  | .unit => .unit
  | .abort t => .abort (liftT c t)
  | .pair s t => .pair (liftT c s) (liftT c t)
  | .fst t => .fst (liftT c t)
  | .snd t => .snd (liftT c t)
  | .inl t => .inl (liftT c t)
  | .inr t => .inr (liftT c t)
  | .caseOf s l r => .caseOf (liftT c s) (liftT (c + 1) l) (liftT (c + 1) r)
  | .lam t => .lam (liftT (c + 1) t)
  | .app f a => .app (liftT c f) (liftT c a)

/-- 替換：把變數 k 換成 s（s 已位於對應的上下文中）；高於 k 的變數減一。 -/
def substT (k : Nat) (s : Tm) : Tm → Tm
  | .var i => if i == k then s else if i < k then .var i else .var (i - 1)
  | .unit => .unit
  | .abort t => .abort (substT k s t)
  | .pair u t => .pair (substT k s u) (substT k s t)
  | .fst t => .fst (substT k s t)
  | .snd t => .snd (substT k s t)
  | .inl t => .inl (substT k s t)
  | .inr t => .inr (substT k s t)
  | .caseOf u l r => .caseOf (substT k s u) (substT (k + 1) (liftT 0 s) l) (substT (k + 1) (liftT 0 s) r)
  | .lam t => .lam (substT (k + 1) (liftT 0 s) t)
  | .app f a => .app (substT k s f) (substT k s a)

/-! ## 列表的索引引理 -/

theorem getElem?_append_lt {Γ1 Γ2 : Ctx} {i : Nat} (h : i < Γ1.length) :
    (Γ1 ++ Γ2)[i]? = Γ1[i]? := by
  simp [List.getElem?_append_left h]

theorem getElem?_mid (Γ1 Γ2 : Ctx) (A : Fm) : (Γ1 ++ A :: Γ2)[Γ1.length]? = some A := by
  simp

theorem getElem?_append_gt {Γ1 Γ2 : Ctx} {A : Fm} {i : Nat} (h : Γ1.length < i) :
    (Γ1 ++ A :: Γ2)[i]? = (Γ1 ++ Γ2)[i - 1]? := by
  rw [List.getElem?_append_right (by omega), List.getElem?_append_right (by omega)]
  have e1 : i - Γ1.length = (i - Γ1.length - 1) + 1 := by omega
  have e2 : i - 1 - Γ1.length = i - Γ1.length - 1 := by omega
  rw [e1, e2]
  simp

/-! ## 弱化與替換 -/

/-- 在位置 |Γ1| 插入一個新假設 A 後，型別判斷仍然成立。 -/
def weak (Γ1 Γ2 : Ctx) (A : Fm) : {t : Tm} → {B : Fm} →
    HasType (Γ1 ++ Γ2) t B → HasType (Γ1 ++ A :: Γ2) (liftT Γ1.length t) B
  | _, _, @HasType.var _ i _ h =>
    if hi : i < Γ1.length then by
      have hl : liftT Γ1.length (Tm.var i) = Tm.var i := by simp [liftT, hi]
      rw [hl]
      refine HasType.var ?_
      rw [getElem?_append_lt hi]
      rw [getElem?_append_lt hi] at h
      exact h
    else by
      have hl : liftT Γ1.length (Tm.var i) = Tm.var (i + 1) := by simp [liftT, hi]
      rw [hl]
      refine HasType.var ?_
      have hgt : Γ1.length < i + 1 := by omega
      rw [getElem?_append_gt hgt]
      simpa using h
  | _, _, .unit => HasType.unit
  | _, _, .abort d => HasType.abort (weak Γ1 Γ2 A d)
  | _, _, .pair d e => HasType.pair (weak Γ1 Γ2 A d) (weak Γ1 Γ2 A e)
  | _, _, .fst d => HasType.fst (weak Γ1 Γ2 A d)
  | _, _, .snd d => HasType.snd (weak Γ1 Γ2 A d)
  | _, _, .inl d => HasType.inl (weak Γ1 Γ2 A d)
  | _, _, .inr d => HasType.inr (weak Γ1 Γ2 A d)
  | _, _, .caseOf d l r =>
    HasType.caseOf (weak Γ1 Γ2 A d)
      (by simpa [List.cons_append] using weak (_ :: Γ1) Γ2 A l)
      (by simpa [List.cons_append] using weak (_ :: Γ1) Γ2 A r)
  | _, _, .lam d => HasType.lam (by simpa [List.cons_append] using weak (_ :: Γ1) Γ2 A d)
  | _, _, .app d e => HasType.app (weak Γ1 Γ2 A d) (weak Γ1 Γ2 A e)

/-- 替換引理：把 s（型別 A，位於 Γ1 ++ Γ2 中）代入位置 |Γ1|。 -/
def subst_gen (Γ1 Γ2 : Ctx) (A : Fm) : {t : Tm} → {B : Fm} →
    HasType (Γ1 ++ A :: Γ2) t B → {s : Tm} → HasType (Γ1 ++ Γ2) s A →
    HasType (Γ1 ++ Γ2) (substT Γ1.length s t) B
  | _, _, @HasType.var _ i _ h, s, hs =>
    if hlt : i < Γ1.length then by
      have e : substT Γ1.length s (Tm.var i) = Tm.var i := by
        simp [substT, hlt, Nat.ne_of_lt hlt]
      rw [e]
      refine HasType.var ?_
      rw [getElem?_append_lt hlt]
      rw [getElem?_append_lt hlt] at h
      exact h
    else if heq : i = Γ1.length then by
      have e : substT Γ1.length s (Tm.var i) = s := by simp [substT, heq]
      rw [e]
      rw [heq, getElem?_mid] at h
      exact (Option.some.inj h) ▸ hs
    else by
      have hgt : Γ1.length < i := Nat.lt_of_le_of_ne (Nat.le_of_not_lt hlt) (Ne.symm heq)
      have e : substT Γ1.length s (Tm.var i) = Tm.var (i - 1) := by
        have hne : i ≠ Γ1.length := heq
        simp only [substT]
        rw [if_neg (by simpa using hne), if_neg hlt]
      rw [e]
      refine HasType.var ?_
      rw [getElem?_append_gt hgt] at h
      exact h
  | _, _, .unit, _, _ => HasType.unit
  | _, _, .abort d, _, hs => HasType.abort (subst_gen Γ1 Γ2 A d hs)
  | _, _, .pair d e, _, hs => HasType.pair (subst_gen Γ1 Γ2 A d hs) (subst_gen Γ1 Γ2 A e hs)
  | _, _, .fst d, _, hs => HasType.fst (subst_gen Γ1 Γ2 A d hs)
  | _, _, .snd d, _, hs => HasType.snd (subst_gen Γ1 Γ2 A d hs)
  | _, _, .inl d, _, hs => HasType.inl (subst_gen Γ1 Γ2 A d hs)
  | _, _, .inr d, _, hs => HasType.inr (subst_gen Γ1 Γ2 A d hs)
  | _, _, @HasType.caseOf _ _ _ _ Ca Cb _ d l r, _, hs =>
    HasType.caseOf (subst_gen Γ1 Γ2 A d hs)
      (by
        have hs' := weak [] (Γ1 ++ Γ2) Ca hs
        simpa [List.cons_append] using subst_gen (Ca :: Γ1) Γ2 A l hs')
      (by
        have hs' := weak [] (Γ1 ++ Γ2) Cb hs
        simpa [List.cons_append] using subst_gen (Cb :: Γ1) Γ2 A r hs')
  | _, _, @HasType.lam _ _ Ca _ d, _, hs =>
    HasType.lam (by
      have hs' := weak [] (Γ1 ++ Γ2) Ca hs
      simpa [List.cons_append] using subst_gen (Ca :: Γ1) Γ2 A d hs')
  | _, _, .app d e, _, hs => HasType.app (subst_gen Γ1 Γ2 A d hs) (subst_gen Γ1 Γ2 A e hs)

/-- 單一替換：`A :: Γ ⊢ t : B` 且 `Γ ⊢ s : A` 則 `Γ ⊢ t[s] : B`。 -/
def subst0 {Γ : Ctx} {A B : Fm} {t s : Tm} (d : HasType (A :: Γ) t B) (e : HasType Γ s A) :
    HasType Γ (substT 0 s t) B :=
  subst_gen [] Γ A d e

end CH

namespace CH

/-- 單步化簡（β 規則與同餘規則）。定義在 `Type` 中，才能以遞迴構造型別判斷的證據。 -/
inductive Step : Tm → Tm → Type where
  | beta (t s : Tm) : Step (.app (.lam t) s) (substT 0 s t)
  | fstβ (s u : Tm) : Step (.fst (.pair s u)) s
  | sndβ (s u : Tm) : Step (.snd (.pair s u)) u
  | caseInl (v l r : Tm) : Step (.caseOf (.inl v) l r) (substT 0 v l)
  | caseInr (v l r : Tm) : Step (.caseOf (.inr v) l r) (substT 0 v r)
  | cAppL (a : Tm) {f f' : Tm} : Step f f' → Step (.app f a) (.app f' a)
  | cAppR (f : Tm) {a a' : Tm} : Step a a' → Step (.app f a) (.app f a')
  | cLam {t t' : Tm} : Step t t' → Step (.lam t) (.lam t')
  | cPairL (u : Tm) {s s' : Tm} : Step s s' → Step (.pair s u) (.pair s' u)
  | cPairR (s : Tm) {u u' : Tm} : Step u u' → Step (.pair s u) (.pair s u')
  | cFst {t t' : Tm} : Step t t' → Step (.fst t) (.fst t')
  | cSnd {t t' : Tm} : Step t t' → Step (.snd t) (.snd t')
  | cInl {t t' : Tm} : Step t t' → Step (.inl t) (.inl t')
  | cInr {t t' : Tm} : Step t t' → Step (.inr t) (.inr t')
  | cCaseS (l r : Tm) {s s' : Tm} : Step s s' → Step (.caseOf s l r) (.caseOf s' l r)
  | cCaseL (s r : Tm) {l l' : Tm} : Step l l' → Step (.caseOf s l r) (.caseOf s l' r)
  | cCaseR (s l : Tm) {r r' : Tm} : Step r r' → Step (.caseOf s l r) (.caseOf s l r')

/-- Subject reduction：化簡保持型別。 -/
def subject_reduction : {t t' : Tm} → Step t t' → {Γ : Ctx} → {A : Fm} →
    HasType Γ t A → HasType Γ t' A
  | _, _, .beta t s, _, _, .app (.lam dt) ds => subst0 dt ds
  | _, _, .fstβ s u, _, _, .fst (.pair ds _) => ds
  | _, _, .sndβ s u, _, _, .snd (.pair _ du) => du
  | _, _, .caseInl v l r, _, _, .caseOf (.inl dv) dl _ => subst0 dl dv
  | _, _, .caseInr v l r, _, _, .caseOf (.inr dv) _ dr => subst0 dr dv
  | _, _, .cAppL a st, _, _, .app df da => .app (subject_reduction st df) da
  | _, _, .cAppR f st, _, _, .app df da => .app df (subject_reduction st da)
  | _, _, .cLam st, _, _, .lam d => .lam (subject_reduction st d)
  | _, _, .cPairL u st, _, _, .pair ds du => .pair (subject_reduction st ds) du
  | _, _, .cPairR s st, _, _, .pair ds du => .pair ds (subject_reduction st du)
  | _, _, .cFst st, _, _, .fst d => .fst (subject_reduction st d)
  | _, _, .cSnd st, _, _, .snd d => .snd (subject_reduction st d)
  | _, _, .cInl st, _, _, .inl d => .inl (subject_reduction st d)
  | _, _, .cInr st, _, _, .inr d => .inr (subject_reduction st d)
  | _, _, .cCaseS l r st, _, _, .caseOf ds dl dr => .caseOf (subject_reduction st ds) dl dr
  | _, _, .cCaseL s r st, _, _, .caseOf ds dl dr => .caseOf ds (subject_reduction st dl) dr
  | _, _, .cCaseR s l st, _, _, .caseOf ds dl dr => .caseOf ds dl (subject_reduction st dr)

end CH
