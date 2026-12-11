/-!
# 牛頓力學（精確有理數）

- 向量：`Vq = List Rat`，支援加減、純量乘、內積、三維外積
- 質點：質量、位置、速度；動量、動能、質心、角動量
- 等加速度運動的精確位置與速度（恆力下的牛頓第二定律）
- 一維碰撞：彈性與完全非彈性（精確）
-/

namespace NM

/-- 有理數向量。 -/
abbrev Vq := List Rat

def vget (a : Vq) (i : Nat) : Rat := a.getD i 0

def vadd (a b : Vq) : Vq := List.zipWith (· + ·) a b
def vsub (a b : Vq) : Vq := List.zipWith (· - ·) a b
def vscale (c : Rat) (a : Vq) : Vq := a.map (fun x => c * x)
def vdot (a b : Vq) : Rat := (List.zipWith (· * ·) a b).foldl (· + ·) 0
def vnorm2 (a : Vq) : Rat := vdot a a
def vzero (n : Nat) : Vq := List.replicate n 0

/-- 三維外積 a × b。 -/
def cross (a b : Vq) : Vq :=
  [vget a 1 * vget b 2 - vget a 2 * vget b 1,
   vget a 2 * vget b 0 - vget a 0 * vget b 2,
   vget a 0 * vget b 1 - vget a 1 * vget b 0]

/-- 質點。 -/
structure Particle where
  name : String
  mass : Rat
  pos : Vq
  vel : Vq

def Particle.momentum (p : Particle) : Vq := vscale p.mass p.vel

def Particle.kinetic (p : Particle) : Rat := p.mass * vnorm2 p.vel / 2

/-- 角動量 L = r × p（相對於原點）。 -/
def Particle.angMom (p : Particle) : Vq := cross p.pos p.momentum

def totalMomentum (ps : List Particle) : Vq :=
  ps.foldl (fun acc p => vadd acc p.momentum) (vzero 3)

def totalKinetic (ps : List Particle) : Rat := ps.foldl (fun acc p => acc + p.kinetic) 0

def totalMass (ps : List Particle) : Rat := ps.foldl (fun acc p => acc + p.mass) 0

/-- 質心 Σ m r / Σ m。 -/
def centerOfMass (ps : List Particle) : Vq :=
  vscale (1 / totalMass ps) (ps.foldl (fun acc p => vadd acc (vscale p.mass p.pos)) (vzero 3))

def totalAngMom (ps : List Particle) : Vq :=
  ps.foldl (fun acc p => vadd acc p.angMom) (vzero 3)

/-! ## 恆力下的等加速度運動（精確） -/

/-- 等加速度運動的位置 r(t) = r₀ + v₀ t + a t²/2。 -/
def uniformPos (r0 v0 a : Vq) (t : Rat) : Vq :=
  vadd (vadd r0 (vscale t v0)) (vscale (t * t / 2) a)

/-- 等加速度運動的速度 v(t) = v₀ + a t。 -/
def uniformVel (v0 a : Vq) (t : Rat) : Vq := vadd v0 (vscale t a)

/-! ## 一維碰撞（精確） -/

/-- 彈性碰撞後的速度 (v₁', v₂')。 -/
def elastic1D (m1 v1 m2 v2 : Rat) : Rat × Rat :=
  (((m1 - m2) * v1 + 2 * m2 * v2) / (m1 + m2),
   ((m2 - m1) * v2 + 2 * m1 * v1) / (m1 + m2))

/-- 完全非彈性碰撞後的共同速度。 -/
def perfectlyInelastic1D (m1 v1 m2 v2 : Rat) : Rat := (m1 * v1 + m2 * v2) / (m1 + m2)

end NM
