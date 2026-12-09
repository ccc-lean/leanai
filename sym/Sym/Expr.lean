namespace Sym

/-- 符號表達式。指數為整數，因此 `x^(-1)` 表示 `1/x`。 -/
inductive Expr where
  | num : Rat → Expr
  | var : String → Expr
  | add : Expr → Expr → Expr
  | mul : Expr → Expr → Expr
  | neg : Expr → Expr
  | inv : Expr → Expr
  | pow : Expr → Int → Expr
  | sin : Expr → Expr
  | cos : Expr → Expr
  | tan : Expr → Expr
  | atan : Expr → Expr
  | exp : Expr → Expr
  | log : Expr → Expr
  | sqrt : Expr → Expr
  deriving Repr, BEq, Inhabited

namespace Expr

instance : OfNat Expr n := ⟨.num (n : Rat)⟩
instance : Add Expr := ⟨.add⟩
instance : Mul Expr := ⟨.mul⟩
instance : Neg Expr := ⟨.neg⟩
instance : Sub Expr := ⟨fun a b => .add a (.neg b)⟩
instance : Div Expr := ⟨fun a b => .mul a (.inv b)⟩
instance : HPow Expr Int Expr := ⟨fun a n => .pow a n⟩
instance : HPow Expr Nat Expr := ⟨fun a n => .pow a (n : Int)⟩
instance : Coe Rat Expr := ⟨.num⟩

/-- 減法 a - b。 -/
def sub (a b : Expr) : Expr := .add a (.neg b)

end Expr

/-- 建立符號變數，例如 `sym "x"`。 -/
def sym (s : String) : Expr := .var s

/-- 表達式中出現的變數（可能重複）。 -/
def freeVars : Expr → List String
  | .num _ => []
  | .var x => [x]
  | .add a b => freeVars a ++ freeVars b
  | .mul a b => freeVars a ++ freeVars b
  | .neg a => freeVars a
  | .inv a => freeVars a
  | .pow a _ => freeVars a
  | .sin a => freeVars a
  | .cos a => freeVars a
  | .tan a => freeVars a
  | .atan a => freeVars a
  | .exp a => freeVars a
  | .log a => freeVars a
  | .sqrt a => freeVars a

private def paren (b : Bool) (s : String) : String :=
  if b then "(" ++ s ++ ")" else s

/-- 依運算子優先順序美化輸出；`ctx` 為外層的優先順序。 -/
partial def pp (ctx : Nat) : Expr → String
  | .num q =>
    if q.den == 1 then paren (decide (q.num < 0) && decide (ctx > 65)) (toString q.num)
    else paren (decide (ctx > 65)) (toString q.num ++ "/" ++ toString q.den)
  | .var v => v
  | .add a (.neg (.neg b)) => paren (decide (ctx > 65)) (pp 65 a ++ " + " ++ pp 66 b)
  | .add a (.neg b) => paren (decide (ctx > 65)) (pp 65 a ++ " - " ++ pp 66 b)
  | .add a b => paren (decide (ctx > 65)) (pp 65 a ++ " + " ++ pp 66 b)
  | .mul a (.inv b) => paren (decide (ctx > 70)) (pp 70 a ++ "/" ++ pp 71 b)
  | .mul a b => paren (decide (ctx > 70)) (pp 70 a ++ "*" ++ pp 71 b)
  | .inv a => paren (decide (ctx > 70)) ("1/" ++ pp 71 a)
  | .neg a => paren (decide (ctx > 75)) ("-" ++ pp 70 a)
  | .pow a n =>
    if n < 0 then
      paren (decide (ctx > 70)) ("1/" ++ pp 81 a ++ (if n == -1 then "" else "^" ++ toString (-n)))
    else paren (decide (ctx > 80)) (pp 81 a ++ "^" ++ toString n)
  | .sin a => "sin(" ++ pp 0 a ++ ")"
  | .cos a => "cos(" ++ pp 0 a ++ ")"
  | .tan a => "tan(" ++ pp 0 a ++ ")"
  | .atan a => "atan(" ++ pp 0 a ++ ")"
  | .exp a => "exp(" ++ pp 0 a ++ ")"
  | .log a => "log(" ++ pp 0 a ++ ")"
  | .sqrt a => "sqrt(" ++ pp 0 a ++ ")"

instance : ToString Expr := ⟨pp 0⟩

end Sym
