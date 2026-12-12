import Tensor.Core
import Tensor.Ops
import Tensor.Shape

namespace Tensor
namespace NDArray

variable {α : Type}

/-! ## 逐元素函數（對齊 NumPy 的 ufunc） -/

def negInf : Float := -1.0 / 0.0
def posInf : Float := 1.0 / 0.0

def neg (a : NDArray Float) : NDArray Float := a.map (fun x => -x)

def abs (a : NDArray Float) : NDArray Float := a.map Float.abs

def log (a : NDArray Float) : NDArray Float := a.map Float.log

def log2 (a : NDArray Float) : NDArray Float := a.map Float.log2

def log10 (a : NDArray Float) : NDArray Float := a.map Float.log10

def sin (a : NDArray Float) : NDArray Float := a.map Float.sin

def cos (a : NDArray Float) : NDArray Float := a.map Float.cos

def tan (a : NDArray Float) : NDArray Float := a.map Float.tan

/-- 元素四捨五入到整數，類似 `np.round(a)`。 -/
def round (a : NDArray Float) : NDArray Float := a.map Float.round

/-- 元素下取整，類似 `np.floor(a)`。 -/
def floor (a : NDArray Float) : NDArray Float := a.map Float.floor

/-- 元素上取整，類似 `np.ceil(a)`。 -/
def ceil (a : NDArray Float) : NDArray Float := a.map Float.ceil

/-- 全部元素乘以純量，類似 `a * s`。 -/
def scale (a : NDArray Float) (s : Float) : NDArray Float := a.map (· * s)

/-- 逐元素乘方，類似 `a ** b`。 -/
def power (a b : NDArray Float) : Except String (NDArray Float) :=
  zipWith Float.pow a b

/-- 把元素限制在 [lo, hi]，類似 `np.clip(a, lo, hi)`。 -/
def clip (a : NDArray Float) (lo hi : Float) : NDArray Float :=
  a.map fun x => max lo (min x hi)

/-- 依條件逐元素選擇，類似 `np.where(cond, a, b)`；三個陣列形狀必須相同。
    （`where` 是 Lean 保留字，故取名 `select`。） -/
def select (cond : NDArray Bool) (a b : NDArray Float) : Except String (NDArray Float) := do
  unless cond.shape == a.shape && a.shape == b.shape do
    throw "select: 三個陣列形狀必須相同"
  return { shape := a.shape,
           data := (Array.range a.size).map fun k =>
             if cond.data[k]! then a.data[k]! else b.data[k]! }

/-! ## 軸向歸約與累積 -/

/-- 沿軸求最大值，類似 `np.max(a, axis=...)`；以 -inf 為單位元。 -/
def maxAxis (a : NDArray Float) (axis : Nat) : Except String (NDArray Float) :=
  reduceAxis max negInf a axis

/-- 沿軸求最小值，類似 `np.min(a, axis=...)`。 -/
def minAxis (a : NDArray Float) (axis : Nat) : Except String (NDArray Float) :=
  reduceAxis min posInf a axis

/-- 沿軸求乘積，類似 `np.prod(a, axis=...)`。 -/
def prodAxis [Mul α] [OfNat α 1] [Inhabited α] (a : NDArray α) (axis : Nat) :
    Except String (NDArray α) :=
  reduceAxis (· * ·) 1 a axis

/-- 攤平後的前綴和，類似 `np.cumsum(a.ravel())`。 -/
def cumsum (a : NDArray Float) : NDArray Float :=
  { shape := a.shape,
    data := (Array.range a.size).map fun k => (a.data.extract 0 (k + 1)).foldl (· + ·) 0 }

/-- 攤平後的前綴積，類似 `np.cumprod(a.ravel())`。 -/
def cumprod (a : NDArray Float) : NDArray Float :=
  { shape := a.shape,
    data := (Array.range a.size).map fun k => (a.data.extract 0 (k + 1)).foldl (· * ·) 1 }

/-! ## argmax / argmin -/

/-- 攤平後最大值的索引；空陣列回傳 `none`，類似 `np.argmax(a)`。 -/
def argmaxAll (a : NDArray Float) : Option Nat := Id.run do
  let mut best : Option Nat := none
  for k in [0:a.data.size] do
    match best with
    | none => best := some k
    | some b => if a.data[k]! > a.data[b]! then best := some k
  return best

