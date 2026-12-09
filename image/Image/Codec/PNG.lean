import Image.Image
import Image.Codec.Inflate
import Image.Codec.Deflate

namespace ImgLib

/-! ## PNG 编解码
- 读取：8 位深度，非交错；颜色类型 0(灰阶)、2(RGB)、3(调色盘)、4(灰阶+Alpha)、6(RGBA)。
  Alpha 通道会被丢弃，调色盘会展开为 RGB。
- 写入：8 位，灰阶(0) 或 RGB(2)，IDAT 使用 LZ77 + 固定霍夫曼压缩，若压缩无效则退回未压缩的 stored 块。 -/

def beBytes (v : Nat) (n : Nat) : Array UInt8 :=
  (Array.range n).map fun k => UInt8.ofNat ((v / 256 ^ (n - 1 - k)) % 256)

def readBE (bs : ByteArray) (off n : Nat) : Nat := Id.run do
  let mut v := 0
  for k in [0:n] do
    v := v * 256 + (bs.get! (off + k)).toNat
  return v

def crcTable : Array UInt32 := Id.run do
  let mut t : Array UInt32 := Array.mkEmpty 256
  for n in [0:256] do
    let mut c : UInt32 := n.toUInt32
    for _ in [0:8] do
      if (c &&& 1) != 0 then c := (0xEDB88320 : UInt32) ^^^ (c >>> 1) else c := c >>> 1
    t := t.push c
  return t

def crc32 (bytes : Array UInt8) : UInt32 := Id.run do
  let mut c : UInt32 := 0xFFFFFFFF
  for b in bytes do
    c := crcTable[((c ^^^ b.toUInt32) &&& 0xFF).toNat]! ^^^ (c >>> 8)
  return c ^^^ 0xFFFFFFFF

/-- 生成一个 PNG 块：长度 + 类型 + 数据 + CRC。 -/
def pngChunk (ty : String) (data : Array UInt8) : Array UInt8 :=
  let tyb := ty.toUTF8.data
  let crc := crc32 (tyb ++ data)
  beBytes data.size 4 ++ tyb ++ data ++ beBytes crc.toNat 4

/-- 以 stored 块包装为 zlib 串流。 -/
def zlibStore (raw : Array UInt8) : Array UInt8 := Id.run do
  let n := raw.size
  let mut out : Array UInt8 := #[0x78, 0x01]
  let nb := if n == 0 then 1 else (n + 65534) / 65535
  for bi in [0:nb] do
    let start := bi * 65535
    let len := min 65535 (n - start)
    let final : UInt8 := if bi + 1 == nb then 1 else 0
    let nlen := 65535 - len
    out := out.push final
    out := out.push (UInt8.ofNat (len % 256))
    out := out.push (UInt8.ofNat (len / 256))
    out := out.push (UInt8.ofNat (nlen % 256))
    out := out.push (UInt8.ofNat (nlen / 256))
    for i in [0:len] do
      out := out.push raw[start + i]!
  return out ++ beBytes (adler32 raw) 4

def encodePNG (img : Image) : ByteArray := Id.run do
  let ct : Nat := if img.channels == 1 then 0 else 2
  let ihdr := beBytes img.width 4 ++ beBytes img.height 4 ++ #[8, UInt8.ofNat ct, 0, 0, 0]
  let mut raw : Array UInt8 := Array.mkEmpty (img.height * (img.width * img.channels + 1))
  for y in [0:img.height] do
    raw := raw.push 0
    for x in [0:img.width] do
      for c in [0:img.channels] do
        raw := raw.push (img.get x y c)
  let sig : Array UInt8 := #[137, 80, 78, 71, 13, 10, 26, 10]
  -- 压缩与未压缩两者取较小者（随机数据压缩后可能变大）
  let stored := zlibStore raw
  let comp := zlibCompress raw
  let z := if comp.size < stored.size then comp else stored
  let body := sig ++ pngChunk "IHDR" ihdr ++ pngChunk "IDAT" z ++ pngChunk "IEND" #[]
  return ByteArray.mk body

