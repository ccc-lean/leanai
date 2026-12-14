/-!
# Curry–Howard 對應（命題邏輯，直覺主義）

- 命題 `Fm`：變數、⊤、⊥、∧、∨、→
- 證明（自然演繹）`Prv Γ A`：以 `Type` 定義，因此證明本身是資料
- 程式（簡單型別 λ 演算加上積、和、單位、空類型）`Tm`，以及型別判斷 `HasType Γ t A`
- 型別 = 命題：`Fm` 同時是命題也是型別

兩個函數構成對應：
- `extract : Prv Γ A → Tm`：證明 ↦ 程式（證明抽取）
- `erase : HasType Γ t A → Prv Γ A`：程式 ↦ 證明（型別抹除）
-/

namespace CH

inductive Fm where
  | var (n : Nat)
  | tt
  | ff
  | conj (A B : Fm)
  | disj (A B : Fm)
  | imp (A B : Fm)
  deriving DecidableEq, Repr, BEq

abbrev Ctx := List Fm

/-- 直覺主義自然演繹：`Prv Γ A` 是「在假設 Γ 下證明 A」的證明物件。 -/
inductive Prv : Ctx → Fm → Type where
  | ax (i : Nat) {Γ : Ctx} {A : Fm} (h : Γ[i]? = some A) : Prv Γ A
  | ttI {Γ : Ctx} : Prv Γ .tt
  | ffE {Γ : Ctx} {A : Fm} : Prv Γ .ff → Prv Γ A
  | conjI {Γ : Ctx} {A B : Fm} : Prv Γ A → Prv Γ B → Prv Γ (.conj A B)
  | conjE1 {Γ : Ctx} {A B : Fm} : Prv Γ (.conj A B) → Prv Γ A
  | conjE2 {Γ : Ctx} {A B : Fm} : Prv Γ (.conj A B) → Prv Γ B
  | disjI1 {Γ : Ctx} {A B : Fm} : Prv Γ A → Prv Γ (.disj A B)
  | disjI2 {Γ : Ctx} {A B : Fm} : Prv Γ B → Prv Γ (.disj A B)
  | disjE {Γ : Ctx} {A B C : Fm} :
      Prv Γ (.disj A B) → Prv (A :: Γ) C → Prv (B :: Γ) C → Prv Γ C
  | impI {Γ : Ctx} {A B : Fm} : Prv (A :: Γ) B → Prv Γ (.imp A B)
  | impE {Γ : Ctx} {A B : Fm} : Prv Γ (.imp A B) → Prv Γ A → Prv Γ B

/-- 程式（以 de Bruijn 索引表示變數）。 -/
inductive Tm where
  | var (i : Nat)
  | unit
  | abort (t : Tm)
  | pair (s t : Tm)
  | fst (t : Tm)
  | snd (t : Tm)
  | inl (t : Tm)
  | inr (t : Tm)
  | caseOf (s l r : Tm)
  | lam (t : Tm)
  | app (f a : Tm)
  deriving Repr, BEq

/-- 型別判斷 `Γ ⊢ t : A`。 -/
inductive HasType : Ctx → Tm → Fm → Type where
  | var {Γ : Ctx} {i : Nat} {A : Fm} (h : Γ[i]? = some A) : HasType Γ (.var i) A
  | unit {Γ : Ctx} : HasType Γ .unit .tt
  | abort {Γ : Ctx} {t : Tm} {A : Fm} : HasType Γ t .ff → HasType Γ (.abort t) A
  | pair {Γ : Ctx} {s t : Tm} {A B : Fm} :
      HasType Γ s A → HasType Γ t B → HasType Γ (.pair s t) (.conj A B)
  | fst {Γ : Ctx} {t : Tm} {A B : Fm} : HasType Γ t (.conj A B) → HasType Γ (.fst t) A
  | snd {Γ : Ctx} {t : Tm} {A B : Fm} : HasType Γ t (.conj A B) → HasType Γ (.snd t) B
  | inl {Γ : Ctx} {t : Tm} {A B : Fm} : HasType Γ t A → HasType Γ (.inl t) (.disj A B)
  | inr {Γ : Ctx} {t : Tm} {A B : Fm} : HasType Γ t B → HasType Γ (.inr t) (.disj A B)
  | caseOf {Γ : Ctx} {s l r : Tm} {A B C : Fm} :
      HasType Γ s (.disj A B) → HasType (A :: Γ) l C → HasType (B :: Γ) r C →
      HasType Γ (.caseOf s l r) C
  | lam {Γ : Ctx} {t : Tm} {A B : Fm} : HasType (A :: Γ) t B → HasType Γ (.lam t) (.imp A B)
  | app {Γ : Ctx} {f a : Tm} {A B : Fm} :
      HasType Γ f (.imp A B) → HasType Γ a A → HasType Γ (.app f a) B

