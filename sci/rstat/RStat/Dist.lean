import RStat.Special

namespace RStat

/-! ## 輔助函數 -/

/-- 對數二項係數，等同 R 的 `lchoose`。 -/
def lchoose (n k : Nat) : Float :=
  lgamma (n + 1).toFloat - lgamma (k + 1).toFloat - lgamma ((n - k + 1).toFloat)

/-- 對非負分佈反求分位數：先倍增上界直到 cdf(hi) ≥ p，再二分搜尋。 -/
def qNonneg (cdf : Float → Float) (p : Float) : Float := Id.run do
  let mut hi := 1.0
  for _ in [0:400] do
    if cdf hi >= p then break
    hi := hi * 2
  return invertCdf cdf p 0 hi

/-- 對離散分佈反求分位數：累加 pmf 直到超過 p。 -/
def qDiscrete (pmf : Nat → Float) (p : Float) (kmax : Nat) : Nat := Id.run do
  let mut acc := 0.0
  for k in [0:kmax + 1] do
    acc := acc + pmf k
    if acc >= p then return k
  return kmax

/-! ## 連續分佈

API 對齊 R：`d*` 密度、`p*` 累積分佈、`q*` 分位數、`r*` 亂數。 -/

/-! ### 均勻分佈 uniform(min, max) -/

def dunif (x : Float) (a : Float := 0) (b : Float := 1) : Float :=
  if x >= a && x <= b then 1 / (b - a) else 0

def punif (x : Float) (a : Float := 0) (b : Float := 1) : Float :=
  if x < a then 0 else if x > b then 1 else (x - a) / (b - a)

def qunif (p : Float) (a : Float := 0) (b : Float := 1) : Float := a + p * (b - a)

/-! ### 指數分佈 exponential(rate) -/

def dexp (x : Float) (rate : Float := 1) : Float :=
  if x < 0 then 0 else rate * Float.exp (-rate * x)

def pexp (x : Float) (rate : Float := 1) : Float :=
  if x < 0 then 0 else 1 - Float.exp (-rate * x)

def qexp (p : Float) (rate : Float := 1) : Float :=
  -Float.log (1 - p) / rate

/-! ### 常態分佈 normal(mean, sd)（dnorm、pnorm、qnorm 在 Special.lean） -/

/-! ### 洛吉斯分佈 logistic(location, scale) -/

def dlogis (x : Float) (location : Float := 0) (scale : Float := 1) : Float :=
  let z := Float.exp (-(x - location) / scale)
  z / (scale * (1 + z) * (1 + z))

def plogis (x : Float) (location : Float := 0) (scale : Float := 1) : Float :=
  1 / (1 + Float.exp (-(x - location) / scale))

def qlogis (p : Float) (location : Float := 0) (scale : Float := 1) : Float :=
  location + scale * Float.log (p / (1 - p))

/-! ### 柯西分佈 cauchy(location, scale) -/

def dcauchy (x : Float) (location : Float := 0) (scale : Float := 1) : Float :=
  let z := (x - location) / scale
  1 / (pi * scale * (1 + z * z))

def pcauchy (x : Float) (location : Float := 0) (scale : Float := 1) : Float :=
  0.5 + Float.atan ((x - location) / scale) / pi

def qcauchy (p : Float) (location : Float := 0) (scale : Float := 1) : Float :=
  location + scale * Float.tan (pi * (p - 0.5))

/-! ### 魏伯分佈 Weibull(shape, scale) -/

def dweibull (x : Float) (shape : Float) (scale : Float := 1) : Float :=
  if x < 0 then 0
  else
    let z := x / scale
    shape / scale * Float.pow z (shape - 1) * Float.exp (-Float.pow z shape)

def pweibull (x : Float) (shape : Float) (scale : Float := 1) : Float :=
  if x < 0 then 0 else 1 - Float.exp (-Float.pow (x / scale) shape)

def qweibull (p : Float) (shape : Float) (scale : Float := 1) : Float :=
  scale * Float.pow (-Float.log (1 - p)) (1 / shape)

/-! ### 伽瑪分佈 gamma(shape, scale)

Special.lean 的 `pgamma` 已支援選擇性 `scale` 參數（預設 1，即 R 的 rate = 1）。 -/

def dgamma (x : Float) (shape : Float) (scale : Float := 1) : Float :=
  if x <= 0 then 0
  else
    Float.exp (-x / scale + (shape - 1) * Float.log x - lgamma shape
      - shape * Float.log scale)

def qgamma (p : Float) (shape : Float) (scale : Float := 1) : Float :=
  scale * qNonneg (fun x => pgamma x shape) p

