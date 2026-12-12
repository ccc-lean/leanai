import RStat

namespace ML

/-! ## 主成分分析（包裝 `RStat.prcomp`，對齊 sklearn 的 `decomposition.PCA`） -/

/-- PCA 模型，對應 sklearn `PCA` 擬合後的屬性
（`components` 的列為主成分，與 sklearn 的 `components_` 同向）。 -/
structure PCAModel where
  mean : Array Float                  -- 各特徵均值（per-feature centering）
  components : Array (Array Float)    -- 主成分（nComponents × nFeatures，列 = 主成分）
  explainedVariance : Array Float     -- 各主成分的變異數（特徵值）
  explainedVarianceRatio : Array Float -- 解釋變異比例
  nComponents : Nat

namespace PCAModel

/-- 以 `RStat.prcomp` 擬合 PCA（中心化；數值核心在 rstat 的 `eigSym`）。
    `nComponents = 0` 表示保留全部主成分。 -/
def fit (X : Array (Array Float)) (nComponents : Nat := 0) :
    Except String PCAModel := do
  if X.size == 0 then throw "PCA.fit: 沒有樣本"
  let p := X[0]!.size
  unless X.all (fun row => row.size == p) do
    throw "PCA.fit: 各列特徵數不一致"
  let k := if nComponents == 0 then p else nComponents
  unless k ≤ p do
    throw s!"PCA.fit: nComponents（{nComponents}）不可超過特徵數 {p}"
  let pca ← RStat.prcomp X
  let totVar := pca.sdev.foldl (fun acc s => acc + s * s) 0
  let ratio := if totVar > 0 then pca.sdev.map (fun s => s * s / totVar)
               else (Array.range p).map (fun _ => 0)
  return {
    mean := pca.center
    components := (Array.range k).map fun i =>
      (Array.range p).map fun j => pca.loadings[j]![i]!
    explainedVariance := (pca.sdev.take k).map (fun s => s * s)
    explainedVarianceRatio := ratio.take k
    nComponents := k }

/-- 將資料投影到主成分空間：`(x − mean) · componentsᵀ`。 -/
def transform (model : PCAModel) (X : Array (Array Float)) :
    Except String (Array (Array Float)) := do
  unless X.all (fun row => row.size == model.mean.size) do
    throw "PCA.transform: 特徵數不符"
  return X.map fun row =>
    model.components.map fun comp =>
      (Array.range comp.size).foldl (fun acc j =>
        acc + (row[j]! - model.mean[j]!) * comp[j]!) 0

/-- 將主成分分數投影回原特徵空間：`scores · components + mean`。 -/
def inverseTransform (model : PCAModel) (Z : Array (Array Float)) :
    Except String (Array (Array Float)) := do
  unless Z.all (fun row => row.size == model.nComponents) do
    throw "PCA.inverseTransform: 主成分維度不符"
  let p := model.mean.size
  return Z.map fun row =>
    (Array.range p).map fun j =>
      model.mean[j]! +
        (Array.range model.nComponents).foldl (fun acc i =>
          acc + row[i]! * model.components[i]![j]!) 0

end PCAModel

/-- 建立已中心化投影的便利函數：先 `fit` 再 `transform`。 -/
def pcaFitTransform (X : Array (Array Float)) (nComponents : Nat := 0) :
    Except String (Array (Array Float)) := do
  let m ← PCAModel.fit X nComponents
  m.transform X

end ML
