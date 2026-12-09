import Sym.Expr

namespace Sym

def ratToFloat (q : Rat) : Float := Float.ofInt q.num / Float.ofNat q.den

/-- 以浮點數環境求值（數值近似）。 -/
def eval (env : String → Float) : Expr → Float
  | .num q => ratToFloat q
  | .var x => env x
  | .add a b => eval env a + eval env b
  | .mul a b => eval env a * eval env b
  | .neg a => -(eval env a)
  | .inv a => 1 / eval env a
  | .pow a n => Float.pow (eval env a) (Float.ofInt n)
  | .sin a => Float.sin (eval env a)
  | .cos a => Float.cos (eval env a)
  | .tan a => Float.tan (eval env a)
  | .atan a => Float.atan (eval env a)
  | .exp a => Float.exp (eval env a)
  | .log a => Float.log (eval env a)
  | .sqrt a => Float.sqrt (eval env a)

/-- 以有理數精確求值；含三角、指數、對數、根號時回傳 none。 -/
def evalRat (env : String → Rat) : Expr → Option Rat
  | .num q => some q
  | .var x => some (env x)
  | .add a b => do pure ((← evalRat env a) + (← evalRat env b))
  | .mul a b => do pure ((← evalRat env a) * (← evalRat env b))
  | .neg a => do pure (-(← evalRat env a))
  | .inv a => do
    let v ← evalRat env a
    if v == 0 then none else pure v⁻¹
  | .pow a n => do
    let v ← evalRat env a
    if n ≥ 0 then pure (v ^ n.toNat)
    else if v == 0 then none
    else pure ((v ^ n.natAbs)⁻¹)
  | .sin _ => none
  | .cos _ => none
  | .tan _ => none
  | .atan _ => none
  | .exp _ => none
  | .log _ => none
  | .sqrt _ => none

end Sym
