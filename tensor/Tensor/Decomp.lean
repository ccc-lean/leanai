import Tensor.Core
import Tensor.Ops
import Tensor.Linalg
import Tensor.UFunc
import Tensor.Shape
import Tensor.Matrix

namespace Tensor
namespace NDArray

/-! ## 矩陣分解（僅 Float；對齊 numpy.linalg 的 QR、LU、SVD、eig） -/

/-- 由「每列一個 Array」組回二維 NDArray。 -/
def fromRows (rows : Array (Array Float)) : NDArray Float :=
  let r := rows.size
  let c := if r == 0 then 0 else rows[0]!.size
  { shape := #[r, c], data := rows.foldl (· ++ ·) #[] }

/-- n 階單位矩陣的「每列一個 Array」形式。 -/
def identityRows (n : Nat) : Array (Array Float) :=
  (Array.range n).map fun i => (Array.range n).map fun j => if i == j then 1.0 else 0.0

/-- 以「每列一個 Array」的形式做矩陣乘法。 -/
def matmulRows (x y : Array (Array Float)) : Array (Array Float) :=
  let m := x.size
  let k := if m == 0 then 0 else x[0]!.size
  let n := if y.size == 0 then 0 else y[0]!.size
  (Array.range m).map fun i =>
    (Array.range n).map fun j =>
      (Array.range k).foldl (fun acc p => acc + x[i]![p]! * y[p]![j]!) 0.0

/-! ### QR 分解（Householder 反射） -/

/-- QR 分解核心：回傳 (Q, R)，A = Q R，Q 為正交矩陣、R 為上三角。 -/
def qrRows (m0 : Array (Array Float)) : Array (Array Float) × Array (Array Float) := Id.run do
  let m := m0.size
  let n := if m == 0 then 0 else m0[0]!.size
  let mut r := m0
  let mut q := identityRows m
  let kmax := if m == 0 then 0 else min (m - 1) n
  for k in [0:kmax] do
    -- ‖x‖²，x 為第 k 行對角線以下的部分
    let mut nx2 := 0.0
    for i in [k:m] do
      nx2 := nx2 + r[i]![k]! * r[i]![k]!
    let nx := Float.sqrt nx2
    if nx < 1e-300 then continue
    -- Householder 向量 v = x - α e1，α = -sign(x0)‖x‖
    let α := if r[k]![k]! > 0 then -nx else nx
    let mut v : Array Float := Array.replicate m 0.0
    v := v.set! k (r[k]![k]! - α)
    for i in [k + 1:m] do
      v := v.set! i (r[i]![k]!)
    let mut vv := 0.0
    for i in [k:m] do
      vv := vv + v[i]! * v[i]!
    if vv < 1e-300 then continue
    -- R ← H R（只影響第 k 行以後）
    for j in [k:n] do
      let mut s := 0.0
      for i in [k:m] do
        s := s + v[i]! * r[i]![j]!
      let s2 := 2 * s / vv
      for i in [k:m] do
        r := r.set! i (r[i]!.set! j (r[i]![j]! - s2 * v[i]!))
    -- Q ← Q H
    for j in [0:m] do
      let mut s := 0.0
      for i in [k:m] do
        s := s + v[i]! * q[i]![j]!
      let s2 := 2 * s / vv
      for i in [k:m] do
        q := q.set! i (q[i]!.set! j (q[i]![j]! - s2 * v[i]!))
  return (q, r)

/-- QR 分解，回傳 (Q, R) 使 A = Q R；需要列數 ≥ 行數，類似 `np.linalg.qr(a)`。 -/
def qr (a : NDArray Float) : Except String (NDArray Float × NDArray Float) := do
  unless a.ndim == 2 do
    throw "qr: 需要二維陣列"
  unless a.shape[0]! >= a.shape[1]! do
    throw "qr: 需要列數 ≥ 行數"
  let (q, r) := qrRows (← toRows a)
  return (fromRows q, fromRows r)

/-! ### LU 分解（部分軸選主元） -/

/-- LU 分解，回傳 (P, L, U) 使 P A = L U；奇異矩陣回傳錯誤，類似
    `scipy.linalg.lu(a)`（NumPy 沒有內建 `lu`）。 -/
def lu (a : NDArray Float) :
    Except String (NDArray Float × NDArray Float × NDArray Float) := do
  let n ← checkSquare a "lu"
  let mut m ← toRows a
  let mut perm := Array.range n
  for k in [0:n] do
    let mut best := k
    for r in [k:n] do
      if Float.abs m[r]![k]! > Float.abs m[best]![k]! then best := r
    if Float.abs m[best]![k]! < 1e-12 then
      throw "lu: 矩陣為奇異"
    if best != k then
      let tmp := m[k]!
      m := m.set! k m[best]!
      m := m.set! best tmp
      let pi := perm[k]!
      perm := perm.set! k perm[best]!
      perm := perm.set! best pi
    for i in [k + 1:n] do
      let l := m[i]![k]! / m[k]![k]!
      m := m.set! i (m[i]!.set! k l)
      for j in [k + 1:n] do
        m := m.set! i (m[i]!.set! j (m[i]![j]! - l * m[k]![j]!))
  -- L：下三角（對角線為 1）；U：上三角
  let lRows := (Array.range n).map fun i =>
    (Array.range n).map fun j =>
      if j < i then m[i]![j]! else if j == i then 1.0 else 0.0
  let uRows := (Array.range n).map fun i =>
    (Array.range n).map fun j =>
      if j >= i then m[i]![j]! else 0.0
  let pRows := (Array.range n).map fun i =>
    (Array.range n).map fun j => if perm[i]! == j then 1.0 else 0.0
  return (fromRows pRows, fromRows lRows, fromRows uRows)

/-! ### 對稱特徵分解（Jacobi 旋轉法） -/

/-- 對稱矩陣的特徵分解，回傳（特徵值向量、特徵向量矩陣），使
    A = V diag(λ) Vᵀ；特徵值遞減排列，類似 `np.linalg.eigh(a)`。 -/
def eigSym (a : NDArray Float) : Except String (NDArray Float × NDArray Float) := do
  let n ← checkSquare a "eigSym"
  let asym := (Array.range (n * n)).foldl (fun acc k =>
    let i := k / n
    let j := k % n
    max acc (Float.abs (a.data[k]! - a.data[j * n + i]!))) 0.0
  unless asym < 1e-9 do
    throw "eigSym: 矩陣不對稱"
  let mut m ← toRows a
  let mut v := identityRows n
  for _sweep in [0:200] do
    -- 非對角線元素的平方和
    let off := (Array.range (n * n)).foldl (fun acc k =>
      let i := k / n
      let j := k % n
      if i < j then acc + m[i]![j]! * m[i]![j]! else acc) 0.0
    if off < 1e-22 then break
    for p in [0:n] do
      for q in [p + 1:n] do
        if Float.abs m[p]![q]! > 1e-15 then
          let θ := (m[q]![q]! - m[p]![p]!) / (2 * m[p]![q]!)
          let t := if θ >= 0 then 1.0 / (θ + Float.sqrt (θ * θ + 1))
                   else -1.0 / (-θ + Float.sqrt (θ * θ + 1))
          let c := 1.0 / Float.sqrt (t * t + 1)
          let s := t * c
          -- A ← Jᵀ A J：先更新第 p、q 列，再更新第 p、q 行
          for j in [0:n] do
            let mp := m[p]![j]!
            let mq := m[q]![j]!
            m := m.set! p (m[p]!.set! j (c * mp - s * mq))
            m := m.set! q (m[q]!.set! j (s * mp + c * mq))
          for i in [0:n] do
            let mi := m[i]![p]!
            let mi2 := m[i]![q]!
            m := m.set! i (m[i]!.set! p (c * mi - s * mi2))
            m := m.set! i (m[i]!.set! q (s * mi + c * mi2))
          -- 累積特徵向量：V ← V J
          for i in [0:n] do
            let vi := v[i]![p]!
            let vi2 := v[i]![q]!
            v := v.set! i (v[i]!.set! p (c * vi - s * vi2))
            v := v.set! i (v[i]!.set! q (s * vi + c * vi2))
  -- 特徵值在對角線上；遞減排序並重排特徵向量
  let sorted := ((Array.range n).map fun i => (m[i]![i]!, i)).qsort (fun x y => x.1 > y.1)
  let vals : Array Float := sorted.map (·.1)
  let vdata := (Array.range n).flatMap fun r =>
    (Array.range n).map fun c => v[r]![sorted[c]!.2]!
  return ({ shape := #[n], data := vals }, { shape := #[n, n], data := vdata })

/-! ### SVD（以 AᵀA 的特徵分解求得） -/

/-- 奇異值分解，回傳 (U, σ, V) 使 A = U diag(σ) Vᵀ；需要列數 ≥ 行數，
    σ 遞減排列，類似 `np.linalg.svd(a)` 的 thin 版本。
    作法：對 AᵀA 做對稱特徵分解，V 為其特徵向量，σ = sqrt(特徵值)，U = A V / σ。 -/
def svd (a : NDArray Float) :
    Except String (NDArray Float × NDArray Float × NDArray Float) := do
  unless a.ndim == 2 do
    throw "svd: 需要二維陣列"
  let m := a.shape[0]!
  let n := a.shape[1]!
  unless m >= n do
    throw "svd: 需要列數 ≥ 行數"
  let atM ← a.transpose
  let b ← matmul atM a
  let (_, v) ← eigSym b
  -- σ_i = ‖A v_i‖（等價於 sqrt(AᵀA 的第 i 個特徵值)）
  let mut σArr : Array Float := Array.replicate n 0.0
  for j in [0:n] do
    let vj : NDArray Float := { shape := #[n], data := (Array.range n).map fun i => v.data[i * n + j]! }
    σArr := σArr.set! j (norm (← matvec a vj))
  -- U = A V，第 j 行除以 σ_j
  let av ← matmul a v
  let uData := (Array.range (m * n)).map fun k =>
    let i := k / n
    let j := k % n
    if σArr[j]! > 1e-12 then av.data[i * n + j]! / σArr[j]! else 0.0
  return ({ shape := #[m, n], data := uData }, { shape := #[n], data := σArr }, v)

/-! ### 一般特徵分解（QR 演算法 + 反迭代） -/

/-- 一般實矩陣的特徵值（未位移 QR 演算法）。特徵值遞減排列。
    注意：僅在特徵值皆為實數且絕對值可分離時收斂（複數特徵值不支援）。 -/
def eigVals (a : NDArray Float) (iters : Nat := 1000) : Except String (NDArray Float) := do
  let n ← checkSquare a "eigVals"
  let mut work ← toRows a
  for _ in [0:iters] do
    let (q, r) := qrRows work
    work := matmulRows r q
  let sorted := ((Array.range n).map fun i => (work[i]![i]!, i)).qsort (fun x y => x.1 > y.1)
  return { shape := #[n], data := sorted.map (·.1) }

/-- 一般實矩陣的特徵分解，回傳（特徵值、特徵向量矩陣），使 A = V diag(λ) V⁻¹；
    特徵值遞減排列，特徵向量以反迭代求得（同上限制：實特徵值）。
    類似 `np.linalg.eig(a)` 的實數版本。 -/
def eig (a : NDArray Float) (iters : Nat := 1000) :
    Except String (NDArray Float × NDArray Float) := do
  let n ← checkSquare a "eig"
  let vals ← eigVals a iters
  -- 對每個特徵值做反迭代：x ← (A - μI)⁻¹ x，數次後收斂到特徵向量
  let mut cols : Array (Array Float) := Array.replicate n (Array.replicate n 0.0)
  for c in [0:n] do
    let μ := vals.data[c]! + 1e-9
    let aMinusMu ← NDArray.sub a ((NDArray.eye n).scale μ)
    let mut x : NDArray Float := { shape := #[n], data := Array.replicate n 1.0 }
    for _ in [0:5] do
      x ← solve aMinusMu x
      x := x.scale (1 / norm x)
    for r in [0:n] do
      cols := cols.set! r (cols[r]!.set! c x.data[r]!)
  return (vals, fromRows cols)

/-! ### 線性代數補完（第四階段；numpy.linalg / scipy.linalg） -/

/-- 最小平方解（SVD 截斷）：回傳 x 使 ‖A x - b‖ 最小，類似 `np.linalg.lstsq(a, b)`。
    需要列數 ≥ 行數；`rtol` 為相對於最大奇異值的截斷門檻。 -/
def lstsq (a : NDArray Float) (b : NDArray Float) (rtol : Float := 1e-10) :
    Except String (NDArray Float) := do
  unless a.ndim == 2 do
    throw "lstsq: A 需要二維陣列"
  let m := a.shape[0]!
  let n := a.shape[1]!
  unless m >= n do
    throw "lstsq: 需要列數 ≥ 行數"
  unless b.ndim == 1 && b.size == m do
    throw "lstsq: b 需要長度相符的一維陣列"
  let (u, σ, v) ← svd a
  let cut := σ.data[0]! * rtol
  -- y = diag(1/σ) Uᵀ b
  let utb : Array Float := (Array.range n).map fun j =>
    (Array.range m).foldl (fun acc i => acc + u.data[i * n + j]! * b.data[i]!) 0.0
  let y : Array Float := (Array.range n).map fun j =>
    let s := σ.data[j]!
    let yj := utb[j]!
    if s > cut && s > 0 then yj / s else 0.0
  -- x = V y
  let xdata : Array Float := (Array.range n).map fun i =>
    (Array.range n).foldl (fun acc j => acc + v.data[i * n + j]! * y[j]!) 0.0
  return { shape := #[n], data := xdata }

/-- Moore-Penrose 偽反矩陣（SVD 截斷），類似 `np.linalg.pinv(a)`；需要列數 ≥ 行數。
    回傳形狀為 n×m，使 A pinv A ≈ I_n（滿行秩時）。 -/
def pinv (a : NDArray Float) (rtol : Float := 1e-10) : Except String (NDArray Float) := do
  unless a.ndim == 2 do
    throw "pinv: 需要二維陣列"
  let m := a.shape[0]!
  let n := a.shape[1]!
  unless m >= n do
    throw "pinv: 目前需要列數 ≥ 行數"
  let (u, σ, v) ← svd a
  let cut := if σ.data[0]! > 0 then σ.data[0]! * rtol else 0.0
  let data := (Array.range (n * m)).map fun k =>
    let i := k / m
    let j := k % m
    (Array.range n).foldl (fun acc p =>
      let sp := σ.data[p]!
      let invσ := if sp > cut && sp > 0 then 1 / sp else 0.0
      acc + v.data[i * n + p]! * invσ * u.data[j * n + p]!) 0.0
  return { shape := #[n, m], data := data }

/-- 矩陣的整數次方（快速冪；負次方先取反矩陣），類似 `np.linalg.matrix_power(a, n)`。 -/
def matrixPower (a : NDArray Float) (n : Int) : Except String (NDArray Float) := do
  let sz ← checkSquare a "matrixPower"
  let mut result := eye sz
  let mut base ←
    if n < 0 then inv a else pure a
  let mut e := if n < 0 then (-n).toNat else n.toNat
  while e > 0 do
    if e % 2 == 1 then
      result ← matmul result base
    base ← matmul base base
    e := e / 2
  let _ := sz
  return result

/-- 矩陣指數（平方縮放 + 泰勒級數 20 項），類似 `scipy.linalg.expm(a)`。 -/
def expm (a : NDArray Float) : Except String (NDArray Float) := do
  let n ← checkSquare a "expm"
  -- 縮放：使 ‖A/2^s‖（元素級 L1）≤ 0.5
  let na := norm1 a
  let s : Nat :=
    if na <= 0.5 then 0 else ((Float.log2 na) + 1).ceil.toUInt64.toNat
  let scaled := a.scale (1 / (2 ^ s).toFloat)
  -- 泰勒級數 Σ A^k / k!，k = 0..20
  let mut term := eye n
  let mut sum := eye n
  for k in [1:21] do
    term ← matmul term scaled
    term := term.scale (1 / k.toFloat)
    sum ← NDArray.add sum term
  -- 平方縮放還原
  let mut out := sum
  for _ in [0:s] do
    out ← matmul out out
  return out

/-- 行列式的（符號, 絕對值對數），類似 `np.linalg.slogdet(a)`；奇異時回傳 (0, -inf)。 -/
def slogdet (a : NDArray Float) : Except String (Float × Float) := do
  let n ← checkSquare a "slogdet"
  let (u, swaps) := gaussElim (← toRows a) 0
  let mut sign := if swaps % 2 == 0 then 1.0 else -1.0
  let mut logAbs := 0.0
  for i in [0:n] do
    let d := u[i]![i]!
    if d == 0 then
      return (0.0, negInf)
    if d < 0 then
      sign := -sign
    logAbs := logAbs + Float.log d.abs
  return (sign, logAbs)

/-- 2 範數條件數 σ_max / σ_min，類似 `np.linalg.cond(a)`；奇異時為 inf。 -/
def cond (a : NDArray Float) : Except String Float := do
  unless a.ndim == 2 do
    throw "cond: 需要二維陣列"
  -- svd 需要列數 ≥ 行數；奇異值不因轉置改變
  let σ ←
    if a.shape[0]! >= a.shape[1]! then
      (svd a).map (·.2.1)
    else do
      let atM ← a.transpose
      (svd atM).map (·.2.1)
  if σ.data.isEmpty then
    return 1.0
  let smax := σ.data[0]!
  let smin := σ.data[σ.size - 1]!
  if smin == 0 then
    return posInf
  return smax / smin

/-- 解三角矩陣方程組（O(n²) 代回法），類似 `scipy.linalg.solve_triangular(a, b)`；
    `upper = true` 為上三角（反向代回），否則下三角（前向代回）。 -/
def solveTriangular (a : NDArray Float) (b : NDArray Float) (upper : Bool := true) :
    Except String (NDArray Float) := do
  let n ← checkSquare a "solveTriangular"
  unless b.ndim == 1 && b.size == n do
    throw "solveTriangular: b 需要長度相符的一維陣列"
  let mut x : Array Float := Array.replicate n 0.0
  if upper then
    for ii in [0:n] do
      let i := n - 1 - ii
      let mut s := b.data[i]!
      for j in [i + 1:n] do
        s := s - a.data[i * n + j]! * x[j]!
      x := x.set! i (s / a.data[i * n + i]!)
  else
    for i in [0:n] do
      let mut s := b.data[i]!
      for j in [0:i] do
        s := s - a.data[i * n + j]! * x[j]!
      x := x.set! i (s / a.data[i * n + i]!)
  return { shape := #[n], data := x }

end NDArray
end Tensor
