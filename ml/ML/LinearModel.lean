namespace ML

/-- 以高斯消去法（含部分軸選）解線性方程組 `a · x = b`。 -/
def solveLinearSystem (a : Array (Array Float)) (b : Array Float) :
    Except String (Array Float) := do
  let n := a.size
  unless n > 0 && a.all (fun row => row.size == n) do
    throw "solveLinearSystem: a 必須是方陣"
  unless b.size == n do
    throw s!"solveLinearSystem: b 長度應為 {n}，但得到 {b.size}"
  -- 增廣矩陣
  let mut m : Array (Array Float) := (Array.range n).map fun i => a[i]!.push b[i]!
  for col in [0:n] do
    -- 選軸：找絕對值最大的主元
    let mut piv := col
    for r in [col + 1:n] do
      if Float.abs m[r]![col]! > Float.abs m[piv]![col]! then piv := r
    unless Float.abs m[piv]![col]! > 1e-12 do
      throw "solveLinearSystem: 矩陣為奇異（無唯一解）"
    let tmp := m[col]!
    m := m.set! col m[piv]!
    m := m.set! piv tmp
    -- 前向消去
    for r in [col + 1:n] do
      let f := m[r]![col]! / m[col]![col]!
      m := m.set! r ((m[r]!.zip m[col]!).map fun q => q.1 - f * q.2)
  -- 回代
  let mut x : Array Float := Array.replicate n 0
  for i in [0:n] do
    let i := n - 1 - i
    let s := (Array.range (n - 1 - i)).foldl
      (fun acc j => acc - m[i]![i + 1 + j]! * x[i + 1 + j]!) m[i]![n]!
    x := x.set! i (s / m[i]![i]!)
  return x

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
  let w ← solveLinearSystem xtxR xty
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
