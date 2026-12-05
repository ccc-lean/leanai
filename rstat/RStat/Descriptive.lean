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

end RStat