/-! ### 卡方分佈 chisq(df) -/

def dchisq (x : Float) (df : Float) : Float := dgamma x (df / 2) 2

def pchisq (x : Float) (df : Float) : Float :=
  if x <= 0 then 0 else pgamma (x / 2) (df / 2)

def qchisq (p : Float) (df : Float) : Float := qNonneg (fun x => pchisq x df) p

/-! ### Beta 分佈 beta(shape1, shape2) -/

def dbeta (x : Float) (shape1 : Float) (shape2 : Float) : Float :=
  if x <= 0 || x >= 1 then 0
  else
    Float.exp (lgamma (shape1 + shape2) - lgamma shape1 - lgamma shape2
      + (shape1 - 1) * Float.log x + (shape2 - 1) * Float.log (1 - x))

def qbeta (p : Float) (shape1 : Float) (shape2 : Float) : Float :=
  qNonneg (fun x => pbeta x shape1 shape2) p

/-! ### F 分佈 F(df1, df2)（R 的 df/pf/qf/rf） -/

/-- F 分佈密度，等同 R 的 `df(x, df1, df2)`。 -/
def dF (x : Float) (df1 : Float) (df2 : Float) : Float :=
  if x <= 0 then 0
  else
    Float.exp (lgamma ((df1 + df2) / 2) - lgamma (df1 / 2) - lgamma (df2 / 2)
      + (df1 / 2) * Float.log (df1 / df2)
      + (df1 / 2 - 1) * Float.log x
      - ((df1 + df2) / 2) * Float.log (1 + df1 * x / df2))

/-- F 分佈累積分佈，等同 R 的 `pf(x, df1, df2)`。 -/
def pF (x : Float) (df1 : Float) (df2 : Float) : Float :=
  if x <= 0 then 0 else pbeta (df1 * x / (df1 * x + df2)) (df1 / 2) (df2 / 2)

/-- F 分佈分位數，等同 R 的 `qf(p, df1, df2)`。 -/
def qF (p : Float) (df1 : Float) (df2 : Float) : Float :=
  qNonneg (fun x => pF x df1 df2) p

/-! ### t 分佈（dt、pt、qt 在 Special.lean） -/

/-! ## 離散分佈

`d*` 取 `Nat`、`p*` 取 `Nat`、`q*` 與 `r*` 回傳 `Nat`（R 中為實數，這裡以非負整數表示）。 -/

/-! ### 二項分佈 binom(size, prob) -/

def dbinom (k : Nat) (size : Nat) (prob : Float) : Float :=
  if prob <= 0 then if k == 0 then 1 else 0
  else if prob >= 1 then if k == size then 1 else 0
  else
    Float.exp (lchoose size k
      + k.toFloat * Float.log prob
      + (size - k).toFloat * Float.log (1 - prob))

/-- 等同 R 的 `pbinom(k, size, prob)`（利用 I_{1-p}(n-k, k+1)）。 -/
def pbinom (k : Nat) (size : Nat) (prob : Float) : Float :=
  if k ≥ size then 1 else pbeta (1 - prob) (size - k).toFloat (k + 1).toFloat

def qbinom (p : Float) (size : Nat) (prob : Float) : Nat :=
  qDiscrete (fun k => dbinom k size prob) p size

/-! ### 卜瓦松分佈 pois(lambda) -/

def dpois (k : Nat) (lambda : Float) : Float :=
  Float.exp (-lambda + k.toFloat * Float.log lambda - lgamma (k + 1).toFloat)

/-- 等同 R 的 `ppois(k, lambda)`：利用 P(N(λ) ≤ k) = Q(k+1, λ) = 1 - P(k+1, λ)。 -/
def ppois (k : Nat) (lambda : Float) : Float :=
  if lambda <= 0 then 1 else 1 - pgamma lambda (k + 1).toFloat

def qpois (p : Float) (lambda : Float) : Nat :=
  let kmax := (lambda + 10 * Float.sqrt lambda + 20).toUInt64.toNat
  qDiscrete (fun k => dpois k lambda) p kmax

/-! ### 幾何分佈 geom(prob)：成功前的失敗次數 -/

def dgeom (k : Nat) (prob : Float) : Float :=
  prob * Float.pow (1 - prob) k.toFloat

def pgeom (k : Nat) (prob : Float) : Float :=
  1 - Float.pow (1 - prob) (k + 1).toFloat

def qgeom (p : Float) (prob : Float) : Nat :=
  if p >= 1 then (0 : Nat)
  else
    let r := Float.log (1 - p) / Float.log (1 - prob)
    let k := (Float.ceil r - 1).toUInt64.toNat
    k

