import ML.Preprocess

import Lib

namespace ML

/-- k-means 分群結果，對應 sklearn `KMeans` 擬合後的屬性。 -/
structure KMeansResult where
  centroids : Array (Array Float)
  labels : Array Nat
  inertia : Float
  nIter : Nat

namespace KMeansResult

/-- 各點到所屬群心的平方距離總和。 -/
def sqDist (u v : Array Float) : Float :=
  (u.zip v).foldl (fun acc q =>
    let d := q.1 - q.2
    acc + d * d) 0

end KMeansResult

/-- k-means 分群，等同 sklearn 的 `KMeans`（種子決定的隨機初始群心 + Lloyd 演算法）。 -/
def kMeans (X : Array (Array Float)) (k : Nat)
    (maxIter : Nat := 100) (seed : Nat := 0) : Except String KMeansResult := do
  if X.size == 0 then throw "kMeans: 沒有樣本"
  unless X.all (fun row => row.size == X[0]!.size) do
    throw "kMeans: 各列特徵數不一致"
  unless k ≥ 1 && k ≤ X.size do
    throw s!"kMeans: k 必須在 1..{X.size}，但得到 {k}"
  let n := X.size
  let p := X[0]!.size
  -- 初始群心：以種子（PCG32，見 Lib.Rng）挑 k 個相異樣本
  let mut rng := Lib.Rng.setSeed (UInt64.ofNat seed)
  let mut chosen : Array Nat := #[]
  let mut isChosen : Array Bool := Array.replicate n false
  while chosen.size < k do
    let (i, rng') := Lib.Rng.nextBounded rng n
    rng := rng'
    unless isChosen[i]! do
      isChosen := isChosen.set! i true
      chosen := chosen.push i
  let mut centroids := chosen.map (X[·]!)
  let mut labels : Array Nat := Array.replicate n 0
  let mut inertia : Float := 0
  let mut it := 0
  for _ in [0:maxIter] do
    it := it + 1
    -- 指派步驟
    let newLabels := (Array.range n).map fun i =>
      ((Array.range k).foldl (fun acc ci =>
        let d := KMeansResult.sqDist X[i]! centroids[ci]!
        if d < acc.2 then (ci, d) else acc)
        ((0 : Nat), (1 / 0 : Float))).1
    -- 更新步驟
    let newCentroids := (Array.range k).map fun c =>
      let members := (Array.range n).filter fun i => newLabels[i]! == c
      if members.size == 0 then centroids[c]!
      else (Array.range p).map fun j =>
        members.foldl (fun acc i => acc + X[i]![j]!) (0 : Float) / members.size.toFloat
    let iner := (Array.range n).foldl (fun acc i =>
      let lbl := newLabels[i]!
      acc + KMeansResult.sqDist X[i]! newCentroids[lbl]!) (0 : Float)
    let converged := newLabels == labels
    centroids := newCentroids
    labels := newLabels
    inertia := iner
    if converged then break
  return { centroids, labels, inertia, nIter := it }

namespace KMeansResult

/-- 將單筆資料分派到最近的群心，等同 `kmeans.predict(x)`。 -/
def predict (res : KMeansResult) (x : Array Float) : Nat := Id.run do
  let mut best := 0
  let mut bestD := sqDist x res.centroids[0]!
  for ci in [1:res.centroids.size] do
    let d := sqDist x res.centroids[ci]!
    if d < bestD then
      bestD := d
      best := ci
  return best

/-- 將多筆資料分派到最近的群心。 -/
def predictAll (res : KMeansResult) (X : Array (Array Float)) : Array Nat :=
  X.map res.predict

end KMeansResult
