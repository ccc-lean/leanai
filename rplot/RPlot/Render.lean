import RPlot.Core
import RStat.Format

namespace RPlot

/-- XML 跳脫字元。 -/
def escapeXml (s : String) : String :=
  String.join (s.toList.map fun c =>
    match c with
    | '&' => "&amp;"
    | '<' => "&lt;"
    | '>' => "&gt;"
    | '"' => "&quot;"
    | _ => c.toString)

/-- 座標的字串表示（兩位小數）。 -/
def fx (x : Float) : String := RStat.fmtFixed x 2

/-- 一條座標軸：範圍與刻度（位置, 標籤）。 -/
structure Axis where
  lo : Float
  hi : Float
  ticks : Array (Float × String)

/-- 建立座標軸。有指定範圍時使用指定範圍；否則依資料範圍取整齊的刻度，範圍取刻度的首尾。 -/
def makeAxis (lim : Option (Float × Float)) (data : Float × Float)
    (explicit : Array (Float × String)) : Axis :=
  match lim with
  | some (lo, hi) =>
    { lo := lo, hi := hi,
      ticks := if explicit.size > 0 then explicit
               else (niceTicks lo hi).map fun v => (v, RStat.fmtNum v 6) }
  | none =>
    -- 資料範圍外擴 4%（與 R 相同）；若最小值不小於 0，下界不低於 0
    let (dlo, dhi) := data
    let pad := (dhi - dlo) * 0.04
    let lo := if dlo >= 0 then fmax 0 (dlo - pad) else dlo - pad
    let hi := dhi + pad
    let ts := niceTicks lo hi
    { lo := ts[0]!, hi := ts[ts.size - 1]!,
      ticks := ts.map fun v => (v, RStat.fmtNum v 6) }

/-- 字型清單：優先使用支援中文的字型，最後退回 sans-serif。 -/
def fontFamily : String :=
  "'PingFang TC','Microsoft JhengHei','Noto Sans CJK TC','Heiti TC','Noto Sans TC',sans-serif"

def textEl (x y : Float) (s anchor : String) (size : Nat) (extra : String := "") : String :=
  "<text x=\"" ++ fx x ++ "\" y=\"" ++ fx y ++ "\" text-anchor=\"" ++ anchor
    ++ "\" font-size=\"" ++ toString size ++ "\" font-family=\"" ++ fontFamily ++ "\"" ++ extra
    ++ ">" ++ escapeXml s ++ "</text>"

def lineEl (x1 y1 x2 y2 : Float) (col : String) (w : String := "1") : String :=
  "<line x1=\"" ++ fx x1 ++ "\" y1=\"" ++ fx y1 ++ "\" x2=\"" ++ fx x2 ++ "\" y2=\"" ++ fx y2
    ++ "\" stroke=\"" ++ escapeXml col ++ "\" stroke-width=\"" ++ w ++ "\"/>"

/-- 線型的 SVG stroke-dasharray（1 實線、2 虛線、3 點線、4 點虛線、5 長虛線、6 雙虛線）。 -/
def ltyDash (lty : Nat) : String :=
  match lty % 7 with
  | 2 => "7,4"
  | 3 => "1.5,3"
  | 4 => "5,3,1.5,3"
  | 5 => "10,4"
  | 6 => "12,3,3,3"
  | _ => ""

/-- 線元素（含線型與線寬）。 -/
def lineElStyled (x1 y1 x2 y2 : Float) (col : String) (lty : Nat) (lwd : Float) : String :=
  let dash := ltyDash lty
  let dashAttr := if dash == "" then "" else " stroke-dasharray=\"" ++ dash ++ "\""
  "<line x1=\"" ++ fx x1 ++ "\" y1=\"" ++ fx y1 ++ "\" x2=\"" ++ fx x2 ++ "\" y2=\"" ++ fx y2
    ++ "\" stroke=\"" ++ escapeXml col ++ "\" stroke-width=\"" ++ fx lwd ++ "\"" ++ dashAttr ++ "/>"

