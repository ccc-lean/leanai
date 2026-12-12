import Tensor.Core
import Tensor.Ops

namespace Tensor

/-! ## 稀疏矩陣（CSR 壓縮列格式，對齊 scipy.sparse 的常用操作） -/

/-- CSR（Compressed Sparse Row）稀疏矩陣：
    第 i 列的非零值為 `data[indptr[i] .. indptr[i+1])`，對應行號為 `indices[indptr[i] .. indptr[i+1])`。 -/
structure CSR where
  rows : Nat
  cols : Nat
  indptr : Array Nat
  indices : Array Nat
  data : Array Float
deriving Repr, Inhabited

namespace CSR

/-- 非零元素個數，類似 `A.nnz`。 -/
def nnz (s : CSR) : Nat := s.data.size

/-- 檢查結構是否一致（indptr 長度、單調遞增、data 與 indices 等長）。 -/
def isValid (s : CSR) : Bool :=
  s.indptr.size == s.rows + 1 &&
  s.data.size == s.indices.size &&
  (s.indptr.zip (s.indptr.extract 1 s.indptr.size)).all (fun p => p.1 <= p.2) &&
  s.indices.all (· < s.cols)

/-- 取得元素，類似 `A[i, j]`。 -/
def get (s : CSR) (i j : Nat) : Float :=
  if i >= s.rows then 0.0
  else
    (Array.range (s.indptr[i + 1]! - s.indptr[i]!)).foldl (fun acc k =>
      let idx := s.indptr[i]! + k
      if s.indices[idx]! == j then acc + s.data[idx]! else acc) 0.0

/-- 由稠密矩陣建立 CSR（非零 = ≠ 0），類似 `scipy.sparse.csr_array(a)`。 -/
def ofDense (a : NDArray Float) : Except String CSR := do
  unless a.ndim == 2 do
    throw "CSR.ofDense: 需要二維陣列"
  let r := a.shape[0]!
  let c := a.shape[1]!
  let rows : Array (Array Nat × Array Float) :=
    (Array.range r).map fun i =>
      let idxs := (Array.range c).filter (fun j => a.data[i * c + j]! != 0)
      (idxs, idxs.map (fun j => a.data[i * c + j]!))
  let indptr := (Array.range (r + 1)).map fun i =>
    (Array.range i).foldl (fun acc rr => acc + rows[rr]!.1.size) 0
  let indices := rows.foldl (fun acc p => acc ++ p.1) #[]
  let data := rows.foldl (fun acc p => acc ++ p.2) #[]
  return { rows := r, cols := c, indptr := indptr, indices := indices, data := data }

/-- 轉回稠密矩陣，類似 `A.toarray()`。 -/
def toDense (s : CSR) : NDArray Float :=
  { shape := #[s.rows, s.cols],
    data := (Array.range (s.rows * s.cols)).map fun k => s.get (k / s.cols) (k % s.cols) }

/-- 稀疏矩陣—向量乘法，O(nnz)，類似 `A @ x`。 -/
def matvec (s : CSR) (x : NDArray Float) : Except String (NDArray Float) := do
  unless x.ndim == 1 && x.size == s.cols do
    throw "CSR.matvec: x 需為長度相符的一維陣列"
  return { shape := #[s.rows],
           data := (Array.range s.rows).map fun i =>
             (Array.range (s.indptr[i + 1]! - s.indptr[i]!)).foldl (fun acc k =>
               let idx := s.indptr[i]! + k
               acc + s.data[idx]! * x.data[s.indices[idx]!]!) 0.0 }

