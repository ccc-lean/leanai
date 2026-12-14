/-!
# 正規表達式與 Brzozowski 導數

匹配以導數實作：`w` 匹配 `r` ⇔ 對 w 的每個字母取導數後，最後的空字串可匹配（nullable）。
本檔以測試（見 `CT/Tests.lean`）驗證與 DFA 的一致性。
-/

namespace Ct

inductive Re (α : Type) where
  | empty            -- ∅：不匹配任何字串
  | eps              -- ε：只匹配空字串
  | chr (a : α)      -- 單一字母
  | alt (r s : Re α) -- r | s
  | cat (r s : Re α) -- r s
  | star (r : Re α)  -- r*

namespace Re

variable {α : Type}

/-- 是否匹配空字串。 -/
def nullable : Re α → Bool
  | empty => false
  | eps => true
  | chr _ => false
  | alt r s => nullable r || nullable s
  | cat r s => nullable r && nullable s
  | star _ => true

/-- 對字母 a 取導數：L(deriv a r) = { w | a w ∈ L(r) }。 -/
def deriv [DecidableEq α] (a : α) : Re α → Re α
  | empty => empty
  | eps => empty
  | chr b => if a = b then eps else empty
  | alt r s => alt (deriv a r) (deriv a s)
  | cat r s => alt (cat (deriv a r) s) (if nullable r then deriv a s else empty)
  | star r => cat (deriv a r) (star r)

/-- 匹配：對每個字母取導數，最後看是否 nullable。 -/
def matchRe [DecidableEq α] (r : Re α) : List α → Bool
  | [] => nullable r
  | a :: w => matchRe (deriv a r) w

end Re

end Ct
