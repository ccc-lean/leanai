import IR.Tensor
import IR.Graph

open Lean

/-- 執行二元 kernel（op：0=add 1=sub 2=mul 3=div）。 -/
@[extern "leanai_ir_run_bin"]
opaque runBinFF (op : UInt32) (count : UInt64) (a b : @& ByteArray) (out : ByteArray) : IO ByteArray

/-- 執行一元 kernel（op：0=relu 1=sigmoid 2=tanh 3=exp 4=neg）。 -/
@[extern "leanai_ir_run_un"]
opaque runUnFF (op : UInt32) (count : UInt64) (a : @& ByteArray) (out : ByteArray) : IO ByteArray

/-- 取得錯誤訊息。 -/
@[extern "leanai_ir_last_error"]
opaque lastErrorMsg : IO String

/-- Tensor → f32 LE ByteArray。 -/
def toF32leBytes (t : IR.Tensor) : ByteArray :=
  (Array.range t.data.size).foldl (fun (a : ByteArray) (i : Nat) =>
    let bits := t.data[i]!.toFloat32.toBits
    (List.range 4).foldl (fun (a : ByteArray) (k : Nat) =>
      a.push (((bits >>> (8 * UInt32.ofNat k)) &&& 0xFF).toUInt8)) a) ByteArray.empty

/-- f32 LE ByteArray → Tensor。 -/
def ofF32leBytes (shape : IR.Shape) (b : ByteArray) : IR.Tensor :=
  let data := (Array.range (b.size / 4)).map fun i =>
    let bits : UInt32 :=
      (b[i*4]!.toUInt32) ||| ((b[i*4+1]!.toUInt32) <<< 8) |||
      ((b[i*4+2]!.toUInt32) <<< 16) ||| ((b[i*4+3]!.toUInt32) <<< 24)
    (Float32.ofBits bits).toFloat
  { shape := shape, data := data }

/-- JIT 執行二元運算（f32 精度）。 -/
def IR.Jit.runBin (op : IR.BinOp) (a b : IR.Tensor) : IO IR.Tensor := do
  unless a.shape == b.shape do
    throw (IO.userError s!"形狀不符 {a.shape} vs {b.shape}")
  let opN : UInt32 := match op with
    | .add => 0 | .sub => 1 | .mul => 2 | .div => 3
  let zero := IR.Tensor.zeros a.shape
  let filled ← runBinFF opN (UInt64.ofNat a.data.size) (toF32leBytes a) (toF32leBytes b) (toF32leBytes zero)
  return ofF32leBytes a.shape filled

/-- JIT 執行一元運算（f32 精度）。 -/
def IR.Jit.runUn (op : IR.UnOp) (a : IR.Tensor) : IO IR.Tensor := do
  let opN : UInt32 := match op with
    | .relu => 0 | .sigmoid => 1 | .tanh => 2 | .exp => 3 | .neg => 4
  let zero := IR.Tensor.zeros a.shape
  let filled ← runUnFF opN (UInt64.ofNat a.data.size) (toF32leBytes a) (toF32leBytes zero)
  return ofF32leBytes a.shape filled
