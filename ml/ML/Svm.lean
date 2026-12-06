import Lib

namespace ML

/-! ## 線性支援向量機，等同 sklearn 的 `svm.LinearSVC`
（hinge loss + 次梯度下降；二元以 ±1 標籤訓練，多元用 one-vs-rest） -/

/-- 線性 SVM 的二元模型（決策函數 w·x + b）。 -/
structure SvmBinary where
  w : Array Float
  b : Float
deriving Inhabited, Repr

structure LinearSVC where
  c : Float := 1.0          -- 正規化強度的倒數（越大越寬鬆）
  learningRate : Float := 0.01
  maxIter : Nat := 1000
  seed : UInt64 := 42
deriving Inhabited, Repr

namespace LinearSVC

/-- 二元 hinge loss 次梯度下降（Pegasos 風格；標籤 y 為 ±1）。 -/
def fitBinary (clf : LinearSVC) (X : Array (Array Float)) (ypm : Array Int) :
    Except String SvmBinary := do
  if X.size == 0 then throw "LinearSVC.fitBinary: 沒有樣本"
  unless X.size == ypm.size do
    throw s!"LinearSVC.fitBinary: X 與 y 長度不符"
  let p := X[0]!.size
  unless X.all (fun row => row.size == p) do
    throw "LinearSVC.fitBinary: 各列特徵數不一致"
  let lam := 1 / (clf.c * X.size.toFloat)   -- 對應 sklearn 的 C 語意
  let mut rng := Lib.Rng.setSeed clf.seed
  let mut w : Array Float := Array.replicate p 0.0
  let mut b := 0.0
  let mut t : Nat := 0
  for _ in [0:clf.maxIter] do
    -- 每輪以洗牌順序走訪（決定性）
    let (perm, r0) := Lib.Rng.shuffledIndicesWith rng X.size
    rng := r0
    for i in perm do
      t := t + 1
      -- Pegasos 全域步數衰減學習率
      let lr := clf.learningRate / (1 + clf.learningRate * lam * t.toFloat)
      let margin := (Array.range p).foldl (fun acc j =>
        acc + w[j]! * X[i]![j]!) 0.0 + b
      let yi : Float := if ypm[i]! > 0 then 1.0 else -1.0
      if yi * margin < 1.0 then
        w := (Array.range p).map (fun j =>
          (1.0 - lr * lam) * w[j]! + lr * clf.c * yi * X[i]![j]!)
        b := b + lr * clf.c * yi
      else
        w := w.map (fun v => (1.0 - lr * lam) * v)
  return { w := w, b := b }

/-- 決策函數值 w·x + b。 -/
def decisionBinary (m : SvmBinary) (x : Array Float) : Except String Float := do
  unless x.size == m.w.size do
    throw "LinearSVC.decisionBinary: 特徵數不符"
  return (Array.range x.size).foldl (fun acc j => acc + m.w[j]! * x[j]!) 0.0 + m.b

end LinearSVC

/-- 訓練後的多類線性 SVM（one-vs-rest）。 -/
structure SvmModel where
  classes : Array Nat
  models : Array SvmBinary
deriving Inhabited, Repr

namespace SvmModel

/-- 擬合多類線性 SVM（one-vs-rest）。 -/
def fit (clf : LinearSVC) (X : Array (Array Float)) (y : Array Nat) :
    Except String SvmModel := do
  if X.size == 0 then throw "LinearSVC.fit: 沒有樣本"
  unless X.size == y.size do
    throw s!"LinearSVC.fit: X 與 y 長度不符"
  let classes := y.foldl (fun acc c => if acc.contains c then acc else acc.push c) #[]
  let models ← (Array.range classes.size).mapM (fun ci =>
    let c := classes[ci]!
    let ypm := y.map (fun v => if v == c then (1 : Int) else (-1 : Int))
    LinearSVC.fitBinary clf X ypm)
  return { classes := classes, models := models }

/-- 決策函數值（各類一個）。 -/
def decisionFunction (model : SvmModel) (x : Array Float) :
    Except String (Array Float) :=
  (Array.range model.models.size).mapM (fun ci =>
    LinearSVC.decisionBinary model.models[ci]! x)

/-- 預測：決策值最大的類別。 -/
def predict (model : SvmModel) (x : Array Float) : Except String Nat := do
  let dv ← model.decisionFunction x
  let best := (Array.range dv.size).foldl (fun acc ci =>
    if dv[ci]! > dv[acc]! then ci else acc) 0
  return model.classes[best]!

/-- 多筆預測。 -/
def predictAll (model : SvmModel) (X : Array (Array Float)) :
    Except String (Array Nat) :=
  (Array.range X.size).mapM (fun i => model.predict X[i]!)

/-- 準確率。 -/
def score (model : SvmModel) (X : Array (Array Float)) (yTrue : Array Nat) :
    Except String Float := do
  let pred ← model.predictAll X
  let ok := (Array.range X.size).filter (fun i => pred[i]! == yTrue[i]!)
  return ok.size.toFloat / X.size.toFloat

end SvmModel

end ML
