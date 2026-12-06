import RStat.Special
import RStat.Descriptive
import RStat.Format
import RStat.Htest
import RStat.Dist

namespace RStat

private def fmax2 (a b : Float) : Float := if a < b then b else a
private def fmin2 (a b : Float) : Float := if a < b then a else b

/-! ## 假設檢定（第三階段；對齊 R 的 htest 系列，輸出沿用 HTest 版面）

注意：`HTest.confInt` 為 (0, 0)、`nullName` 為空字串時，輸出會省略對應區塊
（卡方與 KS 檢定沒有信賴區間與對立假設）。 -/

/-- 精確二項檢定，等同 R 的 `binom.test(x, n, p)`。
    兩尾 p 值：加總所有機率不超過 P(X = x) 的類別；信賴區間為 Clopper–Pearson。 -/
def «binom.test» (x n : Nat) (p : Float := 0.5) (alternative : Alt := .twoSided)
    (confLevel : Float := 0.95) : Except String HTest := do
  unless n > 0 do throw "binom.test: n 需 > 0"
  unless x ≤ n do throw "binom.test: x 不可超過 n"
  let α := 1 - confLevel
  let pval : Float :=
    match alternative with
    | .twoSided =>
      let px := dbinom x n p
      let s := (Array.range (n + 1)).foldl (fun acc k =>
        let pk := dbinom k n p
        if pk <= px * (1 + 1e-7) then acc + pk else acc) 0.0
      fmin2 s 1.0
    | .less => pbinom x n p
    | .greater => if x == 0 then 1.0 else 1 - pbinom (x - 1) n p
  let (lo, hi) : Float × Float :=
    match alternative with
    | .twoSided =>
      ((if x == 0 then 0.0 else qbeta (α / 2) x.toFloat (n - x + 1).toFloat),
       if x == n then 1.0 else qbeta (1 - α / 2) (x + 1).toFloat (n - x).toFloat)
    | .less =>
      (0.0, if x == n then 1.0 else qbeta confLevel (x + 1).toFloat (n - x).toFloat)
    | .greater =>
      (if x == 0 then 0.0 else qbeta (1 - confLevel) x.toFloat (n - x + 1).toFloat, 1.0)
  pure { method := "Exact binomial test", dataName := "x",
         statName := "number of successes", statistic := x.toFloat, parameter := n.toFloat,
         pValue := pval, confInt := (lo, hi), confLevel := confLevel,
         estimate := [("probability of success", x.toFloat / n.toFloat)],
         nullName := "probability of success", nullValue := p,
         alternative := alternative, stdErr := 0 }

/-- 單一比例的卡方檢定，等同 R 的 `prop.test(x, n, p)`；`correct` 為 Yates 連續性校正
    （僅在 |O − E| > 0.5 時套用）。信賴區間為 Wilson score interval。 -/
def «prop.test» (x n : Nat) (p : Float := 0.5) (correct : Bool := true)
    (confLevel : Float := 0.95) : Except String HTest := do
  unless n > 0 do throw "prop.test: n 需 > 0"
  unless x ≤ n do throw "prop.test: x 不可超過 n"
  let corr : Float := if correct then 0.5 else 0.0
  let obs : Array Float := #[x.toFloat, (n - x).toFloat]
  let exp : Array Float := #[n.toFloat * p, n.toFloat * (1 - p)]
  let stat := (obs.zip exp).foldl (fun acc q =>
    let diff := Float.abs (q.1 - q.2)
    if diff > 0.5 then acc + (diff - corr) ^ 2 / q.2 else acc) 0.0
  let pval := 1 - pchisq stat 1
  -- Wilson score interval
  let phat := x.toFloat / n.toFloat
  let nf := n.toFloat
  let zq := qnorm (1 - (1 - confLevel) / 2)
  let z2 := zq * zq
  let denom := 1 + z2 / nf
  let center := phat + z2 / (2 * nf)
  let half := zq * Float.sqrt (phat * (1 - phat) / nf + z2 / (4 * nf * nf))
  pure { method := if correct then "1-sample proportions test with continuity correction"
                     else "1-sample proportions test without continuity correction",
         dataName := "x", statName := "X-squared", statistic := stat, parameter := 1,
         pValue := pval, confInt := ((center - half) / denom, (center + half) / denom),
         confLevel := confLevel, estimate := [("p", phat)],
         nullName := "p", nullValue := p, alternative := .twoSided, stdErr := 0 }