/-! ### 負二項分佈 nbinom(size, prob)：第 size 次成功前的失敗次數 -/

def dnbinom (k : Nat) (size : Nat) (prob : Float) : Float :=
  if prob <= 0 then 0
  else if prob >= 1 then if k == 0 then 1 else 0
  else
    Float.exp (lchoose (k + size - 1) k
      + size.toFloat * Float.log prob
      + k.toFloat * Float.log (1 - prob))

def pnbinom (k : Nat) (size : Nat) (prob : Float) : Float :=
  pbeta prob size.toFloat (k + 1).toFloat

def qnbinom (p : Float) (size : Nat) (prob : Float) : Nat :=
  qDiscrete (fun k => dnbinom k size prob) p (size + 2000)

/-! ## 亂數產生（r* 函數，IO 版本，對齊 R 的 r 系列）

亂數來源是 `IO.rand` 的均勻整數，經以下轉換得到各分佈的樣本；
結果取決於隨機狀態，與 R 的 `set.seed` 不相容。 -/

/-- [0, 1) 的均勻亂數。 -/
def runif (a : Float := 0) (b : Float := 1) : IO Float := do
  let r ← IO.rand 1 16777215
  pure (a + (b - a) * (r.toFloat / 16777216.0))

/-- 常態亂數（Box-Muller 變換）。 -/
def rnorm (mean : Float := 0) (sd : Float := 1) : IO Float := do
  let u1 ← runif
  let u2 ← runif
  pure (mean + sd * Float.sqrt (-2 * Float.log u1) * Float.cos (2 * pi * u2))

/-- 指數亂數（反變換法）。 -/
def rexp (rate : Float := 1) : IO Float := do
  let u ← runif
  pure (-Float.log (1 - u) / rate)

/-- 洛吉斯亂數（反變換法）。 -/
def rlogis (location : Float := 0) (scale : Float := 1) : IO Float := do
  let u ← runif
  pure (qlogis u location scale)

/-- 柯西亂數（反變換法）。 -/
def rcauchy (location : Float := 0) (scale : Float := 1) : IO Float := do
  let u ← runif
  pure (qcauchy u location scale)

/-- 魏伯亂數（反變換法）。 -/
def rweibull (shape : Float) (scale : Float := 1) : IO Float := do
  let u ← runif
  pure (qweibull (1 - u) shape scale)

/-- 伽瑪亂數（Marsaglia-Tsang 方法；shape < 1 時先補成 shape + 1 再縮）。 -/
partial def rgammaAux (d c : Float) : IO Float := do
  let mut x := 0
  let mut v := 0
  let mut ok := false
  while !ok do
    x ← rnorm
    let t := 1 + c * x
    if t > 0 then
      v := t * t * t
      let u ← runif
      ok := Float.log u < x * x / 2 + d - d * v + d * Float.log v
  pure (d * v)

def rgamma (shape : Float) (scale : Float := 1) : IO Float := do
  let g ←
    if shape < 1 then do
      let u ← runif
      let g ← rgammaAux (shape + 1 - 1 / 3) (1 / Float.sqrt (9 * (shape + 1)))
      pure (g * Float.pow u (1 / shape))
    else
      rgammaAux (shape - 1 / 3) (1 / Float.sqrt (9 * shape))
  pure (g * scale)

/-- Beta 亂數：兩個伽瑪亂數相除。 -/
def rbeta (shape1 : Float) (shape2 : Float) : IO Float := do
  let x ← rgamma shape1
  let y ← rgamma shape2
  pure (x / (x + y))

/-- 卡方亂數：df 個常態亂數的平方和（df 為正整數）。 -/
def rchisq (df : Nat) : IO Float := do
  let mut s := 0.0
  for _ in [0:df] do
    let z ← rnorm
    s := s + z * z
  pure s

/-- t 分佈亂數：Z / sqrt(卡方/df)。 -/
def rt (df : Nat) : IO Float := do
  let z ← rnorm
  let c ← rchisq df
  pure (z / Float.sqrt (c / df.toFloat))

/-- F 分佈亂數：兩個獨立卡方除以各自自由度後相除。 -/
def rF (df1 : Nat) (df2 : Nat) : IO Float := do
  let x ← rchisq df1
  let y ← rchisq df2
  pure ((x / df1.toFloat) / (y / df2.toFloat))

/-- 二項亂數：size 次白努利試驗的成功次數。 -/
def rbinom (size : Nat) (prob : Float) : IO Nat := do
  let mut k := 0
  for _ in [0:size] do
    let u ← runif
    if u < prob then k := k + 1
  pure k

