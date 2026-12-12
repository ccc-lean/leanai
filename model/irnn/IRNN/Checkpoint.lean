import IRNN.Transformer
import Data.Text

/-! # IRNN GPT checkpoint 的存檔與載入（對應 `NN.Checkpoint`）

自訂二進位格式，float 以 IEEE 754 bits 精確保存。magic 為 `"IRNGPT01"`，
其餘格式與 `NN.Checkpoint` 相同（整數皆為小端 u64）。 -/

namespace IRNN
open IR

private def magic : ByteArray := "IRNGPT01".toUTF8

/-- 小端 u64 寫入。 -/
def putU64 (b : ByteArray) (v : UInt64) : ByteArray := Id.run do
  let mut b := b
  for i in [0:8] do
    b := b.push ((v >>> (8 * UInt64.ofNat i)) &&& 0xFF).toUInt8
  return b

/-- 讀取小端 u64；不足 8 位元組時回傳 none。 -/
def getU64 (b : ByteArray) (off : Nat) : Option UInt64 :=
  if off + 8 > b.size then none
  else Id.run do
    let mut v : UInt64 := 0
    for i in [0:8] do
      v := v ||| (b[off + i]!.toUInt64 <<< (8 * UInt64.ofNat i))
    return some v

private def putF64 (b : ByteArray) (x : Float) : ByteArray := putU64 b x.toBits
private def getF64 (b : ByteArray) (off : Nat) : Option Float := (getU64 b off).map Float.ofBits

/-- 把 GPT 模型（設定、字彙表、參數）存成二進位檔。 -/
def saveGpt (path : System.FilePath) (cfg : GPTConfig) (vocab : Data.Vocab)
    (params : List Tensor) : IO Unit := do
  if vocab.size != cfg.vocab then
    throw (IO.userError s!"saveGpt: 字彙表大小 {vocab.size} 與設定 {cfg.vocab} 不符")
  let expected := cfg.paramShapes
  if params.length != expected.length then
    throw (IO.userError s!"saveGpt: 參數數量 {params.length} 與設定不符（{expected.length}）")
  let mut b := magic
  b := putU64 b (UInt64.ofNat cfg.vocab)
  b := putU64 b (UInt64.ofNat cfg.dim)
  b := putU64 b (UInt64.ofNat cfg.ctx)
  b := putU64 b (UInt64.ofNat vocab.chars.size)
  for c in vocab.chars do
    let cs := c.toString.toUTF8
    b := putU64 b (UInt64.ofNat cs.size)
    b := b ++ cs
  b := putU64 b (UInt64.ofNat params.length)
  for (p, shp) in params.zip expected do
    if p.shape != shp then
      throw (IO.userError s!"saveGpt: 參數形狀 {p.shape.toList} 與設定 {shp.toList} 不符")
    b := putU64 b p.shape.size.toUInt64
    for d in p.shape do
      b := putU64 b (UInt64.ofNat d)
    b := putU64 b (UInt64.ofNat p.data.size)
    for x in p.data do
      b := putF64 b x
  IO.FS.writeBinFile path b

/-- 從二進位檔載入 GPT 模型；檔案毀損或形狀不符時回傳錯誤訊息。 -/
def loadGpt (path : System.FilePath) : IO (GPTConfig × Data.Vocab × List Tensor) := do
  let b ← IO.FS.readBinFile path
  if b.size < magic.size || b.extract 0 magic.size != magic then
    throw (IO.userError "loadGpt: 不是 IRNGPT checkpoint（magic 不符）")
  let some v64 := getU64 b 8 | throw (IO.userError "loadGpt: 檔案不完整（vocab）")
  let some d64 := getU64 b 16 | throw (IO.userError "loadGpt: 檔案不完整（dim）")
  let some c64 := getU64 b 24 | throw (IO.userError "loadGpt: 檔案不完整（ctx）")
  let some nc := getU64 b 32 | throw (IO.userError "loadGpt: 檔案不完整（nchars）")
  let cfg : GPTConfig := { vocab := v64.toNat, dim := d64.toNat, ctx := c64.toNat }
  let mut off := 40
  let mut chars : Array Char := #[]
  for _ in [0:nc.toNat] do
    let some len := getU64 b off | throw (IO.userError "loadGpt: 檔案不完整（字元）")
    off := off + 8
    if off + len.toNat > b.size then throw (IO.userError "loadGpt: 檔案不完整（字元內容）")
    let bytes := b.extract off (off + len.toNat)
    match String.fromUTF8? bytes with
    | none => throw (IO.userError "loadGpt: 字彙表含非 UTF-8 位元組")
    | some s =>
      let cs := s.toList
      if cs.length != 1 then throw (IO.userError "loadGpt: 字彙表字元應恰為一個字")
      chars := chars.push cs.head!
    off := off + len.toNat
  let some np := getU64 b off | throw (IO.userError "loadGpt: 檔案不完整（nparams）")
  off := off + 8
  let mut params : List Tensor := []
  for _ in [0:np.toNat] do
    let some nd := getU64 b off | throw (IO.userError "loadGpt: 檔案不完整（維度數）")
    off := off + 8
    let mut shape : Array Nat := #[]
    for _ in [0:nd.toNat] do
      let some d := getU64 b off | throw (IO.userError "loadGpt: 檔案不完整（維度）")
      off := off + 8
      shape := shape.push d.toNat
    let some n := getU64 b off | throw (IO.userError "loadGpt: 檔案不完整（元素數）")
    off := off + 8
    if shape.foldl (· * ·) 1 != n.toNat then
      throw (IO.userError "loadGpt: 張量的維度與元素數不符")
    let mut data : Array Float := #[]
    for _ in [0:n.toNat] do
      let some x := getF64 b off | throw (IO.userError "loadGpt: 檔案不完整（資料）")
      off := off + 8
      data := data.push x
    params := params ++ [{ shape := shape, data := data }]
  if off != b.size then
    throw (IO.userError s!"loadGpt: 檔案尾端有 {b.size - off} 個多餘位元組")
  -- 形狀驗證
  let expected := cfg.paramShapes
  if params.length != expected.length then
    throw (IO.userError s!"loadGpt: 參數數量 {params.length} 與設定不符（{expected.length}）")
  for (p, shp) in params.zip expected do
    if p.shape != shp then
      throw (IO.userError s!"loadGpt: 參數形狀 {p.shape.toList} 與設定 {shp.toList} 不符")
  return (cfg, ⟨chars⟩, params)

end IRNN