/-- 攤平後最小值的索引；空陣列回傳 `none`，類似 `np.argmin(a)`。 -/
def argminAll (a : NDArray Float) : Option Nat := Id.run do
  let mut best : Option Nat := none
  for k in [0:a.data.size] do
    match best with
    | none => best := some k
    | some b => if a.data[k]! < a.data[b]! then best := some k
  return best

/-- 沿軸取最大值的索引，類似 `np.argmax(a, axis=...)`。 -/
def argmaxAxis (a : NDArray Float) (axis : Nat) : Except String (NDArray Nat) := do
  if axis >= a.ndim then
    throw s!"argmax: 軸 {axis} 超出維度 {a.ndim}"
  let outShape := a.shape.extract 0 axis ++ a.shape.extract (axis + 1) a.shape.size
  let n := a.shape[axis]!
  let st := strides a.shape
  let total := outShape.foldl (· * ·) 1
  let data := (Array.range total).map fun k =>
    Id.run do
      let oi := unravel outShape k
      let first := oi.extract 0 axis ++ #[0] ++ oi.extract axis oi.size
      let mut bestVal := a.data[rawFlat st first]!
      let mut bestIdx := 0
      for i in [1:n] do
        let full := oi.extract 0 axis ++ #[i] ++ oi.extract axis oi.size
        let v := a.data[rawFlat st full]!
        if v > bestVal then
          bestVal := v
          bestIdx := i
      return bestIdx
  return { shape := outShape, data := data }

/-- 沿軸取最小值的索引，類似 `np.argmin(a, axis=...)`。 -/
def argminAxis (a : NDArray Float) (axis : Nat) : Except String (NDArray Nat) := do
  if axis >= a.ndim then
    throw s!"argmin: 軸 {axis} 超出維度 {a.ndim}"
  let outShape := a.shape.extract 0 axis ++ a.shape.extract (axis + 1) a.shape.size
  let n := a.shape[axis]!
  let st := strides a.shape
  let total := outShape.foldl (· * ·) 1
  let data := (Array.range total).map fun k =>
    Id.run do
      let oi := unravel outShape k
      let first := oi.extract 0 axis ++ #[0] ++ oi.extract axis oi.size
      let mut bestVal := a.data[rawFlat st first]!
      let mut bestIdx := 0
      for i in [1:n] do
        let full := oi.extract 0 axis ++ #[i] ++ oi.extract axis oi.size
        let v := a.data[rawFlat st full]!
        if v < bestVal then
          bestVal := v
          bestIdx := i
      return bestIdx
  return { shape := outShape, data := data }

/-! ## 比較、邏輯與遮罩（第二階段） -/

/-! ### 逐元素比較（支援廣播，回傳 `NDArray Bool`；目前限定 Float） -/

/-- 逐元素 `a > b`，類似 `np.greater(a, b)`。 -/
def gt (a b : NDArray Float) : Except String (NDArray Bool) := zipWith (· > ·) a b

/-- 逐元素 `a ≥ b`，類似 `np.greater_equal(a, b)`。 -/
def ge (a b : NDArray Float) : Except String (NDArray Bool) := zipWith (· ≥ ·) a b

/-- 逐元素 `a < b`，類似 `np.less(a, b)`。 -/
def lt (a b : NDArray Float) : Except String (NDArray Bool) := zipWith (· < ·) a b

/-- 逐元素 `a ≤ b`，類似 `np.less_equal(a, b)`。 -/
def le (a b : NDArray Float) : Except String (NDArray Bool) := zipWith (· ≤ ·) a b

/-- 逐元素 `a = b`，類似 `np.equal(a, b)`。 -/
def eqCmp (a b : NDArray Float) : Except String (NDArray Bool) := zipWith (· == ·) a b

/-- 逐元素 `a ≠ b`，類似 `np.not_equal(a, b)`。 -/
def neqCmp (a b : NDArray Float) : Except String (NDArray Bool) := zipWith (· != ·) a b

/-! ### Bool 陣列邏輯運算 -/

