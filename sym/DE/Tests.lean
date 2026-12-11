import DE.Symbolic
import DE.Numeric
import DE.Phase
open DE Sym

/-- 在環境 env 下求值。 -/
def ev (env : List (String × Float)) (e : Expr) : Float :=
  Sym.eval (fun s => (env.lookup s).getD 0) e

/-- 一階殘差 y' − a·y − b(x)，其中 b 以 Expr 給出。 -/
def res1 (y : Expr) (a : Float) (b : Expr) (env : List (String × Float)) : Float :=
  ev env (diff "x" y) - a * ev env y - ev env b

/-- 二階殘差 y'' + p·y' + q·y。 -/
def res2 (y : Expr) (p q : Float) (env : List (String × Float)) : Float :=
  let y1 := diff "x" y
  let y2 := diff "x" y1
  ev env y2 + p * ev env y1 + q * ev env y

def small (v : Float) : Bool := decide (Float.abs v < 1e-9)
def closeTo (a b tol : Float) : Bool := decide (Float.abs (a - b) < tol)

/-! ## 符號解的殘差檢驗 -/

-- 求積分型 y' = 2x，y = x² + C：殘差為零
def quadY : Expr := (solveQuadrature (2 * xE)).getD 0
#eval [0.0, 0.3, 1.1].all (fun x => small (res1 quadY 0 (2 * xE) [("x", x), ("C", 0.7)]))

-- 一階線性 y' = y + x：殘差在多個點上為零
def linY : Expr := (solveLinear1 1 xE).getD 0
#eval [0.0, 0.3, 1.1, -0.8].all (fun x => small (res1 linY 1 xE [("x", x), ("C", 0.7)]))

-- 二階齊次 y'' + 3y' + 2y = 0（D = 1 > 0，根 −1、−2）
#eval [0.5, 1.7].all (fun x => small (res2 (solveHomog2 3 2) 3 2 [("x", x), ("C1", 0.4), ("C2", -1.3)]))

-- 重根 y'' + 2y' + y = 0（D = 0，根 −1 重複）
#eval small (res2 (solveHomog2 2 1) 2 1 [("x", 0.5), ("C1", 0.4), ("C2", -1.3)])

-- 複根 y'' + 2y' + 5y = 0（D < 0，α = −1，β = 2）
#eval small (res2 (solveHomog2 2 5) 2 5 [("x", 0.9), ("C1", 1.1), ("C2", -0.6)])

-- 反例：y = e^x 不滿足 y'' + 3y' + 2y = 0，殘差不為零
#eval !small (res2 (Expr.exp xE) 3 2 [("x", 0.5)])

/-! ## 符號解與數值解的交叉驗證 -/

-- y' = y + x，y(0) = 0 ⇒ C = 1。符號解在 x = 1 的值應與 RK4 數值解一致
#eval
  let symVal := ev [("x", 1.0), ("C", 1.0)] linY
  let numVal := (solveIVP (fun t s => match s with
      | [yy] => [yy + t]
      | s => s) 0 1 1000 [0]).getD 0 0
  closeTo symVal numVal 1e-9

-- 複根解：y'' + 2y' + 5y = 0，y(0) = 1，y'(0) = 0
#eval
  let α : Float := -1
  let β : Float := 2
  let C1 : Float := 1
  let C2 : Float := (0 - α * C1) / β
  let symVal := ev [("x", 1.0), ("C1", C1), ("C2", C2)] (solveHomog2 2 5)
  let numVal := (solveIVP (fun _ s => match s with
      | [y, yp] => [yp, -2 * yp - 5 * y]
      | s => s) 0 1 2000 [1, 0]).getD 0 0
  closeTo symVal numVal 1e-8

/-! ## 數值方法的收斂階數與打靶法 -/

-- RK4 解 y' = y：步數加倍時誤差約縮為 1/16（四階）
#eval
  let f : Float → FV → FV := fun _ s => match s with
    | [y] => [y]
    | s => s
  let e1 := Float.abs ((solveIVP f 0 1 10 [1]).getD 0 0 - Float.exp 1)
  let e2 := Float.abs ((solveIVP f 0 1 20 [1]).getD 0 0 - Float.exp 1)
  let ratio := e1 / e2
  decide (ratio > 14 && ratio < 18)

-- Euler 解：步數加倍時誤差約減半（一階）
#eval
  let f : Float → FV → FV := fun _ s => match s with
    | [y] => [y]
    | s => s
  let e1 := Float.abs ((integrateEuler f 0 (1 / 100) 100 [1]).getD 0 0 - Float.exp 1)
  let e2 := Float.abs ((integrateEuler f 0 (1 / 200) 200 [1]).getD 0 0 - Float.exp 1)
  let ratio := e1 / e2
  decide (ratio > 1.9 && ratio < 2.1)

-- 打靶法：y'' = −y，y(0) = 0，y(π/2) = 1；真解 y = sin x，斜率 y'(0) = 1
#eval
  let s := shootBVP (fun _ y _ => -y) 0 (3.141592653589793 / 2) 0 1 2000 0.5 1.5 30
  closeTo s 1 1e-8

/-! ## 相平面分類 -/

#eval classify2D 0 1 (-1) 0 == .center              -- x'' + x = 0
#eval classify2D (-1) 0 0 (-2) == .stableNode       -- 穩定節點
#eval classify2D 1 0 0 (-1) == .saddle              -- 鞍點
#eval classify2D (-1) 1 (-1) (-1) == .stableSpiral  -- 穩定螺旋
#eval classify2D 1 0 0 1 == .unstableDegenerate     -- 單位矩陣：特徵值重複（星形退化節點）
#eval classify2D 1 1 0 1 == .unstableDegenerate     -- 退化節點（非對角）
