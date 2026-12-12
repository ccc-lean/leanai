import Tensor.Core

namespace Tensor
namespace NDArray

variable {α β γ : Type}

/-- 形狀 `s` 在右對齊到長度 `n` 時第 `i` 維的大小。 -/
def dimAt (s : Array Nat) (n i : Nat) : Nat :=
  if i < n - s.size then 1 else s[i - (n - s.size)]!

/-- 依 NumPy 規則計算兩個形狀的廣播結果。 -/
def broadcastShape (s1 s2 : Array Nat) : Except String (Array Nat) := do
  let n := max s1.size s2.size
  let mut out : Array Nat := #[]
  for i in [0:n] do
    let a := dimAt s1 n i
    let b := dimAt s2 n i
    if a == b then
      out := out.push a
    else if a == 1 then
      out := out.push b
    else if b == 1 then
      out := out.push a
    else
      throw s!"broadcast: 形狀 {s1} 與 {s2} 不相容"
  return out

/-- 將扁平索引 `k` 展開為形狀 `shape` 下的多維索引。 -/
def unravel (shape : Array Nat) (k : Nat) : Array Nat := Id.run do
  let n := shape.size
  let mut idx : Array Nat := (Array.range n).map fun _ => 0
  let mut rem := k
  for i in [0:n] do
    let j := n - 1 - i
    let d := shape[j]!
    idx := idx.set! j (rem % d)
    rem := rem / d
  return idx

/-- 輸出索引 `idx` 對應到來源陣列（形狀 `src`）的扁平位置，大小為 1 的維度會被廣播。 -/
def broadcastIndex (src out idx : Array Nat) : Nat :=
  let off := out.size - src.size
  let srcIdx := (Array.range src.size).map fun j =>
    if src[j]! == 1 then 0 else idx[j + off]!
  rawFlat (strides src) srcIdx

/-- 二元逐元素運算，支援廣播。 -/
def zipWith [Inhabited α] [Inhabited β] (f : α → β → γ)
    (a : NDArray α) (b : NDArray β) : Except String (NDArray γ) := do
  let outShape ← broadcastShape a.shape b.shape
  let total := outShape.foldl (· * ·) 1
  let data := (Array.range total).map fun k =>
    let idx := unravel outShape k
    f (a.data[broadcastIndex a.shape outShape idx]!)
      (b.data[broadcastIndex b.shape outShape idx]!)
  return { shape := outShape, data := data }

section Arithmetic
variable [Inhabited α]

def add [Add α] (a b : NDArray α) : Except String (NDArray α) := zipWith (· + ·) a b
def sub [Sub α] (a b : NDArray α) : Except String (NDArray α) := zipWith (· - ·) a b
def mul [Mul α] (a b : NDArray α) : Except String (NDArray α) := zipWith (· * ·) a b
def div [Div α] (a b : NDArray α) : Except String (NDArray α) := zipWith (· / ·) a b

end Arithmetic

/-- 沿指定軸歸約；`f` 必須結合律成立，`init` 為單位元。 -/
def reduceAxis [Inhabited α] (f : α → α → α) (init : α)
    (a : NDArray α) (axis : Nat) : Except String (NDArray α) := do
  if axis >= a.ndim then
    throw s!"reduce: 軸 {axis} 超出維度 {a.ndim}"
  let outShape := a.shape.extract 0 axis ++ a.shape.extract (axis + 1) a.shape.size
  let n := a.shape[axis]!
  let st := strides a.shape
  let total := outShape.foldl (· * ·) 1
  let data := (Array.range total).map fun k =>
    let oi := unravel outShape k
    (Array.range n).foldl (fun acc i =>
      let full := oi.extract 0 axis ++ #[i] ++ oi.extract axis oi.size
      f acc (a.data[rawFlat st full]!)) init
  return { shape := outShape, data := data }

/-- 所有元素相加。 -/
def sumAll [Add α] [OfNat α 0] (a : NDArray α) : α :=
  a.data.foldl (· + ·) 0

/-- 所有元素相乘。 -/
def prodAll [Mul α] [OfNat α 1] (a : NDArray α) : α :=
  a.data.foldl (· * ·) 1

/-- 沿軸求和，類似 `np.sum(a, axis=...)`。 -/
def sumAxis [Inhabited α] [Add α] [OfNat α 0] (a : NDArray α) (axis : Nat) :
    Except String (NDArray α) :=
  reduceAxis (· + ·) 0 a axis

/-- 全部元素的最大值；空陣列回傳 `none`。 -/
def maxAll [Max α] (a : NDArray α) : Option α :=
  a.data.foldl (fun acc x => some (match acc with
    | none => x
    | some m => max m x)) none

/-- 全部元素的最小值；空陣列回傳 `none`。 -/
def minAll [Min α] (a : NDArray α) : Option α :=
  a.data.foldl (fun acc x => some (match acc with
    | none => x
    | some m => min m x)) none

/-- 浮點數平均值，類似 `np.mean`。 -/
def mean (a : NDArray Float) : Float :=
  sumAll a / a.size.toFloat

/-- 浮點數元素的指數函式。 -/
def exp (a : NDArray Float) : NDArray Float := a.map Float.exp

/-- 浮點數元素的平方根。 -/
def sqrt (a : NDArray Float) : NDArray Float := a.map Float.sqrt

end NDArray
end Tensor