/-- 證明抽取：證明 ↦ 程式。 -/
def extract : {Γ : Ctx} → {A : Fm} → Prv Γ A → Tm
  | _, _, .ax i _ => .var i
  | _, _, .ttI => .unit
  | _, _, .ffE p => .abort (extract p)
  | _, _, .conjI p q => .pair (extract p) (extract q)
  | _, _, .conjE1 p => .fst (extract p)
  | _, _, .conjE2 p => .snd (extract p)
  | _, _, .disjI1 p => .inl (extract p)
  | _, _, .disjI2 p => .inr (extract p)
  | _, _, .disjE p q r => .caseOf (extract p) (extract q) (extract r)
  | _, _, .impI p => .lam (extract p)
  | _, _, .impE p q => .app (extract p) (extract q)

/-- 抽取的程式型別正確（證明 ⇒ 型別正確的程式）。 -/
def extract_typed : {Γ : Ctx} → {A : Fm} → (p : Prv Γ A) → HasType Γ (extract p) A
  | _, _, .ax _ h => .var h
  | _, _, .ttI => .unit
  | _, _, .ffE p => .abort (extract_typed p)
  | _, _, .conjI p q => .pair (extract_typed p) (extract_typed q)
  | _, _, .conjE1 p => .fst (extract_typed p)
  | _, _, .conjE2 p => .snd (extract_typed p)
  | _, _, .disjI1 p => .inl (extract_typed p)
  | _, _, .disjI2 p => .inr (extract_typed p)
  | _, _, .disjE p q r => .caseOf (extract_typed p) (extract_typed q) (extract_typed r)
  | _, _, .impI p => .lam (extract_typed p)
  | _, _, .impE p q => .app (extract_typed p) (extract_typed q)

/-- 型別抹除：型別正確的程式 ↦ 證明。 -/
def erase : {Γ : Ctx} → {t : Tm} → {A : Fm} → HasType Γ t A → Prv Γ A
  | _, _, _, .var h => .ax _ h
  | _, _, _, .unit => .ttI
  | _, _, _, .abort d => .ffE (erase d)
  | _, _, _, .pair d e => .conjI (erase d) (erase e)
  | _, _, _, .fst d => .conjE1 (erase d)
  | _, _, _, .snd d => .conjE2 (erase d)
  | _, _, _, .inl d => .disjI1 (erase d)
  | _, _, _, .inr d => .disjI2 (erase d)
  | _, _, _, .caseOf d l r => .disjE (erase d) (erase l) (erase r)
  | _, _, _, .lam d => .impI (erase d)
  | _, _, _, .app d e => .impE (erase d) (erase e)

/-- 對應的兩個方向互為逆（在證明物件層級上：抹除後再抽取，得回原程式）。 -/
theorem extract_erase : {Γ : Ctx} → {t : Tm} → {A : Fm} → (d : HasType Γ t A) →
    extract (erase d) = t
  | _, _, _, .var _ => rfl
  | _, _, _, .unit => rfl
  | _, _, _, .abort d => congrArg Tm.abort (extract_erase d)
  | _, _, _, .pair d e => by
      simp only [erase, extract, extract_erase d, extract_erase e]
  | _, _, _, .fst d => congrArg Tm.fst (extract_erase d)
  | _, _, _, .snd d => congrArg Tm.snd (extract_erase d)
  | _, _, _, .inl d => congrArg Tm.inl (extract_erase d)
  | _, _, _, .inr d => congrArg Tm.inr (extract_erase d)
  | _, _, _, .caseOf d l r => by
      simp only [erase, extract, extract_erase d, extract_erase l, extract_erase r]
  | _, _, _, .lam d => congrArg Tm.lam (extract_erase d)
  | _, _, _, .app d e => by
      simp only [erase, extract, extract_erase d, extract_erase e]

/-- 命題層級的對應：可證 ⇔ 存在型別正確的居住者。 -/
theorem curry_howard (Γ : Ctx) (A : Fm) :
    Nonempty (Prv Γ A) ↔ ∃ t : Tm, Nonempty (HasType Γ t A) :=
  ⟨fun ⟨p⟩ => ⟨extract p, ⟨extract_typed p⟩⟩,
   fun ⟨_, ⟨d⟩⟩ => ⟨erase d⟩⟩

end CH
