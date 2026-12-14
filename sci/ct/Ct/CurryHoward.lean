/-!
# CurryHoward — Curry–Howard 對應（命題邏輯，直覺主義）

單檔合併版（原 sci/ct/curryhoward/CH/ 五個檔案：Core / Eval / Demo / SR / SRDemo）。

- 命題 `Fm`：變數、⊤、⊥、∧、∨、→
- 證明（自然演繹）`Prv Γ A`：以 `Type` 定義，證明本身是資料
- 程式：de Bruijn λ 項 `Tm` + 型別判斷 `HasType`
- `extract` / `erase`：證明 ↦ 程式、程式 ↦ 證明（互逆）
- `curry_howard`：可證 ⇔ 存在型別正確的居住者
- `eval`：大步語意（燃料）；示範：swap/orComm 程式執行
- `Step` 化簡關係與 `subject_reduction` 定理

公理說明：`subject_reduction` 依賴 propext、Classical.choice、Quot.sound
（subst_gen 中的 simp 引入）；命題與證明結構本身是構造性的。
量詞（∀ ↔ Π、∃ ↔ Σ）尚未納入。
-/

namespace CH

/-! ===== 來源：CH/Core.lean ===== -/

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

/-! ===== 來源：CH/Eval.lean ===== -/

/-!
# 程式的執行語意與示範

求值器以燃料限制遞迴深度。範例：從證明 A ∧ B → B ∧ A 抽取程式，並執行它。
-/


inductive Val where
  | unit
  | pair (a b : Val)
  | inl (a : Val)
  | inr (a : Val)
  | clo (body : Tm) (env : List Val)
  deriving Repr, BEq

def fstV : Val → Option Val
  | .pair a _ => some a
  | _ => none

def sndV : Val → Option Val
  | .pair _ b => some b
  | _ => none

/-- 大步語意求值（燃料 n）。環境以 de Bruijn 索引存取。 -/
def eval : Nat → List Val → Tm → Option Val
  | 0, _, _ => none
  | n + 1, env, t =>
    match t with
    | .var i => env[i]?
    | .unit => some .unit
    | .abort _ => none
    | .pair s u => (eval n env s).bind (fun a => (eval n env u).map (fun b => .pair a b))
    | .fst u => (eval n env u).bind fstV
    | .snd u => (eval n env u).bind sndV
    | .inl u => (eval n env u).map .inl
    | .inr u => (eval n env u).map .inr
    | .caseOf s l r =>
      (eval n env s).bind (fun v =>
        match v with
        | .inl a => eval n (a :: env) l
        | .inr b => eval n (b :: env) r
        | _ => none)
    | .lam u => some (.clo u env)
    | .app f a =>
      (eval n env f).bind (fun fv =>
        (eval n env a).bind (fun av =>
          match fv with
          | .clo body cenv => eval n (av :: cenv) body
          | _ => none))

/-- 從證明 A ∧ B → B ∧ A 抽取出的程式（自動產生，不是手寫）。 -/
def swapProof : Prv [] (.imp (.conj (.var 0) (.var 1)) (.conj (.var 1) (.var 0))) :=
  .impI (.conjI (.conjE2 (.ax 0 rfl)) (.conjE1 (.ax 0 rfl)))

def swapTerm : Tm := extract swapProof

#eval swapTerm
-- 型別正確性由定理 extract_typed 保證
#eval eval 100 [] (.app swapTerm (.pair (.unit) (.inl .unit)))

-- 驗證：抽取的程式交換數對的兩個分量
#guard eval 100 [] (.app swapTerm (.pair .unit (.inl .unit))) == some (.pair (.inl .unit) .unit)

-- 排中律的直覺主義版本沒有居住者：A ∨ ¬A 無法由空假設證明，這裡只示範 ∨ 的消去
def orComm : Prv [] (.imp (.disj (.var 0) (.var 1)) (.disj (.var 1) (.var 0))) :=
  .impI (.disjE (.ax 0 rfl)
    (.disjI2 (.ax 0 rfl))
    (.disjI1 (.ax 0 rfl)))

#eval extract orComm
#guard eval 100 [] (.app (extract orComm) (.inl .unit)) == some (.inr .unit)
#guard eval 100 [] (.app (extract orComm) (.inr .unit)) == some (.inl .unit)

/-! ===== 來源：CH/Demo.lean ===== -/

