import Sym.Univ

namespace Sym

/-- 線性因式 (x - r)，r = 0 時為 x。 -/
def linFactor (x : String) (r : Rat) : Expr :=
  if r == 0 then Expr.var x
  else if r > 0 then Expr.add (Expr.var x) (Expr.neg (Expr.num r))
  else Expr.add (Expr.var x) (Expr.num (-r))

/-- 二次式 a x² + b x + c（判別式需非負）的兩根，已化簡。 -/
def quadRoots (a b c : Rat) : Expr × Expr :=
  let s := Expr.sqrt (Expr.num (b * b - 4 * a * c))
  (normalize ((Expr.num (-b) + s) / Expr.num (2 * a)),
   normalize ((Expr.num (-b) - s) / Expr.num (2 * a)))

/-- 單一不可約因式（單位化）及其次數的表達式。 -/
def factorBaseExpr (x : String) (f : UPoly) (m : Nat) : Expr :=
  let f0 := f.getD 0 0
  let f1 := f.getD 1 0
  let base : Expr :=
    if uDeg f == 1 then linFactor x (-f0)
    else if uDeg f == 2 && f1 * f1 - 4 * f0 ≥ 0 then
      let rt := quadRoots 1 f1 f0
      Expr.mul (Expr.add (Expr.var x) (Expr.neg rt.1)) (Expr.add (Expr.var x) (Expr.neg rt.2))
    else uToExpr x f
  if m == 1 then base else Expr.pow base (m : Int)

/-- 單變數多項式（係數低次到高次）的因式分解表達式。 -/
def factorExpr (x : String) (p : UPoly) : Expr :=
  let fr := factorQ p
  let lc := fr.1
  let facs : List Expr := (groupFactors fr.2).map (fun g => factorBaseExpr x g.1 g.2)
  let lcF : List Expr := if lc == 1 then [] else [Expr.num lc]
  match lcF ++ facs with
  | [] => Expr.num 1
  | f :: fs => fs.foldl (fun acc g => Expr.mul acc g) f

/-- 單變數多項式的因式分解（有理係數；任意次數，二次因式可含根號）。 -/
def factorPoly (x : String) (e : Expr) : Option Expr :=
  (coeffsIn x e).map (fun cs => factorExpr x cs)

end Sym
