import Tensor.Core
import Tensor.Ops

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

/-! ## 索引與形狀（對齊 NumPy 的日常操作；皆為拷貝式實作） -/

/-- 沿軸切片，類似 `a[start:stop:step]`。`start`/`stop` 為 `Int`（負值從尾端算，
    之後夾到 `[0, len]`）；`step` 為正整數（反轉請用 `flip`）。 -/
def sliceAxis [Inhabited α] (a : NDArray α) (axis : Nat) (start stop : Int) (step : Nat := 1) :
    Except String (NDArray α) := do
  unless axis < a.ndim do
    throw s!"sliceAxis: 軸 {axis} 超出維度 {a.ndim}"
  unless step > 0 do
    throw "sliceAxis: step 不可為 0"
  let len := a.shape[axis]!
  let normIdx (v : Int) : Nat :=
    let v' := if v < 0 then v + len else v
    (max 0 (min v' len)).toNat
  let s := normIdx start
  let e := normIdx stop
  let idxs : Array Nat := Id.run do
    let mut arr := #[]
    let mut i := s
    while i < e do
      arr := arr.push i
      i := i + step
    return arr
  let outShape := a.shape.extract 0 axis ++ #[idxs.size] ++ a.shape.extract (axis + 1) a.shape.size
  let st := strides a.shape
  let data := (Array.range (outShape.foldl (· * ·) 1)).map fun k =>
    let oi := unravel outShape k
    let full := oi.extract 0 axis ++ #[idxs[oi[axis]!]!] ++ oi.extract (axis + 1) oi.size
    a.data[rawFlat st full]!
  return { shape := outShape, data := data }

/-- 沿任意軸串接兩個陣列（除串接軸外，其餘軸大小需相同），類似 `np.concatenate([a, b], axis)`。 -/
def concatenate [Inhabited α] (a b : NDArray α) (axis : Nat) : Except String (NDArray α) := do
  unless a.ndim > 0 && a.ndim == b.ndim do
    throw "concatenate: 兩陣列維度需相同且非 0 維"
  unless axis < a.ndim do
    throw s!"concatenate: 軸 {axis} 超出維度 {a.ndim}"
  let rest (s : Array Nat) := s.extract 0 axis ++ s.extract (axis + 1) s.size
  unless rest a.shape == rest b.shape do
    throw "concatenate: 除串接軸外形狀需相同"
  let outShape := a.shape.set! axis (a.shape[axis]! + b.shape[axis]!)
  let aLen := a.shape[axis]!
  let stA := strides a.shape
  let stB := strides b.shape
  let data := (Array.range (outShape.foldl (· * ·) 1)).map fun k =>
    let oi := unravel outShape k
    if oi[axis]! < aLen then
      a.data[rawFlat stA oi]!
    else
      b.data[rawFlat stB (oi.set! axis (oi[axis]! - aLen))]!
  return { shape := outShape, data := data }

/-- 移除所有大小為 1 的維度，類似 `np.squeeze(a)`。 -/
def squeeze (a : NDArray α) : NDArray α :=
  { shape := a.shape.filter (· != 1), data := a.data }

/-- 移除指定的大小為 1 的軸，類似 `np.squeeze(a, axis)`。 -/
def squeezeAxis (a : NDArray α) (axis : Nat) : Except String (NDArray α) := do
  unless axis < a.ndim do
    throw s!"squeezeAxis: 軸 {axis} 超出維度 {a.ndim}"
  unless a.shape[axis]! == 1 do
    throw s!"squeezeAxis: 軸 {axis} 的大小不是 1"
  return { shape := a.shape.extract 0 axis ++ a.shape.extract (axis + 1) a.shape.size, data := a.data }

/-- 在第 axis 軸前插入大小為 1 的維度，類似 `np.expand_dims(a, axis)`。 -/
def expandDims (a : NDArray α) (axis : Nat) : Except String (NDArray α) := do
  unless axis <= a.ndim do
    throw s!"expandDims: 軸 {axis} 需 ≤ 維度 {a.ndim}"
  return { shape := a.shape.extract 0 axis ++ #[1] ++ a.shape.extract axis a.shape.size, data := a.data }

/-- 任意軸排列的廣義轉置，類似 `np.transpose(a, axes)`；`perm` 需為完整排列，
    現有 `transpose` 即 `permuteAxes a #[1, 0]`。 -/
def permuteAxes [Inhabited α] (a : NDArray α) (perm : Array Nat) : Except String (NDArray α) := do
  unless perm.size == a.ndim do
    throw s!"permuteAxes: perm 長度需為 {a.ndim}"
  unless (Array.range a.ndim).all (fun i => perm.contains i) do
    throw "permuteAxes: perm 需為完整排列"
  let newShape := perm.map (fun i => a.shape[i]!)
  let st := strides a.shape
  -- invPerm[j] = j 在 perm 中的位置
  let invPerm : Array Nat := Id.run do
    let mut arr := (Array.range a.ndim).map fun _ => 0
    for p in [0:a.ndim] do
      arr := arr.set! perm[p]! p
    return arr
  let data := (Array.range a.size).map fun k =>
    let oi := unravel newShape k
    let full := (Array.range a.ndim).map fun j => oi[invPerm[j]!]!
    a.data[rawFlat st full]!
  return { shape := newShape, data := data }

/-- 沿各軸重複整個陣列，類似 `np.tile(a, reps)`；`reps` 長度需與維度相同。 -/
def tile [Inhabited α] (a : NDArray α) (reps : Array Nat) : Except String (NDArray α) := do
  unless reps.size == a.ndim do
    throw s!"tile: reps 長度需為 {a.ndim}"
  let newShape := (a.shape.zip reps).map (fun p => p.1 * p.2)
  let st := strides a.shape
  let data := (Array.range (newShape.foldl (· * ·) 1)).map fun k =>
    let oi := unravel newShape k
    let full := (oi.zip a.shape).map (fun p => p.1 % p.2)
    a.data[rawFlat st full]!
  return { shape := newShape, data := data }

/-- 沿軸把每個元素重複 n 次，類似 `np.repeat(a, n, axis)`。 -/
def repeatAxis [Inhabited α] (a : NDArray α) (n : Nat) (axis : Nat) : Except String (NDArray α) := do
  unless axis < a.ndim do
    throw s!"repeatAxis: 軸 {axis} 超出維度 {a.ndim}"
  let len := a.shape[axis]!
  let outShape := a.shape.set! axis (len * n)
  let st := strides a.shape
  let data := (Array.range (outShape.foldl (· * ·) 1)).map fun k =>
    let oi := unravel outShape k
    let full := oi.set! axis (oi[axis]! / n)
    a.data[rawFlat st full]!
  return { shape := outShape, data := data }

/-- 沿軸反轉，類似 `np.flip(a, axis)`。 -/
def flip [Inhabited α] (a : NDArray α) (axis : Nat) : Except String (NDArray α) := do
  unless axis < a.ndim do
    throw s!"flip: 軸 {axis} 超出維度 {a.ndim}"
  let len := a.shape[axis]!
  let st := strides a.shape
  let data := (Array.range a.size).map fun k =>
    let oi := unravel a.shape k
    let full := oi.set! axis (len - 1 - oi[axis]!)
    a.data[rawFlat st full]!
  return { shape := a.shape, data := data }

/-- 沿軸循環位移，類似 `np.roll(a, shift, axis)`；`shift` 可為負。 -/
def roll [Inhabited α] (a : NDArray α) (shift : Int) (axis : Nat) : Except String (NDArray α) := do
  unless axis < a.ndim do
    throw s!"roll: 軸 {axis} 超出維度 {a.ndim}"
  let len := a.shape[axis]!
  if len == 0 then
    return a
  let s := ((shift % len) + len) % len
  let st := strides a.shape
  let data := (Array.range a.size).map fun k =>
    let oi := unravel a.shape k
    let full := oi.set! axis ((oi[axis]! + len - s.toNat) % len)
    a.data[rawFlat st full]!
  return { shape := a.shape, data := data }

/-- 上三角（含第 k 條對角線），其餘補 0，類似 `np.triu(a, k)`；需二維。 -/
def triu [Inhabited α] [OfNat α 0] (a : NDArray α) (k : Int := 0) : Except String (NDArray α) := do
  unless a.ndim == 2 do
    throw "triu: 需要二維陣列"
  let r := a.shape[0]!
  let c := a.shape[1]!
  let data := (Array.range (r * c)).map fun idx =>
    let i := Int.ofNat (idx / c)
    let j := Int.ofNat (idx % c)
    if j >= i + k then a.data[idx]! else 0
  return { shape := a.shape, data := data }

/-- 下三角（含第 k 條對角線），其餘補 0，類似 `np.tril(a, k)`；需二維。 -/
def tril [Inhabited α] [OfNat α 0] (a : NDArray α) (k : Int := 0) : Except String (NDArray α) := do
  unless a.ndim == 2 do
    throw "tril: 需要二維陣列"
  let r := a.shape[0]!
  let c := a.shape[1]!
  let data := (Array.range (r * c)).map fun idx =>
    let i := Int.ofNat (idx / c)
    let j := Int.ofNat (idx % c)
    if j <= i + k then a.data[idx]! else 0
  return { shape := a.shape, data := data }

/-- 每個維度兩側各補 width 個常數 v，類似 `np.pad(a, width, constant_values=v)`。 -/
def pad [Inhabited α] (a : NDArray α) (width : Nat) (v : α) : NDArray α :=
  let newShape := a.shape.map (· + 2 * width)
  let st := strides a.shape
  let data := (Array.range (newShape.foldl (· * ·) 1)).map fun k =>
    let oi := unravel newShape k
    let inBounds := (oi.zip a.shape).all (fun p => p.1 >= width && p.1 < p.2 + width)
    if inBounds then
      let full := (Array.range a.ndim).map fun j => oi[j]! - width
      a.data[rawFlat st full]!
    else v
  { shape := newShape, data := data }

end NDArray
end Tensor
