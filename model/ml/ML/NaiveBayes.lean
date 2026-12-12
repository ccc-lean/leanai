import Lib
import ML.Tree

namespace ML

/-! ## 高斯單純貝氏，等同 sklearn 的 `naive_bayes.GaussianNB`
（各類各特徵估常態 mean/var，預測取對數後驗最大的類別） -/

/-- 訓練後的單純貝氏模型。 -/
structure NBModel where
  classes : Array Nat
  priors : Array Float
  mean : Array (Array Float)   -- 類別 × 特徵
  var : Array (Array Float)    -- 類別 × 特徵（母體變異數 + 平滑）
deriving Inhabited, Repr

structure GaussianNB where
  varSmoothing : Float := 1e-9
deriving Inhabited, Repr

namespace GaussianNB

/-- 擬合：各類各特徵的均值與母體變異數（加 `varSmoothing` × 最大變異數的平滑項）。 -/
def fit (clf : GaussianNB) (X : Array (Array Float)) (y : Array Nat) :
    Except String NBModel := do
  if X.size == 0 then throw "GaussianNB.fit: 沒有樣本"
  unless X.size == y.size do
    throw s!"GaussianNB.fit: X 與 y 長度不符（{X.size} 與 {y.size}）"
  let p := X[0]!.size
  unless X.all (fun row => row.size == p) do
    throw "GaussianNB.fit: 各列特徵數不一致"
  -- 類別集合（依出現順序）
  let classes := y.foldl (fun acc c => if acc.contains c then acc else acc.push c) #[]
  let nC := classes.size
  let nf := X.size.toFloat
  -- 各類的樣本數
  let counts := classes.map fun c => (y.filter (· == c)).size
  -- 各類各特徵的均值
  let means := (Array.range nC).map fun ci =>
    let c := classes[ci]!
    (Array.range p).map fun j =>
      (X.zip y).foldl (fun acc q => if q.2 == c then acc + q.1[j]! else acc) 0.0 /
        counts[ci]!.toFloat
  -- 各類各特徵的母體變異數
  let vars := (Array.range nC).map fun ci =>
    let c := classes[ci]!
    let m := means[ci]!
    (Array.range p).map fun j =>
      (X.zip y).foldl (fun acc q =>
        if q.2 == c then let d := q.1[j]! - m[j]!; acc + d * d else acc) 0.0 /
        counts[ci]!.toFloat
  -- 平滑：varSmoothing × 各特徵最大變異數
  let maxVar := (Array.range p).foldl (fun acc j =>
    (Array.range nC).foldl (fun acc2 ci => max acc2 vars[ci]![j]!) acc) 0.0
  let eps := clf.varSmoothing * maxVar
  let varsS := vars.map (fun row => row.map (· + eps))
  let priors := counts.map (fun c => c.toFloat / nf)
  return { classes := classes, priors := priors, mean := means, var := varsS }

end GaussianNB

namespace NBModel

/-- 單筆預測：對數後驗最大的類別。 -/
def predict (model : NBModel) (x : Array Float) : Except String Nat := do
  unless x.size == model.mean[0]!.size do
    throw "GaussianNB.predict: 特徵數不符"
  let nC := model.classes.size
  let logp := (Array.range nC).map fun ci =>
    Float.log model.priors[ci]! +
      (Array.range x.size).foldl (fun acc j =>
        let m := model.mean[ci]![j]!
        let v := model.var[ci]![j]!
        acc - 0.5 * Float.log (2 * 3.141592653589793 * v) - (x[j]! - m) ^ 2 / (2 * v)) 0.0
  let best := (Array.range nC).foldl (fun acc ci =>
    if logp[ci]! > logp[acc]! then ci else acc) 0
  return model.classes[best]!

/-- 單筆預測的機率（softmax 後驗）。 -/
def predictProba (model : NBModel) (x : Array Float) : Except String (Array Float) := do
  let nC := model.classes.size
  let logp := (Array.range nC).map fun ci =>
    Float.log model.priors[ci]! +
      (Array.range x.size).foldl (fun acc j =>
        let m := model.mean[ci]![j]!
        let v := model.var[ci]![j]!
        acc - 0.5 * Float.log (2 * 3.141592653589793 * v) - (x[j]! - m) ^ 2 / (2 * v)) 0.0
  let mx := logp.foldl max (logp[0]!)
  let ws := logp.map (fun l => Float.exp (l - mx))
  let tot := ws.foldl (· + ·) 0
  return ws.map (· / tot)

/-- 多筆預測。 -/
def predictAll (model : NBModel) (X : Array (Array Float)) :
    Except String (Array Nat) :=
  (Array.range X.size).mapM (fun i => model.predict X[i]!)

/-- 準確率（等同 `accuracyScore(yTrue, predictAll model X)`）。 -/
def score (model : NBModel) (X : Array (Array Float)) (yTrue : Array Nat) :
    Except String Float := do
  let pred ← model.predictAll X
  let ok := (Array.range X.size).filter (fun i => pred[i]! == yTrue[i]!)
  return ok.size.toFloat / X.size.toFloat

end NBModel

end ML