/-- 稀疏矩陣 × 稠密矩陣，回傳稠密結果，類似 `A @ B`。 -/
def matmulDense (s : CSR) (b : NDArray Float) : Except String (NDArray Float) := do
  unless b.ndim == 2 && b.shape[0]! == s.cols do
    throw "CSR.matmulDense: B 需為列數相符的二維陣列"
  let n := b.shape[1]!
  let data := (Array.range (s.rows * n)).map fun k =>
    let i := k / n
    let j := k % n
    (Array.range (s.indptr[i + 1]! - s.indptr[i]!)).foldl (fun acc t =>
      let idx := s.indptr[i]! + t
      acc + s.data[idx]! * b.data[s.indices[idx]! * n + j]!) 0.0
  return { shape := #[s.rows, n], data := data }

/-- 稀疏矩陣加法，類似 `A + B`。 -/
def add (s t : CSR) : Except String CSR := do
  unless s.rows == t.rows && s.cols == t.cols do
    throw "CSR.add: 形狀需相同"
  let rows : Array (Array Nat × Array Float) :=
    (Array.range s.rows).map fun i =>
      -- 先把兩列的值累加到稠密暫存列，再收非零
      let temp : Array Float := Array.replicate s.cols 0.0
      let t1 := (Array.range (s.indptr[i + 1]! - s.indptr[i]!)).foldl (fun acc k =>
        let idx := s.indptr[i]! + k
        acc.set! s.indices[idx]! (acc[s.indices[idx]!]! + s.data[idx]!)) temp
      let t2 := (Array.range (t.indptr[i + 1]! - t.indptr[i]!)).foldl (fun acc k =>
        let idx := t.indptr[i]! + k
        acc.set! t.indices[idx]! (acc[t.indices[idx]!]! + t.data[idx]!)) t1
      let idxs := (Array.range s.cols).filter (fun j => t2[j]! != 0)
      (idxs, idxs.map (fun j => t2[j]!))
  let indptr := (Array.range (s.rows + 1)).map fun i =>
    (Array.range i).foldl (fun acc rr => acc + rows[rr]!.1.size) 0
  return { rows := s.rows, cols := s.cols,
           indptr := indptr,
           indices := rows.foldl (fun acc p => acc ++ p.1) #[],
           data := rows.foldl (fun acc p => acc ++ p.2) #[] }

/-- 稀疏矩陣乘法，回傳 CSR，類似 `A @ B`（兩者皆 CSR）。
    作法：逐列把 A 的非零值累乘進 B 對應列的稠密暫存列，再收非零。 -/
def matmul (s t : CSR) : Except String CSR := do
  unless s.cols == t.rows do
    throw "CSR.matmul: 內維度不符"
  let rows : Array (Array Nat × Array Float) :=
    (Array.range s.rows).map fun i =>
      let temp : Array Float := Array.replicate t.cols 0.0
      let t2 := (Array.range (s.indptr[i + 1]! - s.indptr[i]!)).foldl (fun acc k =>
        let idx := s.indptr[i]! + k
        let j := s.indices[idx]!
        let v := s.data[idx]!
        -- A[i,j] * B[j,:] 累加
        (Array.range (t.indptr[j + 1]! - t.indptr[j]!)).foldl (fun acc2 k2 =>
          let idx2 := t.indptr[j]! + k2
          acc2.set! t.indices[idx2]! (acc2[t.indices[idx2]!]! + v * t.data[idx2]!)) acc) temp
      let idxs := (Array.range t.cols).filter (fun j2 => t2[j2]! != 0)
      (idxs, idxs.map (fun j2 => t2[j2]!))
  let indptr := (Array.range (s.rows + 1)).map fun i =>
    (Array.range i).foldl (fun acc rr => acc + rows[rr]!.1.size) 0
  return { rows := s.rows, cols := t.cols,
           indptr := indptr,
           indices := rows.foldl (fun acc p => acc ++ p.1) #[],
           data := rows.foldl (fun acc p => acc ++ p.2) #[] }

/-- 轉置（CSR → CSR，即原矩陣的 CSC 轉 CSR），類似 `A.T`。 -/
def transpose (s : CSR) : CSR :=
  -- 計數每行（原欄）的非零個數，再做前綴和與分散
  let counts := (Array.range s.cols).map fun j =>
    s.indices.foldl (fun acc idx => if idx == j then acc + 1 else acc) 0
  let indptrT := (Array.range (s.cols + 1)).map fun j =>
    (Array.range j).foldl (fun acc jj => acc + counts[jj]!) 0
  Id.run do
    let mut indicesT : Array Nat := Array.replicate s.data.size 0
    let mut dataT : Array Float := Array.replicate s.data.size 0.0
    let mut fill := (Array.range s.cols).map fun _ => 0
    for i in [0:s.rows] do
      for k in [0:s.indptr[i + 1]! - s.indptr[i]!] do
        let idx := s.indptr[i]! + k
        let j := s.indices[idx]!
        let pos := indptrT[j]! + fill[j]!
        indicesT := indicesT.set! pos i
        dataT := dataT.set! pos s.data[idx]!
        fill := fill.set! j (fill[j]! + 1)
    return { rows := s.cols, cols := s.rows, indptr := indptrT, indices := indicesT, data := dataT }

end CSR
end Tensor
