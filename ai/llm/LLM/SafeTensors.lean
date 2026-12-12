import Lean.Data.Json

/-! # SafeTensors 讀取（roadmap7 #8，L3b：16-bit 儲存 + f32/f64 運算）

格式：8-byte LE header 長度 + JSON header（每 tensor：dtype / shape /
data_offsets）+ 原始資料區。權重保留 bf16/f16 的 `UInt16` 儲存，
運算時逐元素轉換（見 `LLM.Model` 的 matvec 內嵌轉換），
記憶體流量減半。F32 tensor 保留 `Array Float`。

Lean 的 `Float` 是 f64；bf16/f16 轉換直接組 f64 位元
（指數 rebias + 尾數左移），不經 f32 中介。 -/

namespace LLM

/-- bf16（UInt16 位元）→ Float（f64）。 -/
@[inline] def bf16ToFloat (u : UInt16) : Float :=
  let bits := u.toUInt64
  let sign := (bits >>> 15) &&& 1
  let exp := (bits >>> 7) &&& 0xFF
  let mant := bits &&& 0x7F
  if exp == 0 then
    -- zero / subnormal: value = mant/128 * 2^-126
    let v := mant.toNat.toFloat / 128.0 * (Float.pow 2.0 (-126.0))
    if sign == 1 then -v else v
  else if exp == 255 then
    if mant == 0 then (if sign == 1 then (-1.0/0.0) else (1.0/0.0))
    else 0.0/0.0
  else
    Float.ofBits ((sign <<< 63) ||| ((exp + 896) <<< 52) ||| (mant <<< 45))

/-- f16（UInt16 位元）→ Float（f64）。 -/
@[inline] def f16ToFloat (u : UInt16) : Float :=
  let bits := u.toUInt64
  let sign := (bits >>> 15) &&& 1
  let exp := (bits >>> 10) &&& 0x1F
  let mant := bits &&& 0x3FF
  if exp == 0 then
    let v := mant.toNat.toFloat / 1024.0 * (Float.pow 2.0 (-14.0))
    if sign == 1 then -v else v
  else if exp == 31 then
    if mant == 0 then (if sign == 1 then (-1.0/0.0) else (1.0/0.0))
    else 0.0/0.0
  else
    Float.ofBits ((sign <<< 63) ||| ((exp + 1008) <<< 52) ||| (mant <<< 42))

/-- Float → bf16 位元（round-to-nearest-even）。 -/
def floatToBf16 (x : Float) : UInt16 :=
  let bits := x.toBits
  -- f64 → f32 位元（截斷尾數，round-to-nearest-even 簡化版：加 0x7FFF + lsb）
  let sign := (bits >>> 63) &&& 1
  let exp64 := ((bits >>> 52) &&& 0x7FF).toNat
  let mant64 := bits &&& (((1 : UInt64) <<< 52) - 1)
  if exp64 == 0x7FF then
    -- inf / nan
    ((sign <<< 15) ||| ((0xFF : UInt64) <<< 7) ||| (if mant64 == 0 then (0 : UInt64) else 0x40)).toUInt16
  else if exp64 == 0 then
    (sign <<< 15).toUInt16
  else
    let exp32 := exp64 - 1023 + 127
    if exp32 >= 255 then
      ((sign <<< 15) ||| ((0xFF : UInt64) <<< 7)).toUInt16
    else if exp32 <= 0 then
      (sign <<< 15).toUInt16
    else
      -- f32 位元，再轉 bf16（round-to-nearest-even）
      let f32 : UInt64 := (sign <<< 31) ||| (exp32.toUInt64 <<< 23) ||| (mant64 >>> 29)
      let rounded := f32 + (0x7FFF : UInt64) + ((f32 >>> 16) &&& 1)
      (rounded >>> 16).toUInt16

inductive DType where
  | bf16 | f16 | f32
deriving Repr, BEq, Inhabited

def DType.ofString : String → Option DType
  | "BF16" => some .bf16
  | "F16" => some .f16
  | "F32" => some .f32
  | _ => none

def DType.elemBytes : DType → Nat
  | .bf16 => 2
  | .f16 => 2
  | .f32 => 4

/-- 一個 tensor 的儲存：16-bit 保留 UInt16，F32 保留 Float。 -/
inductive Storage where
  | u16 (dtype : DType) (data : Array UInt16)
  | f32 (data : Array Float)
deriving Inhabited

structure Tensor where
  shape : Array Nat
  storage : Storage
deriving Inhabited

namespace Tensor

def numel (t : Tensor) : Nat := t.shape.foldl (· * ·) 1

/-- 取第 i 個元素（轉 Float）。熱路徑請用 Model 的 matvec，不要逐元素呼叫。 -/
@[inline] def get (t : Tensor) (i : Nat) : Float :=
  match t.storage with
  | .u16 .bf16 d => bf16ToFloat d[i]!
  | .u16 .f16 d => f16ToFloat d[i]!
  | .u16 .f32 _ => 0.0
  | .f32 d => d[i]!

/-- 整個 tensor 轉 Array Float（小 tensor 如 norm 權重用）。 -/
def toFloatArray (t : Tensor) : Array Float :=
  match t.storage with
  | .u16 .bf16 d => d.map bf16ToFloat
  | .u16 .f16 d => d.map f16ToFloat
  | .u16 .f32 _ => #[]
  | .f32 d => d

