/-!
# StlcData — 帶資料型別的簡單型別 λ 演算：型別安全

在 `Ct.Stlc`（只有 `unit` 與 `arr`）之上，加入：

* `bool` 與 `if-then-else`
* 積型別 `prod`（`pair` / `fst` / `snd`）
* 和型別 `sum`（`inl` / `inr` / `case`）

語意是 call-by-value 小步歸約 `Step`；型別判斷 `HasTy`。
證明 **型別安全**：

* `progress`：封閉良型項不是值就能再走一步
* `preservation`：歸約保持型別（Subject reduction）

替換與弱化引理（`shift_typed` / `subst_typed`）與 `Ct.Stlc` 同構，
只是多了資料型別的建構子。
-/

namespace Ct

namespace StlcData

/-! ## 型別與項 -/

inductive Ty where
  | unit
  | bool
  | arr (A B : Ty)
  | prod (A B : Ty)
  | sum (A B : Ty)
  deriving DecidableEq, Repr

inductive Tm where
  | var (i : Nat)
  | unit
  | tru
  | fls
  | lam (A : Ty) (t : Tm)
  | app (t u : Tm)
  | ite (c t e : Tm)
  | pair (t u : Tm)
  | fst (t : Tm)
  | snd (t : Tm)
  | inl (B : Ty) (t : Tm)
  | inr (A : Ty) (t : Tm)
  | caseE (s l r : Tm)
  deriving DecidableEq, Repr

abbrev Ctx := List Ty

/-! ## de Bruijn 的移位與替換（型別不受影響） -/

/-- 索引 ≥ c 的變數加一。 -/
def shift (c : Nat) : Tm → Tm
  | .var i => if i < c then .var i else .var (i + 1)
  | .unit => .unit
  | .tru => .tru
  | .fls => .fls
  | .lam A t => .lam A (shift (c + 1) t)
  | .app t u => .app (shift c t) (shift c u)
  | .ite c' t e => .ite (shift c c') (shift c t) (shift c e)
  | .pair t u => .pair (shift c t) (shift c u)
  | .fst t => .fst (shift c t)
  | .snd t => .snd (shift c t)
  | .inl B t => .inl B (shift c t)
  | .inr A t => .inr A (shift c t)
  | .caseE s l r => .caseE (shift c s) (shift c l) (shift c r)

/-- 把變數 k 換成 s；高於 k 的變數減一。 -/
def subst (k : Nat) (s : Tm) : Tm → Tm
  | .var i => if i == k then s else if i < k then .var i else .var (i - 1)
  | .unit => .unit
  | .tru => .tru
  | .fls => .fls
  | .lam A t => .lam A (subst (k + 1) (shift 0 s) t)
  | .app t u => .app (subst k s t) (subst k s u)
  | .ite c' t e => .ite (subst k s c') (subst k s t) (subst k s e)
  | .pair t u => .pair (subst k s t) (subst k s u)
  | .fst t => .fst (subst k s t)
  | .snd t => .snd (subst k s t)
  | .inl B t => .inl B (subst k s t)
  | .inr A t => .inr A (subst k s t)
  | .caseE s' l r => .caseE (subst k s s') (subst k s l) (subst k s r)

/-! ## 語意 -/

inductive Value : Tm → Prop
  | unit : Value .unit
  | tru : Value .tru
  | fls : Value .fls
  | lam (A : Ty) (t : Tm) : Value (.lam A t)
  | pair (t u : Tm) : Value t → Value u → Value (.pair t u)
  | inl (B : Ty) (t : Tm) : Value t → Value (.inl B t)
  | inr (A : Ty) (t : Tm) : Value t → Value (.inr A t)

