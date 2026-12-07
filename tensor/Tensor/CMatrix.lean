import Tensor.Core
import Tensor.Ops
import Tensor.Linalg
import Tensor.UFunc
import Tensor.Shape
import Tensor.Matrix
import Tensor.Decomp
import Lib.Complex

namespace Tensor
namespace NDArray

/-! ## 複數矩陣運算與一般（複數）特徵分解 -/

/-- 實矩陣轉複數矩陣。 -/
def toComplex (a : NDArray Float) : NDArray Complex := a.map Complex.ofReal

/-- 複數矩陣乘純量。 -/
def cScale (a : NDArray Complex) (s : Complex) : NDArray Complex := a.map (· * s)

/-- 複數向量的 2 範數。 -/
def cNorm (v : NDArray Complex) : Float :=
  Float.sqrt (v.data.foldl (fun acc z => acc + z.absSq) 0.0)

/-- 複數矩陣—向量乘法。 -/
def cMatvec (a : NDArray Complex) (v : NDArray Complex) : Except String (NDArray Complex) := do
  unless a.ndim == 2 && v.ndim == 1 && a.shape[1]! == v.size do
    throw "cMatvec: 形狀不符"
  let m := a.shape[0]!
  let k := a.shape[1]!
  return { shape := #[m],
           data := (Array.range m).map fun i =>
             (Array.range k).foldl (fun acc j => acc + a.data[i * k + j]! * v.data[j]!) 0 }

