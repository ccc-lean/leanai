import Tensor.Core
import Tensor.Ops
import Tensor.Linalg
import Tensor.UFunc

namespace Tensor
namespace NDArray

/-! ## 矩陣運算（僅 Float；對齊 numpy.linalg 的常用功能） -/

/-! ### 建立與基本量 -/

/-- 矩陣—向量乘法，類似 `a @ v`。 -/
def matvec (a : NDArray Float) (v : NDArray Float) : Except String (NDArray Float) := do
  unless a.ndim == 2 && v.ndim == 1 && a.shape[1]! == v.size do
    throw "matvec: 形狀不符"
  let m := a.shape[0]!
  let k := a.shape[1]!
  return { shape := #[m],
           data := (Array.range m).map fun i =>
             (Array.range k).foldl (fun acc j => acc + a.data[i * k + j]! * v.data[j]!) 0.0 }

/-- 矩陣對角線總和，類似 `np.trace(a)`。 -/
def trace (a : NDArray Float) : Except String Float := do
  unless a.ndim == 2 do
    throw "trace: 需要二維陣列"
  let n := min a.shape[0]! a.shape[1]!
  return (Array.range n).foldl (fun acc i => acc + a.data[i * a.shape[1]! + i]!) 0.0

/-- 外積，類似 `np.outer(u, v)`。 -/
def outer (u v : NDArray Float) : Except String (NDArray Float) := do
  unless u.ndim == 1 && v.ndim == 1 do
    throw "outer: 需要一維陣列"
  let m := u.size
  let n := v.size
  return { shape := #[m, n],
           data := (Array.range (m * n)).map fun k => u.data[k / n]! * v.data[k % n]! }