def paeth (a b c : Nat) : Nat :=
  let p : Int := (a : Int) + (b : Int) - (c : Int)
  let pa := (p - (a : Int)).natAbs
  let pb := (p - (b : Int)).natAbs
  let pc := (p - (c : Int)).natAbs
  if pa <= pb && pa <= pc then a else if pb <= pc then b else c

def decodePNG (bs : ByteArray) : Except String Image := do
  if bs.size < 8 || (bs.extract 0 8).data != #[137, 80, 78, 71, 13, 10, 26, 10] then
    throw "不是 PNG 文件"
  let mut pos := 8
  let mut w := 0
  let mut h := 0
  let mut depth := 0
  let mut ct := 0
  let mut interlace := 0
  let mut palette : Array UInt8 := #[]
  let mut idat : Array UInt8 := #[]
  let mut done := false
  for _ in [0:bs.size] do
    if done || pos + 12 > bs.size then break
    let len := readBE bs pos 4
    let ty := String.mk ((List.range 4).map fun k => Char.ofNat (bs.get! (pos + 4 + k)).toNat)
    if pos + 12 + len > bs.size then throw s!"PNG 块 {ty} 长度越界"
    let chunkBody := (bs.extract (pos + 4) (pos + 8 + len)).data
    let crcStored := readBE bs (pos + 8 + len) 4
    if (crc32 chunkBody).toNat != crcStored then throw s!"CRC 校验失败: {ty}"
    if ty == "IHDR" then
      w := readBE bs (pos + 8) 4
      h := readBE bs (pos + 12) 4
      depth := (bs.get! (pos + 16)).toNat
      ct := (bs.get! (pos + 17)).toNat
      interlace := (bs.get! (pos + 20)).toNat
    else if ty == "PLTE" then
      palette := (bs.extract (pos + 8) (pos + 8 + len)).data
    else if ty == "IDAT" then
      idat := idat ++ (bs.extract (pos + 8) (pos + 8 + len)).data
    else if ty == "IEND" then
      done := true
    pos := pos + 12 + len
  if !done then throw "PNG 缺少 IEND 块"
  if depth != 8 then throw s!"仅支持 8 位深度（此文件为 {depth}）"
  if interlace != 0 then throw "不支持交错 (Adam7) PNG"
  let bpp ← match ct with
    | 0 => pure 1
    | 2 => pure 3
    | 3 => pure 1
    | 4 => pure 2
    | 6 => pure 4
    | _ => throw s!"不支持的颜色类型 {ct}"
  if ct == 3 && palette.size == 0 then throw "调色盘 PNG 缺少 PLTE 块"
  let raw ← Inflate.zlibDecompress (ByteArray.mk idat)
  let stride := w * bpp
  if raw.size < h * (stride + 1) then throw "PNG 像素数据不完整"
  let mut out : Array UInt8 := Array.replicate (h * stride) 0
  for y in [0:h] do
    let ft := (raw.get! (y * (stride + 1))).toNat
    if ft > 4 then throw s!"无效的滤波类型 {ft}"
    for x in [0:stride] do
      let cur := raw.get! (y * (stride + 1) + 1 + x)
      let a : Nat := if x >= bpp then (out[y * stride + x - bpp]!).toNat else 0
      let b : Nat := if y > 0 then (out[(y - 1) * stride + x]!).toNat else 0
      let c : Nat := if x >= bpp && y > 0 then (out[(y - 1) * stride + x - bpp]!).toNat else 0
      let pred : Nat :=
        match ft with
        | 0 => 0
        | 1 => a
        | 2 => b
        | 3 => (a + b) / 2
        | _ => paeth a b c
      out := out.setIfInBounds (y * stride + x) (cur + UInt8.ofNat pred)
  let outCh := if ct == 0 || ct == 4 then 1 else 3
  return Image.generate w h outCh fun x y c =>
    let base := (y * w + x) * bpp
    if ct == 3 then
      let idx := (out[base]!).toNat
      if idx * 3 + c < palette.size then palette[idx * 3 + c]! else 0
    else out[base + c]!

end ImgLib
