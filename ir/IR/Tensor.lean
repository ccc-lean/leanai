/-! # ir 的張量表示（flat f32 + 形狀）

Phase 1 的參考實作用：`Tensor` 是連續的 f32 一維資料＋形狀。
獨立於 tensor 套件（ir/ 無依賴），語意與 NumPy 的 row-major 一致。 -/

namespace IR

abbrev Shape := Array Nat

/-- 連續（row-major）的 f32 張量。 -/
structure Tensor where
  shape : Shape
  data : Array Float
  deriving Repr, Inhabited

namespace Tensor

def size (t : Tensor) : Nat := t.shape.foldl (· * ·) 1

/-- row-major stride。 -/
def stridesOf (shape : Shape) : Shape := Id.run do
  let n := shape.size
  let mut st : Array Nat := Array.replicate n 1
  let mut acc := 1
  for i in [0:n] do
    let k := n - 1 - i
    st := st.set! k acc
    acc := acc * shape[k]!
  return st

/-- 以多維索引取值。 -/
def get (t : Tensor) (idx : Array Nat) : Float :=
  let flat := (idx.zip (stridesOf t.shape)).foldl (fun acc p => acc + p.1 * p.2) 0
  t.data.getD flat 0

/-- 建立全零張量。 -/
def zeros (shape : Shape) : Tensor := { shape, data := Array.replicate (shape.foldl (· * ·) 1) 0 }

/-- 逐元素套用（兩張量形狀需相同）。 -/
def map2 (f : Float → Float → Float) (a b : Tensor) : Except String Tensor := do
  unless a.shape == b.shape do
    throw s!"map2: 形狀不符 {a.shape} vs {b.shape}"
  return { a with data := (a.data.zip b.data).map (fun p => f p.1 p.2) }

/-- 逐元素套用（一元）。 -/
def map1 (f : Float → Float) (a : Tensor) : Tensor :=
  { a with data := a.data.map f }

/-- 矩陣乘法（二維）。 -/
def matmul (a b : Tensor) : Except String Tensor := do
  unless a.shape.size == 2 && b.shape.size == 2 do
    throw s!"matmul: 需要二維張量（{a.shape} · {b.shape}）"
  let M := a.shape[0]!
  let K := a.shape[1]!
  unless b.shape[0]! == K do
    throw s!"matmul: 內維不符 {a.shape} · {b.shape}"
  let N := b.shape[1]!
  let data : Array Float := Id.run do
    let mut out : Array Float := Array.replicate (M * N) 0
    for i in [0:M] do
      for k in [0:K] do
        let aik := a.data[i * K + k]!
        for j in [0:N] do
          out := out.set! (i * N + j) (out.getD (i * N + j) 0 + aik * b.data.getD (k * N + j) 0)
    return out
  return { shape := #[M, N], data }

/-- 沿軸縮減（`f` 為累積函數、`init` 為初始值）。 -/
def reduceAxis (f : Float → Float → Float) (init : Float) (t : Tensor) (axis : Nat)
    (keepDims : Bool := false) : Except String Tensor := do
  unless axis < t.shape.size do
    throw s!"reduceAxis: axis {axis} 超出維度 {t.shape.size}"
  let outShape :=
    if keepDims then t.shape.set! axis 1
    else (t.shape.take axis ++ t.shape.drop (axis + 1))
  let inStrides := stridesOf t.shape
  let outStrides := stridesOf outShape
  let data : Array Float := Id.run do
    let mut out : Array Float := Array.replicate (outShape.foldl (· * ·) 1) init
    let mut idx : Array Nat := Array.replicate t.shape.size 0
    for flat in [0:t.data.size] do
      let oidx := if keepDims then idx.set! axis 0 else (idx.take axis ++ idx.drop (axis + 1))
      let oflat := (oidx.zip outStrides).foldl (fun acc p => acc + p.1 * p.2) 0
      out := out.set! oflat (f (out.getD oflat init) t.data[flat]!)
      -- row-major 前進
      let mut k := t.shape.size
      let mut carry := true
      while carry && k > 0 do
        k := k - 1
        if idx[k]! + 1 < t.shape[k]! then
          idx := idx.set! k (idx[k]! + 1)
          carry := false
        else
          idx := idx.set! k 0
      let _ := flat
    return out
  return { shape := outShape, data }

/-- 沿軸求和。 -/
def sumAxis (t : Tensor) (axis : Nat) (keepDims : Bool := false) : Except String Tensor :=
  reduceAxis (· + ·) 0 t axis keepDims

/-- 沿軸取最大。 -/
def maxAxis (t : Tensor) (axis : Nat) (keepDims : Bool := false) : Except String Tensor :=
  reduceAxis max (-1.0e30) t axis keepDims

/-- 沿軸平均。 -/
def meanAxis (t : Tensor) (axis : Nat) (keepDims : Bool := false) : Except String Tensor := do
  let s ← sumAxis t axis keepDims
  let n := t.shape[axis]!.toFloat
  return { s with data := s.data.map (· / n) }

end Tensor

end IR
