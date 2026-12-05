import Tensor.Core
import Tensor.Ops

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

end NDArray
end Tensor
