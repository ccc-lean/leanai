import Sym.Calculus

/-!
# 向量分析：梯度、散度、旋度、拉普拉斯

使用正交曲線座標 (q₁, q₂, q₃) 與尺度因子 (h₁, h₂, h₃)，弧長元素 dsᵢ = hᵢ dqᵢ：

- grad f = Σ (1/hᵢ) ∂f/∂qᵢ êᵢ
- div A = 1/(h₁h₂h₃) [∂₁(h₂h₃A₁) + ∂₂(h₃h₁A₂) + ∂₃(h₁h₂A₃)]
- curl A = 1/(h₂h₃)[∂₂(h₃A₃) − ∂₃(h₂A₂)] ê₁ + (循環)
- lap f = div(grad f)

笛卡兒座標取 h = (1,1,1)。柱座標 (ρ,φ,z) 取 h = (1, ρ, 1)，
球座標 (r,θ,φ) 取 h = (1, r, r sin θ)。
-/

namespace Sym

/-- 座標系：座標名稱與尺度因子（三維）。 -/
structure Coords where
  names : List String
  scales : List Expr

def cartesianCoords : Coords := ⟨["x", "y", "z"], [1, 1, 1]⟩

def cylindrical : Coords :=
  ⟨["rho", "phi", "z"], [1, sym "rho", 1]⟩

def spherical : Coords :=
  ⟨["r", "th", "ph"], [1, sym "r", sym "r" * Expr.sin (sym "th")]⟩

/-- 第 i 個座標名稱與尺度因子（越界回傳預設值）。 -/
def Coords.name (C : Coords) (i : Nat) : String := C.names.getD i ""
def Coords.h (C : Coords) (i : Nat) : Expr := C.scales.getD i 1

/-- 對第 i 個座標微分。 -/
def dq (C : Coords) (i : Nat) (e : Expr) : Expr := diff (C.name i) e

/-- 梯度：回傳 (∇f)ᵢ 的三個分量（以座標基底表示）。 -/
def gradient (C : Coords) (f : Expr) : List Expr :=
  (List.range 3).map (fun i => normalize (Expr.mul (Expr.inv (C.h i)) (dq C i f)))

/-- 散度 ∇·A。A 為三個分量的列表。 -/
def divergence (C : Coords) (A : List Expr) : Expr :=
  let a (i : Nat) : Expr := A.getD i 0
  let h1 := C.h 0
  let h2 := C.h 1
  let h3 := C.h 2
  let t1 := dq C 0 (Expr.mul (Expr.mul h2 h3) (a 0))
  let t2 := dq C 1 (Expr.mul (Expr.mul h3 h1) (a 1))
  let t3 := dq C 2 (Expr.mul (Expr.mul h1 h2) (a 2))
  normalize (Expr.mul (Expr.inv (Expr.mul (Expr.mul h1 h2) h3)) (Expr.add (Expr.add t1 t2) t3))

/-- 旋度 ∇×A（三個分量）。 -/
def curl (C : Coords) (A : List Expr) : List Expr :=
  let a (i : Nat) : Expr := A.getD i 0
  let h1 := C.h 0
  let h2 := C.h 1
  let h3 := C.h 2
  let c1 := Expr.sub (dq C 1 (Expr.mul h3 (a 2))) (dq C 2 (Expr.mul h2 (a 1)))
  let c2 := Expr.sub (dq C 2 (Expr.mul h1 (a 0))) (dq C 0 (Expr.mul h3 (a 2)))
  let c3 := Expr.sub (dq C 0 (Expr.mul h2 (a 1))) (dq C 1 (Expr.mul h1 (a 0)))
  [normalize (Expr.mul (Expr.inv (Expr.mul h2 h3)) c1),
   normalize (Expr.mul (Expr.inv (Expr.mul h3 h1)) c2),
   normalize (Expr.mul (Expr.inv (Expr.mul h1 h2)) c3)]

/-- 拉普拉斯 ∇²f = ∇·(∇f)。 -/
def laplacian (C : Coords) (f : Expr) : Expr := divergence C (gradient C f)

/-- 笛卡兒座標下的位置向量 r⃗ = (x, y, z)。 -/
def positionCart : List Expr := [sym "x", sym "y", sym "z"]

end Sym
