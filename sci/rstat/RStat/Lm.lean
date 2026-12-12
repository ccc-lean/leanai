import Tensor
import RStat.Special
import RStat.Descriptive
import RStat.Format
import RStat.Htest
import RStat.Dist

namespace RStat

/-! ## 線性模型 lm（第四階段；統計推論，矩陣運算使用 tensor）

`ml.LinearRegression` 只做擬合與預測；這裡的 `lm` 提供完整的統計推論：
係數標準誤、t 檢定、R²、F 檢定與預測區間，輸出版面對齊 R 的 `summary.lm`。 -/

/-- `lm` 的結果：係數、推論量與模型診斷（vcov 的第一列/行對應截距）。 -/
structure LmResult where
  coef : Array Float            -- 迴歸係數（不含截距）
  intercept : Float
  fitted : Array Float
  residuals : Array Float
  dfResidual : Nat              -- n − p − 1
  dfModel : Nat                 -- p
  sigma2 : Float                -- 殘差變異數 σ̂² = RSS / df
  seIntercept : Float
  seCoef : Array Float
  tIntercept : Float
  tCoef : Array Float
  pIntercept : Float
  pCoef : Array Float
  r2 : Float
  adjR2 : Float
  fStat : Float
  fPValue : Float
  vcov : Array (Array Float)    -- 係數共變異數矩陣 σ̂² (ZᵀZ)⁻¹
deriving Repr, Inhabited

/-- 線性迴歸（含截距），等同 R 的 `lm(y ~ X)`；矩陣求解使用 tensor 的
    SVD 最小平法與反矩陣。 -/
def lm (X : Array (Array Float)) (y : Array Float) : Except String LmResult := do
  unless X.size > 0 && X.size == y.size do
    throw s!"lm: X 與 y 長度不符（{X.size} 與 {y.size}）"
  let n := X.size
  let p := X[0]!.size
  unless X.all (fun row => row.size == p) do
    throw "lm: 各列特徵數不一致"
  unless n > p do
    throw s!"lm: 樣本數 {n} 需大於特徵數 {p}"
  let d := p + 1
  -- 設計矩陣 Z = [1 | X]（row-major）
  let zData := (Array.range (n * d)).map fun k =>
    let i := k / d
    let j := k % d
    if j == 0 then 1.0 else X[i]![j - 1]!
  let z : Tensor.NDArray Float := { shape := #[n, d], data := zData }
  let zv : Tensor.NDArray Float := { shape := #[n], data := y }
  -- 係數：SVD 最小平方法
  let beta ← Tensor.NDArray.lstsq z zv
  -- 擬合值、殘差、變異數
  let fittedData := (Array.range n).map fun i =>
    (Array.range d).foldl (fun acc j => acc + zData[i * d + j]! * beta.data[j]!) 0.0
  let resid := (Array.range n).map fun i => y[i]! - fittedData[i]!
  let rss := resid.foldl (fun acc e => acc + e * e) 0.0
  let ybar := y.foldl (· + ·) 0 / n.toFloat
  let tss := y.foldl (fun acc v => let dv := v - ybar; acc + dv * dv) 0.0
  let dfRes := n - p - 1
  let sigma2 := rss / dfRes.toFloat
  -- vcov = σ̂² (ZᵀZ)⁻¹
  let zt ← z.transpose
  let ztz ← Tensor.NDArray.matmul zt z
  let ztzInv ← Tensor.NDArray.inv ztz
  let vcovFlat := ztzInv.data.map (· * sigma2)
  let ses := (Array.range d).map fun j => Float.sqrt vcovFlat[j * d + j]!
  let ts := (Array.range d).map fun j => beta.data[j]! / ses[j]!
  let ps := ts.map (fun t => 2 * pt (-Float.abs t) dfRes.toFloat)
  let r2 := 1 - rss / tss
  let adjR2 := 1 - (1 - r2) * (n - 1).toFloat / dfRes.toFloat
  let fStat := (tss - rss) / p.toFloat / sigma2
  let fP := 1 - pF fStat p.toFloat dfRes.toFloat
  return {
    coef := beta.data.extract 1 d,
    intercept := beta.data[0]!,
    fitted := fittedData,
    residuals := resid,
    dfResidual := dfRes,
    dfModel := p,
    sigma2 := sigma2,
    seIntercept := ses[0]!,
    seCoef := ses.extract 1 d,
    tIntercept := ts[0]!,
    tCoef := ts.extract 1 d,
    pIntercept := ps[0]!,
    pCoef := ps.extract 1 d,
    r2 := r2,
    adjR2 := adjR2,
    fStat := fStat,
    fPValue := fP,
    vcov := (Array.range d).map fun i =>
      (Array.range d).map fun j => vcovFlat[i * d + j]! }

/-- 依輸出順序取第 i 個係數（i = 0 為截距）的三元組（估計、標準誤、t、p）。 -/
def coefAt (m : LmResult) (i : Nat) : Float × Float × Float × Float :=
  if i == 0 then (m.intercept, m.seIntercept, m.tIntercept, m.pIntercept)
  else (m.coef[i - 1]!, m.seCoef[i - 1]!, m.tCoef[i - 1]!, m.pCoef[i - 1]!)

/-- `summary.lm` 風格的輸出。 -/
def LmResult.format (m : LmResult) : String :=
  let rmin := m.residuals.foldl (fun a b => if b < a then b else a) (m.residuals.getD 0 0)
  let rmax := m.residuals.foldl (fun a b => if b > a then b else a) (m.residuals.getD 0 0)
  let rq1 := quantile m.residuals 0.25
  let rq2 := median m.residuals
  let rq3 := quantile m.residuals 0.75
  let hdr := padLeft "" 12 ++ padLeft "Estimate" 12 ++
    padLeft "Std. Error" 12 ++ padLeft "t value" 10 ++ padLeft "Pr(>|t|)" 12
  let coefRow (i : Nat) : String :=
    let nm := if i == 0 then "(Intercept)" else s!"x{i}"
    let (e, se, t, p) := coefAt m i
    padLeft nm 12 ++ padLeft (fmtSig e 6) 12 ++ padLeft (fmtSig se 5) 12 ++
      padLeft (fmtSig t 4) 10 ++ padLeft (fmtPval p) 12
  let coefRows := (Array.range (m.dfModel + 1)).map coefRow
  String.intercalate "\n" ((
    #["",
      "Residuals:",
      padLeft "Min" 10 ++ padLeft "1Q" 10 ++ padLeft "Median" 10 ++
        padLeft "3Q" 10 ++ padLeft "Max" 10,
      padLeft (fmtSig rmin 4) 10 ++ padLeft (fmtSig rq1 4) 10 ++
        padLeft (fmtSig rq2 4) 10 ++ padLeft (fmtSig rq3 4) 10 ++
        padLeft (fmtSig rmax 4) 10,
      "",
      "Coefficients:",
      hdr] ++ coefRows ++
    #["",
      s!"Residual standard error: {fmtSig (Float.sqrt m.sigma2) 4} on {m.dfResidual} degrees of freedom",
      s!"Multiple R-squared: {fmtSig m.r2 4}, Adjusted R-squared: {fmtSig m.adjR2 4}",
      s!"F-statistic: {fmtNum m.fStat 4} on {m.dfModel} and {m.dfResidual} DF, p-value: {fmtPval m.fPValue}",
      ""]).toList)

