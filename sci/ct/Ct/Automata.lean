/-!
# 有限自動機：DFA、NFA 與子集構造

- `DFA α σ`：字母表 α、狀態型別 σ、起始狀態、轉移、接受判斷
- `NFA α`：狀態為自然數，轉移回傳後繼狀態列表
- `NFA.Reach`：路徑關係（獨立於演算法的 NFA 語意）
- `NFA.Lang`：NFA 的語言（存在從起始狀態到接受狀態的路徑）
- `NFA.toDFA`：子集構造
- 定理 `NFA.toDFA_accepts_iff`：子集構造的 DFA 接受 w ⇔ w ∈ NFA.Lang
-/

namespace Ct

structure DFA (α σ : Type) where
  start : σ
  step : σ → α → σ
  accept : σ → Bool

namespace DFA

def run {α σ : Type} (M : DFA α σ) : σ → List α → σ
  | s, [] => s
  | s, a :: w => M.run (M.step s a) w

def accepts {α σ : Type} (M : DFA α σ) (w : List α) : Bool :=
  M.accept (M.run M.start w)

end DFA

structure NFA (α : Type) where
  start : List Nat
  step : Nat → α → List Nat
  final : Nat → Bool

namespace NFA

variable {α : Type}

/-- 路徑關係：從狀態 q 沿輸入 w 可以走到狀態 t。 -/
inductive Reach (N : NFA α) : Nat → List α → Nat → Prop
  | nil (q : Nat) : Reach N q [] q
  | cons (q r : Nat) (a : α) (w : List α) (t : Nat) :
      r ∈ N.step q a → Reach N r w t → Reach N q (a :: w) t

/-- NFA 的語言（以路徑定義，獨立於任何演算法）。 -/
def Lang (N : NFA α) (w : List α) : Prop :=
  ∃ q ∈ N.start, ∃ f, N.final f = true ∧ N.Reach q w f

/-- 一步轉移（去重的狀態集合）。 -/
def stepSet (N : NFA α) (S : List Nat) (a : α) : List Nat :=
  (S.flatMap (fun p => N.step p a)).eraseDups

def runSet (N : NFA α) : List Nat → List α → List Nat
  | S, [] => S
  | S, a :: w => N.runSet (N.stepSet S a) w

/-- 子集構造：DFA 的狀態是 NFA 狀態的集合（去重列表）。 -/
def toDFA (N : NFA α) : DFA α (List Nat) :=
  { start := N.start.eraseDups
    step := fun S a => N.stepSet S a
    accept := fun S => S.any N.final }

/-! ## 正確性證明 -/

theorem mem_stepSet (N : NFA α) (S : List Nat) (a : α) (q : Nat) :
    q ∈ N.stepSet S a ↔ ∃ p ∈ S, q ∈ N.step p a := by
  unfold stepSet
  rw [List.mem_eraseDups, List.mem_flatMap]

/-- 執行後的狀態集合 = 所有從 S 出發、沿 w 可達的狀態。 -/
theorem runSet_spec (N : NFA α) (w : List α) :
    ∀ (S : List Nat) (q : Nat), q ∈ N.runSet S w ↔ ∃ p ∈ S, N.Reach p w q := by
  induction w with
  | nil =>
    intro S q
    constructor
    · intro h; exact ⟨q, h, Reach.nil q⟩
    · rintro ⟨p, hp, hr⟩
      cases hr
      exact hp
  | cons a w ih =>
    intro S q
    show q ∈ N.runSet (N.stepSet S a) w ↔ _
    rw [ih]
    constructor
    · rintro ⟨r, hr, hreach⟩
      obtain ⟨p, hp, hpr⟩ := (mem_stepSet N S a r).1 hr
      exact ⟨p, hp, Reach.cons p r a w q hpr hreach⟩
    · rintro ⟨p, hp, hreach⟩
      rcases hreach with _ | ⟨_, r, _, _, _, hpr, hrw⟩
      exact ⟨r, (mem_stepSet N S a r).2 ⟨p, hp, hpr⟩, hrw⟩

/-- 定理：子集構造的 DFA 接受 w ⇔ w 屬於 NFA 的語言（路徑語意）。 -/
theorem toDFA_accepts_iff (N : NFA α) (w : List α) :
    N.toDFA.accepts w = true ↔ N.Lang w := by
  have hrun : N.toDFA.run N.toDFA.start w = N.runSet N.start.eraseDups w := by
    have gen : ∀ (S : List Nat), N.toDFA.run S w = N.runSet S w := by
      induction w with
      | nil => intro S; rfl
      | cons a w ih => intro S; exact ih (N.stepSet S a)
    exact gen _
  unfold DFA.accepts
  rw [hrun]
  show (N.runSet N.start.eraseDups w).any N.final = true ↔ N.Lang w
  rw [List.any_eq_true]
  constructor
  · rintro ⟨f, hf, hfin⟩
    obtain ⟨p, hp, hr⟩ := (runSet_spec N w _ f).1 hf
    exact ⟨p, List.mem_eraseDups.1 hp, f, hfin, hr⟩
  · rintro ⟨p, hp, f, hfin, hr⟩
    exact ⟨f, (runSet_spec N w _ f).2 ⟨p, List.mem_eraseDups.2 hp, hr⟩, hfin⟩

end NFA

end Ct
