namespace RStat

def pi : Float := 3.141592653589793

def inf : Float := 1.0 / 0.0

/-- Lanczos 近似的 lgamma，要求 x ≥ 0.5。 -/
def lgammaLanczos (x : Float) : Float := Id.run do
  let g : Float := 7
  let c : Array Float := #[0.99999999999980993, 676.5203681218851, -1259.1392167224028,
    771.32342877765313, -176.61503916999385, 12.507343278686905,
    -0.13857109526572012, 9.9843695780195716e-6, 1.5056327351493116e-7]
  let z := x - 1
  let t := z + g + 0.5
  let mut a := c[0]!
  for i in [1:9] do
    a := a + c[i]! / (z + i.toFloat)
  return 0.5 * Float.log (2 * pi) + (z + 0.5) * Float.log t - t + Float.log a

/-- 對數 Gamma 函數，對 x > 0 有效，等同 R 的 `lgamma`。 -/
def lgamma (x : Float) : Float :=
  if x >= 0.5 then lgammaLanczos x
  else Float.log (pi / Float.abs (Float.sin (pi * x))) - lgammaLanczos (1 - x)

/-- Gamma 函數，等同 R 的 `gamma`（x > 0）。 -/
def gamma (x : Float) : Float := Float.exp (lgamma x)

/-- 不完全 beta 的連分式（修正的 Lentz 方法）。 -/
def betacf (a b x : Float) : Float := Id.run do
  let fpmin : Float := 1e-300
  let qab := a + b
  let qap := a + 1
  let qam := a - 1
  let mut c : Float := 1
  let mut d : Float := 1 - qab * x / qap
  if Float.abs d < fpmin then d := fpmin
  d := 1 / d
  let mut h := d
  for m in [1:301] do
    let mf := m.toFloat
    let m2 := 2 * mf
    let aa := mf * (b - mf) * x / ((qam + m2) * (a + m2))
    d := 1 + aa * d
    if Float.abs d < fpmin then d := fpmin
    c := 1 + aa / c
    if Float.abs c < fpmin then c := fpmin
    d := 1 / d
    h := h * d * c
    let aa2 := -((a + mf) * (qab + mf) * x) / ((a + m2) * (qap + m2))
    d := 1 + aa2 * d
    if Float.abs d < fpmin then d := fpmin
    c := 1 + aa2 / c
    if Float.abs c < fpmin then c := fpmin
    d := 1 / d
    let del := d * c
    h := h * del
    if Float.abs (del - 1) < 3e-16 then break
  return h

/-- 正規化不完全 beta 函數 I_x(a, b)，等同 R 的 `pbeta`。 -/
def pbeta (x a b : Float) : Float :=
  if x <= 0 then 0
  else if x >= 1 then 1
  else
    let bt := Float.exp (lgamma (a + b) - lgamma a - lgamma b
      + a * Float.log x + b * Float.log (1 - x))
    if x < (a + 1) / (a + b + 2) then bt * betacf a b x / a
    else 1 - bt * betacf b a (1 - x) / b

/-- 正規化下不完全 gamma 函數 P(a, x) 的核心（尺度 1）。 -/
def pgammaRaw (x a : Float) : Float :=
  if x <= 0 then 0
  else
    let gln := lgamma a
    let pre := Float.exp (-x + a * Float.log x - gln)
    if x < a + 1 then
      -- 級數展開
      Id.run do
        let mut ap := a
        let mut del := 1 / a
        let mut sum := del
        for _ in [0:1000] do
          ap := ap + 1
          del := del * x / ap
          sum := sum + del
          if Float.abs del < Float.abs sum * 3e-16 then break
        return sum * pre
    else
      -- 連分式求 Q(a, x) = 1 - P(a, x)
      let fpmin : Float := 1e-300
      let q := Id.run do
        let mut b := x + 1 - a
        let mut c := 1 / fpmin
        let mut d := 1 / b
        let mut h := d
        for i in [1:1000] do
          let fi := i.toFloat
          let an := -fi * (fi - a)
          b := b + 2
          d := an * d + b
          if Float.abs d < fpmin then d := fpmin
          c := b + an / c
          if Float.abs c < fpmin then c := fpmin
          d := 1 / d
          let del := d * c
          h := h * del
          if Float.abs (del - 1) < 3e-16 then break
        return pre * h
      1 - q

/-- 正規化下不完全 gamma 函數，等同 R 的 `pgamma(x, shape, scale)`（預設 scale = 1）。 -/
def pgamma (x shape : Float) (scale : Float := 1) : Float :=
  pgammaRaw (x / scale) shape

/-- 標準常態分佈的密度，等同 R 的 `dnorm(x)`。 -/
def dnorm (x : Float) (mean : Float := 0) (sd : Float := 1) : Float :=
  let z := (x - mean) / sd
  Float.exp (-0.5 * z * z) / (sd * Float.sqrt (2 * pi))

/-- 常態分佈的累積分佈函數，等同 R 的 `pnorm`（利用 erf(x) = P(1/2, x²)）。 -/
def pnorm (x : Float) (mean : Float := 0) (sd : Float := 1) : Float :=
  let z := (x - mean) / sd
  let p := pgamma (z * z / 2) 0.5
  if z >= 0 then 0.5 + 0.5 * p else 0.5 - 0.5 * p

/-- 自由度 df 的 t 分佈密度，等同 R 的 `dt`。 -/
def dt (x df : Float) : Float :=
  Float.exp (lgamma ((df + 1) / 2) - lgamma (df / 2) - 0.5 * Float.log (df * pi)
    - (df + 1) / 2 * Float.log (1 + x * x / df))

/-- t 分佈的累積分佈函數，等同 R 的 `pt(x, df)`。 -/
def pt (t df : Float) : Float :=
  let p := 0.5 * pbeta (df / (df + t * t)) (df / 2) 0.5
  if t > 0 then 1 - p else p

/-- 以二分法反求單調分佈函數的分位數。 -/
def invertCdf (cdf : Float → Float) (p lo hi : Float) : Float := Id.run do
  let mut a := lo
  let mut b := hi
  for _ in [0:200] do
    let m := (a + b) / 2
    if cdf m < p then a := m else b := m
  return (a + b) / 2

/-- 常態分佈的分位數，等同 R 的 `qnorm`。 -/
def qnorm (p : Float) (mean : Float := 0) (sd : Float := 1) : Float :=
  mean + sd * invertCdf (fun z => pnorm z) p (-40) 40

/-- t 分佈的分位數，等同 R 的 `qt(p, df)`。 -/
def qt (p df : Float) : Float :=
  invertCdf (fun t => pt t df) p (-1000000) 1000000

end RStat
