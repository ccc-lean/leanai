/-
# StlcFix — STLC 加上 `let` 與一般遞迴 `fix`：型別安全

在 `Ct.Stlc`（`unit` / `arr`）之上加入：

* `letE A t u`（`let x:A = t in u`）：區域綁定，call-by-value 先求值 `t`
* `fix t`：一般遞迴，`fix v → v (fix v)`

**重點**：`fix` 讓語言不再是正規化的（存在發散的良型項），
但型別安全（progress + preservation）依然成立。這正是
「型別安全」與「終止」是兩件不同的事 的最小示範。

檔尾用 `loop := fix (λx:unit. x)` 展示一個**良型但發散**的項：
`loop → (λx.x) loop → (λx.x) ((λx.x) loop) → ⋯`（call-by-value 下不斷長大）。
-/

namespace Ct

namespace StlcFix

/-! ## 型別與項 -/

inductive Ty where
  | unit
  | arr (A B : Ty)
  deriving DecidableEq, Repr

inductive Tm where
  | var (i : Nat)
  | unit
  | lam (A : Ty) (t : Tm)
  | app (t u : Tm)
  | letE (A : Ty) (t u : Tm)
  | fix (t : Tm)
  deriving DecidableEq, Repr

abbrev Ctx := List Ty

/-! ## de Bruijn 的移位與替換（型別不受影響） -/

/-- 索引 ≥ c 的變數加一。 -/
def shift (c : Nat) : Tm → Tm
  | .var i => if i < c then .var i else .var (i + 1)
  | .unit => .unit
  | .lam A t => .lam A (shift (c + 1) t)
  | .app t u => .app (shift c t) (shift c u)
  | .letE A t u => .letE A (shift c t) (shift (c + 1) u)
  | .fix t => .fix (shift c t)

/-- 把變數 k 換成 s；高於 k 的變數減一。 -/
def subst (k : Nat) (s : Tm) : Tm → Tm
  | .var i => if i == k then s else if i < k then .var i else .var (i - 1)
  | .unit => .unit
  | .lam A t => .lam A (subst (k + 1) (shift 0 s) t)
  | .app t u => .app (subst k s t) (subst k s u)
  | .letE A t u => .letE A (subst k s t) (subst (k + 1) (shift 0 s) u)
  | .fix t => .fix (subst k s t)

/-! ## 語意 -/

inductive Value : Tm → Prop
  | unit : Value .unit
  | lam (A : Ty) (t : Tm) : Value (.lam A t)

