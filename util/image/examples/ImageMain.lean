import Image
import Cli

open ImgLib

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
  let mut rows : List (List String) := []
  for c in [0:hs.size] do
    let h := hs[c]!
    let sum := (List.range 256).foldl (fun acc i => acc + i * h[i]!) 0
    let mean := if total == 0 then 0.0 else sum.toFloat / total.toFloat
    rows := rows ++ [[toString c, toString mean]]
  Cli.Rich.Table.print
    { headers := ["通道", "平均亮度"], rows := rows,
      aligns := [.right, .right] }
  IO.println s!"Otsu 自动阈值: {img.otsuThreshold}"

def infoCmd (inp : String) : IO UInt32 := do
  try
    let img ← loadImage inp
    Cli.Rich.Table.print
      { headers := ["宽", "高", "通道"],
        rows := [[toString img.width, toString img.height, toString img.channels]],
        aligns := [.right, .right, .right] }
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

/-- 依序收集已給定的參數位置參數（供 applyOp 使用，順序與舊版一致）。 -/
def paramsOf (p : Cli.Parsed) : List String :=
  ["value", "x", "y", "w", "h", "width", "height", "r", "sigma-s", "sigma-r",
   "low", "high", "deg", "pct"].filterMap p.getPositional?

def spec : Cli.Command where
  name := "imgtool"
  help := "影像處理工具。支持格式: .bmp (24位未压缩), .ppm/.pgm/.pnm (P5/P6, maxval 255), .png (8位, 非交错)。单通道影像输出为 8 位灰阶 BMP; 多通道输出为 24 位 BMP"
  version := some "1.9.0"
  subcommands := [
    { name := "info", help := "显示宽/高/通道",
      positionals := [{ name := "input", help := "输入文件" }] },
    { name := "hist", help := "各通道平均亮度 + Otsu 阈值",
      positionals := [{ name := "input", help := "输入文件" }] },
    { name := "convert", help := "格式转换（输出 .jpg 时可加质量与 JPEG 选项）",
      positionals := [{ name := "input", help := "输入文件" }, { name := "output", help := "输出文件" }, { name := "quality", required := false, help := "JPEG 质量 1..100（输出 .jpg 时必填）" }, { name := "flag1", required := false, help := "JPEG 选项 444/prog/12bit/cmyk/arith" }, { name := "flag2", required := false, help := "JPEG 选项 444/prog/12bit/cmyk/arith" }, { name := "flag3", required := false, help := "JPEG 选项 444/prog/12bit/cmyk/arith" }, { name := "flag4", required := false, help := "JPEG 选项 444/prog/12bit/cmyk/arith" }, { name := "flag5", required := false, help := "JPEG 选项 444/prog/12bit/cmyk/arith" }] },
    { name := "gray", help := "转灰阶",
      positionals := [{ name := "input", help := "输入文件" }, { name := "output", help := "输出文件" }] },
    { name := "invert", help := "反相",
      positionals := [{ name := "input", help := "输入文件" }, { name := "output", help := "输出文件" }] },
    { name := "otsu", help := "Otsu 自动阈值二值化",
      positionals := [{ name := "input", help := "输入文件" }, { name := "output", help := "输出文件" }] },
    { name := "blur", help := "高斯模糊 (3x3)",
      positionals := [{ name := "input", help := "输入文件" }, { name := "output", help := "输出文件" }] },
    { name := "sharpen", help := "锐化",
      positionals := [{ name := "input", help := "输入文件" }, { name := "output", help := "输出文件" }] },
    { name := "sobel", help := "Sobel 边缘",
      positionals := [{ name := "input", help := "输入文件" }, { name := "output", help := "输出文件" }] },
    { name := "laplacian", help := "Laplacian 边缘",
      positionals := [{ name := "input", help := "输入文件" }, { name := "output", help := "输出文件" }] },
    { name := "fliph", help := "水平翻转",
      positionals := [{ name := "input", help := "输入文件" }, { name := "output", help := "输出文件" }] },
    { name := "flipv", help := "垂直翻转",
      positionals := [{ name := "input", help := "输入文件" }, { name := "output", help := "输出文件" }] },
    { name := "rot90", help := "顺时针旋转 90 度",
      positionals := [{ name := "input", help := "输入文件" }, { name := "output", help := "输出文件" }] },
    { name := "labl", help := "取 Lab 的 L 通道（感知亮度）",
      positionals := [{ name := "input", help := "输入文件" }, { name := "output", help := "输出文件" }] },
    { name := "threshold", help := "固定阈值二值化",
      positionals := [{ name := "input", help := "输入文件" }, { name := "output", help := "输出文件" }, { name := "value", help := "阈值 0-255" }] },
    { name := "bright", help := "亮度增减",
      positionals := [{ name := "input", help := "输入文件" }, { name := "output", help := "输出文件" }, { name := "value", help := "增减量 -255..255" }] },
    { name := "contrast", help := "对比度",
      positionals := [{ name := "input", help := "输入文件" }, { name := "output", help := "输出文件" }, { name := "pct", help := "百分比（100 = 不变）" }] },
    { name := "boxblur", help := "均值模糊",
      positionals := [{ name := "input", help := "输入文件" }, { name := "output", help := "输出文件" }, { name := "r", help := "半径" }] },
    { name := "median", help := "中值滤波（去椒盐噪声）",
      positionals := [{ name := "input", help := "输入文件" }, { name := "output", help := "输出文件" }, { name := "r", help := "半径" }] },
    { name := "hue", help := "色调旋转 (HSV)",
      positionals := [{ name := "input", help := "输入文件" }, { name := "output", help := "输出文件" }, { name := "deg", help := "度数（可为负）" }] },
    { name := "saturate", help := "饱和度缩放 (HSV)",
      positionals := [{ name := "input", help := "输入文件" }, { name := "output", help := "输出文件" }, { name := "pct", help := "百分比（100 = 不变）" }] },
    { name := "crop", help := "裁剪",
      positionals := [{ name := "input", help := "输入文件" }, { name := "output", help := "输出文件" }, { name := "x", help := "左上角 x" }, { name := "y", help := "左上角 y" }, { name := "w", help := "宽" }, { name := "h", help := "高" }] },
    { name := "resize", help := "最近邻缩放",
      positionals := [{ name := "input", help := "输入文件" }, { name := "output", help := "输出文件" }, { name := "width", help := "目标宽" }, { name := "height", help := "目标高" }] },
    { name := "bilateral", help := "双边滤波（保边平滑）",
      positionals := [{ name := "input", help := "输入文件" }, { name := "output", help := "输出文件" }, { name := "r", help := "半径" }, { name := "sigma-s", help := "空间 sigma > 0" }, { name := "sigma-r", help := "灰阶 sigma > 0" }] },
    { name := "canny", help := "Canny 边缘检测",
      positionals := [{ name := "input", help := "输入文件" }, { name := "output", help := "输出文件" }, { name := "low", help := "低阈值 0..255" }, { name := "high", help := "高阈值 0..255" }] },
    { name := "pipe", help := "管线：依序执行多个步骤（最多 12 步）",
      positionals := [{ name := "input", help := "输入文件" }, { name := "output", help := "输出文件" }, { name := "step1", help := "管线步骤，如 gray、canny 30 80" }, { name := "step2", required := false, help := "管线步骤 2" }, { name := "step3", required := false, help := "管线步骤 3" }, { name := "step4", required := false, help := "管线步骤 4" }, { name := "step5", required := false, help := "管线步骤 5" }, { name := "step6", required := false, help := "管线步骤 6" }, { name := "step7", required := false, help := "管线步骤 7" }, { name := "step8", required := false, help := "管线步骤 8" }, { name := "step9", required := false, help := "管线步骤 9" }, { name := "step10", required := false, help := "管线步骤 10" }, { name := "step11", required := false, help := "管线步骤 11" }, { name := "step12", required := false, help := "管线步骤 12" }] }
  ]

def main (args : List String) : IO UInt32 :=
  Cli.runMain spec args fun p => do
    let inp := p.getPositional "input"
    match p.command with
    | "info" => infoCmd inp
    | "hist" => histCmd inp
    | "convert" =>
      let out := p.getPositional "output"
      let qs := ("quality" :: (List.range 5).map (fun k => s!"flag{k + 1}")).filterMap
        p.getPositional?
      if isJpegPath out then jpegCmd inp out qs
      else transformCmd "convert" inp out qs
    | "pipe" =>
      let out := p.getPositional "output"
      let steps := (List.range 12).filterMap
        (fun k => p.getPositional? s!"step{k + 1}")
      transformCmd "pipe" inp out steps
    | cmd => transformCmd cmd inp (p.getPositional "output") (paramsOf p)
