import Ct.Automata
import Ct.Regex
import Ct.Halting
/-! CT2（Automata/Regex/Halting）的測試——窮舉長度 ≤ 6 的二進制字串。 -/


/-!
# 測試：窮舉所有長度 ≤ 6 的二進制字串（true = 1，false = 0）
-/

namespace Ct

/-- 所有長度恰為 n 的布林列表。 -/
def exactly : Nat → List (List Bool)
  | 0 => [[]]
  | n + 1 => (exactly n).foldr (fun w acc => (true :: w) :: (false :: w) :: acc) []

/-- 所有長度 ≤ n 的布林列表。 -/
def upTo (n : Nat) : List (List Bool) := (List.range (n + 1)).foldr (fun k acc => exactly k ++ acc) []

-- 1. 偶數個 1 的 DFA
def evenOnes : Ct.DFA Bool Bool :=
  { start := true
    step := fun s a => if a then !s else s
    accept := fun s => s }

#guard (upTo 6).all (fun w => Ct.DFA.accepts evenOnes w == ((w.filter id).length % 2 == 0))

-- 2. 子串 "01" 的 NFA（狀態 0：尚未看到；1：剛讀到 0；2：已找到 01）
def contains01 : Ct.NFA Bool :=
  { start := [0]
    step := fun q a =>
      match q, a with
      | 0, false => [0, 1]
      | 0, true => [0]
      | 1, true => [2]
      | 1, false => []
      | 2, _ => [2]
      | _, _ => []
    final := fun q => q == 2 }

#guard (upTo 6).all (fun w =>
  (Ct.NFA.toDFA contains01).accepts w ==
    (List.range (List.length w + 1)).any (fun i =>
      (List.drop i w).take 2 == [false, true]))

-- 3. 正規表達式 (a|b)*ab，其中 a = true，b = false
def reEndsAB : Ct.Re Bool :=
  .cat (.star (.alt (.chr true) (.chr false))) (.cat (.chr true) (.chr false))

#guard (upTo 6).all (fun w => Ct.Re.matchRe reEndsAB w == (List.take 2 (List.reverse w) == [false, true]))

-- 4. 正規表達式與子集構造的 DFA 描述同一語言的例子：
--    包含 "01" 的字串（NFA）與 (0|1)* 01 (0|1)* 的正規表達式
def reContains01 : Ct.Re Bool :=
  .cat (.star (.alt (.chr true) (.chr false)))
    (.cat (.chr false) (.cat (.chr true) (.star (.alt (.chr true) (.chr false)))))

#guard (upTo 6).all (fun w => Ct.Re.matchRe reContains01 w == (Ct.NFA.toDFA contains01).accepts w)

-- 證明的公理依賴
#print axioms NFA.toDFA_accepts_iff
#print axioms halting_undecidable

end Ct

def main : IO Unit := do
  IO.println "CT2 檢驗完成（#guard 已在載入時執行，無輸出即通過）"
