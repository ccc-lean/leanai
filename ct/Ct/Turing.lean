/-!
# 圖靈機 (Turing Machine)

仿照 `turingMachine/TuringMachine.py`：
磁帶是一排格子（輸入之外皆為空白 `_`），讀寫頭從第 0 格開始，
依「(狀態, 讀入符號) → (新狀態, 寫出符號, 移動方向)」動作表運作；
進入接受狀態就接受，進入拒絕狀態（或沒有對應動作）就拒絕。

Python 版不停機時會跑不完；Lean 版用 `fuel` 限制步數，
超過時回傳 `none` 表示「未能判定」。
-/

namespace Ct

/-- 讀寫頭移動方向：左移、右移、不動（Python 版的 `L`、`R`、`-`）。 -/
inductive Move where
  | left | right | stay
  deriving Repr, BEq

instance : ToString Move where
  toString
    | .left => "L"
    | .right => "R"
    | .stay => "-"

/-- 圖靈機：`actionMap` 是動作表
    `(狀態, 讀入符號) → (新狀態, 寫出符號, 移動方向)`。 -/
structure TM where
  /-- 狀態集合 -/
  states : List String
  /-- 輸入符號集 -/
  ichars : List Char
  /-- 磁帶（含寫出）符號集 -/
  ochars : List Char
  /-- 動作表 -/
  actionMap : List ((String × Char) × (String × Char × Move))
  /-- 起始狀態 -/
  start : String
  /-- 接受狀態集合 -/
  accepts : List String
  /-- 拒絕狀態集合 -/
  rejects : List String
  deriving Repr

/-- 空白符號 -/
def TM.blank : Char := '_'

/-- 讀取第 `i` 格（超出磁帶範圍視為空白）。 -/
def TM.tapeGet (tape : Array Char) (i : Nat) : Char :=
  if h : i < tape.size then tape[i] else TM.blank

/-- 寫入第 `i` 格（必要時把磁帶補長到第 `i` 格）。 -/
def TM.tapeSet (tape : Array Char) (i : Nat) (c : Char) : Array Char :=
  if h : i < tape.size then tape.set i c
  else
    (tape ++ Array.replicate (i + 1 - tape.size) TM.blank).set i c
      (by simp only [Array.size_append, Array.size_replicate]; omega)

/-- 執行圖靈機：回傳 `some true`（接受）、`some false`（拒絕），
    或 `none`（超過 `fuel` 步仍不停機）。 -/
def TM.run (m : TM) (input : String) (fuel : Nat := 100000) : Option Bool :=
  go fuel m.start (input.toList.toArray) 0
where
  go : Nat → String → Array Char → Nat → Option Bool
    | 0, _, _, _ => none
    | k + 1, state, tape, i =>
      if m.accepts.contains state then some true
      else if m.rejects.contains state then some false
      else
        match m.actionMap.lookup (state, TM.tapeGet tape i) with
        -- 沒有對應動作：不接受（同 Python 版行為）
        | none => some false
        | some (state', ochar, move) =>
          let tape' := TM.tapeSet tape i ochar
          let i' := match move with
            | .left => if i > 0 then i - 1 else 0 -- 不能越過磁帶開頭
            | .right => i + 1
            | .stay => i
          go k state' tape' i'

/-! ## 範例（對應 TuringMachine.py）

    認識語言 L = {aⁿbⁿcⁿ | n ≥ 1} 的圖靈機。
    參考 https://www.cs.odu.edu/~zeil/cs390/latest/Public/turing-jflap/index.html -/
def tmAnbncn : TM := {
  states := ["0", "1", "2", "3", "4", "5"],
  ichars := ['a', 'b', 'c'],
  ochars := ['a', 'b', 'c', 'X', '_'],
  actionMap := [
    (("0", 'a'), ("1", '_', .right)),
    (("1", 'a'), ("1", 'a', .right)),
    (("1", 'X'), ("1", 'X', .right)),
    (("1", 'b'), ("2", 'X', .right)),
    (("2", 'X'), ("2", 'X', .right)),
    (("2", 'b'), ("2", 'b', .right)),
    (("2", 'c'), ("5", 'X', .left)),
    (("5", 'X'), ("5", 'X', .left)),
    (("5", 'a'), ("5", 'a', .left)),
    (("5", 'b'), ("5", 'b', .left)),
    (("5", '_'), ("0", '_', .right)),
    (("0", 'X'), ("4", 'X', .right)),
    (("0", '_'), ("3", '_', .left)),
    (("4", 'X'), ("4", 'X', .right)),
    (("4", '_'), ("3", '_', .left)) ],
  start := "0", accepts := ["3"], rejects := [] }

#eval tmAnbncn.run ""        -- some true
#eval tmAnbncn.run "ab"      -- some false
#eval tmAnbncn.run "abtt"    -- some false
#eval tmAnbncn.run "abc"     -- some true
#eval tmAnbncn.run "aabbc"   -- some false
#eval tmAnbncn.run "aabbcc"  -- some true

end Ct
