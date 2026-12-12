import ML.Metrics

namespace ML

/-- k 最近鄰分類器，等同 sklearn 的 `KNeighborsClassifier`。 -/
structure KNeighborsClassifier where
  k : Nat := 5

/-- 擬合後的 kNN 模型（只保存訓練資料）。 -/
structure KNNModel where
  k : Nat
  X : Array (Array Float)
  y : Array Nat

namespace KNeighborsClassifier

/-- 記錄訓練資料。 -/
def fit (clf : KNeighborsClassifier) (X : Array (Array Float)) (y : Array Nat) :
    Except String KNNModel := do
  if X.size == 0 then throw "KNeighborsClassifier.fit: 沒有樣本"
  unless X.size == y.size do
    throw s!"KNeighborsClassifier.fit: X 與 y 長度不符（{X.size} 與 {y.size}）"
  unless X.all (fun row => row.size == X[0]!.size) do
    throw "KNeighborsClassifier.fit: 各列特徵數不一致"
  unless clf.k ≥ 1 && clf.k ≤ X.size do
    throw s!"KNeighborsClassifier.fit: k 必須在 1..{X.size}，但得到 {clf.k}"
  return { k := clf.k, X, y }

end KNeighborsClassifier

namespace KNNModel

/-- 歐氏距離。 -/
def dist (u v : Array Float) : Except String Float := do
  unless u.size == v.size do
    throw "dist: 維度不符"
  return Float.sqrt ((u.zip v).foldl (fun acc q =>
    let d := q.1 - q.2
    acc + d * d) 0)

/-- 預測單筆資料：取 k 個最近鄰，以多數決分類（平手時取較小的標籤）。 -/
def predict (model : KNNModel) (x : Array Float) : Except String Nat := do
  let ds : Array Float ← (Array.range model.X.size).mapM fun i => dist model.X[i]! x
  let order := (Array.range model.X.size).qsort fun i j =>
    ds[i]! < ds[j]! || (ds[i]! == ds[j]! && model.y[i]! < model.y[j]!)
  let nearest := order.take model.k
  let maxLabel := nearest.foldl (fun acc i => max acc model.y[i]!) 0
  let votes : Array Nat := (Array.range (maxLabel + 1)).map fun c =>
    nearest.foldl (fun acc i => if model.y[i]! == c then acc + 1 else acc) 0
  return argmax votes

/-- 預測多筆資料。 -/
def predictAll (model : KNNModel) (X : Array (Array Float)) :
    Except String (Array Nat) := do
  unless X.all (fun row => row.size == model.X[0]!.size) do
    throw "KNNModel.predictAll: 特徵數不符"
  X.mapM model.predict

end KNNModel

end ML
