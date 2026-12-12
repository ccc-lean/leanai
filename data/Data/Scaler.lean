/-! # Data.Scaler：特徵縮放器（原 RStat.Scaler；`RStat.StandardScaler` 保留相容別名） -/

namespace Data

/-! ## 特徵縮放器（原 RStat.Scaler；資料格式為「每列一筆觀測」） -/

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

/-- 縮放器，等同 sklearn 的 `MinMaxScaler`：將各特徵線性映射到 `[lo, hi]`。 -/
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

/-- 先擬合再轉換。 -/
def fitTransform (X : Array (Array Float)) :
    Except String (Array (Array Float)) := do
  let sc ← MinMaxScaler.fit X
  sc.transform X

end MinMaxScaler

end Data
