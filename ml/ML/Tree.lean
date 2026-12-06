import ML.Metrics

namespace ML

/-- 決策樹的節點：葉子存多數類別標籤，內部節點存特徵編號與分割門檻。 -/
inductive TreeNode where
  | leaf (label : Nat)
  | split (feature : Nat) (threshold : Float) (left : TreeNode) (right : TreeNode)
  deriving Nonempty, Inhabited

/-- 決策樹分類器，等同 sklearn 的 `DecisionTreeClassifier`（CART、Gini 不純度）。 -/
structure DecisionTreeClassifier where
  maxDepth : Nat := 5
  minSamplesSplit : Nat := 2

/-- 擬合後的決策樹模型。 -/
structure TreeModel where
  root : TreeNode
  nFeatures : Nat
deriving Inhabited

namespace DecisionTreeClassifier

/-- 標籤的多數（平手時取較小的標籤）。 -/
def majorityLabel (y : Array Nat) : Nat :=
  if y.size == 0 then 0
  else
    let maxLabel := y.foldl max 0
    let votes : Array Nat := (Array.range (maxLabel + 1)).map fun c =>
      y.foldl (fun acc v => if v == c then acc + 1 else acc) 0
    argmax votes

/-- Gini 不純度。 -/
def gini (y : Array Nat) : Float :=
  if y.size == 0 then 0
  else
    let maxLabel := y.foldl max 0
    let n := y.size.toFloat
    let g := (Array.range (maxLabel + 1)).foldl (fun acc c =>
      let cnt := y.foldl (fun a v => if v == c then a + 1 else a) 0
      let p := cnt.toFloat / n
      acc + p * p) 0
    1 - g

/-- 依特徵 `j` 的門檻 `t` 把樣本分成左（≤ t）、右（> t）兩半。 -/
def partition (X : Array (Array Float)) (y : Array Nat) (j : Nat) (t : Float) :
    Array (Array Float) × Array Nat × Array (Array Float) × Array Nat :=
  (Array.zip X y).foldl (fun acc q =>
    let (xl, yl, xr, yr) := acc
    let (row, lab) := q
    if row[j]! ≤ t then (xl.push row, yl.push lab, xr, yr)
    else (xl, yl, xr.push row, yr.push lab))
    ((#[] : Array (Array Float)), (#[] : Array Nat),
     (#[] : Array (Array Float)), (#[] : Array Nat))

/-- 在所有特徵與候選門檻（相鄰排序值的中點）中找 Gini 加權最小的分割。 -/
def bestSplit (X : Array (Array Float)) (y : Array Nat) :
    Option (Nat × Float) := Id.run do
  let p := X[0]!.size
  let n := y.size.toFloat
  let base := gini y
  let mut best : Option (Nat × Float) := none
  let mut bestScore := base
  for j in [0:p] do
    let vals := ((X.map (·[j]!)).qsort (· < ·))
    -- 只取相異值的中點
    let mut cands : Array Float := #[]
    for i in [1:vals.size] do
      if vals[i]! > vals[i - 1]! then
        cands := cands.push ((vals[i]! + vals[i - 1]!) / 2)
    for t in cands do
      let (_, yl, _, yr) := partition X y j t
      if yl.size > 0 && yr.size > 0 then
        let score := (yl.size.toFloat * gini yl + yr.size.toFloat * gini yr) / n
        if score < bestScore then
          bestScore := score
          best := some (j, t)
  return best

/-- 遞迴建樹。 -/
partial def build (X : Array (Array Float)) (y : Array Nat)
    (maxDepth : Nat) (minSamplesSplit : Nat) (depth : Nat) : TreeNode :=
  if depth ≥ maxDepth || y.size < minSamplesSplit || gini y == 0 then
    .leaf (majorityLabel y)
  else
    match bestSplit X y with
    | none => .leaf (majorityLabel y)
    | some (j, t) =>
      let (xl, yl, xr, yr) := partition X y j t
      .split j t
        (build xl yl maxDepth minSamplesSplit (depth + 1))
        (build xr yr maxDepth minSamplesSplit (depth + 1))

/-- 擬合決策樹。 -/
def fit (clf : DecisionTreeClassifier) (X : Array (Array Float)) (y : Array Nat) :
    Except String TreeModel := do
  if X.size == 0 then throw "DecisionTreeClassifier.fit: 沒有樣本"
  unless X.size == y.size do
    throw s!"DecisionTreeClassifier.fit: X 與 y 長度不符（{X.size} 與 {y.size}）"
  let p := X[0]!.size
  unless X.all (fun row => row.size == p) do
    throw "DecisionTreeClassifier.fit: 各列特徵數不一致"
  let root := build X y clf.maxDepth clf.minSamplesSplit 0
  return { root, nFeatures := p }

end DecisionTreeClassifier

namespace TreeModel

/-- 預測單筆資料。 -/
def predict (model : TreeModel) (x : Array Float) : Except String Nat := do
  unless x.size == model.nFeatures do
    throw s!"TreeModel.predict: 特徵數不符（需要 {model.nFeatures}，得到 {x.size}）"
  let rec walk : TreeNode → Except String Nat
    | .leaf lab => pure lab
    | .split j t left right =>
      if x[j]! ≤ t then walk left else walk right
  walk model.root

/-- 預測多筆資料。 -/
def predictAll (model : TreeModel) (X : Array (Array Float)) :
    Except String (Array Nat) :=
  X.mapM model.predict

end TreeModel

end ML