/-- 以（中心、半徑、顏色、實心）渲染點形狀，對應 R 的 `pch`。 -/
def pointShapeSvg (cx cy r : Float) (col : String) (pch : Pch) : String :=
  let fill := escapeXml col
  match pch with
  | .circle => "<circle cx=\"" ++ fx cx ++ "\" cy=\"" ++ fx cy ++ "\" r=\"" ++ fx r
      ++ "\" fill=\"none\" stroke=\"" ++ fill ++ "\" stroke-width=\"1.2\"/>"
  | .circleFill => "<circle cx=\"" ++ fx cx ++ "\" cy=\"" ++ fx cy ++ "\" r=\"" ++ fx r
      ++ "\" fill=\"" ++ fill ++ "\"/>"
  | .square => "<rect x=\"" ++ fx (cx - r) ++ "\" y=\"" ++ fx (cy - r) ++ "\" width=\""
      ++ fx (2 * r) ++ "\" height=\"" ++ fx (2 * r) ++ "\" fill=\"none\" stroke=\""
      ++ fill ++ "\" stroke-width=\"1.2\"/>"
  | .squareFill => "<rect x=\"" ++ fx (cx - r) ++ "\" y=\"" ++ fx (cy - r) ++ "\" width=\""
      ++ fx (2 * r) ++ "\" height=\"" ++ fx (2 * r) ++ "\" fill=\"" ++ fill ++ "\"/>"
  | .triangleUp | .triangleFill =>
    let h := r * 1.2
    let isFill := pch == Pch.triangleFill
    let style := if isFill then "fill=\"" ++ fill ++ "\""
                 else "fill=\"none\" stroke=\"" ++ fill ++ "\" stroke-width=\"1.2\""
    "<polygon points=\"" ++ fx cx ++ "," ++ fx (cy - h) ++ " " ++ fx (cx - h * 0.9) ++ ","
      ++ fx (cy + h * 0.6) ++ " " ++ fx (cx + h * 0.9) ++ "," ++ fx (cy + h * 0.6)
      ++ "\" " ++ style ++ "/>"
  | .triangleDown =>
    let h := r * 1.2
    "<polygon points=\"" ++ fx cx ++ "," ++ fx (cy + h) ++ " " ++ fx (cx - h * 0.9) ++ ","
      ++ fx (cy - h * 0.6) ++ " " ++ fx (cx + h * 0.9) ++ "," ++ fx (cy - h * 0.6)
      ++ "\" fill=\"none\" stroke=\"" ++ fill ++ "\" stroke-width=\"1.2\"/>"
  | .diamond =>
    "<polygon points=\"" ++ fx cx ++ "," ++ fx (cy - r * 1.25) ++ " " ++ fx (cx + r * 1.25)
      ++ "," ++ fx cy ++ " " ++ fx cx ++ "," ++ fx (cy + r * 1.25) ++ " " ++ fx (cx - r * 1.25)
      ++ "," ++ fx cy ++ "\" fill=\"none\" stroke=\"" ++ fill ++ "\" stroke-width=\"1.2\"/>"
  | .diamondFill =>
    "<polygon points=\"" ++ fx cx ++ "," ++ fx (cy - r * 1.25) ++ " " ++ fx (cx + r * 1.25)
      ++ "," ++ fx cy ++ " " ++ fx cx ++ "," ++ fx (cy + r * 1.25) ++ " " ++ fx (cx - r * 1.25)
      ++ "," ++ fx cy ++ "\" fill=\"" ++ fill ++ "\"/>"
  | .cross =>
    lineEl (cx - r) cy (cx + r) cy col "1.2" ++ lineEl cx (cy - r) cx (cy + r) col "1.2"
  | .xmark =>
    lineEl (cx - r) (cy - r) (cx + r) (cy + r) col "1.2"
      ++ lineEl (cx - r) (cy + r) (cx + r) (cy - r) col "1.2"

