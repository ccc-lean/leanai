import Sym
open Sym

def x : Expr := sym "x"

/-- 數值比較：d/dx F 與 f 在取樣點上相等（兩者皆有限）。 -/
def numEq (f g : Expr) : Bool :=
  let pts : List Float := [0.13, 0.27, 0.41, 0.59, 0.71, 0.9]
  let pairs := pts.filterMap (fun t =>
    let env : String → Float := fun v => if v == "pi" then 3.141592653589793 else t
    let e1 := eval env f
    let e2 := eval env g
    if e1.isNaN || e1.isInf || e2.isNaN || e2.isInf then none else some (e1, e2))
  pairs.length ≥ 3 && pairs.all (fun p => Float.abs (p.1 - p.2) ≤ 1e-7 * (1 + Float.abs p.1))

def checkInt (f : Expr) : Bool :=
  match integrate "x" f with
  | none => false
  | some F => numEq (diff "x" F) f

-- 指數係數含無理數：∫ e^{√2 x} dx
#eval checkInt (Expr.exp (Expr.mul (Expr.sqrt (Expr.num 2)) x))
-- P(x)e^{ax} sin(bx) 與 cos(bx) 的待定係數法
#eval checkInt (x * Expr.exp (2 * x) * Expr.sin (3 * x))
#eval checkInt (x ^ 2 * Expr.exp (-x) * Expr.cos (2 * x))
#eval checkInt (Expr.exp (x) * Expr.sin x)
#eval checkInt (x ^ 3 * Expr.exp (x) * Expr.cos (x))
-- 符號常數 π 參與積分：sin(π/6) = 1/2，∫ (1/2)x dx = x²/4
#eval checkInt (Expr.sin (sym "pi" / 6) * x)
-- 積分表達式含 π：∫ cos(x)·π 
#eval checkInt (sym "pi" * Expr.cos x)
