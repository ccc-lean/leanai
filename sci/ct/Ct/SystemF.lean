/-
# SystemF — explicit System F（顯式多型 λ 演算）：型別安全（進展性）

在 `Ct.Stlc` 的基礎上加入 **型別抽象** 與 **型別套用**：

* `tlam t`（`Λα. t`）：型別抽象，是值
* `tapp t B`（`t [B]`）：把型別 `B` 套用到多型項

型別 `Ty` 多了 `all A`（`∀α. A`）；型別變數以 de Bruijn 索引表示。
型別判斷 `HasTy Δ Γ t A` 的 `Δ` 是「目前作用中的型別變數個數」，
`Γ` 是項變數的型別環境。

本檔（第 1 版）先建立 **語法、型別判斷、語意、典型形式（canonical forms）
與進展性（progress）**。進展性 **不需要** 型別替換引理，因為
`tapp (tlam t) B` 只有在 `tlam t` 是值時才需要 canonical form 判斷，
而那由 `tlam` 直接給出。

保持性（preservation）需要型別替換引理 `HasTy Δ Γ t A → HasTy Δ Γ (substTyTm 0 B t) (substTy 0 B A)`，
留待第 2 版。
-/

namespace Ct

namespace SystemF

/-! ## 型別與項 -/

inductive Ty where
  | var (n : Nat)
  | unit
  | arr (A B : Ty)
  | all (A : Ty)
  deriving DecidableEq, Repr

inductive Tm where
  | var (i : Nat)
  | unit
  | lam (A : Ty) (t : Tm)
  | app (t u : Tm)
  | tlam (t : Tm)
  | tapp (t : Tm) (A : Ty)
  deriving DecidableEq, Repr

abbrev Ctx := List Ty

/-! ## 型別層的移位與替換 -/

/-- 把型別中索引 ≥ c 的自由型別變數加一。 -/
def shiftTy (c : Nat) : Ty → Ty
  | .var n => if n < c then .var n else .var (n + 1)
  | .unit => .unit
  | .arr A B => .arr (shiftTy c A) (shiftTy c B)
  | .all A => .all (shiftTy (c + 1) A)

/-- 把型別變數 k 換成型別 B；高於 k 的變數減一。 -/
def substTy (k : Nat) (B : Ty) : Ty → Ty
  | .var n => if n == k then B else if n < k then .var n else .var (n - 1)
  | .unit => .unit
  | .arr A C => .arr (substTy k B A) (substTy k B C)
  | .all A => .all (substTy (k + 1) (shiftTy 0 B) A)

/-! ## 項層：型別替換、項變數移位與替換 -/

/-- 把項中所有註解型別的變數 k 換成 B。 -/
def substTyTm (k : Nat) (B : Ty) : Tm → Tm
  | .var i => .var i
  | .unit => .unit
  | .lam A t => .lam (substTy k B A) (substTyTm (k + 1) (shiftTy 0 B) t)
  | .app t u => .app (substTyTm k B t) (substTyTm k B u)
  | .tlam t => .tlam (substTyTm (k + 1) (shiftTy 0 B) t)
  | .tapp t A => .tapp (substTyTm k B t) (substTy k B A)

/-- 索引 ≥ c 的項變數加一（型別抽象不綁定項變數）。 -/
def shift (c : Nat) : Tm → Tm
  | .var i => if i < c then .var i else .var (i + 1)
  | .unit => .unit
  | .lam A t => .lam A (shift (c + 1) t)
  | .app t u => .app (shift c t) (shift c u)
  | .tlam t => .tlam (shift c t)
  | .tapp t A => .tapp (shift c t) A

/-- 把項變數 k 換成 s；高於 k 的變數減一。 -/
def subst (k : Nat) (s : Tm) : Tm → Tm
  | .var i => if i == k then s else if i < k then .var i else .var (i - 1)
  | .unit => .unit
  | .lam A t => .lam A (subst (k + 1) (shift 0 s) t)
  | .app t u => .app (subst k s t) (subst k s u)
  | .tlam t => .tlam (subst k s t)
  | .tapp t A => .tapp (subst k s t) A

/-! ## 語意 -/

inductive Value : Tm → Prop
  | unit : Value .unit
  | lam (A : Ty) (t : Tm) : Value (.lam A t)
  | tlam (t : Tm) : Value (.tlam t)