def cFromRows (rows : Array (Array Complex)) : NDArray Complex :=
  let r := rows.size
  let c := if r == 0 then 0 else rows[0]!.size
  { shape := #[r, c], data := rows.foldl (· ++ ·) #[] }

def cIdentityRows (n : Nat) : Array (Array Complex) :=
  (Array.range n).map fun i =>
    (Array.range n).map fun j => Complex.ofReal (if i == j then 1.0 else 0.0)

def cMatmulRows (x y : Array (Array Complex)) : Array (Array Complex) :=
  let m := x.size
  let k := if m == 0 then 0 else x[0]!.size
  let n := if y.size == 0 then 0 else y[0]!.size
  (Array.range m).map fun i =>
    (Array.range n).map fun j =>
      (Array.range k).foldl (fun acc p => acc + x[i]![p]! * y[p]![j]!) 0

/-- 把二維複數陣列轉成「每列一個 Array」的形式。 -/
def toCRows (a : NDArray Complex) : Except String (Array (Array Complex)) := do
  unless a.ndim == 2 do
    throw "需要二維陣列"
  let r := a.shape[0]!
  let c := a.shape[1]!
  return (Array.range r).map fun i => a.data.extract (i * c) ((i + 1) * c)

/-! ### 複數線性方程組 -/

/-- 解複數線性方程組 A x = b（高斯消去 + 反向代回，以模長選主元）。 -/
def cSolve (a : NDArray Complex) (b : NDArray Complex) : Except String (NDArray Complex) := do
  unless a.ndim == 2 && a.shape[0]! == a.shape[1]! do
    throw "cSolve: A 需要方陣"
  unless b.ndim == 1 && b.size == a.shape[0]! do
    throw "cSolve: b 需要長度相符的一維陣列"
  let n := a.shape[0]!
  let mut m : Array (Array Complex) :=
    (Array.range n).map fun i =>
      a.data.extract (i * n) ((i + 1) * n) ++ #[b.data[i]!]
  for col in [0:n] do
    let mut best := col
    for r in [col:n] do
      if m[r]![col]!.abs > m[best]![col]!.abs then best := r
    if m[best]![col]!.abs < 1e-12 then
      throw "cSolve: 矩陣為奇異"
    if best != col then
      let tmp := m[col]!
      m := m.set! col m[best]!
      m := m.set! best tmp
    let pv := m[col]![col]!
    for r in [col + 1:n] do
      let factor := m[r]![col]! / pv
      m := m.set! r ((Array.range (n + 1)).map fun j => m[r]![j]! - factor * m[col]![j]!)
  let mut x : Array Complex := Array.replicate n 0
  for ii in [0:n] do
    let i := n - 1 - ii
    let mut s := m[i]![n]!
    for j in [i + 1:n] do
      s := s - m[i]![j]! * x[j]!
    x := x.set! i (s / m[i]![i]!)
  return { shape := #[n], data := x }

/-! ### 複數 Householder QR -/

/-- 複數 Householder QR 核心：回傳 (Q, R)，B = Q R，Q 為么矩陣、R 為上三角。 -/
def cQRRows (m0 : Array (Array Complex)) : Array (Array Complex) × Array (Array Complex) :=
  Id.run do
    let m := m0.size
    let n := if m == 0 then 0 else m0[0]!.size
    let mut r := m0
    let mut q := cIdentityRows m
    let kmax := if m == 0 then 0 else min (m - 1) n
    for k in [0:kmax] do
      let mut nx2 := 0.0
      for i in [k:m] do
        nx2 := nx2 + r[i]![k]!.absSq
      let nx := Float.sqrt nx2
      if nx < 1e-300 then continue
      -- Householder 向量 v = x - α e1，α = -e^{i arg(x0)} ‖x‖
      let x0 := r[k]![k]!
      let α : Complex :=
        if x0.absSq < 1e-300 then Complex.ofReal (-nx)
        else (x0.scale (1 / x0.abs)).scale (-nx)
      let mut v : Array Complex := Array.replicate m 0
      v := v.set! k (x0 - α)
      for i in [k + 1:m] do
        v := v.set! i (r[i]![k]!)
      let mut vvv := 0.0
      for i in [k:m] do
        vvv := vvv + v[i]!.absSq
      if vvv < 1e-300 then continue
      let β := 2.0 / vvv
      -- R ← H R：R[i][j] -= β v_i Σ_k conj(v_k) R[k][j]
      for j in [k:n] do
        let mut s : Complex := 0
        for i in [k:m] do
          s := s + v[i]!.conj * r[i]![j]!
        let s2 := s.scale β
        for i in [k:m] do
          r := r.set! i (r[i]!.set! j (r[i]![j]! - v[i]! * s2))
      -- Q ← Q H：Q[i][j] -= β (Σ_k Q[i][k] v_k) conj(v_j)
      for i in [0:m] do
        let mut t : Complex := 0
        for kk in [k:m] do
          t := t + q[i]![kk]! * v[kk]!
        let t2 := t.scale β
        for j in [0:m] do
          q := q.set! i (q[i]!.set! j (q[i]![j]! - t2 * v[j]!.conj))
    return (q, r)

/-- 複數 QR 分解，回傳 (Q, R) 使 B = Q R；需要列數 ≥ 行數。 -/
def cQR (b : NDArray Complex) : Except String (NDArray Complex × NDArray Complex) := do
  unless b.ndim == 2 do
    throw "cQR: 需要二維陣列"
  unless b.shape[0]! >= b.shape[1]! do
    throw "cQR: 需要列數 ≥ 行數"
  let (q, r) := cQRRows (← toCRows b)
  return (cFromRows q, cFromRows r)

/-! ### 特徵值（Wilkinson 位移 QR 演算法 + deflation） -/

/-- 帶 Wilkinson 位移與 deflation 的複數 QR 演算法，回傳所有特徵值（未排序）。
    對實矩陣轉過來的複數矩陣一體適用，共軛複數特徵值也會正確收斂。 -/
def cEigValsCore (z : Array (Array Complex)) (maxIter : Nat) : Except String (Array Complex) := do
  let mut work := z
  let mut k := z.size
  let mut eigs : Array Complex := #[]
  let mut iter := 0
  while k > 0 do
    if k == 1 then
      eigs := eigs.push work[0]![0]!
      break
    -- deflation：次對角線元素夠小時，對角線元素即為特徵值
    let tol := 1e-12 * (1.0 + work[k - 1]![k - 1]!.abs + work[k - 2]![k - 2]!.abs)
    if work[k - 1]![k - 2]!.abs < tol then
      eigs := eigs.push work[k - 1]![k - 1]!
      k := k - 1
      continue
    if iter >= maxIter then
      throw "eigC: QR 迭代未收斂（可能為病態矩陣）"
    -- Wilkinson 位移：尾端 2×2 子塊的特徵值中較接近 d 者（可能為複數）
    let a := work[k - 2]![k - 2]!
    let b := work[k - 2]![k - 1]!
    let c := work[k - 1]![k - 2]!
    let d := work[k - 1]![k - 1]!
    let tr := (a + d).scale 0.5
    let half := (a - d).scale 0.5
    let disc := Complex.sqrt (half * half + b * c)
    let lam1 := tr + disc
    let lam2 := tr - disc
    let μ := if (lam1 - d).abs < (lam2 - d).abs then lam1 else lam2
    -- 對前 k×k 子塊做一步帶位移的 QR：A - μI = QR；A ← RQ + μI
    let mut bMat := work.extract 0 k
    for i in [0:k] do
      bMat := bMat.set! i (bMat[i]!.set! i (bMat[i]![i]! - μ))
    let (q, r) := cQRRows bMat
    let rq := cMatmulRows r q
    for i in [0:k] do
      let mut row := rq[i]!
      row := row.set! i (row[i]! + μ)
      work := work.set! i row
    iter := iter + 1
  return eigs

/-- 一般實矩陣的全部特徵值（複數），模長遞減排列，類似 `np.linalg.eigvals(a)`
    的完整版（支援共軛複數特徵值）。 -/
def eigValsC (a : NDArray Float) : Except String (NDArray Complex) := do
  let n ← checkSquare a "eigValsC"
  let vals ← cEigValsCore (← toCRows (a.map Complex.ofReal)) (500 * n + 100)
  let sorted := vals.qsort (fun x y =>
    if x.abs == y.abs then x.re > y.re else x.abs > y.abs)
  return { shape := #[n], data := sorted }

/-! ### 一般特徵分解（複數） -/

/-- 一般實矩陣的完整特徵分解（複數）：回傳（特徵值、特徵向量矩陣），使
    A = V diag(λ) V⁻¹；特徵值按模長遞減排列，特徵向量以複數反迭代求得。
    共軛複數特徵值也支援，類似 `np.linalg.eig(a)` 的完整版。 -/
def eigC (a : NDArray Float) : Except String (NDArray Complex × NDArray Complex) := do
  let n ← checkSquare a "eigC"
  let zc := a.map Complex.ofReal
  let vals ← eigValsC a
  -- 反迭代：x ← (A - (λ+ε)I)⁻¹ x，數次後收斂到特徵向量
  let mut cols : Array (Array Complex) := Array.replicate n (Array.replicate n 0)
  for c in [0:n] do
    let μ := vals.data[c]! + ⟨1e-9, 1e-9⟩
    let amu ← NDArray.sub zc (cScale (cFromRows (cIdentityRows n)) μ)
    let mut x : NDArray Complex := { shape := #[n], data := Array.replicate n 1 }
    for _ in [0:3] do
      x ← cSolve amu x
      let nv := cNorm x
      x := x.map (·.scale (1 / nv))
    for r in [0:n] do
      cols := cols.set! r (cols[r]!.set! c x.data[r]!)
  return (vals, cFromRows cols)

end NDArray
end Tensor