/-- 卜瓦松亂數（Knuth 演算法；λ 很大時用常態近似）。 -/
def rpois (lambda : Float) : IO Nat := do
  if lambda > 700 then
    let z ← rnorm lambda (Float.sqrt lambda)
    pure z.round.toUInt64.toNat
  else
    let l := Float.exp (-lambda)
    let mut k := 0
    let mut prod := 1.0
    while prod > l do
      let u ← runif
      prod := prod * u
      k := k + 1
    pure (k - 1)

/-- 幾何亂數：成功前的失敗次數。 -/
def rgeom (prob : Float) : IO Nat := do
  let mut k := 0
  let mut ok := false
  while !ok do
    let u ← runif
    if u < prob then ok := true else k := k + 1
  pure k

/-- 負二項亂數：size 次幾何亂數的和。 -/
def rnbinom (size : Nat) (prob : Float) : IO Nat := do
  let mut k := 0
  for _ in [0:size] do
    k := k + (← rgeom prob)
  pure k

/-! ### 超幾何分佈 hyper(m, nn, kk)：母體 m 成功、nn 失敗，不放回抽 kk 個 -/

/-- 超幾何的機率質量，等同 R 的 `dhyper(k, m, nn, kk)`。 -/
def dhyper (k m nn kk : Nat) : Float :=
  if k > kk || k > m then 0.0
  else if kk - k > nn then 0.0
  else Float.exp (lchoose m k + lchoose nn (kk - k) - lchoose (m + nn) kk)

/-- 超幾何的累積分佈，等同 R 的 `phyper(k, m, nn, kk)`。 -/
def phyper (k m nn kk : Nat) : Float := Id.run do
  let hi := min kk m
  let mut acc := 0.0
  for i in [0:hi + 1] do
    if i <= k then acc := acc + dhyper i m nn kk
  return acc

/-- 超幾何分位數（最小 k 使 CDF ≥ p），類似 R 的 `qhyper(p, m, nn, kk)`。 -/
def qhyper (p : Float) (m nn kk : Nat) : Nat := Id.run do
  let hi := min kk m
  let mut acc := 0.0
  for i in [0:hi + 1] do
    acc := acc + dhyper i m nn kk
    if acc >= p then return i
  return hi

/-- 超幾何亂數（反變換法），類似 R 的 `rhyper(nn, m, nn, kk)`。 -/
def rhyper (m nn kk : Nat) : IO Nat := do
  let p := (← IO.rand 0 4294967295).toFloat / 4294967296.0
  return qhyper p m nn kk

/-! ### 多項分佈 multinom(prob) -/

/-- 多項分佈的機率質量，等同 R 的 `dmultinom(x, prob)`（prob 會正規化）。

```lean
#eval dmultinom #[2, 1, 1] #[0.5, 0.3, 0.2]   -- 4 次試驗的結果 [2,1,1]
``` -/
def dmultinom (x : Array Nat) (prob : Array Float) : Except String Float := do
  unless x.size == prob.size && x.size > 0 do
    throw "dmultinom: x 與 prob 需等長且非空"
  let sp := prob.foldl (· + ·) 0
  unless sp > 0 do throw "dmultinom: prob 總和需 > 0"
  if (prob.zip x).any (fun q => q.1 <= 0 && q.2 > 0) then
    return 0.0
  let n := (x.foldl (· + ·) 0).toFloat
  let lg := lgamma (n + 1) - x.foldl (fun acc k => acc + lgamma (k + 1).toFloat) 0
  let lp := (Array.range x.size).foldl (fun acc i =>
    let pi := prob[i]! / sp
    if x[i]! == 0 then acc else acc + x[i]!.toFloat * Float.log pi) 0
  return Float.exp (lg + lp)

/-- 多項亂數（逐類別二項抽樣：剩餘數量、剩餘機率），
    回傳各類別次數，類似 R 的 `rmultinom(1, n, prob)`。 -/
def rmultinom (n : Nat) (prob : Array Float) : IO (Array Nat) := do
  -- prob 總和為 0 時行為未定義（避免在 IO 中拋出例外，由呼叫端確保）
  let sp := prob.foldl (· + ·) 0
  let mut remaining := n
  let mut pRem := sp
  let mut out : Array Nat := Array.replicate prob.size 0
  for i in [0:prob.size] do
    if i == prob.size - 1 then
      out := out.set! i remaining
    else
      let pi := prob[i]! / pRem
      let k ← rbinom remaining pi
      out := out.set! i k
      remaining := remaining - k
      pRem := pRem - prob[i]!
  return out