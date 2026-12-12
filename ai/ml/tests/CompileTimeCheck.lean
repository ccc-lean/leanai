import ML
import Lib.Test

/-! ai/ml 測試的編譯期版本（roadmap7 #13 遷移示範）。

    從同目錄 `Check.lean`（執行期 40 項）挑純函數檢查遷移至此：
    編譯通過即測試通過，不需執行檔。訓練量大的項目
    （RandomForest 100 棵、gridSearch、LinearSVC iris 等）
    留在執行期測試，避免拖慢編譯——取捨標準見 Lib.Test 文件。
    執行：`lake env lean ai/ml/tests/CompileTimeCheck.lean`
    （需 ML 與 Lib.Test olean 在 LEAN_PATH）。 -/

open ML Data Lib.Test

def closeTo (a b : Float) : Bool := Float.abs (a - b) < 1e-6

deriving instance Repr for KMeansResult

instance : BEq KMeansResult where
  beq a b :=
    a.labels == b.labels && a.nIter == b.nIter && a.inertia == b.inertia &&
    (a.centroids.zip b.centroids).all (fun q => q.1 == q.2)

def X0 : Array (Array Float) := (Array.range 5).map fun i => #[i.toFloat]
def y0 : Array Float := #[1, 3, 5, 7, 9]
def Xl : Array (Array Float) := #[
  #[0.0, 1.0], #[1.0, 0.0], #[0.0, 2.0], #[1.0, 1.0],
  #[3.0, 4.0], #[4.0, 3.0], #[3.0, 3.0], #[4.0, 4.0]]
def yl : Array Nat := #[0, 0, 0, 0, 1, 1, 1, 1]
def Xc : Array (Array Float) := #[
  #[0.0, 0.0], #[0.5, 0.2], #[0.2, 0.6], #[0.8, 0.4],
  #[4.0, 4.0], #[4.5, 4.2], #[4.2, 4.6], #[3.8, 3.9], #[4.4, 3.7]]
def yc : Array Nat := #[0, 0, 0, 0, 1, 1, 1, 1, 1]

#test "NDArray.solve [[2,1],[1,3]]·x=[3,5] = [0.8, 1.4]"
  (expectOk (Tensor.NDArray.solve
      ((Tensor.NDArray.ofList2D [[2.0, 1.0], [1.0, 3.0]]).toOption.get!)
      (Tensor.NDArray.ofList [3.0, 5.0]))
    fun x => expectTrue (x.data.size == 2 && closeTo x.data[0]! 0.8 && closeTo x.data[1]! 1.4))

#test "LinearRegression 還原 y = 2x + 1"
  (expectOk (LinearRegression.fit X0 y0)
    fun m => expectTrue (m.coef.size == 1 && closeTo m.coef[0]! 2 && closeTo m.intercept 1))

#test "Ridge 係數收縮（λ=10 時 < 2；λ=0.01 時 ≈ 2）"
  (expectOk (LinearRegression.fit X0 y0 10) fun mR =>
    expectOk (LinearRegression.fit X0 y0 0.01) fun mS =>
      expectTrue (mR.coef[0]! < 2 && Float.abs (mS.coef[0]! - 2) < 0.01))

#test "LogisticRegression 可分資料 accuracy = 1"
  (expectOk (LogisticRegression.fit Xl yl 0.5 2000) fun lg =>
    expectOk (lg.predict Xl) fun p =>
      expectOk (accuracyScore yl p) fun acc => expectApprox acc 1)

