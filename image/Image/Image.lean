namespace ImgLib

/-- 8 位影像。像素按列优先（row-major）排列，每个像素占 `channels` 个字节。 -/
structure Image where
  width    : Nat
  height   : Nat
  channels : Nat          -- 1 = 灰阶, 3 = RGB
  data     : ByteArray
deriving Inhabited

namespace Image

def size (img : Image) : Nat := img.width * img.height * img.channels

@[inline] def index (img : Image) (x y c : Nat) : Nat :=
  (y * img.width + x) * img.channels + c

@[inline] def get (img : Image) (x y c : Nat) : UInt8 :=
  img.data.get! (img.index x y c)

/-- 由函数 `f x y c` 生成新影像。 -/
def generate (w h ch : Nat) (f : Nat → Nat → Nat → UInt8) : Image := Id.run do
  let mut arr : Array UInt8 := Array.mkEmpty (w * h * ch)
  for y in [0:h] do
    for x in [0:w] do
      for c in [0:ch] do
        arr := arr.push (f x y c)
  return { width := w, height := h, channels := ch, data := ByteArray.mk arr }

/-- 对每个字节逐一应用映射。 -/
def mapBytes (img : Image) (f : UInt8 → UInt8) : Image :=
  { img with data := ByteArray.mk (img.data.data.map f) }

/-- 转为灰阶（ITU-R BT.601 亮度公式）。 -/
def toGray (img : Image) : Image :=
  if img.channels == 1 then img
  else generate img.width img.height 1 fun x y _ =>
    let r := (img.get x y 0).toNat
    let g := (img.get x y 1).toNat
    let b := (img.get x y 2).toNat
    UInt8.ofNat ((299 * r + 587 * g + 114 * b) / 1000)

/-- 转为 RGB（灰阶会复制到三个通道）。 -/
def toRGB (img : Image) : Image :=
  if img.channels == 3 then img
  else generate img.width img.height 3 fun x y _ => img.get x y 0

end Image

/-- 将整数钳制到 [0, 255]。 -/
def clamp255 (v : Int) : UInt8 :=
  if v < 0 then 0 else if v > 255 then 255 else UInt8.ofNat v.toNat

end ImgLib
