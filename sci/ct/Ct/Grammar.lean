/-!
# 生成文法 (Generative Grammar)

仿照 `grammar/grammar.py`：給定重寫規則，從起始符號隨機推導，
不斷把最左邊可改寫的位置換成隨機選中的右式，
直到句型中沒有任何可改寫的左式（全為終端符號）為止。

Python 版用字串內嵌空格做替換，Lean 版改用「符號序列」表示，
左式可以是單一非終端（上下文自由文法），
也可以是多個符號（如 anbncn.py 的交換規則 `C B → C Z`）。

Python 版的 `choice` 改用線性同餘亂數（以 `seed` 決定），
因此結果是可重現的；`fuel` 限制推導步數，避免遞迴文法不停機。
-/

namespace Ct

/-- 生成文法：每條規則是 `左式 → 多個候選右式`，
    左式與右式都是符號序列；不出現在任何左式的符號就是終端。 -/
structure Grammar where
  /-- 重寫規則表 -/
  rules : List (List String × List (List String))
  deriving Repr

/-- 線性同餘亂數：由種子 `s` 算出下一個種子。 -/
def nextSeed (s : Nat) : Nat := (s * 1103515245 + 12345) % 2147483648

/-- 由種子 `s` 取 `[0, n)` 中的一個數，回傳 `(值, 新種子)`。 -/
def randBelow (s : Nat) (n : Nat) : Nat × Nat := (s % n, nextSeed s)

/-- 左式 `lhs` 在句型 `form` 中最左邊的出現位置。 -/
private def leftmost (lhs form : List String) : Option Nat :=
  (List.range (form.length + 1)).find? fun i => lhs.isPrefixOf (form.drop i)

/-- 仿 Python 版 `gen`：依規則表順序，找出第一條「在 `form` 中有出現」的規則，
    回傳 `(出現位置, 左式, 候選右式)`；沒有任何規則可用時回傳 `none`。 -/
private def findRule (G : Grammar) (form : List String) :
    Option (Nat × List String × List (List String)) :=
  (G.rules.flatMap fun (lhs, alts) =>
    match leftmost lhs form with
    | none => []
    | some i => [(i, lhs, alts)]).head?

/-- 套用一次改寫：回傳 `(新句型, 新種子)`；
    沒有可改寫的規則（全為終端）時回傳 `none`。 -/
def rewrite (G : Grammar) (seed : Nat) (form : List String) :
    Option (List String × Nat) :=
  match findRule G form with
  | none => none
  | some (i, lhs, alts) =>
    if alts.isEmpty then none
    else
      let (k, seed') := randBelow seed alts.length
      some (form.take i ++ alts[k]! ++ form.drop (i + lhs.length), seed')

/-- 從起始符號 `start` 隨機推導出一個句子（終端符號序列）。
    回傳 `none` 表示超過 `fuel` 步仍推導不完（文法可能遞迴）。 -/
def Grammar.gen (G : Grammar) (start : String := "S") (seed : Nat := 0)
    (fuel : Nat := 10000) : Option (List String) :=
  go seed fuel [start]
where
  go : Nat → Nat → List String → Option (List String)
    | _, 0, _ => none
    | seed, k + 1, form =>
      match rewrite G seed form with
      | none => some form
      | some (form', seed') => go seed' k form'

/-- 把句型用空格串起來顯示。 -/
def Grammar.show (form : List String) : String := String.intercalate " " form

/-! ## 範例（對應 Python 版的四個文法） -/

/-- 例 1（anbn.py）：產生 aⁿbⁿ（三個相同的候選模擬 Python 版的加權）。 -/
def anbn : Grammar := { rules := [
  (["S"], [["a","S","b"], ["a","S","b"], ["a","S","b"], ["a","b"]]) ] }

/-- 例 2（anbncn.py）：產生 aⁿbⁿcⁿ（`C B → …` 是交換兩符號的非 CF 規則）。 -/
def anbncn : Grammar := { rules := [
  (["S"], [["a","B","C"], ["a","S","B","C"], ["a","S","B","C"], ["a","S","B","C"]]),
  (["C","B"], [["C","Z"]]),
  (["C","Z"], [["W","Z"]]),
  (["W","Z"], [["W","C"]]),
  (["W","C"], [["B","C"]]),
  (["a","B"], [["a","b"]]),
  (["b","B"], [["b","b"]]),
  (["b","C"], [["b","c"]]),
  (["c","C"], [["c","c"]]) ] }

/-- 例 3（exp.py）：算術運算式文法。 -/
def exp : Grammar := { rules := [
  (["S"], [["E"]]),
  (["E"], [["T"], ["T"], ["T"], ["T"],
           ["T","+","E"], ["T","-","E"], ["T","*","E"], ["T","/","E"]]),
  (["T"], [["N"], ["N"], ["(","E",")"]]),
  (["N"], [["x"], ["y"], ["0"], ["1"], ["2"]]) ] }

/-- 例 4（english.py）：簡單英文句型文法。 -/
def english : Grammar := { rules := [
  (["S"],  [["NP","VP"]]),
  (["NP"], [["D","N"]]),
  (["VP"], [["V","NP"]]),
  (["N"],  [["dog"], ["cat"]]),
  (["V"],  [["eat"], ["chase"]]),
  (["D"],  [["a"], ["the"]]) ] }

#eval (anbn.gen (seed := 42)).map Grammar.show        -- "a a a a b b b b"
#eval (anbncn.gen (seed := 42)).map Grammar.show      -- "a a a b b b c c c"
#eval (exp.gen (seed := 7)).map Grammar.show          -- 例如 "( x + 2 ) * y"
#eval (english.gen (seed := 3)).map Grammar.show      -- 例如 "the cat chase a dog"

end Ct
