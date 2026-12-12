import ML

open ML Data

/-- 把 `Except String α` 轉成 `IO α`（失敗時拋出例外）。 -/
def run (e : Except String α) : IO α :=
  match e with
  | .ok v => pure v
  | .error s => throw (IO.userError s)

def main : IO Unit := do
  -- 0. 資料集（roadmap4 第一階段）
  let iris := Data.Datasets.loadIris
  IO.println "── 資料集"
  IO.println s!"  iris：{iris.X.size} 筆 × {iris.featureNames.size} 特徵、{iris.targetNames.size} 類"
  let diab := Data.Datasets.loadDiabetes
  let yMean := diab.yReg.foldl (· + ·) 0 / diab.yReg.size.toFloat
  IO.println s!"  diabetes：{diab.X.size} 筆 × {diab.featureNames.size} 特徵、y 均值 = {yMean}"
  let blobs := Data.Datasets.makeBlobs 60 2 3 0.8 42
  let blobsPred ← run (KNeighborsClassifier.fit { k := 3 } blobs.X blobs.y)
  let blobPred ← run (blobsPred.predictAll blobs.X)
  let blobAcc ← run (accuracyScore blobs.y blobPred)
  IO.println s!"  makeBlobs 60×2×3 + kNN 自檢準確率 = {blobAcc}（合成資料應 ≈ 1）"

  -- 0.5 經典分類器（roadmap4 第二階段）
  IO.println "── 經典分類器"
  let nbIris ← run (GaussianNB.fit {} iris.X iris.y)
  let nbAcc ← run (nbIris.score iris.X iris.y)
  IO.println s!"  GaussianNB iris 訓練準確率 = {nbAcc}"
  let svmIris ← run (SvmModel.fit { c := 5.0, maxIter := 2000 } iris.X iris.y)
  let svmAcc ← run (svmIris.score iris.X iris.y)
  IO.println s!"  LinearSVC iris 訓練準確率 = {svmAcc}"
  let rfAll ← run (RandomForestClassifier.fit { nTrees := 50 } iris.X iris.y)
  let rfAcc ← run (rfAll.score iris.X iris.y)
  IO.println s!"  RandomForest iris 訓練準確率 = {rfAcc}"

  -- 1. 線性迴歸：y = 2x + 1 + 雜訊（種子固定，可重現）
  let mut rng := Lib.Rng.setSeed 42
  let mut X : Array (Array Float) := #[]
  let mut y : Array Float := #[]
  for i in [0:20] do
    let x := i.toFloat
    let (b1, rng1) := Lib.Rng.nextBounded rng 1000
    let (b2, rng2) := Lib.Rng.nextBounded rng1 1000
    rng := rng2
    let noise := b1.toFloat / 1000 + b2.toFloat / 1000 - 1
    X := X.push #[x]
    y := y.push (2 * x + 1 + noise)
  let model ← run (LinearRegression.fit X y)
  let pred ← run (model.predict X)
  let r2 ← run (r2Score y pred)
  IO.println "── 線性迴歸（y = 2x + 1 + 雜訊）"
  IO.println s!"  coef = {model.coef[0]!}, intercept = {model.intercept}, R² = {r2}"

  -- 2. 兩群 2D 資料：kNN 與決策樹分類
  let Xc : Array (Array Float) := #[
    #[0.0, 0.0], #[0.5, 0.2], #[0.2, 0.6], #[0.8, 0.4],
    #[4.0, 4.0], #[4.5, 4.2], #[4.2, 4.6], #[3.8, 3.9], #[4.4, 3.7]]
  let yc : Array Nat := #[0, 0, 0, 0, 1, 1, 1, 1, 1]
  IO.println "── kNN（k=3）與決策樹"
  let knn ← run (KNeighborsClassifier.fit { k := 3 } Xc yc)
  let tree ← run (DecisionTreeClassifier.fit { maxDepth := 3 } Xc yc)
  let testPts : Array (Array Float) := #[#[1.5, 1.5], #[3.0, 3.0]]
  let kPred ← run (knn.predictAll testPts)
  let tPred ← run (tree.predictAll testPts)
  IO.println s!"  測試點 [1.5,1.5] 與 [3.0,3.0]：kNN 預測 = {kPred}，決策樹預測 = {tPred}"

  -- 3. 羅吉斯迴歸：線性可分的二元分類
  let Xl : Array (Array Float) := #[
    #[0.0, 1.0], #[1.0, 0.0], #[0.0, 2.0], #[1.0, 1.0],
    #[3.0, 4.0], #[4.0, 3.0], #[3.0, 3.0], #[4.0, 4.0]]
  let yl : Array Nat := #[0, 0, 0, 0, 1, 1, 1, 1]
  IO.println "── 羅吉斯迴歸"
  let lg ← run (LogisticRegression.fit Xl yl 0.5 2000)
  let lPred ← run (lg.predict Xl)
  let acc ← run (accuracyScore yl lPred)
  IO.println s!"  訓練集預測 = {lPred}，accuracy = {acc}"

  -- 4. k-means 分群（只使用特徵，不使用標籤）
  IO.println "── k-means（k=2）"
  let res ← run (kMeans Xc 2 50 1)
  IO.println s!"  分群標籤 = {res.labels}，inertia = {res.inertia}，迭代 {res.nIter} 次"

  -- 5. 標準化與資料切分
  IO.println "── StandardScaler 與 train_test_split"
  let Xt ← run (RStat.StandardScaler.fitTransform Xc)
  let (Xtr, Xte, ytr, yte) ← run (trainTestSplit Xc yc 0.33 7)
  let col0 := Xt.map (·[0]!)
  let m := col0.foldl (· + ·) 0 / col0.size.toFloat
  IO.println s!"  標準化後第 0 特徵的均值 = {m}（應接近 0）"
  IO.println s!"  train_test_split：訓練 {Xtr.size} 筆（y = {ytr}），測試 {Xte.size} 筆（y = {yte}）"
