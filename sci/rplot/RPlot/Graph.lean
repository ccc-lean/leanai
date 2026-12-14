import Graph
import RPlot.Core
import RPlot.Render

open Graph

/-
  RPlot.Graph — 圖（Graph）的視覺化。

  把 `Graph.Graph` 畫成 rplot 的 `Plot`（再由 `renderSvg`/`savePlot` 輸出 SVG）：

  - 節點 = 實心圓點 + 標籤文字
  - 邊 = 線段（無向）或箭頭（有向），端點縮進 7% 避開節點
  - 平行邊合計為一條，權重標籤顯示合計值；自環略過

  布局提供 `layoutCircle`（圓形）與 `layoutGrid`（方格）；也可自帶座標。
-/

namespace RPlot

/-- 圖的繪圖樣式 -/
structure GraphStyle where
  nodeCol : String := "steelblue"
  edgeCol : String := "gray60"
  arrowCol : String := "black"
  labelCol : String := "black"
  weightCol : String := "darkred"
  nodeSize : Float := 1.4
  /-- 節點標籤；`none` 時用節點編號 -/
  labels : Option (Array String) := none
  showWeights : Bool := true
  deriving Inhabited

/-- 圓形布局：n 個節點均勻分布在半徑 r 的圓上。 -/
def layoutCircle (n : Nat) (cx : Float := 0.0) (cy : Float := 0.0) (r : Float := 1.0) :
    Array (Float × Float) :=
  (Array.range n).map fun i =>
    let th := 2.0 * 3.141592653589793 * (i.toFloat + 0.5) / (max n 1).toFloat
    (cx + r * Float.cos th, cy + r * Float.sin th)

/-- 方格布局：n 個節點排成 cols 欄。 -/
def layoutGrid (n : Nat) (cols : Nat := 4) (cx : Float := 0.0) (cy : Float := 0.0)
    (w : Float := 1.0) (h : Float := 1.0) : Array (Float × Float) :=
  (Array.range n).map fun i =>
    let r := i / max cols 1
    let c := i % max cols 1
    (cx + (c.toFloat - ((max cols 1).toFloat - 1) / 2) * w,
     cy + ((n / max cols 1).toFloat - r.toFloat) * h)

def fmtW (w : Float) : String :=
  let s := toString (Float.round (w * 100) / 100)
  if !s.contains "." then s
  else
    let trimmed := (s.toList.reverse.dropWhile (· == '0')).reverse
    let trimmed := if trimmed.getLast? == some '.' then trimmed.dropLast else trimmed
    String.ofList trimmed

/-- 把圖畫成 `Plot`。

    - `pos`：各節點座標（長度需 ≥ g.n）
    - 節點 = 實心圓點；邊 = 線段（無向）或箭頭（有向），端點縮進 7%
    - 平行邊合計為一條，權重標籤為合計值；自環略過 -/
def graphPlot (g : Graph) (pos : Array (Float × Float))
    (style : GraphStyle := {}) (main : String := "") : Plot := Id.run do
  -- 平行邊合計：(u, v) → 權重和（無向圖把 (u,v)/(v,u) 視同一條）
  let mut keys : Array (Nat × Nat) := #[]
  let mut wsum : Array Float := #[]
  for (u, v, w) in g.edges do
    if u != v && u < pos.size && v < pos.size then
      let key := if g.directed then (u, v) else (min u v, max u v)
      match keys.findIdx? (· == key) with
      | some k => wsum := wsum.set! k (wsum[k]! + w)
      | none =>
        keys := keys.push key
        wsum := wsum.push w
  let mut prims : Array Prim := #[]
  for k in [0:keys.size] do
    let (u, v) := keys[k]!
    let (x0, y0) := pos[u]!
    let (x1, y1) := pos[v]!
    let dx := x1 - x0
    let dy := y1 - y0
    let len := Float.sqrt (dx * dx + dy * dy)
    if len < 1.0e-9 then continue
    let pad := 0.07
    let ux := dx / len
    let uy := dy / len
    let sx := x0 + ux * pad
    let sy := y0 + uy * pad
    let ex := x1 - ux * pad
    let ey := y1 - uy * pad
    if g.directed then
      prims := prims.push (Prim.arrow sx sy ex ey style.arrowCol)
    else
      prims := prims.push (Prim.seg sx sy ex ey style.edgeCol 1 1.2)
    if style.showWeights then
      -- 權重標在邊中點，沿法線偏移避開線段
      let mx := (sx + ex) / 2 - uy * 0.06
      let my := (sy + ey) / 2 + ux * 0.06
      prims := prims.push (Prim.text mx my (fmtW (wsum[k]!)) style.weightCol)
  -- 節點與標籤
  for i in [0:g.n] do
    if h : i < pos.size then
      let (x, y) := pos[i]
      prims := prims.push (Prim.point x y style.nodeCol .circleFill style.nodeSize)
      let lab := match style.labels with
        | some ls => if h2 : i < ls.size then ls[i] else toString i
        | none => toString i
      prims := prims.push (Prim.text (x + 0.05) (y + 0.08) lab style.labelCol)
  pure { main := main, prims := prims, noAxes := true }

/-- 圖 → SVG 字串。 -/
def graphSvg (g : Graph) (pos : Array (Float × Float))
    (style : GraphStyle := {}) (main : String := "") : String :=
  renderSvg (graphPlot g pos style main)

/-- 圖 → 存成 SVG 檔。 -/
def saveGraph (g : Graph) (pos : Array (Float × Float)) (path : String)
    (style : GraphStyle := {}) (main : String := "") : IO Unit :=
  savePlot (graphPlot g pos style main) path

end RPlot
