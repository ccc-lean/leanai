/-!
# 數值解法（Float）

- 系統 y' = f(t, y)，狀態 `FV = List Float`
- Euler 與 RK4 積分器
- 初值問題 `solveIVP`、打靶法求解二點邊值問題 `shootBVP`
-/

namespace DE

abbrev FV := List Float

def fvAdd (a b : FV) : FV := List.zipWith (· + ·) a b
def fvScale (c : Float) (a : FV) : FV := a.map (fun x => c * x)

/-- 一步 RK4。 -/
def rk4Step (f : Float → FV → FV) (dt t : Float) (y : FV) : FV :=
  let k1 := f t y
  let k2 := f (t + dt / 2) (fvAdd y (fvScale (dt / 2) k1))
  let k3 := f (t + dt / 2) (fvAdd y (fvScale (dt / 2) k2))
  let k4 := f (t + dt) (fvAdd y (fvScale dt k3))
  fvAdd y (fvScale (dt / 6) (fvAdd (fvAdd k1 (fvScale 2 k2)) (fvAdd (fvScale 2 k3) k4)))

/-- 一步 Euler。 -/
def eulerStep (f : Float → FV → FV) (dt t : Float) (y : FV) : FV :=
  fvAdd y (fvScale dt (f t y))

/-- 以 n 步、步長 h 從 t0 積分（RK4）。 -/
def integrateRK4 (f : Float → FV → FV) (t0 h : Float) (n : Nat) (y0 : FV) : FV :=
  (List.range n).foldl (fun (y : FV) (k : Nat) => rk4Step f h (t0 + h * k.toFloat) y) y0

/-- 以 n 步積分（Euler）。 -/
def integrateEuler (f : Float → FV → FV) (t0 h : Float) (n : Nat) (y0 : FV) : FV :=
  (List.range n).foldl (fun (y : FV) (k : Nat) => eulerStep f h (t0 + h * k.toFloat) y) y0

/-- 初值問題：從 t0 到 t1，用 n 步 RK4。 -/
def solveIVP (f : Float → FV → FV) (t0 t1 : Float) (n : Nat) (y0 : FV) : FV :=
  integrateRK4 f t0 ((t1 - t0) / n.toFloat) n y0

/-- 把二階方程 y'' = g(t, y, y') 轉為一階系統 [y, y']。 -/
def secondOrderToSystem (g : Float → Float → Float → Float) : Float → FV → FV
  | t, [y, yp] => [yp, g t y yp]
  | _, s => s

/-- 打靶法：y(t0) = ya，y 的邊界條件 y(t1) = yb；以割線法調整 y'(t0)。
    回傳找到的斜率 s = y'(t0)。 -/
def shootBVP (g : Float → Float → Float → Float) (t0 t1 ya yb : Float) (n : Nat)
    (s0 s1 : Float) (iters : Nat) : Float :=
  let f := secondOrderToSystem g
  let endVal (s : Float) : Float :=
    match solveIVP f t0 t1 n [ya, s] with
    | [y, _] => y - yb
    | _ => 0
  let rec loop : Nat → Float → Float → Float
    | 0, a, _ => a
    | k + 1, a, b =>
      let fa := endVal a
      let fb := endVal b
      if fb - fa == 0 then b
      else
        let c := b - fb * (b - a) / (fb - fa)
        loop k b c
  loop iters s0 s1

end DE
