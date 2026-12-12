import Tensor.Core

namespace Tensor
namespace NDArray

variable {α : Type}

/-- 二維矩陣轉置，類似 `a.T`。 -/
def transpose [Inhabited α] (a : NDArray α) : Except String (NDArray α) := do
  unless a.ndim == 2 do
    throw s!"transpose: 需要二維陣列，但得到 {a.ndim} 維"
  let r := a.shape[0]!
  let c := a.shape[1]!
  let data := (Array.range (r * c)).map fun k => a.data[(k % r) * c + k / r]!
  return { shape := #[c, r], data := data }

/-- 一維向量內積，類似 `np.dot(u, v)`。 -/
def dot [Add α] [Mul α] [OfNat α 0] [Inhabited α] (a b : NDArray α) : Except String α := do
  unless a.ndim == 1 && b.ndim == 1 && a.size == b.size do
    throw "dot: 需要兩個長度相同的一維陣列"
  return (Array.range a.size).foldl (fun acc i => acc + a.data[i]! * b.data[i]!) (0 : α)

/-- 二維矩陣乘法，類似 `a @ b`。 -/
def matmul [Add α] [Mul α] [OfNat α 0] [Inhabited α]
    (a b : NDArray α) : Except String (NDArray α) := do
  unless a.ndim == 2 && b.ndim == 2 do
    throw "matmul: 目前僅支援二維陣列"
  let m := a.shape[0]!
  let k := a.shape[1]!
  let k' := b.shape[0]!
  let n := b.shape[1]!
  unless k == k' do
    throw s!"matmul: 內維度不符（{k} 與 {k'}）"
  let data := (Array.range (m * n)).map fun idx =>
    let i := idx / n
    let j := idx % n
    (Array.range k).foldl (fun acc p => acc + a.data[i * k + p]! * b.data[p * n + j]!) (0 : α)
  return { shape := #[m, n], data := data }

end NDArray
end Tensor
