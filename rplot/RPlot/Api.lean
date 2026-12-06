import RPlot.Core
import RPlot.Render
import RStat

namespace RPlot

/-- 類別軸的刻度：第 i 組位於 i+1，標籤取自 names（不足時用數字）。 -/
def defaultLabels (k : Nat) (names : Array String) : Array (Float × String) :=
  (Array.range k).map fun i =>
    (i.toFloat + 1, if i < names.size then names[i]! else toString (i + 1))

/-- 散佈圖與折線圖，等同 R 的 `plot(x, y)`。
    R 的 `type` 參數在 Lean 中名為 `kind`（`type` 是保留字）：
    "p" 點、"l" 線、"b" 點加線。可指定 xlim/ylim 與自訂 y 軸刻度。 -/
def plot (x y : Array Float) (kind : String := "p") (main : String := "")
    (xlab : String := "") (ylab : String := "") (col : String := "black")
    (xlim ylim : Option (Float × Float) := none)
    (yTicks : Array (Float × String) := #[])
    (pch : Nat := 1) (cex : Float := 1) (lty : Nat := 1) (lwd : Float := 1) : Plot :=
  let n := if x.size < y.size then x.size else y.size
  let xs := x.extract 0 n
  let ys := y.extract 0 n
  let pts : Array Prim :=
    if kind == "l" then #[]
    else (Array.range n).map fun i =>
      Prim.point xs[i]! ys[i]! col (pchOfNat pch) cex
  let lns : Array Prim :=
    if kind == "l" || kind == "b" then #[Prim.polyline xs ys col lty lwd] else #[]
  { main := main, xlab := xlab, ylab := ylab, prims := pts ++ lns,
    xlim := xlim, ylim := ylim, yTicks := yTicks }

/-- 在既有的圖上加折線，等同 R 的 `lines`。 -/
def lines (p : Plot) (x y : Array Float) (col : String := "black")
    (lty : Nat := 1) (lwd : Float := 1) : Plot :=
  { p with prims := p.prims.push (.polyline x y col lty lwd) }

/-- 在既有的圖上加點，等同 R 的 `points`。 -/
def points (p : Plot) (x y : Array Float) (col : String := "black")
    (pch : Nat := 1) (cex : Float := 1) : Plot :=
  let n := if x.size < y.size then x.size else y.size
  { p with prims := (Array.range n).foldl (fun acc i =>
    acc.push (.point x[i]! y[i]! col (pchOfNat pch) cex)) p.prims }

/-- 加一條直線 y = a + b·x，等同 R 的 `abline(a, b)`。 -/
def abline (p : Plot) (a b : Float) (col : String := "red")
    (lty : Nat := 1) (lwd : Float := 1) : Plot :=
  { p with prims := p.prims.push (.abline a b col lty lwd) }

/-- 加一條水平線 y = h，等同 R 的 `abline(h = h)`。 -/
def ablineH (p : Plot) (h : Float) (col : String := "red")
    (lty : Nat := 1) (lwd : Float := 1) : Plot :=
  { p with prims := p.prims.push (.ablineH h col lty lwd) }

/-- 加一條垂直線 x = v，等同 R 的 `abline(v = v)`。 -/
def ablineV (p : Plot) (v : Float) (col : String := "red")
    (lty : Nat := 1) (lwd : Float := 1) : Plot :=
  { p with prims := p.prims.push (.ablineV v col lty lwd) }

/-- 在座標上加文字，等同 R 的 `text(x, y, labels)`。 -/
def text (p : Plot) (x y : Float) (label : String) (col : String := "black") : Plot :=
  { p with prims := p.prims.push (.text x y label col) }

/-- 加線段，等同 R 的 `segments(x0, y0, x1, y1)`（單段版本）。 -/
def segments (p : Plot) (x0 y0 x1 y1 : Float) (col : String := "black") : Plot :=
  { p with prims := p.prims.push (.seg x0 y0 x1 y1 col 1 1.0) }

/-- 加帶箭頭的線段，等同 R 的 `arrows(x0, y0, x1, y1)`（單支版本）。 -/
def arrows (p : Plot) (x0 y0 x1 y1 : Float) (col : String := "black") : Plot :=
  { p with prims := p.prims.push (.arrow x0 y0 x1 y1 col) }

/-- 加多邊形（填色 + 邊框），等同 R 的 `polygon(x, y)`。 -/
def polygon (p : Plot) (xs ys : Array Float) (fill : String := "lightblue")
    (stroke : String := "black") : Plot :=
  { p with prims := p.prims.push (.polygon xs ys fill stroke) }

/-- 畫函數曲線 f(x)，x 取 n 點（含端點），等同 R 的 `curve(f, from, to)`。
    R 的 `from`/`to` 參數在 Lean 中名為 `x0`/`x1`。 -/
def curve (f : Float → Float) (x0 x1 : Float) (n : Nat := 101) (kind : String := "l")
    (main : String := "") (xlab : String := "x") (ylab : String := "f(x)")
    (col : String := "black") (lty : Nat := 1) (lwd : Float := 1) : Plot :=
  let xs := if n <= 1 then #[x0] else
    (Array.range n).map fun i => x0 + (x1 - x0) * i.toFloat / (n - 1).toFloat
  let ys := xs.map f
  plot xs ys kind main xlab ylab col (pch := 1) (cex := 1) (lty := lty) (lwd := lwd)

/-- 在既有的圖上畫函數曲線（`curve` 的 add = TRUE 版本）。 -/
def curveAdd (p : Plot) (f : Float → Float) (x0 x1 : Float) (n : Nat := 101)
    (col : String := "red") (lty : Nat := 1) (lwd : Float := 1) : Plot :=
  let xs := if n <= 1 then #[x0] else
    (Array.range n).map fun i => x0 + (x1 - x0) * i.toFloat / (n - 1).toFloat
  lines p xs (xs.map f) col lty lwd

/-- 事後修改標題與軸標籤（空字串代表不變），等同 R 的 `title(main=, xlab=, ylab=)`。 -/
def title (p : Plot) (main : String := "") (xlab : String := "") (ylab : String := "") : Plot :=
  { p with
    main := if main == "" then p.main else main,
    xlab := if xlab == "" then p.xlab else xlab,
    ylab := if ylab == "" then p.ylab else ylab }

/-- 直方圖，等同 R 的 `hist(x)`。組數採 Sturges 規則 ⌈log₂n + 1⌉，
    組界取整齊的刻度，區間為左開右閉，第一組包含最小值（與 R 的預設相同）。 -/
def hist (x : Array Float) (main : String := "Histogram") (xlab : String := "")
    (ylab : String := "Frequency") (col : String := "#4C72B0") : Plot := Id.run do
  let n := x.size
  let nclass0 := (Float.ceil (Float.log n.toFloat / Float.log 2 + 1)).toUInt64.toNat
  let nclass := if nclass0 == 0 then 1 else nclass0
  let (lo, hi) := extent x
  let range := if hi - lo < 1e-12 then 1 else hi - lo
  let unit := niceUnit range nclass
  let s := Float.floor (lo / unit)
  let e := Float.ceil (hi / unit)
  let nb0 := (e - s).toUInt64.toNat
  let nb := if nb0 == 0 then 1 else nb0
  let breaks : Array Float := (Array.range (nb + 1)).map fun i => (s + i.toFloat) * unit
  let mut counts : Array Nat := (Array.range nb).map fun _ => 0
  for v in x do
    let k0 := Float.ceil (v / unit - s) - 1
    let k := if k0 < 0 then 0 else k0.toUInt64.toNat
    let kk := if k >= nb then nb - 1 else k
    counts := counts.set! kk (counts[kk]! + 1)
  let prims : Array Prim := (Array.range nb).map fun i =>
    Prim.rect breaks[i]! breaks[i + 1]! 0 counts[i]!.toFloat col "white"
  return { main := main, xlab := xlab, ylab := ylab, prims := prims,
           xlim := some (breaks[0]!, breaks[nb]!),
           xTicks := breaks.map fun v => (v, RStat.fmtNum v 6) }

/-- 長條圖，等同 R 的 `barplot(height, names.arg)`。 -/
def barplot (heights : Array Float) (names : Array String := #[]) (main : String := "")
    (xlab : String := "") (ylab : String := "") (col : String := "steelblue") : Plot :=
  let k := heights.size
  let prims : Array Prim := (Array.range k).map fun i =>
    Prim.rect (i.toFloat + 0.6) (i.toFloat + 1.4) 0 heights[i]! col "black"
  { main := main, xlab := xlab, ylab := ylab, prims := prims,
    xlim := some (0.4, k.toFloat + 0.6), xTicks := defaultLabels k names }

/-- 箱形圖，等同 R 的 `boxplot(groups)`。鬚線延伸至 1.5 倍 IQR 內的最遠資料點，之外的點畫為離群值。 -/
def boxplot (groups : Array (Array Float)) (names : Array String := #[]) (main : String := "")
    (xlab : String := "") (ylab : String := "") (col : String := "lightblue") : Plot := Id.run do
  let k := groups.size
  let mut prims : Array Prim := #[]
  for i in [0:k] do
    let g := groups[i]!
    let c := i.toFloat + 1
    if g.size > 0 then
      let q1 := RStat.quantile g 0.25
      let q2 := RStat.median g
      let q3 := RStat.quantile g 0.75
      let iqr := q3 - q1
      let loB := q1 - 1.5 * iqr
      let hiB := q3 + 1.5 * iqr
      let inside := g.filter fun v => decide (v >= loB) && decide (v <= hiB)
      let outliers := g.filter fun v => decide (v < loB) || decide (v > hiB)
      let wlo := if inside.size > 0 then inside.foldl fmin inside[0]! else q1
      let whi := if inside.size > 0 then inside.foldl fmax inside[0]! else q3
      prims := prims.push (.rect (c - 0.3) (c + 0.3) q1 q3 col "black")
      prims := prims.push (.seg (c - 0.3) q2 (c + 0.3) q2 "black" 1 1.0)
      prims := prims.push (.seg c q3 c whi "black" 1 1.0)
      prims := prims.push (.seg c q1 c wlo "black" 1 1.0)
      for v in outliers do
        prims := prims.push (.point c v "black" Pch.circle 1.0)
  return { main := main, xlab := xlab, ylab := ylab, prims := prims,
           xlim := some (0.4, k.toFloat + 0.6), xTicks := defaultLabels k names }

end RPlot
