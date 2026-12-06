import Tensor

namespace ML

/-- 線性迴歸模型，等同 sklearn 的 `LinearRegression`（含截距）。 -/
structure LinearRegression where
  coef : Array Float
  intercept : Float

namespace LinearRegression

/-- 以正規方程擬合 `y = X · coef + intercept`；`ridge > 0` 時為 Ridge 迴歸
（截距不正規化）。 -/
def fit (X : Array (Array Float)) (y : Array Float) (ridge : Float := 0) :
    Except String LinearRegression := do
  if X.size == 0 then throw "LinearRegression.fit: 沒有樣本"
  unless X.size == y.size do
    throw s!"LinearRegression.fit: X 與 y 長度不符（{X.size} 與 {y.size}）"
  let p := X[0]!.size
  unless X.all (fun row => row.size == p) do
    throw "LinearRegression.fit: 各列特徵數不一致"
  -- 設計矩陣：每列前加 1（截距欄）
  let d := p + 1
  -- XᵀX
  let xtx : Array (Array Float) := (Array.range d).map fun i =>
    (Array.range d).map fun j =>
      X.foldl (fun acc row =>
        let vi : Float := if i == 0 then 1 else row[i - 1]!
        let vj : Float := if j == 0 then 1 else row[j - 1]!
        acc + vi * vj) (0 : Float)
  -- Xᵀy
  let xty : Array Float := (Array.range d).map fun i =>
    (Array.range X.size).foldl (fun acc k =>
      let vi : Float := if i == 0 then 1 else X[k]![i - 1]!
      acc + vi * y[k]!) (0 : Float)
  -- 加上 ridge（截距欄不懲罰）
  let xtxR := (Array.range d).map fun i =>
    if i == 0 then xtx[i]!
    else xtx[i]!.set! i (xtx[i]![i]! + ridge)
  -- 解正規方程組：用 tensor 的線性求解（含部分軸選主元的高斯消去）
  let aND ← Tensor.NDArray.ofList2D (xtxR.toList.map (·.toList))
  let wND ← Tensor.NDArray.solve aND (Tensor.NDArray.ofList xty.toList)
  let w := wND.data
  return { coef := w.drop 1, intercept := w[0]! }

/-- 預測多筆資料。 -/
def predict (model : LinearRegression) (X : Array (Array Float)) :
    Except String (Array Float) := do
  unless X.all (fun row => row.size == model.coef.size) do
    throw "LinearRegression.predict: 特徵數不符"
  return X.map fun row =>
    let lin := (row.zip model.coef).foldl (fun acc q => acc + q.1 * q.2) 0
    model.intercept + lin

end LinearRegression

/-- Ridge 迴歸模型，等同 sklearn 的 `linear_model.Ridge`
（L2 正規化線性迴歸，截距不正規化）。 -/
structure Ridge where
  coef : Array Float
  intercept : Float

namespace Ridge

/-- 以正規方程擬合 `y = X · coef + intercept`，懲罰項 `alpha · ‖coef‖²`
（內部重用 `LinearRegression.fit` 的正規方程 + ridge 項）。 -/
def fit (X : Array (Array Float)) (y : Array Float) (alpha : Float := 1.0) :
    Except String Ridge := do
  let m ← LinearRegression.fit X y alpha
  return { coef := m.coef, intercept := m.intercept }

/-- 預測多筆資料。 -/
def predict (model : Ridge) (X : Array (Array Float)) :
    Except String (Array Float) :=
  LinearRegression.predict { coef := model.coef, intercept := model.intercept } X

end Ridge

/-- Lasso 迴歸模型，等同 sklearn 的 `linear_model.Lasso`
（L1 正規化線性迴歸，以座標下降 + soft-threshold 求解，截距不正規化）。 -/
structure Lasso where
  coef : Array Float
  intercept : Float
  nIter : Nat

namespace Lasso

/-- 以座標下降（soft-thresholding）擬合
    `min (1/(2n))‖y − Xw − b‖² + alpha·‖w‖₁`。
    先對 X 與 y 中心化（截距不在懲罰項內，同 sklearn 的 `fit_intercept=True`），
    中心化後以座標下降解 `w`，截距由 `b = ȳ − w·x̄` 回推。 -/
