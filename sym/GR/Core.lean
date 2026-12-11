import Sym

/-!
# GR：微分幾何與廣義相對論（類似 sympy.diffgeom 的符號套件）

- 度量 `Metric`：座標名稱與度量矩陣 g_{ab}（符號表達式）
- 逆度量 g^{ab}、克氏符號 Γ^a_{bc}、黎曼張量 R^a_{bcd}
- Ricci 張量 R_{bd}、Ricci 純量 R、愛因斯坦張量 G_{ab}
- 測地線加速度、向量場的協變導數與散度

所有量皆為符號表達式，可用 `Sym.eval` 做數值檢驗。
-/

namespace GR

open Sym

/-- 度量：座標名稱與 n×n 的度量矩陣 g_{ab}。 -/
structure Metric where
  name : String
  coords : List String
  g : List (List Expr)

namespace Metric

def dim (M : Metric) : Nat := M.coords.length

def gAt (M : Metric) (i j : Nat) : Expr := (M.g.getD i []).getD j (Expr.num 0)

def xName (M : Metric) (i : Nat) : String := M.coords.getD i ""

/-- 對第 i 個座標的偏導數（化簡後）。 -/
def dC (M : Metric) (i : Nat) (e : Expr) : Expr := normalize (diff (M.xName i) e)

/-- 逆度量 g^{ab}（列表形式）。 -/
def inverse (M : Metric) : List (List Expr) := (Matrix.inverse (Matrix.ofRows M.g)).rows

end Metric

/-- 對索引列表求和。 -/
def sumOver (l : List Nat) (f : Nat → Expr) : Expr :=
  l.foldl (fun acc i => Expr.add acc (f i)) (Expr.num 0)

/-- 三維列表的存取：T[a][b][c]。 -/
def get3 (T : List (List (List Expr))) (a b c : Nat) : Expr :=
  ((T.getD a []).getD b []).getD c (Expr.num 0)

/-- 克氏符號 Γ^a_{bc}，回傳 T[a][b][c]。 -/
def christoffel (M : Metric) : List (List (List Expr)) :=
  let idx := List.range M.dim
  let Gi := M.inverse
  idx.map (fun a => idx.map (fun b => idx.map (fun c =>
    let inner := fun (d : Nat) =>
      Expr.mul (((Gi.getD a []).getD d (Expr.num 0))) (
        Expr.sub (Expr.add (M.dC b (M.gAt d c)) (M.dC c (M.gAt d b))) (M.dC d (M.gAt b c)))
    normalize (Expr.mul (Expr.num ((1 : Rat) / 2)) (sumOver idx inner)))))

/-- 黎曼張量 R^a_{bcd} = ∂_c Γ^a_{db} − ∂_d Γ^a_{cb} + Γ^a_{ce}Γ^e_{db} − Γ^a_{de}Γ^e_{cb}。 -/
def riemannEntry (M : Metric) (Γ : List (List (List Expr))) (a b c d : Nat) : Expr :=
  let idx := List.range M.dim
  let quad := sumOver idx (fun e =>
    Expr.sub (Expr.mul (get3 Γ a c e) (get3 Γ e d b)) (Expr.mul (get3 Γ a d e) (get3 Γ e c b)))
  normalize (Expr.add (Expr.sub (M.dC c (get3 Γ a d b)) (M.dC d (get3 Γ a c b))) quad)

/-- Ricci 張量 R_{bd} = Σ_a R^a_{bad}，回傳 R[b][d]。 -/
def ricci (M : Metric) : List (List Expr) :=
  let idx := List.range M.dim
  let Γ := christoffel M
  idx.map (fun b => idx.map (fun d => normalize (sumOver idx (fun a => riemannEntry M Γ a b a d))))

def ricciAt (R : List (List Expr)) (b d : Nat) : Expr := (R.getD b []).getD d (Expr.num 0)

/-- Ricci 純量 R = g^{bd} R_{bd}。 -/
def ricciScalar (M : Metric) : Expr :=
  let idx := List.range M.dim
  let Ric := ricci M
  let Gi := M.inverse
  normalize (sumOver idx (fun b => sumOver idx (fun d =>
    Expr.mul (((Gi.getD b []).getD d (Expr.num 0))) (ricciAt Ric b d))))

/-- 愛因斯坦張量 G_{ab} = R_{ab} − (1/2) R g_{ab}。 -/
def einstein (M : Metric) : List (List Expr) :=
  let idx := List.range M.dim
  let Ric := ricci M
  let R := ricciScalar M
  idx.map (fun a => idx.map (fun b =>
    normalize (Expr.sub (ricciAt Ric a b)
      (Expr.mul (Expr.mul (Expr.num ((1 : Rat) / 2)) R) (M.gAt a b)))))

/-- 測地線加速度 a^a = −Γ^a_{bc} v^b v^c，速度分量記為 v_座標名。 -/
def geodesicAccel (M : Metric) : List Expr :=
  let idx := List.range M.dim
  let Γ := christoffel M
  let v (b : Nat) : Expr := Expr.var ("v_" ++ M.xName b)
  idx.map (fun a => normalize (Expr.neg (sumOver idx (fun b => sumOver idx (fun c =>
    Expr.mul (get3 Γ a b c) (Expr.mul (v b) (v c)))))))

/-- 向量場 V^a 的協變導數 ∇_b V^a = ∂_b V^a + Γ^a_{bc} V^c，回傳 D[a][b]。 -/
def covDerivVector (M : Metric) (V : List Expr) : List (List Expr) :=
  let idx := List.range M.dim
  let Γ := christoffel M
  let Vat (i : Nat) : Expr := V.getD i (Expr.num 0)
  idx.map (fun a => idx.map (fun b => normalize (Expr.add (M.dC b (Vat a))
    (sumOver idx (fun c => Expr.mul (get3 Γ a b c) (Vat c))))))

/-- 向量場的散度 ∇_a V^a。 -/
def divergence (M : Metric) (V : List Expr) : Expr :=
  let D := covDerivVector M V
  let idx := List.range M.dim
  normalize (sumOver idx (fun a => (D.getD a []).getD a (Expr.num 0)))

/-- 數值求值（Float）：環境由 (變數名, 值) 列表給定。 -/
def evalWith (env : List (String × Float)) (e : Expr) : Float :=
  Sym.eval (fun s => (env.lookup s).getD 0) e

end GR