/-- 適合度卡方檢定，等同 R 的 `chisq.test(x, p)`（`p` 預設均勻分佈）。 -/
def «chisq.test» (obs : Array Float) (p : Option (Array Float) := none) :
    Except String HTest := do
  let total := obs.foldl (· + ·) 0
  unless total > 0 do throw "chisq.test: 觀察次數總和需 > 0"
  unless obs.size >= 2 do throw "chisq.test: 需要至少兩個類別"
  let probs ←
    match p with
    | none => pure ((Array.range obs.size).map (fun _ => 1.0 / obs.size.toFloat))
    | some ps => do
      unless ps.size == obs.size do throw "chisq.test: p 長度需與觀察次數相同"
      let sp := ps.foldl (· + ·) 0
      unless sp > 0 do throw "chisq.test: p 總和需 > 0"
      pure (ps.map (· / sp))
  let stat := (obs.zip (probs.map (· * total))).foldl (fun acc q =>
    acc + (q.1 - q.2) ^ 2 / q.2) 0.0
  let df := obs.size.toFloat - 1
  let pval := 1 - pchisq stat df
  pure { method := "Chi-squared test for given probabilities", dataName := "x",
         statName := "X-squared", statistic := stat, parameter := df,
         pValue := pval, confInt := (0, 0), confLevel := 0.95, estimate := [],
         nullName := "", nullValue := 0, alternative := .twoSided, stdErr := 0 }

/-- 獨立性卡方檢定（列聯表；每列一個水準），等同 R 的 `chisq.test(matrix)`。 -/
def «chisq.testInd» (obs : Array (Array Float)) : Except String HTest := do
  unless obs.size >= 2 do throw "chisq.testInd: 需要至少兩列"
  let r := obs.size
  let c := obs[0]!.size
  unless c >= 2 do throw "chisq.testInd: 需要至少兩行"
  unless obs.all (fun row => row.size == c) do throw "chisq.testInd: 各列長度需一致"
  let rowSums := obs.map (·.foldl (· + ·) 0)
  let colSums := (Array.range c).map fun j => obs.foldl (fun acc row => acc + row[j]!) 0
  let total := rowSums.foldl (· + ·) 0
  unless total > 0 do throw "chisq.testInd: 總數需 > 0"
  let stat := Id.run do
    let mut s := 0.0
    for i in [0:r] do
      for j in [0:c] do
        let e := rowSums[i]! * colSums[j]! / total
        s := s + (obs[i]![j]! - e) ^ 2 / e
    return s
  let df := ((r - 1) * (c - 1)).toFloat
  let pval := 1 - pchisq stat df
  pure { method := "Pearson's Chi-squared test", dataName := "x",
         statName := "X-squared", statistic := stat, parameter := df,
         pValue := pval, confInt := (0, 0), confLevel := 0.95, estimate := [],
         nullName := "", nullValue := 0, alternative := .twoSided, stdErr := 0 }

/-- 兩變異數比的 F 檢定，等同 R 的 `var.test(x, y, ratio)`。 -/
def «var.test» (x y : Array Float) (ratio : Float := 1) (alternative : Alt := .twoSided)
    (confLevel : Float := 0.95) : Except String HTest := do
  unless x.size >= 2 && y.size >= 2 do throw "var.test: 兩樣本各需至少 2 個觀測"
  let vx := var x
  let vy := var y
  unless vy > 0 do throw "var.test: y 的變異數為 0"
  let est := vx / vy
  let df1 := (x.size - 1).toFloat
  let df2 := (y.size - 1).toFloat
  let stat := est / ratio
  let pval : Float :=
    match alternative with
    | .twoSided => 2 * fmin2 (pF stat df1 df2) (1 - pF stat df1 df2)
    | .less => pF stat df1 df2
    | .greater => 1 - pF stat df1 df2
  let α := 1 - confLevel
  let (lo, hi) : Float × Float :=
    match alternative with
    | .twoSided => ((est / qF (1 - α / 2) df1 df2) * ratio, (est / qF (α / 2) df1 df2) * ratio)
    | .less => (0.0, (est / qF (1 - confLevel) df1 df2) * ratio)
    | .greater => ((est / qF confLevel df1 df2) * ratio, 1.0 / 0.0)
  pure { method := "F test to compare two variances", dataName := "x and y",
         statName := "F", statistic := stat, parameter := df1,
         pValue := pval, confInt := (lo, hi), confLevel := confLevel,
         estimate := [("ratio of variances", est)],
         nullName := "ratio of variances", nullValue := ratio,
         alternative := alternative, stdErr := 0 }

