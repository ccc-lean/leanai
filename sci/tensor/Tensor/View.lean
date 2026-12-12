import Tensor.Core
import Tensor.Ops

namespace Tensor

/-! ## 步幅式 View（零拷貝的切片與形狀操作）

`View` 只保存「底層陣列 + 形狀 + 步幅（可為負）+ 偏移量」，
切片、轉置、反轉等操作都是 O(1) 的後設資料調整，讀值時才依步幅計算位置，
最後用 `toDense` 物化成新的 NDArray（拷貝）。
對應 NumPy 的 view 語意（`a[1:5:2]`、`a.T`、`a[::-1]` 不複製資料）。 -/

/-- 以元素數為單位的步幅 view（步幅可為負，代表反向走訪）。 -/
structure View where
  shape : Array Nat
  strides : Array Int
  offset : Int
  base : NDArray Float
deriving Inhabited

namespace View

/-- 由稠密陣列建立涵蓋全部元素的 view，O(1)。 -/
def ofDense (a : NDArray Float) : View :=
  { shape := a.shape,
    strides := (NDArray.strides a.shape).map Int.ofNat,
    offset := 0,
    base := a }

/-- 元素總數。 -/
def size (v : View) : Nat := v.shape.foldl (· * ·) 1

/-- 以多維索引讀值；越界回傳 `none`。 -/
def get (v : View) (idx : Array Nat) : Option Float := do
  if idx.size != v.shape.size then none
  else if (idx.zip v.shape).any (fun p => decide (p.1 >= p.2)) then none
  else
    let off := v.offset + (idx.zip v.strides).foldl (fun acc p => acc + (p.1 : Int) * p.2) 0
    if off < 0 then none else v.base.data[off.toNat]?

/-- 沿軸切片（`step` 為正；反轉請用 `flip`），O(1) 且不改動底層資料。 -/
def slice (v : View) (axis : Nat) (start stop : Int) (step : Nat := 1) :
    Except String View := do
  unless axis < v.shape.size do
    throw s!"View.slice: 軸 {axis} 超出維度 {v.shape.size}"
  unless step > 0 do
    throw "View.slice: step 不可為 0"
  let len := v.shape[axis]!
  let normIdx (x : Int) : Nat :=
    let x' := if x < 0 then x + len else x
    (max 0 (min x' len)).toNat
  let s := normIdx start
  let e := normIdx stop
  -- 產生的索引個數：ceil((e - s) / step)
  let count := if e <= s then 0 else (e - s + step - 1) / step
  return { v with
    shape := v.shape.set! axis count,
    strides := v.strides.set! axis (v.strides[axis]! * step),
    offset := v.offset + (s : Int) * v.strides[axis]! }

/-- 沿軸反轉（負步幅），O(1)，類似 `a[::-1]` 沿該軸。 -/
def flip (v : View) (axis : Nat) : Except String View := do
  unless axis < v.shape.size do
    throw s!"View.flip: 軸 {axis} 超出維度 {v.shape.size}"
  let len := v.shape[axis]!
  return { v with
    strides := v.strides.set! axis (-v.strides[axis]!),
    offset := v.offset + (len - 1) * v.strides[axis]! }

/-- 任意軸排列（廣義轉置），O(1)，類似 `np.transpose(a, axes)`。 -/
def permute (v : View) (perm : Array Nat) : Except String View := do
  unless perm.size == v.shape.size do
    throw s!"View.permute: perm 長度需為 {v.shape.size}"
  unless (Array.range v.shape.size).all (fun i => perm.contains i) do
    throw "View.permute: perm 需為完整排列"
  return { v with
    shape := perm.map (fun i => v.shape[i]!),
    strides := perm.map (fun i => v.strides[i]!) }

/-- 在第 axis 軸插入大小為 n、步幅 0 的維度（廣播讀值），O(1)，
    類似 `np.broadcast_to` 的單軸版本。 -/
def expand (v : View) (axis : Nat) (n : Nat) : Except String View := do
  unless axis <= v.shape.size do
    throw s!"View.expand: 軸 {axis} 需 ≤ 維度 {v.shape.size}"
  return { v with
    shape := v.shape.extract 0 axis ++ #[n] ++ v.shape.extract axis v.shape.size,
    strides := v.strides.extract 0 axis ++ #[0] ++ v.strides.extract axis v.strides.size }

/-- 移除大小為 1 的軸（後設資料操作），類似 `np.squeeze`。 -/
def squeezeAxis (v : View) (axis : Nat) : Except String View := do
  unless axis < v.shape.size do
    throw s!"View.squeezeAxis: 軸 {axis} 超出維度 {v.shape.size}"
  unless v.shape[axis]! == 1 do
    throw s!"View.squeezeAxis: 軸 {axis} 的大小不是 1"
  return { v with
    shape := v.shape.extract 0 axis ++ v.shape.extract (axis + 1) v.shape.size,
    strides := v.strides.extract 0 axis ++ v.strides.extract (axis + 1) v.strides.size }

/-- 取第 i 列的 view，O(1)，類似 `a[i, :]`。 -/
def row (v : View) (i : Nat) : Except String View := do
  unless v.shape.size == 2 && i < v.shape[0]! do
    throw "View.row: 需要二維且索引有效"
  let r ← v.slice 0 i (i + 1) 1
  r.squeezeAxis 0

/-- 取第 j 行的 view，O(1)，類似 `a[:, j]`。 -/
def col (v : View) (j : Nat) : Except String View := do
  unless v.shape.size == 2 && j < v.shape[1]! do
    throw "View.col: 需要二維且索引有效"
  let c ← v.slice 1 j (j + 1) 1
  c.squeezeAxis 1

/-- 物化成新的稠密 NDArray（此時才拷貝資料），類似 `np.ascontiguousarray`。 -/
def toDense (v : View) : NDArray Float :=
  { shape := v.shape,
    data := (Array.range v.size).map fun k =>
      let idx := NDArray.unravel v.shape k
      (v.get idx).getD 0.0 }

end View
end Tensor
