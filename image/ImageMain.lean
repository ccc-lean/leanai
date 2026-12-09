import Image

open ImgLib

def usage : String := String.intercalate "\n" [
  "用法: imgtool <指令> <输入文件> <输出文件> [参数...]",
  "       imgtool info <输入文件>",
  "       imgtool hist <输入文件>",
  "",
  "支持格式: .bmp (24位未压缩), .ppm/.pgm/.pnm (P5/P6, maxval 255), .png (8位, 非交错)",
  "",
  "指令:",
  "  convert              格式转换 (输出为 .jpg 时可加质量 1..100 与选项 444/prog/12bit/cmyk/arith)",
  "  gray                 转灰阶",
  "  invert               反相",
  "  threshold <0-255>    固定阈值二值化",
  "  otsu                 Otsu 自动阈值二值化",
  "  bright <int>         亮度增减 (-255..255)",
  "  contrast <percent>   对比度 (100 = 不变)",
  "  blur                 高斯模糊 (3x3)",
  "  boxblur <r>          均值模糊, 半径 r",
  "  sharpen              锐化",
  "  sobel                Sobel 边缘",
  "  laplacian            Laplacian 边缘",
  "  fliph / flipv        水平 / 垂直翻转",
  "  rot90                顺时针旋转 90 度",
  "  crop <x> <y> <w> <h> 裁剪",
  "  resize <w> <h>       最近邻缩放",
  "  median <r>           中值滤波, 半径 r (去椒盐噪声)",
  "  bilateral <r> <sS> <sR>  双边滤波 (保边平滑), sigma 均需 > 0",
  "  canny <低> <高>      Canny 边缘检测 (阈值 0..255)",
  "  hue <deg>            色调旋转 (HSV, 度数可为负)",
  "  saturate <pct>       饱和度缩放 (HSV, 100 = 不变)",
  "  labl                 取 Lab 的 L 通道 (感知亮度)",
  "  pipe <步骤...>       管线: 依序执行多个步骤, 例如",
  "                       imgtool pipe in.bmp out.bmp \"gray\" \"blur\" \"canny 30 80\"",
  "",
  "注意: 单通道影像输出为 8 位灰阶 BMP; 多通道输出为 24 位 BMP"
]

def parseIntArg (s : String) : Except String Int :=
  match s.toInt? with
  | some v => .ok v
  | none => .error s!"无效的整数参数: {s}"

def parseNatArg (s : String) : Except String Nat :=
  match s.toNat? with
  | some v => .ok v
  | none => .error s!"无效的非负整数参数: {s}"

def applyOp1 (cmd : String) (img : Image) (ps : List String) : Except String Image :=
  match cmd, ps with
  | "convert", [] => pure img
  | "gray", [] => pure img.toGray
  | "invert", [] => pure img.invert
  | "threshold", [t] => do return img.threshold (← parseNatArg t)
  | "otsu", [] => pure img.autoThreshold
  | "bright", [d] => do return img.brightness (← parseIntArg d)
  | "contrast", [p] => do return img.contrast (← parseIntArg p)
  | "blur", [] => pure img.gaussianBlur
  | "boxblur", [r] => do return img.boxBlur (← parseNatArg r)
  | "sharpen", [] => pure img.sharpen
  | "sobel", [] => pure img.sobel
  | "laplacian", [] => pure img.laplacian
  | "fliph", [] => pure img.flipH
  | "flipv", [] => pure img.flipV
  | "rot90", [] => pure img.rotateCW
  | "crop", [x, y, w, h] => do
      return img.crop (← parseNatArg x) (← parseNatArg y) (← parseNatArg w) (← parseNatArg h)
  | "resize", [w, h] => do return img.resize (← parseNatArg w) (← parseNatArg h)
  | "median", [r] => do return img.median (← parseNatArg r)
  | "bilateral", [r, ss, sr] => do
      let s1 ← parseNatArg ss
      let s2 ← parseNatArg sr
      if s1 == 0 || s2 == 0 then throw "sigma 必须大于 0"
      return img.bilateral (← parseNatArg r) s1.toFloat s2.toFloat
  | "canny", [lo, hi] => do
      let l ← parseNatArg lo
      let u ← parseNatArg hi
      if l > u then throw "低阈值不可大于高阈值"
      return img.canny l u
  | "hue", [d] => do return img.hueShift (← parseIntArg d)
  | "saturate", [p] => do return img.saturate (← parseNatArg p)
  | "labl", [] => pure img.labLightness
  | _, _ => throw s!"未知指令或参数错误: {cmd} {ps}"

