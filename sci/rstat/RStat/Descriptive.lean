namespace RStat

/-- 向量長度，等同 R 的 `length`。 -/
def length (x : Array Float) : Nat := x.size

/-- 總和，等同 R 的 `sum`。 -/
def sum (x : Array Float) : Float := x.foldl (· + ·) 0

/-- 平均值，等同 R 的 `mean`。 -/
def mean (x : Array Float) : Float :=
  if x.size == 0 then 0 / 0 else sum x / x.size.toFloat

/-- 樣本變異數（除以 n - 1），等同 R 的 `var`。 -/
def var (x : Array Float) : Float :=
  if x.size < 2 then 0 / 0
  else
    let m := mean x
    sum (x.map fun v => (v - m) * (v - m)) / (x.size - 1).toFloat

/-- 樣本標準差，等同 R 的 `sd`。 -/
def sd (x : Array Float) : Float := Float.sqrt (var x)

/-- 最小值，等同 R 的 `min`。 -/
def min (x : Array Float) : Float := x.foldl (fun a b => if b < a then b else a) (x.getD 0 0)

/-- 最大值，等同 R 的 `max`。 -/
def max (x : Array Float) : Float := x.foldl (fun a b => if b > a then b else a) (x.getD 0 0)

/-- 排序後的副本（遞增）。 -/
def sort (x : Array Float) : Array Float := x.qsort (· < ·)

/-- 中位數，等同 R 的 `median`。 -/
def median (x : Array Float) : Float :=
  let s := sort x
  let n := s.size
  if n == 0 then 0 / 0
  else if n % 2 == 1 then s[n / 2]!
  else (s[n / 2 - 1]! + s[n / 2]!) / 2

/-- 分位數，等同 R 的 `quantile(x, p)`（預設 type 7 的線性內插）。 -/
def quantile (x : Array Float) (p : Float) : Float :=
  let s := sort x
  let n := s.size
  if n == 0 then 0 / 0
  else
    let h := (n - 1).toFloat * p
    let lo := h.floor
    let loI := lo.toUInt64.toNat
    let hiI := min' (loI + 1) (n - 1)
    s[loI]! + (h - lo) * (s[hiI]! - s[loI]!)
where
  min' (a b : Nat) : Nat := if a < b then a else b

/-- 樣本共變異數，等同 R 的 `cov`。 -/
def cov (x y : Array Float) : Float :=
  if x.size != y.size || x.size < 2 then 0 / 0
  else
    let mx := mean x
    let my := mean y
    let prods := (Array.range x.size).map fun i => (x[i]! - mx) * (y[i]! - my)
    sum prods / (x.size - 1).toFloat

/-- Pearson 相關係數，等同 R 的 `cor`。 -/
def cor (x y : Array Float) : Float := cov x y / (sd x * sd y)

/-- 秩（并列取平均），等同 R 的 `rank(x)`；回傳與 `x` 等長的秩陣列。 -/
def rank (x : Array Float) : Array Float := Id.run do
  let pairs := (Array.range x.size).map (fun i => (x[i]!, i))
  let sorted := pairs.qsort (fun a b => decide (a.1 < b.1))
  let mut ranks : Array Float := Array.replicate x.size 0
  let mut i := 0
  while i < sorted.size do
    let mut j := i
    while j + 1 < sorted.size && sorted[j + 1]!.1 == sorted[i]!.1 do
      j := j + 1
    let r := ((i + j).toFloat / 2) + 1
    for k in [i:j + 1] do
      ranks := ranks.set! sorted[k]!.2 r
    i := j + 1
  return ranks

/-- 偏態（母體動差版 g1 = m3 / m2^{3/2}），等同 `e1071::skewness(type = "moment")`。 -/
def skewness (x : Array Float) : Float :=
  if x.size < 3 then 0 / 0 else
    let m := mean x
    let n := x.size.toFloat
    let m2 := x.foldl (fun acc v => acc + (v - m) ^ 2) 0 / n
    let m3 := x.foldl (fun acc v => acc + (v - m) ^ 3) 0 / n
    if m2 == 0 then 0 / 0 else m3 / m2 ^ 1.5

/-- 超額峰態（g2 = m4 / m2² − 3，常態分佈為 0），
    等同 `e1071::kurtosis(type = "moment")` 的超額版本。 -/
def kurtosis (x : Array Float) : Float :=
  if x.size < 4 then 0 / 0 else
    let m := mean x
    let n := x.size.toFloat
    let m2 := x.foldl (fun acc v => acc + (v - m) ^ 2) 0 / n
    let m4 := x.foldl (fun acc v => acc + (v - m) ^ 4) 0 / n
    if m2 == 0 then 0 / 0 else m4 / m2 ^ 2 - 3

/-- 四分位距，等同 R 的 `IQR(x)`（type 7 分位數）。 -/
def IQR (x : Array Float) : Float := quantile x 0.75 - quantile x 0.25

/-- 中位數絕對偏差，等同 R 的 `mad(x)`
    （常數 1.4826 使其成為常態標準差的一致估計量）。 -/
def mad (x : Array Float) : Float :=
  let med := median x
  1.4826 * median (x.map (fun v => Float.abs (v - med)))

/-- 次數表：排序後的（值, 出現次數）配對，等同 R 的 `table(x)`。 -/
def table (x : Array Float) : Array (Float × Nat) := Id.run do
  let s := sort x
  let mut out : Array (Float × Nat) := #[]
  let mut last : Option Float := none
  let mut cnt := 0
  for v in s do
    match last with
    | none =>
      last := some v
      cnt := 1
    | some prev =>
      if prev == v then cnt := cnt + 1
      else
        out := out.push (prev, cnt)
        last := some v
        cnt := 1
  if last.isSome then
    out := out.push ((last.getD 0), cnt)
  return out

/-- 變異數共變異數矩陣（輸入每列一筆觀測；除以 n − 1），等同 R 的 `cov(X)`。 -/
def covMatrix (X : Array (Array Float)) : Except String (Array (Array Float)) := do
  if X.size == 0 then throw "covMatrix: 沒有樣本"
  if X.size < 2 then throw "covMatrix: 樣本數至少要 2"
  let p := X[0]!.size
  unless X.all (fun row => row.size == p) do
    throw "covMatrix: 各列特徵數不一致"
  let n := X.size.toFloat
  let mu := (Array.range p).map fun j => X.foldl (fun acc row => acc + row[j]!) 0 / n
  let n1 := (X.size - 1).toFloat
  return (Array.range p).map fun j =>
    (Array.range p).map fun k =>
      X.foldl (fun acc row =>
        let d1 := row[j]! - mu[j]!
        let d2 := row[k]! - mu[k]!
        acc + d1 * d2) 0 / n1

/-- 相關矩陣（Pearson），等同 R 的 `cor(X)`；零變異的特徵對回傳 NaN。 -/
def corMatrix (X : Array (Array Float)) : Except String (Array (Array Float)) := do
  let c : Array (Array Float) ← covMatrix X
  let sds : Array Float := (Array.range c.size).map (fun j => Float.sqrt c[j]![j]!)
  let rows : Array (Array Float) := (Array.range c.size).map fun j =>
    let sj := sds[j]!
    (Array.range c.size).map fun k =>
      let sk := sds[k]!
      let cjk := c[j]![k]!
      let denom := sj * sk
      if denom == 0 then (0.0 / 0.0) else cjk / denom
  return rows

end RStat
