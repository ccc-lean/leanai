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

/-- 加圖例，等同 R 的 `legend("topright", legend, ...)`；`pos` 可為
    "topright"/"topleft"/"bottomright"/"bottomleft"/"top"/"bottom"/"left"/"right"。 -/
def legend (p : Plot) (pos : String) (items : Array LegendItem) : Plot :=
  { p with legends := p.legends.push (pos, items) }

/-- 多序列圖：`Y` 的每一欄對 `x` 畫一條線或點，自動以 `rainbow` 配色
    並加上圖例，等同 R 的 `matplot(x, Y, type)`。 -/
def matplot (x : Array Float) (Y : Array (Array Float)) (kind : String := "l")
    (main : String := "") (xlab : String := "x") (ylab : String := "y")
    (legendPos : String := "topright") : Except String Plot := do
  unless Y.size > 0 do throw "matplot: Y 不可為空"
  let k := Y.size
  let cols := rainbow k
  let items : Array LegendItem := (Array.range k).map fun j =>
    { label := s!"y{j + 1}", kind := kind, col := cols[j]!,
      pch := pchOfNat (j + 1), lty := (j % 6) + 1 }
  let p0 := plot x Y[0]! kind main xlab ylab cols[0]!
  let p := (Array.range (k - 1)).foldl (fun acc j =>
    if kind == "p" then
      points acc x Y[j + 1]! cols[j + 1]! ((j + 1) % 25 + 1) 1
    else
      lines acc x Y[j + 1]! cols[j + 1]! ((j + 1) % 6 + 1) 1) p0
  return legend p legendPos items

/-- 散佈圖矩陣，等同 R 的 `pairs(X)`：回傳 p×p 張子圖
    （對角線為變數名稱），搭配 `saveGrid` 輸出成單頁 SVG。 -/
