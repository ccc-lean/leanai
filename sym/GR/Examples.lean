import GR.Core
open GR Sym

def x (s : String) : Expr := sym s

/-- 平面的極座標：g = diag(1, r²)，R = 0。 -/
def polarPlane : Metric := {
  name := "平面（極座標）", coords := ["r", "th"],
  g := [[1, 0], [0, x "r" ^ 2]] }

/-- 半徑 a 的二維球面：g = diag(a², a² sin²θ)，R = 2/a²。 -/
def sphere2 : Metric := {
  name := "二維球面", coords := ["th", "ph"],
  g := [[x "a" ^ 2, 0], [0, x "a" ^ 2 * Expr.sin (x "th") ^ 2]] }

/-- 史瓦西度量（G = c = 1）：座標 (t, r, θ, φ)。 -/
def schwarzschild : Metric := {
  name := "史瓦西", coords := ["t", "r", "th", "ph"],
  g := [[-(1 - 2 * x "M" / x "r"), 0, 0, 0],
        [0, 1 / (1 - 2 * x "M" / x "r"), 0, 0],
        [0, 0, x "r" ^ 2, 0],
        [0, 0, 0, x "r" ^ 2 * Expr.sin (x "th") ^ 2]] }

-- 1. 平面極座標：Ricci 純量應為 0
#eval toString (ricciScalar polarPlane)

-- 2. 二維球面：R = 2/a²；a = 2 時應為 0.5
#eval evalWith [("a", 2.0), ("th", 1.0)] (ricciScalar sphere2)

-- 3. 史瓦西：克氏符號 Γ^t_{tr} = M/(r(r−2M))；M=1, r=3 時為 1/3
#eval evalWith [("M", 1.0), ("r", 3.0), ("th", 1.0)] (get3 (christoffel schwarzschild) 0 0 1)
