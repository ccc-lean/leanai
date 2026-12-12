import ML.Metrics
import ML.LinearModel
import ML.Neighbors
import ML.Tree
import ML.NaiveBayes
import ML.Svm
import ML.Forest
import Lib

namespace ML

/-! ## 模型介面與模型選擇（對齊 sklearn 的 model_selection） -/

/-- 已訓練分類器的共用介面（函數值模型物件）：
    把各模型的 `predictAll` 包起來，讓 `crossValScore`/`gridSearch` 能對所有分類模型運作。 -/
structure Classifier where
  predictAll : Array (Array Float) → Except String (Array Nat)

namespace Classifier

/-- 分類評分：準確率，等同 sklearn 的 `clf.score(X, y)`。 -/
def score (c : Classifier) (X : Array (Array Float)) (y : Array Nat) :
    Except String Float := do
  accuracyScore y (← c.predictAll X)

end Classifier

/-- 已訓練迴歸器的共用介面（函數值模型物件）。 -/
structure Regressor where
  predictAll : Array (Array Float) → Except String (Array Float)

namespace Regressor

/-- 迴歸評分：R²，等同 sklearn 的 `reg.score(X, y)`。 -/
def score (r : Regressor) (X : Array (Array Float)) (y : Array Float) :
    Except String Float := do
  r2Score y (← r.predictAll X)

end Regressor

/-! ### 各模型 → 介面的包裝 -/

def KNNModel.toClassifier (m : KNNModel) : Classifier := { predictAll := m.predictAll }

def TreeModel.toClassifier (m : TreeModel) : Classifier := { predictAll := m.predictAll }

def NBModel.toClassifier (m : NBModel) : Classifier := { predictAll := m.predictAll }

def SvmModel.toClassifier (m : SvmModel) : Classifier := { predictAll := m.predictAll }

def ForestModel.toClassifier (m : ForestModel) : Classifier := { predictAll := m.predictAll }

def LinearRegression.toRegressor (m : LinearRegression) : Regressor :=
  { predictAll := fun X => m.predict X }

def Ridge.toRegressor (m : Ridge) : Regressor :=
  { predictAll := fun X => m.predict X }

def Lasso.toRegressor (m : Lasso) : Regressor :=
  { predictAll := fun X => m.predict X }

/-! ### K 折分割 -/

/-- K 折分割：以種子洗牌後切成 k 個約略等大的索引折（每折當一次測試集）。
    對應 sklearn 的 `KFold(shuffle=True, random_state=seed)`。 -/
def kFoldIndices (n k : Nat) (seed : Nat := 0) :
    Except String (Array (Array Nat)) := do
  unless k ≥ 2 do throw "kFoldIndices: k 必須 ≥ 2"
  unless n ≥ k do throw s!"kFoldIndices: 樣本數 {n} 不可少於折數 {k}"
  let (perm, _) := Lib.Rng.shuffledIndicesWith (Lib.Rng.setSeed (UInt64.ofNat seed)) n
  let base := n / k
  let rem := n % k
  let folds : Array (Array Nat) := Id.run do
    let mut out : Array (Array Nat) := #[]
    let mut start := 0
    for i in [0:k] do
      let size := base + (if i < rem then 1 else 0)
      out := out.push (perm.extract start (start + size))
      start := start + size
    return out
  return folds

/-- 單一折的訓練索引 = 全體索引去掉該折的測試索引。 -/
def trainIdxOf (n : Nat) (testIdx : Array Nat) : Array Nat := Id.run do
  let mut mask : Array Bool := Array.replicate n false
  for i in testIdx do
    mask := mask.set! i true
  return (Array.range n).filter (fun i => !mask[i]!)

/-- 分層 K 折分割：各類別洗牌後輪流發牌到 k 折，讓每折的類別比例相近。
    對應 sklearn 的 `StratifiedKFold(n_splits=k, shuffle=True, random_state=seed)`。 -/
def stratifiedKFoldIndices (y : Array Nat) (k : Nat) (seed : Nat := 0) :
    Except String (Array (Array Nat)) := do
  unless k ≥ 2 do throw "stratifiedKFoldIndices: k 必須 ≥ 2"
  unless y.size ≥ k do throw s!"stratifiedKFoldIndices: 樣本數 {y.size} 不可少於折數 {k}"
  let (perm, _) := Lib.Rng.shuffledIndicesWith (Lib.Rng.setSeed (UInt64.ofNat seed)) y.size
  -- 各類別的洗牌後索引
  let maxLab := y.foldl max 0
  let perClass := (Array.range (maxLab + 1)).map fun c =>
    perm.filter (fun i => y[i]! == c)
  -- 輪流發牌：各類別第 m 個樣本進第 m mod k 折
  let folds : Array (Array Nat) := Id.run do
    let mut out : Array (Array Nat) := Array.replicate k #[]
    for idxs in perClass do
      for (i, pos) in (idxs.zip (Array.range idxs.size)) do
        let f := pos % k
        out := out.set! f (out[f]!.push i)
    return out
  unless folds.all (fun f => f.size > 0) do
    throw "stratifiedKFoldIndices: 有類別樣本太少，無法分出非空折"
  return folds

/-! ### 交叉驗證 -/