instance : ToString LmResult := ⟨LmResult.format⟩

/-- 預測區間種類。 -/
inductive LmInterval where
  | none         -- 只回傳預測值
  | confidence   -- 迴歸線的信賴區間
  | prediction   -- 單一觀測的預測區間
deriving Repr, DecidableEq, Inhabited

/-- 新資料的預測，回傳（預測值, 區間下界, 區間上界），
    類似 R 的 `predict.lm(m, newX, interval)`。 -/
def predictLm (m : LmResult) (newX : Array (Array Float))
    (interval : LmInterval := .none) (confLevel : Float := 0.95) :
    Except String (Array (Float × Float × Float)) := do
  let p := m.coef.size
  let d := p + 1
  unless newX.all (fun row => row.size == p) do
    throw "predictLm: 特徵數不符"
  let tq := qt (1 - (1 - confLevel) / 2) m.dfResidual.toFloat
  -- (ZᵀZ)⁻¹ = vcov / σ̂²
  let xtxInv := m.vcov.map (fun row => row.map (· / m.sigma2))
  return (Array.range newX.size).map fun i =>
    let x0 : Array Float := (#[1.0] ++ newX[i]!)
    let fit := (Array.range d).foldl (fun acc j =>
      let cj := if j == 0 then m.intercept else m.coef[j - 1]!
      acc + x0[j]! * cj) 0.0
    -- x0ᵀ (ZᵀZ)⁻¹ x0
    let quad := (Array.range d).foldl (fun acc j =>
      acc + x0[j]! * ((Array.range d).foldl (fun acc2 k =>
        acc2 + xtxInv[j]![k]! * x0[k]!) 0.0)) 0.0
    let halfC := tq * Float.sqrt (m.sigma2 * quad)
    let halfP := tq * Float.sqrt (m.sigma2 * (1 + quad))
    match interval with
    | .none => (fit, fit, fit)
    | .confidence => (fit, fit - halfC, fit + halfC)
    | .prediction => (fit, fit - halfP, fit + halfP)

end RStat