/-- call-by-value 小步歸約。 -/
inductive Step : Tm → Tm → Prop
  | beta (A : Ty) (t v : Tm) : Value v → Step (.app (.lam A t) v) (subst 0 v t)
  | appL {t t' u : Tm} : Step t t' → Step (.app t u) (.app t' u)
  | appR {t u u' : Tm} : Value t → Step u u' → Step (.app t u) (.app t u')
  | iteTrue (t e : Tm) : Step (.ite .tru t e) t
  | iteFalse (t e : Tm) : Step (.ite .fls t e) e
  | iteCong {c c' : Tm} (t e : Tm) : Step c c' → Step (.ite c t e) (.ite c' t e)
  | pairL {t t' u : Tm} : Step t t' → Step (.pair t u) (.pair t' u)
  | pairR {t u u' : Tm} : Value t → Step u u' → Step (.pair t u) (.pair t u')
  | fstPair (t u : Tm) : Step (.fst (.pair t u)) t
  | sndPair (t u : Tm) : Step (.snd (.pair t u)) u
  | fstCong {t t' : Tm} : Step t t' → Step (.fst t) (.fst t')
  | sndCong {t t' : Tm} : Step t t' → Step (.snd t) (.snd t')
  | inlCong {B : Ty} {t t' : Tm} : Step t t' → Step (.inl B t) (.inl B t')
  | inrCong {A : Ty} {t t' : Tm} : Step t t' → Step (.inr A t) (.inr A t')
  | caseInl (B : Ty) (t l r : Tm) : Step (.caseE (.inl B t) l r) (.app l t)
  | caseInr (A : Ty) (t l r : Tm) : Step (.caseE (.inr A t) l r) (.app r t)
  | caseCong {s s' : Tm} (l r : Tm) : Step s s' → Step (.caseE s l r) (.caseE s' l r)

/-! ## 型別判斷 -/

inductive HasTy : Ctx → Tm → Ty → Prop
  | var {Γ : Ctx} {i : Nat} {A : Ty} : Γ[i]? = some A → HasTy Γ (.var i) A
  | unit {Γ : Ctx} : HasTy Γ .unit .unit
  | tru {Γ : Ctx} : HasTy Γ .tru .bool
  | fls {Γ : Ctx} : HasTy Γ .fls .bool
  | lam {Γ : Ctx} {A B : Ty} {t : Tm} : HasTy (A :: Γ) t B → HasTy Γ (.lam A t) (.arr A B)
  | app {Γ : Ctx} {t u : Tm} {A B : Ty} :
      HasTy Γ t (.arr A B) → HasTy Γ u A → HasTy Γ (.app t u) B
  | ite {Γ : Ctx} {c t e : Tm} {A : Ty} :
      HasTy Γ c .bool → HasTy Γ t A → HasTy Γ e A → HasTy Γ (.ite c t e) A
  | pair {Γ : Ctx} {t u : Tm} {A B : Ty} :
      HasTy Γ t A → HasTy Γ u B → HasTy Γ (.pair t u) (.prod A B)
  | fst {Γ : Ctx} {t : Tm} {A B : Ty} : HasTy Γ t (.prod A B) → HasTy Γ (.fst t) A
  | snd {Γ : Ctx} {t : Tm} {A B : Ty} : HasTy Γ t (.prod A B) → HasTy Γ (.snd t) B
  | inl {Γ : Ctx} {t : Tm} {A B : Ty} : HasTy Γ t A → HasTy Γ (.inl B t) (.sum A B)
  | inr {Γ : Ctx} {t : Tm} {A B : Ty} : HasTy Γ t B → HasTy Γ (.inr A t) (.sum A B)
  | caseE {Γ : Ctx} {s l r : Tm} {A B C : Ty} :
      HasTy Γ s (.sum A B) → HasTy Γ l (.arr A C) → HasTy Γ r (.arr B C) →
      HasTy Γ (.caseE s l r) C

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
  | tru => intro Γ1 Γ2 A hΓ; exact HasTy.tru
  | fls => intro Γ1 Γ2 A hΓ; exact HasTy.fls
  | lam d ih =>
    intro Γ1 Γ2 A hΓ
    simp only [shift]
    exact HasTy.lam (ih (_ :: Γ1) Γ2 A (by simp [hΓ]))
  | app d e ih1 ih2 =>
    intro Γ1 Γ2 A hΓ
    simp only [shift]
    exact HasTy.app (ih1 Γ1 Γ2 A hΓ) (ih2 Γ1 Γ2 A hΓ)
  | ite dc dt de ihc iht ihe =>
    intro Γ1 Γ2 A hΓ
    simp only [shift]
    exact HasTy.ite (ihc Γ1 Γ2 A hΓ) (iht Γ1 Γ2 A hΓ) (ihe Γ1 Γ2 A hΓ)
  | pair dt du iht ihu =>
    intro Γ1 Γ2 A hΓ
    simp only [shift]
    exact HasTy.pair (iht Γ1 Γ2 A hΓ) (ihu Γ1 Γ2 A hΓ)
  | fst dt ih =>
    intro Γ1 Γ2 A hΓ
    simp only [shift]
    exact HasTy.fst (ih Γ1 Γ2 A hΓ)
  | snd dt ih =>
    intro Γ1 Γ2 A hΓ
    simp only [shift]
    exact HasTy.snd (ih Γ1 Γ2 A hΓ)
  | inl dt ih =>
    intro Γ1 Γ2 A hΓ
    simp only [shift]
    exact HasTy.inl (ih Γ1 Γ2 A hΓ)
  | inr dt ih =>
    intro Γ1 Γ2 A hΓ
    simp only [shift]
    exact HasTy.inr (ih Γ1 Γ2 A hΓ)
  | caseE ds dl dr ihs ihl ihr =>
    intro Γ1 Γ2 A hΓ
    simp only [shift]
    exact HasTy.caseE (ihs Γ1 Γ2 A hΓ) (ihl Γ1 Γ2 A hΓ) (ihr Γ1 Γ2 A hΓ)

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
  | tru => intro Γ1 Γ2 A s hΓ hs; exact HasTy.tru
  | fls => intro Γ1 Γ2 A s hΓ hs; exact HasTy.fls
  | lam d ih =>
    intro Γ1 Γ2 A s hΓ hs
    simp only [subst]
    exact HasTy.lam (ih (_ :: Γ1) Γ2 A (by simp [hΓ]) (shift_typed hs [] (Γ1 ++ Γ2) _ rfl))
  | app d e ih1 ih2 =>
    intro Γ1 Γ2 A s hΓ hs
    simp only [subst]
    exact HasTy.app (ih1 Γ1 Γ2 A hΓ hs) (ih2 Γ1 Γ2 A hΓ hs)
  | ite dc dt de ihc iht ihe =>
    intro Γ1 Γ2 A s hΓ hs
    simp only [subst]
    exact HasTy.ite (ihc Γ1 Γ2 A hΓ hs) (iht Γ1 Γ2 A hΓ hs) (ihe Γ1 Γ2 A hΓ hs)
  | pair dt du iht ihu =>
    intro Γ1 Γ2 A s hΓ hs
    simp only [subst]
    exact HasTy.pair (iht Γ1 Γ2 A hΓ hs) (ihu Γ1 Γ2 A hΓ hs)
  | fst dt ih =>
    intro Γ1 Γ2 A s hΓ hs
    simp only [subst]
    exact HasTy.fst (ih Γ1 Γ2 A hΓ hs)
  | snd dt ih =>
    intro Γ1 Γ2 A s hΓ hs
    simp only [subst]
    exact HasTy.snd (ih Γ1 Γ2 A hΓ hs)
  | inl dt ih =>
    intro Γ1 Γ2 A s hΓ hs
    simp only [subst]
    exact HasTy.inl (ih Γ1 Γ2 A hΓ hs)
  | inr dt ih =>
    intro Γ1 Γ2 A s hΓ hs
    simp only [subst]
    exact HasTy.inr (ih Γ1 Γ2 A hΓ hs)
  | caseE ds dl dr ihs ihl ihr =>
    intro Γ1 Γ2 A s hΓ hs
    simp only [subst]
    exact HasTy.caseE (ihs Γ1 Γ2 A hΓ hs) (ihl Γ1 Γ2 A hΓ hs) (ihr Γ1 Γ2 A hΓ hs)

/-- 單一替換：A :: Γ ⊢ t : B 且 Γ ⊢ s : A，則 Γ ⊢ t[s] : B。 -/
theorem subst0 {Γ : Ctx} {A B : Ty} {t s : Tm} (d : HasTy (A :: Γ) t B) (e : HasTy Γ s A) :
    HasTy Γ (subst 0 s t) B :=
  subst_typed d [] Γ A rfl e

/-! ## 典型形式（canonical forms） -/

theorem canonical_arr {t : Tm} {A B : Ty} (hv : Value t) (d : HasTy [] t (.arr A B)) :
    ∃ A0 body, t = .lam A0 body := by
  cases hv with
  | unit => cases d
  | tru => cases d
  | fls => cases d
  | lam A0 body => exact ⟨A0, body, rfl⟩
  | pair _ _ => cases d
  | inl _ => cases d
  | inr _ => cases d

theorem canonical_bool {t : Tm} (hv : Value t) (d : HasTy [] t .bool) :
    t = .tru ∨ t = .fls := by
  cases hv with
  | unit => cases d
  | tru => exact Or.inl rfl
  | fls => exact Or.inr rfl
  | lam _ _ => cases d
  | pair _ _ => cases d
  | inl _ => cases d
  | inr _ => cases d

theorem canonical_prod {t : Tm} {A B : Ty} (hv : Value t) (d : HasTy [] t (.prod A B)) :
    ∃ t0 u0, t = .pair t0 u0 := by
  cases hv with
  | unit => cases d
  | tru => cases d
  | fls => cases d
  | lam _ _ => cases d
  | pair t0 u0 _ _ => exact ⟨t0, u0, rfl⟩
  | inl _ => cases d
  | inr _ => cases d

theorem canonical_sum {t : Tm} {A B : Ty} (hv : Value t) (d : HasTy [] t (.sum A B)) :
    (∃ B0 t0, t = .inl B0 t0) ∨ (∃ A0 t0, t = .inr A0 t0) := by
  cases hv with
  | unit => cases d
  | tru => cases d
  | fls => cases d
  | lam _ _ => cases d
  | pair _ _ => cases d
  | inl B0 t0 _ => exact Or.inl ⟨B0, t0, rfl⟩
  | inr A0 t0 _ => exact Or.inr ⟨A0, t0, rfl⟩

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
  | tru => intro _; exact Or.inl Value.tru
  | fls => intro _; exact Or.inl Value.fls
  | lam _ _ => intro _; exact Or.inl (Value.lam _ _)
  | app d e ih1 ih2 =>
    intro hΓ
    rcases ih1 hΓ with hv1 | ⟨t', h1⟩
    · rcases ih2 hΓ with hv2 | ⟨u', h2⟩
      · obtain ⟨A', b, rfl⟩ := canonical_arr hv1 (by subst hΓ; exact d)
        exact Or.inr ⟨_, Step.beta A' b _ hv2⟩
      · exact Or.inr ⟨_, Step.appR hv1 h2⟩
    · exact Or.inr ⟨_, Step.appL h1⟩
  | ite dc dt de ihc iht ihe =>
    intro hΓ
    rcases ihc hΓ with hv | ⟨c', h1⟩
    · obtain (rfl | rfl) := canonical_bool hv (by subst hΓ; exact dc)
      · exact Or.inr ⟨_, Step.iteTrue _ _⟩
      · exact Or.inr ⟨_, Step.iteFalse _ _⟩
    · exact Or.inr ⟨_, Step.iteCong _ _ h1⟩
  | pair dt du iht ihu =>
    intro hΓ
    rcases iht hΓ with hv1 | ⟨t', h1⟩
    · rcases ihu hΓ with hv2 | ⟨u', h2⟩
      · exact Or.inl (Value.pair _ _ hv1 hv2)
      · exact Or.inr ⟨_, Step.pairR hv1 h2⟩
    · exact Or.inr ⟨_, Step.pairL h1⟩
  | fst dt ih =>
    intro hΓ
    rcases ih hΓ with hv | ⟨t', h1⟩
    · obtain ⟨t0, u0, rfl⟩ := canonical_prod hv (by subst hΓ; exact dt)
      exact Or.inr ⟨_, Step.fstPair t0 u0⟩
    · exact Or.inr ⟨_, Step.fstCong h1⟩
  | snd dt ih =>
    intro hΓ
    rcases ih hΓ with hv | ⟨t', h1⟩
    · obtain ⟨t0, u0, rfl⟩ := canonical_prod hv (by subst hΓ; exact dt)
      exact Or.inr ⟨_, Step.sndPair t0 u0⟩
    · exact Or.inr ⟨_, Step.sndCong h1⟩
  | inl dt ih =>
    intro hΓ
    rcases ih hΓ with hv | ⟨t', h1⟩
    · exact Or.inl (Value.inl _ _ hv)
    · exact Or.inr ⟨_, Step.inlCong h1⟩
  | inr dt ih =>
    intro hΓ
    rcases ih hΓ with hv | ⟨t', h1⟩
    · exact Or.inl (Value.inr _ _ hv)
    · exact Or.inr ⟨_, Step.inrCong h1⟩
  | caseE ds dl dr ihs ihl ihr =>
    intro hΓ
    rcases ihs hΓ with hv | ⟨s', h1⟩
    · rcases canonical_sum hv (by subst hΓ; exact ds) with ⟨B0, t0, rfl⟩ | ⟨A0, t0, rfl⟩
      · exact Or.inr ⟨_, Step.caseInl B0 t0 _ _⟩
      · exact Or.inr ⟨_, Step.caseInr A0 t0 _ _⟩
    · exact Or.inr ⟨_, Step.caseCong _ _ h1⟩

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
  | iteTrue t e =>
    intro Γ A d
    cases d with
    | ite _ dt _ => exact dt
  | iteFalse t e =>
    intro Γ A d
    cases d with
    | ite _ _ de => exact de
  | iteCong t e s ih =>
    intro Γ A d
    cases d with
    | ite dc dt de => exact HasTy.ite (ih dc) dt de
  | pairL s ih =>
    intro Γ A d
    cases d with
    | pair dt du => exact HasTy.pair (ih dt) du
  | pairR hv s ih =>
    intro Γ A d
    cases d with
    | pair dt du => exact HasTy.pair dt (ih du)
  | fstPair t u =>
    intro Γ A d
    cases d with
    | fst dp => cases dp with | pair dt _ => exact dt
  | sndPair t u =>
    intro Γ A d
    cases d with
    | snd dp => cases dp with | pair _ du => exact du
  | fstCong s ih =>
    intro Γ A d
    cases d with
    | fst dp => exact HasTy.fst (ih dp)
  | sndCong s ih =>
    intro Γ A d
    cases d with
    | snd dp => exact HasTy.snd (ih dp)
  | inlCong s ih =>
    intro Γ A d
    cases d with
    | inl dt => exact HasTy.inl (ih dt)
  | inrCong s ih =>
    intro Γ A d
    cases d with
    | inr dt => exact HasTy.inr (ih dt)
  | caseInl B0 t l r =>
    intro Γ A d
    cases d with
    | caseE ds dl dr => cases ds with | inl dt => exact HasTy.app dl dt
  | caseInr A0 t l r =>
    intro Γ A d
    cases d with
    | caseE ds dl dr => cases ds with | inr dt => exact HasTy.app dr dt
  | caseCong l r s ih =>
    intro Γ A d
    cases d with
    | caseE ds dl dr => exact HasTy.caseE (ih ds) dl dr

/-! ## 示範 -/

/-- `if true then true else false` 是良型的 `bool`。 -/
def demoIte : Tm := .ite .tru .tru .fls

theorem demoIte_typed : HasTy [] demoIte .bool :=
  HasTy.ite HasTy.tru HasTy.tru HasTy.fls

/-- 上例走一步到 `true`。 -/
theorem demoIte_step : Step demoIte .tru :=
  Step.iteTrue _ _

/-- 保持性的實例：走一步後型別仍是 `bool`。 -/
theorem demoIte_pres : HasTy [] .tru .bool :=
  preservation demoIte_step demoIte_typed

/-- `fst (pair unit true)` 的型別是 `unit`。 -/
def demoFst : Tm := .fst (.pair .unit .tru)

theorem demoFst_typed : HasTy [] demoFst .unit :=
  HasTy.fst (HasTy.pair HasTy.unit HasTy.tru)

/-- 投影走一步到 `unit`。 -/
theorem demoFst_step : Step demoFst .unit :=
  Step.fstPair _ _

theorem demoFst_pres : HasTy [] .unit .unit :=
  preservation demoFst_step demoFst_typed

/-- 和型別的 `case`：`(case inl true of f | g) → f true`。 -/
def demoCase : Tm := .caseE (.inl .unit .tru) (.lam .bool .tru) (.lam .unit .fls)

theorem demoCase_typed : HasTy [] demoCase .bool :=
  HasTy.caseE
    (HasTy.inl (B := .unit) HasTy.tru)
    (HasTy.lam HasTy.tru)
    (HasTy.lam HasTy.fls)

/-- 走一步後變成 `(λx:bool. true) true`。 -/
theorem demoCase_step : Step demoCase (.app (.lam .bool .tru) .tru) :=
  Step.caseInl .unit .tru _ _

/-! ## 公理依賴 -/

#print axioms progress
#print axioms preservation

end StlcData

end Ct
