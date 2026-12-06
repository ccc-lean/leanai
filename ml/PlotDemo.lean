import ML
import ML.Plot

open ML
open RPlot

/-- 執行 `Except String α`，失敗時拋出例外。 -/
def run (e : Except String α) : IO α :=
  match e with
  | .ok v => pure v
  | .error s => throw (IO.userError s)

/-- 類似 sklearn 搭配 matplotlib：訓練模型後把結果畫成圖，
    用瀏覽器顯示（Ctrl-C 結束伺服器）。 -/
def main : IO Unit := do
  -- 1. 線性迴歸：y = 2x + 1 + 雜訊 → 資料點與預測線
  let mut rng := RStat.Rng.setSeed 42
  let mut X : Array (Array Float) := #[]
  let mut y : Array Float := #[]
  for i in [0:20] do
    let x := i.toFloat
    let (b1, rng1) := RStat.Rng.nextBounded rng 1000
    let (b2, rng2) := RStat.Rng.nextBounded rng1 1000
    rng := rng2
    X := X.push #[x]
    let noise := b1.toFloat / 1000 + b2.toFloat / 1000 - 1
    y := y.push (2 * x + 1 + noise)
  let model ← run (LinearRegression.fit X y)
  let p1 := plotRegression X y model
    s!"線性迴歸：y = {model.coef[0]!}x + {model.intercept}" "x" "y"

  -- 2. 兩群 2D 資料
  let Xc : Array (Array Float) := #[
    #[0.0, 0.0], #[0.5, 0.2], #[0.2, 0.6], #[0.8, 0.4],
    #[4.0, 4.0], #[4.5, 4.2], #[4.2, 4.6], #[3.8, 3.9], #[4.4, 3.7]]
  let yc : Array Nat := #[0, 0, 0, 0, 1, 1, 1, 1, 1]

  -- k-means：分群結果與群心十字
  let res ← run (kMeans Xc 2 50 1)
  let p2 := plotClusters Xc res.labels res.centroids "k-means 分群（k=2，十字為群心）"

  -- 3. 決策樹與 kNN 的決策邊界
  let tree ← run (DecisionTreeClassifier.fit { maxDepth := 3 } Xc yc)
  let treeCls (x : Array Float) : Nat :=
    match tree.predict x with | .ok v => v | .error _ => 0
  let p3 := plotDecisionBoundary treeCls Xc yc "決策樹的決策邊界"

  let knn ← run (KNeighborsClassifier.fit { k := 3 } Xc yc)
  let knnCls (x : Array Float) : Nat :=
    match knn.predict x with | .ok v => v | .error _ => 0
  let p4 := plotDecisionBoundary knnCls Xc yc "kNN（k=3）的決策邊界"

  showPlots #[p1, p2, p3, p4] 8080 "ML 繪圖示範（scikit-learn + matplotlib 風格）"
