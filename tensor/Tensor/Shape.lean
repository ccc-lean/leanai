import Tensor.Core

namespace Tensor
namespace NDArray

variable {α : Type}

/-! ## 建立與形狀操作（對齊 NumPy） -/

/-- 攤平成一維，類似 `np.ravel(a)` / `a.flatten()`。 -/
def flatten (a : NDArray α) : NDArray α :=
  { shape := #[a.size], data := a.data }

/-- 等差數列（含端點），類似 `np.linspace(start, stop, num)`。 -/
def linspace (start stop : Float) (num : Nat) : NDArray Float :=
  if num <= 1 then { shape := #[num], data := (Array.range num).map fun _ => start }
  else
    let step := (stop - start) / (num - 1).toFloat
    { shape := #[num], data := (Array.range num).map fun i => start + i.toFloat * step }

/-- n 階單位矩陣，類似 `np.eye(n)`。 -/
def eye (n : Nat) : NDArray Float :=
  { shape := #[n, n],
    data := (Array.range (n * n)).map fun k => if k / n == k % n then 1.0 else 0.0 }

/-- 取方陣對角線，或由一維陣列建立對角矩陣，類似 `np.diag`。 -/
def diag (a : NDArray Float) : Except String (NDArray Float) := do
  match a.ndim with
  | 2 =>
    let n := min a.shape[0]! a.shape[1]!
    return { shape := #[n],
             data := (Array.range n).map fun i => a.data[i * a.shape[1]! + i]! }
  | 1 =>
    let n := a.size
    return { shape := #[n, n],
             data := (Array.range (n * n)).map fun k =>
               if k / n == k % n then a.data[k / n]! else 0.0 }
  | _ => throw "diag: 需要一維或二維陣列"

/-- 垂直堆疊（沿軸 0 串接），類似 `np.vstack([a, b])`。 -/
def vstack (a b : NDArray α) : Except String (NDArray α) := do
  unless a.ndim == 2 && b.ndim == 2 && a.shape[1]! == b.shape[1]! do
    throw "vstack: 需要行數相同的二維陣列"
  return { shape := #[a.shape[0]! + b.shape[0]!, a.shape[1]!], data := a.data ++ b.data }

/-- 水平堆疊（沿軸 1 串接），類似 `np.hstack([a, b])`。 -/
def hstack [Inhabited α] (a b : NDArray α) : Except String (NDArray α) := do
  unless a.ndim == 2 && b.ndim == 2 && a.shape[0]! == b.shape[0]! do
    throw "hstack: 需要列數相同的二維陣列"
  let c1 := a.shape[1]!
  let c2 := b.shape[1]!
  let data := (Array.range (a.shape[0]! * (c1 + c2))).map fun k =>
    let i := k / (c1 + c2)
    let j := k % (c1 + c2)
    if j < c1 then a.data[i * c1 + j]! else b.data[i * c2 + (j - c1)]!
  return { shape := #[a.shape[0]!, c1 + c2], data := data }

/-- 取第 i 列成一維陣列，類似 `a[i, :]`。 -/
def row (a : NDArray α) (i : Nat) : Except String (NDArray α) := do
  unless a.ndim == 2 && i < a.shape[0]! do
    throw s!"row: 列索引 {i} 超出範圍"
  return { shape := #[a.shape[1]!],
           data := a.data.extract (i * a.shape[1]!) ((i + 1) * a.shape[1]!) }

/-- 取第 j 行成一維陣列，類似 `a[:, j]`。 -/
def col [Inhabited α] (a : NDArray α) (j : Nat) : Except String (NDArray α) := do
  unless a.ndim == 2 && j < a.shape[1]! do
    throw s!"col: 行索引 {j} 超出範圍"
  let c := a.shape[1]!
  return { shape := #[a.shape[0]!], data := (Array.range a.shape[0]!).map fun i => a.data[i * c + j]! }

end NDArray
end Tensor
