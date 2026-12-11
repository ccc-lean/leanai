import DE.Symbolic

/-!
# 非齊次二階常係數方程：變分參數法

方程 y'' + b y' + c y = f(x)，其中強迫項 f(x) = P(x)·e^{kx}（P 為多項式表達式，k 有理）。

以齊次基本解 y₁、y₂ 與 Wronskian W 得特解
  y_p = −y₁ ∫ y₂ f / W dx + y₂ ∫ y₁ f / W dx。
各情形的基本解與積分化簡如下（指數因子 e^{−r x} 合併為 e^{(k−r)x}）：
- D > 0（實根 r₁ ≠ r₂）：W = (r₂−r₁)e^{(r₁+r₂)x}
- D = 0（重根 r）：y₁ = e^{rx}，y₂ = x e^{rx}，W = e^{2rx}
- D < 0（α ± iβ）：y₁ = e^{αx}cos βx，y₂ = e^{αx}sin βx，W = β e^{2αx}
所有積分交給 `Sym.integrate`。
-/

namespace DE

open Sym

/-- 指數 e^{μx}（μ 為表達式）。 -/
def expMu (μ : Expr) : Expr := Expr.exp (Expr.mul μ xE)

/-- 特解（不含齊次部分）。 -/
def particularSolution (b c : Rat) (P : Expr) (k : Rat) : Option Expr :=
  let D := b * b - 4 * c
  if D > 0 then
    let sq := Expr.sqrt (Expr.num D)
    let r1 := Expr.mul (Expr.add (Expr.num (-b)) sq) (Expr.num (1/2))
    let r2 := Expr.mul (Expr.sub (Expr.num (-b)) sq) (Expr.num (1/2))
    do
      let I1 ← integrate "x" (Expr.mul P (expMu (Expr.sub (Expr.num k) r1)))
      let I2 ← integrate "x" (Expr.mul P (expMu (Expr.sub (Expr.num k) r2)))
      pure (Expr.mul (Expr.inv (Expr.sub r2 r1))
        (Expr.add (Expr.neg (Expr.mul (expMu r1) I1)) (Expr.mul (expMu r2) I2)))
  else if D == 0 then
    let r : Rat := -b / 2
    do
      let I1 ← integrate "x" (Expr.mul P (expMu (Expr.num (k - r))))
      let I2 ← integrate "x" (Expr.mul (Expr.mul xE P) (expMu (Expr.num (k - r))))
      pure (Expr.add (Expr.neg (Expr.mul (expMu (Expr.num r)) I2))
        (Expr.mul (Expr.mul xE (expMu (Expr.num r))) I1))
  else
    let α : Rat := -b / 2
    let β := Expr.mul (Expr.sqrt (Expr.num (-D))) (Expr.num (1/2))
    let ex := expMu (Expr.num (k - α))
    do
      let I1 ← integrate "x" (Expr.mul (Expr.mul P ex) (Expr.sin (Expr.mul β xE)))
      let I2 ← integrate "x" (Expr.mul (Expr.mul P ex) (Expr.cos (Expr.mul β xE)))
      pure (Expr.mul (Expr.inv β)
        (Expr.add (Expr.neg (Expr.mul (Expr.mul (expMu (Expr.num α)) (Expr.cos (Expr.mul β xE))) I1))
                  (Expr.mul (Expr.mul (expMu (Expr.num α)) (Expr.sin (Expr.mul β xE))) I2)))

/-- 非齊次方程 y'' + b y' + c y = P(x)e^{kx} 的通解（常數 C1、C2）。 -/
def solveNonhomog2 (b c : Rat) (P : Expr) (k : Rat) : Option Expr :=
  (particularSolution b c P k).map (fun yp => Expr.add (solveHomog2 b c) yp)

end DE
