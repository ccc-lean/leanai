/-!
# Stlc — 簡單型別 λ 演算：語法、小步語意、型別安全
-/

namespace Ct

namespace Stlc
/-!
# 簡單型別 λ 演算（STLC）：語法、小步語意、型別安全

- 語法：de Bruijn 索引；型別為單位型別與函式型別
- 語意：call-by-value 小步歸約 `Step`
- 型別判斷 `HasTy`，弱化與替換引理
- 定理：
  - `progress`：封閉良型項不是值就能再走一步
  - `preservation`：歸約保持型別（Subject reduction）
  - `infer_sound` / `infer_complete`：型別推演演算法的健全性與完備性
-/


inductive Ty where
  | unit
  | arr (A B : Ty)
  deriving DecidableEq, Repr

inductive Tm where
  | var (i : Nat)
  | unit
  | lam (A : Ty) (t : Tm)
  | app (t u : Tm)
  deriving DecidableEq, Repr

abbrev Ctx := List Ty

/-- 索引 ≥ c 的變數加一。 -/
def shift (c : Nat) : Tm → Tm
  | .var i => if i < c then .var i else .var (i + 1)
  | .unit => .unit
  | .lam A t => .lam A (shift (c + 1) t)
  | .app t u => .app (shift c t) (shift c u)

/-- 把變數 k 換成 s；高於 k 的變數減一。 -/
def subst (k : Nat) (s : Tm) : Tm → Tm
  | .var i => if i == k then s else if i < k then .var i else .var (i - 1)
  | .unit => .unit
  | .lam A t => .lam A (subst (k + 1) (shift 0 s) t)
  | .app t u => .app (subst k s t) (subst k s u)

/-! ## 語意 -/

inductive Value : Tm → Prop
  | unit : Value .unit
  | lam (A : Ty) (t : Tm) : Value (.lam A t)

