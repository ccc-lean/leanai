import Mc.Rng

/-! # 機率分布

每個分布提供 `logpdf`（對數機率密度或質量）與 `sample`（抽樣）。
PyMC 的 `pm.Normal(...)` 等分布對應於此處的 `Dist.normal` 等函數。 -/

namespace Mc

/-- 負無窮大（超出支撐集的對數機率）。 -/
def negInf : Float := -(1.0 / 0.0)

/-- 一個分布：對數密度（或質量）與抽樣函數。 -/
structure Dist where
  logpdf : Float → Float
  sample : Rng → Float × Rng

namespace Dist

def log2pi : Float := Float.log (2.0 * 3.141592653589793)

/-- 常態 N(μ, σ²)。 -/
def normal (mu sigma : Float) : Dist :=
  { logpdf := fun x =>
      let z := (x - mu) / sigma;
      (-0.5 * z * z - Float.log sigma - 0.5 * log2pi),
    sample := fun r =>
      let (z, r') := r.stdNormal
      (mu + sigma * z, r') }

/-- 半常態：|N(0, σ²)|，支撐集為 [0, ∞)。 -/
def halfNormal (sigma : Float) : Dist :=
  { logpdf := fun x =>
      if x < 0.0 then negInf
      else
        let z := x / sigma;
        (Float.log 2.0 - 0.5 * z * z - Float.log sigma - 0.5 * log2pi),
    sample := fun r =>
      let (z, r') := r.stdNormal
      (Float.abs (sigma * z), r') }

/-- 均勻分布 U(a, b)。 -/
def uniform (a b : Float) : Dist :=
  { logpdf := fun x => if x < a || x > b then negInf else -Float.log (b - a),
    sample := fun r =>
      let (u, r') := r.uniform
      (a + (b - a) * u, r') }

/-- 指數分布，速率 λ。 -/
def exponential (lam : Float) : Dist :=
  { logpdf := fun x => if x < 0.0 then negInf else Float.log lam - lam * x,
    sample := fun r =>
      let (u, r') := r.uniform
      (-Float.log u / lam, r') }

/-- 伯努利分布（x ∈ {0, 1}，P(x=1) = p）。 -/
def bernoulli (p : Float) : Dist :=
  { logpdf := fun x =>
      if x == 1.0 then Float.log p
      else if x == 0.0 then Float.log (1.0 - p)
      else negInf,
    sample := fun r =>
      let (u, r') := r.uniform
      (if u < p then 1.0 else 0.0, r') }

end Dist
end Mc
