import Image.Image

namespace ImgLib
namespace Image

/-! ## 逐像素操作 -/

def invert (img : Image) : Image := img.mapBytes fun v => 255 - v

def threshold (img : Image) (t : Nat) : Image :=
  img.mapBytes fun v => if v.toNat >= t then 255 else 0

def brightness (img : Image) (d : Int) : Image :=
  img.mapBytes fun v => clamp255 (Int.ofNat v.toNat + d)

/-- 对比度调整，`pct` 为百分比，100 表示不变。 -/
def contrast (img : Image) (pct : Int) : Image :=
  img.mapBytes fun v => clamp255 ((Int.ofNat v.toNat - 128) * pct / 100 + 128)

/-! ## 几何变换 -/

def crop (img : Image) (x0 y0 w h : Nat) : Image :=
  generate w h img.channels fun x y c =>
    let sx := x0 + x
    let sy := y0 + y
    if sx < img.width && sy < img.height then img.get sx sy c else 0

def flipH (img : Image) : Image :=
  generate img.width img.height img.channels fun x y c =>
    img.get (img.width - 1 - x) y c

def flipV (img : Image) : Image :=
  generate img.width img.height img.channels fun x y c =>
    img.get x (img.height - 1 - y) c

/-- 顺时针旋转 90 度。 -/
def rotateCW (img : Image) : Image :=
  generate img.height img.width img.channels fun x y c =>
    img.get y (img.height - 1 - x) c

/-- 最近邻缩放。 -/
def resize (img : Image) (nw nh : Nat) : Image :=
  generate nw nh img.channels fun x y c =>
    let sx := x * img.width / nw
    let sy := y * img.height / nh
    img.get sx sy c

/-! ## 卷积与滤波（边界采用复制填充） -/

def sampleClamped (img : Image) (x y : Int) (c : Nat) : Int :=
  let cx := (max 0 (min x ((Int.ofNat img.width) - 1))).toNat
  let cy := (max 0 (min y ((Int.ofNat img.height) - 1))).toNat
  Int.ofNat (img.get cx cy c).toNat

/-- 返回未截断的卷积结果，顺序与像素一致。 -/
def convolveRaw (img : Image) (kernel : Array Int) (ks : Nat) : Array Int := Id.run do
  let r : Int := Int.ofNat (ks / 2)
  let mut out : Array Int := Array.mkEmpty img.size
  for y in [0:img.height] do
    for x in [0:img.width] do
      for c in [0:img.channels] do
        let mut acc : Int := 0
        for ky in [0:ks] do
          for kx in [0:ks] do
            let wgt := kernel.getD (ky * ks + kx) 0
            if wgt != 0 then
              acc := acc + wgt * sampleClamped img
                (Int.ofNat x + Int.ofNat kx - r) (Int.ofNat y + Int.ofNat ky - r) c
        out := out.push acc
  return out

/-- 方形卷积核（边长 `ks`，奇数），结果除以 `div` 后截断到 0..255。 -/
def convolve (img : Image) (kernel : Array Int) (ks : Nat) (div : Int) : Image :=
  let d := if div == 0 then 1 else div
  let raw := convolveRaw img kernel ks
  { img with data := ByteArray.mk (raw.map fun v => clamp255 (v / d)) }

def boxBlur (img : Image) (r : Nat) : Image :=
  let ks := 2 * r + 1
  convolve img (Array.replicate (ks * ks) 1) ks (Int.ofNat (ks * ks))

def gaussianBlur (img : Image) : Image :=
  convolve img #[1, 2, 1, 2, 4, 2, 1, 2, 1] 3 16

def sharpen (img : Image) : Image :=
  convolve img #[0, -1, 0, -1, 5, -1, 0, -1, 0] 3 1

def laplacian (img : Image) : Image :=
  let g := img.toGray
  convolve g #[0, 1, 0, 1, -4, 1, 0, 1, 0] 3 1

/-- Sobel 边缘强度（灰阶输出）。 -/
def sobel (img : Image) : Image :=
  let g := img.toGray
  let gx := convolveRaw g #[-1, 0, 1, -2, 0, 2, -1, 0, 1] 3
  let gy := convolveRaw g #[-1, -2, -1, 0, 0, 0, 1, 2, 1] 3
  let mag := (gx.zip gy).map fun p => clamp255 (Int.ofNat (p.1.natAbs + p.2.natAbs))
  { g with data := ByteArray.mk mag }

/-! ## 统计 -/

/-- 每个通道的 256 级直方图。 -/
def histogram (img : Image) : Array (Array Nat) := Id.run do
  let mut hs : Array (Array Nat) := Array.replicate img.channels (Array.replicate 256 0)
  for y in [0:img.height] do
    for x in [0:img.width] do
      for c in [0:img.channels] do
        let v := (img.get x y c).toNat
        hs := hs.modify c (fun h => h.modify v (· + 1))
  return hs

/-- Otsu 大津法自动阈值（基于灰阶）。 -/
def otsuThreshold (img : Image) : Nat := Id.run do
  let g := img.toGray
  let hist := (histogram g)[0]!
  let total := g.width * g.height
  let sumAll := (List.range 256).foldl (fun acc i => acc + i * hist.getD i 0) 0
  let mut sumB := 0
  let mut wB := 0
  let mut best := 0
  let mut bestVar : Float := -1.0
  for t in [0:256] do
    wB := wB + hist.getD t 0
    if wB == 0 then continue
    let wF := total - wB
    if wF == 0 then break
    sumB := sumB + t * hist.getD t 0
    let mB := sumB.toFloat / wB.toFloat
    let mF := (sumAll - sumB).toFloat / wF.toFloat
    let between := wB.toFloat * wF.toFloat * (mB - mF) * (mB - mF)
    if between > bestVar then
      bestVar := between
      best := t
  return best

def autoThreshold (img : Image) : Image :=
  img.threshold (img.otsuThreshold)

end Image
end ImgLib
