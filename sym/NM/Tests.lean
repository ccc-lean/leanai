import NM.Lagrange
import NM.Numeric
open NM Sym

/-! ## 精確檢驗（#guard） -/

-- 外積：x̂ × ŷ = ẑ，且 a × a = 0
#guard cross [1, 0, 0] [0, 1, 0] == [0, 0, 1]
#guard cross [2, 3, 4] [2, 3, 4] == [0, 0, 0]

-- 等加速度運動：自由落體 r(2) = 1·2 + ½(−10)·4 = −18（一維）
#guard uniformPos [0] [1] [-10] 2 == [-18]
#guard uniformVel [1] [-10] 2 == [-19]

-- 功能定理（精確）：|v(t)|² − |v₀|² = 2 a·(r(t) − r₀)
#guard
  let r0 : Vq := [1, 2]
  let v0 : Vq := [3, -1]
  let a : Vq := [0, -10]
  let t : Rat := 7 / 3
  let r := uniformPos r0 v0 a t
  let v := uniformVel v0 a t
  vnorm2 v - vnorm2 v0 == 2 * vdot a (vsub r r0)

-- 彈性碰撞：動量與動能精確守恆
#guard
  let (v1', v2') := elastic1D 2 3 5 (-1)
  2 * 3 + 5 * (-1) == 2 * v1' + 5 * v2' &&
  2 * 3 * 3 / 2 + 5 * 1 / 2 == 2 * v1' * v1' / 2 + 5 * v2' * v2' / 2

-- 彈性碰撞：等質量時交換速度
#guard elastic1D 1 4 1 0 == (0, 4)

-- 完全非彈性碰撞：共同速度
#guard perfectlyInelastic1D 2 6 4 0 == 2                       -- (2·6 + 4·0)/6 = 2

-- 質心與總動量：兩質點
def pA : Particle := ⟨"A", 2, [0, 0, 0], [1, 0, 0]⟩
def pB : Particle := ⟨"B", 4, [3, 0, 0], [-1, 0, 0]⟩
#guard totalMomentum [pA, pB] == [-2, 0, 0]
#guard centerOfMass [pA, pB] == [2, 0, 0]              -- (2·0 + 4·3)/6 = 2

-- 角動量 L = r × p：圓周上的質點
def pC : Particle := ⟨"C", 1, [1, 0, 0], [0, 2, 0]⟩
#guard pC.angMom == [0, 0, 2]

-- 動能
#guard pA.kinetic == 1                                  -- ½·2·1²

/-! ## 符號檢驗：Euler–Lagrange 方程 -/

def m : Expr := sym "m"
def k : Expr := sym "k"
def g : Expr := sym "g"
def l : Expr := sym "l"

-- 自由粒子 L = ½ m q̇²  ⇒  m q̈ = 0
#eval matchesEOM (eulerLagrange (Expr.mul (Expr.num (1/2)) (Expr.mul m (qdSym ^ 2))))
                 (Expr.mul m qddSym)

-- 諧振子 L = ½ m q̇² − ½ k q²  ⇒  m q̈ + k q = 0
#eval matchesEOM
  (eulerLagrange (Expr.sub (Expr.mul (Expr.num (1/2)) (Expr.mul m (qdSym ^ 2)))
                           (Expr.mul (Expr.num (1/2)) (Expr.mul k (qSym ^ 2)))))
  (Expr.add (Expr.mul m qddSym) (Expr.mul k qSym))

-- 單擺 L = ½ m l² q̇² + m g l cos q  ⇒  m l² q̈ + m g l sin q = 0
#eval matchesEOM
  (eulerLagrange (Expr.add (Expr.mul (Expr.num (1/2)) (Expr.mul m (Expr.mul (l ^ 2) (qdSym ^ 2))))
                           (Expr.mul (Expr.mul m (Expr.mul g l)) (Expr.cos qSym))))
  (Expr.add (Expr.mul (Expr.mul m (l ^ 2)) qddSym) (Expr.mul (Expr.mul m (Expr.mul g l)) (Expr.sin qSym)))

/-! ## 數值檢驗：RK4 -/

-- 諧振子（m = 1, k = 4，ω = 2）：週期 T = π，一個週期後回到初始狀態
#eval
  let T := 3.141592653589793
  let y := integrateODE (harmonicF 1 4) 0 (T / 2000) 2000 [1, 0]
  (Float.abs (y.getD 0 0 - 1) < 1e-8) && (Float.abs (y.getD 1 0) < 1e-8)

-- 諧振子能量守恆（10000 步，dt = 0.001）
#eval
  let y0 : FV := [1, 0]
  let y := integrateODE (harmonicF 1 4) 0 0.001 10000 y0
  Float.abs (fenergyHarmonic 1 4 y - fenergyHarmonic 1 4 y0) < 1e-9

-- 拋體（重力 g = 9.8，無阻尼）：射程 R = v₀² sin 2θ / g，v₀ = 10，θ = 30°
#eval
  let v0 := 10.0
  let θ := 0.5235987755982988
  let tf := 2 * v0 * Float.sin θ / 9.8
  let y := integrateODE (dampedProjectileF 9.8 0) 0 (tf / 2000) 2000 [0, 0, v0 * Float.cos θ, v0 * Float.sin θ]
  Float.abs (y.getD 0 0 - v0 * v0 * Float.sin (2 * θ) / 9.8) < 1e-6

-- 中心引力軌道：能量與角動量守恆（GM = 1，圓軌道初值 v = 1，r = 1）
#eval
  let y0 : FV := [1, 0, 0, 1]
  let y := integrateODE (centralGravityF 1) 0 0.001 20000 y0
  Float.abs (fenergyKepler 1 y - fenergyKepler 1 y0) < 1e-8 &&
  Float.abs (fangMom y - fangMom y0) < 1e-8

-- 阻尼拋體：阻尼使動能單調遞減（x 方向速度衰減 e^{−ct}）
#eval
  let y := integrateODE (dampedProjectileF 0 0.5) 0 0.001 1000 [0, 0, 2, 0]
  Float.abs (y.getD 2 0 - 2 * Float.exp (-0.5)) < 1e-8
