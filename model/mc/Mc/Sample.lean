import Mc.Model

/-! # MCMC 抽樣（仿 `pm.sample`）

演算法：單變數隨機漫步 Metropolis-within-Gibbs。
- 每次掃描（sweep）依序更新每個潛變數：提議 x_j' = x_j + s_j·z，以 Metropolis 規則接受。
- 調校期（`tune` 次掃描）每 50 次依接受率調整步長 s_j，使接受率趨近 0.44（一維的最佳值）；
  調校期的抽樣結果丟棄，之後才保留。
- 多條鏈以不同種子獨立執行（種子 = `seed + 鏈編號`），結果可重現。

限制：沒有梯度，因此不是 NUTS／HMC；維度高或後驗相關性強時混合會較慢。
對於 PyMC 常見的小中型模型，這已足以用來學習與驗證。 -/

namespace Mc

/-- 抽樣設定（對應 `pm.sample(draws=, tune=, chains=, random_seed=)`）。 -/
structure Config where
  draws : Nat := 1000
  tune : Nat := 1000
  chains : Nat := 2
  seed : UInt64 := 42

/-- 單條鏈的結果。 -/
structure Chain where
  /-- 保留的抽樣：每筆為所有潛變數的值（順序同 `Trace.names`）。 -/
  draws : Array (Array Float)
  /-- 調校後，每個潛變數在保留期間的接受率。 -/
  acceptRate : Array Float

/-- 推論結果（對應 ArviZ 的 `InferenceData`／posterior 群組）。 -/
structure Trace where
  names : Array String
  chains : Array Chain

/-- 目標接受率與調校窗口。 -/
def targetAccept : Float := 0.44
def adaptEvery : Nat := 50

/-- 執行一條鏈。回傳 (保留的抽樣, 每個潛變數的接受率)。 -/
def runChain (m : Model) (cfg : Config) (seed : UInt64) : Array (Array Float) × Array Float :=
  Id.run do
  let (x0, r0) := m.priorDraw (Rng.init seed)
  let d := x0.size
  let mut x := x0
  let mut lp := m.logp x
  let mut rng := r0
  let mut scale : Array Float := Array.replicate d 1.0
  let mut acc : Array Nat := Array.replicate d 0
  let mut tries : Array Nat := Array.replicate d 0
  let mut out : Array (Array Float) := #[]
  for it in [0:cfg.tune + cfg.draws] do
    let tuning := it < cfg.tune
    for j in [0:d] do
      let (z, r1) := rng.stdNormal
      let cand := x.set! j (x[j]! + scale[j]! * z)
      let lpNew := m.logp cand
      let (u, r2) := r1.uniform
      rng := r2
      -- 接受規則；若目前值在支撐集外（lp = -∞），任何有限的提議都接受
      let ok := decide (lpNew > negInf) && (lp == negInf || decide (Float.log u < lpNew - lp))
      if ok then
        x := cand
        lp := lpNew
        acc := acc.set! j (acc[j]! + 1)
      tries := tries.set! j (tries[j]! + 1)
    -- 調校：依接受率調整步長
    if tuning && (it + 1) % adaptEvery == 0 then
      for j in [0:d] do
        let rate := acc[j]!.toFloat / tries[j]!.toFloat
        scale := scale.set! j (scale[j]! * Float.exp (rate - targetAccept))
      acc := Array.replicate d 0
      tries := Array.replicate d 0
    -- 調校結束：重設計數，之後的接受率只計保留期間
    if it + 1 == cfg.tune then
      acc := Array.replicate d 0
      tries := Array.replicate d 0
    if !tuning then
      out := out.push x
  let rates := (Array.range d).map fun j => acc[j]!.toFloat / (max 1 tries[j]!).toFloat
  return (out, rates)

/-- 從模型抽樣（仿 `pm.sample`）。 -/
def sample (m : Model) (cfg : Config := {}) : Trace :=
  let chains : Array Chain := (Array.range cfg.chains).map fun c =>
    let (ds, rates) := runChain m cfg (cfg.seed + c.toUInt64)
    { draws := ds, acceptRate := rates }
  { names := m.latentNames, chains := chains }

namespace Trace

/-- 潛變數名稱的索引。 -/
def index? (t : Trace) (name : String) : Option Nat :=
  t.names.findIdx? (· == name)

/-- 某潛變數在每條鏈上的抽樣（外層：鏈，內層：抽樣）。 -/
def chainValues (t : Trace) (name : String) : Array (Array Float) :=
  match t.index? name with
  | none => #[]
  | some j => t.chains.map fun c => c.draws.map fun x => x[j]!

/-- 所有鏈合併後的抽樣。 -/
def pooled (t : Trace) (name : String) : Array Float :=
  (t.chainValues name).foldl (· ++ ·) #[]

/-- 所有鏈合併後的完整抽樣（每筆為所有潛變數的值）。 -/
def pooledDraws (t : Trace) : Array (Array Float) :=
  t.chains.foldl (fun acc c => acc ++ c.draws) #[]

end Trace
end Mc
