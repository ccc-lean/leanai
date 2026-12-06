import ML.Metrics
import ML.LinearModel
import ML.Cluster
import RPlot

namespace ML

open RPlot

/-- 類別調色盤（seaborn deep 色系）。 -/
def palette (i : Nat) : String :=
  let cols := #["#4C72B0", "#DD8452", "#55A868", "#C44E52",
                "#8172B3", "#937860", "#DA8BC3", "#8C8C8C"]
  cols[i % cols.size]!

/-- 決策邊界背景用的半透明色（8 位 hex，末兩位為透明度）。 -/
def paletteAlpha (i : Nat) : String :=
  let base := palette i
  base ++ "55"

/-- 依標籤上色的二維散佈圖（取各列前兩個特徵），類似 sklearn 的 `plt.scatter(X[:,0], X[:,1], c=y)`。 -/
def scatterLabeled (X : Array (Array Float)) (y : Array Nat) (main : String := "")
    (xlab : String := "x1") (ylab : String := "x2") : Plot :=
  { main := main, xlab := xlab, ylab := ylab,
    prims := (Array.zip X y).map fun q => Prim.point q.1[0]! q.1[1]! (palette q.2) Pch.circleFill 1.2 }

/-- 線性迴歸結果圖：資料散佈加上模型的預測線，類似 matplotlib 搭配 sklearn 的常見畫法。 -/
def plotRegression (X : Array (Array Float)) (y : Array Float) (model : LinearRegression)
    (main : String := "線性迴歸") (xlab : String := "x") (ylab : String := "y") : Plot :=
  let xs := X.map (·[0]!)
  let base := plot xs y "p" main xlab ylab "steelblue"
  let (xlo, xhi) := extent xs
  let lineX := #[xlo, xhi]
  let lineY := lineX.map fun v => model.intercept + model.coef[0]! * v
  lines base lineX lineY "red"

/-- k-means 分群結果：各群上色的散佈圖，群心以黑色十字標記
    （十字長度約為資料範圍的 4%）。 -/
def plotClusters (X : Array (Array Float)) (labels : Array Nat)
    (centroids : Array (Array Float)) (main : String := "k-means 分群")
    (xlab : String := "x1") (ylab : String := "x2") : Plot :=
  let base := scatterLabeled X labels main xlab ylab
  let xs := X.map (·[0]!)
  let ys := X.map (·[1]!)
  let (xlo, xhi) := extent xs
  let (ylo, yhi) := extent ys
  let dx := (xhi - xlo) * 0.04
  let dy := (yhi - ylo) * 0.04
  let cross (c : Array Float) : Array Prim :=
    let cx := c[0]!
    let cy := c[1]!
    #[Prim.seg (cx - dx) cy (cx + dx) cy "black" 1 2.0,
      Prim.seg cx (cy - dy) cx (cy + dy) "black" 1 2.0]
  { base with prims := base.prims ++ centroids.foldl (fun acc c => acc ++ cross c) #[] }

/-- 分類器的決策邊界：在 n×n 網格點上預測類別並以半透明點繪出區域，
    訓練資料以實色點疊在上層。`predict` 對每個網格點回傳類別標籤。 -/
def plotDecisionBoundary (predict : Array Float → Nat)
    (X : Array (Array Float)) (y : Array Nat) (main : String := "決策邊界")
    (xlab : String := "x1") (ylab : String := "x2") (n : Nat := 30) : Plot :=
  if X.size == 0 || n < 2 then { main := main, xlab := xlab, ylab := ylab }
  else
    let xs := X.map (·[0]!)
    let ys := X.map (·[1]!)
    let (xlo0, xhi0) := extent xs
    let (ylo0, yhi0) := extent ys
    let padx := fmax ((xhi0 - xlo0) * 0.1) 0.5
    let pady := fmax ((yhi0 - ylo0) * 0.1) 0.5
    let xlo := xlo0 - padx
    let xhi := xhi0 + padx
    let ylo := ylo0 - pady
    let yhi := yhi0 + pady
    let gx (i : Nat) : Float :=
      xlo + (xhi - xlo) * i.toFloat / (n - 1).toFloat
    let gy (j : Nat) : Float :=
      ylo + (yhi - ylo) * j.toFloat / (n - 1).toFloat
    let bg : Array Prim := (Array.range (n * n)).map fun k =>
      let i := k / n
      let j := k % n
      let c := predict #[gx i, gy j]
      Prim.point (gx i) (gy j) (paletteAlpha c) Pch.circleFill 1.0
    { main := main, xlab := xlab, ylab := ylab,
      prims := bg ++ (scatterLabeled X y).prims,
      xlim := some (xlo, xhi), ylim := some (ylo, yhi) }

end ML