/-- 逐元素且，類似 `np.logical_and(a, b)`。 -/
def logicalAnd (a b : NDArray Bool) : Except String (NDArray Bool) := zipWith (· && ·) a b

/-- 逐元素或，類似 `np.logical_or(a, b)`。 -/
def logicalOr (a b : NDArray Bool) : Except String (NDArray Bool) := zipWith (· || ·) a b

/-- 逐元素反，類似 `np.logical_not(a)`。 -/
def logicalNot (a : NDArray Bool) : NDArray Bool := a.map not

/-! ### 判斷與遮罩 -/

/-- 是否有任一元素為真，類似 `np.any(a)`。 -/
def anyAll (a : NDArray Bool) : Bool := a.data.any (fun b => b)

/-- 是否所有元素為真，類似 `np.all(a)`。 -/
def allAll (a : NDArray Bool) : Bool := a.data.all (fun b => b)

/-- 沿軸判斷是否有真，類似 `np.any(a, axis)`。 -/
def anyAxis (a : NDArray Bool) (axis : Nat) : Except String (NDArray Bool) :=
  reduceAxis (· || ·) false a axis

/-- 沿軸判斷是否全真，類似 `np.all(a, axis)`。 -/
def allAxis (a : NDArray Bool) (axis : Nat) : Except String (NDArray Bool) :=
  reduceAxis (· && ·) true a axis

/-- 非零元素的多維索引，類似 `np.nonzero(a)`。 -/
def nonzero (a : NDArray Float) : Array (Array Nat) :=
  (Array.range a.size).filterMap fun k =>
    if a.data[k]! != 0 then some (unravel a.shape k) else none

/-- 非零元素個數，類似 `np.count_nonzero(a)`。 -/
def countNonzero (a : NDArray Float) : Nat :=
  (a.data.filter (· != 0)).size