def pairs (X : Array (Array Float)) (names : Array String := #[]) : Array Plot := Id.run do
  let p := X[0]!.size
  let nm := (Array.range p).map fun j =>
    if j < names.size then names[j]! else s!"x{j + 1}"
  return (Array.range (p * p)).map fun k =>
    let i := k / p
    let j := k % p
    if i == j then
      { main := nm[j]!, prims := #[] }
    else
      let xs := (Array.range X.size).map fun r => X[r]![j]!
      let ys := (Array.range X.size).map fun r => X[r]![i]!
      plot xs ys "p" "" (if i == p - 1 then nm[j]! else "")
        (if j == 0 then nm[i]! else "") "steelblue" (pch := 1)

/-- 圓餅圖，等同 R 的 `pie(x, labels)`（顏色預設 `rainbow`，不繪座標軸）。 -/
def pie (x : Array Float) (labels : Array String := #[]) (main : String := "Pie Chart")
    (col : Array String := #[]) : Plot := Id.run do
  let total := x.foldl (· + ·) 0
  let n := x.size
  let cols := if col.isEmpty then rainbow n else col
  let pr2 : Float := 3.141592653589793 * 2
  let mut prims : Array Prim := #[]
  let mut acc := 0.0
  for i in [0:n] do
    let frac := if total > 0 then x[i]! / total else 0.0
    let a0 := acc * pr2
    let a1 := (acc + frac) * pr2
    acc := acc + frac
    -- 扇形（中心 + 弧上的點）
    let segs := 36
    let mut pxs : Array Float := #[0.0]
    let mut pys : Array Float := #[0.0]
    for k in [0:segs + 1] do
      let t := a0 + (a1 - a0) * k.toFloat / segs.toFloat
      pxs := pxs.push (Float.cos t)
      pys := pys.push (Float.sin t)
    prims := prims.push (.polygon pxs pys cols[i]! "white")
    -- 標籤在 1.25 倍半徑、扇形中點角度
    let amid := (a0 + a1) / 2
    let lab := if i < labels.size then labels[i]! else toString (i + 1)
    prims := prims.push (.text (1.25 * Float.cos amid) (1.25 * Float.sin amid) lab "black")
  return { main := main, prims := prims,
           xlim := some (-1.5, 1.5), ylim := some (-1.5, 1.5),
           xTicks := #[], yTicks := #[], noAxes := true }

/-- 常態 Q-Q 圖：理論分位數對排序後的資料，等同 R 的 `qqnorm(y)`。 -/
def qqnorm (y : Array Float) (main : String := "Normal Q-Q Plot")
    (col : String := "black") : Plot :=
  let s := RStat.sort y
  let n := s.size.toFloat
  let xs := (Array.range s.size).map fun i =>
    RStat.qnorm ((i.toFloat + 0.5) / n)
  plot xs s "p" main "Theoretical Quantiles" "Sample Quantiles" col

/-- qqline：通過第一、第三四分位數（理論對樣本）的參考線，等同 R 的 `qqline(y)`。 -/
def qqline (p : Plot) (y : Array Float) (col : String := "red") : Plot :=
  let s := RStat.sort y
  let q1 := RStat.quantile s 0.25
  let q3 := RStat.quantile s 0.75
  let tq1 := RStat.qnorm 0.25
  let tq3 := RStat.qnorm 0.75
  let slope := (q3 - q1) / (tq3 - tq1)
  abline p (q1 - slope * tq1) slope col

/-- 經驗累積分佈階梯圖，等同 R 的 `plot(ecdf(x))`。 -/
def ecdf (x : Array Float) (main : String := "Empirical CDF")
    (xlab : String := "x") (col : String := "black") : Plot := Id.run do
  let s := RStat.sort x
  let n := s.size
  let mut prims : Array Prim := #[]
  if n > 0 then
    prims := prims.push (.seg s[0]! 0.0 s[0]! (1.0 / n.toFloat) col 1 2.0)
    for i in [1:n] do
      prims := prims.push (.seg s[i - 1]! (i.toFloat / n.toFloat) s[i]! (i.toFloat / n.toFloat) col 1 2.0)
      prims := prims.push (.seg s[i]! (i.toFloat / n.toFloat) s[i]! ((i + 1).toFloat / n.toFloat) col 1 2.0)
    prims := prims.push (.seg s[n - 1]! 1.0 (s[n - 1]! + 1.0) 1.0 col 1 2.0)
  return { main := main, xlab := xlab, ylab := "F(x)", prims := prims,
           ylim := some (0.0, 1.05) }

/-- 核密度估計結果（高斯核；頻寬預設 Silverman 法則
    `0.9 · min(sd, IQR/1.34) · n^(-1/5)`）。 -/
structure KDE where
  xs : Array Float
  ys : Array Float
  bw : Float
deriving Inhabited, Repr

/-- 高斯核密度估計，類似 R 的 `density(x, bw)`（正規化常數不同於 R 的版本）。 -/
def density (x : Array Float) (n : Nat := 101) (bw : Option Float := none) :
    Except String KDE := do
  unless x.size >= 2 do throw "density: 需要至少 2 個觀測"
  let bw' := match bw with
    | some b => b
    | none =>
      let base := fmin (RStat.sd x) (RStat.IQR x / 1.34)
      0.9 * base * Float.pow x.size.toFloat (-0.2)
  let lo := (x.foldl fmin x[0]!) - 3 * bw'
  let hi := (x.foldl fmax x[0]!) + 3 * bw'
  let xs := (Array.range n).map fun i => lo + (hi - lo) * i.toFloat / (n - 1).toFloat
  let norm := 1 / (Float.sqrt (2 * 3.141592653589793) * bw' * x.size.toFloat)
  let ys := xs.map fun xe =>
    (x.foldl (fun acc xi =>
      let z := (xe - xi) / bw'
      acc + Float.exp (-0.5 * z * z)) 0.0) * norm
  return { xs := xs, ys := ys, bw := bw' }

/-- 畫核密度估計曲線（含淡色填充），類似 R 的 `plot(density(x))`。 -/
def densityPlot (k : KDE) (main : String := "Density") (col : String := "black")
    (fill : String := "#B3CDE3") : Plot :=
  let base := plot k.xs k.ys "l" main "N" "Density" col
  let pxs := (#[k.xs[0]!] ++ k.xs ++ #[k.xs[k.xs.size - 1]!])
  let pys := (#[0.0] ++ k.ys ++ #[0.0])
  polygon base pxs pys fill "none"

/-- 簡化的局部線性平滑（移動視窗最小平方法，視窗比例 `f`），近似 R 的
    `lowess(x, y, f)`；回傳（排序後的 x, 平滑後的 y）。 -/
def lowess (x y : Array Float) (f : Float := 0.3) : Array Float × Array Float := Id.run do
  let pairs := (Array.range x.size).map (fun i => (x[i]!, y[i]!))
  let sorted := pairs.qsort (fun a b => decide (a.1 < b.1))
  let n := sorted.size
  let w := max 3 (min n ((f * n.toFloat).round.toUInt64.toNat))
  let half := w / 2
  let mut out : Array Float := Array.replicate n 0.0
  for i in [0:n] do
    let lo := min i (n - w)
    let hi := lo + w
    let cnt := w.toFloat
    let sx := (Array.range w).foldl (fun acc k => acc + sorted[lo + k]!.1) 0.0
    let sy := (Array.range w).foldl (fun acc k => acc + sorted[lo + k]!.2) 0.0
    let mx := sx / cnt
    let my := sy / cnt
    let sxy := (Array.range w).foldl (fun acc k =>
      let dx := sorted[lo + k]!.1 - mx
      let dy := sorted[lo + k]!.2 - my
      acc + dx * dy) 0.0
    let sxx := (Array.range w).foldl (fun acc k =>
      let dx := sorted[lo + k]!.1 - mx
      acc + dx * dx) 0.0
    let b := if sxx == 0 then 0.0 else sxy / sxx
    out := out.set! i (my + b * (sorted[i]!.1 - mx))
  return ((Array.range n).map (fun i => sorted[i]!.1), out)

/-- 在散佈圖上疊加 lowess 平滑線，等同 R 的
    `plot(x, y); lines(lowess(x, y))`。 -/
def lowessLines (p : Plot) (x y : Array Float) (f : Float := 0.3)
    (col : String := "red") (lwd : Float := 2) : Plot :=
  let (xs, ys) := lowess x y f
  lines p xs ys col 1 lwd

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