@[inline] private def pushF32 (out : ByteArray) (bits : UInt32) : ByteArray :=
  (((out.push bits.toUInt8).push (bits >>> 8).toUInt8).push
    (bits >>> 16).toUInt8).push (bits >>> 24).toUInt8

/-- 整個 tensor dequantize 成 f32 little-endian ByteArray（ir 後端 matmul 用）。
bf16→f32 是精確的位元左移（`u <<< 16`），不經浮點運算；
f16 經 f64 轉 f32（精確，f16 值域 ⊂ f32）。 -/
def toF32Bytes (t : Tensor) : ByteArray := Id.run do
  let mut out := ByteArray.empty
  match t.storage with
  | .u16 .bf16 d =>
    for u in d do
      out := out.push 0
      out := out.push 0
      out := out.push u.toUInt8
      out := out.push (u >>> 8).toUInt8
  | .u16 .f16 d =>
    for u in d do
      out := pushF32 out (f16ToFloat u).toFloat32.toBits
  | .u16 .f32 _ => pure ()
  | .f32 d =>
    for v in d do
      out := pushF32 out v.toFloat32.toBits
  return out

end Tensor

structure SafeTensors where
  tensors : Array (String × Tensor)
deriving Inhabited

namespace SafeTensors

def get? (st : SafeTensors) (name : String) : Option Tensor :=
  st.tensors.find? (·.1 == name) |>.map (·.2)

def get! (st : SafeTensors) (name : String) : Tensor :=
  (st.get? name).getD default

def names (st : SafeTensors) : Array String := st.tensors.map (·.1)

private def readU16LE (b : ByteArray) (off : Nat) : UInt16 :=
  b[off]!.toUInt16 ||| (b[off+1]!.toUInt16 <<< 8)

private def readU32LE (b : ByteArray) (off : Nat) : UInt32 :=
  b[off]!.toUInt32 ||| (b[off+1]!.toUInt32 <<< 8) |||
  (b[off+2]!.toUInt32 <<< 16) ||| (b[off+3]!.toUInt32 <<< 24)

private def f32BitsToFloat (u : UInt32) : Float :=
  let bits := u.toUInt64
  let sign := (bits >>> 31) &&& 1
  let exp := (bits >>> 23) &&& 0xFF
  let mant := bits &&& 0x7FFFFF
  if exp == 0 then
    let v := mant.toNat.toFloat / 8388608.0 * (Float.pow 2.0 (-126.0))
    if sign == 1 then -v else v
  else if exp == 255 then
    if mant == 0 then (if sign == 1 then (-1.0/0.0) else (1.0/0.0)) else 0.0/0.0
  else
    Float.ofBits ((sign <<< 63) ||| ((exp + 896) <<< 52) ||| (mant <<< 29))

/-- 解析 safetensors 位元組。 -/
def parse (bytes : ByteArray) : Except String SafeTensors := do
  if bytes.size < 8 then throw "safetensors: file too small"
  let headerLen : Nat := Id.run do
    let mut v : Nat := 0
    for i in [:8] do
      v := v + bytes[i]!.toNat * (256 ^ i)
    return v
  if 8 + headerLen > bytes.size then throw "safetensors: header out of bounds"
  let headerStr := String.fromUTF8! (bytes.extract 8 (8 + headerLen))
  let json ← Lean.Json.parse headerStr
  let obj ← json.getObj?
  let dataStart := 8 + headerLen
  let mut tensors : Array (String × Tensor) := #[]
  for (name, info) in obj.toArray do
    if name == "__metadata__" then continue
    let dtypeStr ← (← info.getObjVal? "dtype").getStr?
    let dtype ← match DType.ofString dtypeStr with | some d => pure d | none => throw s!"safetensors: unsupported dtype {dtypeStr}"
    let shapeJson ← (← info.getObjVal? "shape").getArr?
    let mut shape : Array Nat := #[]
    for s in shapeJson do
      shape := shape.push (← s.getNat?)
    let offsJson ← (← info.getObjVal? "data_offsets").getArr?
    if offsJson.size != 2 then throw s!"safetensors: bad data_offsets for {name}"
    let start ← offsJson[0]!.getNat?
    let stop ← offsJson[1]!.getNat?
    let count := shape.foldl (· * ·) 1
    if stop - start != count * dtype.elemBytes then
      throw s!"safetensors: size mismatch for {name}"
    if dataStart + stop > bytes.size then
      throw s!"safetensors: data out of bounds for {name}"
    let storage : Storage := Id.run do
      match dtype with
      | .f32 =>
        let mut arr : Array Float := Array.mkEmpty count
        for i in [:count] do
          arr := arr.push (f32BitsToFloat (readU32LE bytes (dataStart + start + i * 4)))
        return Storage.f32 arr
      | d =>
        let mut arr : Array UInt16 := Array.mkEmpty count
        for i in [:count] do
          arr := arr.push (readU16LE bytes (dataStart + start + i * 2))
        return .u16 d arr
    tensors := tensors.push (name, ⟨shape, storage⟩)
  return ⟨tensors⟩

def loadFile (path : System.FilePath) : IO SafeTensors := do
  let bytes ← IO.FS.readBinFile path
  match parse bytes with
  | .ok st => return st
  | .error e => throw (IO.userError e)

end SafeTensors

end LLM
