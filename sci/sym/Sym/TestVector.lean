import Sym
open Sym

def X : Expr := sym "x"
def Y : Expr := sym "y"
def Z : Expr := sym "z"
def C := cartesianCoords

-- 一般向量場 F = (y z², x z, x y + z)
def F : List Expr := [Y * Z ^ 2, X * Z, X * Y + Z]
-- 一般純量場
def f : Expr := X ^ 2 * Y + Expr.sin Z

-- 恆等式：div(curl F) = 0
#guard divergence C (curl C F) == 0
-- 恆等式：curl(grad f) = 0（每個分量）
#guard (curl C (gradient C f)).all (fun e => e == 0)
-- 位置向量 r⃗ = (x, y, z)：div r⃗ = 3，curl r⃗ = 0
#guard divergence C positionCart == 3
#guard (curl C positionCart).all (fun e => e == 0)
-- 笛卡兒拉普拉斯：∇²(x²y + sin z) = 2y − sin z
#guard equiv (laplacian C f) (2 * Y - Expr.sin Z)
-- 球座標：∇²(r²) = 6（三維）
#guard equiv (laplacian spherical (sym "r" ^ 2)) 6
-- 柱座標：∇²(ρ²) = 4（二維拋物面在三維中）
#guard equiv (laplacian cylindrical (sym "rho" ^ 2)) 4
-- 球座標梯度：∇(r²) = (2r, 0, 0)
#guard equiv (gradient spherical (sym "r" ^ 2)).head! (2 * sym "r")
#guard equiv ((gradient spherical (sym "r" ^ 2)).getD 1 1) 0

-- 球座標散度：A = r̂ r（即 A_r = r²）⇒ div = 4r
#guard equiv (divergence spherical [sym "r" ^ 2, 0, 0]) (4 * sym "r")

-- 負例：div(curl F) ≠ 1
#guard !(divergence C (curl C F) == 1)