/-- Pearson 相關檢定，等同 R 的 `cor.test(x, y, method = "pearson")`；
    信賴區間以 Fisher z 轉換。 -/
def «cor.test» (x y : Array Float) (alternative : Alt := .twoSided)
    (confLevel : Float := 0.95) : Except String HTest := do
  unless x.size == y.size && x.size >= 4 do
    throw "cor.test: 兩樣本需等長且至少 4 個觀測"
  unless x.size == y.size do throw "cor.test: 長度不符"
  let n := x.size.toFloat
  let r := cor x y
  unless Float.abs r < 1 do throw "cor.test: 相關係數為 ±1（無法計算 t 統計量）"
  let df := n - 2
  let t := r * Float.sqrt (df / (1 - r * r))
  let pval : Float :=
    match alternative with
    | .twoSided => 2 * pt (-Float.abs t) df
    | .less => pt t df
    | .greater => 1 - pt t df
  -- Fisher z 轉換信賴區間
  let z := 0.5 * Float.log ((1 + r) / (1 - r))
  let se := 1 / Float.sqrt (n - 3)
  let (lo, hi) : Float × Float :=
    match alternative with
    | .twoSided =>
      let q := qnorm (1 - (1 - confLevel) / 2)
      (Float.tanh (z - q * se), Float.tanh (z + q * se))
    | .less => (-1.0, Float.tanh (z + qnorm confLevel * se))
    | .greater => (Float.tanh (z - qnorm confLevel * se), 1.0)
  pure { method := "Pearson's product-moment correlation", dataName := "x and y",
         statName := "t", statistic := t, parameter := df,
         pValue := pval, confInt := (lo, hi), confLevel := confLevel,
         estimate := [("cor", r)],
         nullName := "true correlation is equal to", nullValue := 0,
         alternative := alternative, stdErr := 0 }

/-- Spearman 秩相關檢定，等同 R 的 `cor.test(x, y, method = "spearman")`
    的 t 近似版本（秩取平均處理并列）。 -/
def corTestSpearman (x y : Array Float) (alternative : Alt := .twoSided) :
    Except String HTest := do
  unless x.size == y.size && x.size >= 3 do
    throw "corTestSpearman: 兩樣本需等長且至少 3 個觀測"
  let n := x.size.toFloat
  let rho := cor (rank x) (rank y)
  unless Float.abs rho < 1 do throw "corTestSpearman: 秩相關係數為 ±1（無法計算 t 統計量）"
  let df := n - 2
  let t := rho * Float.sqrt (df / (1 - rho * rho))
  let pval : Float :=
    match alternative with
    | .twoSided => 2 * pt (-Float.abs t) df
    | .less => pt t df
    | .greater => 1 - pt t df
  pure { method := "Spearman's rank correlation rho (t approximation)", dataName := "x and y",
         statName := "S", statistic := t, parameter := df,
         pValue := pval, confInt := (0, 0), confLevel := 0.95,
         estimate := [("rho", rho)],
         nullName := "true rho is not equal to", nullValue := 0,
         alternative := alternative, stdErr := 0 }

/-- Kolmogorov 分佈的互補 CDF：P(D_n > t) = 2 Σ (-1)^{k-1} exp(-2k²t²)。 -/
def kolmogorovSF (t : Float) : Float :=
  if t <= 0 then 1.0
  else
    let s := (Array.range 100).foldl (fun acc k =>
      let kf := (k + 1).toFloat
      let term := Float.exp (-2 * kf * kf * t * t)
      if k % 2 == 0 then acc + term else acc - term) 0.0
    fmin2 1.0 (fmax2 0.0 (2 * s))

/-- 單樣本 Kolmogorov–Smirnov 檢定（漸近 p 值），類似
    `ks.test(x, cdf)`（R 對小樣本用精確法，這裡用漸近近似）。 -/
def «ks.test» (x : Array Float) (cdf : Float → Float) : Except String HTest := do
  unless x.size >= 1 do throw "ks.test: 需要至少 1 個觀測"
  let xs := sort x
  let n := xs.size.toFloat
  let d := Id.run do
    let mut dmax := 0.0
    for i in [0:xs.size] do
      let f := cdf xs[i]!
      dmax := fmax2 dmax (Float.abs (f - i.toFloat / n))
      dmax := fmax2 dmax (Float.abs ((i + 1).toFloat / n - f))
    return dmax
  let pval := kolmogorovSF (Float.sqrt n * d)
  pure { method := "One-sample Kolmogorov-Smirnov test (asymptotic)", dataName := "x",
         statName := "D", statistic := d, parameter := n,
         pValue := pval, confInt := (0, 0), confLevel := 0.95, estimate := [],
         nullName := "", nullValue := 0, alternative := .twoSided, stdErr := 0 }