/-- call-by-value 小步歸約。型別抽象是值；型別套用作用在 `tlam` 上才化簡。 -/
inductive Step : Tm → Tm → Prop
  | beta (A : Ty) (t v : Tm) : Value v → Step (.app (.lam A t) v) (subst 0 v t)
  | appL {t t' u : Tm} : Step t t' → Step (.app t u) (.app t' u)
  | appR {t u u' : Tm} : Value t → Step u u' → Step (.app t u) (.app t u')
  | tappBeta (t : Tm) (B : Ty) : Step (.tapp (.tlam t) B) (substTyTm 0 B t)
  | tappCong {t t' : Tm} (B : Ty) : Step t t' → Step (.tapp t B) (.tapp t' B)

/-! ## 型別判斷 -/

/-- `Δ`：作用中型別變數個數；`Γ`：項變數型別環境。 -/
inductive HasTy : Nat → Ctx → Tm → Ty → Prop
  | var {Δ : Nat} {Γ : Ctx} {i : Nat} {A : Ty} : Γ[i]? = some A → HasTy Δ Γ (.var i) A
  | unit {Δ : Nat} {Γ : Ctx} : HasTy Δ Γ .unit .unit
  | lam {Δ : Nat} {Γ : Ctx} {A B : Ty} {t : Tm} :
      HasTy Δ (A :: Γ) t B → HasTy Δ Γ (.lam A t) (.arr A B)
  | app {Δ : Nat} {Γ : Ctx} {t u : Tm} {A B : Ty} :
      HasTy Δ Γ t (.arr A B) → HasTy Δ Γ u A → HasTy Δ Γ (.app t u) B
  | tlam {Δ : Nat} {Γ : Ctx} {t : Tm} {A : Ty} :
      HasTy (Δ + 1) (Γ.map (shiftTy 0)) t A → HasTy Δ Γ (.tlam t) (.all A)
  | tapp {Δ : Nat} {Γ : Ctx} {t : Tm} {A B : Ty} :
      HasTy Δ Γ t (.all A) → HasTy Δ Γ (.tapp t B) (substTy 0 B A)

/-! ## 典型形式 -/

/-- 型別 `arr` 的值必為 `lam`。 -/
theorem canonical_arr {Δ : Nat} {t : Tm} {A B : Ty}
    (hv : Value t) (d : HasTy Δ [] t (.arr A B)) :
    ∃ A0 body, t = .lam A0 body := by
  cases hv with
  | unit => cases d
  | lam A0 body => exact ⟨A0, body, rfl⟩
  | tlam _ => cases d

/-- 型別 `all` 的值必為 `tlam`。 -/
theorem canonical_all {Δ : Nat} {t : Tm} {A : Ty}
    (hv : Value t) (d : HasTy Δ [] t (.all A)) :
    ∃ body, t = .tlam body := by
  cases hv with
  | unit => cases d
  | lam _ _ => cases d
  | tlam body => exact ⟨body, rfl⟩

/-! ## 進展性 -/

theorem progress_gen {Δ : Nat} {Γ : Ctx} {t : Tm} {A : Ty} (d : HasTy Δ Γ t A) :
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
  | tlam _ => intro _; exact Or.inl (Value.tlam _)
  | tapp d ih =>
    intro hΓ
    rcases ih hΓ with hv | ⟨t', h1⟩
    · obtain ⟨body, rfl⟩ := canonical_all hv (by subst hΓ; exact d)
      exact Or.inr ⟨_, Step.tappBeta body _⟩
    · exact Or.inr ⟨_, Step.tappCong _ h1⟩

theorem progress {t : Tm} {A : Ty} (d : HasTy 0 [] t A) : Value t ∨ ∃ t', Step t t' :=
  progress_gen d rfl

/-! ## 示範：多型恆等函式 -/

/-- `Λα. λx:α. x : ∀α. α → α`。 -/
def idPoly : Tm := .tlam (.lam (.var 0) (.var 0))

theorem idPoly_typed : HasTy 0 [] idPoly (.all (.arr (.var 0) (.var 0))) :=
  HasTy.tlam (HasTy.lam (HasTy.var (by simp)))

/-- 型別抽象本身是值，故進展性由值分支成立。 -/
theorem idPoly_value : Value idPoly := Value.tlam _

/-- `(Λα.λx:α.x)[unit] : unit → unit`。 -/
def idAtUnit : Tm := .tapp idPoly .unit

theorem idAtUnit_typed : HasTy 0 [] idAtUnit (.arr .unit .unit) :=
  HasTy.tapp idPoly_typed

/-- 型別套用走一步，得到 `λx:unit. x`。 -/
theorem idAtUnit_step : Step idAtUnit (.lam .unit (.var 0)) :=
  Step.tappBeta _ _

/-- 走一步後的項仍是 `unit → unit`（此例驗證化簡結果的型別形狀）。 -/
theorem idAtUnit_step_typed : HasTy 0 [] (.lam .unit (.var 0)) (.arr .unit .unit) :=
  HasTy.lam (HasTy.var (by simp))

/-! ## 公理依賴 -/

#print axioms progress

end SystemF

end Ct