/-- call-by-value 小步歸約。 -/
inductive Step : Tm → Tm → Prop
  | beta (A : Ty) (t v : Tm) : Value v → Step (.app (.lam A t) v) (subst 0 v t)
  | appL {t t' u : Tm} : Step t t' → Step (.app t u) (.app t' u)
  | appR {t u u' : Tm} : Value t → Step u u' → Step (.app t u) (.app t u')

/-! ## 型別判斷 -/

inductive HasTy : Ctx → Tm → Ty → Prop
  | var {Γ : Ctx} {i : Nat} {A : Ty} : Γ[i]? = some A → HasTy Γ (.var i) A
  | unit {Γ : Ctx} : HasTy Γ .unit .unit
  | lam {Γ : Ctx} {A B : Ty} {t : Tm} : HasTy (A :: Γ) t B → HasTy Γ (.lam A t) (.arr A B)
  | app {Γ : Ctx} {t u : Tm} {A B : Ty} :
      HasTy Γ t (.arr A B) → HasTy Γ u A → HasTy Γ (.app t u) B

/-! ## 列表引理 -/

theorem getElem?_append_lt {Γ1 Γ2 : Ctx} {i : Nat} (h : i < Γ1.length) :
    (Γ1 ++ Γ2)[i]? = Γ1[i]? := by
  simp [List.getElem?_append_left h]

theorem getElem?_mid (Γ1 Γ2 : Ctx) (A : Ty) : (Γ1 ++ A :: Γ2)[Γ1.length]? = some A := by
  simp

theorem getElem?_append_gt {Γ1 Γ2 : Ctx} {A : Ty} {i : Nat} (h : Γ1.length < i) :
    (Γ1 ++ A :: Γ2)[i]? = (Γ1 ++ Γ2)[i - 1]? := by
  rw [List.getElem?_append_right (by omega), List.getElem?_append_right (by omega)]
  have e1 : i - Γ1.length = (i - Γ1.length - 1) + 1 := by omega
  have e2 : i - 1 - Γ1.length = i - Γ1.length - 1 := by omega
  rw [e1, e2]
  simp

/-! ## 弱化與替換 -/

/-- 在位置 |Γ1| 插入一個假設後，型別判斷仍成立。 -/
theorem shift_typed {Γ : Ctx} {t : Tm} {B : Ty} (d : HasTy Γ t B) :
    ∀ (Γ1 Γ2 : Ctx) (A : Ty), Γ = Γ1 ++ Γ2 → HasTy (Γ1 ++ A :: Γ2) (shift Γ1.length t) B := by
  induction d with
  | @var Γv iv Bv h =>
    intro Γ1 Γ2 A hΓ
    subst hΓ
    by_cases hi : iv < Γ1.length
    · have hl : shift Γ1.length (Tm.var iv) = Tm.var iv := by simp [shift, hi]
      rw [hl]
      exact HasTy.var (by rw [getElem?_append_lt hi]; rw [getElem?_append_lt hi] at h; exact h)
    · have hl : shift Γ1.length (Tm.var iv) = Tm.var (iv + 1) := by simp [shift, hi]
      rw [hl]
      have hgt : Γ1.length < iv + 1 := by omega
      refine HasTy.var ?_
      rw [getElem?_append_gt hgt]
      have e : iv + 1 - 1 = iv := by omega
      rw [e]
      have hge : Γ1.length ≤ iv := by omega
      rw [List.getElem?_append_right hge] at h
      rw [List.getElem?_append_right hge]
      exact h
  | unit => intro Γ1 Γ2 A hΓ; exact HasTy.unit
  | lam d ih =>
    intro Γ1 Γ2 A hΓ
    simp only [shift]
    exact HasTy.lam (ih (_ :: Γ1) Γ2 A (by simp [hΓ]))
  | app d e ih1 ih2 =>
    intro Γ1 Γ2 A hΓ
    simp only [shift]
    exact HasTy.app (ih1 Γ1 Γ2 A hΓ) (ih2 Γ1 Γ2 A hΓ)

/-- 替換引理：把 s（型別 A，位於 Γ1 ++ Γ2）代入位置 |Γ1|。 -/
theorem subst_typed {Γ : Ctx} {t : Tm} {B : Ty} (d : HasTy Γ t B) :
    ∀ (Γ1 Γ2 : Ctx) (A : Ty) {s : Tm}, Γ = Γ1 ++ A :: Γ2 → HasTy (Γ1 ++ Γ2) s A →
      HasTy (Γ1 ++ Γ2) (subst Γ1.length s t) B := by
  induction d with
  | @var Γv iv Bv h =>
    intro Γ1 Γ2 A s hΓ hs
    subst hΓ
    by_cases hlt : iv < Γ1.length
    · have e : subst Γ1.length s (Tm.var iv) = Tm.var iv := by
        simp [subst, hlt, Nat.ne_of_lt hlt]
      rw [e]
      refine HasTy.var ?_
      rw [getElem?_append_lt hlt]
      rw [getElem?_append_lt hlt] at h
      exact h
    · by_cases heq : iv = Γ1.length
      · have e : subst Γ1.length s (Tm.var iv) = s := by simp [subst, heq]
        rw [e]
        rw [heq, getElem?_mid] at h
        have hCA : Bv = A := (Option.some.inj h).symm
        subst hCA
        exact hs
      · have hgt : Γ1.length < iv := Nat.lt_of_le_of_ne (Nat.le_of_not_lt hlt) (Ne.symm heq)
        have e : subst Γ1.length s (Tm.var iv) = Tm.var (iv - 1) := by
          have hne : iv ≠ Γ1.length := heq
          simp only [subst]
          rw [if_neg (by simpa using hne), if_neg hlt]
        rw [e]
        refine HasTy.var ?_
        rw [getElem?_append_gt hgt] at h
        exact h
  | unit => intro Γ1 Γ2 A s hΓ hs; exact HasTy.unit
  | lam d ih =>
    intro Γ1 Γ2 A s hΓ hs
    simp only [subst]
    exact HasTy.lam (ih (_ :: Γ1) Γ2 A (by simp [hΓ]) (shift_typed hs [] (Γ1 ++ Γ2) _ rfl))
  | app d e ih1 ih2 =>
    intro Γ1 Γ2 A s hΓ hs
    simp only [subst]
    exact HasTy.app (ih1 Γ1 Γ2 A hΓ hs) (ih2 Γ1 Γ2 A hΓ hs)

/-- 單一替換：A :: Γ ⊢ t : B 且 Γ ⊢ s : A，則 Γ ⊢ t[s] : B。 -/
theorem subst0 {Γ : Ctx} {A B : Ty} {t s : Tm} (d : HasTy (A :: Γ) t B) (e : HasTy Γ s A) :
    HasTy Γ (subst 0 s t) B :=
  subst_typed d [] Γ A rfl e

/-! ## 型別安全 -/

theorem canonical_arr {t : Tm} {A B : Ty} (hv : Value t) (d : HasTy [] t (.arr A B)) :
    ∃ A' b, t = .lam A' b := by
  cases hv with
  | unit => cases d
  | lam A' b => exact ⟨A', b, rfl⟩

/-- 進展性：封閉良型項要不是值，要不能再歸約。 -/
theorem progress_gen {Γ : Ctx} {t : Tm} {A : Ty} (d : HasTy Γ t A) :
    Γ = [] → Value t ∨ ∃ t', Step t t' := by
  induction d with
  | var h =>
    intro hΓ
    subst hΓ
    simp at h
  | unit => intro _; exact Or.inl Value.unit
  | lam _ _ => intro _; exact Or.inl (Value.lam _ _)
  | app d e ih1 ih2 =>
    intro hΓ
    rcases ih1 hΓ with hv1 | ⟨t', h1⟩
    · rcases ih2 hΓ with hv2 | ⟨u', h2⟩
      · obtain ⟨A', b, rfl⟩ := canonical_arr hv1 (by subst hΓ; exact d)
        exact Or.inr ⟨_, Step.beta A' b _ hv2⟩
      · exact Or.inr ⟨_, Step.appR hv1 h2⟩
    · exact Or.inr ⟨_, Step.appL h1⟩

theorem progress {t : Tm} {A : Ty} (d : HasTy [] t A) : Value t ∨ ∃ t', Step t t' :=
  progress_gen d rfl

/-- 保持性（Subject reduction）：歸約保持型別。 -/
theorem preservation {t t' : Tm} (s : Step t t') :
    ∀ {Γ : Ctx} {A : Ty}, HasTy Γ t A → HasTy Γ t' A := by
  induction s with
  | beta A' b v hv =>
    intro Γ A d
    cases d with
    | app dl dv =>
      cases dl with
      | lam db => exact subst0 db dv
  | appL s ih =>
    intro Γ A d
    cases d with
    | app dt du => exact HasTy.app (ih dt) du
  | appR hv s ih =>
    intro Γ A d
    cases d with
    | app dt du => exact HasTy.app dt (ih du)

/-! ## 型別推演演算法（標註型 λ）-/

def infer : Ctx → Tm → Option Ty
  | Γ, .var i => Γ[i]?
  | _, .unit => some .unit
  | Γ, .lam A t => (infer (A :: Γ) t).map (Ty.arr A)
  | Γ, .app t u =>
    match infer Γ t with
    | some (.arr A B) => if infer Γ u = some A then some B else none
    | _ => none

/-- 健全性：推演得到的型別確實可以推導。 -/
theorem infer_sound : ∀ (Γ : Ctx) (t : Tm) (A : Ty), infer Γ t = some A → HasTy Γ t A := by
  intro Γ t
  induction t generalizing Γ with
  | var i =>
    intro A h
    exact HasTy.var (by simpa [infer] using h)
  | unit => intro A h; simp [infer] at h; subst h; exact HasTy.unit
  | lam A' t ih =>
    intro B h
    simp only [infer, Option.map_eq_some_iff] at h
    obtain ⟨C, hC, hB⟩ := h
    subst hB
    exact HasTy.lam (ih _ C hC)
  | app t u iht ihu =>
    intro B h
    simp only [infer] at h
    split at h
    · rename_i A' B' hT
      split at h
      · rename_i hU
        simp only [Option.some.injEq] at h
        subst h
        exact HasTy.app (iht _ _ hT) (ihu _ _ hU)
      · simp at h
    · simp at h

/-- 完備性：若可以推導 A，推演演算法就會得到 A。 -/
theorem infer_complete {Γ : Ctx} {t : Tm} {A : Ty} (d : HasTy Γ t A) : infer Γ t = some A := by
  induction d with
  | var h => simpa [infer] using h
  | unit => rfl
  | lam _ ih => simp [infer, ih]
  | app dt du iht ihu =>
    simp only [infer, iht, ihu, ite_true]

/-! ## 示範：封閉項的求值 -/

/-- 恆等函式 λx:unit. x，型別 unit → unit。 -/
def idU : Tm := .lam .unit (.var 0)

/-- (λx. x) unit 歸約到 unit。 -/
theorem idU_app_steps : Step (.app idU .unit) (.unit) :=
  Step.beta _ _ _ Value.unit

theorem idU_typed : HasTy [] idU (.arr .unit .unit) :=
  HasTy.lam (HasTy.var rfl)


end Stlc

end Ct
