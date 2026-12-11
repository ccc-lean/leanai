import QM.Core

/-!
# 數值時間演化（Float）

薛丁格方程 iħ dψ/dt = Hψ（取 ħ = 1），以四階 Runge–Kutta 積分。
用於含無理數的情形，例如 Rabi 振盪。
-/

namespace QM

structure FC where
  re : Float
  im : Float

namespace FC
instance : Add FC := ⟨fun a b => ⟨a.re + b.re, a.im + b.im⟩⟩
instance : Mul FC := ⟨fun a b => ⟨a.re * b.re - a.im * b.im, a.re * b.im + a.im * b.re⟩⟩
instance : HMul Float FC FC := ⟨fun s a => ⟨s * a.re, s * a.im⟩⟩
def zero : FC := ⟨0, 0⟩
end FC

abbrev FVec := List FC
abbrev FMat := List (List FC)

def toFC (c : C) : FC := ⟨Float.ofInt c.re.num / Float.ofNat c.re.den, Float.ofInt c.im.num / Float.ofNat c.im.den⟩

def fvDot (a b : List FC) : FC :=
  (List.zip a b).foldl (fun acc p => acc + p.1 * p.2) FC.zero

def fmApply (H : FMat) (ψ : FVec) : FVec := H.map (fun r => fvDot r ψ)

/-- 右端項 −i H ψ。 -/
def rhs (H : FMat) (ψ : FVec) : FVec :=
  (fmApply H ψ).map (fun z => (⟨z.im, -z.re⟩ : FC))

def fvAdd (a b : FVec) : FVec := List.zipWith (· + ·) a b
def fvScale (s : Float) (a : FVec) : FVec := a.map (fun z => s * z)

/-- 一步 RK4。 -/
def rk4Step (H : FMat) (dt : Float) (ψ : FVec) : FVec :=
  let k1 := rhs H ψ
  let k2 := rhs H (fvAdd ψ (fvScale (dt / 2) k1))
  let k3 := rhs H (fvAdd ψ (fvScale (dt / 2) k2))
  let k4 := rhs H (fvAdd ψ (fvScale dt k3))
  let sum := fvAdd (fvAdd k1 (fvScale 2 k2)) (fvAdd (fvScale 2 k3) k4)
  fvAdd ψ (fvScale (dt / 6) sum)

/-- 演化 steps 步，總時間 steps·dt。 -/
def evolve (H : FMat) (dt : Float) (steps : Nat) (ψ : FVec) : FVec :=
  (List.range steps).foldl (fun s _ => rk4Step H dt s) ψ

/-- 演化到總時間 T（步數為 round(T/dt)）。 -/
def evolveTo (H : FMat) (dt T : Float) (ψ : FVec) : FVec :=
  evolve H dt (Float.round (T / dt)).toUInt64.toNat ψ

def fnormSq (ψ : FVec) : Float := (ψ.map (fun z => z.re * z.re + z.im * z.im)).foldl (· + ·) 0

/-- 基底 k 的機率 |ψ_k|²（歸一化前提下）。 -/
def fprob (ψ : FVec) (k : Nat) : Float :=
  let z := ψ.getD k FC.zero
  z.re * z.re + z.im * z.im

end QM
