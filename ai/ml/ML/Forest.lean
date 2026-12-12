import Lib
import ML.Tree

namespace ML

/-! ## 隨機森林，等同 sklearn 的 `ensemble.RandomForestClassifier`
（決策樹 bagging：每棵樹用 bootstrap 抽樣 + 特徵子隨機訓練，預測取多數決） -/

structure RandomForestClassifier where
  nTrees : Nat := 100
  maxDepth : Nat := 8
  minSamplesSplit : Nat := 2
  maxFeatures : Nat := 0   -- 0 = auto（sqrt(特徵數)）
  seed : UInt64 := 42
deriving Inhabited, Repr

/-- 森林模型：每棵樹配上它使用的特徵索引。 -/
structure ForestModel where
  trees : Array (Array Nat × TreeModel)
  classes : Array Nat
deriving Inhabited

namespace RandomForestClassifier

/-- 決定每棵樹使用的特徵數（auto = sqrt(p)，至少 1）。 -/
def featCount (clf : RandomForestClassifier) (p : Nat) : Nat :=
  if clf.maxFeatures == 0 then max 1 (Float.sqrt p.toFloat).round.toUInt64.toNat
  else min p clf.maxFeatures

/-- 擬合隨機森林。 -/
def fit (clf : RandomForestClassifier) (X : Array (Array Float)) (y : Array Nat) :
    Except String ForestModel := do
  if X.size == 0 then throw "RandomForestClassifier.fit: 沒有樣本"
  unless X.size == y.size do
    throw s!"RandomForestClassifier.fit: X 與 y 長度不符"
  let n := X.size
  let p := X[0]!.size
  unless X.all (fun row => row.size == p) do
    throw "RandomForestClassifier.fit: 各列特徵數不一致"
  let classes := y.foldl (fun acc c => if acc.contains c then acc else acc.push c) #[]
  let nf := clf.featCount p
  let mut rng := Lib.Rng.setSeed clf.seed
  let treeClf : DecisionTreeClassifier := { maxDepth := clf.maxDepth, minSamplesSplit := clf.minSamplesSplit }
  let mut trees : Array (Array Nat × TreeModel) := #[]
  for _ in [0:clf.nTrees] do
    -- bootstrap 抽樣（可放回）
    let mut idx : Array Nat := #[]
    for _ in [0:n] do
      let (k, r1) := Lib.Rng.nextBounded rng n
      idx := idx.push k
      rng := r1
    -- 特徵子隨機（洗牌後取前 nf 個）
    let (perm, r2) := Lib.Rng.shuffledIndicesWith rng p
    rng := r2
    let featIdx := perm.take nf
    -- 投影資料
    let Xb := idx.map (fun i => featIdx.map (fun j => X[i]![j]!))
    let yb := idx.map (fun i => y[i]!)
    let tree ← treeClf.fit Xb yb
    trees := trees.push (featIdx, tree)
  return { trees := trees, classes := classes }

end RandomForestClassifier

namespace ForestModel

/-- 預測單筆：各樹投票取多數。 -/
def predict (model : ForestModel) (x : Array Float) : Except String Nat := do
  let nC := model.classes.size
  -- 各樹的預測
  let preds ← (Array.range model.trees.size).mapM (fun k => do
    let (featIdx, tree) := model.trees[k]!
    let xsub := featIdx.map (fun j => x[j]!)
    tree.predict xsub)
  -- 投票
  let votes := (Array.range nC).map fun ci =>
    let c := model.classes[ci]!
    preds.filter (fun v => v == c) |>.size
  let best := (Array.range nC).foldl (fun acc ci =>
    if votes[ci]! > votes[acc]! then ci else acc) 0
  return model.classes[best]!

/-- 多筆預測。 -/
def predictAll (model : ForestModel) (X : Array (Array Float)) :
    Except String (Array Nat) :=
  (Array.range X.size).mapM (fun i => model.predict X[i]!)

/-- 準確率。 -/
def score (model : ForestModel) (X : Array (Array Float)) (yTrue : Array Nat) :
    Except String Float := do
  let pred ← model.predictAll X
  let ok := (Array.range X.size).filter (fun i => pred[i]! == yTrue[i]!)
  return ok.size.toFloat / X.size.toFloat

end ForestModel

end ML