/-- 雙樣本 Kolmogorov–Smirnov 檢定（漸近 p 值）。 -/
def ksTestTwo (x y : Array Float) : Except String HTest := do
  unless x.size >= 1 && y.size >= 1 do throw "ksTestTwo: 兩樣本皆需至少 1 個觀測"
  let xs := sort x
  let ys := sort y
  let n1 := xs.size.toFloat
  let n2 := ys.size.toFloat
  -- 雙指針走訪合併序列；每次推進後立即更新 |F1 - F2| 的最大值
  let d := Id.run do
    let mut i := 0
    let mut j := 0
    let mut dmax := 0.0
    let mut f1 := 0.0
    let mut f2 := 0.0
    while i < xs.size || j < ys.size do
      if j >= ys.size || (i < xs.size && xs[i]! <= ys[j]!) then
        f1 := (i + 1).toFloat / n1
        i := i + 1
      else
        f2 := (j + 1).toFloat / n2
        j := j + 1
      dmax := fmax2 dmax (Float.abs (f1 - f2))
    return dmax
  let neff := n1 * n2 / (n1 + n2)
  let pval := kolmogorovSF (Float.sqrt neff * d)
  pure { method := "Two-sample Kolmogorov-Smirnov test (asymptotic)", dataName := "x and y",
         statName := "D", statistic := d, parameter := neff,
         pValue := pval, confInt := (0, 0), confLevel := 0.95, estimate := [],
         nullName := "", nullValue := 0, alternative := .twoSided, stdErr := 0 }

/-- Mann–Whitney U / Wilcoxon 秩和檢定（常態近似，含 tie 校正與連續性校正），
    等同 R 的 `wilcox.test(x, y)`（`paired = false`，精確法未實作）。 -/
def «wilcox.test» (x y : Array Float) (alternative : Alt := .twoSided) :
    Except String HTest := do
  unless x.size >= 1 && y.size >= 1 do throw "wilcox.test: 兩樣本皆需至少 1 個觀測"
  let n1 := x.size.toFloat
  let n2 := y.size.toFloat
  let n := n1 + n2
  let ranks := rank (x ++ y)
  let w := (Array.range x.size).foldl (fun acc i => acc + ranks[i]!) 0 - n1 * (n1 + 1) / 2
  let mu := n1 * n2 / 2
  -- tie 校正：Σ (t³ - t)
  let tieSum := (table (x ++ y)).foldl (fun acc p => acc + (p.2.toFloat ^ 3 - p.2.toFloat)) 0.0
  let varW := n1 * n2 / 12 * ((n + 1) - tieSum / (n * (n - 1)))
  unless varW > 0 do throw "wilcox.test: 變異數為 0（樣本全相同？）"
  let sdW := Float.sqrt varW
  -- 連續性校正（照 R）：z = (W − μ − sign(W − μ)·0.5) / σ
  let d := w - mu
  let z := (d - (if d > 0 then 0.5 else if d < 0 then -0.5 else 0.0)) / sdW
  let pval : Float :=
    match alternative with
    | .twoSided => fmin2 (2 * pnorm z) 1.0
    | .less => pnorm z
    | .greater => 1 - pnorm z
  pure { method := "Wilcoxon rank sum test with continuity correction (normal approximation)",
         dataName := "x and y", statName := "W", statistic := w, parameter := 0,
         pValue := pval, confInt := (0, 0), confLevel := 0.95, estimate := [],
         nullName := "true location shift is not equal to", nullValue := 0,
         alternative := alternative, stdErr := 0 }

/-- Wilcoxon signed-rank 檢定（配對差異；常態近似，含 tie 校正與連續性校正），
    等同 R 的 `wilcox.test(x, y, paired = TRUE)`。統計量為正秩和 V（R 慣例）。 -/
