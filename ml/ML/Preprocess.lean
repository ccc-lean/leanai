namespace ML

/-- 線性同餘亂數產生器的下一步（可重現的偽亂數）。 -/
def nextRand (s : Nat) : Nat := (s * 1103515245 + 12345) % 2147483648

/-- 由種子產生 `[0, 1)` 的偽亂數。 -/
def rand01 (s : Nat) : Float := (nextRand s % 1000000).toFloat / 1000000

/-- 以種子決定性地洗牌 `0..n-1`（Fisher–Yates）。 -/
def shuffledIndices (n seed : Nat) : Array Nat := Id.run do
  let mut idx := Array.range n
  let mut s := seed
  for i in [0:n] do
    s := nextRand s
    let j := s % (n - i) + i
    let tmp := idx[i]!
    idx := idx.set! i idx[j]!
    idx := idx.set! j tmp
  return idx

/-- 標準化器，等同 sklearn 的 `StandardScaler`：將各特徵轉成均值 0、標準差 1。 -/
structure StandardScaler where
  mean : Array Float
  std : Array Float

namespace StandardScaler

/-- 由資料估計各特徵的均值與樣本標準差（除以 n - 1）。 -/
def fit (X : Array (Array Float)) : Except String StandardScaler := do
  if X.size == 0 then throw "StandardScaler.fit: 沒有樣本"
  let p := X[0]!.size
  unless X.all (fun row => row.size == p) do
    throw "StandardScaler.fit: 各列特徵數不一致"
  let mean := (Array.range p).map fun j =>
    X.foldl (fun acc row => acc + row[j]!) 0 / X.size.toFloat
  let std := (Array.range p).map fun j =>
    let ss := X.foldl (fun acc row =>
      let d := row[j]! - mean[j]!
      acc + d * d) 0
    if X.size < 2 then 1
    else Float.sqrt (ss / (X.size - 1).toFloat)
  return { mean, std }

/-- 套用標準化。 -/
def transform (sc : StandardScaler) (X : Array (Array Float)) :
    Except String (Array (Array Float)) := do
  unless X.all (fun row => row.size == sc.mean.size) do
    throw "StandardScaler.transform: 特徵數不符"
  return X.map fun row =>
    (Array.zip row sc.mean).zip sc.std |>.map fun q =>
      let (v, m) := q.1
      let s := q.2
      if s == 0 then 0 else (v - m) / s

/-- 先擬合再轉換。 -/
def fitTransform (X : Array (Array Float)) :
    Except String (Array (Array Float)) := do
  let sc ← StandardScaler.fit X
  sc.transform X

end StandardScaler

/-- 縮放器，等同 sklearn 的 `MinMaxScaler`：將各特徵線性映射到 `[featureRange]`。 -/
structure MinMaxScaler where
  dataMin : Array Float
  dataMax : Array Float
  lo : Float := 0
  hi : Float := 1

namespace MinMaxScaler

/-- 由資料估計各特徵的最小值與最大值。 -/
def fit (X : Array (Array Float)) : Except String MinMaxScaler := do
  if X.size == 0 then throw "MinMaxScaler.fit: 沒有樣本"
  let p := X[0]!.size
  unless X.all (fun row => row.size == p) do
    throw "MinMaxScaler.fit: 各列特徵數不一致"
  let dataMin := (Array.range p).map fun j =>
    X.foldl (fun acc row => if row[j]! < acc then row[j]! else acc) (X[0]![j]!)
  let dataMax := (Array.range p).map fun j =>
    X.foldl (fun acc row => if row[j]! > acc then row[j]! else acc) (X[0]![j]!)
  return { dataMin, dataMax }

/-- 套用縮放。 -/
def transform (sc : MinMaxScaler) (X : Array (Array Float)) :
    Except String (Array (Array Float)) := do
  unless X.all (fun row => row.size == sc.dataMin.size) do
    throw "MinMaxScaler.transform: 特徵數不符"
  return X.map fun row =>
    (Array.zip row sc.dataMin).zip sc.dataMax |>.map fun q =>
      let (v, lo') := q.1
      let hi' := q.2
      let span := hi' - lo'
      if span == 0 then sc.lo else sc.lo + (v - lo') / span * (sc.hi - sc.lo)

end MinMaxScaler

/-- 將資料切成訓練集與測試集，等同 sklearn 的 `train_test_split`（以種子決定洗牌順序）。 -/
def trainTestSplit (X : Array (Array Float)) (y : Array Nat)
    (testRatio : Float := 0.25) (seed : Nat := 42) :
    Except String (Array (Array Float) × Array (Array Float) × Array Nat × Array Nat) := do
  unless X.size == y.size do
    throw s!"trainTestSplit: X 與 y 長度不符（{X.size} 與 {y.size}）"
  unless X.all (fun row => row.size == X[0]!.size) do
    throw "trainTestSplit: 各列特徵數不一致"
  let n := X.size
  if n < 2 then throw "trainTestSplit: 樣本數至少要 2"
  let mut nTest := (n.toFloat * testRatio).round.toUInt64.toNat
  if nTest == 0 then nTest := 1
  if nTest ≥ n then nTest := n - 1
  let perm := shuffledIndices n seed
  let testIdx := perm.take nTest
  let trainIdx := perm.drop nTest
  let Xtr := trainIdx.map (X[·]!)
  let Xte := testIdx.map (X[·]!)
  let ytr := trainIdx.map (y[·]!)
  let yte := testIdx.map (y[·]!)
  return (Xtr, Xte, ytr, yte)

end ML