def fit (X : Array (Array Float)) (y : Array Float) (alpha : Float := 1.0)
    (maxIter : Nat := 1000) (tol : Float := 1e-4) : Except String Lasso := do
  if X.size == 0 then throw "Lasso.fit: 沒有樣本"
  unless X.size == y.size do
    throw s!"Lasso.fit: X 與 y 長度不符（{X.size} 與 {y.size}）"
  let p := X[0]!.size
  unless X.all (fun row => row.size == p) do
    throw "Lasso.fit: 各列特徵數不一致"
  let n := X.size.toFloat
  -- 中心化
  let xMean : Array Float := (Array.range p).map fun j =>
    X.foldl (fun acc row => acc + row[j]!) 0 / n
  let yMean := y.foldl (· + ·) 0 / n
  let Xc := X.map fun row => (Array.range p).map fun j => row[j]! - xMean[j]!
  let yc := y.map (· - yMean)
  -- 座標下降：r = yc − Xc·w
  let mut w : Array Float := Array.replicate p 0
  let mut r : Array Float := yc
  let mut it := 0
  for _ in [0:maxIter] do
    it := it + 1
    let mut maxDelta : Float := 0
    for j in [0:p] do
      -- ρ = (1/n) Σ xᵢⱼ (rᵢ + xᵢⱼ wⱼ)、z = (1/n) Σ xᵢⱼ²
      let (rho, z) := (Xc.zip r).foldl (fun acc q =>
        let xj := q.1[j]!
        (acc.1 + xj * (q.2 + xj * w[j]!), acc.2 + xj * xj)) (0, 0)
      let rhoN := rho / n
      let zN := z / n
      -- soft-threshold：wⱼ = S(ρ, alpha) / z
      let wjNew :=
        if zN == 0 then 0
        else if rhoN > alpha then (rhoN - alpha) / zN
        else if rhoN < -alpha then (rhoN + alpha) / zN
        else 0
      let dw := wjNew - w[j]!
      if dw != 0 then
        maxDelta := max maxDelta (Float.abs dw)
        w := w.set! j wjNew
        r := (Xc.zip r).map fun q =>
          q.2 - q.1[j]! * dw
    if maxDelta < tol then break
  return { coef := w, nIter := it,
           intercept := yMean - (w.zip xMean).foldl (fun acc q => acc + q.1 * q.2) 0 }

/-- 預測多筆資料。 -/
def predict (model : Lasso) (X : Array (Array Float)) :
    Except String (Array Float) := do
  unless X.all (fun row => row.size == model.coef.size) do
    throw "Lasso.predict: 特徵數不符"
  return X.map fun row =>
    let lin := (row.zip model.coef).foldl (fun acc q => acc + q.1 * q.2) 0
    model.intercept + lin

end Lasso

/-- 羅吉斯迴歸模型（二元分類，標籤 0/1），等同 sklearn 的 `LogisticRegression`。 -/
structure LogisticRegression where
  coef : Array Float
  intercept : Float
  nIter : Nat

namespace LogisticRegression

/-- sigmoid 函數。 -/
def sigmoid (z : Float) : Float := 1 / (1 + Float.exp (-z))

/-- 以全批次梯度下降擬合二元羅吉斯迴歸。 -/
def fit (X : Array (Array Float)) (y : Array Nat)
    (learningRate : Float := 0.1) (maxIter : Nat := 1000) :
    Except String LogisticRegression := do
  if X.size == 0 then throw "LogisticRegression.fit: 沒有樣本"
  unless X.size == y.size do
    throw s!"LogisticRegression.fit: X 與 y 長度不符（{X.size} 與 {y.size}）"
  let p := X[0]!.size
  unless X.all (fun row => row.size == p) do
    throw "LogisticRegression.fit: 各列特徵數不一致"
  unless y.all (fun v => v ≤ 1) do
    throw "LogisticRegression.fit: 標籤必須是 0 或 1"
  let n := X.size.toFloat
  let mut w : Array Float := Array.replicate p 0
  let mut b : Float := 0
  let mut it := 0
  for _ in [0:maxIter] do
    it := it + 1
    -- 各特徵的梯度
    let gradW : Array Float := (Array.range p).map fun j =>
      (X.zip y).foldl (fun acc q =>
        let (row, yi) := q
        let z := (row.zip w).foldl (fun s r => s + r.1 * r.2) 0 + b
        acc + (sigmoid z - yi.toFloat) * row[j]!) 0 / n
    let gradB := (X.zip y).foldl (fun acc q =>
      let (row, yi) := q
      let z := (row.zip w).foldl (fun s r => s + r.1 * r.2) 0 + b
      acc + (sigmoid z - yi.toFloat)) 0 / n
    w := (w.zip gradW).map fun q => q.1 - learningRate * q.2
    b := b - learningRate * gradB
  return { coef := w, intercept := b, nIter := it }

/-- 預測屬於類別 1 的機率，等同 sklearn 的 `predict_proba`。 -/
def predictProba (model : LogisticRegression) (X : Array (Array Float)) :
    Except String (Array Float) := do
  unless X.all (fun row => row.size == model.coef.size) do
    throw "LogisticRegression.predictProba: 特徵數不符"
  return X.map fun row =>
    let z := (row.zip model.coef).foldl (fun acc q => acc + q.1 * q.2) model.intercept
    sigmoid z

/-- 預測類別標籤（機率 ≥ 0.5 為 1）。 -/
def predict (model : LogisticRegression) (X : Array (Array Float)) :
    Except String (Array Nat) := do
  let probs ← model.predictProba X
  return probs.map fun p => if p ≥ 0.5 then 1 else 0

end LogisticRegression

end ML
