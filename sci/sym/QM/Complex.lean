/-!
# 精確複數（有理數的 Gaussian 數）與線性代數

複數 a + bi，a、b ∈ ℚ。向量為 `List C`，矩陣為 `List (List C)`（列優先）。
所有運算皆為精確的，因此 Pauli 代數、交換子等恆等式可以用 `==` 直接驗證。
-/

namespace QM

structure C where
  re : Rat
  im : Rat
  deriving BEq, Repr, Inhabited

namespace C

def zero : C := ⟨0, 0⟩
def one : C := ⟨1, 0⟩
def i : C := ⟨0, 1⟩

instance : Add C := ⟨fun a b => ⟨a.re + b.re, a.im + b.im⟩⟩
instance : Sub C := ⟨fun a b => ⟨a.re - b.re, a.im - b.im⟩⟩
instance : Neg C := ⟨fun a => ⟨-a.re, -a.im⟩⟩
instance : Mul C := ⟨fun a b => ⟨a.re * b.re - a.im * b.im, a.re * b.im + a.im * b.re⟩⟩
instance : OfNat C n := ⟨⟨(n : Rat), 0⟩⟩

/-- 共軛複數。 -/
def conj (a : C) : C := ⟨a.re, -a.im⟩

/-- |a|² = a·conj(a) 的實部。 -/
def normSq (a : C) : Rat := a.re * a.re + a.im * a.im

instance : ToString C := ⟨fun a =>
  if a.im == 0 then toString a.re
  else if a.re == 0 then toString a.im ++ "i"
  else toString a.re ++ (if a.im < 0 then " - " ++ toString (-a.im) else " + " ++ toString a.im) ++ "i"⟩

end C

abbrev Vec := List C
abbrev Mat := List (List C)

def vget (v : Vec) (i : Nat) : C := v.getD i 0
def mget (A : Mat) (i j : Nat) : C := (A.getD i []).getD j 0

/-- 內積 ⟨u|v⟩ = Σ conj(u_i) v_i。 -/
def vdot (u v : Vec) : C :=
  (List.zip u v).foldl (fun acc p => acc + p.1.conj * p.2) 0

/-- 向量範數平方 ⟨v|v⟩（有理數）。 -/
def vnormSq (v : Vec) : Rat := (vdot v v).re

def dotPlain (a b : List C) : C :=
  (List.zip a b).foldl (fun acc p => acc + p.1 * p.2) 0

def ncols (A : Mat) : Nat := (A.headD []).length

def mmul (A B : Mat) : Mat :=
  let m := ncols B
  let col (j : Nat) : List C := B.map (fun r => r.getD j 0)
  A.map (fun r => (List.range m).map (fun j => dotPlain r (col j)))

def madd (A B : Mat) : Mat := List.zipWith (fun r s => List.zipWith (· + ·) r s) A B

def mscale (c : C) (A : Mat) : Mat := A.map (fun r => r.map (fun x => c * x))

def dagger (A : Mat) : Mat :=
  (List.range (ncols A)).map (fun j => A.map (fun r => (r.getD j 0).conj))

/-- Kronecker（張量）積。 -/
def kron (A B : Mat) : Mat :=
  A.foldr (fun ar acc =>
    (B.map (fun br => ar.foldr (fun aij rowAcc => (br.map (fun b => aij * b)) ++ rowAcc) [])) ++ acc) []

def mapply (A : Mat) (v : Vec) : Vec := A.map (fun r => dotPlain r v)

def trace (A : Mat) : C :=
  (List.range A.length).foldl (fun acc i => acc + mget A i i) 0

def ident (n : Nat) : Mat :=
  (List.range n).map (fun i => (List.range n).map (fun j => if i == j then 1 else 0))

/-- 外積 |u⟩⟨v|。 -/
def outer (u v : Vec) : Mat :=
  u.map (fun ui => v.map (fun vj => ui * vj.conj))

/-- 交換子 [A, B] = AB − BA。 -/
def comm (A B : Mat) : Mat := madd (mmul A B) (mscale (-1) (mmul B A))

/-- 反交換子 {A, B} = AB + BA。 -/
def acomm (A B : Mat) : Mat := madd (mmul A B) (mmul B A)

/-- 單位矩陣判定：A = I（精確）。 -/
def isIdentity (A : Mat) : Bool := A == ident A.length

def isHermitian (A : Mat) : Bool := A == dagger A

def isUnitary (A : Mat) : Bool := isIdentity (mmul (dagger A) A)

end QM