/-- K 折交叉驗證（分類版，評分為準確率），等同 sklearn 的 `cross_val_score`：
    `fitClf` 接收訓練資料、回傳包裝成 `Classifier` 的模型；回傳每折的分數。 -/
def crossValScore (fitClf : Array (Array Float) → Array Nat → Except String Classifier)
    (X : Array (Array Float)) (y : Array Nat) (k : Nat := 5)
    (stratified : Bool := false) (seed : Nat := 0) :
    Except String (Array Float) := do
  unless X.size == y.size do
    throw s!"crossValScore: X 與 y 長度不符（{X.size} 與 {y.size}）"
  let folds ← if stratified then stratifiedKFoldIndices y k seed
              else kFoldIndices X.size k seed
  folds.mapM fun testIdx => do
    let trainIdx := trainIdxOf X.size testIdx
    let clf ← fitClf (trainIdx.map (X[·]!)) (trainIdx.map (y[·]!))
    clf.score (testIdx.map (X[·]!)) (testIdx.map (y[·]!))

/-- K 折交叉驗證（迴歸版，評分為 R²），等同
    `cross_val_score(reg, X, y, scoring="r2")`。 -/
def crossValScoreReg (fitReg : Array (Array Float) → Array Float → Except String Regressor)
    (X : Array (Array Float)) (y : Array Float) (k : Nat := 5) (seed : Nat := 0) :
    Except String (Array Float) := do
  unless X.size == y.size do
    throw s!"crossValScoreReg: X 與 y 長度不符（{X.size} 與 {y.size}）"
  let folds ← kFoldIndices X.size k seed
  folds.mapM fun testIdx => do
    let trainIdx := trainIdxOf X.size testIdx
    let reg ← fitReg (trainIdx.map (X[·]!)) (trainIdx.map (y[·]!))
    reg.score (testIdx.map (X[·]!)) (testIdx.map (y[·]!))

/-- 交叉驗證分數的平均值。 -/
def cvMean (scores : Array Float) : Float :=
  if scores.size == 0 then 0
  else scores.foldl (· + ·) 0 / scores.size.toFloat

/-! ### 網格搜尋 -/

/-- 網格搜尋結果：最佳候選的索引／名稱、最佳平均分數，以及所有候選的平均分數。 -/
structure GridSearchResult where
  bestIdx : Nat
  bestParams : String
  bestScore : Float
  meanScores : Array Float
  allScores : Array (Array Float)

/-- 網格搜尋（分類版）：每個候選是「名稱 + fit 閉函數」，全部共用同一組 K 折分割，
    回傳平均準確率最高的候選，等同 sklearn 的 `GridSearchCV`（`refit=False`）。 -/
def gridSearch (candidates : Array (String × (Array (Array Float) → Array Nat → Except String Classifier)))
    (X : Array (Array Float)) (y : Array Nat) (k : Nat := 5) (seed : Nat := 0) :
    Except String GridSearchResult := do
  unless X.size == y.size do
    throw s!"gridSearch: X 與 y 長度不符（{X.size} 與 {y.size}）"
  unless candidates.size > 0 do throw "gridSearch: 沒有候選參數"
  let folds ← stratifiedKFoldIndices y k seed
  let allScores ← candidates.mapM fun (_, fitClf) => do
    folds.mapM fun testIdx => do
      let trainIdx := trainIdxOf X.size testIdx
      let clf ← fitClf (trainIdx.map (X[·]!)) (trainIdx.map (y[·]!))
      clf.score (testIdx.map (X[·]!)) (testIdx.map (y[·]!))
  let meanScores := allScores.map cvMean
  let bestIdx := (Array.range meanScores.size).foldl (fun acc i =>
    if meanScores[i]! > meanScores[acc]! then i else acc) 0
  return { bestIdx, bestParams := candidates[bestIdx]!.1,
           bestScore := meanScores[bestIdx]!, meanScores, allScores }

/-- 網格搜尋（迴歸版，評分為 R²）。 -/
def gridSearchReg (candidates : Array (String × (Array (Array Float) → Array Float → Except String Regressor)))
    (X : Array (Array Float)) (y : Array Float) (k : Nat := 5) (seed : Nat := 0) :
    Except String GridSearchResult := do
  unless X.size == y.size do
    throw s!"gridSearchReg: X 與 y 長度不符（{X.size} 與 {y.size}）"
  unless candidates.size > 0 do throw "gridSearchReg: 沒有候選參數"
  let folds ← kFoldIndices X.size k seed
  let allScores ← candidates.mapM fun (_, fitReg) => do
    folds.mapM fun testIdx => do
      let trainIdx := trainIdxOf X.size testIdx
      let reg ← fitReg (trainIdx.map (X[·]!)) (trainIdx.map (y[·]!))
      reg.score (testIdx.map (X[·]!)) (testIdx.map (y[·]!))
  let meanScores := allScores.map cvMean
  let bestIdx := (Array.range meanScores.size).foldl (fun acc i =>
    if meanScores[i]! > meanScores[acc]! then i else acc) 0
  return { bestIdx, bestParams := candidates[bestIdx]!.1,
           bestScore := meanScores[bestIdx]!, meanScores, allScores }

end ML
