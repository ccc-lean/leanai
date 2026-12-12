/-!
# 有限狀態機 (Finite State Machine, DFA)

仿照 `finiteStateMachine/finiteStateMachine.py`：
狀態機由「起始狀態、接受狀態集合、轉移表」構成，
從起始狀態逐一讀入輸入符號做轉移，讀完後落在接受狀態才算接受；
途中任何一步沒有對應的轉移就立刻拒絕。
-/

namespace Ct

/-- 有限狀態機（確定性）：`α` 是輸入符號的型別（例如 `Char`）。 -/
structure Fsm (α : Type) where
  /-- 起始狀態 -/
  start : String
  /-- 接受狀態集合 -/
  finals : List String
  /-- 轉移表：`(狀態, 輸入符號) → 新狀態` -/
  actionMap : List ((String × α) × String)
  deriving Repr

namespace Fsm

variable {α : Type} [BEq α]

/-- 單步轉移：在狀態 `state` 讀入符號 `a` 後的新狀態。 -/
def step (m : Fsm α) (state : String) (a : α) : Option String :=
  m.actionMap.lookup (state, a)

/-- 從狀態 `state` 開始讀完 `s` 後的狀態（任何一步沒有轉移就是 `none`）。 -/
def runFrom (m : Fsm α) (state : String) : List α → Option String
  | [] => some state
  | a :: s =>
    match m.step state a with
    | none => none
    | some q => m.runFrom q s

/-- 是否接受輸入 `s`。 -/
def accept (m : Fsm α) (s : List α) : Bool :=
  match m.runFrom m.start s with
  | some q => m.finals.contains q
  | none => false

end Fsm

/-! ## 範例（對應 Python 版的三個機器） -/

/-- 例 1（even0.py）：偶數個 0 的 0/1 字串。
    參考 https://zh.wikipedia.org/wiki/有限狀態機#/media/File:DFAexample.svg -/
def even0 : Fsm Char := { start := "s1", finals := ["s1"], actionMap := [
  (("s1", '0'), "s2"), (("s1", '1'), "s1"),
  (("s2", '0'), "s1"), (("s2", '1'), "s2")] }

/-- 例 2（an.py）：語言 a*（任意多個 a，含空字串）。 -/
def an : Fsm Char := { start := "s0", finals := ["s0"], actionMap := [
  (("s0", 'a'), "s0")] }

/-- 例 3（anbm.py）：語言 a*b*（先任意多個 a，再任意多個 b）。 -/
def anbm : Fsm Char := { start := "s1", finals := ["s2"], actionMap := [
  (("s1", 'a'), "s1"), (("s1", 'b'), "s2"), (("s2", 'b'), "s2")] }

#eval even0.accept "010".toList      -- true
#eval even0.accept "101".toList      -- false
#eval even0.accept "10100".toList    -- true
#eval even0.accept "1010010".toList  -- false
#eval an.accept "aaa".toList         -- true
#eval an.accept "aab".toList         -- false
#eval an.accept "aaaaaaa".toList     -- true
#eval anbm.accept "a".toList         -- false
#eval anbm.accept "aab".toList       -- true
#eval anbm.accept "aabaa".toList     -- false
#eval anbm.accept "aabbb".toList     -- true

end Ct
