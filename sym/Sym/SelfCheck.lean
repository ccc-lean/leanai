import Sym
open Sym

def x : Expr := sym "x"
def y : Expr := sym "y"

/-- 數值比較：在多個取樣點上，兩個函數（皆有限處）的值必須相等。 -/
def numEq (f g : Expr) : Bool :=
  let pts : List Float := [0.13, 0.27, 0.41, 0.59, 0.71, 2.3, 3.7, 4.9]
  let pairs := pts.filterMap (fun t =>
    let e1 := eval (fun _ => t) f
    let e2 := eval (fun _ => t) g
    if e1.isNaN || e1.isInf || e2.isNaN || e2.isInf then none else some (e1, e2))
  pairs.length ≥ 3 && pairs.all (fun p => Float.abs (p.1 - p.2) ≤ 1e-7 * (1 + Float.abs p.1))

/-- 檢查 d/dx ∫f = f（先試符號比較，再試數值比較）。 -/
def checkInt (f : Expr) : String :=
  match integrate "x" f with
  | none => "無法積分"
  | some F => if equiv (diff "x" F) f || numEq (diff "x" F) f then "OK" else "錯誤: " ++ toString F

/-- 檢查因式分解展開後等於原式。 -/
def checkFactor (p : Expr) : String :=
  match factorPoly "x" p with
  | none => "無法分解"
  | some F => if equiv F p then "OK" else "錯誤: " ++ toString F

/-- 檢查求出的根代回原方程為零。 -/
def checkRoots (p : Expr) : String :=
  match solvePoly "x" p with
  | .roots rs => if rs.all (fun r => equiv (subst "x" r p) 0) then "OK" else "錯誤"
  | _ => "非根式結果"

/-- 檢查系統的解代回所有方程為零。 -/
def checkSystem (eqs : List Expr) : String :=
  match solveSystem ["x", "y"] eqs with
  | none => "無法求解"
  | some sols =>
    if sols.isEmpty then "無解"
    else if sols.all (fun s => eqs.all (fun e => equiv (backSub s e) 0)) then s!"OK ({sols.length} 組解)"
    else "錯誤"

-- 積分（含 C）
#eval checkInt (x ^ 3 + 2 * x)
#eval checkInt (x * Expr.exp x)
#eval checkInt (x ^ 2 * Expr.sin x)
#eval checkInt (x ^ 3 * Expr.cos (2 * x))
#eval checkInt (x * Expr.log x)
#eval checkInt (Expr.log (2 * x + 1))
#eval checkInt (1 / (2 * x + 1))
#eval checkInt (Expr.exp (3 * x) * (x + 1))
#eval checkInt (1 / x ^ 2)
-- 部分分式與 arctan
#eval checkInt (1 / (x ^ 2 + 1))
#eval checkInt (1 / (x ^ 2 - 1))
#eval checkInt (x / (x ^ 2 + 4 * x + 5))
#eval checkInt (1 / ((x + 1) * (x - 2)))
#eval checkInt ((x ^ 2 + 1) / (x * (x - 1) * (x + 2)))
#eval checkInt (1 / (x ^ 3 + x))
#eval checkInt (Expr.atan x)
#eval checkInt (x * Expr.atan x)
-- sqrt 與 tan
#eval checkInt (Expr.sqrt x)
#eval checkInt (x * Expr.sqrt (x + 1))
#eval checkInt (1 / Expr.sqrt (2 * x + 3))
#eval checkInt (Expr.tan x)
-- 因式分解
#eval checkFactor (x ^ 2 - 5 * x + 6)
#eval checkFactor (x ^ 3 - x)
#eval checkFactor (x ^ 2 - 2)
#eval checkFactor (x ^ 4 - 5 * x ^ 2 + 4)
#eval checkFactor (x ^ 4 + 4)
#eval checkFactor (x ^ 5 - x)
#eval checkFactor (x ^ 3 - 2)
#eval checkFactor (x ^ 2 + 1)
-- 求根
#eval checkRoots (x ^ 2 - 2)
#eval checkRoots (x ^ 3 - 6 * x ^ 2 + 11 * x - 6)
#eval checkRoots (x ^ 2 + x - 1)
-- 方程組
#eval checkSystem [x + y - 3, x - y - 1]
#eval checkSystem [x ^ 2 + y - 3, x - y]
#eval checkSystem [x ^ 2 + y ^ 2 - 5, x * y - 2]
#eval checkSystem [x ^ 2 - y, y ^ 2 - x]
