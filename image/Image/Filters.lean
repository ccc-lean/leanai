import Image.Ops
import Image.Color

namespace ImgLib
namespace Image

/-- 中值滤波（方形窗口，半径 r）。 -/
def median (img : Image) (r : Nat) : Image := Id.run do
  let ri : Int := Int.ofNat r
  let k := 2 * r + 1
  let mut arr : Array UInt8 := Array.mkEmpty img.size
  for y in [0:img.height] do
    for x in [0:img.width] do
      for c in [0:img.channels] do
        let mut win : Array Nat := Array.mkEmpty (k * k)
        for dy in [0:k] do
          for dx in [0:k] do
            let v := sampleClamped img (Int.ofNat x + Int.ofNat dx - ri) (Int.ofNat y + Int.ofNat dy - ri) c
            win := win.push v.toNat
        let s := win.qsort (fun a b => decide (a < b))
        arr := arr.push (UInt8.ofNat s[s.size / 2]!)
  return { img with data := ByteArray.mk arr }

/-- 双边滤波：空间权重（sigmaS）与灰度相似度权重（sigmaR）共同决定平滑程度，保留边缘。 -/
def bilateral (img : Image) (r : Nat) (sigmaS sigmaR : Float) : Image := Id.run do
  let ri : Int := Int.ofNat r
  let k := 2 * r + 1
  let mut arr : Array UInt8 := Array.mkEmpty img.size
  for y in [0:img.height] do
    for x in [0:img.width] do
      for c in [0:img.channels] do
        let center := (img.get x y c).toNat.toFloat
        let mut num : Float := 0.0
        let mut den : Float := 0.0
        for dy in [0:k] do
          for dx in [0:k] do
            let ox := Int.ofNat dx - ri
            let oy := Int.ofNat dy - ri
            let v := (sampleClamped img (Int.ofNat x + ox) (Int.ofNat y + oy) c).toNat.toFloat
            let fx := intToFloat ox
            let fy := intToFloat oy
            let ws := Float.exp (0.0 - (fx * fx + fy * fy) / (2.0 * sigmaS * sigmaS))
            let dv := v - center
            let wr := Float.exp (0.0 - (dv * dv) / (2.0 * sigmaR * sigmaR))
            num := num + ws * wr * v
            den := den + ws * wr
        arr := arr.push (floatToU8 (num / den))
  return { img with data := ByteArray.mk arr }

/-- 读取梯度幅值，越界视为 0。 -/
def magAt (mag : Array Float) (w h : Nat) (x y : Int) : Float :=
  if x < 0 || y < 0 || x >= Int.ofNat w || y >= Int.ofNat h then 0.0
  else mag[y.toNat * w + x.toNat]!

/-- Canny 边缘检测：高斯平滑 → Sobel 梯度 → 非极大值抑制 → 双阈值与滞后连接。 -/
def canny (img : Image) (lo hi : Nat) : Image := Id.run do
  let g := img.toGray.gaussianBlur
  let w := g.width
  let h := g.height
  let n := w * h
  let gx := convolveRaw g #[-1, 0, 1, -2, 0, 2, -1, 0, 1] 3
  let gy := convolveRaw g #[-1, -2, -1, 0, 0, 0, 1, 2, 1] 3
  let mut mag : Array Float := Array.mkEmpty n
  let mut dir : Array Nat := Array.mkEmpty n
  for i in [0:n] do
    let a := intToFloat gx[i]!
    let b := intToFloat gy[i]!
    mag := mag.push (Float.sqrt (a * a + b * b))
    let ang := Float.atan2 b a * 180.0 / 3.14159265358979
    let angN := if ang < 0.0 then ang + 180.0 else ang
    let q : Nat :=
      if angN < 22.5 || angN >= 157.5 then 0
      else if angN < 67.5 then 1
      else if angN < 112.5 then 2
      else 3
    dir := dir.push q
  -- 非极大值抑制
  let mut nms : Array Float := Array.replicate n 0.0
  for y in [0:h] do
    for x in [0:w] do
      let i := y * w + x
      let (dx, dy) : Int × Int :=
        match dir[i]! with
        | 0 => (1, 0)
        | 1 => (1, 1)
        | 2 => (0, 1)
        | _ => (1, -1)
      let xi := Int.ofNat x
      let yi := Int.ofNat y
      let p1 := magAt mag w h (xi + dx) (yi + dy)
      let p2 := magAt mag w h (xi - dx) (yi - dy)
      let m := mag[i]!
      if m >= p1 && m >= p2 then nms := nms.setIfInBounds i m
  -- 双阈值
  let loF := intToFloat (Int.ofNat lo)
  let hiF := intToFloat (Int.ofNat hi)
  let mut state : Array Nat := Array.replicate n 0
  for i in [0:n] do
    if nms[i]! >= hiF then state := state.setIfInBounds i 2
    else if nms[i]! >= loF then state := state.setIfInBounds i 1
  -- 滞后连接：弱边缘若与强边缘 8 邻接则保留
  for _ in [0:n] do
    let mut changed := false
    for y in [0:h] do
      for x in [0:w] do
        let i := y * w + x
        if state[i]! == 1 then
          let mut strong := false
          for dy in [0:3] do
            for dx in [0:3] do
              let nx : Int := Int.ofNat x + Int.ofNat dx - 1
              let ny : Int := Int.ofNat y + Int.ofNat dy - 1
              if nx >= 0 && ny >= 0 && nx < Int.ofNat w && ny < Int.ofNat h then
                if state[ny.toNat * w + nx.toNat]! == 2 then strong := true
          if strong then
            state := state.setIfInBounds i 2
            changed := true
    if !changed then break
  let out := state.map fun s => if s == 2 then (255 : UInt8) else 0
  return { width := w, height := h, channels := 1, data := ByteArray.mk out }

end Image
end ImgLib
