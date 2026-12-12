import Mc

/-! 離線測試（不需網路）。執行：`lake env lean --run model/mc/tests/Check.lean` -/

open Mc

def check (name : String) (ok : Bool) : IO Bool := do
  IO.println s!"{if ok then "PASS" else "FAIL"}  {name}"
  return ok

def near (a b tol : Float) : Bool := Float.abs (a - b) ≤ tol

/-- 觀測資料（固定，確保可重現）。 -/
def ys : Array Float := (Array.range 20).map fun i => 1.5 + 0.8 * Float.sin i.toFloat

def main : IO Unit := do
  let mut results : Array Bool := #[]

  -- 亂數與分布
  let mut r := Rng.init 1
  let mut us : Array Float := #[]
  for _ in [0:20000] do
    let (u, r') := r.uniform
    r := r'
    us := us.push u
  results := results.push (← check "Rng.uniform 落在 (0,1) 且均值 ≈ 0.5"
    (us.all (fun u => u > 0.0 && u < 1.0) && near (mean us) 0.5 0.01))

  let mut zs : Array Float := #[]
  for _ in [0:20000] do
    let (z, r') := r.stdNormal
    r := r'
    zs := zs.push z
  results := results.push (← check "stdNormal 均值 ≈ 0、變異數 ≈ 1"
    (near (mean zs) 0.0 0.03 && near (variance zs) 1.0 0.05))

  results := results.push (← check "Dist.normal logpdf(0; 0, 1) = -log√(2π)"
    (near ((Dist.normal 0.0 1.0).logpdf 0.0) (-0.9189385332046727) 1e-9))
  results := results.push (← check "Dist.bernoulli logpdf(1; 0.3) = log 0.3"
    (near ((Dist.bernoulli 0.3).logpdf 1.0) (Float.log 0.3) 1e-12))
  results := results.push (← check "Dist.halfNormal 在負值為 -∞"
    ((Dist.halfNormal 1.0).logpdf (-1.0) == negInf))

  -- 模型的對數聯合機率與手算一致
  let m0 := Mc.model do
    let z ← constant "zero" 0.0
    let ten ← constant "ten" 10.0
    let one ← constant "one" 1.0
    let mu ← normal "mu" z ten
    let _ ← observedNormal "y" mu one ys
  let expect := (Dist.normal 0.0 10.0).logpdf 0.0 + ys.foldl (fun acc y => acc + (Dist.normal 0.0 1.0).logpdf y) 0.0
  results := results.push (← check "model.logp = 先驗 + 似然（手算比對）"
    (near (m0.logp #[0.0]) expect 1e-9))
  results := results.push (← check "潛變數名稱列表"
    (m0.latentNames == #["mu"]))

  -- 共軛常態：μ ~ N(0, 10²)，y_i ~ N(μ, 1)；後驗 N(m, 1/prec)
  let mc := Mc.model do
    let z ← constant "zero" 0.0
    let ten ← constant "ten" 10.0
    let one ← constant "one" 1.0
    let mu ← normal "mu" z ten
    let _ ← observedNormal "y" mu one ys
  let n := ys.size.toFloat
  let prec := n + 1.0 / 100.0
  let postMean := (ys.foldl (· + ·) 0.0) / prec
  let postSd := Float.sqrt (1.0 / prec)
  let tr := sample mc { draws := 2000, tune := 1000, chains := 2, seed := 3 }
  match tr.summary "mu" with
  | some s =>
    results := results.push (← check s!"MH 抽樣後驗均值 ≈ {postMean}"
      (near s.mean postMean (0.25 * postSd)))
    results := results.push (← check s!"後驗標準差 ≈ {postSd}"
      (near s.sd postSd (0.2 * postSd)))
    results := results.push (← check s!"R-hat < 1.05（{s.rhat}）" (s.rhat < 1.05))
    results := results.push (← check s!"ESS > 100（{s.ess}）" (s.ess > 100.0))
  | none => results := results.push (← check "summary 找到 mu" false)

  let accs := tr.chains.map (fun c => c.acceptRate[0]!)
  results := results.push (← check s!"接受率在合理範圍（{accs}）"
    (accs.all fun a => a > 0.1 && a < 0.9))

  -- 半常態先驗與階層式結構：σ > 0 恆成立
  let ms := Mc.model do
    let one ← constant "one" 1.0
    let sigma ← halfNormal "sigma" one
    let _ ← observedNormal "y" one sigma (ys.map (· - 1.5))
  let trs := sample ms { draws := 1000, tune := 500, chains := 2, seed := 9 }
  results := results.push (← check "HalfNormal 後驗抽樣皆 ≥ 0"
    ((trs.pooled "sigma").all (· ≥ 0.0)))

  -- 後驗預測：形狀正確，且預測值的均值接近資料均值
  let pp := posteriorPredictive mc tr "y"
  results := results.push (← check "後驗預測形狀 = 抽樣數 × 資料數"
    (pp.size == tr.pooledDraws.size && pp.all (·.size == ys.size)))
  results := results.push (← check "後驗預測均值 ≈ 資料均值"
    (near (mean (pp.foldl (· ++ ·) #[])) (mean ys) 0.2))

  -- 摘要統計
  results := results.push (← check "quantile([1..5], 0.5) = 3"
    (near (quantile #[1.0, 2.0, 3.0, 4.0, 5.0] 0.5) 3.0 1e-12))
  results := results.push (← check "variance([1..5]) = 2.5"
    (near (variance #[1.0, 2.0, 3.0, 4.0, 5.0]) 2.5 1e-12))
  results := results.push (← check "報表包含 mu"
    ((tr.report.splitOn "mu").length > 1))

  let failed := results.filter not |>.size
  IO.println s!"共 {results.size} 項，失敗 {failed} 項"
  if failed > 0 then throw (IO.userError "有測試失敗")
