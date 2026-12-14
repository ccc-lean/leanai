import Opt.Random

/-! 模擬退火（求最小值）：以常態擾動產生候選解，Metropolis 準則決定是否接受較差解，
    溫度自 `t0` 幾何衰減至 `t1`；高溫時可跳離區域最優，低溫時收斂。 -/

namespace Opt

/-- 模擬退火結果。 -/
structure AnnealResult where
  best : Array Float   -- 歷史最佳解
  bestValue : Float    -- 歷史最佳目標值
  finalValue : Float   -- 終態目標值
  steps : Nat          -- 執行步數

/-- 模擬退火（求最小值）：候選解以常態步長 `step` 擾動產生，接受準則為
    `Δ < 0` 或 `u < exp(-Δ / T)`。回傳結果與終態亂數產生器。 -/
def simulatedAnnealing (f : Array Float → Float) (start : Array Float) (rng : Lib.Rng)
    (t0 : Float := 1.0) (t1 : Float := 1.0e-6) (maxSteps : Nat := 5000) (step : Float := 0.5) :
    AnnealResult × Lib.Rng :=
  Id.run do
    let mut rng := rng
    let mut cur := start
    let mut curV := f start
    let mut best := start
    let mut bestV := curV
    for k in [0:maxSteps] do
      -- 幾何降溫：T(k) = t0 · (t1/t0)^(k/n)
      let temp := t0 * (t1 / t0) ^ (k.toFloat / maxSteps.toFloat)
      -- 常態擾動產生候選
      let mut cand := cur
      for i in [0:cur.size] do
        let (g, r) := rng.rnormWith
        rng := r
        cand := cand.set! i (cand[i]! + step * g)
      let candV := f cand
      if candV < curV then
        cur := cand
        curV := candV
        if candV < bestV then
          best := cand
          bestV := candV
      else
        -- Metropolis 準則：以機率 exp(-Δ/T) 接受較差解
        let (u, r) := rng.nextFloat
        rng := r
        if u < Float.exp (-(candV - curV) / max temp 1.0e-300) then
          cur := cand
          curV := candV
    return (⟨best, bestV, curV, maxSteps⟩, rng)

end Opt
