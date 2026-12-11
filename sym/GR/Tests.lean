import GR.Examples
open GR Sym

/-- 數值比較：|a − b| ≤ tol。 -/
def near (a b : Float) : Bool := Float.abs (a - b) ≤ 1e-9

/-- 球面（a = 2，θ = 1）的 Ricci 張量應為 (1/a²) g_{ab}。 -/
def sphereEnv : List (String × Float) := [("a", 2.0), ("th", 1.0), ("ph", 0.3)]
def sphereRicciOK : Bool :=
  let R := ricci sphere2
  let ok := (List.range 2).all (fun i => (List.range 2).all (fun j =>
    near (evalWith sphereEnv (ricciAt R i j))
      (evalWith sphereEnv (sphere2.gAt i j) / 4)))
  ok

/-- 二維的愛因斯坦張量恆為零。 -/
def sphereEinsteinOK : Bool :=
  (einstein sphere2).all (fun row => row.all (fun e => near (evalWith sphereEnv e) 0))

/-- 平面極座標的測地線：a^r = r·v_θ²（因為 Γ^r_{θθ} = −r）。 -/
def polarGeodesicOK : Bool :=
  let acc := geodesicAccel polarPlane
  let env : List (String × Float) := [("r", 2.0), ("v_th", 0.7), ("v_r", 0.1)]
  near (evalWith env (acc.getD 0 (Expr.num 0))) (2.0 * 0.7 * 0.7)

/-- 平面極座標中，V = (r, 0) 的散度為 2。 -/
def polarDivergenceOK : Bool :=
  let V := [x "r", Expr.num 0]
  near (evalWith [("r", 2.0)] (divergence polarPlane V)) 2.0

#eval sphereRicciOK
#eval sphereEinsteinOK
#eval polarGeodesicOK
#eval polarDivergenceOK
#eval (ricci sphere2).map (fun row => row.map (fun e => evalWith sphereEnv e))
#eval toString (geodesicAccel sphere2)
