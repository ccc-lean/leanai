/-!
# Temporal — 狀態轉移系統與線性時間邏輯（LTL）
-/

namespace Ct

namespace Temporal
/-!
# 狀態轉移系統與線性時序邏輯（LTL）

- `Kripke S`：初始狀態述詞與轉移關係
- `Reach`：從初始狀態可達
- `LTL S`：以狀態述詞為原子的 LTL 公式；`Sat tr i f`：在路徑 tr 的第 i 步滿足 f
- `sat_always`：`G f` 在第 i 步成立 ⇔ 之後每一步 f 都成立
- `invariant_holds`：歸納不變式在所有路徑上成立
- `mutex_safe`：兩個行程的互斥協定滿足安全性
-/


structure Kripke (S : Type) where
  init : S → Prop
  rel : S → S → Prop

/-- 從初始狀態可達的狀態。 -/
inductive Reach {S : Type} (K : Kripke S) : S → Prop
  | init {s : S} : K.init s → Reach K s
  | step {s t : S} : Reach K s → K.rel s t → Reach K t

/-- 路徑：每一步都是合法轉移。 -/
def IsPath {S : Type} (K : Kripke S) (tr : Nat → S) : Prop :=
  ∀ n, K.rel (tr n) (tr (n + 1))

inductive LTL (S : Type) : Type
  | atom (p : S → Prop)
  | tt
  | ff
  | not (f : LTL S)
  | and (f g : LTL S)
  | or (f g : LTL S)
  | next (f : LTL S)
  | until (f g : LTL S)

namespace LTL

variable {S : Type}

/-- 在路徑 tr 的第 i 步滿足 f。 -/
def Sat : (Nat → S) → Nat → LTL S → Prop
  | tr, i, .atom p => p (tr i)
  | _, _, .tt => True
  | _, _, .ff => False
  | tr, i, .not f => ¬ Sat tr i f
  | tr, i, .and f g => Sat tr i f ∧ Sat tr i g
  | tr, i, .or f g => Sat tr i f ∨ Sat tr i g
  | tr, i, .next f => Sat tr (i + 1) f
  | tr, i, .until f g => ∃ j, Sat tr (i + j) g ∧ ∀ k, k < j → Sat tr (i + k) f

/-- F f：未來某一步 f 成立。 -/
def eventually (f : LTL S) : LTL S := .until .tt f

/-- G f：未來所有步 f 都成立。 -/
def always (f : LTL S) : LTL S := .not (eventually (.not f))

/-- G f 成立 ⇔ 從第 i 步起每一步 f 都成立。 -/
theorem sat_always (tr : Nat → S) (i : Nat) (f : LTL S) :
    Sat tr i (always f) ↔ ∀ j, Sat tr (i + j) f := by
  constructor
  · intro h j
    apply Classical.byContradiction
    intro hn
    exact h ⟨j, hn, fun _ _ => trivial⟩
  · intro h
    show ¬ ∃ j, Sat tr (i + j) (.not f) ∧ ∀ k, k < j → Sat tr (i + k) .tt
    rintro ⟨j, hj, _⟩
    exact hj (h j)

end LTL

open LTL

/-- 歸納不變式：初始成立，且每一步保持。則所有路徑上的每個狀態都滿足它。 -/
theorem invariant_holds {S : Type} (K : Kripke S) (inv : S → Prop)
    (hinit : ∀ s, K.init s → inv s)
    (hstep : ∀ s t, inv s → K.rel s t → inv t)
    (tr : Nat → S) (hpath : IsPath K tr) (h0 : K.init (tr 0)) :
    ∀ j, inv (tr j) := by
  intro j
  induction j with
  | zero => exact hinit _ h0
  | succ j ih => exact hstep _ _ ih (hpath j)

/-- 不變式 ⇒ 所有路徑上 G inv 成立。 -/
theorem safety_of_invariant {S : Type} (K : Kripke S) (inv : S → Prop)
    (hinit : ∀ s, K.init s → inv s)
    (hstep : ∀ s t, inv s → K.rel s t → inv t)
    (tr : Nat → S) (hpath : IsPath K tr) (h0 : K.init (tr 0)) :
    Sat tr 0 (always (.atom inv)) := by
  rw [sat_always]
  intro j
  simp only [Nat.zero_add]
  exact invariant_holds K inv hinit hstep tr hpath h0 j

/-! ## 例子：兩個行程的互斥協定 -/

inductive Pc where
  | idle
  | wait
  | crit
  deriving DecidableEq, Repr

structure MState where
  p1 : Pc
  p2 : Pc
  lock : Bool
  deriving DecidableEq, Repr

/-- 行程 1 的轉移。 -/
inductive Move1 : MState → MState → Prop
  | attempt (s : MState) : s.p1 = .idle → Move1 s { s with p1 := .wait }
  | enter (s : MState) : s.p1 = .wait → s.lock = false → Move1 s { s with p1 := .crit, lock := true }
  | leave (s : MState) : s.p1 = .crit → Move1 s { s with p1 := .idle, lock := false }

/-- 行程 2 的轉移。 -/
inductive Move2 : MState → MState → Prop
  | attempt (s : MState) : s.p2 = .idle → Move2 s { s with p2 := .wait }
  | enter (s : MState) : s.p2 = .wait → s.lock = false → Move2 s { s with p2 := .crit, lock := true }
  | leave (s : MState) : s.p2 = .crit → Move2 s { s with p2 := .idle, lock := false }

def mutex : Kripke MState :=
  { init := fun s => s.p1 = .idle ∧ s.p2 = .idle ∧ s.lock = false
    rel := fun s t => Move1 s t ∨ Move2 s t }

/-- 不變式：不會同時在臨界區；只要有行程在臨界區，鎖就是真。 -/
def mutexInv (s : MState) : Prop :=
  ¬ (s.p1 = .crit ∧ s.p2 = .crit) ∧ ((s.p1 = .crit ∨ s.p2 = .crit) → s.lock = true)

theorem mutex_inv_init (s : MState) (h : mutex.init s) : mutexInv s := by
  obtain ⟨h1, h2, h3⟩ := h
  unfold mutexInv
  constructor
  · rintro ⟨a, _⟩
    simp_all
  · rintro (a | a) <;> simp_all

theorem mutex_inv_step (s t : MState) (hs : mutexInv s) (ht : mutex.rel s t) : mutexInv t := by
  obtain ⟨hne, hlock⟩ := hs
  unfold mutexInv
  rcases ht with h | h <;> cases h <;> simp_all

/-- 互斥協定滿足安全性：所有執行路徑上，兩個行程不會同時在臨界區。 -/
theorem mutex_safe (tr : Nat → MState) (hpath : IsPath mutex tr) (h0 : mutex.init (tr 0)) :
    Sat tr 0 (always (.atom (fun s => ¬ (s.p1 = .crit ∧ s.p2 = .crit)))) := by
  have key : ∀ j, mutexInv (tr j) :=
    invariant_holds mutex mutexInv (fun s h => mutex_inv_init s h)
      (fun s t hs ht => mutex_inv_step s t hs ht) tr hpath h0
  rw [sat_always]
  intro j
  simp only [Nat.zero_add]
  exact (key j).1


end Temporal

end Ct