def wilcoxPaired (x y : Array Float) (alternative : Alt := .twoSided) :
    Except String HTest := do
  unless x.size == y.size && x.size >= 1 do
    throw "wilcoxPaired: 兩樣本需等長且至少 1 個觀測"
  -- 差異取絕對值並去除 0
  let ds := (Array.range x.size).filterMap (fun i =>
    let d := x[i]! - y[i]!
    if d == 0 then none else some (Float.abs d, decide (d > 0)))
  let n := ds.size.toFloat
  unless n > 0 do throw "wilcoxPaired: 所有差異皆為 0"
  let ranks := rank (ds.map (·.1))
  -- 正秩和 V 與 tie 校正
  let mut vpos := 0.0
  for i in [0:ds.size] do
    if ds[i]!.2 then vpos := vpos + ranks[i]!
  let mu := n * (n + 1) / 4
  let tieSum := (table (ds.map (·.1))).foldl (fun acc p => acc + (p.2.toFloat ^ 3 - p.2.toFloat)) 0.0
  let varV := n * (n + 1) * (2 * n + 1) / 24 - tieSum / 48
  unless varV > 0 do throw "wilcoxPaired: 變異數為 0"
  let sdV := Float.sqrt varV
  -- 連續性校正（照 R）：z = (V − μ − sign(V − μ)·0.5) / σ
  let d := vpos - mu
  let z := (d - (if d > 0 then 0.5 else if d < 0 then -0.5 else 0.0)) / sdV
  let pval : Float :=
    match alternative with
    | .twoSided => fmin2 (2 * pnorm z) 1.0
    | .less => pnorm z
    | .greater => 1 - pnorm z
  pure { method := "Wilcoxon signed rank test with continuity correction (normal approximation)",
         dataName := "x and y (paired)", statName := "V", statistic := vpos, parameter := 0,
         pValue := pval, confInt := (0, 0), confLevel := 0.95, estimate := [],
         nullName := "true location shift is not equal to", nullValue := 0,
         alternative := alternative, stdErr := 0 }

/-- 單因子變異數分析的結果（含 ANOVA 表）。 -/
structure AnovaResult where
  fStat : Float
  pValue : Float
  dfBetween : Nat
  dfWithin : Nat
  ssBetween : Float
  ssWithin : Float
  msBetween : Float
  msWithin : Float
deriving Repr, Inhabited

/-- ANOVA 表的 R 風格文字輸出。 -/
def AnovaResult.format (a : AnovaResult) : String :=
  let row1 := padLeft "group" 12 ++ padLeft (toString a.dfBetween) 6 ++
    padLeft (fmtNum a.ssBetween 5) 12 ++ padLeft (fmtNum a.msBetween 5) 12 ++
    padLeft (fmtNum a.fStat 5) 12 ++ padLeft (fmtPval a.pValue) 14
  let row2 := padLeft "Residuals" 12 ++ padLeft (toString a.dfWithin) 6 ++
    padLeft (fmtNum a.ssWithin 5) 12 ++ padLeft (fmtNum a.msWithin 5) 12
  String.intercalate "\n" [
    "Analysis of Variance Table",
    padLeft "" 12 ++ padLeft "Df" 6 ++ padLeft "Sum Sq" 12 ++
      padLeft "Mean Sq" 12 ++ padLeft "F value" 12 ++ padLeft "Pr(>F)" 14,
    row1, row2, ""]

instance : ToString AnovaResult := ⟨AnovaResult.format⟩

/-- 單因子變異數分析（F 檢定），等同 R 的 `oneway.test(x ~ g, var.equal = TRUE)`
    與 `anova(lm(...))` 的單因子版。輸入為各組的觀測值。 -/
def aov (groups : Array (Array Float)) : Except String AnovaResult := do
  unless groups.size >= 2 do throw "aov: 需要至少兩組"
  unless groups.all (fun g => g.size >= 1) do throw "aov: 各組需至少 1 個觀測"
  let nTot := groups.foldl (fun acc g => acc + g.size) 0
  unless nTot > groups.size do throw "aov: 總樣本數需大於組數"
  let nF := nTot.toFloat
  let grand := groups.foldl (fun acc g => acc + g.foldl (· + ·) 0) 0 / nF
  let ssb := groups.foldl (fun acc g =>
    let m := g.foldl (· + ·) 0 / g.size.toFloat
    acc + g.size.toFloat * (m - grand) * (m - grand)) 0.0
  let ssw := groups.foldl (fun acc g =>
    let m := g.foldl (· + ·) 0 / g.size.toFloat
    acc + g.foldl (fun a v => let d := v - m; a + d * d) 0.0) 0.0
  let dfB := groups.size - 1
  let dfW := nTot - groups.size
  let msb := ssb / dfB.toFloat
  let msw := ssw / dfW.toFloat
  unless msw > 0 do throw "aov: 組內變異為 0"
  let f := msb / msw
  let pval := 1 - pF f dfB.toFloat dfW.toFloat
  return { fStat := f, pValue := pval, dfBetween := dfB, dfWithin := dfW,
           ssBetween := ssb, ssWithin := ssw, msBetween := msb, msWithin := msw }

end RStat
