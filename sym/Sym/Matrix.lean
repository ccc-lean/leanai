import Sym.Calculus

namespace Sym

/-- 符號矩陣（列的列表）。 -/
structure Matrix where
  rows : List (List Expr)

namespace Matrix

def nrows (M : Matrix) : Nat := M.rows.length

def ncols (M : Matrix) : Nat := (M.rows.headD []).length

def ofRows (rs : List (List Expr)) : Matrix := ⟨rs⟩

def identity (n : Nat) : Matrix :=
  ⟨(List.range n).map (fun i => (List.range n).map (fun j => if i == j then Expr.num 1 else Expr.num 0))⟩

def get (M : Matrix) (i j : Nat) : Expr := (M.rows.getD i []).getD j (Expr.num 0)

def add (A B : Matrix) : Matrix := ⟨List.zipWith (fun r s => List.zipWith Expr.add r s) A.rows B.rows⟩

def dotE (u v : List Expr) : Expr :=
  (List.zipWith Expr.mul u v).foldl Expr.add (Expr.num 0)

def mul (A B : Matrix) : Matrix :=
  let cols := (List.range B.ncols).map (fun j => B.rows.map (fun r => r.getD j (Expr.num 0)))
  ⟨A.rows.map (fun r => cols.map (fun c => dotE r c))⟩

def transpose (M : Matrix) : Matrix :=
  ⟨(List.range M.ncols).map (fun j => M.rows.map (fun r => r.getD j (Expr.num 0)))⟩

def scale (c : Expr) (M : Matrix) : Matrix := ⟨M.rows.map (fun r => r.map (fun e => Expr.mul c e))⟩

def trace (M : Matrix) : Expr :=
  ((List.range M.nrows).map (fun i => M.get i i)).foldl Expr.add (Expr.num 0)

def dropAt (l : List Expr) (j : Nat) : List Expr :=
  ((List.range l.length).filter (fun i => i != j)).map (fun i => l.getD i (Expr.num 0))

/-- 去掉第 i 列與第 j 行後的子矩陣。 -/
def minor (M : Matrix) (i j : Nat) : Matrix :=
  ⟨((List.range M.nrows).filter (fun r => r != i)).map (fun r => dropAt (M.rows.getD r []) j)⟩

/-- 行列式原始形式（沿第一列展開）。 -/
partial def detRaw (M : Matrix) : Expr :=
  match M.rows with
  | [] => Expr.num 1
  | r0 :: _ =>
    let terms := (List.range r0.length).map (fun j =>
      let t := Expr.mul (r0.getD j (Expr.num 0)) (detRaw (M.minor 0 j))
      if j % 2 == 0 then t else Expr.neg t)
    terms.foldl Expr.add (Expr.num 0)

/-- 行列式（已化簡）。 -/
def det (M : Matrix) : Expr := normalize (detRaw M)

/-- 逆矩陣 = adj(M) / det(M)。 -/
def inverse (M : Matrix) : Matrix :=
  let d := det M
  let n := M.nrows
  ⟨(List.range n).map (fun i => (List.range n).map (fun j =>
    let sgn : Expr := if (i + j) % 2 == 0 then Expr.num 1 else Expr.num (-1)
    normalize (Expr.mul (Expr.mul sgn (detRaw (M.minor j i))) (Expr.inv d))))⟩

def simplify (M : Matrix) : Matrix := ⟨M.rows.map (fun r => r.map normalize)⟩

def gradient (f : Expr) (vs : List String) : List Expr := vs.map (fun v => normalize (diff v f))

def jacobian (fs : List Expr) (vs : List String) : Matrix :=
  ⟨fs.map (fun f => vs.map (fun v => normalize (diff v f)))⟩

def hessian (f : Expr) (vs : List String) : Matrix := jacobian (gradient f vs) vs

instance : ToString Matrix := ⟨fun M =>
  String.intercalate "\n" (M.rows.map (fun r => "[" ++ String.intercalate ", " (r.map toString) ++ "]"))⟩

end Matrix

end Sym
