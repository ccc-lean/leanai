import Sym.Expr

namespace Sym

/-- 需要括號的加法或負號。 -/
def isSumLike : Expr → Bool
  | .add _ _ => true
  | .neg _ => true
  | _ => false

/-- 作為冪底數時需要括號的情況。 -/
def needsParen : Expr → Bool
  | .add _ _ => true
  | .neg _ => true
  | .mul _ _ => true
  | .num q => q.den != 1 || q.num < 0
  | _ => false

def texParen (s : String) : String := "\\left(" ++ s ++ "\\right)"

def maybeParen (b : Bool) (s : String) : String := if b then texParen s else s

/-- 轉成 LaTeX 字串。 -/
partial def toLaTeX : Expr → String
  | .num q =>
    if q.den == 1 then toString q.num
    else (if q.num < 0 then "-" else "") ++ "\\frac{" ++ toString q.num.natAbs ++ "}{" ++ toString q.den ++ "}"
  | .var x => x
  | .add a (.neg b) => toLaTeX a ++ " - " ++ maybeParen (isSumLike b) (toLaTeX b)
  | .add a b => toLaTeX a ++ " + " ++ toLaTeX b
  | .mul a (.inv b) => "\\frac{" ++ toLaTeX a ++ "}{" ++ toLaTeX b ++ "}"
  | .mul a b => maybeParen (isSumLike a) (toLaTeX a) ++ " \\cdot " ++ maybeParen (isSumLike b) (toLaTeX b)
  | .neg a => "-" ++ maybeParen (isSumLike a) (toLaTeX a)
  | .inv a => "\\frac{1}{" ++ toLaTeX a ++ "}"
  | .pow a n =>
    if n < 0 then
      "\\frac{1}{" ++ toLaTeX a ++ (if n == -1 then "" else "^{" ++ toString (-n) ++ "}") ++ "}"
    else maybeParen (needsParen a) (toLaTeX a) ++ "^{" ++ toString n ++ "}"
  | .sin a => "\\sin\\left(" ++ toLaTeX a ++ "\\right)"
  | .cos a => "\\cos\\left(" ++ toLaTeX a ++ "\\right)"
  | .tan a => "\\tan\\left(" ++ toLaTeX a ++ "\\right)"
  | .atan a => "\\arctan\\left(" ++ toLaTeX a ++ "\\right)"
  | .exp a => "e^{" ++ toLaTeX a ++ "}"
  | .log a => "\\ln\\left(" ++ toLaTeX a ++ "\\right)"
  | .sqrt a => "\\sqrt{" ++ toLaTeX a ++ "}"

end Sym
