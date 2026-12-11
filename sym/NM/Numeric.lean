/-!
# 數值積分與常見力場（Float）

一般的常微分方程 y' = f(t, y)，以四階 Runge–Kutta 積分。
狀態向量 y 以 `List Float` 表示。
-/

namespace NM

abbrev FV := List Float

def fvAdd (a b : FV) : FV := List.zipWith (· + ·) a b
def fvScale (c : Float) (a : FV) : FV := a.map (fun x => c * x)

/-- 一步 RK4。 -/
def rk4 (f : Float → FV → FV) (dt t : Float) (y : FV) : FV :=
  let k1 := f t y
  let k2 := f (t + dt / 2) (fvAdd y (fvScale (dt / 2) k1))
  let k3 := f (t + dt / 2) (fvAdd y (fvScale (dt / 2) k2))
  let k4 := f (t + dt) (fvAdd y (fvScale dt k3))
  fvAdd y (fvScale (dt / 6) (fvAdd (fvAdd k1 (fvScale 2 k2)) (fvAdd (fvScale 2 k3) k4)))

/-- 從 t0 積分 steps 步，步長 dt。 -/
def integrateODE (f : Float → FV → FV) (t0 dt : Float) (steps : Nat) (y0 : FV) : FV :=
  (List.range steps).foldl (fun (y : FV) (k : Nat) => rk4 f dt (t0 + dt * k.toFloat) y) y0

/-! ## 力場 -/

/-- 一維簡諧振子 m x'' = −k x，狀態 [x, v]。 -/
def harmonicF (m k : Float) : Float → FV → FV
  | _, [x, v] => [v, -(k / m) * x]
  | _, y => y

/-- 二維中心引力（GM），狀態 [x, y, vx, vy]。 -/
def centralGravityF (GM : Float) : Float → FV → FV
  | _, [x, y, vx, vy] =>
    let r3 := Float.pow (x * x + y * y) 1.5
    [vx, vy, -GM * x / r3, -GM * y / r3]
  | _, s => s

/-- 有線性阻尼的拋體（重力 g、阻尼係數 c），狀態 [x, y, vx, vy]。 -/
def dampedProjectileF (g c : Float) : Float → FV → FV
  | _, [_, _, vx, vy] => [vx, vy, -c * vx, -g - c * vy]
  | _, s => s

def fkinetic (m : Float) (v : FV) : Float := m * (v.map (fun x => x * x)).foldl (· + ·) 0 / 2

def fenergyHarmonic (m k : Float) (y : FV) : Float :=
  match y with
  | [x, v] => fkinetic m [v] + k * x * x / 2
  | _ => 0

def fangMom (y : FV) : Float :=
  match y with
  | [x, yy, vx, vy] => x * vy - yy * vx
  | _ => 0

def fenergyKepler (GM : Float) (y : FV) : Float :=
  match y with
  | [x, yy, vx, vy] => (vx * vx + vy * vy) / 2 - GM / Float.sqrt (x * x + yy * yy)
  | _ => 0

end NM