/-- 管线：`pipe` 之后的每个参数是一个步骤，例如 "gray" "blur" "canny 30 80"。 -/
def applyOp (cmd : String) (img : Image) (ps : List String) : Except String Image :=
  if cmd == "pipe" then
    ps.foldlM (fun acc step =>
      match (step.splitOn " ").filter (fun t => t != "") with
      | [] => throw "管线步骤不可为空"
      | c :: rest => applyOp1 c acc rest) img
  else applyOp1 cmd img ps

def printHist (img : Image) : IO Unit := do
  let hs := img.histogram
  let total := img.width * img.height
  for c in [0:hs.size] do
    let h := hs[c]!
    let sum := (List.range 256).foldl (fun acc i => acc + i * h[i]!) 0
    let mean := if total == 0 then 0.0 else sum.toFloat / total.toFloat
    IO.println s!"通道 {c}: 平均亮度 {mean}"
  IO.println s!"Otsu 自动阈值: {img.otsuThreshold}"

def infoCmd (inp : String) : IO UInt32 := do
  try
    let img ← loadImage inp
    IO.println s!"宽 {img.width}  高 {img.height}  通道 {img.channels}"
    pure (0 : UInt32)
  catch e =>
    IO.eprintln s!"错误: {e}"
    pure (1 : UInt32)

def histCmd (inp : String) : IO UInt32 := do
  try
    let img ← loadImage inp
    printHist img
    pure (0 : UInt32)
  catch e =>
    IO.eprintln s!"错误: {e}"
    pure (1 : UInt32)

def transformCmd (cmd inp out : String) (ps : List String) : IO UInt32 := do
  try
    let img ← loadImage inp
    match applyOp cmd img ps with
    | .ok res =>
      saveImage out res
      IO.println s!"已输出: {out}"
      pure (0 : UInt32)
    | .error e =>
      IO.eprintln s!"错误: {e}"
      pure (1 : UInt32)
  catch e =>
    IO.eprintln s!"错误: {e}"
    pure (1 : UInt32)

def jpegFlag (opts : JpegEnc.Opts) (f : String) : Except String JpegEnc.Opts :=
  match f with
  | "444" => .ok { opts with sub444 := true }
  | "prog" => .ok { opts with prog := true }
  | "12bit" => .ok { opts with prec12 := true }
  | "cmyk" => .ok { opts with cmyk := true }
  | "arith" => .ok { opts with arith := true }
  | _ => .error s!"未知的 JPEG 选项: {f}（可用: 444, prog, 12bit, cmyk, arith）"

def jpegCmd (inp out : String) (qs : List String) : IO UInt32 := do
  try
    let img ← loadImage inp
    let parsed : Except String JpegEnc.Opts :=
      match qs with
      | q :: flags => do
        let qv ← parseNatArg q
        if qv < 1 || qv > 100 then throw "JPEG 质量须介于 1 与 100 之间"
        let base : JpegEnc.Opts := { quality := qv }
        let o ← flags.foldlM jpegFlag base
        if o.arith && o.prog then throw "算术编码目前仅支持序列式（不可与 prog 同用）"
        pure o
      | _ => .error "JPEG 参数格式: convert 输入 输出.jpg 质量 [444] [prog] [12bit] [cmyk]"
    match parsed with
    | .ok opts =>
      saveJpegOpts out img opts
      IO.println s!"已输出: {out} (质量 {opts.quality}, 选项 {qs.drop 1})"
      pure (0 : UInt32)
    | .error e =>
      IO.eprintln s!"错误: {e}"
      pure (1 : UInt32)
  catch e =>
    IO.eprintln s!"错误: {e}"
    pure (1 : UInt32)

def main (args : List String) : IO UInt32 := do
  match args with
  | ["info", inp] => infoCmd inp
  | ["hist", inp] => histCmd inp
  | "convert" :: inp :: out :: qs =>
    if isJpegPath out then jpegCmd inp out qs
    else transformCmd "convert" inp out qs
  | cmd :: inp :: out :: ps => transformCmd cmd inp out ps
  | _ => do
    IO.println usage
    pure (1 : UInt32)