#test "KNeighborsClassifier 預測 [1.5,1.5]→0、[3.0,3.0]→1"
  (expectOk (KNeighborsClassifier.fit { k := 3 } Xc yc) fun knn =>
    expectOk (knn.predictAll #[#[1.5, 1.5], #[3.0, 3.0]]) fun p => expectEq p #[0, 1])

#test "DecisionTreeClassifier 訓練準確率 = 1"
  (expectOk (DecisionTreeClassifier.fit { maxDepth := 3 } Xc yc) fun tree =>
    expectOk (tree.predictAll Xc) fun p =>
      expectOk (accuracyScore yc p) fun acc => expectApprox acc 1)

#test "kMeans 分群與真實分組一致"
  (expectOk (kMeans Xc 2 50 1) fun res =>
    let lab := res.labels
    expectTrue (lab[0]! == lab[1]! && lab[1]! == lab[2]! && lab[2]! == lab[3]! &&
      lab[4]! == lab[8]! && lab[0]! != lab[4]!))

#test "kMeans 相同種子結果可重現"
  (expectOk (kMeans Xc 2 50 1) fun r1 =>
    expectOk (kMeans Xc 2 50 1) fun r2 => expectBeq r2 r1)

#test "confusionMatrix 與 precision/recall/F1"
  (expectOk (confusionMatrix #[0, 0, 1, 1] #[0, 1, 1, 1] 2) fun cm =>
    expectTrue (cm[0]! == #[1, 1] && cm[1]! == #[0, 2] &&
      closeTo (precisionAt cm 0) 1 && closeTo (recallAt cm 0) 0.5 &&
      closeTo (f1At cm 0) (2.0 / 3.0) && closeTo (f1At cm 1) (4.0 / 5.0)))

#test "StandardScaler 轉換後均值 ≈ 0、標準差 ≈ 1"
  (expectOk (RStat.StandardScaler.fitTransform Xc) fun Xt =>
    let col0 := Xt.map (·[0]!)
    let mu := col0.foldl (· + ·) 0 / col0.size.toFloat
    let ss := col0.foldl (fun acc v => acc + (v - mu) * (v - mu)) 0 / (col0.size - 1).toFloat
    expectTrue (closeTo mu 0 && closeTo (Float.sqrt ss) 1))

#test "MinMaxScaler 轉換後極值為 0 與 1"
  (expectOk (RStat.MinMaxScaler.fit Xc) fun mm =>
    expectOk (mm.transform Xc) fun Xmm =>
      let col1 := Xmm.map (·[0]!)
      expectTrue (closeTo (col1.foldl min 0) 0 && closeTo (col1.foldl max 0) 1))

#test "trainTestSplit 數量正確且可重現"
  (expectOk (trainTestSplit Xc yc 0.33 7) fun (Xtr, Xte, ytr, yte) =>
    expectOk (trainTestSplit Xc yc 0.33 7) fun (Xtr2, Xte2, ytr2, yte2) =>
      expectTrue (Xtr.size + Xte.size == Xc.size && ytr.size == Xtr.size &&
        yte.size == Xte.size && Xtr == Xtr2 && Xte == Xte2 && ytr == ytr2 && yte == yte2))

#test "loadIris 150 筆 × 4 特徵、每類 50 筆"
  (let iris := Data.Datasets.loadIris
   expectTrue (iris.X.size == 150 && iris.featureNames.size == 4 &&
     (iris.y.filter (fun c => c == 0)).size == 50 &&
     (iris.y.filter (fun c => c == 1)).size == 50 &&
     (iris.y.filter (fun c => c == 2)).size == 50))

#test "iris setosa sepal_length 均值 = 5.006"
  (let iris := Data.Datasets.loadIris
   let mean := ((Array.range 50).map (fun i => iris.X[i]![0]!)).foldl (· + ·) 0 / 50
   expectApprox mean 5.006)

#test "loadWine 178 筆、各類 59/71/48"
  (let wine := Data.Datasets.loadWine
   expectTrue (wine.X.size == 178 && (wine.y.filter (fun c => c == 0)).size == 59 &&
     (wine.y.filter (fun c => c == 1)).size == 71 &&
     (wine.y.filter (fun c => c == 2)).size == 48))

#test "loadDiabetes 442 筆 × 10 特徵、y 均值 ≈ 152.13"
  (let diab := Data.Datasets.loadDiabetes
   let yMean := diab.yReg.foldl (· + ·) 0 / diab.yReg.size.toFloat
   expectTrue (diab.X.size == 442 && diab.featureNames.size == 10 &&
     closeTo yMean 152.13348416289594))

#test "makeBlobs 同種子可重現"
  (let b1 := Data.Datasets.makeBlobs 20 2 3 0.5
   let b2 := Data.Datasets.makeBlobs 20 2 3 0.5
   expectTrue (b1.X == b2.X && b1.y == b2.y))

#test "kNN 在 iris 切分集準確率 ≥ 0.9"
  (let iris := Data.Datasets.loadIris
   expectOk (trainTestSplit iris.X iris.y 0.3 7) fun (Xtr, Xte, ytr, yte) =>
     expectOk (KNeighborsClassifier.fit { k := 3 } Xtr ytr) fun knn =>
       expectOk (knn.predictAll Xte) fun p =>
         expectOk (accuracyScore yte p) fun acc =>
           expectTrue (acc ≥ 0.9) s!"accuracy {acc} < 0.9")

#test "GaussianNB iris 訓練準確率 = 0.96"
  (let iris := Data.Datasets.loadIris
   expectOk (GaussianNB.fit {} iris.X iris.y) fun nb =>
     expectOk (nb.score iris.X iris.y) fun acc => expectApprox acc 0.96)

#testCases "polyFeatures degree=2" [
  ("含偏誤", expectOk (polyFeatures #[#[2.0, 3.0]] 2 true)
    fun p => expectEq p #[#[1.0, 2.0, 3.0, 4.0, 6.0, 9.0]]),
  ("不含偏誤", expectOk (polyFeatures #[#[2.0, 3.0]] 2 false)
    fun p => expectEq p #[#[2.0, 3.0, 4.0, 6.0, 9.0]])
]

#test "Lasso 還原 y = 2x + 1（α=0.0001）"
  (expectOk (Lasso.fit X0 y0 0.0001) fun la =>
    expectTrue (Float.abs (la.coef[0]! - 2) < 1e-3 &&
      Float.abs (la.intercept - 1) < 1e-3))

#test "PCA iris 第一主成分解釋變異比例 ≈ 0.9246"
  (let iris := Data.Datasets.loadIris
   expectOk (PCAModel.fit iris.X 2) fun pca =>
     expectTrue (pca.nComponents == 2 &&
       Float.abs (pca.explainedVarianceRatio[0]! - 0.9246) < 1e-3 &&
       Float.abs (pca.explainedVarianceRatio.foldl (· + ·) 0 - 0.9777) < 1e-3))

#test "meanAbsoluteError = 0.5"
  (expectOk (meanAbsoluteError #[0, 1] #[0.5, 0.5]) fun mae => expectApprox mae 0.5)

#test "classificationReport 含各類指標與 macro avg"
  (expectOk (classificationReport #[0, 0, 1, 1, 2, 2] #[0, 1, 1, 1, 2, 0]) fun report =>
    expectTrue (report.contains "precision" && report.contains "macro avg" &&
      (report.splitOn "\n").length ≥ 8))

#test "crossValScore kNN(k=1) 可分資料 3 折全為 1"
  (expectOk (crossValScore
      (fun X y => (KNeighborsClassifier.fit { k := 1 } X y).map (·.toClassifier)) Xc yc 3)
    fun cv => expectTrue (cv.size == 3 && cv.all (fun s => closeTo s 1)))

#test "stratifiedKFoldIndices 每折皆含兩類"
  (expectOk (stratifiedKFoldIndices yc 3 0) fun folds =>
    expectTrue (folds.all fun f =>
      let zs := f.foldl (fun acc i => acc + (if yc[i]! == 0 then 1 else 0)) 0
      zs > 0 && zs < f.size))

#testSummary