/-- call-by-value 小步歸約。`fix v` 不是值，會展開成 `v (fix v)`。 -/
inductive Step : Tm → Tm → Prop
  | beta (A : Ty) (t v : Tm) : Value v → Step (.app (.lam A t) v) (subst 0 v t)
  | appL {t t' u : Tm} : Step t t' → Step (.app t u) (.app t' u)
  | appR {t u u' : Tm} : Value t → Step u u' → Step (.app t u) (.app t u')
  | letVal (A : Ty) (t u : Tm) : Value t → Step (.letE A t u) (subst 0 t u)
  | letCong {t t' : Tm} (A : Ty) (u : Tm) : Step t t' → Step (.letE A t u) (.letE A t' u)
  | fixStep (v : Tm) : Value v → Step (.fix v) (.app v (.fix v))
  | fixCong {t t' : Tm} : Step t t' → Step (.fix t) (.fix t')

/-! ## 型別判斷 -/

inductive HasTy : Ctx → Tm → Ty → Prop
  | var {Γ : Ctx} {i : Nat} {A : Ty} : Γ[i]? = some A → HasTy Γ (.var i) A
  | unit {Γ : Ctx} : HasTy Γ .unit .unit
  | lam {Γ : Ctx} {A B : Ty} {t : Tm} : HasTy (A :: Γ) t B → HasTy Γ (.lam A t) (.arr A B)
  | app {Γ : Ctx} {t u : Tm} {A B : Ty} :
      HasTy Γ t (.arr A B) → HasTy Γ u A → HasTy Γ (.app t u) B
  | letE {Γ : Ctx} {A B : Ty} {t u : Tm} :
      HasTy Γ t A → HasTy (A :: Γ) u B → HasTy Γ (.letE A t u) B
  | fix {Γ : Ctx} {A : Ty} {t : Tm} : HasTy Γ t (.arr A A) → HasTy Γ (.fix t) A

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
  | letE dt du ih1 ih2 =>
    intro Γ1 Γ2 A hΓ
    simp only [shift]
    exact HasTy.letE (ih1 Γ1 Γ2 A hΓ) (ih2 (_ :: Γ1) Γ2 A (by simp [hΓ]))
  | fix dt ih =>
    intro Γ1 Γ2 A hΓ
    simp only [shift]
    exact HasTy.fix (ih Γ1 Γ2 A hΓ)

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
          simp [subst, hlt, hne]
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
  | letE dt du ih1 ih2 =>
    intro Γ1 Γ2 A s hΓ hs
    simp only [subst]
    exact HasTy.letE (ih1 Γ1 Γ2 A hΓ hs)
      (ih2 (_ :: Γ1) Γ2 A (by simp [hΓ]) (shift_typed hs [] (Γ1 ++ Γ2) _ rfl))
  | fix dt ih =>
    intro Γ1 Γ2 A s hΓ hs
    simp only [subst]
    exact HasTy.fix (ih Γ1 Γ2 A hΓ hs)

/-- 單一替換：A :: Γ ⊢ t : B 且 Γ ⊢ s : A，則 Γ ⊢ t[s] : B。 -/
theorem subst0 {Γ : Ctx} {A B : Ty} {t s : Tm} (d : HasTy (A :: Γ) t B) (e : HasTy Γ s A) :
    HasTy Γ (subst 0 s t) B :=
  subst_typed d [] Γ A rfl e

/-! ## 典型形式 -/

theorem canonical_arr {t : Tm} {A B : Ty} (hv : Value t) (d : HasTy [] t (.arr A B)) :
    ∃ A' b, t = .lam A' b := by
  cases hv with
  | unit => cases d
  | lam A' b => exact ⟨A', b, rfl⟩

/-! ## 型別安全 -/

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
  | letE dt du ih1 ih2 =>
    intro hΓ
    rcases ih1 hΓ with hv | ⟨t', h1⟩
    · exact Or.inr ⟨_, Step.letVal _ _ _ hv⟩
    · exact Or.inr ⟨_, Step.letCong _ _ h1⟩
  | fix dt ih =>
    intro hΓ
    rcases ih hΓ with hv | ⟨t', h1⟩
    · obtain ⟨A', b, rfl⟩ := canonical_arr hv (by subst hΓ; exact dt)
      exact Or.inr ⟨_, Step.fixStep _ (Value.lam A' b)⟩
    · exact Or.inr ⟨_, Step.fixCong h1⟩

theorem progress {t : Tm} {A : Ty} (d : HasTy [] t A) : Value t ∨ ∃ t', Step t t' :=
  progress_gen d rfl

/-- 保持性（Subject reduction）：歸約保持型別。 -/
theorem preservation {t t' : Tm} (s : Step t t') :
    ∀ {Γ : Ctx} {A : Ty}, HasTy Γ t A → HasTy Γ t' A := by
  induction s with
  | beta A' b v hv =>
    intro Γ A d
    cases d with
    | app dl dv => cases dl with | lam db => exact subst0 db dv
  | appL s ih =>
    intro Γ A d
    cases d with
    | app dt du => exact HasTy.app (ih dt) du
  | appR hv s ih =>
    intro Γ A d
    cases d with
    | app dt du => exact HasTy.app dt (ih du)
  | letVal A' t u hv =>
    intro Γ A d
    cases d with
    | letE dt du => exact subst0 du dt
  | letCong A' u s ih =>
    intro Γ A d
    cases d with
    | letE dt du => exact HasTy.letE (ih dt) du
  | fixStep v hv =>
    intro Γ A d
    cases d with
    | fix dt => exact HasTy.app dt (HasTy.fix dt)
  | fixCong s ih =>
    intro Γ A d
    cases d with
    | fix dt => exact HasTy.fix (ih dt)

/-! ## 示範：`let` -/

/-- `let x:unit = unit in unit`。 -/
def demoLet : Tm := .letE .unit .unit .unit

theorem demoLet_typed : HasTy [] demoLet .unit :=
  HasTy.letE HasTy.unit HasTy.unit

theorem demoLet_step : Step demoLet .unit :=
  Step.letVal .unit .unit .unit Value.unit

theorem demoLet_pres : HasTy [] .unit .unit :=
  preservation demoLet_step demoLet_typed

/-! ## 示範：良型但發散的項

`loop := fix (λx:unit. x)`。

型別：`λx:unit. x : unit → unit`，故 `fix` 得 `unit`。
歸約（call-by-value，參數必須先求值，因此不會回到自己，而是不斷長大）：
* `fix (λx.x) → (λx.x) (fix (λx.x))`（`fixStep`）
* `(λx.x) loop → (λx.x) ((λx.x) loop)`（`appR`：先化簡參數 `loop`）
* 依此類推，永不停止。
-/

def loop : Tm := .fix (.lam .unit (.var 0))

theorem loop_typed : HasTy [] loop .unit :=
  HasTy.fix (HasTy.lam (HasTy.var (by simp)))

/-- 第一步：`fix (λx.x) → (λx.x) (fix (λx.x))`。 -/
theorem loop_step1 :
    Step loop (.app (.lam .unit (.var 0)) loop) :=
  Step.fixStep (.lam .unit (.var 0)) (Value.lam _ _)

/-- 第二步：因為參數 `loop` 會再度展開，項只會越長越大。 -/
theorem loop_step2 :
    Step (.app (.lam .unit (.var 0)) loop)
      (.app (.lam .unit (.var 0)) (.app (.lam .unit (.var 0)) loop)) :=
  Step.appR (Value.lam _ _) loop_step1

/-- 跑一步後型別仍是 `unit`。 -/
theorem loop_pres1 : HasTy [] (.app (.lam .unit (.var 0)) loop) .unit :=
  preservation loop_step1 loop_typed

/-! ## 公理依賴 -/

#print axioms progress
#print axioms preservation

end StlcFix

end Ct
