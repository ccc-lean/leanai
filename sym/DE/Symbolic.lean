import Sym

/-!
# 符號解法（類似 sympy.dsolve）

- 求積分型：y' = f(x)，解 y = ∫f + C
- 一階線性常係數：y' = a·y + b(x)，解 y = e^{ax}(∫b e^{−ax} dx + C)
- 二階齊次常係數：y'' + b y' + c y = 0，依判別式 D = b² − 4c 分三種情形
  - D > 0：C₁e^{r₁x} + C₂e^{r₂x}
  - D = 0：e^{−bx/2}(C₁ + C₂x)
  - D < 0：e^{αx}(C₁cos βx + C₂sin βx)，α = −b/2，β = √(−D)/2

積分由 `Sym.integrate` 完成；常數記為符號 `C`、`C1`、`C2`。
-/

namespace DE

open Sym

def xE : Expr := sym "x"

/-- 求積分型 y' = f(x)：y = ∫f dx + C。 -/
def solveQuadrature (f : Expr) : Option Expr :=
  (integrate "x" f).map (fun F => Expr.add F (sym "C"))

/-- 一階線性常係數 y' = a·y + b(x)：y = e^{ax}(∫ b e^{−ax} dx + C)。 -/
def solveLinear1 (a : Rat) (b : Expr) : Option Expr :=
  (integrate "x" (Expr.mul b (Expr.exp (Expr.mul (Expr.num (-a)) xE)))).map (fun F =>
    Expr.mul (Expr.exp (Expr.mul (Expr.num a) xE)) (Expr.add F (sym "C")))

/-- 二階齊次常係數 y'' + b y' + c y = 0 的通解（常數 C1、C2）。 -/
def solveHomog2 (b c : Rat) : Expr :=
  let D := b * b - 4 * c
  let C1 := sym "C1"
  let C2 := sym "C2"
  if D > 0 then
    let sq := Expr.sqrt (Expr.num D)
    let r1 := Expr.mul (Expr.add (Expr.num (-b)) sq) (Expr.num (1/2))
    let r2 := Expr.mul (Expr.sub (Expr.num (-b)) sq) (Expr.num (1/2))
    Expr.add (Expr.mul C1 (Expr.exp (Expr.mul r1 xE))) (Expr.mul C2 (Expr.exp (Expr.mul r2 xE)))
  else if D == 0 then
    Expr.mul (Expr.exp (Expr.num (-b / 2) * xE)) (Expr.add C1 (Expr.mul C2 xE))
  else
    let α := Expr.num (-b / 2)
    let β := Expr.mul (Expr.sqrt (Expr.num (-D))) (Expr.num (1/2))
    Expr.mul (Expr.exp (Expr.mul α xE))
      (Expr.add (Expr.mul C1 (Expr.cos (Expr.mul β xE))) (Expr.mul C2 (Expr.sin (Expr.mul β xE))))

end DE
