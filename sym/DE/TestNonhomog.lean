import DE.Nonhomog
import DE.Numeric
open DE Sym

def evE (env : List (String × Float)) (e : Expr) : Float :=
  Sym.eval (fun s => (env.lookup s).getD 0) e

/-- 非齊次殘差 y'' + b y' + c y − P e^{kx}。 -/
def resNH (y : Expr) (b c : Float) (P : Expr) (k : Float) (env : List (String × Float)) : Float :=
  let y1 := diff "x" y
  let y2 := diff "x" y1
  let xv := (env.lookup "x").getD 0
  evE env y2 + b * evE env y1 + c * evE env y - evE env P * Float.exp (k * xv)

def smallR (v : Float) : Bool := decide (Float.abs v < 1e-8)

def solOf (b c : Rat) (P : Expr) (k : Rat) : Expr := (solveNonhomog2 b c P k).getD 0

-- y'' + 3y' + 2y = x（D > 0，有理根 −1、−2）
#eval [0.2, 0.9, 1.6].all (fun x => smallR (resNH (solOf 3 2 xE 0) 3 2 xE 0 [("x", x), ("C1", 0.3), ("C2", -0.8)]))

-- y'' + 2y' + y = e^x（D = 0，重根 −1；k = 1 非共振）
#eval [0.2, 0.9].all (fun x => smallR (resNH (solOf 2 1 (Expr.num 1) 1) 2 1 (Expr.num 1) 1 [("x", x), ("C1", 0.5), ("C2", 1.2)]))

-- y'' + y = x²（D < 0，α = 0，β = 1）
#eval [0.2, 1.3].all (fun x => smallR (resNH (solOf 0 1 (xE ^ 2) 0) 0 1 (xE ^ 2) 0 [("x", x), ("C1", -0.4), ("C2", 0.7)]))

-- y'' + 2y' + 5y = e^{−x}（D < 0，α = −1，β = 2；強迫指數 k = −1）
#eval [0.4, 1.1].all (fun x => smallR (resNH (solOf 2 5 (Expr.num 1) (-1)) 2 5 (Expr.num 1) (-1) [("x", x), ("C1", 0.9), ("C2", -0.2)]))

-- y'' − 3y' + 2y = e^x（共振：k = 1 等於根 r = 1）
#eval [0.3, 1.0].all (fun x => smallR (resNH (solOf (-3) 2 (Expr.num 1) 1) (-3) 2 (Expr.num 1) 1 [("x", x), ("C1", 0.1), ("C2", 0.6)]))

-- y'' − 2y = x（無理根 ±√2，D = 8 > 0）
#eval [0.5, 1.5].all (fun x => smallR (resNH (solOf 0 (-2) xE 0) 0 (-2) xE 0 [("x", x), ("C1", 0.2), ("C2", -0.5)]))

-- 交叉驗證：y'' + 3y' + 2y = x，y(0) = 0，y'(0) = 0，比較符號解與 RK4
#eval
  let y := solOf 3 2 xE 0
  -- 由 y(0)=0、y'(0)=0 解出 C1、C2（先取特解與導數在 0 的值）
  let yp0 := evE [("x", 0), ("C1", 0), ("C2", 0)] y
  let yp1 := evE [("x", 0), ("C1", 0), ("C2", 0)] (diff "x" y)
  -- 齊次部分 e^{−x}、e^{−2x} 在 0 的值為 1；導數為 −1、−2
  let a11 : Float := 1
  let a12 : Float := 1
  let a21 : Float := -1
  let a22 : Float := -2
  let b1 := 0 - yp0
  let b2 := 0 - yp1
  let det := a11 * a22 - a12 * a21
  let C1 := (b1 * a22 - a12 * b2) / det
  let C2 := (a11 * b2 - a21 * b1) / det
  let symVal := evE [("x", 1.0), ("C1", C1), ("C2", C2)] y
  let numVal := (solveIVP (fun t s => match s with
      | [yy, yp] => [yp, t - 3 * yp - 2 * yy]
      | s => s) 0 1 2000 [0, 0]).getD 0 0
  Float.abs (symVal - numVal) < 1e-7