/-- 把一個圖形元素轉為 SVG，sx、sy 為資料座標到畫面座標的映射。 -/
def primSvg (sx sy : Float → Float) (ax ay : Axis) : Prim → String
  | .point x y col pch cex =>
    pointShapeSvg (sx x) (sy y) (3.0 * cex) col pch
  | .polyline xs ys col lty lwd =>
    let m := if xs.size < ys.size then xs.size else ys.size
    let pts := ((Array.range m).map fun i =>
      fx (sx xs[i]!) ++ "," ++ fx (sy ys[i]!)).toList
    let dash := ltyDash lty
    let dashAttr := if dash == "" then "" else " stroke-dasharray=\"" ++ dash ++ "\""
    "<polyline points=\"" ++ String.intercalate " " pts
      ++ "\" fill=\"none\" stroke=\"" ++ escapeXml col ++ "\" stroke-width=\"" ++ fx lwd
      ++ "\"" ++ dashAttr ++ "/>"
  | .rect x0 x1 y0 y1 fill stroke =>
    let px := fmin (sx x0) (sx x1)
    let pw := Float.abs (sx x1 - sx x0)
    let py := fmin (sy y0) (sy y1)
    let ph := Float.abs (sy y1 - sy y0)
    "<rect x=\"" ++ fx px ++ "\" y=\"" ++ fx py ++ "\" width=\"" ++ fx pw ++ "\" height=\""
      ++ fx ph ++ "\" fill=\"" ++ escapeXml fill ++ "\" stroke=\"" ++ escapeXml stroke
      ++ "\" stroke-width=\"0.8\"/>"
  | .seg x0 y0 x1 y1 col lty lwd =>
    lineElStyled (sx x0) (sy y0) (sx x1) (sy y1) col lty lwd
  | .abline a b col lty lwd =>
    let y0 := a + b * ax.lo
    let y1 := a + b * ax.hi
    lineElStyled (sx ax.lo) (sy y0) (sx ax.hi) (sy y1) col lty lwd
  | .ablineH h col lty lwd =>
    lineElStyled (sx ax.lo) (sy h) (sx ax.hi) (sy h) col lty lwd
  | .ablineV v col lty lwd =>
    lineElStyled (sx v) (sy ay.lo) (sx v) (sy ay.hi) col lty lwd
  | .text x y s col =>
    "<text x=\"" ++ fx (sx x) ++ "\" y=\"" ++ fx (sy y) ++ "\" text-anchor=\"middle\" font-size=\"12\" font-family=\""
      ++ fontFamily ++ "\" fill=\"" ++ escapeXml col ++ "\">" ++ escapeXml s ++ "</text>"
  | .polygon xs ys fill stroke =>
    let m := if xs.size < ys.size then xs.size else ys.size
    let pts := ((Array.range m).map fun i =>
      fx (sx xs[i]!) ++ "," ++ fx (sy ys[i]!)).toList
    "<polygon points=\"" ++ String.intercalate " " pts ++ "\" fill=\"" ++ escapeXml fill
      ++ "\" stroke=\"" ++ escapeXml stroke ++ "\" stroke-width=\"1\"/>"
  | .arrow x0 y0 x1 y1 col =>
    -- 線段 + 末端三角箭頭（依線段方向計算）
    let dx := sx x1 - sx x0
    let dy := sy y1 - sy y0
    let len := Float.sqrt (dx * dx + dy * dy)
    let ul := if len < 1e-9 then 0.0 else dx / len
    let vl := if len < 1e-9 then 0.0 else dy / len
    -- 箭頭長 10px、寬 4px；線段縮到箭頭底部
    let bx := sx x1 - ul * 10
    let bye := sy y1 - vl * 10
    let line := lineEl (sx x0) (sy y0) bx bye col "1.5"
    let px := -vl
    let py := ul
    let t1x := sx x1
    let t1y := sy y1
    let t2x := bx + px * 4
    let t2y := bye + py * 4
    let t3x := bx - px * 4
    let t3y := bye - py * 4
    line ++ "<polygon points=\"" ++ fx t1x ++ "," ++ fx t1y ++ " " ++ fx t2x ++ "," ++ fx t2y
      ++ " " ++ fx t3x ++ "," ++ fx t3y ++ "\" fill=\"" ++ escapeXml col ++ "\"/>"

/-- 圖例的繪製（框 + 樣式 + 標籤）。pos 為位置關鍵字
（"topright"/"topleft"/"bottomright"/"bottomleft"/"top"/"bottom"/"left"/"right"）。 -/
def legendSvg (W H ml mr mt mb : Float) (pos : String) (items : Array LegendItem) : String :=
  Id.run do
    let charW : Float := 7.0
    let rowH : Float := 20.0
    let padX : Float := 8.0
    let swW : Float := 26.0
    let maxLen := items.foldl (fun acc it => max acc it.label.length) 0
    let boxW := Float.ofNat maxLen * charW + swW + 2 * padX
    let boxH := Float.ofNat items.size * rowH + 8.0
    let (x0, y0) : Float × Float :=
      if pos == "topleft" then (ml + 10, mt + 10)
      else if pos == "bottomright" then (W - mr - 10 - boxW, H - mb - 10 - boxH)
      else if pos == "bottomleft" then (ml + 10, H - mb - 10 - boxH)
      else if pos == "top" then ((ml + W - mr - boxW) / 2, mt + 10)
      else if pos == "bottom" then ((ml + W - mr - boxW) / 2, H - mb - 10 - boxH)
      else if pos == "left" then (ml + 10, (mt + H - mb - boxH) / 2)
      else if pos == "right" then (W - mr - 10 - boxW, (mt + H - mb - boxH) / 2)
      else (W - mr - 10 - boxW, mt + 10)
    let box := "<rect x=\"" ++ fx x0 ++ "\" y=\"" ++ fx y0 ++ "\" width=\"" ++ fx boxW
      ++ "\" height=\"" ++ fx boxH ++ "\" fill=\"white\" stroke=\"black\" stroke-width=\"1\"/>"
    let rows := (Array.range items.size).map fun i =>
      let it := items[i]!
      let cy := y0 + 14.0 + Float.ofNat i * rowH
      let sw := if it.kind == "p"
        then pointShapeSvg (x0 + padX + 8) cy 4.5 it.col it.pch
        else lineElStyled (x0 + padX) cy (x0 + padX + swW - 8) cy it.col it.lty 1.5
      sw ++ "<text x=\"" ++ fx (x0 + padX + swW) ++ "\" y=\"" ++ fx (cy + 4)
        ++ "\" font-size=\"12\" font-family=\"" ++ fontFamily
        ++ "\" fill=\"black\">" ++ escapeXml it.label ++ "</text>"
    return box ++ String.intercalate "\n" rows.toList

