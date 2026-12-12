import Image.Image

namespace ImgLib

/-! ## BMP 编解码
- 读取：未压缩的 8 位（调色盘）与 24 位 BMP；8 位若调色盘为灰阶则保留单通道，否则转为 RGB。
- 写入：单通道影像写成真正的 8 位灰阶 BMP（调色盘为线性灰阶）；
  多通道影像写成 24 位 BMP。 -/

/-- 读取小端序无符号整数。 -/
def readLE (bs : ByteArray) (off n : Nat) : Nat := Id.run do
  let mut v := 0
  for k in [0:n] do
    v := v + (bs.get! (off + k)).toNat * 2 ^ (8 * k)
  return v

/-- 生成小端序字节列表。 -/
def leBytes (v : Nat) (n : Nat) : List UInt8 :=
  (List.range n).map fun k => UInt8.ofNat ((v / 2 ^ (8 * k)) % 256)

def decodeBMP (bs : ByteArray) : Except String Image := do
  if bs.size < 54 then throw "BMP 文件太小"
  unless bs.get! 0 == 66 && bs.get! 1 == 77 do
    throw "不是 BMP 文件（缺少 BM 标记）"
  let off := readLE bs 10 4
  let w := readLE bs 18 4
  let hRaw := readLE bs 22 4
  let bpp := readLE bs 28 2
  let comp := readLE bs 30 4
  let topDown := hRaw >= 2 ^ 31
  let h := if topDown then 2 ^ 32 - hRaw else hRaw
  if comp != 0 then throw "仅支持未压缩的 BMP"
  if bpp == 24 then
    let rowSize := ((w * 3 + 3) / 4) * 4
    if off + rowSize * h > bs.size then throw "BMP 数据不完整"
    return Image.generate w h 3 fun x y c =>
      let row := if topDown then y else h - 1 - y
      bs.get! (off + row * rowSize + x * 3 + (2 - c))   -- 文件内为 BGR
  else if bpp == 8 then
    let rowSize := ((w + 3) / 4) * 4
    if 54 + 256 * 4 > bs.size then throw "BMP 调色盘不完整"
    if off + rowSize * h > bs.size then throw "BMP 数据不完整"
    -- 调色盘每项都是 R=G=B 时，保留单通道（灰阶）
    let isGray := Id.run do
      let mut ok := true
      for i in [0:256] do
        let b := bs.get! (54 + i * 4)
        let g := bs.get! (54 + i * 4 + 1)
        let r := bs.get! (54 + i * 4 + 2)
        if !(b == g && g == r) then ok := false
      return ok
    if isGray then
      return Image.generate w h 1 fun x y _ =>
        let row := if topDown then y else h - 1 - y
        let idx := (bs.get! (off + row * rowSize + x)).toNat
        bs.get! (54 + idx * 4 + 2)
    return Image.generate w h 3 fun x y c =>
      let row := if topDown then y else h - 1 - y
      let idx := (bs.get! (off + row * rowSize + x)).toNat
      bs.get! (54 + idx * 4 + (2 - c))                    -- 调色盘项为 BGRA
  else throw s!"仅支持 8 或 24 位 BMP（此文件为 {bpp} bpp）"

/-- 24 位 BMP 写入（多通道）。 -/
def encodeBMP24 (img0 : Image) : ByteArray := Id.run do
  let img := img0.toRGB
  let w := img.width
  let h := img.height
  let rowSize := ((w * 3 + 3) / 4) * 4
  let pixSize := rowSize * h
  let fileSize := 54 + pixSize
  let hdr : List UInt8 :=
    [66, 77] ++ leBytes fileSize 4 ++ leBytes 0 4 ++ leBytes 54 4 ++
    leBytes 40 4 ++ leBytes w 4 ++ leBytes h 4 ++ leBytes 1 2 ++ leBytes 24 2 ++
    leBytes 0 4 ++ leBytes pixSize 4 ++ leBytes 2835 4 ++ leBytes 2835 4 ++
    leBytes 0 4 ++ leBytes 0 4
  let mut arr : Array UInt8 := hdr.toArray
  for r in [0:h] do
    let y := h - 1 - r                       -- BMP 默认自下而上
    for x in [0:w] do
      arr := arr.push (img.get x y 2)
      arr := arr.push (img.get x y 1)
      arr := arr.push (img.get x y 0)
    for _ in [0:rowSize - w * 3] do
      arr := arr.push 0
  return ByteArray.mk arr

/-- 8 位灰阶 BMP 写入（单通道，调色盘为线性灰阶 0..255）。 -/
def encodeBMP8 (img : Image) : ByteArray := Id.run do
  let w := img.width
  let h := img.height
  let rowSize := ((w + 3) / 4) * 4
  let pixSize := rowSize * h
  let off := 14 + 40 + 256 * 4
  let fileSize := off + pixSize
  let hdr : List UInt8 :=
    [66, 77] ++ leBytes fileSize 4 ++ leBytes 0 4 ++ leBytes off 4 ++
    leBytes 40 4 ++ leBytes w 4 ++ leBytes h 4 ++ leBytes 1 2 ++ leBytes 8 2 ++
    leBytes 0 4 ++ leBytes pixSize 4 ++ leBytes 2835 4 ++ leBytes 2835 4 ++
    leBytes 256 4 ++ leBytes 256 4
  let mut arr : Array UInt8 := hdr.toArray
  for i in [0:256] do
    let v := i.toUInt8
    arr := arr.push v
    arr := arr.push v
    arr := arr.push v
    arr := arr.push 0
  for r in [0:h] do
    let y := h - 1 - r
    for x in [0:w] do
      arr := arr.push (img.get x y 0)
    for _ in [0:rowSize - w] do
      arr := arr.push 0
  return ByteArray.mk arr

def encodeBMP (img : Image) : ByteArray :=
  if img.channels == 1 then encodeBMP8 img else encodeBMP24 img

end ImgLib