/-!
# Lean 原生的 Curry–Howard 示範

Lean 的 `Prop` 是命題，`Type` 是資料。證明屬於 `Prop` 時無法計算；
用 `Type`（如 `×`、`⊕`、`Σ`）表示的命題則可以執行。
-/

-- 證明就是程式：A ∧ B → B ∧ A 的證明本身可以當成函數
theorem swapP (A B : Prop) (h : A ∧ B) : B ∧ A := ⟨h.2, h.1⟩
#print axioms swapP

-- 同一個構造在 Type 層級可以執行
def swapT (A B : Type) : A × B → B × A := fun p => (p.2, p.1)
#eval swapT Nat String (1, "a")

-- ∧ 對應積、∨ 對應和（Sum 可計算，Or 是 Prop 不可計算）
def orSwapT (A B : Type) : A ⊕ B → B ⊕ A
  | .inl a => .inr a
  | .inr b => .inl b
#eval orSwapT Nat String (.inl 3)

-- 存在量詞：Prop 層級的 ∃ 不能抽出見證（不能消去到 Type），
-- Type 層級的 Σ 則可以：第二個分量 Fin (n+1) 是資料，可以計算。
def witness : Σ n : Nat, Fin (n + 1) := ⟨2, 1⟩
#eval witness.1
#eval witness.2

-- 古典證明依賴額外公理
theorem em' (A : Prop) : A ∨ ¬A := Classical.em A
#print axioms em'

-- 直覺主義證明沒有依賴公理
theorem curryP (A B C : Prop) : (A ∧ B → C) → (A → B → C) :=
  fun f a b => f ⟨a, b⟩
#print axioms curryP

/-! ===== 來源：CH/SR.lean ===== -/

/-!
# Subject reduction（型別保持）

- 項的 de Bruijn 弱化 `liftT`、替換 `substT`
- 型別判斷的弱化引理 `weak` 與替換引理 `subst_gen`
- 化簡關係 `Step`（β 規則與同餘規則）
- 定理 `subject_reduction`：`t ⟶ t'` 且 `Γ ⊢ t : A` 則 `Γ ⊢ t' : A`
-/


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

/-! ===== 來源：CH/SRDemo.lean ===== -/

/-!
# Subject reduction 的具體示範

X = tt ∧ (tt ∨ tt)，Y = (tt ∨ tt) ∧ tt。
函數 λp. (snd p, fst p) 的型別為 X → Y。把它套用到 (unit, inl unit)，
每一步化簡後都用 subject_reduction 確認型別仍是 Y。
-/


open Fm Tm

def X : Fm := conj tt (disj tt tt)
def Y : Fm := conj (disj tt tt) tt

def swapLam : Tm := lam (pair (snd (var 0)) (fst (var 0)))
def arg : Tm := pair unit (inl unit)

-- 函數的型別判斷
def ex_fun : HasType [] swapLam (imp X Y) :=
  .lam (.pair (.snd (.var rfl)) (.fst (.var rfl)))

-- 引數的型別判斷
def ex_arg : HasType [] arg X :=
  .pair .unit (.inl .unit)

-- 應用的型別判斷
def ex_app : HasType [] (app swapLam arg) Y := .app ex_fun ex_arg

-- 第一步：β 化簡（替換後得到 pair (snd arg) (fst arg)）
def step1 : Step (app swapLam arg) (pair (snd arg) (fst arg)) := Step.beta _ _

-- 第二步：第一個分量的 snd 化簡為 inl unit
def step2 : Step (pair (snd arg) (fst arg)) (pair (inl unit) (fst arg)) :=
  Step.cPairL _ (Step.sndβ _ _)

-- 第三步：第二個分量的 fst 化簡為 unit
def step3 : Step (pair (inl unit) (fst arg)) (pair (inl unit) unit) :=
  Step.cPairR _ (Step.fstβ _ _)

-- 每一步之後，型別仍是 Y（由 subject reduction 保證）
def t1 : HasType [] (pair (snd arg) (fst arg)) Y := subject_reduction step1 ex_app
def t2 : HasType [] (pair (inl unit) (fst arg)) Y := subject_reduction step2 t1
def t3 : HasType [] (pair (inl unit) unit) Y := subject_reduction step3 t2

#print axioms subject_reduction
#print axioms t3

end CH
