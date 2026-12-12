import ML

open ML Data

/-- 印出 PASS/FAIL 並計數失敗數。 -/
def check (name : String) (ok : Bool) : IO Bool := do
  IO.println s!"{if ok then "PASS" else "FAIL"}  {name}"
  return ok

def closeTo (a b : Float) : Bool := Float.abs (a - b) < 1e-6

/-- KMeansResult 的相等比較（浮點數直接比較，僅供測試用）。 -/
instance : BEq KMeansResult where
  beq a b :=
    a.labels == b.labels && a.nIter == b.nIter && a.inertia == b.inertia &&
    (a.centroids.zip b.centroids).all (fun q => q.1 == q.2)

/-- 執行 `Except String α`，失敗時拋出例外。 -/
def run {α : Type} (e : Except String α) : IO α :=
  match e with
  | .ok v => pure v
  | .error s => throw (IO.userError s)

def main : IO Unit := do
  let mut results : Array Bool := #[]

  -- 線性方程組（用 tensor 的解線性系統）：[[2,1],[1,3]] x = [3,5] 的解為 [0.8, 1.4]
  let xSol ← run (Tensor.NDArray.solve
    ((Tensor.NDArray.ofList2D [[2.0, 1.0], [1.0, 3.0]]).toOption.get!)
    (Tensor.NDArray.ofList [3.0, 5.0]))
  results := results.push (← check "NDArray.solve [[2,1],[1,3]]·x=[3,5] = [0.8, 1.4]"
    (xSol.data.size == 2 && closeTo xSol.data[0]! 0.8 && closeTo xSol.data[1]! 1.4))

  -- 線性迴歸：y = 2x + 1（無雜訊）應還原 coef=2、intercept=1
  let X0 : Array (Array Float) := (Array.range 5).map fun i => #[i.toFloat]
  let y0 : Array Float := #[1, 3, 5, 7, 9]
  let m ← run (LinearRegression.fit X0 y0)
  results := results.push (← check "LinearRegression 還原 y = 2x + 1"
    (m.coef.size == 1 && closeTo m.coef[0]! 2 && closeTo m.intercept 1))

  -- Ridge：λ 越大係數越縮小；λ 很小時接近無正規化的解
  let mR ← run (LinearRegression.fit X0 y0 10)
  let mS ← run (LinearRegression.fit X0 y0 0.01)
  results := results.push (← check "Ridge 係數收縮（λ=10 時 < 2；λ=0.01 時 ≈ 2）"
    (mR.coef[0]! < 2 && Float.abs (mS.coef[0]! - 2) < 0.01))

  -- 羅吉斯迴歸：線性可分資料訓練準確率應為 1
  let Xl : Array (Array Float) := #[
    #[0.0, 1.0], #[1.0, 0.0], #[0.0, 2.0], #[1.0, 1.0],
    #[3.0, 4.0], #[4.0, 3.0], #[3.0, 3.0], #[4.0, 4.0]]
  let yl : Array Nat := #[0, 0, 0, 0, 1, 1, 1, 1]
  let lg ← run (LogisticRegression.fit Xl yl 0.5 2000)
  let lPred ← run (lg.predict Xl)
  let lAcc ← run (accuracyScore yl lPred)
  results := results.push (← check "LogisticRegression 可分資料 accuracy = 1" (closeTo lAcc 1))

  -- kNN：測試點應分別落在兩群
  let Xc : Array (Array Float) := #[
    #[0.0, 0.0], #[0.5, 0.2], #[0.2, 0.6], #[0.8, 0.4],
    #[4.0, 4.0], #[4.5, 4.2], #[4.2, 4.6], #[3.8, 3.9], #[4.4, 3.7]]
  let yc : Array Nat := #[0, 0, 0, 0, 1, 1, 1, 1, 1]
  let knn ← run (KNeighborsClassifier.fit { k := 3 } Xc yc)
  let kPred ← run (knn.predictAll #[#[1.5, 1.5], #[3.0, 3.0]])
  results := results.push (← check "KNeighborsClassifier 預測 [1.5,1.5]→0、[3.0,3.0]→1"
    (kPred == #[0, 1]))

  -- 決策樹：完美可分資料，樹應以 x0 門檻分割且訓練準確率為 1
  let tree ← run (DecisionTreeClassifier.fit { maxDepth := 3 } Xc yc)
  let tPred ← run (tree.predictAll Xc)
  let tAcc ← run (accuracyScore yc tPred)
  results := results.push (← check "DecisionTreeClassifier 訓練準確率 = 1" (closeTo tAcc 1))

  -- k-means：兩群應被分開（前 4 筆同群、後 5 筆同群、兩群不同）
  let res ← run (kMeans Xc 2 50 1)
  let lab := res.labels
  results := results.push (← check "kMeans 分群與真實分組一致"
    (lab[0]! == lab[1]! && lab[1]! == lab[2]! && lab[2]! == lab[3]! &&
     lab[4]! == lab[8]! && lab[0]! != lab[4]!))

  -- k-means：相同種子應可重現
  let res2 ← run (kMeans Xc 2 50 1)
  results := results.push (← check "kMeans 相同種子結果可重現" (res2 == res))

  -- 混淆矩陣與 F1
  let cm ← run (confusionMatrix #[0, 0, 1, 1] #[0, 1, 1, 1] 2)
  let cmOk := cm[0]! == #[1, 1] && cm[1]! == #[0, 2]
  let f1c0 := f1At cm 0
  let f1c1 := f1At cm 1
  results := results.push (← check "confusionMatrix 與 precision/recall/F1"
    (cmOk && closeTo (precisionAt cm 0) 1 && closeTo (recallAt cm 0) 0.5 &&
     closeTo f1c0 (2.0 / 3.0) && closeTo f1c1 (4.0 / 5.0)))

  -- StandardScaler：轉換後均值 0、標準差 1
  let Xt ← run (RStat.StandardScaler.fitTransform Xc)
  let col0 := Xt.map (·[0]!)
  let mu := col0.foldl (· + ·) 0 / col0.size.toFloat
  let ss := col0.foldl (fun acc v => acc + (v - mu) * (v - mu)) 0 / (col0.size - 1).toFloat
  results := results.push (← check "StandardScaler 轉換後均值 ≈ 0、標準差 ≈ 1"
    (closeTo mu 0 && closeTo (Float.sqrt ss) 1))

  -- MinMaxScaler：轉換後落在 [0, 1] 且極值正確
  let mm ← run (RStat.MinMaxScaler.fit Xc)
  let Xmm ← run (mm.transform Xc)
  let col1 := Xmm.map (·[0]!)
  results := results.push (← check "MinMaxScaler 轉換後極值為 0 與 1"
    (closeTo (col1.foldl min 0) 0 && closeTo (col1.foldl max 0) 1))

  -- train_test_split：切分數量正確且同種子可重現
  let (Xtr, Xte, ytr, yte) ← run (trainTestSplit Xc yc 0.33 7)
  let (Xtr2, Xte2, ytr2, yte2) ← run (trainTestSplit Xc yc 0.33 7)
  results := results.push (← check "trainTestSplit 數量正確且可重現"
    (Xtr.size + Xte.size == Xc.size && ytr.size == Xtr.size && yte.size == Xte.size &&
     Xtr == Xtr2 && Xte == Xte2 && ytr == ytr2 && yte == yte2))

  -- 資料集（roadmap4 第一階段）
  let iris := Data.Datasets.loadIris
  results := results.push (← check "loadIris 150 筆 × 4 特徵、每類 50 筆"
    (iris.X.size == 150 && iris.featureNames.size == 4 &&
     (iris.y.filter (fun c => c == 0)).size == 50 && (iris.y.filter (fun c => c == 1)).size == 50 &&
     (iris.y.filter (fun c => c == 2)).size == 50))
  -- 已知統計量：setosa sepal_length 均值 = 5.006
  let setosaMean := ((Array.range 50).map (fun i => iris.X[i]![0]!)).foldl (· + ·) 0 / 50
  results := results.push (← check "iris setosa sepal_length 均值 = 5.006" (closeTo setosaMean 5.006))
  let wine := Data.Datasets.loadWine
  results := results.push (← check "loadWine 178 筆、各類 59/71/48"
    (wine.X.size == 178 && (wine.y.filter (fun c => c == 0)).size == 59 &&
     (wine.y.filter (fun c => c == 1)).size == 71 && (wine.y.filter (fun c => c == 2)).size == 48))
  let diab := Data.Datasets.loadDiabetes
  let yMean := diab.yReg.foldl (· + ·) 0 / diab.yReg.size.toFloat
  results := results.push (← check "loadDiabetes 442 筆 × 10 特徵、y 均值 ≈ 152.13"
    (diab.X.size == 442 && diab.featureNames.size == 10 && closeTo yMean 152.13348416289594))
  -- 合成資料可重現
  let blobs1 := Data.Datasets.makeBlobs 20 2 3 0.5
  let blobs2 := Data.Datasets.makeBlobs 20 2 3 0.5
  results := results.push (← check "makeBlobs 同種子可重現"
    (blobs1.X == blobs2.X && blobs1.y == blobs2.y))
  -- 訓練基準：kNN 在 iris 的 70/30 切分準確率 ≥ 0.9
  let (Xtr, Xte, ytr, yte) ← run (trainTestSplit iris.X iris.y 0.3 7)
  let knnIris ← run (KNeighborsClassifier.fit { k := 3 } Xtr ytr)
  let irisPred ← run (knnIris.predictAll Xte)
  let irisAcc ← run (accuracyScore yte irisPred)
  results := results.push (← check s!"kNN 在 iris 切分集準確率 ≥ 0.9（實得 {irisAcc}）"
    (irisAcc ≥ 0.9))
  -- 訓練基準：LinearRegression 在 diabetes 全資料 R² ≈ 0.5（0.4–0.6）
  let diabReg ← run (LinearRegression.fit diab.X diab.yReg)
  let diabPred ← run (diabReg.predict diab.X)
  let diabR2 ← run (r2Score diab.yReg diabPred)
  results := results.push (← check s!"LinearRegression 在 diabetes R² ≈ 0.5（實得 {diabR2}）"
    (diabR2 > 0.4 && diabR2 < 0.6))
  -- 經典分類器（roadmap4 第二階段）
  let nbIris ← run (GaussianNB.fit {} iris.X iris.y)
  let nbAcc ← run (nbIris.score iris.X iris.y)
  results := results.push (← check s!"GaussianNB iris 訓練準確率 = 0.96（實得 {nbAcc}）"
    (closeTo nbAcc 0.96))
  let svmSep ← run (SvmModel.fit { c := 10.0, maxIter := 2000 } Xl yl)
  let svmSepAcc ← run (svmSep.score Xl yl)
  results := results.push (← check "LinearSVC 線性可分資料準確率 = 1" (closeTo svmSepAcc 1))
  let svmIris ← run (SvmModel.fit { c := 5.0, maxIter := 2000 } iris.X iris.y)
  let svmIrisAcc ← run (svmIris.score iris.X iris.y)
  results := results.push (← check s!"LinearSVC iris 訓練準確率 ≥ 0.95（實得 {svmIrisAcc}）"
    (svmIrisAcc ≥ 0.95))
  let rfAll ← run (RandomForestClassifier.fit { nTrees := 50 } iris.X iris.y)
  let rfAllAcc ← run (rfAll.score iris.X iris.y)
  results := results.push (← check s!"RandomForest iris 訓練準確率 = 1.0（實得 {rfAllAcc}）"
    (closeTo rfAllAcc 1.0))
  let rfSplit ← run (RandomForestClassifier.fit { nTrees := 100, maxDepth := 10 } Xtr ytr)
  let rfSplitAcc ← run (rfSplit.score Xte yte)
  results := results.push (← check s!"RandomForest iris 測試準確率 ≥ 0.85（實得 {rfSplitAcc}）"
    (rfSplitAcc ≥ 0.85))
  -- 經典迴歸與前處理（roadmap4 第三階段）
  -- PolynomialFeatures：degree 2、含偏誤 → [1, x0, x1, x0², x0x1, x1²]
  let poly ← run (polyFeatures #[#[2.0, 3.0]] 2 true)
  results := results.push (← check "polyFeatures degree=2 特徵順序對齊 sklearn"
    (poly == #[#[1.0, 2.0, 3.0, 4.0, 6.0, 9.0]]))
  let polyNb ← run (polyFeatures #[#[2.0, 3.0]] 2 false)
  results := results.push (← check "polyFeatures includeBias=false 不含偏誤項"
    (polyNb == #[#[2.0, 3.0, 4.0, 6.0, 9.0]]))
  -- Ridge 獨立模型：λ 大時係數收縮、λ 小時接近最小平方法
  let rBig ← run (Ridge.fit X0 y0 10)
  let rSmall ← run (Ridge.fit X0 y0 0.01)
  results := results.push (← check "Ridge.fit 係數收縮（α=10 < 2；α=0.01 ≈ 2）"
    (rBig.coef[0]! < 2 && Float.abs (rSmall.coef[0]! - 2) < 0.01))
  -- Lasso：無雜訊直線應還原斜率；含雜訊特徵係數應為 0；α 極大時全為 0
  let laLine ← run (Lasso.fit X0 y0 0.0001)
  results := results.push (← check "Lasso 還原 y = 2x + 1（α=0.0001）"
    (Float.abs (laLine.coef[0]! - 2) < 1e-3 && Float.abs (laLine.intercept - 1) < 1e-3))
  let Xsp : Array (Array Float) :=
    #[#[1.0, 0.3], #[2.0, -0.2], #[3.0, 0.5], #[4.0, -0.4], #[5.0, 0.1]]
  let ysp : Array Float := #[2.1, 4.0, 5.9, 8.2, 10.1]  -- ≈ 2x + 0
  let laSparse ← run (Lasso.fit Xsp ysp 0.1)
  results := results.push (← check "Lasso 特徵選擇：雜訊特徵係數 = 0、x0 係數 ≈ 2"
    (laSparse.coef[1]! == 0 && Float.abs (laSparse.coef[0]! - 2) < 0.1))
  let laZero ← run (Lasso.fit Xsp ysp 100)
  results := results.push (← check "Lasso α 極大時係數全為 0、截距 = mean(y)"
    (laZero.coef.all (fun c => c == 0) && closeTo laZero.intercept (30.3 / 5)))
  -- PCA：iris 第一主成分解釋變異比例 ≈ 0.9246
  let pcaIris ← run (PCAModel.fit iris.X 2)
  results := results.push (← check "PCA iris 第一主成分解釋變異比例 ≈ 0.9246"
    (pcaIris.nComponents == 2 && Float.abs (pcaIris.explainedVarianceRatio[0]! - 0.9246) < 1e-3 &&
     Float.abs (pcaIris.explainedVarianceRatio.foldl (· + ·) 0 - 0.9777) < 1e-3))
  -- PCA：全主成分 transform + inverseTransform 應還原原資料
  let pcaFull ← run (PCAModel.fit iris.X 0)
  let Z ← run (pcaFull.transform iris.X)
  let Xrec ← run (pcaFull.inverseTransform Z)
  let recErr := (iris.X.zip Xrec).foldl (fun acc q =>
    (q.1.zip q.2).foldl (fun s t => max s (Float.abs (t.1 - t.2))) acc) 0
  results := results.push (← check s!"PCA 全主成分重建誤差 < 1e-4（實得 {recErr}）"
    (recErr < 1e-4))
  -- KMeans.predict：對訓練資料的分派應與 fit 的 labels 一致
  let kPredAll := res.predictAll Xc
  results := results.push (← check "KMeans.predictAll 對訓練資料與 labels 一致"
    (kPredAll == res.labels))
  -- 模型選擇與評估（roadmap4 第四階段）
  -- MAE：|0-0.5| + |1-0.5| / 2 = 0.5
  let mae ← run (meanAbsoluteError #[0, 1] #[0.5, 0.5])
  results := results.push (← check "meanAbsoluteError = 0.5" (closeTo mae 0.5))
  -- classificationReport：3 類混淆矩陣的文字報表（含每類指標與 macro avg）
  let report ← run (classificationReport #[0, 0, 1, 1, 2, 2] #[0, 1, 1, 1, 2, 0])
  let repOk := report.contains "precision" && report.contains "macro avg" &&
    (report.splitOn "\n").length ≥ 8
  results := results.push (← check "classificationReport 含各類指標與 macro avg"
    repOk)
  -- 交叉驗證：kNN 在可分資料上每折分數應為 1；分層與否皆然
  let cvKnn ← run (crossValScore (fun X y => (KNeighborsClassifier.fit { k := 1 } X y).map (·.toClassifier)) Xc yc 3)
  results := results.push (← check s!"crossValScore kNN(k=1) 可分資料 3 折全為 1（實得 {cvKnn}）"
    (cvKnn.size == 3 && cvKnn.all (fun s => closeTo s 1)))
  -- 分層 K 折：每折應含兩個類別
  let sFolds ← run (stratifiedKFoldIndices yc 3 0)
  let foldHasBoth (f : Array Nat) : Bool :=
    let zs := f.foldl (fun acc i => acc + (if yc[i]! == 0 then 1 else 0)) 0
    zs > 0 && zs < f.size
  results := results.push (← check "stratifiedKFoldIndices 每折皆含兩類"
    (sFolds.all foldHasBoth))
  -- 迴歸版交叉驗證：10 點 y = 2x + 1 無雜訊，LinearRegression 每折 R² ≈ 1
  let X0r : Array (Array Float) := (Array.range 10).map fun i => #[i.toFloat]
  let y0r : Array Float := (Array.range 10).map fun i => 2 * i.toFloat + 1
  let cvReg ← run (crossValScoreReg (fun X y => (LinearRegression.fit X y).map (·.toRegressor)) X0r y0r 3)
  results := results.push (← check s!"crossValScoreReg LinearRegression 3 折 R² 全為 1（實得 {cvReg}）"
    (cvReg.size == 3 && cvReg.all (fun s => closeTo s 1)))
  -- 網格搜尋（分類）：kNN 的 k=1..5 應選出可分資料上表現最佳的候選
  let knnCands := (Array.range 5).map fun i =>
    (s!"k={i + 1}", fun (X : Array (Array Float)) (y : Array Nat) =>
      (KNeighborsClassifier.fit { k := i + 1 } X y).map (·.toClassifier))
  let gs ← run (gridSearch knnCands Xc yc 3 0)
  results := results.push (← check s!"gridSearch 選出最佳 kNN（best = {gs.bestParams}，分數 {gs.bestScore}）"
    (gs.meanScores.size == 5 && gs.bestScore ≥ (gs.meanScores.foldl max 0) - 1e-12 &&
     gs.bestIdx < 5 && gs.bestParams == s!"k={gs.bestIdx + 1}"))
  -- 網格搜尋（迴歸）：Ridge 的 α=0.001 應優於過大的 α
  let ridgeCands := #[0.001, 10.0, 1000.0].map fun a =>
    (s!"alpha={a}", fun (X : Array (Array Float)) (y : Array Float) =>
      (Ridge.fit X y a).map (·.toRegressor))
  let gsReg ← run (gridSearchReg ridgeCands X0r y0r 3 0)
  results := results.push (← check s!"gridSearchReg 選出最佳 Ridge（best = {gsReg.bestParams}，分數 {gsReg.bestScore}）"
    (gsReg.bestIdx == 0 && gsReg.bestScore > 0.9))
  let failed := results.filter (fun ok => !ok) |>.size
  IO.println s!"共 {results.size} 項，失敗 {failed} 項"
  if failed > 0 then throw (IO.userError "有測試失敗")
