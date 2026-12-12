import Image.Image

namespace ImgLib

def intToFloat (i : Int) : Float :=
  if i < 0 then 0.0 - Float.ofNat i.natAbs else Float.ofNat i.natAbs

/-- 四舍五入并钳制到 [0, 255]。 -/
def floatToU8 (f : Float) : UInt8 :=
  let v := f.round
  if v < 0.0 then 0 else if v > 255.0 then 255 else (v.toUInt64.toNat).toUInt8

def fmax (a b : Float) : Float := if a > b then a else b
def fmin (a b : Float) : Float := if a < b then a else b
def fabs (a : Float) : Float := if a < 0.0 then 0.0 - a else a
def clamp01 (v : Float) : Float := fmax 0.0 (fmin 1.0 v)

/-- sRGB（0..1）→ 线性 RGB。 -/
def srgbToLinear (v : Float) : Float :=
  if v <= 0.04045 then v / 12.92 else Float.pow ((v + 0.055) / 1.055) 2.4

/-- 线性 RGB → sRGB（0..1）。 -/
def linearToSrgb (v : Float) : Float :=
  if v <= 0.0031308 then 12.92 * v else 1.055 * Float.pow v (1.0 / 2.4) - 0.055

/-- RGB（0..1）→ HSV，返回 (h 度 [0,360), s, v)。 -/
def rgbToHsv (r g b : Float) : Float × Float × Float :=
  let mx := fmax r (fmax g b)
  let mn := fmin r (fmin g b)
  let d := mx - mn
  let h :=
    if d == 0.0 then 0.0
    else if mx == r then 60.0 * (if (g - b) / d < 0.0 then (g - b) / d + 6.0 else (g - b) / d)
    else if mx == g then 60.0 * ((b - r) / d + 2.0)
    else 60.0 * ((r - g) / d + 4.0)
  let s := if mx == 0.0 then 0.0 else d / mx
  (h, s, mx)

/-- HSV → RGB（0..1）。 -/
def hsvToRgb (h s v : Float) : Float × Float × Float :=
  let hn := h - 360.0 * Float.floor (h / 360.0)
  let c := v * s
  let hh := hn / 60.0
  let hm := hh - 2.0 * Float.floor (hh / 2.0)
  let x := c * (1.0 - fabs (hm - 1.0))
  let m := v - c
  let k := (Float.floor hh).toUInt64.toNat % 6
  let (r1, g1, b1) : Float × Float × Float :=
    match k with
    | 0 => (c, x, 0.0)
    | 1 => (x, c, 0.0)
    | 2 => (0.0, c, x)
    | 3 => (0.0, x, c)
    | 4 => (x, 0.0, c)
    | _ => (c, 0.0, x)
  (r1 + m, g1 + m, b1 + m)

def labF (t : Float) : Float :=
  if t > 0.008856 then Float.pow t (1.0 / 3.0) else 7.787 * t + 16.0 / 116.0

def labFInv (t : Float) : Float :=
  if t * t * t > 0.008856 then t * t * t else (t - 16.0 / 116.0) / 7.787

/-- sRGB（0..1）→ CIE Lab（D65）。 -/
def rgbToLab (r g b : Float) : Float × Float × Float :=
  let lr := srgbToLinear r
  let lg := srgbToLinear g
  let lb := srgbToLinear b
  let x := (0.4124564 * lr + 0.3575761 * lg + 0.1804375 * lb) / 0.95047
  let y := 0.2126729 * lr + 0.7151522 * lg + 0.0721750 * lb
  let z := (0.0193339 * lr + 0.1191920 * lg + 0.9503041 * lb) / 1.08883
  let fx := labF x
  let fy := labF y
  let fz := labF z
  (116.0 * fy - 16.0, 500.0 * (fx - fy), 200.0 * (fy - fz))

/-- CIE Lab（D65）→ sRGB（0..1，已钳制）。 -/
def labToRgb (l a bb : Float) : Float × Float × Float :=
  let fy := (l + 16.0) / 116.0
  let fx := fy + a / 500.0
  let fz := fy - bb / 200.0
  let x := 0.95047 * labFInv fx
  let y := labFInv fy
  let z := 1.08883 * labFInv fz
  let lr := 3.2404542 * x - 1.5371385 * y - 0.4985314 * z
  let lg := (0.0 - 0.9692660) * x + 1.8760108 * y + 0.0415560 * z
  let lb := 0.0556434 * x - 0.2040259 * y + 1.0572252 * z
  (clamp01 (linearToSrgb lr), clamp01 (linearToSrgb lg), clamp01 (linearToSrgb lb))

namespace Image

/-- 对每个像素（RGB 0..1）应用 `f`，结果为 RGB 影像；灰阶会先转为 RGB。 -/
def mapRGB (img : Image) (f : Float → Float → Float → Float × Float × Float) : Image := Id.run do
  let src := img.toRGB
  let mut arr : Array UInt8 := Array.mkEmpty src.size
  for y in [0:src.height] do
    for x in [0:src.width] do
      let r := (src.get x y 0).toNat.toFloat / 255.0
      let g := (src.get x y 1).toNat.toFloat / 255.0
      let b := (src.get x y 2).toNat.toFloat / 255.0
      let (r', g', b') := f r g b
      arr := arr.push (floatToU8 (r' * 255.0))
      arr := arr.push (floatToU8 (g' * 255.0))
      arr := arr.push (floatToU8 (b' * 255.0))
  return { src with data := ByteArray.mk arr }

/-- 色调旋转（度数，可为负）。 -/
def hueShift (img : Image) (deg : Int) : Image :=
  img.mapRGB fun r g b =>
    let (h, s, v) := rgbToHsv r g b
    hsvToRgb (h + intToFloat deg) s v

/-- 饱和度缩放，`pct` 为百分比，100 表示不变。 -/
def saturate (img : Image) (pct : Nat) : Image :=
  let p := pct.toFloat / 100.0
  img.mapRGB fun r g b =>
    let (h, s, v) := rgbToHsv r g b
    hsvToRgb h (fmin 1.0 (s * p)) v

/-- 取 Lab 的 L 通道（感知亮度）作为灰阶影像。 -/
def labLightness (img : Image) : Image :=
  let src := img.toRGB
  generate src.width src.height 1 fun x y _ =>
    let r := (src.get x y 0).toNat.toFloat / 255.0
    let g := (src.get x y 1).toNat.toFloat / 255.0
    let b := (src.get x y 2).toNat.toFloat / 255.0
    let (l, _, _) := rgbToLab r g b
    floatToU8 (l / 100.0 * 255.0)

end Image
end ImgLib