/-- 用同形狀的 Bool 遮罩取值，回傳一維陣列，類似 `a[mask]`。 -/
def whereMask [Inhabited α] (a : NDArray α) (mask : NDArray Bool) : Except String (NDArray α) := do
  unless a.shape == mask.shape do
    throw "whereMask: 遮罩與陣列形狀需相同"
  let sel := (Array.range a.size).filterMap fun k =>
    if mask.data[k]! then some a.data[k]! else none
  return { shape := #[sel.size], data := sel }

/-! ### 常用逐元素函數 -/

/-- 雙曲正切，類似 `np.tanh(a)`。 -/
def tanh (a : NDArray Float) : NDArray Float := a.map Float.tanh

/-- sigmoid：`1 / (1 + e^{-x})`。 -/
def sigmoid (a : NDArray Float) : NDArray Float :=
  a.map fun x => 1 / (1 + Float.exp (-x))

/-- 符號函數：正回 1、負回 -1、零回 0，類似 `np.sign(a)`。 -/
def sign (a : NDArray Float) : NDArray Float :=
  a.map fun x => if x > 0 then 1.0 else if x < 0 then -1.0 else 0.0

/-- 逐元素取兩者較大（支援廣播），類似 `np.maximum(a, b)`。 -/
def maximum [Inhabited α] [Max α] (a b : NDArray α) : Except String (NDArray α) :=
  zipWith max a b

/-- 逐元素取兩者較小（支援廣播），類似 `np.minimum(a, b)`。 -/
def minimum [Inhabited α] [Min α] (a b : NDArray α) : Except String (NDArray α) :=
  zipWith min a b

/-- 反正弦，類似 `np.arcsin(a)`。 -/
def arcsin (a : NDArray Float) : NDArray Float := a.map Float.asin

/-- 反餘弦，類似 `np.arccos(a)`。 -/
def arccos (a : NDArray Float) : NDArray Float := a.map Float.acos

/-- 反正切，類似 `np.arctan(a)`。 -/
def arctan (a : NDArray Float) : NDArray Float := a.map Float.atan

/-- 兩參數反正切（支援廣播），類似 `np.arctan2(a, b)`。 -/
def arctan2 (a b : NDArray Float) : Except String (NDArray Float) := zipWith Float.atan2 a b

/-! ## 排序與集合（第三階段） -/

/-- 沿軸排序（遞增），類似 `np.sort(a, axis)`。 -/
def sortAxis [Inhabited α] [LT α] [DecidableRel (fun (x y : α) => x < y)] (a : NDArray α) (axis : Nat) : Except String (NDArray α) := do
  unless axis < a.ndim do
    throw s!"sortAxis: 軸 {axis} 超出維度 {a.ndim}"
  let rest := a.shape.extract 0 axis ++ a.shape.extract (axis + 1) a.shape.size
  let restTotal := rest.foldl (· * ·) 1
  let n := a.shape[axis]!
  let st := strides a.shape
  let stOut := strides a.shape
  let data := Id.run do
    let mut arr : Array α := Array.replicate a.size a.data[0]!
    for r in [0:restTotal] do
      let ri := unravel rest r
      let elems := (Array.range n).map fun p =>
        let full := ri.extract 0 axis ++ #[p] ++ ri.extract axis ri.size
        a.data[rawFlat st full]!
      let sortedE := elems.qsort (fun x y => decide (x < y))
      for p in [0:n] do
        let oi := ri.extract 0 axis ++ #[p] ++ ri.extract axis ri.size
        arr := arr.set! (rawFlat stOut oi) sortedE[p]!
    return arr
  return { shape := a.shape, data := data }

/-- 攤平後排序的索引（遞增，鍵值相同時順序不定），類似 `np.argsort(a.ravel())`。 -/
def argsortAll [LT α] [Inhabited α] [DecidableRel (fun (x y : α) => x < y)] (a : NDArray α) : NDArray Nat :=
  let pairs := (Array.range a.size).map fun k => (a.data[k]!, k)
  let sorted := pairs.qsort (fun x y => decide (x.1 < y.1))
  { shape := #[a.size], data := sorted.map (·.2) }

/-- 沿軸排序的索引（遞增），類似 `np.argsort(a, axis)`。 -/
def argsortAxis [LT α] [Inhabited α] [DecidableRel (fun (x y : α) => x < y)] (a : NDArray α) (axis : Nat) : Except String (NDArray Nat) := do
  unless axis < a.ndim do
    throw s!"argsortAxis: 軸 {axis} 超出維度 {a.ndim}"
  let rest := a.shape.extract 0 axis ++ a.shape.extract (axis + 1) a.shape.size
  let restTotal := rest.foldl (· * ·) 1
  let n := a.shape[axis]!
  let st := strides a.shape
  let stOut := strides a.shape
  let data := Id.run do
    let mut arr : Array Nat := Array.replicate a.size 0
    for r in [0:restTotal] do
      let ri := unravel rest r
      let pairs := (Array.range n).map fun p =>
        let full := ri.extract 0 axis ++ #[p] ++ ri.extract axis ri.size
        (a.data[rawFlat st full]!, p)
      let sorted := pairs.qsort (fun x y => decide (x.1 < y.1))
      for p in [0:n] do
        let oi := ri.extract 0 axis ++ #[p] ++ ri.extract axis ri.size
        arr := arr.set! (rawFlat stOut oi) sorted[p]!.2
    return arr
  return { shape := a.shape, data := data }

/-- 去重並遞增排序，回傳一維陣列，類似 `np.unique(a)`。 -/
def unique [LT α] [Inhabited α] [DecidableEq α] [DecidableRel (fun (x y : α) => x < y)] (a : NDArray α) : NDArray α := Id.run do
  let s := a.flatten.data.qsort (fun x y => decide (x < y))
  let mut out : Array α := #[]
  let mut last : Option α := none
  for v in s do
    match last with
    | none =>
      out := out.push v
      last := some v
    | some prev =>
      if prev != v then
        out := out.push v
        last := some v
  return { shape := #[out.size], data := out }

/-- 在已排序的一維陣列中回傳 `v` 的插入位置（最左），類似 `np.searchsorted(a, v)`。 -/
def searchsorted [LT α] [DecidableRel (fun (x y : α) => x < y)] (sorted : NDArray α) (v : α) : Nat :=
  (sorted.flatten.data.filter (fun w => decide (w < v))).size

end NDArray
end Tensor
