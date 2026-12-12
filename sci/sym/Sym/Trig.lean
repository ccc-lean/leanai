import Sym.Poly

namespace Sym

mutual

/-- sin(a) 的展開：和角公式與整數倍角公式。 -/
partial def expandSin (a : Expr) : Expr :=
  match toPoly a with
  | [] => Expr.num 0
  | [([], _)] => Expr.sin a
  | [(m, c)] =>
    if c < 0 then Expr.neg (expandSin (fromPoly [(m, -c)]))
    else if c.den == 1 && c ≥ 2 then
      let t := fromPoly [(m, 1)]
      let u := fromPoly [(m, c - 1)]
      Expr.add (Expr.mul (expandSin u) (expandCos t)) (Expr.mul (expandCos u) (expandSin t))
    else Expr.sin a
  | t :: rest =>
    let tE := fromPoly [t]
    let rE := fromPoly rest
    Expr.add (Expr.mul (expandSin tE) (expandCos rE)) (Expr.mul (expandCos tE) (expandSin rE))

/-- cos(a) 的展開。 -/
partial def expandCos (a : Expr) : Expr :=
  match toPoly a with
  | [] => Expr.num 1
  | [([], _)] => Expr.cos a
  | [(m, c)] =>
    if c < 0 then expandCos (fromPoly [(m, -c)])
    else if c.den == 1 && c ≥ 2 then
      let t := fromPoly [(m, 1)]
      let u := fromPoly [(m, c - 1)]
      Expr.sub (Expr.mul (expandCos u) (expandCos t)) (Expr.mul (expandSin u) (expandSin t))
    else Expr.cos a
  | t :: rest =>
    let tE := fromPoly [t]
    let rE := fromPoly rest
    Expr.sub (Expr.mul (expandCos tE) (expandCos rE)) (Expr.mul (expandSin tE) (expandSin rE))

end

/-- 遞迴展開表達式中的 sin、cos、tan。 -/
partial def expandTrig : Expr → Expr
  | .sin a => expandSin (expandTrig a)
  | .cos a => expandCos (expandTrig a)
  | .tan a =>
    let ta := expandTrig a
    Expr.mul (expandSin ta) (Expr.inv (expandCos ta))
  | .add a b => Expr.add (expandTrig a) (expandTrig b)
  | .mul a b => Expr.mul (expandTrig a) (expandTrig b)
  | .neg a => Expr.neg (expandTrig a)
  | .inv a => Expr.inv (expandTrig a)
  | .pow a k => Expr.pow (expandTrig a) k
  | .atan a => Expr.atan (expandTrig a)
  | .exp a => Expr.exp (expandTrig a)
  | .log a => Expr.log (expandTrig a)
  | .sqrt a => Expr.sqrt (expandTrig a)
  | e => e

/-- 三角展開後化簡（sin(2x) → 2 sin x cos x）。 -/
def expand (e : Expr) : Expr := normalize (expandTrig e)

end Sym