/-- 把 `Plot` 渲染為 SVG 字串。 -/
def renderSvg (p : Plot) : String := Id.run do
  let W : Float := 640
  let H : Float := 460
  let ml : Float := 80
  let mr : Float := 30
  let mt : Float := 50
  let mb : Float := 70
  let (dx, dy) := dataBounds p
  let ax := makeAxis p.xlim dx p.xTicks
  let ay := makeAxis p.ylim dy p.yTicks
  let sx (x : Float) : Float := ml + (x - ax.lo) / (ax.hi - ax.lo) * (W - ml - mr)
  let sy (y : Float) : Float := H - mb - (y - ay.lo) / (ay.hi - ay.lo) * (H - mt - mb)
  let mut out : Array String := #[]
  out := out.push "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"640\" height=\"460\" viewBox=\"0 0 640 460\">"
  out := out.push "<rect width=\"640\" height=\"460\" fill=\"white\"/>"
  out := out.push ("<defs><clipPath id=\"plotarea\"><rect x=\"" ++ fx ml ++ "\" y=\"" ++ fx mt
    ++ "\" width=\"" ++ fx (W - ml - mr) ++ "\" height=\"" ++ fx (H - mt - mb)
    ++ "\"/></clipPath></defs>")
  -- 標題與軸標籤
  out := out.push (textEl (W / 2) 30 p.main "middle" 18)
  out := out.push (textEl ((ml + W - mr) / 2) (H - 18) p.xlab "middle" 14)
  out := out.push (textEl 22 ((mt + H - mb) / 2) p.ylab "middle" 14
    (" transform=\"rotate(-90 22 " ++ fx ((mt + H - mb) / 2) ++ ")\""))
  -- 坐標軸（noAxes 時略過）
  unless p.noAxes do
    out := out.push (lineEl ml (H - mb) (W - mr) (H - mb) "black")
    out := out.push (lineEl ml mt ml (H - mb) "black")
    for (v, lab) in ax.ticks do
      if v >= ax.lo && v <= ax.hi then
        out := out.push (lineEl (sx v) (H - mb) (sx v) (H - mb + 5) "black")
        out := out.push (textEl (sx v) (H - mb + 20) lab "middle" 12)
    for (v, lab) in ay.ticks do
      if v >= ay.lo && v <= ay.hi then
        out := out.push (lineEl (ml - 5) (sy v) ml (sy v) "black")
        out := out.push (textEl (ml - 8) (sy v + 4) lab "end" 12)
  -- 圖形元素（剪裁到繪圖區）
  out := out.push "<g clip-path=\"url(#plotarea)\">"
  for pr in p.prims do
    out := out.push (primSvg sx sy ax ay pr)
  out := out.push "</g>"
  -- 圖例（置於繪圖區之上，不剪裁）
  for (pos, items) in p.legends do
    out := out.push (legendSvg W H ml mr mt mb pos items)
  out := out.push "</svg>"
  return String.intercalate "\n" out.toList

/-- 把圖寫入 SVG 檔（可用瀏覽器開啟）。 -/
def savePlot (p : Plot) (path : String) : IO Unit :=
  IO.FS.writeFile path (renderSvg p)

/-- 多張子圖排成 rows×cols 的單頁 SVG（每張 640×460，以巢狀 `<svg>` 定位），
    類似 R 的 `par(mfrow = c(rows, cols))`。 -/
def renderGrid (plots : Array Plot) (rows : Nat) (cols : Nat) : String := Id.run do
  let W : Nat := 640
  let H : Nat := 460
  let mut out : Array String := #[]
  out := out.push s!"<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"{cols * W}\" height=\"{rows * H}\">"
  out := out.push s!"<rect width=\"{cols * W}\" height=\"{rows * H}\" fill=\"white\"/>"
  for k in [0:plots.size] do
    if k < rows * cols then
      let i := k / cols
      let j := k % cols
      let sub := renderSvg plots[k]!
      let embedded := sub.replace "<svg " (s!"<svg x=\"{j * W}\" y=\"{i * H}\" ")
      out := out.push embedded
  out := out.push "</svg>"
  return String.intercalate "\n" out.toList

/-- 把多張子圖寫入單頁 SVG 檔。 -/
def saveGrid (plots : Array Plot) (rows : Nat) (cols : Nat) (path : String) : IO Unit :=
  IO.FS.writeFile path (renderGrid plots rows cols)

end RPlot