/-- Kronecker 積，類似 `np.kron(a, b)`。 -/
def kron (a b : NDArray Float) : Except String (NDArray Float) := do
  unless a.ndim == 2 && b.ndim == 2 do
    throw "kron: 需要二維陣列"
  let (p, q) := (a.shape[0]!, a.shape[1]!)
  let (m, n) := (b.shape[0]!, b.shape[1]!)
  let data := (Array.range (p * m * q * n)).map fun k =>
    let i := k / (q * n)
    let j := k % (q * n)
    a.data[(i / m) * q + (j / n)]! * b.data[(i % m) * n + (j % n)]!
  return { shape := #[p * m, q * n], data := data }

/-! ### 範數 -/

/-- L2 範數（向量）或 Frobenius 範數（矩陣），類似 `np.linalg.norm(a)`。 -/
def norm (a : NDArray Float) : Float :=
  Float.sqrt (a.data.foldl (fun acc x => acc + x * x) 0.0)

/-- L1 範數（元素絕對值總和），類似 `np.linalg.norm(a, 1)`。 -/
def norm1 (a : NDArray Float) : Float :=
  a.data.foldl (fun acc x => acc + Float.abs x) 0.0

/-- 無窮範數（最大元素絕對值），類似 `np.linalg.norm(a, inf)`。 -/
def normInf (a : NDArray Float) : Float :=
  match maxAll (abs a) with | some v => v | none => 0.0

/-! ### 高斯消去核心 -/

/-- 把二維陣列轉成「每列一個 Array」的形式。 -/
def toRows (a : NDArray Float) : Except String (Array (Array Float)) := do
  unless a.ndim == 2 do
    throw "需要二維陣列"
  let r := a.shape[0]!
  let c := a.shape[1]!
  return (Array.range r).map fun i => a.data.extract (i * c) ((i + 1) * c)

/-- 帶部分軸選主元的高斯消去，回傳（列梯形式、行交換次數）。 -/
def gaussElim (m0 : Array (Array Float)) (tol : Float) : Array (Array Float) × Nat := Id.run do
  let mut m := m0
  let n := m.size
  let c := if n == 0 then 0 else m[0]!.size
  let mut swaps := 0
  let mut pivotRow := 0
  for col in [0:c] do
    if pivotRow >= n then break
    let mut best := pivotRow
    for r in [pivotRow:n] do
      if Float.abs m[r]![col]! > Float.abs m[best]![col]! then best := r
    if Float.abs m[best]![col]! <= tol then continue
    if best != pivotRow then
      let tmp := m[pivotRow]!
      m := m.set! pivotRow m[best]!
      m := m.set! best tmp
      swaps := swaps + 1
    let pv := m[pivotRow]![col]!
    for r in [pivotRow + 1:n] do
      let factor := m[r]![col]! / pv
      if factor != 0 then
        m := m.set! r ((Array.range c).map fun j => m[r]![j]! - factor * m[pivotRow]![j]!)
    pivotRow := pivotRow + 1
  return (m, swaps)

/-- 檢查是否為方陣。 -/
def checkSquare (a : NDArray Float) (who : String) : Except String Nat := do
  unless a.ndim == 2 && a.shape[0]! == a.shape[1]! do
    throw s!"{who}: 需要方陣，但得到形狀 {a.shape}"
  return a.shape[0]!

/-! ### 行列式、秩、反矩陣、線性方程組 -/

/-- 行列式，類似 `np.linalg.det(a)`。 -/
def det (a : NDArray Float) : Except String Float := do
  let n ← checkSquare a "det"
  let (u, swaps) := gaussElim (← toRows a) 1e-12
  let mut d := if swaps % 2 == 0 then 1.0 else -1.0
  for i in [0:n] do
    d := d * u[i]![i]!
  return d

/-- 秩（以容差 1e-10 判斷非零主元），類似 `np.linalg.matrix_rank(a)`。 -/
def matrixRank (a : NDArray Float) : Except String Nat := do
  let (u, _) := gaussElim (← toRows a) 1e-10
  return (u.filter (fun row => row.any (fun x => Float.abs x > 1e-10))).size

/-- 反矩陣（Gauss-Jordan 消去），奇異矩陣回傳錯誤，類似 `np.linalg.inv(a)`。 -/
def inv (a : NDArray Float) : Except String (NDArray Float) := do
  let n ← checkSquare a "inv"
  -- 擴增矩陣 [A | I]
  let mut m : Array (Array Float) :=
    (Array.range n).map fun i =>
      a.data.extract (i * n) ((i + 1) * n)
        ++ (Array.range n).map fun j => if i == j then 1.0 else 0.0
  let width := 2 * n
  for col in [0:n] do
    let mut best := col
    for r in [col:n] do
      if Float.abs m[r]![col]! > Float.abs m[best]![col]! then best := r
    if Float.abs m[best]![col]! < 1e-12 then
      throw "inv: 矩陣為奇異（行列式為 0）"
    if best != col then
      let tmp := m[col]!
      m := m.set! col m[best]!
      m := m.set! best tmp
    let pv := m[col]![col]!
    m := m.set! col (m[col]!.map (· / pv))
    for r in [0:n] do
      if r != col then
        let factor := m[r]![col]!
        if factor != 0 then
          m := m.set! r ((Array.range width).map fun j => m[r]![j]! - factor * m[col]![j]!)
  -- 取出右半
  let data := (Array.range n).flatMap fun i =>
    (m[i]!.extract n width)
  return { shape := #[n, n], data := data }

/-- 解線性方程組 A x = b（高斯消去 + 反向代回），類似 `np.linalg.solve(a, b)`。 -/
def solve (a : NDArray Float) (b : NDArray Float) : Except String (NDArray Float) := do
  let n ← checkSquare a "solve"
  unless b.ndim == 1 && b.size == n do
    throw "solve: b 需要長度相符的一維陣列"
  -- 擴增矩陣 [A | b]
  let mut m : Array (Array Float) :=
    (Array.range n).map fun i =>
      a.data.extract (i * n) ((i + 1) * n) ++ #[b.data[i]!]
  for col in [0:n] do
    let mut best := col
    for r in [col:n] do
      if Float.abs m[r]![col]! > Float.abs m[best]![col]! then best := r
    if Float.abs m[best]![col]! < 1e-12 then
      throw "solve: 矩陣為奇異"
    if best != col then
      let tmp := m[col]!
      m := m.set! col m[best]!
      m := m.set! best tmp
    let pv := m[col]![col]!
    for r in [col + 1:n] do
      let factor := m[r]![col]! / pv
      if factor != 0 then
        m := m.set! r ((Array.range (n + 1)).map fun j => m[r]![j]! - factor * m[col]![j]!)
  -- 反向代回
  let mut x : Array Float := Array.replicate n 0.0
  for ii in [0:n] do
    let i := n - 1 - ii
    let mut s := m[i]![n]!
    for j in [i + 1:n] do
      s := s - m[i]![j]! * x[j]!
    x := x.set! i (s / m[i]![i]!)
  return { shape := #[n], data := x }

/-! ### 分解 -/

/-- Cholesky 分解：回傳下三角 L 使 L Lᵀ = a；需要對稱正定矩陣，類似 `np.linalg.cholesky(a)`。 -/
def cholesky (a : NDArray Float) : Except String (NDArray Float) := do
  let n ← checkSquare a "cholesky"
  -- 對稱檢查
  let asym := (Array.range (n * n)).foldl (fun acc k =>
    let i := k / n
    let j := k % n
    max acc (Float.abs (a.data[k]! - a.data[j * n + i]!))) 0.0
  unless asym < 1e-9 do
    throw "cholesky: 矩陣不對稱"
  let mut rows : Array (Array Float) := Array.replicate n (Array.replicate n 0.0)
  for i in [0:n] do
    for j in [0:i + 1] do
      let mut s := a.data[i * n + j]!
      for k in [0:j] do
        s := s - rows[i]![k]! * rows[j]![k]!
      let v ←
        if i == j then
          if s <= 0 then throw "cholesky: 矩陣不是正定"
          else pure (Float.sqrt s)
        else pure (s / rows[j]![j]!)
      rows := rows.set! i (rows[i]!.set! j v)
  return { shape := #[n, n], data := rows.foldl (· ++ ·) #[] }

/-! ### 特徵值（近似） -/

/-- 冪迭代求主特徵值（Rayleigh 商）與特徵向量；`iters` 為迭代次數，類似
    `np.linalg.eig` 只取絕對值最大特徵值的近似版本。 -/
def eigMax (a : NDArray Float) (iters : Nat) : Except String (Float × NDArray Float) := do
  let n ← checkSquare a "eigMax"
  let mut v : NDArray Float := { shape := #[n], data := Array.replicate n 1.0 }
  for _ in [0:iters] do
    let w ← matvec a v
    let nv := norm w
    if nv == 0 then
      throw "eigMax: A 乘上初始向量為 0，請改變迭代次數或矩陣"
    v := w.scale (1 / nv)
  let av ← matvec a v
  let eigval ← dot v av
  return (eigval, v)

end NDArray
end Tensor
